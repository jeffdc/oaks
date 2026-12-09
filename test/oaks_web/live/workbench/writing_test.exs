defmodule OaksWeb.Workbench.WritingTest do
  @moduledoc """
  The writing view (docs/facts-expansion/workbench-v1-step2.md, sections 4,
  5 and 7): each change sent as the page sends it, then a fresh mount shows
  it saved; the preview is sanitized; a second tab's save is refused; the
  fact sheet, the pinboard and the keys; a taxon's sections.
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SectionsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Citations
  alias Oaks.Sections
  alias OaksWeb.Workbench

  setup :register_and_log_in_user

  setup do
    oak_compendium_fixture()
    leaf = part_fixture(key: "leaf", name: "leaf", position: 0)
    vestiture = property_fixture(name: "vestiture")
    hairy = term_fixture(property_id: vestiture.id, name: "hairy", position: 0)

    hairs =
      character_fixture(
        key: "leaf.vestiture",
        label: "vestiture",
        part_id: leaf.id,
        property_id: vestiture.id
      )

    shape =
      character_fixture(
        key: "leaf.shape",
        label: "shape",
        part_id: leaf.id,
        property_id: property_fixture(name: "shape").id
      )

    species = species_fixture()
    flora = source_fixture(name: "Flora #{System.unique_integer([:positive])}", kind: "flora")

    conclusion = conclusion_fixture(species_id: species.id, character_id: hairs.id)
    claim_value_fixture(claim_id: conclusion.id, kind: "term", term_id: hairy.id)

    flora_claim =
      claim_fixture(
        source_id: flora.id,
        species_id: species.id,
        character_id: shape.id,
        value_as_written: "obovate"
      )

    material = material_fixture(text: "Leaves obovate, hairy below.", inat_observation_id: 4343)

    material_link_fixture(
      material_id: material.id,
      species_id: species.id,
      character_id: shape.id
    )

    section = section_fixture(species_id: species.id, text: "Leaves *obovate*.")

    {:ok, _tag} =
      Sections.add_tag(Oaks.AccountsFixtures.editor_scope_fixture(), section.id, "leaves")

    %{
      species: species,
      conclusion: conclusion,
      flora: flora,
      flora_claim: flora_claim,
      material: material,
      section: section
    }
  end

  defp write(ctx, opts \\ []),
    do:
      live(
        ctx.conn,
        Workbench.species_path(ctx.species.scientific_name, opts[:selection],
          write: true,
          section: opts[:section]
        )
      )

  defp text_form(view, section, text) do
    view
    |> form("#section-text-form", %{"text" => text})
    |> render_change(%{"section" => section.id})
  end

  describe "the sections" do
    test "the first section opens, with its tags, provenance and preview", ctx do
      {:ok, view, _html} = write(ctx)

      assert has_element?(view, ~s|#section-editor[data-cite-target="section:#{ctx.section.id}"]|)
      assert has_element?(view, "#section-editor h2", "leaves")
      assert has_element?(view, "#section-editor", "provenance: typed")
      assert has_element?(view, "#section-preview em", "obovate")
      assert has_element?(view, "#sections-list [aria-current]", "leaves")
    end

    test "the text saves as typed, and a fresh mount shows it", ctx do
      {:ok, view, _html} = write(ctx)
      text_form(view, ctx.section, "\nLeaves **obovate**, hairy below.\r\n")

      assert %{text: "\nLeaves **obovate**, hairy below.\n"} =
               Sections.get_section(ctx.section.id)

      assert has_element?(view, "#section-saved-state", "saved")
      assert has_element?(view, "#section-preview strong", "obovate")

      {:ok, fresh, _html} = write(ctx)
      assert render(fresh) =~ "\nLeaves **obovate**, hairy below."
    end

    test "a save from a second tab is refused, keeps the text, and can load the saved", ctx do
      {:ok, first, _html} = write(ctx)
      {:ok, second, _html} = write(ctx)

      text_form(first, ctx.section, "From the first tab.")
      text_form(second, ctx.section, "From the second tab.")

      assert %{text: "From the first tab."} = Sections.get_section(ctx.section.id)
      assert has_element?(second, "#section-saved-state", "another tab")

      second |> element("#section-saved-state button", "Load the saved text") |> render_click()
      text_form(second, ctx.section, "From the second tab, after loading.")

      assert %{text: "From the second tab, after loading."} = Sections.get_section(ctx.section.id)
    end

    test "the own tab's saves follow each other without a stale lock", ctx do
      {:ok, view, _html} = write(ctx)

      for text <- ["one", "one two", "one two three"], do: text_form(view, ctx.section, text)

      assert %{text: "one two three"} = Sections.get_section(ctx.section.id)
      refute has_element?(view, "#section-saved-state", "not saved")
    end

    test "tags are added and removed; the first stays the label", ctx do
      {:ok, view, _html} = write(ctx)
      render_hook(view, "w:section_tag_add", %{"section" => ctx.section.id, "value" => "A Book"})

      assert has_element?(view, "#section-editor [data-tag]", "a book")
      assert has_element?(view, "#section-editor h2", "leaves")

      [_leaves, book] = Sections.get_section(ctx.section.id).tags
      view |> element(~s|#section-editor [data-tag="#{book.id}"] button|) |> render_click()

      {:ok, fresh, _html} = write(ctx)
      refute has_element?(fresh, "#section-editor [data-tag]", "a book")
    end

    test "the agent flag clears with reworked and comes back", ctx do
      {:ok, view, _html} = write(ctx)
      view |> element("#section-editor button", "mark as agent text") |> render_click()
      assert Sections.get_section(ctx.section.id).agent_text
      assert has_element?(view, "#sections-list", "agent ⚠")

      view |> element("#section-editor button", "reworked") |> render_click()
      refute Sections.get_section(ctx.section.id).agent_text
    end

    test "add makes an empty section and opens it; move and delete", ctx do
      {:ok, view, _html} = write(ctx)
      view |> element("#sections-nav button", "+ add") |> render_click()

      [first, added] = Sections.list_for({:species, ctx.species.id})
      assert first.id == ctx.section.id
      assert added.text == ""

      assert_patch(
        view,
        Workbench.species_path(ctx.species.scientific_name, nil, write: true, section: added.id)
      )

      render_hook(view, "w:section_move", %{"section" => added.id, "direction" => "up"})
      assert [%{id: id} | _] = Sections.list_for({:species, ctx.species.id})
      assert id == added.id

      view |> element("#section-editor button", "Delete this section") |> render_click()
      assert has_element?(view, "#confirm-delete-section", "0 tags")
      view |> element("#confirm-delete-section button", "Keep") |> render_click()
      refute has_element?(view, "#confirm-delete-section")
    end

    test "deleting a section asks inline, then goes", ctx do
      {:ok, view, _html} = write(ctx)
      view |> element("#section-editor button", "Delete this section") |> render_click()
      view |> element("#confirm-delete-section button", "Delete") |> render_click()

      assert Sections.get_section(ctx.section.id) == nil
    end

    test "a new section from a material item, citing it", ctx do
      {:ok, view, _html} = write(ctx)
      render_hook(view, "wb:sheet_toggle", %{"key" => "leaf.shape"})

      view
      |> element(
        ~s|#fact-sheet [data-material="#{ctx.material.external_key}"] button|,
        "new section"
      )
      |> render_click()

      [_, made] = Sections.list_for({:species, ctx.species.id})
      assert made.text == ctx.material.text
      assert made.provenance == "from_material"

      assert [%{material_id: material_id}] =
               Citations.list_for(%{claims: [], sections: [made.id]})[{:section, made.id}]

      assert material_id == ctx.material.id
    end

    test "the preview is sanitized", ctx do
      {:ok, view, _html} = write(ctx)

      text_form(
        view,
        ctx.section,
        ~s|<script>alert(1)</script>\n\nA <img src="x" onerror="alert(2)"> and [a link](javascript:alert(3)).|
      )

      preview = view |> element("#section-preview") |> render()
      refute preview =~ "<script"
      refute preview =~ "onerror"
      refute preview =~ "javascript:"
    end

    test "another species' section or a missing one is refused", ctx do
      other = section_fixture(text: "Elsewhere.")
      {:ok, view, _html} = write(ctx)

      render_hook(view, "w:section_text", %{"section" => other.id, "text" => "hijacked"})
      render_hook(view, "w:section_delete", %{"section" => other.id})

      assert %{text: "Elsewhere."} = Sections.get_section(other.id)
    end
  end

  describe "citing into a section" do
    test "from the picker: a trait, a source's claim, material and an observation", ctx do
      {:ok, view, _html} = write(ctx)

      for {query, pick} <- [
            {"vestiture", "Oak Compendium"},
            {"obovate", ctx.flora.name},
            {"https://www.inaturalist.org/observations/77", "observation 77"}
          ] do
        render_hook(view, "wb:cite_picker", %{})
        view |> form("#cite-picker form", %{"q" => query}) |> render_change()
        view |> element("#cite-picker [data-cite-result]", pick) |> render_click()
        refute has_element?(view, "#cite-picker")
      end

      {:ok, fresh, _html} = write(ctx)
      assert has_element?(fresh, "#section-editor [data-citation]", "observation 77")
      assert has_element?(fresh, "#section-editor [data-citation]", ctx.flora.name)
      assert has_element?(fresh, "#section-editor [data-citation]", "Oak Compendium")
    end

    test "c on a focused item (as the page sends it), and a chip removes it", ctx do
      {:ok, view, _html} = write(ctx)

      render_hook(view, "w:cite", %{
        "target" => "section:#{ctx.section.id}",
        "cited" => "material:#{ctx.material.id}",
        "quote" => "hairy below",
        "hint" => 16
      })

      [citation] =
        Citations.list_for(%{claims: [], sections: [ctx.section.id]})[{:section, ctx.section.id}]

      assert %{quote: "hairy below", span_start: 16} = citation
      assert has_element?(view, "#sections-list", "· 1")

      view
      |> element(~s|#section-editor [data-citation="#{citation.id}"] button|)
      |> render_click()

      assert Citations.list_for(%{claims: [], sections: [ctx.section.id]}) == %{}
    end
  end

  describe "the fact sheet" do
    test "rows in the navigator's order, the conclusion first, sources where it has none", ctx do
      {:ok, view, _html} = write(ctx)

      assert has_element?(view, ~s|#fact-sheet [data-sheet-row="leaf.vestiture"]|, "hairy")
      assert has_element?(view, ~s|#fact-sheet [data-sheet-row="leaf.vestiture"]|, "no cite")

      assert has_element?(
               view,
               ~s|#fact-sheet [data-sheet-row="leaf.shape"]|,
               "sources only: obovate"
             )

      render_click(view, "wb:sheet_which", %{"which" => "mine"})
      refute has_element?(view, ~s|#fact-sheet [data-sheet-row="leaf.shape"]|)

      render_click(view, "wb:sheet_which", %{"which" => "all"})
      view |> form("#fact-sheet-filter", %{"filter" => "shape"}) |> render_change()
      refute has_element?(view, ~s|#fact-sheet [data-sheet-row="leaf.vestiture"]|)
    end

    test "a row opens in place to its sources, material and actions", ctx do
      {:ok, view, _html} = write(ctx)
      view |> element(~s|[data-sheet-row="leaf.shape"] button|) |> render_click()

      details = ~s|#fact-sheet [data-sheet-details="leaf.shape"]|
      assert has_element?(view, details, ctx.flora.name)
      assert has_element?(view, details <> " [data-material-text]", ctx.material.text)

      assert has_element?(
               view,
               details <> ~s| a[href="/workbench/#{ctx.species.scientific_name}?c=leaf.shape"]|,
               "open in the trait editor"
             )
    end
  end

  describe "the pinboard" do
    test "resolves this species' pins and drops the rest", ctx do
      other = claim_fixture(value_as_written: "elsewhere")
      {:ok, view, _html} = write(ctx)

      render_hook(view, "wb:pins", %{
        "refs" => [
          "claim:#{ctx.flora_claim.id}",
          "material:#{ctx.material.id}",
          "section:#{ctx.section.id}",
          "claim:#{other.id}",
          "nonsense"
        ]
      })

      assert has_element?(view, ~s|#pinboard [data-pinned="claim:#{ctx.flora_claim.id}"]|)
      assert has_element?(view, ~s|#pinboard [data-pinned="material:#{ctx.material.id}"]|)
      assert has_element?(view, ~s|#pinboard [data-pinned="section:#{ctx.section.id}"]|)
      refute has_element?(view, ~s|#pinboard [data-pinned="claim:#{other.id}"]|)
      refute has_element?(view, ~s|#pinboard [data-pinned="nonsense"]|)
    end
  end

  describe "the keys and the traits" do
    test "w toggles the writing view, keeping the selection and the section", ctx do
      path = Workbench.species_path(ctx.species.scientific_name, {:character, "leaf.shape"})
      {:ok, view, _html} = live(ctx.conn, path)
      assert has_element?(view, "#navigator", "Sections")

      render_hook(view, "wb:write", %{})

      assert_patch(
        view,
        Workbench.species_path(ctx.species.scientific_name, {:character, "leaf.shape"},
          write: true
        )
      )

      assert has_element?(view, "#section-editor")

      render_hook(view, "wb:write", %{})
      assert_patch(view, path)
      assert has_element?(view, "#trait-editor")
    end

    test "@ opens the picker into the open section; nothing open, nothing happens", ctx do
      {:ok, view, _html} = write(ctx)
      render_hook(view, "wb:cite_picker", %{})
      assert has_element?(view, "#cite-picker")
      render_hook(view, "wb:escape", %{})
      refute has_element?(view, "#cite-picker")

      {:ok, bare, _html} =
        live(ctx.conn, Workbench.species_path(ctx.species.scientific_name, nil))

      render_hook(bare, "wb:cite_picker", %{})
      refute has_element?(bare, "#cite-picker")
    end
  end

  describe "a taxon's sections" do
    setup ctx do
      tree = taxon_tree_fixture()
      section = section_fixture(taxon_id: tree.section.id, text: "An overview.")

      Map.merge(ctx, %{
        tree: tree,
        taxon_section: section,
        taxon_path: [tree.subgenus.name, tree.section.name]
      })
    end

    test "the main column writes them; no fact sheet", ctx do
      {:ok, view, _html} = live(ctx.conn, Workbench.taxon_path(ctx.taxon_path))

      assert has_element?(view, "#section-editor", "An overview.")
      refute has_element?(view, "#fact-sheet")
      assert has_element?(view, "#on-the-site")

      view
      |> form("#section-text-form", %{"text" => "A better overview."})
      |> render_change(%{"section" => ctx.taxon_section.id})

      assert %{text: "A better overview."} = Sections.get_section(ctx.taxon_section.id)

      view |> element("button", "+ add") |> render_click()
      assert length(Sections.list_for({:taxon, ctx.tree.section.id})) == 2
    end

    test "a species' section isn't the taxon page's to write", ctx do
      {:ok, view, _html} = live(ctx.conn, Workbench.taxon_path(ctx.taxon_path))
      render_hook(view, "w:section_text", %{"section" => ctx.section.id, "text" => "no"})
      render_hook(view, "w:note", %{"target" => "claim:#{ctx.conclusion.id}", "note" => "no"})

      assert %{text: "Leaves *obovate*."} = Sections.get_section(ctx.section.id)
      assert Oaks.Claims.get_claim(ctx.conclusion.id).note == nil
    end
  end
end
