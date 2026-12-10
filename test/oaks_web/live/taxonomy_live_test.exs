defmodule OaksWeb.TaxonomyLiveTest do
  @moduledoc """
  Tests for the TaxonomyLive LiveView.
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.AccountsFixtures
  import Oaks.SectionsFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures

  alias Oaks.Species

  # Two subgenera, each with a section of the same name, and a subsection
  # under the first:
  #
  #   q / q        alba, ×bebbiana
  #   q / q / st   stellata
  #   l / l        rubra, velutina
  #
  # Names carry a unique suffix so they can't clash with seeded taxa.
  setup do
    n = System.unique_integer([:positive])
    q = "Quercus#{n}"
    l = "Lobatae#{n}"
    st = "Stellatae#{n}"

    subgenus_q = taxon_fixture(name: q, level: "subgenus")
    section_q = taxon_fixture(name: q, level: "section", parent_id: subgenus_q.id)
    subgenus_l = taxon_fixture(name: l, level: "subgenus")
    section_l = taxon_fixture(name: l, level: "section", parent_id: subgenus_l.id)
    subsection = taxon_fixture(name: st, level: "subsection", parent_id: section_q.id)

    %{
      q: q,
      l: l,
      st: st,
      section_q: section_q,
      section_l: section_l,
      subsection: subsection,
      alba: species_fixture(scientific_name: "alba#{n}", taxon_id: section_q.id).scientific_name,
      stellata:
        species_fixture(scientific_name: "stellata#{n}", taxon_id: subsection.id).scientific_name,
      bebbiana:
        hybrid_fixture(scientific_name: "×bebbiana#{n}", taxon_id: section_q.id).scientific_name,
      rubra:
        species_fixture(scientific_name: "rubra#{n}", taxon_id: section_l.id).scientific_name,
      velutina:
        species_fixture(scientific_name: "velutina#{n}", taxon_id: section_l.id).scientific_name
    }
  end

  defp card(view, path), do: view |> element(~s(a.taxon-card[href="#{path}"])) |> render()

  describe "GET /taxonomy (genus level)" do
    test "renders taxonomy root page", %{conn: conn} do
      {:ok, _view, html} = live(conn, ~p"/taxonomy")
      assert html =~ "Quercus"
      assert html =~ "Genus"
    end

    test "shows subgenera as child taxa", %{conn: conn, l: l} do
      {:ok, _view, html} = live(conn, ~p"/taxonomy")
      assert html =~ "Subgenera"
      assert html =~ l
    end

    test "shows species counts on subgenus cards", %{conn: conn, q: q, l: l} do
      {:ok, view, _html} = live(conn, ~p"/taxonomy")
      assert card(view, "/taxonomy/#{q}") =~ "3 species"
      assert card(view, "/taxonomy/#{l}") =~ "2 species"
    end

    test "shows total species count in header", %{conn: conn} do
      {:ok, _view, html} = live(conn, ~p"/taxonomy")
      assert html =~ "#{Species.count()} species"
    end

    test "the taxonomy band holds only the genus, as the current taxon", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/taxonomy")
      assert has_element?(view, "#taxonomy-band [aria-current]", "Quercus")
      refute has_element?(view, "#taxonomy-band a")
    end

    test "subgenus cards link to drill-down pages", %{conn: conn, q: q, l: l} do
      {:ok, _view, html} = live(conn, ~p"/taxonomy")
      assert html =~ ~s(href="/taxonomy/#{q}")
      assert html =~ ~s(href="/taxonomy/#{l}")
    end
  end

  describe "subgenus level" do
    test "renders subgenus page", %{conn: conn, q: q} do
      {:ok, _view, html} = live(conn, ~p"/taxonomy/#{q}")
      assert html =~ q
      assert html =~ "Subgenus"
    end

    test "shows the path in the taxonomy band", %{conn: conn, q: q} do
      {:ok, view, _html} = live(conn, ~p"/taxonomy/#{q}")
      assert has_element?(view, ~s(#taxonomy-band a[href="/taxonomy"]), "Quercus")
      assert has_element?(view, "#taxonomy-band [aria-current]", "subg.")
      assert has_element?(view, "#taxonomy-band [aria-current]", q)
    end

    test "shows sections as child taxa", %{conn: conn, q: q} do
      {:ok, _view, html} = live(conn, ~p"/taxonomy/#{q}")
      assert html =~ "Sections"
    end
  end

  describe "section level" do
    test "renders section page with species", %{conn: conn, q: q, alba: alba} do
      {:ok, _view, html} = live(conn, ~p"/taxonomy/#{q}/#{q}")
      assert html =~ "Section"
      assert html =~ alba
    end

    test "shows hybrid species with multiply sign", %{conn: conn, q: q, bebbiana: bebbiana} do
      {:ok, _view, html} = live(conn, ~p"/taxonomy/#{q}/#{q}")
      "×" <> epithet = bebbiana
      assert html =~ "×"
      assert html =~ epithet
    end

    test "does not show species from deeper levels", %{conn: conn, q: q, stellata: stellata} do
      {:ok, _view, html} = live(conn, ~p"/taxonomy/#{q}/#{q}")
      # stellata is in the subsection, so it doesn't appear at section level
      refute html =~ stellata
    end

    test "species link to detail pages", %{conn: conn, q: q, alba: alba} do
      {:ok, _view, html} = live(conn, ~p"/taxonomy/#{q}/#{q}")
      assert html =~ ~s(href="/species/#{alba}")
    end

    test "shows subsections as child taxa", %{conn: conn, q: q, st: st} do
      {:ok, _view, html} = live(conn, ~p"/taxonomy/#{q}/#{q}")
      assert html =~ "Subsections"
      assert html =~ st
    end

    test "the taxonomy band shows the full ancestry", %{conn: conn, q: q} do
      {:ok, view, _html} = live(conn, ~p"/taxonomy/#{q}/#{q}")
      assert has_element?(view, ~s(#taxonomy-band a[href="/taxonomy"]), "Quercus")
      assert has_element?(view, ~s(#taxonomy-band a[href="/taxonomy/#{q}"]), "subg.")
      assert has_element?(view, "#taxonomy-band [aria-current]", "sect.")
    end
  end

  describe "the taxon's sections (docs/facts-expansion/workbench-v1-step5-show.md, section 6)" do
    test "show in place of its content, each after the first under its label", ctx do
      %{conn: conn, q: q, section_q: section} = ctx

      {:ok, _} =
        Oaks.Taxonomy.update_taxon(editor_scope_fixture(), section, %{content: "Old text."})

      first = section_fixture(taxon_id: section.id, text: "Leaves **lobed**.")
      section_tag_fixture(section_id: first.id, tag: "overview")
      section_fixture(taxon_id: section.id, text: " ")
      second = section_fixture(taxon_id: section.id, text: "Acorns biennial.")
      section_tag_fixture(section_id: second.id, tag: "acorns")

      {:ok, view, html} = live(conn, ~p"/taxonomy/#{q}/#{q}")

      assert has_element?(view, "#taxon-about h2", "About this section")
      assert has_element?(view, "#taxon-about h2 small", "Updated #{Date.utc_today()}")
      assert has_element?(view, "#taxon-about .oc-prose strong", "lobed")
      assert has_element?(view, "#taxon-about h3", "Acorns")
      refute has_element?(view, "#taxon-about h3", "Overview")
      assert has_element?(view, "#taxon-about .oc-prose", "Acorns biennial.")
      refute html =~ "Old text."
    end

    test "a taxon with content but no sections has no About section", ctx do
      {:ok, _} =
        Oaks.Taxonomy.update_taxon(editor_scope_fixture(), ctx.section_l, %{content: "Old text."})

      {:ok, view, html} = live(ctx.conn, ~p"/taxonomy/#{ctx.l}/#{ctx.l}")

      refute has_element?(view, "#taxon-about")
      refute html =~ "Old text."
      refute html =~ "About this"
    end
  end

  describe "subsection level" do
    test "renders subsection page with species", %{conn: conn} = ctx do
      {:ok, _view, html} = live(conn, ~p"/taxonomy/#{ctx.q}/#{ctx.q}/#{ctx.st}")
      assert html =~ ctx.st
      assert html =~ "Subsection"
      assert html =~ ctx.stellata
    end
  end

  describe "a section without subsections" do
    test "shows its species", %{conn: conn, l: l, rubra: rubra, velutina: velutina} do
      {:ok, _view, html} = live(conn, ~p"/taxonomy/#{l}/#{l}")
      assert html =~ rubra
      assert html =~ velutina
    end
  end

  describe "invalid paths" do
    test "a nonexistent taxon is a 404 with the not-found page", %{conn: conn} do
      {404, _headers, html} = assert_error_sent 404, fn -> get(conn, "/taxonomy/Nonexistent") end

      assert html =~ "<title>Taxon not found · Oak Compendium</title>"
      assert html =~ ~r{<h1>\s*Taxon not found\s*</h1>}
      assert html =~ "/taxonomy/Nonexistent"
      assert html =~ ~r{<a href="/taxonomy" class="oc-btn">\s*Taxonomy\s*</a>}
      assert_raise OaksWeb.NotFoundError, fn -> live(conn, "/taxonomy/Nonexistent") end
    end

    test "a path too deep is a 404", %{conn: conn} do
      {404, _headers, html} = assert_error_sent 404, fn -> get(conn, "/taxonomy/a/b/c/d/e") end
      assert html =~ ~r{<h1>\s*Taxon not found\s*</h1>}
    end
  end

  describe "navigation" do
    test "clicking a subgenus card navigates to subgenus page", %{conn: conn, q: q} do
      {:ok, view, _html} = live(conn, ~p"/taxonomy")
      path = "/taxonomy/#{q}"

      # Clicking navigate links between separate live routes triggers a redirect
      {:error, {:live_redirect, %{to: ^path}}} =
        view
        |> element(~s(a[href="#{path}"]))
        |> render_click()
    end
  end

  describe "Open in workbench" do
    test "links an editor to the taxon's workspace", %{conn: conn} = ctx do
      conn = log_in_user(conn, user_fixture())

      {:ok, view, _html} = live(conn, ~p"/taxonomy")

      assert has_element?(
               view,
               ~s(#taxon-edit-menu #open-in-workbench-btn[href="/workbench/taxa"]),
               "Open in workbench"
             )

      {:ok, view, _html} = live(conn, ~p"/taxonomy/#{ctx.q}/#{ctx.q}/#{ctx.st}")

      assert has_element?(
               view,
               ~s(#taxon-edit-menu #open-in-workbench-btn[href="/workbench/taxa/#{ctx.q}/#{ctx.q}/#{ctx.st}"])
             )
    end

    test "is not there for a visitor", %{conn: conn} = ctx do
      {:ok, view, _html} = live(conn, ~p"/taxonomy/#{ctx.q}")
      refute has_element?(view, "a[href^='/workbench']")
    end
  end

  describe "editing" do
    test "an editor's Edit menu has only Open in workbench, and cards have none",
         %{conn: conn} = ctx do
      conn = log_in_user(conn, user_fixture())

      for path <- [~p"/taxonomy", ~p"/taxonomy/#{ctx.q}/#{ctx.q}"] do
        {:ok, view, _html} = live(conn, path)

        assert has_element?(view, "#taxon-edit-menu #open-in-workbench-btn")
        refute has_element?(view, "#taxon-edit-menu li:nth-child(2)")

        for removed <- ~w(#create-taxon-btn #edit-taxon-btn #delete-taxon-btn),
            do: refute(has_element?(view, removed))

        refute has_element?(view, ".taxon-index .oc-edit-menu")
      end
    end

    test "the delete events are gone, and so are the old editing routes", %{conn: conn} = ctx do
      refute function_exported?(OaksWeb.TaxonomyLive, :handle_event, 3)

      conn = log_in_user(conn, user_fixture())
      assert_raise OaksWeb.NotFoundError, fn -> live(conn, "/taxonomy/new") end

      for path <- ["/taxonomy/new", "/taxonomy/#{ctx.section_q.id}/edit"],
          do: assert_error_sent(404, fn -> get(conn, path) end)
    end
  end

  describe "complex directly under a section" do
    test "is listed on the section page and browsable", %{conn: conn} = ctx do
      group = "velutina-group#{ctx.l}"
      complex = taxon_fixture(name: group, level: "complex", parent_id: ctx.section_l.id)

      Oaks.Species.get_species_by_name(ctx.velutina)
      |> Ecto.Changeset.change(taxon_id: complex.id)
      |> Oaks.Repo.update!()

      {:ok, _view, html} = live(conn, ~p"/taxonomy/#{ctx.l}/#{ctx.l}")
      assert html =~ group
      assert html =~ "Complexes"

      # The complex is found: a path naming no taxon would raise (a 404).
      {:ok, _view, html} = live(conn, ~p"/taxonomy/#{ctx.l}/#{ctx.l}/#{group}")
      assert html =~ ctx.velutina
    end

    test "names the complex for its species, Q. abbreviated", %{conn: conn} = ctx do
      group = "velutina-group#{ctx.l}"
      taxon_fixture(name: group, level: "complex", parent_id: ctx.section_l.id)

      {:ok, view, _html} = live(conn, ~p"/taxonomy/#{ctx.l}/#{ctx.l}")
      assert has_element?(view, ".taxon-card .oc-sci-title .oc-sci-g", "Q.")
      assert has_element?(view, ".taxon-card .oc-sci-e", group)

      {:ok, view, _html} = live(conn, ~p"/taxonomy/#{ctx.l}/#{ctx.l}/#{group}")
      assert has_element?(view, "#taxon-title h1 .oc-sci-display .oc-sci-g", "Q.")
      assert has_element?(view, "#taxonomy-band [aria-current] .oc-sci-g", "Q.")
      assert has_element?(view, "#taxonomy-band [aria-current] .oc-band-rk", "complex")
      assert page_title(view) =~ "Q. #{group}"
    end
  end
end
