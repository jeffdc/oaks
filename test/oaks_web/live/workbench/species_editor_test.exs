defmodule OaksWeb.Workbench.SpeciesEditorTest do
  @moduledoc """
  The species record and each source's site text in the workbench
  (docs/facts-expansion/workbench-editing-step1.md, section 8): each change
  sent as the page sends it, then a fresh mount shows it saved.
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

  alias Oaks.Repo
  alias Oaks.Sources.SpeciesSource
  alias Oaks.Species
  alias OaksWeb.Workbench

  setup :register_and_log_in_user

  setup do
    [p1, p2, p3] = for _ <- 1..3, do: species_fixture()
    hybrid = hybrid_fixture(parent1_id: p1.id, parent2_id: p2.id, synonyms: ["old name"])
    flora = source_fixture(name: "Flora #{System.unique_integer([:positive])}", kind: "flora")
    species_source_fixture(hybrid, flora, leaves: "Leaves glabrous.", local_names: ["an oak"])
    %{p1: p1, p2: p2, p3: p3, hybrid: hybrid, flora: flora}
  end

  defp open(conn, species, entry, opts \\ []),
    do: live(conn, Workbench.species_path(species.scientific_name, {:entry, entry}, opts))

  defp fresh(species), do: Species.get_species_with_parents(species.scientific_name)

  describe "the record" do
    test "author, status and placement save as they change", %{conn: conn, hybrid: hybrid} do
      section = taxon_fixture(level: "section", parent_id: taxon_fixture(level: "subgenus").id)
      {:ok, view, _html} = open(conn, hybrid, "names")

      view
      |> form("#species-author-form", %{"field" => "author", "value" => "Sarg."})
      |> render_change()

      view
      |> form("#species-status-form", %{"field" => "conservation_status", "value" => "VU"})
      |> render_change()

      view
      |> form("#species-placement-form", %{"field" => "taxon_id", "value" => section.id})
      |> render_change()

      assert %{author: "Sarg.", conservation_status: "VU", taxon_id: taxon_id} = fresh(hybrid)
      assert taxon_id == section.id

      {:ok, view, _html} = open(conn, hybrid, "names")
      assert has_element?(view, "#species-author[value='Sarg.']")
    end

    test "a rename keeps the old name as a synonym and moves the page", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.hybrid, "names")
      new_name = "×renamed#{System.unique_integer([:positive])}"

      view
      |> form("#species-name", %{"species" => %{"scientific_name" => new_name}})
      |> render_submit()

      assert_patch(view, Workbench.species_path(new_name, {:entry, "names"}))
      assert ctx.hybrid.scientific_name in Species.synonyms(Species.get_species_by_name(new_name))
    end

    test "the name form's errors show under their fields and save nothing", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.hybrid, "names")

      for {species, field} <- [
            {%{"parent2_name" => "no such oak"}, "parent2_name"},
            {%{"parent2_name" => ctx.hybrid.scientific_name}, "parent2_name"},
            {%{"is_hybrid" => "false"}, "is_hybrid"}
          ] do
        view |> form("#species-name", %{"species" => species}) |> render_submit()
        assert has_element?(view, ~s|[data-field-error="#{field}"]|), field
      end

      assert %{parent2_id: p2_id, is_hybrid: true} = fresh(ctx.hybrid)
      assert p2_id == ctx.p2.id
    end

    test "a hybrid's parents change, but not one a relative value names", %{conn: conn} = ctx do
      claim = claim_fixture(species_id: ctx.hybrid.id, character_id: character_fixture().id)

      claim_value_fixture(
        claim_id: claim.id,
        kind: "relative",
        relation: "like_parent",
        relative_to_id: ctx.p1.id
      )

      {:ok, view, _html} = open(conn, ctx.hybrid, "names")

      view
      |> form("#species-name", %{"species" => %{"parent2_name" => ctx.p3.scientific_name}})
      |> render_submit()

      assert fresh(ctx.hybrid).parent2_id == ctx.p3.id

      view
      |> form("#species-name", %{"species" => %{"parent1_name" => ctx.p3.scientific_name}})
      |> render_submit()

      assert has_element?(view, ~s|[data-field-error="parent1_name"]|, "relative to")
      assert fresh(ctx.hybrid).parent1_id == ctx.p1.id
    end

    test "synonyms and external links save with their buttons", %{conn: conn, hybrid: hybrid} do
      {:ok, view, _html} = open(conn, hybrid, "names")

      view |> form("#species-synonyms", %{"synonyms" => "first, second"}) |> render_submit()
      assert Species.synonyms(hybrid.id) == ["first", "second"]

      view
      |> form("#species-links", %{
        "links" => %{
          "0" => %{"name" => "FNA", "url" => "https://example.com/fna", "source" => ""}
        }
      })
      |> render_submit()

      assert [%{name: "FNA", url: "https://example.com/fna", source: nil}] =
               fresh(hybrid).external_links

      view
      |> form("#species-links", %{
        "links" => %{
          "0" => %{"remove" => "true"},
          "1" => %{"name" => "Bad", "url" => "ftp://example.com"}
        }
      })
      |> render_submit()

      assert has_element?(view, ~s|[data-field-error="external_links"]|, "link 1: url")
      assert [%{name: "FNA"}] = fresh(hybrid).external_links

      view
      |> form("#species-links", %{"links" => %{"0" => %{"remove" => "true"}}})
      |> render_submit()

      assert fresh(hybrid).external_links == []
    end

    test "delete names what goes with it, and leaves for the index", %{conn: conn} = ctx do
      scope = Oaks.ImagesFixtures.editor_scope()
      observation = Oaks.ImagesFixtures.observation()

      for photo <- observation.photos,
          do: Oaks.ImagesFixtures.import_photo(ctx.hybrid, observation, scope, photo)

      {:ok, view, _html} = open(conn, ctx.hybrid, "names")
      render_click(view, "wb:confirm", %{"what" => "species_delete"})

      assert has_element?(
               view,
               "#confirm-species-delete",
               "with its 2 photos, 1 source's data, 1 synonym"
             )

      view |> element("#confirm-species-delete button", "Delete") |> render_click()
      assert_redirect(view, ~p"/workbench")
      refute Species.get_species_by_name(ctx.hybrid.scientific_name)
    end

    test "a species that can't go says why", %{conn: conn} = ctx do
      material_link_fixture(species_id: ctx.p1.id)
      {:ok, view, _html} = open(conn, ctx.p1, "names")
      render_click(view, "wb:confirm", %{"what" => "species_delete"})

      assert has_element?(view, "#confirm-species-delete", "is a parent of")
      assert has_element?(view, "#confirm-species-delete", "has material linked to it")
      refute has_element?(view, "#confirm-species-delete button", "Delete")
    end

    test "another tab follows a rename, and leaves after a delete", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.hybrid, "names")
      {:ok, other, _html} = open(conn, ctx.hybrid, "text")
      new_name = "×moved#{System.unique_integer([:positive])}"

      view
      |> form("#species-name", %{"species" => %{"scientific_name" => new_name}})
      |> render_submit()

      assert_patch(other, Workbench.species_path(new_name, {:entry, "text"}))

      view |> element("button", "Delete this hybrid") |> render_click()
      view |> element("#confirm-species-delete button", "Delete") |> render_click()

      assert_redirect(other, ~p"/workbench")
    end
  end

  describe "new species" do
    test "is made from the index and opens on its names", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/workbench?new=1")
      name = unique_species_name()

      view
      |> form("#new-species-form", %{"species" => %{"scientific_name" => name}})
      |> render_submit()

      assert_redirect(view, Workbench.species_path(name, {:entry, "names"}))
      assert %{taxon_id: genus} = Species.get_species_by_name(name)
      assert genus == genus_id()
    end

    test "shows its errors, and opens from the button", %{conn: conn, p1: p1} do
      {:ok, view, _html} = live(conn, ~p"/workbench")
      refute has_element?(view, "#new-species-form")
      view |> element("button", "+ New species") |> render_click()

      view
      |> form("#new-species-form", %{"species" => %{"scientific_name" => p1.scientific_name}})
      |> render_submit()

      assert has_element?(view, ~s|[data-field-error="scientific_name"]|)
    end

    test "the Editor menu, species list and search link to it", %{conn: conn} do
      for path <- [~p"/", ~p"/species", ~p"/search?q=alba"] do
        {:ok, view, _html} = live(conn, path)
        assert has_element?(view, ~s|a[href="/workbench?new=1"]|), path
      end
    end
  end

  describe "source text" do
    test "a field saves alone; URL and preferred too", %{conn: conn} = ctx do
      other = source_fixture()
      row = species_source_fixture(ctx.hybrid, other, is_preferred: true)
      {:ok, view, _html} = open(conn, ctx.hybrid, "text")
      flora = "#text-#{ctx.flora.id}"

      view
      |> form("#{flora}-bark-form", %{
        "source" => ctx.flora.id,
        "field" => "bark",
        "value" => "Bark gray."
      })
      |> render_change()

      view
      |> form("#{flora}-url-form", %{
        "source" => ctx.flora.id,
        "field" => "url",
        "value" => "https://example.com/x"
      })
      |> render_change()

      view
      |> form("#{flora}-preferred-form", %{
        "source" => ctx.flora.id,
        "field" => "is_preferred",
        "value" => "true"
      })
      |> render_change()

      saved = Repo.get_by!(SpeciesSource, species_id: ctx.hybrid.id, source_id: ctx.flora.id)

      assert %{
               bark: "Bark gray.",
               leaves: "Leaves glabrous.",
               url: "https://example.com/x",
               is_preferred: true
             } =
               saved

      refute Repo.get!(SpeciesSource, row.id).is_preferred

      view
      |> form("#{flora}-url-form", %{
        "source" => ctx.flora.id,
        "field" => "url",
        "value" => "not a url"
      })
      |> render_change()

      assert has_element?(view, ~s|[data-field-error="text-#{ctx.flora.id}-url"]|)
    end

    test "common names save in order", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.hybrid, "text")

      view
      |> form("#text-#{ctx.flora.id}-names", %{
        "source" => ctx.flora.id,
        "names" => "laurel oak, swamp oak"
      })
      |> render_submit()

      assert ["laurel oak", "swamp oak"] =
               ctx.hybrid.id |> Species.source_common_names(ctx.flora.id) |> Enum.map(& &1.name)
    end

    test "a source's data is added, then deleted with its common names, its claims kept",
         %{conn: conn} = ctx do
      oc = oak_compendium_fixture()
      sibley = source_fixture(name: "Sibley #{System.unique_integer([:positive])}")
      {:ok, view, _html} = open(conn, ctx.hybrid, "text")

      refute has_element?(view, "#add-source-text-source option[value='#{oc.id}']")
      view |> form("#add-source-text", %{"source" => sibley.id}) |> render_submit()
      assert has_element?(view, "#text-#{sibley.id}")

      claim = claim_fixture(species_id: ctx.hybrid.id, source_id: ctx.flora.id)
      render_click(view, "wb:confirm", %{"what" => "text_delete", "source" => "#{ctx.flora.id}"})
      assert has_element?(view, "#confirm-text-delete-#{ctx.flora.id}", "1 common name")

      view |> element("#confirm-text-delete-#{ctx.flora.id} button", "Delete") |> render_click()

      refute Repo.get_by(SpeciesSource, species_id: ctx.hybrid.id, source_id: ctx.flora.id)
      assert Species.source_common_names(ctx.hybrid.id, ctx.flora.id) == []
      assert Oaks.Claims.get_claim(claim.id)
    end

    test "Oak Compendium's text is read-only; its names and URL aren't", %{conn: conn} = ctx do
      oc = oak_compendium_fixture()
      species_source_fixture(ctx.hybrid, oc, leaves: "Jeff's words.")
      {:ok, view, _html} = open(conn, ctx.hybrid, "text")

      assert has_element?(view, "#text-#{oc.id}", "Jeff's words.")
      refute has_element?(view, "#text-#{oc.id}-leaves-form")
      refute has_element?(view, "#text-#{oc.id} button", "Delete")
      assert has_element?(view, "#text-#{oc.id}-names")

      render_hook(view, "w:text", %{"source" => oc.id, "field" => "leaves", "value" => "changed"})

      assert has_element?(
               view,
               ~s|[data-field-error="text-#{oc.id}-leaves"]|,
               "written as sections"
             )

      assert Repo.get_by!(SpeciesSource, species_id: ctx.hybrid.id, source_id: oc.id).leaves ==
               "Jeff's words."
    end

    test "a description's edit opens its source's row", %{conn: conn} = ctx do
      leaf = part_fixture(key: "leaf", name: "leaf", position: 0)
      character_fixture(key: "leaf.shape", label: "shape", part_id: leaf.id)

      {:ok, view, _html} =
        live(conn, Workbench.species_path(ctx.hybrid.scientific_name, {:part, "leaf"}))

      assert has_element?(view, ~s|[data-edit-text][href$="#text-#{ctx.flora.id}-leaves"]|)
      view |> element("[data-edit-text]") |> render_click()

      assert_patch(
        view,
        Workbench.species_path(ctx.hybrid.scientific_name, {:entry, "text"}, source: ctx.flora.id)
      )

      assert has_element?(view, "#text-#{ctx.flora.id}.border-pencil")
    end
  end

  describe "the switch (docs/facts-expansion/workbench-v1-step5-show.md, section 5)" do
    setup ctx do
      oc = oak_compendium_fixture()
      section_fixture(species_id: ctx.hybrid.id, text: "Our leaves.")
      claim = conclusion_fixture(species_id: ctx.hybrid.id, character_id: character_fixture().id)
      claim_value_fixture(claim_id: claim.id, kind: "relative", relation: "intermediate")
      %{oc: oc}
    end

    defp row(species, source),
      do: Repo.get_by(SpeciesSource, species_id: species.id, source_id: source.id)

    test "to Oak Compendium makes its row when missing, asks first, and back", ctx do
      %{conn: conn, hybrid: hybrid, flora: flora, oc: oc} = ctx
      name = hybrid.scientific_name
      {:ok, view, _html} = open(conn, hybrid, "text")
      {:ok, other, _html} = open(conn, hybrid, "names")

      assert has_element?(view, "#on-site b", flora.name)

      assert has_element?(
               view,
               ~s|#on-site a[href="/species/#{URI.encode(name)}"]|,
               "public page"
             )

      assert has_element?(
               view,
               ~s|#preview-link[href="/species/#{URI.encode(name)}?preview=1"][target=_blank]|
             )

      # Keep, or Esc, keeps.
      view |> element("#switch-to-oak-compendium") |> render_click()
      view |> element("#confirm-switch button", "Keep") |> render_click()
      refute has_element?(view, "#confirm-switch")
      view |> element("#switch-to-oak-compendium") |> render_click()
      render_hook(view, "wb:escape", %{})
      refute has_element?(view, "#confirm-switch")
      refute row(hybrid, oc)

      view |> element("#switch-to-oak-compendium") |> render_click()

      assert has_element?(
               view,
               "#confirm-switch",
               "Oak Compendium's entry goes public now: its 1 section and 1 trait, " <>
                 "in place of #{flora.name}'s text as the first tab."
             )

      view |> element("#confirm-switch button", "Confirm") |> render_click()

      assert %{is_preferred: true, leaves: nil, url: nil} = row(hybrid, oc)
      refute row(hybrid, flora).is_preferred
      assert has_element?(view, "#on-site b", "Oak Compendium")
      refute has_element?(view, "#preview-link")
      refute has_element?(view, "#confirm-switch")
      # The other tab follows.
      assert has_element?(other, "#on-site b", "Oak Compendium")

      view |> form("#switch-back", %{"to" => flora.id}) |> render_submit()

      assert has_element?(
               view,
               "#confirm-switch",
               "Oak Compendium's entry leaves the site; #{flora.name}'s text shows first."
             )

      view |> element("#confirm-switch button", "Confirm") |> render_click()

      assert row(hybrid, flora).is_preferred
      refute row(hybrid, oc).is_preferred
      assert has_element?(view, "#on-site b", flora.name)
      assert has_element?(other, "#switch-to-oak-compendium")
    end

    test "an empty entry says so, and a species with no other source can't switch back", ctx do
      %{conn: conn, oc: oc} = ctx
      species = species_fixture()
      {:ok, view, _html} = open(conn, species, "text")

      assert has_element?(view, "#on-site", "no source yet")
      view |> element("#switch-to-oak-compendium") |> render_click()

      assert has_element?(
               view,
               "#confirm-switch",
               "Oak Compendium's entry goes public now, with no sections or traits yet."
             )

      view |> element("#confirm-switch button", "Confirm") |> render_click()
      assert row(species, oc).is_preferred
      assert has_element?(view, "#on-site b", "Oak Compendium")
      refute has_element?(view, "#switch-back")
    end
  end
end
