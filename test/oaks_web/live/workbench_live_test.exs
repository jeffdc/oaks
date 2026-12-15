defmodule OaksWeb.WorkbenchLiveTest do
  use OaksWeb.ConnCase

  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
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
            ~p"/workbench/sources",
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

    test "a forged pick is ignored", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/workbench")
      render_hook(view, "wb:palette", %{})

      for index <- ["x", "-1", "99"],
          do: view |> with_target("#palette") |> render_hook("pick", %{"index" => index})

      assert has_element?(view, "#palette")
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

  describe "material" do
    setup :register_and_log_in_user

    setup %{species: species, tree: tree} do
      n = System.unique_integer([:positive])
      domatia = Oaks.Vocabulary.get_character_by_key("leaf.lower-surface.domatia")
      leaf = Oaks.Vocabulary.get_character_by_key("leaf.lower-surface.domatia").part.parent_id

      on = fn attrs, links ->
        m = material_fixture(attrs)
        for link <- links, do: material_link_fixture(Map.put(link, :material_id, m.id))
        m
      end

      tufts =
        on.(%{text: "Tufts of hair in the axils #{n}.", written_on: ~D[2026-02-01]}, [
          %{species_id: species.id, character_id: domatia.id}
        ])

      glossy =
        on.(
          %{
            text: "Leaves glossy above #{n}.",
            location: "Monroe Lake, IN",
            jeff_id_as_written: "Quercus nigra",
            url: "https://www.inaturalist.org/observations/1",
            inat_observation_id: 1
          },
          [%{species_id: species.id, part_id: leaf}]
        )

      copy = on.(%{text: "Copied #{n}.", duplicate_of_id: glossy.id}, [%{species_id: species.id}])

      aside =
        on.(%{text: "Set aside by Jeff #{n}.", set_aside: true, set_aside_by: "jeff"}, [
          %{species_id: species.id, part_id: leaf}
        ])

      never =
        on.(%{text: "Never reviewed #{n}.", triage_state: "unreviewed"}, [
          %{species_id: species.id, role: "mentions"}
        ])

      call =
        on.(
          %{
            kind: "review_note",
            text: "Contradiction call: A is right\nA: #{tufts.external_key}\nB: i999999#{n}",
            external_key: "call:species:x:#{n}"
          },
          [%{species_id: species.id}]
        )

      on_section =
        on.(%{text: "Red oaks have bristles #{n}."}, [%{taxon_id: tree.section.id}])

      nowhere = material_fixture(text: "For an article only #{n}.")

      %{
        n: n,
        tufts: tufts,
        glossy: glossy,
        copy: copy,
        aside: aside,
        never: never,
        call: call,
        on_section: on_section,
        nowhere: nowhere
      }
    end

    defp item(m), do: ~s|[data-material="#{m.external_key}"]|

    test "a crash's log shows no material", ctx do
      path = Workbench.species_path(ctx.species.scientific_name, {:entry, "material"})
      {:ok, view, html} = live(ctx.conn, path)
      assert html =~ "Monroe Lake, IN"

      Process.flag(:trap_exit, true)
      ref = Process.monitor(view.pid)

      log =
        capture_log([level: :error], fn ->
          # A forged event no handler takes: the LiveView crashes, and its
          # crash report holds the socket, material and all.
          catch_exit(render_click(view, "nav_filter", %{"show" => "forged"}))
          assert_receive {:DOWN, ^ref, :process, _pid, _reason}
        end)

      assert log =~ "FunctionClauseError"
      refute log =~ "Monroe Lake"
      refute log =~ "Leaves glossy above #{ctx.n}"
      refute log =~ "Tufts of hair"
    end

    test "a character shows its material, then its part's, after the descriptions", ctx do
      path =
        Workbench.species_path(
          ctx.species.scientific_name,
          {:character, "leaf.lower-surface.domatia"}
        )

      {:ok, view, _html} = live(ctx.conn, path)
      # The context panel alone: the trait editor's view over time shows
      # the character's material too.
      html = view |> element("#context-panel") |> render()

      assert has_element?(view, "#material-here " <> item(ctx.tufts))
      assert has_element?(view, "#material-above " <> item(ctx.glossy), "Monroe Lake, IN")
      assert has_element?(view, "#material-above " <> item(ctx.glossy), "Quercus nigra")
      # The duplicate is folded under its original, and the set-aside apart.
      assert has_element?(view, item(ctx.glossy) <> " details", "1 duplicate")
      refute has_element?(view, "#material-above > " <> item(ctx.copy))
      assert has_element?(view, "#material-above details", "Set aside (1)")
      assert has_element?(view, "#context-panel a", "2 more on")

      {descriptions, _} = :binary.match(html, "Leaves with tufts in the vein axils.")
      {material, _} = :binary.match(html, "Tufts of hair in the axils")
      assert descriptions < material

      assert has_element?(view, ~s|#navigator a[href$="e=material"]|, "5")
    end

    test "an item is set aside with its duplicates, and back", ctx do
      {:ok, view, _html} =
        live(ctx.conn, Workbench.species_path(ctx.species.scientific_name, {:entry, "material"}))

      view |> element(item(ctx.glossy) <> " [data-set-aside]", "set aside") |> render_click()

      assert has_element?(view, "#material-all-set-aside " <> item(ctx.glossy), "restore")
      assert Oaks.Materials.get_material(ctx.glossy.id).set_aside_by == "jeff"
      assert Oaks.Materials.get_material(ctx.copy.id).set_aside

      view |> element(item(ctx.glossy) <> " [data-set-aside]", "restore") |> render_click()

      refute has_element?(view, "#material-all-set-aside " <> item(ctx.glossy))
      refute Oaks.Materials.get_material(ctx.copy.id).set_aside
    end

    test "a taxon's material is set aside from its page", ctx do
      {:ok, view, _html} =
        live(ctx.conn, Workbench.taxon_path([ctx.tree.subgenus.name, ctx.tree.section.name]))

      view |> element(item(ctx.on_section) <> " [data-set-aside]") |> render_click()

      assert has_element?(view, "#material-all-set-aside " <> item(ctx.on_section), "restore")
    end

    test "the filters: never reviewed, set aside, role and keywords", ctx do
      {:ok, view, _html} =
        live(ctx.conn, Workbench.species_path(ctx.species.scientific_name, {:entry, "material"}))

      assert has_element?(view, "#material-all " <> item(ctx.never), "never reviewed")

      view |> element("#material-filters") |> render_change(%{show: "unreviewed"})
      assert has_element?(view, "#material-all " <> item(ctx.never))
      refute has_element?(view, "#material-all " <> item(ctx.tufts))

      view |> element("#material-filters") |> render_change(%{show: "set_aside"})
      assert has_element?(view, "#material-all " <> item(ctx.aside), "set aside")
      refute has_element?(view, "#material-all " <> item(ctx.never))

      view |> element("#material-filters") |> render_change(%{role: "mentions", show: "all"})
      assert has_element?(view, "#material-all " <> item(ctx.never))
      refute has_element?(view, "#material-all " <> item(ctx.glossy))

      view
      |> element("#material-filters")
      |> render_change(%{role: "all", keyword: "GLOSSY above"})

      assert has_element?(view, "#material-all " <> item(ctx.glossy))
      refute has_element?(view, "#material-all " <> item(ctx.tufts))
    end

    test "?m= finds one material, and a call's references link to material here", ctx do
      path =
        Workbench.material_path({:species, ctx.species.scientific_name}, ctx.call.external_key)

      {:ok, view, _html} = live(ctx.conn, path)

      assert has_element?(view, "#material-all " <> item(ctx.call))
      refute has_element?(view, "#material-all " <> item(ctx.tufts))

      # The id of material on this page is a link; one that isn't here is text.
      view |> element(item(ctx.call) <> " a", ctx.tufts.external_key) |> render_click()

      assert_patch(
        view,
        Workbench.material_path({:species, ctx.species.scientific_name}, ctx.tufts.external_key)
      )

      assert has_element?(view, "#material-all " <> item(ctx.tufts))
      refute has_element?(view, item(ctx.call) <> " a", "i999999")
    end

    test "long lists show 100 at a time", ctx do
      for i <- 1..101 do
        material_link_fixture(
          material_id: material_fixture(text: "Bulk #{ctx.n} #{i}").id,
          species_id: ctx.species.id
        )
      end

      {:ok, view, _html} =
        live(ctx.conn, Workbench.species_path(ctx.species.scientific_name, {:entry, "material"}))

      view |> element("#material-filters") |> render_change(%{keyword: "Bulk #{ctx.n}"})
      assert view |> render() |> String.split("data-material=") |> length() == 101
      assert has_element?(view, "#material-all button", "Show more (1 left)")

      view |> element("#material-all button", "Show more") |> render_click()
      assert view |> render() |> String.split("data-material=") |> length() == 102
    end

    test "a taxon page shows its material", ctx do
      {:ok, view, _html} =
        live(ctx.conn, Workbench.taxon_path([ctx.tree.subgenus.name, ctx.tree.section.name]))

      assert has_element?(view, "#material-all " <> item(ctx.on_section))
      refute has_element?(view, item(ctx.tufts))
    end

    test "the index counts each species' and taxon's material", ctx do
      {:ok, view, _html} = live(ctx.conn, ~p"/workbench")

      row = view |> element("tr", ctx.species.scientific_name) |> render()
      # 5 about it (the mention isn't), 1 set aside.
      assert row =~ ~r/>\s*5\s*</
      assert has_element?(view, "li", "1 material")
    end

    test "the palette finds material; Enter goes where it lives", ctx do
      {:ok, view, _html} = live(ctx.conn, ~p"/workbench")
      render_hook(view, "wb:palette", %{})

      html = view |> element("#palette form") |> render_change(%{q: "glossy #{ctx.n}"})
      assert html =~ "Jeff&#39;s material"

      view |> with_target("#palette") |> render_hook("choose", %{"peek" => false})

      assert_redirect(
        view,
        Workbench.material_path({:species, ctx.species.scientific_name}, ctx.glossy.external_key)
      )
    end

    test "material linked to nothing shows in a dialog", ctx do
      {:ok, view, _html} = live(ctx.conn, ~p"/workbench")
      render_hook(view, "wb:palette", %{})
      view |> element("#palette form") |> render_change(%{q: "article only #{ctx.n}"})

      view |> with_target("#palette") |> render_hook("choose", %{"peek" => false})

      assert has_element?(view, "#material-dialog", "For an article only")
      render_hook(view, "wb:escape", %{})
      refute has_element?(view, "#material-dialog")
    end

    test "Shift+Enter shows material in a species' panel", ctx do
      {:ok, view, _html} =
        live(ctx.conn, Workbench.species_path(ctx.species.scientific_name, nil))

      render_hook(view, "wb:palette", %{})
      view |> element("#palette form") |> render_change(%{q: "tufts of hair #{ctx.n}"})

      view |> with_target("#palette") |> render_hook("choose", %{"peek" => true})

      assert has_element?(view, "#context-panel", "Shown from the palette")
      assert has_element?(view, "#context-panel " <> item(ctx.tufts))
    end
  end

  describe "claims" do
    setup :register_and_log_in_user

    setup %{species: species, source: source} do
      domatia = Oaks.Vocabulary.get_character_by_key("leaf.lower-surface.domatia")
      lower = Oaks.Vocabulary.get_character_by_key("leaf.lower-surface.domatia").part_id

      vestiture =
        character_fixture(
          key: "leaf.lower-surface.vestiture",
          label: "lower surface: vestiture",
          part_id: lower
        )

      jeff =
        jeff_research_fixture()

      other = source_fixture(name: "Sibley #{System.unique_integer([:positive])}", kind: "book")

      for {src, written} <- [{source, "yes"}, {other, "Yes"}, {jeff, "in some axils"}] do
        claim_fixture(
          source_id: src.id,
          species_id: species.id,
          character_id: domatia.id,
          value_as_written: written
        )
      end

      claim_fixture(
        source_id: other.id,
        species_id: species.id,
        character_id: vestiture.id,
        value_as_written: "glabrous beneath"
      )

      %{jeff: jeff, other: other}
    end

    test "a character groups its claims by value, Jeff's first, with its part's others folded",
         %{conn: conn, species: species, source: source, other: other} do
      path =
        Workbench.species_path(
          species.scientific_name,
          {:character, "leaf.lower-surface.domatia"}
        )

      {:ok, view, _html} = live(conn, path)

      html = view |> element("#context-panel") |> render()

      [mine, yes] =
        for value <- ["in some axils", "yes"],
            do: :binary.match(html, ~s|data-claim-group="#{value}"|)

      assert mine < yes

      assert has_element?(view, ~s|[data-claim-group="yes"] summary|, "1 more say the same")
      assert has_element?(view, ~s|[data-claim-group="yes"] [data-claim]|, source.name)
      assert has_element?(view, ~s|[data-claim-group="yes"] [data-claim]|, other.name)

      assert has_element?(view, "#part-claims summary", "1 claim)")
      assert has_element?(view, "#part-claims", "glabrous beneath")
    end

    test "the navigator marks characters with claims", %{conn: conn, species: species} do
      {:ok, view, _html} = live(conn, Workbench.species_path(species.scientific_name, nil))

      assert has_element?(view, ~s|#navigator a[href$="c=leaf.lower-surface.domatia"]|, "◐")
      assert has_element?(view, ~s|#navigator a[href$="c=leaf.lower-surface.vestiture"]|, "◐")
    end

    test "the palette finds a claim's words; Enter goes to its character", %{
      conn: conn,
      species: species
    } do
      {:ok, view, _html} = live(conn, ~p"/workbench")
      render_hook(view, "wb:palette", %{})

      html = view |> element("#palette form") |> render_change(%{q: "glabrous beneath"})
      assert html =~ "Sources say"
      assert html =~ "lower surface: vestiture"

      view |> with_target("#palette") |> render_hook("choose", %{"peek" => false})

      assert_redirect(
        view,
        Workbench.species_path(
          species.scientific_name,
          {:character, "leaf.lower-surface.vestiture"}
        )
      )
    end

    test "Shift+Enter shows a claim in a species' panel", %{conn: conn, species: species} do
      {:ok, view, _html} = live(conn, Workbench.species_path(species.scientific_name, nil))
      render_hook(view, "wb:palette", %{})
      view |> element("#palette form") |> render_change(%{q: "axils"})
      view |> with_target("#palette") |> render_hook("choose", %{"peek" => true})

      assert has_element?(view, "#context-panel", "Shown from the palette")
      assert has_element?(view, "#context-panel [data-claim]", "in some axils")
    end

    test "Field Research claims make a species worked on; the index sorts by claims", %{
      conn: conn,
      species: species
    } do
      {:ok, view, _html} = live(conn, ~p"/workbench")
      assert has_element?(view, "tbody tr", species.scientific_name)

      view |> element(~s|button[phx-value-by="claims"]|) |> render_click()
      assert has_element?(view, "tbody tr:first-child", species.scientific_name)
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
