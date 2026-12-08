defmodule OaksWeb.WorkbenchLiveTest do
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias OaksWeb.Workbench
  alias OaksWeb.Workbench.Keys

  doctest OaksWeb.Workbench
  doctest OaksWeb.Workbench.Palette

  setup do
    leaf = part_fixture(key: "leaf", name: "leaf", position: 0)
    lower = part_fixture(key: "leaf.lower-surface", name: "lower surface", parent_id: leaf.id)

    character_fixture(
      key: "leaf.lower-surface.domatia",
      label: "lower surface: domatia",
      part_id: lower.id
    )

    tree = taxon_tree_fixture()
    species = species_fixture(taxon_id: tree.subsection.id, author: "L.")
    source = source_fixture(name: "Flora #{System.unique_integer([:positive])}", kind: "flora")

    species_source_fixture(species, source,
      leaves: "Leaves with tufts in the vein axils.",
      range: "Coastal plain.",
      url: "https://example.org/flora"
    )

    %{species: species, source: source, tree: tree}
  end

  describe "logged out" do
    test "every workbench route goes to the login page", %{
      conn: conn,
      species: species,
      tree: tree
    } do
      for path <- [
            ~p"/workbench",
            ~p"/workbench/taxa",
            Workbench.taxon_path([tree.subgenus.name]),
            Workbench.species_path(species.scientific_name, {:part, "leaf"})
          ] do
        assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(conn, path)
        assert redirected_to(get(conn, path)) == ~p"/users/log-in"
      end
    end
  end

  describe "the index" do
    setup :register_and_log_in_user

    test "shows the species worked on by default, all on the toggle", %{
      conn: conn,
      species: species
    } do
      mine = species_fixture()
      species_source_fixture(mine, oak_compendium_fixture(), leaves: "Jeff's leaves.")

      {:ok, view, html} = live(conn, ~p"/workbench")
      assert html =~ mine.scientific_name
      refute html =~ species.scientific_name

      html = view |> element(~s|button[phx-value-which="all"]|) |> render_click()
      assert html =~ mine.scientific_name
      assert html =~ species.scientific_name

      html = view |> element("#species-filter") |> render_change(%{filter: "zz-no-such-name"})
      refute html =~ mine.scientific_name
    end

    test "lists the species recently opened in this browser, known ones only", %{
      conn: conn,
      species: species
    } do
      {:ok, view, _html} = live(conn, ~p"/workbench")
      refute has_element?(view, "#recent")

      render_hook(view, "wb:recent", %{"names" => ["no-such-species", species.scientific_name]})

      assert has_element?(view, "#recent", species.scientific_name)
      refute has_element?(view, "#recent", "no-such-species")
    end

    test "lists the higher taxa", %{conn: conn, tree: tree} do
      {:ok, _view, html} = live(conn, ~p"/workbench")
      assert html =~ tree.subsection.name
    end
  end

  describe "a species" do
    setup :register_and_log_in_user

    test "renders the navigator with markers and the header", %{
      conn: conn,
      species: species,
      tree: tree
    } do
      {:ok, view, _html} = live(conn, Workbench.species_path(species.scientific_name, nil))
      view |> element(~s|button[phx-value-show="all"]|) |> render_click()

      assert has_element?(view, ~s|#navigator a[href$="p=leaf"]|, "◐")
      assert has_element?(view, ~s|#navigator a[href$="c=leaf.lower-surface.domatia"]|, "○")
      assert has_element?(view, "header", tree.subsection.name)

      assert has_element?(
               view,
               ~s|#references a[href="https://www.inaturalist.org/taxa/Quercus-#{species.scientific_name}"]|
             )
    end

    test "the navigator shows what has data by default, and all or empty on request", %{
      conn: conn,
      species: species
    } do
      {:ok, view, _html} = live(conn, Workbench.species_path(species.scientific_name, nil))

      assert has_element?(view, ~s|#navigator a[href$="p=leaf"]|)
      refute has_element?(view, ~s|#navigator a[href$="c=leaf.lower-surface.domatia"]|)

      view |> element(~s|button[phx-value-show="all"]|) |> render_click()
      assert has_element?(view, ~s|#navigator a[href$="c=leaf.lower-surface.domatia"]|)

      view |> element(~s|button[phx-value-show="empty"]|) |> render_click()
      assert has_element?(view, ~s|#navigator a[href$="c=leaf.lower-surface.domatia"]|)
    end

    test "marks a character on an advanced property", %{conn: conn, species: species} do
      lower =
        Oaks.Vocabulary.tree()
        |> Oaks.Workbench.outline()
        |> Enum.find(&(&1.key == "leaf.lower-surface"))

      advanced = property_fixture(advanced: true)

      character_fixture(
        key: "leaf.lower-surface.trichome-type",
        label: "lower surface: trichome type",
        part_id: lower.item.id,
        property_id: advanced.id
      )

      {:ok, view, _html} = live(conn, Workbench.species_path(species.scientific_name, nil))
      view |> element(~s|button[phx-value-show="all"]|) |> render_click()

      assert has_element?(view, ~s|#navigator a[href$="trichome-type"]|, "(advanced)")
      refute has_element?(view, ~s|#navigator a[href$="domatia"]|, "(advanced)")
    end

    test "has data opens the parts the selection is in", %{conn: conn, species: species} do
      {:ok, view, _html} =
        live(conn, Workbench.species_path(species.scientific_name, {:part, "leaf"}))

      assert has_element?(view, ~s|#navigator a[href$="c=leaf.lower-surface.domatia"]|)
      assert has_element?(view, ~s|#navigator a[href$="p=leaf.lower-surface"]|)
    end

    test "f shows the next traits filter", %{conn: conn, species: species} do
      {:ok, view, _html} = live(conn, Workbench.species_path(species.scientific_name, nil))
      assert has_element?(view, ~s|button[phx-value-show="data"][aria-pressed="true"]|)

      render_hook(view, "wb:filter", %{})
      assert has_element?(view, ~s|button[phx-value-show="all"][aria-pressed="true"]|)

      render_hook(view, "wb:filter", %{})
      assert has_element?(view, ~s|button[phx-value-show="empty"][aria-pressed="true"]|)

      render_hook(view, "wb:filter", %{})
      assert has_element?(view, ~s|button[phx-value-show="data"][aria-pressed="true"]|)
    end

    test "the opened species is named for the recent list", %{conn: conn, species: species} do
      {:ok, view, _html} = live(conn, Workbench.species_path(species.scientific_name, nil))
      assert has_element?(view, ~s|#workbench[data-opened="#{species.scientific_name}"]|)
    end

    test "?c= selects a character and shows its part's descriptions", %{
      conn: conn,
      species: species,
      source: source
    } do
      path =
        Workbench.species_path(
          species.scientific_name,
          {:character, "leaf.lower-surface.domatia"}
        )

      {:ok, view, _html} = live(conn, path)

      assert has_element?(view, ~s|#navigator a[aria-current="true"]|, "domatia")
      assert has_element?(view, "#context-panel", "Leaves with tufts in the vein axils.")

      assert has_element?(
               view,
               ~s|#context-panel a[href="https://example.org/flora"]|,
               source.name
             )
    end

    test "the range entry shows each source's range", %{conn: conn, species: species} do
      {:ok, view, _html} =
        live(conn, Workbench.species_path(species.scientific_name, {:entry, "range"}))

      assert has_element?(view, "#context-panel", "Coastal plain.")
    end

    test "Esc clears the selection", %{conn: conn, species: species} do
      {:ok, view, _html} =
        live(conn, Workbench.species_path(species.scientific_name, {:part, "leaf"}))

      render_hook(view, "wb:escape", %{})
      assert_patch(view, Workbench.species_path(species.scientific_name, nil))
    end

    test "an unknown species is a 404", %{conn: conn} do
      assert_raise OaksWeb.NotFoundError, fn -> live(conn, ~p"/workbench/no-such-species") end
    end
  end

  describe "the keys" do
    setup :register_and_log_in_user

    test "S opens the palette and Esc closes it", %{conn: conn, species: species} do
      {:ok, view, _html} = live(conn, Workbench.species_path(species.scientific_name, nil))
      refute has_element?(view, "#palette")

      render_hook(view, "wb:palette", %{})
      assert has_element?(view, "#palette [data-palette-input]")

      render_hook(view, "wb:escape", %{})
      refute has_element?(view, "#palette")
    end

    test "? shows the key list, rendered from the hook's table", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/workbench")

      render_hook(view, "wb:keys", %{})

      for row <- Keys.table() do
        assert has_element?(view, "#key-list", row.does)
      end

      assert view |> element("#workbench") |> render() =~ "data-keys"
    end

    test "the hook's map holds every matched key", _context do
      json = Jason.decode!(Keys.json())

      for row <- Keys.table(), key <- row.match do
        assert json[Atom.to_string(row.in)][key] == row.action
      end
    end
  end

  describe "the palette" do
    setup :register_and_log_in_user

    test "finds a description and Enter goes to where it shows", %{conn: conn, species: species} do
      {:ok, view, _html} = live(conn, ~p"/workbench")
      render_hook(view, "wb:palette", %{})

      html = view |> element("#palette form") |> render_change(%{q: "tufts vein"})
      assert html =~ "Sources say"
      assert html =~ "tufts in the vein axils"

      view |> with_target("#palette") |> render_hook("choose", %{"peek" => false})

      assert_redirect(view, Workbench.species_path(species.scientific_name, {:part, "leaf"}))
    end

    test "finds a taxon by name and Enter goes to its page", %{conn: conn, tree: tree} do
      {:ok, view, _html} = live(conn, ~p"/workbench")
      render_hook(view, "wb:palette", %{})

      html = view |> element("#palette form") |> render_change(%{q: tree.subsection.name})
      assert html =~ "Go to"
      assert html =~ tree.section.name

      view |> with_target("#palette") |> render_hook("choose", %{"peek" => false})

      assert_redirect(
        view,
        Workbench.taxon_path([tree.subgenus.name, tree.section.name, tree.subsection.name])
      )
    end

    test "Shift+Enter shows a description in the panel, staying put", %{
      conn: conn,
      species: species
    } do
      path = Workbench.species_path(species.scientific_name, {:entry, "range"})
      {:ok, view, _html} = live(conn, path)
      render_hook(view, "wb:palette", %{})
      view |> element("#palette form") |> render_change(%{q: "tufts"})

      view |> with_target("#palette") |> render_hook("choose", %{"peek" => true})

      refute has_element?(view, "#palette")
      assert has_element?(view, "#context-panel", "Shown from the palette")
      assert has_element?(view, "#context-panel", "Leaves with tufts in the vein axils.")

      render_hook(view, "wb:escape", %{})
      refute has_element?(view, "#context-panel", "Shown from the palette")
      assert has_element?(view, "#context-panel", "Coastal plain.")
    end

    test "on a species page, a character of it is patched in", %{conn: conn, species: species} do
      {:ok, view, _html} = live(conn, Workbench.species_path(species.scientific_name, nil))
      render_hook(view, "wb:palette", %{})
      view |> element("#palette form") |> render_change(%{q: "domatia"})

      view |> with_target("#palette") |> render_hook("choose", %{"peek" => false})

      assert_patch(
        view,
        Workbench.species_path(
          species.scientific_name,
          {:character, "leaf.lower-surface.domatia"}
        )
      )
    end
  end

  describe "a taxon" do
    setup :register_and_log_in_user

    test "shows its path, member taxa and species", %{conn: conn, species: species, tree: tree} do
      {:ok, _view, html} =
        live(conn, Workbench.taxon_path([tree.subgenus.name, tree.section.name]))

      assert html =~ tree.subgenus.name
      assert html =~ tree.subsection.name

      {:ok, _view, html} =
        live(
          conn,
          Workbench.taxon_path([tree.subgenus.name, tree.section.name, tree.subsection.name])
        )

      assert html =~ species.scientific_name
    end

    test "an unknown path is a 404", %{conn: conn} do
      assert_raise OaksWeb.NotFoundError, fn -> live(conn, ~p"/workbench/taxa/no/such") end
    end
  end

  describe "references/2" do
    test "builds Jeff's list in order, with the stored links and Oaks of the World" do
      species = %{
        scientific_name: "nigra",
        external_links: [
          %Oaks.Links{
            name: "USDA Plants Database",
            url: "https://plants.usda.gov/plant-profile/QUNI"
          },
          %Oaks.Links{
            name: "Fire Effects Information System",
            url: "https://www.fs.usda.gov/database/feis/plants/tree/quenig/all.html"
          }
        ]
      }

      rows = [%{url: "https://oaksoftheworld.fr/quercus_nigra.htm"}, %{url: nil}]
      refs = Workbench.references(species, rows)
      urls = Map.new(refs, &{&1.name, &1.url})

      assert Enum.map(refs, & &1.name) == [
               "iNaturalist",
               "POWO",
               "GBIF",
               "BHL",
               "Google Scholar",
               "BONAP county map",
               "Flora of North America",
               "Weakley FSUS",
               "USDA PLANTS",
               "FEIS",
               "SEINet",
               "SERNEC",
               "iDigBio",
               "Go Botany",
               "Jepson eFlora",
               "Oaks of the World"
             ]

      assert urls["iNaturalist"] == "https://www.inaturalist.org/taxa/Quercus-nigra"
      assert urls["POWO"] == "https://powo.science.kew.org/results?q=Quercus%20nigra"
      assert urls["Google Scholar"] == "https://scholar.google.com/scholar?q=%22Quercus+nigra%22"
      assert urls["BONAP county map"] == "http://bonap.net/MapGallery/County/Quercus%20nigra.png"
      assert urls["USDA PLANTS"] == "https://plants.usda.gov/plant-profile/QUNI"
      assert urls["FEIS"] =~ "/feis/"
      assert urls["Oaks of the World"] == "https://oaksoftheworld.fr/quercus_nigra.htm"

      assert for(%{group: :regional, name: name} <- refs, do: name) == [
               "Go Botany",
               "Jepson eFlora"
             ]
    end

    test "leaves out the stored references a species lacks, and encodes its name" do
      refs = Workbench.references(%{scientific_name: "× bebbiana", external_links: []}, [])
      names = Enum.map(refs, & &1.name)

      refute "USDA PLANTS" in names
      refute "Oaks of the World" in names
      assert hd(refs).url == "https://www.inaturalist.org/taxa/Quercus-%C3%97-bebbiana"
    end
  end
end
