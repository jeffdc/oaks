defmodule OaksWeb.Workbench.TaxonEditorTest do
  @moduledoc """
  A higher taxon's record and site text in the workbench: each change sent
  as the page sends it, then a fresh mount shows it saved.
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.MaterialsFixtures
  import Oaks.ObservationsFixtures
  import Oaks.SectionsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures

  alias Oaks.Sections
  alias Oaks.Taxonomy
  alias OaksWeb.Workbench

  setup :register_and_log_in_user

  setup do
    oak_compendium_fixture()
    tree = taxon_tree_fixture()
    other = taxon_fixture(level: "section", parent_id: tree.subgenus.id)
    path = [tree.subgenus.name, tree.section.name, tree.subsection.name]
    Map.merge(tree, %{other: other, path: path})
  end

  defp open(conn, path), do: live(conn, Workbench.taxon_path(path))

  defp fresh(taxon), do: Taxonomy.get_taxon_by_id(taxon.id)

  describe "the record" do
    test "the author saves as it changes", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.path)

      view
      |> form("#taxon-author-form", %{"field" => "author", "value" => "Trel."})
      |> render_change()

      assert fresh(ctx.subsection).author == "Trel."
      {:ok, view, _html} = open(conn, ctx.path)
      assert has_element?(view, "#taxon-author[value='Trel.']")
    end

    test "links are added, changed and removed; a bad URL is refused under its row",
         %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.path)

      view
      |> form("#taxon-links", %{
        "links" => %{"0" => %{"name" => "iNat", "url" => "https://www.inaturalist.org/taxa/1"}}
      })
      |> render_submit()

      assert [%{name: "iNat", url: "https://www.inaturalist.org/taxa/1"}] =
               fresh(ctx.subsection).links

      {:ok, view, _html} = open(conn, ctx.path)

      view
      |> form("#taxon-links", %{
        "links" => %{
          "0" => %{"name" => "iNaturalist"},
          "1" => %{"name" => "POWO", "url" => "https://powo.science.kew.org/1"}
        }
      })
      |> render_submit()

      assert ["iNaturalist", "POWO"] = Enum.map(fresh(ctx.subsection).links, & &1.name)

      {:ok, view, _html} = open(conn, ctx.path)

      view
      |> form("#taxon-links", %{
        "links" => %{"0" => %{"remove" => "true"}, "2" => %{"name" => "x", "url" => "nope"}}
      })
      |> render_submit()

      assert has_element?(view, ~s|[data-field-error="links"]|, "link 2")
      assert length(fresh(ctx.subsection).links) == 2

      view
      |> form("#taxon-links", %{"links" => %{"0" => %{"remove" => "true"}}})
      |> render_submit()

      assert ["POWO"] = Enum.map(fresh(ctx.subsection).links, & &1.name)
    end

    test "a rename patches the page to its new path, and another tab follows",
         %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.path)
      {:ok, other, _html} = open(conn, ctx.path)
      new_name = unique_taxon_name()

      view
      |> form("#taxon-place", %{"taxon" => %{"name" => new_name}})
      |> render_submit()

      new_path = [ctx.subgenus.name, ctx.section.name, new_name]
      assert_patch(view, Workbench.taxon_path(new_path))
      assert_patch(other, Workbench.taxon_path(new_path))
      assert fresh(ctx.subsection).name == new_name
    end

    test "a move patches the page to its new path", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.path)

      view
      |> form("#taxon-place", %{"taxon" => %{"parent_id" => ctx.other.id}})
      |> render_submit()

      new_path = [ctx.subgenus.name, ctx.other.name, ctx.subsection.name]
      assert_patch(view, Workbench.taxon_path(new_path))
      assert fresh(ctx.subsection).parent_id == ctx.other.id
    end

    test "a parent of the wrong rank, or a name used at the rank, is refused under its field",
         %{conn: conn} = ctx do
      taken = taxon_fixture(level: "subsection", parent_id: ctx.other.id)
      {:ok, view, _html} = open(conn, ctx.path)

      # The page offers only the taxa ranked above; a forged one is refused.
      refute has_element?(view, "#taxon-place-parent option[value='#{taken.id}']")
      render_submit(view, "w:taxon_place", %{"taxon" => %{"parent_id" => "#{taken.id}"}})
      assert has_element?(view, ~s|[data-field-error="parent_id"]|, "must rank above")

      view
      |> form("#taxon-place", %{"taxon" => %{"name" => taken.name}})
      |> render_submit()

      assert has_element?(view, ~s|[data-field-error="name"]|, "already been taken")
      assert %{name: name, parent_id: parent_id} = fresh(ctx.subsection)
      assert {name, parent_id} == {ctx.subsection.name, ctx.section.id}
    end

    test "the genus offers no name, parent or delete", %{conn: conn} do
      genus = Taxonomy.get_genus()
      {:ok, view, _html} = open(conn, [])

      assert has_element?(view, "#taxon-author-form")
      assert has_element?(view, "#taxon-links")
      refute has_element?(view, "#taxon-place")
      refute has_element?(view, "#taxon-record button", "Delete")

      render_submit(view, "w:taxon_place", %{"taxon" => %{"name" => "Lithocarpus"}})
      render_click(view, "w:taxon_delete", %{})
      assert fresh(genus).name == genus.name
    end
  end

  describe "the site text" do
    test "saves with its button, stamped, and never shows on the public page",
         %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.path)

      view |> element("#on-the-site button", "edit") |> render_click()

      view
      |> form("#taxon-content-form", %{"content" => "Leaves **lobed**."})
      |> render_submit()

      assert %{content: "Leaves **lobed**.", content_updated_at: stamped} = fresh(ctx.subsection)
      assert stamped == Date.to_iso8601(Date.utc_today())
      refute has_element?(view, "#taxon-content-form")
      assert has_element?(view, "#on-the-site strong", "lobed")

      # The public page shows the taxon's sections, never its content.
      {:ok, _view, html} = live(conn, "/taxonomy/" <> Enum.join(ctx.path, "/"))
      refute html =~ "lobed"
    end

    test "empty text clears it", %{conn: conn} = ctx do
      {:ok, _} = Taxonomy.update_taxon(editor_scope(), ctx.subsection, %{content: "Old."})
      {:ok, view, _html} = open(conn, ctx.path)

      view |> element("#on-the-site button", "edit") |> render_click()
      view |> form("#taxon-content-form", %{"content" => ""}) |> render_submit()

      assert fresh(ctx.subsection).content == nil
      {:ok, _view, html} = live(conn, "/taxonomy/" <> Enum.join(ctx.path, "/"))
      refute html =~ "About this subsection"
    end
  end

  describe "a passage of the site text, added to the overview" do
    setup ctx do
      text = "Leaves lobed.\n\nAcorns maturing in two years."
      {:ok, _} = Taxonomy.update_taxon(editor_scope(), ctx.subsection, %{content: text})
      %{text: text}
    end

    test "makes the overview of the passage, verbatim, as site text and agent text, and opens it",
         %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.path)
      view |> element("#on-the-site button", "edit") |> render_click()

      render_hook(view, "w:section_from_content", %{
        "passage" => "Acorns maturing in two years.\n",
        "content" => ctx.text
      })

      assert [made] = Sections.list_for({:taxon, ctx.subsection.id})

      assert %{
               kind: "overview",
               text: "Acorns maturing in two years.",
               provenance: "site_text_2026_11",
               agent_text: true
             } = made

      assert_patch(view, Workbench.taxon_path(ctx.path, section: made.id))
      assert has_element?(view, "#section-editor textarea", "Acorns maturing")
      assert fresh(ctx.subsection).content == ctx.text
    end

    test "adds to the end of the overview there is, flagging it agent text, and saves the text's edits first",
         %{conn: conn} = ctx do
      overview = section_fixture(taxon_id: ctx.subsection.id, text: "Typed.")
      {:ok, view, _html} = open(conn, ctx.path)
      view |> element("#on-the-site button", "edit") |> render_click()
      edited = ctx.text <> "\n\nBark scaly."

      render_hook(view, "w:section_from_content", %{
        "passage" => "Bark scaly.",
        "content" => edited
      })

      assert fresh(ctx.subsection).content == edited

      assert [%{id: id, text: "Typed.\n\nBark scaly.", provenance: "typed", agent_text: true}] =
               Sections.list_for({:taxon, ctx.subsection.id})

      assert id == overview.id
      assert has_element?(view, "#section-editor textarea", "Bark scaly.")
    end

    test "while the overview's save is refused as stale, the passage isn't added",
         %{conn: conn} = ctx do
      overview = section_fixture(taxon_id: ctx.subsection.id, text: "Typed.")
      {:ok, first, _html} = open(conn, ctx.path)
      {:ok, second, _html} = open(conn, ctx.path)

      for {view, text} <- [{first, "From the first tab."}, {second, "From the second tab."}] do
        view
        |> form("#section-text-form", %{"text" => text})
        |> render_change(%{"section" => overview.id})
      end

      render_hook(second, "w:section_from_content", %{"passage" => "Leaves lobed."})

      assert has_element?(second, "#section-saved-state", "load the saved text before adding")
      assert %{text: "From the first tab.", agent_text: false} = Sections.get_section(overview.id)
    end

    test "a passage not in the text is refused, and nothing changes", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.path)
      view |> element("#on-the-site button", "edit") |> render_click()

      for passage <- ["Bark scaly.", "  "] do
        render_hook(view, "w:section_from_content", %{"passage" => passage, "content" => ctx.text})

        assert has_element?(view, ~s|[data-field-error="content"]|), passage
      end

      render_hook(view, "w:section_from_content", %{
        "passage" => "Bark scaly.",
        "content" => "Bark smooth."
      })

      assert [] = Sections.list_for({:taxon, ctx.subsection.id})
      assert fresh(ctx.subsection).content == ctx.text
    end
  end

  describe "delete" do
    test "the confirm names what still uses the taxon and offers no Delete",
         %{conn: conn} = ctx do
      species_fixture(taxon_id: ctx.section.id)
      {:ok, view, _html} = open(conn, Enum.take(ctx.path, 2))

      render_click(view, "wb:confirm", %{"what" => "taxon_delete"})

      assert has_element?(
               view,
               "#confirm-taxon-delete",
               "1 species and 1 child taxon still use it"
             )

      refute has_element?(view, "#confirm-taxon-delete button", "Delete")

      for {fixture, words} <- [
            {&section_fixture/1, "Sections in the workbench still use it"},
            {&material_link_fixture/1, "Material and sections in the workbench still use it"},
            {&observation_fixture/1,
             "Material, observations and sections in the workbench still use it"}
          ] do
        fixture.(taxon_id: ctx.subsection.id)
        {:ok, view, _html} = open(conn, ctx.path)
        render_click(view, "wb:confirm", %{"what" => "taxon_delete"})
        assert has_element?(view, "#confirm-taxon-delete", words)
        refute has_element?(view, "#confirm-taxon-delete button", "Delete")
      end

      assert fresh(ctx.subsection)
    end

    test "an unused taxon is deleted, and the page goes to its parent's", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.path)
      {:ok, other, _html} = open(conn, ctx.path)

      render_click(view, "wb:confirm", %{"what" => "taxon_delete"})
      assert has_element?(view, "#confirm-taxon-delete", "Delete")

      parent = Workbench.taxon_path(Enum.take(ctx.path, 2))

      {:ok, _view, html} =
        view
        |> element("#confirm-taxon-delete button", "Delete")
        |> render_click()
        |> follow_redirect(conn, parent)

      assert html =~ "was deleted"
      assert_redirect(other, parent)
      refute fresh(ctx.subsection)
    end
  end

  describe "new taxon" do
    test "from the index, opening on its workspace", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/workbench")
      view |> element("button", "+ New taxon") |> render_click()
      name = unique_taxon_name()

      assert {:error, {:live_redirect, %{to: to}}} =
               view
               |> form("#new-taxon-form", %{
                 "taxon" => %{"level" => "subgenus", "name" => name, "author" => "Oerst."}
               })
               |> render_submit()

      assert to == Workbench.taxon_path([name])
      assert %{author: "Oerst."} = Taxonomy.get_taxon("subgenus", name)
    end

    test "from a taxon page, its parent filled; the rank rule refuses a parent below",
         %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, Enum.take(ctx.path, 2))
      view |> element("button", "+ New member taxon") |> render_click()

      assert has_element?(view, "#new-taxon-parent option[value='#{ctx.section.id}'][selected]")
      assert has_element?(view, "#new-taxon-level option[value='subsection'][selected]")
      name = unique_taxon_name()

      view
      |> form("#new-taxon-form", %{"taxon" => %{"level" => "section", "name" => name}})
      |> render_submit()

      assert has_element?(view, ~s|[data-field-error="new_parent_id"]|, "must rank above")
      refute Taxonomy.get_taxon("section", name)

      assert {:error, {:live_redirect, %{to: to}}} =
               view
               |> form("#new-taxon-form", %{"taxon" => %{"level" => "complex", "name" => name}})
               |> render_submit()

      assert to == Workbench.taxon_path(Enum.take(ctx.path, 2) ++ [name])
      assert Taxonomy.get_taxon("complex", name).parent_id == ctx.section.id
    end

    test "a complex has no member taxa to make", %{conn: conn} = ctx do
      complex = taxon_fixture(level: "complex", parent_id: ctx.subsection.id)
      {:ok, view, _html} = open(conn, ctx.path ++ [complex.name])
      refute has_element?(view, "button", "+ New member taxon")
    end
  end

  defp editor_scope, do: Oaks.AccountsFixtures.editor_scope_fixture()
end
