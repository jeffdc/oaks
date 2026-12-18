defmodule OaksWeb.Workbench.SitePaletteTest do
  @moduledoc """
  The workbench's palette over the public site's pages: logged out there
  is none, and a forged event neither opens it nor crashes the page;
  logged in, `S` (its hook) and the Editor menu open it, scoped to the
  page's species or taxon, and every choice leaves for the workbench,
  where the index opens an observation to add (`?add=`) and a material
  with no page of its own (`?material=`) in their dialogs.
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.INaturalistFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures

  alias OaksWeb.Workbench

  @moduletag :capture_log

  setup do
    tree = taxon_tree_fixture()
    species = species_fixture(taxon_id: tree.subsection.id)
    %{tree: tree, species: species}
  end

  defp species_page(species), do: ~p"/species/#{species.scientific_name}"

  defp open_palette(view) do
    render_hook(view, "wb:palette", %{})
    assert has_element?(view, "#palette [data-palette-input]")
  end

  defp search(view, query), do: view |> element("#palette form") |> render_change(%{q: query})

  defp choose(view, peek \\ false),
    do: view |> with_target("#palette") |> render_hook("choose", %{"peek" => peek})

  describe "logged out" do
    test "no page offers the palette, and a forged event opens nothing", %{
      conn: conn,
      species: species
    } do
      for path <- [~p"/", ~p"/species", species_page(species), ~p"/taxonomy"] do
        {:ok, view, _html} = live(conn, path)

        refute has_element?(view, "#site-palette-keys")
        refute has_element?(view, ~s|[phx-click="wb:palette"]|)

        render_hook(view, "wb:palette", %{})
        refute has_element?(view, "#palette")
        render_hook(view, "wb:escape", %{})
        assert render(view) =~ "Oak Compendium"
      end
    end
  end

  describe "logged in" do
    setup :register_and_log_in_user

    test "every page has its keys and the Editor menu's item, and Esc closes it", %{
      conn: conn,
      species: species
    } do
      for path <- [~p"/", ~p"/species", species_page(species), ~p"/taxonomy", ~p"/about"] do
        {:ok, view, _html} = live(conn, path)

        assert has_element?(view, "#site-palette-keys[phx-hook=SitePaletteKeys]")
        refute has_element?(view, "#palette")

        view |> element(~s|#editor-menu [phx-click="wb:palette"]|) |> render_click()
        assert has_element?(view, "#palette [data-palette-input]")

        render_hook(view, "wb:escape", %{})
        refute has_element?(view, "#palette")
      end
    end

    test "a choice goes to the workbench, Shift+Enter too, and the key line has no peek", %{
      conn: conn,
      tree: tree
    } do
      {:ok, view, _html} = live(conn, ~p"/about")
      open_palette(view)
      refute render(view) =~ "⇧Enter"

      assert search(view, tree.subsection.name) =~ "Go to"
      choose(view, true)

      assert_redirect(
        view,
        Workbench.taxon_path([tree.subgenus.name, tree.section.name, tree.subsection.name])
      )
    end

    test "a species page scopes it to its species", %{conn: conn, species: species} do
      {:ok, view, _html} = live(conn, species_page(species))
      open_palette(view)

      assert has_element?(view, "#palette", "In #{species.scientific_name}")
      choose(view)

      assert_redirect(view, Workbench.species_path(species.scientific_name, nil))
    end

    test "a taxon page scopes it to its taxon, the genus page to everywhere", %{
      conn: conn,
      tree: tree
    } do
      {:ok, view, _html} = live(conn, ~p"/taxonomy/#{[tree.subgenus.name, tree.section.name]}")
      open_palette(view)
      assert has_element?(view, "#palette", "In section #{tree.section.name}")

      {:ok, view, _html} = live(conn, ~p"/taxonomy")
      open_palette(view)
      assert has_element?(view, "#palette", "Everywhere")
    end

    test "an observation to add opens the workbench's add dialog", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/about")
      open_palette(view)

      assert search(view, "https://www.inaturalist.org/observations/900003") =~ "Add iNat 900003"
      choose(view)
      assert_redirect(view, Workbench.add_observation_path(900_003))

      {:ok, view, _html} = live(conn, ~p"/about")
      open_palette(view)
      assert search(view, "add obs") =~ "Add observation…"
      choose(view)
      assert_redirect(view, Workbench.add_observation_path(nil))
    end

    test "a material with no page opens the workbench's material dialog", %{conn: conn} do
      material = material_fixture(text: "An unlinked zqpalette note.")
      {:ok, view, _html} = live(conn, ~p"/about")
      open_palette(view)

      assert search(view, "zqpalette") =~ "linked to nothing yet"
      choose(view)

      assert_redirect(view, Workbench.material_dialog_path(material.id))
    end
  end

  describe "the workbench index's dialogs" do
    setup :register_and_log_in_user

    test "?add= opens the add dialog on its field, or fetches the observation once", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, Workbench.add_observation_path(nil))
      assert has_element?(view, "#observation-add-dialog #observation-add-input")

      {:ok, view, _html} = live(conn, ~p"/workbench?add=nonsense")
      assert has_element?(view, "#observation-add-dialog #observation-add-input")

      stub_api(fn
        "/v1/observations/" <> _id, _params -> results_json([observation_raw(900_003)])
        "/v1/controlled_terms", _params -> controlled_terms_json()
      end)

      {:ok, view, _html} = live(conn, Workbench.add_observation_path(900_003))
      render_async(view)

      assert has_element?(view, "#observation-add-preview")

      assert Enum.count(inat_requests(), &match?({"/v1/observations/" <> _, _}, &1)) == 1
    end

    test "?material= opens the material in its dialog; an unknown one opens nothing", %{
      conn: conn
    } do
      material = material_fixture(text: "A note for the dialog.")

      {:ok, view, _html} = live(conn, Workbench.material_dialog_path(material.id))
      assert has_element?(view, "#material-dialog", "A note for the dialog.")

      render_hook(view, "wb:escape", %{})
      refute has_element?(view, "#material-dialog")

      {:ok, view, _html} = live(conn, ~p"/workbench?material=0")
      refute has_element?(view, "#material-dialog")
    end
  end
end
