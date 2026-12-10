defmodule OaksWeb.SpeciesDetailLiveTest do
  @moduledoc """
  Tests for the SpeciesDetailLive LiveView: the species page for today's
  data (docs/species-photos-plan.md, Phase 4 decisions and Phase 7), and
  the page regression checks of the plan's acceptance table.
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.AccountsFixtures
  import Oaks.CitationsFixtures
  import Oaks.ClaimsFixtures
  import Oaks.SectionsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Claims
  alias Oaks.Repo
  alias Oaks.Sources.Source

  # alba has two sources (the preferred one with full data) and lists
  # ×bebbiana, stellata as closely related, a synonym, a variety and a
  # stored external link; ×bebbiana's parents are alba × macrocarpa;
  # velutina has no sources.
  setup do
    n = System.unique_integer([:positive])
    alba = "alba#{n}"
    bebbiana = "×bebbiana#{n}"
    stellata = species_fixture(scientific_name: "stellata#{n}").scientific_name

    subgenus = taxon_fixture(level: "subgenus")
    section = taxon_fixture(level: "section", parent_id: subgenus.id)
    macrocarpa = species_fixture(scientific_name: "macrocarpa")

    alba_species =
      species_fixture(
        scientific_name: alba,
        author: "L. 1753",
        conservation_status: "LC",
        taxon_id: section.id,
        synonyms: ["#{alba} var. repanda"],
        external_links: [
          %{name: "Flora of North America", url: "https://floranorthamerica.org/x"}
        ]
      )

    hybrid_fixture(
      scientific_name: bebbiana,
      parent1_id: alba_species.id,
      parent2_id: macrocarpa.id
    )

    ootw = source_fixture(name: "Oaks of the World #{n}")
    inat = source_fixture(name: "iNaturalist #{n}")

    species_source_fixture(alba_species, ootw,
      is_preferred: true,
      url: "https://oaksoftheworld.fr/quercus_alba.htm",
      local_names: ["white oak", "eastern white oak"],
      range: "Eastern North America; 0 to 1600 m",
      growth_habit: "Reaches 25 m high",
      leaves: "8-20 cm long, obovate"
    )

    species_source_fixture(alba_species, inat)

    %{
      alba: alba,
      alba_species: alba_species,
      bebbiana: bebbiana,
      stellata: stellata,
      subgenus: subgenus,
      section: section,
      velutina: species_fixture(scientific_name: "velutina#{n}").scientific_name,
      ootw: ootw,
      inat: inat
    }
  end

  # The source the display contract treats by its id (3 is Oak Compendium,
  # 2 Oaks of the World): created when the test database has none.
  defp source_with_id(id) do
    Repo.insert!(%Source{id: id, name: "Source #{id}", source_type: "website"},
      on_conflict: :nothing
    )

    Repo.get!(Source, id)
  end

  # The tabs' names, in order.
  defp tab_names(view) do
    html = view |> element("#source-tabs [role=tablist]") |> render()

    ~r{role="tab".*?>\s*(.*?)\s*</button>}s
    |> Regex.scan(html, capture: :all_but_first)
    |> Enum.map(&hd/1)
  end

  describe "the title row and the band" do
    test "shows the name, author, kind word and IUCN stamp", %{conn: conn, alba: alba} do
      {:ok, view, html} = live(conn, ~p"/species/#{alba}")
      assert has_element?(view, "#species-title h1 .oc-sci-display .oc-sci-g", "Quercus")
      assert has_element?(view, "#species-title h1 .oc-sci-display .oc-sci-e", alba)
      assert has_element?(view, "#species-title h1", "L. 1753")
      assert has_element?(view, "#species-title .oc-title-meta", "Species")
      assert has_element?(view, "#species-title .oc-title-meta .oc-iucn-lc", "IUCN LC")
      assert html =~ "Least Concern"
    end

    test "names the common name the source order picks, with a mark that opens its tab", %{
      conn: conn,
      alba: alba,
      ootw: ootw
    } do
      {:ok, view, _html} = live(conn, ~p"/species/#{alba}")

      assert has_element?(view, "#species-title .oc-title-cn", "white oak")
      refute has_element?(view, "#species-title .oc-title-cn", "eastern white oak")

      assert has_element?(
               view,
               ~s(#species-title .oc-title-cn a.oc-src[href="/species/#{alba}?source=#{ootw.id}"]),
               ootw.name
             )
    end

    test "shows the taxonomy band above the title row, ending on the species", %{
      conn: conn,
      alba: alba
    } do
      {:ok, view, _html} = live(conn, ~p"/species/#{alba}")
      assert has_element?(view, ".oc-pg-bleed #taxonomy-band")
      assert has_element?(view, ".oc-pg-head #species-title")
      assert has_element?(view, ~s(#taxonomy-band a[href="/taxonomy"]), "Quercus")
      assert has_element?(view, "#taxonomy-band a .oc-band-rk", "sect.")
      assert has_element?(view, "#taxonomy-band [aria-current]", alba)
    end

    test "the band's siblings menu lists the species beside it, the species marked",
         %{
           conn: conn
         } = ctx do
      complex =
        taxon_fixture(
          name: "complex#{System.unique_integer([:positive])}",
          level: "complex",
          parent_id: ctx.section.id
        )

      a = species_fixture(taxon_id: complex.id)
      b = species_fixture(taxon_id: complex.id)

      {:ok, view, _html} = live(conn, ~p"/species/#{a.scientific_name}")

      assert has_element?(
               view,
               "#taxonomy-band-siblings summary",
               "#{complex.name} complex · 2 species"
             )

      assert has_element?(
               view,
               "#taxonomy-band-siblings [aria-current=page]",
               a.scientific_name
             )

      assert has_element?(
               view,
               ~s(#taxonomy-band-siblings a[href="/species/#{b.scientific_name}"])
             )
    end

    test "a species alone in its group has no siblings menu", %{conn: conn, velutina: velutina} do
      {:ok, view, _html} = live(conn, ~p"/species/#{velutina}")
      refute has_element?(view, "#taxonomy-band-siblings")
    end

    test "places a variety in the band under its species", %{conn: conn, alba: alba} = ctx do
      variety = species_fixture(scientific_name: "#{alba} latiloba", taxon_id: ctx.subgenus.id)

      {:ok, view, _html} = live(conn, ~p"/species/#{variety.scientific_name}")
      assert has_element?(view, ~s(#taxonomy-band a[href="/species/#{alba}"]), alba)
      assert has_element?(view, "#taxonomy-band [aria-current]", "latiloba")
    end
  end

  describe "a hybrid's title row" do
    test "says its parents, linked, as the subtitle", %{
      conn: conn,
      bebbiana: bebbiana,
      alba: alba
    } do
      {:ok, view, _html} = live(conn, ~p"/species/#{bebbiana}")
      assert has_element?(view, "#species-title .oc-title-meta", "Hybrid")
      assert has_element?(view, "#species-title h1 .oc-sci-x", "×")
      assert has_element?(view, "#species-parents", "Hybrid of")
      assert has_element?(view, ~s(#species-parents a[href="/species/#{alba}"]))
      assert has_element?(view, ~s(#species-parents a[href="/species/macrocarpa"]))
      refute has_element?(view, "#species-parents", "unrecorded")
    end

    test "names an unrecorded parent when only one is known", %{conn: conn, alba: alba} do
      hybrid = hybrid_fixture(parent1_name: alba)

      {:ok, view, _html} = live(conn, ~p"/species/#{hybrid.scientific_name}")
      assert has_element?(view, ~s(#species-parents a[href="/species/#{alba}"]))
      assert has_element?(view, "#species-parents", "and an unrecorded parent")
    end

    test "a species has no parents line", %{conn: conn, alba: alba} do
      {:ok, view, _html} = live(conn, ~p"/species/#{alba}")
      refute has_element?(view, "#species-parents")
    end
  end

  describe "source tabs" do
    test "one tab per source, the preferred first, opening on it with all its text", %{
      conn: conn,
      alba: alba,
      ootw: ootw,
      inat: inat
    } do
      {:ok, view, html} = live(conn, ~p"/species/#{alba}")

      assert tab_names(view) == [ootw.name, inat.name]
      assert has_element?(view, "#source-tabs-tab-#{ootw.id}[aria-selected=true]")

      for {label, text} <- [
            {"Common names", "white oak, eastern white oak"},
            {"Geographic range", "Eastern North America; 0 to 1600 m"},
            {"Growth habit", "Reaches 25 m high"},
            {"Leaves", "8-20 cm long, obovate"}
          ] do
        assert has_element?(view, "#source-tabs-panel .oc-tabs-field h3", label)
        assert has_element?(view, "#source-tabs-panel .oc-tabs-value", text)
      end

      refute has_element?(view, "#source-tabs-panel h3", "Flowers")
      refute html =~ "preferred"
      refute html =~ "Data from"
    end

    test "the open tab's one icon link goes to the original page, or the source's page", %{
      conn: conn,
      alba: alba,
      inat: inat
    } do
      {:ok, view, _html} = live(conn, ~p"/species/#{alba}")

      assert has_element?(
               view,
               ~s(#source-tabs a.oc-tab-link[href="https://oaksoftheworld.fr/quercus_alba.htm"])
             )

      assert view |> element("#source-tabs") |> render() |> count("oc-tab-link") == 1

      view |> element("#source-tabs-tab-#{inat.id}") |> render_click()

      assert has_element?(view, ~s(#source-tabs a.oc-tab-link[href="/sources/#{inat.id}"]))
      assert view |> element("#source-tabs") |> render() |> count("oc-tab-link") == 1
    end

    test "clicking a tab opens it at its own address; an empty one says so", %{
      conn: conn,
      alba: alba,
      inat: inat
    } do
      {:ok, view, _html} = live(conn, ~p"/species/#{alba}")

      view |> element("#source-tabs-tab-#{inat.id}") |> render_click()

      assert_patch(view, ~p"/species/#{alba}?source=#{inat.id}")
      assert has_element?(view, "#source-tabs-tab-#{inat.id}[aria-selected=true]")
      assert has_element?(view, "#source-tabs-panel", "No text from #{inat.name} yet.")
      refute has_element?(view, "#source-tabs-panel", "Eastern North America")
    end

    test "the address opens a tab; an unknown source falls back to the default", %{
      conn: conn,
      alba: alba,
      ootw: ootw,
      inat: inat
    } do
      {:ok, view, _html} = live(conn, ~p"/species/#{alba}?source=#{inat.id}")
      assert has_element?(view, "#source-tabs-tab-#{inat.id}[aria-selected=true]")

      {:ok, view, _html} = live(conn, ~p"/species/#{alba}?source=999999999")
      assert has_element?(view, "#source-tabs-tab-#{ootw.id}[aria-selected=true]")
    end

    test "opens on the first source with text when the preferred one has none", %{conn: conn} do
      species = species_fixture()
      empty = source_fixture(name: "Aaa empty")
      full = source_fixture(name: "Zzz full")
      species_source_fixture(species, empty, is_preferred: true, leaves: "   ")
      species_source_fixture(species, full, bark: "Furrowed.")

      {:ok, view, _html} = live(conn, ~p"/species/#{species.scientific_name}")

      assert tab_names(view) == ["Aaa empty", "Zzz full"]
      assert has_element?(view, "#source-tabs-tab-#{full.id}[aria-selected=true]")
      assert has_element?(view, "#source-tabs-panel", "Furrowed.")
    end

    test "keeps a source's full text and Markdown", %{conn: conn} do
      species = species_fixture()
      long = String.duplicate("Lobes deep and narrow. ", 200) <> "The end of the text."
      species_source_fixture(species, source_fixture(), leaves: long <> "\n\n- first\n- second")

      {:ok, view, _html} = live(conn, ~p"/species/#{species.scientific_name}")
      assert has_element?(view, "#source-tabs-panel .oc-prose", "The end of the text.")
      assert has_element?(view, "#source-tabs-panel .oc-prose li", "second")
    end

    test "Compare sources shows with two or more sources only", %{conn: conn, alba: alba} do
      {:ok, view, _html} = live(conn, ~p"/species/#{alba}")

      assert has_element?(
               view,
               ~s(#source-tabs a[href="/species/#{alba}/compare"]),
               "Compare sources"
             )

      one = species_fixture()
      species_source_fixture(one, source_fixture(), leaves: "x")
      {:ok, view, _html} = live(conn, ~p"/species/#{one.scientific_name}")
      refute has_element?(view, "#source-tabs", "Compare sources")
    end

    test "a species with no sources says so where the tabs would be", %{
      conn: conn,
      velutina: velutina
    } do
      {:ok, view, _html} = live(conn, ~p"/species/#{velutina}")
      assert has_element?(view, "#source-tabs", "No source data for this oak yet.")
      refute has_element?(view, "#source-tabs [role=tablist]")
      refute has_element?(view, "#species-sources")
    end
  end

  describe "Oak Compendium, switched or not (docs/facts-expansion/workbench-v1-step5-show.md)" do
    setup do
      %{oc: oak_compendium_fixture(), ootw2: source_with_id(2)}
    end

    test "not switched: no Oak Compendium tab or entry, the notice, nothing attributed to it",
         %{conn: conn, oc: oc, ootw2: ootw} do
      species = species_fixture()
      species_source_fixture(species, oc, leaves: "Frozen words.", local_names: ["Our oak"])
      section_fixture(species_id: species.id, text: "Draft words.")
      species_source_fixture(species, ootw, leaves: "Lobed.", local_names: ["Their oak"])

      {:ok, view, html} = live(conn, ~p"/species/#{species.scientific_name}")

      assert has_element?(view, "#not-covered", "no account of this oak yet")
      assert has_element?(view, "#not-covered", "Everything on this page comes from the sources")
      assert tab_names(view) == [ootw.name]
      assert has_element?(view, "#source-tabs-tab-#{ootw.id}[aria-selected=true]")
      assert has_element?(view, "#species-title .oc-title-cn", "Their oak")
      refute has_element?(view, "#species-sources", oc.name)

      for hidden <- ["Draft words.", "Frozen words.", "Our oak"], do: refute(html =~ hidden)
    end

    test "absent Oak Compendium data: Oaks of the World leads, ahead of the rest by name", %{
      conn: conn,
      ootw2: ootw
    } do
      species = species_fixture()
      species_source_fixture(species, source_fixture(name: "Aardvark"), leaves: "A.")
      species_source_fixture(species, ootw, leaves: "O.")

      {:ok, view, _html} = live(conn, ~p"/species/#{species.scientific_name}")

      assert has_element?(view, "#not-covered")
      assert tab_names(view) == [ootw.name, "Aardvark"]
      assert has_element?(view, "#source-tabs-tab-#{ootw.id}[aria-selected=true]")
    end

    test "switched: its sections, never its old text; its tab first and open, no notice",
         %{conn: conn, oc: oc, ootw2: ootw} do
      species = species_fixture()
      species_source_fixture(species, ootw, leaves: "O.", local_names: ["Theirs"])

      species_source_fixture(species, oc,
        is_preferred: true,
        twigs: "Frozen twigs.",
        local_names: ["Ours"]
      )

      section = section_fixture(species_id: species.id, text: "Twigs **green**.")
      section_tag_fixture(section_id: section.id, tag: "twigs")
      section_fixture(species_id: species.id, text: "Seen in 2024.")

      {:ok, view, html} = live(conn, ~p"/species/#{species.scientific_name}")

      refute has_element?(view, "#not-covered")
      assert tab_names(view) == [oc.name, ootw.name]
      assert has_element?(view, "#source-tabs-tab-#{oc.id}[aria-selected=true]")
      assert has_element?(view, "#species-title .oc-title-cn", "Ours")
      assert has_element?(view, "#source-tabs-panel .oc-tabs-field h3", "Twigs")
      assert has_element?(view, "#source-tabs-panel .oc-tabs-field h3", "Notes")
      assert has_element?(view, "#source-tabs-panel .oc-prose strong", "green")
      refute html =~ "Frozen twigs."
      assert has_element?(view, "#species-sources", oc.name)

      # Another source's tab is as today.
      view |> element("#source-tabs-tab-#{ootw.id}") |> render_click()
      assert has_element?(view, "#source-tabs-panel .oc-tabs-field", "O.")
      refute has_element?(view, "#source-tabs-panel", "green")
    end

    test "switched with only common names: no notice, its tab shows them",
         %{conn: conn, oc: oc, ootw2: ootw} do
      species = species_fixture()
      species_source_fixture(species, ootw, leaves: "O.")
      species_source_fixture(species, oc, is_preferred: true, local_names: ["Ours"])

      {:ok, view, _html} = live(conn, ~p"/species/#{species.scientific_name}")

      refute has_element?(view, "#not-covered")
      assert has_element?(view, "#source-tabs-tab-#{oc.id}[aria-selected=true]")
      assert has_element?(view, "#source-tabs-panel .oc-tabs-field", "Ours")
    end

    test "switched with nothing: the notice, and it opens on the next tab",
         %{conn: conn, oc: oc, ootw2: ootw} do
      species = species_fixture()
      species_source_fixture(species, ootw, leaves: "O.")
      species_source_fixture(species, oc, is_preferred: true, leaves: "Frozen.")

      {:ok, view, html} = live(conn, ~p"/species/#{species.scientific_name}")

      assert has_element?(view, "#not-covered")
      assert has_element?(view, "#source-tabs-tab-#{ootw.id}[aria-selected=true]")
      view |> element("#source-tabs-tab-#{oc.id}") |> render_click()
      assert has_element?(view, "#source-tabs-panel", "No text from #{oc.name} yet.")
      refute html =~ "Frozen."
    end

    test "Traits and References render after the sections", %{conn: conn, oc: oc} do
      species = species_fixture()
      species_source_fixture(species, oc, is_preferred: true)
      section = section_fixture(species_id: species.id, text: "Ours.")
      leaf = part_fixture(name: "leaf", position: 0)
      character = character_fixture(part_id: leaf.id, label: "leaf shape")
      term = term_fixture(property_id: character.property_id, name: "obovate")
      claim = conclusion_fixture(species_id: species.id, character_id: character.id)
      scope = editor_scope_fixture()

      {:ok, _} =
        Claims.replace_values(scope, claim.id, [
          %{kind: "term", term_id: term.id, tags: ["often"]}
        ])

      {:ok, _} = Claims.update_claim(scope, claim.id, %{certainty: 3, note: "A note."})
      sibley = source_fixture(name: "Sibley #{System.unique_integer([:positive])}")
      cited = claim_fixture(source_id: sibley.id)
      citation_fixture(claim_id: claim.id, cited_claim_id: cited.id)
      citation_fixture(section_id: section.id, inat_observation_id: 123_456)

      {:ok, view, html} = live(conn, ~p"/species/#{species.scientific_name}")

      assert has_element?(view, "#traits-leaf .oc-traits-label", "Leaf")
      assert has_element?(view, "#traits-leaf .oc-trait-name", "Shape")
      assert has_element?(view, "#traits-leaf .oc-trait-value", "obovate")
      assert has_element?(view, "#traits-leaf .oc-trait-tag", "often")
      assert has_element?(view, "#traits-leaf .oc-trait-certainty", "probable")
      assert has_element?(view, "#traits-leaf .oc-trait-note", "A note.")

      assert has_element?(
               view,
               ~s|#species-references a[href="/sources/#{sibley.id}"]|,
               sibley.name
             )

      assert has_element?(
               view,
               ~s|#species-references a[href="https://www.inaturalist.org/observations/123456"]|,
               "iNaturalist observation 123456"
             )

      labels = for label <- ["Ours.", ">Traits<", ">References<"], do: :binary.match(html, label)
      assert labels == Enum.sort(labels)
    end
  end

  describe "the preview (?preview=1)" do
    setup %{conn: conn} do
      oc = oak_compendium_fixture()
      ootw = source_fixture(name: "Oaks of the World #{System.unique_integer([:positive])}")
      species = species_fixture()
      species_source_fixture(species, ootw, leaves: "Lobed.", local_names: ["Their oak"])
      section_fixture(species_id: species.id, text: "Draft words.")
      %{conn: conn, oc: oc, ootw: ootw, species: species}
    end

    test "logged out it is the plain page, with no stamp", %{conn: conn} = ctx do
      {:ok, view, html} = live(conn, ~p"/species/#{ctx.species.scientific_name}?preview=1")

      refute html =~ "Draft words."
      refute has_element?(view, "#species-title .oc-status", "Preview")
      assert tab_names(view) == [ctx.ootw.name]
    end

    test "for an editor: the stamp, the entry first, and tab patches keep it",
         %{conn: conn} = ctx do
      conn = log_in_user(conn, user_fixture())
      name = ctx.species.scientific_name

      {:ok, view, html} = live(conn, ~p"/species/#{name}")
      refute html =~ "Draft words."
      refute has_element?(view, "#species-title .oc-status", "Preview")

      {:ok, view, html} = live(conn, ~p"/species/#{name}?preview=1")

      assert has_element?(
               view,
               ~s|#species-title .oc-title-meta .oc-status.border-dashed[title="Oak Compendium's entry as it will show once switched; not public"]|,
               "Preview"
             )

      assert tab_names(view) == [ctx.oc.name, ctx.ootw.name]
      assert has_element?(view, "#source-tabs-tab-#{ctx.oc.id}[aria-selected=true]")
      assert html =~ "Draft words."
      refute has_element?(view, "#not-covered")

      assert has_element?(
               view,
               ~s|#species-title .oc-title-cn a[href="/species/#{name}?source=#{ctx.ootw.id}&preview=1"]|
             )

      view |> element("#source-tabs-tab-#{ctx.ootw.id}") |> render_click()
      assert_patch(view, ~p"/species/#{name}?source=#{ctx.ootw.id}&preview=1")
      assert has_element?(view, "#species-title .oc-status", "Preview")
      assert has_element?(view, "#source-tabs-panel", "Lobed.")
    end
  end

  describe "the sections below" do
    test "follow the main content in order, each only with data", %{conn: conn} = ctx do
      {:ok, view, html} = live(conn, ~p"/species/#{ctx.alba}")

      ids = ~w(species-synonyms species-hybrids species-external-links species-sources
               species-cite)

      positions = Enum.map(ids, &(:binary.match(html, ~s(id="#{&1}")) |> elem(0)))
      assert positions == Enum.sort(positions)
      assert hd(positions) > elem(:binary.match(html, ~s(id="source-tabs")), 0)

      {:ok, view2, _html} = live(conn, ~p"/species/#{ctx.velutina}")

      for id <- ~w(species-synonyms species-hybrids species-sources),
          do: refute(has_element?(view2, "##{id}"))

      assert has_element?(view, "#species-cite")
    end

    test "synonyms, varieties and hybrids set every name through sci_name", %{conn: conn} = ctx do
      {:ok, view, _html} = live(conn, ~p"/species/#{ctx.alba}")
      "×" <> bebbiana_epithet = ctx.bebbiana

      assert has_element?(view, "#species-synonyms", "1 name")
      assert has_element?(view, "#species-synonyms .oc-sci-g", "Q.")
      assert has_element?(view, "#species-synonyms .oc-sci-e", "repanda")
      assert has_element?(view, "#species-synonyms .oc-sci-r", "var.")

      assert has_element?(view, "#species-hybrids", "1 known")
      assert has_element?(view, "#species-hybrids .oc-sci-title .oc-sci-x", "×")
      assert has_element?(view, "#species-hybrids .oc-sci-e", bebbiana_epithet)

      assert has_element?(
               view,
               ~s(#species-hybrids a[href="#{~p"/species/#{ctx.bebbiana}"}"]),
               bebbiana_epithet
             )

      assert has_element?(view, "#species-hybrids .oc-rows-with", "with")
      assert has_element?(view, ~s(#species-hybrids a[href="/species/macrocarpa"]))
    end

    test "closely related names are no longer shown", %{conn: conn} = ctx do
      {:ok, _view, html} = live(conn, ~p"/species/#{ctx.alba}")
      refute html =~ ctx.stellata
      refute html =~ "Closely"
    end

    test "external links: the stored ones and iNaturalist and Wikipedia, by name", %{
      conn: conn,
      alba: alba
    } do
      {:ok, view, _html} = live(conn, ~p"/species/#{alba}")

      section = view |> element("#species-external-links") |> render()

      names =
        ~r{class="oc-rows-text">\s*(.*?)\s*</span>}s
        |> Regex.scan(section, capture: :all_but_first)
        |> Enum.map(&hd/1)

      assert names == ["Flora of North America", "iNaturalist", "Wikipedia"]

      assert has_element?(
               view,
               ~s(#species-external-links a[href="https://floranorthamerica.org/x"][target=_blank]),
               "floranorthamerica.org"
             )

      assert has_element?(
               view,
               ~s(#species-external-links a[href="https://en.wikipedia.org/wiki/Quercus_#{alba}"])
             )
    end

    test "sources: each linked to its page, with its original page", %{conn: conn} = ctx do
      {:ok, view, _html} = live(conn, ~p"/species/#{ctx.alba}")

      assert has_element?(
               view,
               ~s(#species-sources a[href="/sources/#{ctx.ootw.id}"]),
               ctx.ootw.name
             )

      assert has_element?(
               view,
               ~s(#species-sources a[href="/sources/#{ctx.inat.id}"]),
               ctx.inat.name
             )

      assert has_element?(
               view,
               ~s(#species-sources a.oc-src[href="https://oaksoftheworld.fr/quercus_alba.htm"]),
               "original page"
             )
    end

    test "the cite line never doubles the full stop after an authority", %{conn: conn} do
      for {author, expected} <- [
            {"Torr.", "Torr. http"},
            {"Buckley", "Buckley. http"},
            {nil, ". http"}
          ] do
        species = species_fixture(author: author)
        {:ok, view, _html} = live(conn, ~p"/species/#{species.scientific_name}")

        text =
          view |> element("#species-cite") |> render() |> String.replace(~r/<[^>]+>/, "")

        text = String.replace(text, ~r/\s+/, " ")

        assert text =~ expected
        refute text =~ ".."
      end
    end

    test "the cite line names the site and the page, never a person", %{conn: conn, alba: alba} do
      {:ok, view, _html} = live(conn, ~p"/species/#{alba}")

      assert has_element?(view, "#species-cite", "Oak Compendium.")
      assert has_element?(view, "#species-cite .oc-sci-e", alba)

      assert has_element?(
               view,
               "#species-cite",
               "/species/#{alba} (accessed #{Date.utc_today()})"
             )
    end
  end

  describe "photos" do
    test "the photo column says there are none yet", %{conn: conn, alba: alba} do
      {:ok, view, _html} = live(conn, ~p"/species/#{alba}")
      assert has_element?(view, "#species-main aside #species-photos", "No photos yet.")
    end
  end

  describe "editor actions" do
    test "a visitor sees no Edit menus", %{conn: conn, alba: alba} do
      {:ok, view, _html} = live(conn, ~p"/species/#{alba}")
      refute has_element?(view, "#species-edit-menu")
      refute has_element?(view, "#source-data-menu")
      refute has_element?(view, "a[href^='/workbench']")
    end

    test "the title row's Edit menu opens the workbench and keeps the photos", %{
      conn: conn,
      alba: alba
    } do
      {:ok, view, _html} = conn |> log_in_user(user_fixture()) |> live(~p"/species/#{alba}")

      assert has_element?(
               view,
               ~s(#species-edit-menu #open-in-workbench-btn[href="/workbench/#{alba}"]),
               "Open in workbench"
             )

      assert has_element?(view, "#add-photos-btn", "Add photos from iNaturalist…")
      assert has_element?(view, "#manage-photos-btn", "Manage photos…")

      # Editing the species and its sources' data is the workbench's.
      for removed <- ~w(#edit-species-btn #add-source-btn #delete-species-btn #source-data-menu),
          do: refute(has_element?(view, removed))
    end

    test "the old editing routes are gone", %{conn: conn, alba: alba} do
      conn = log_in_user(conn, user_fixture())
      assert_raise OaksWeb.NotFoundError, fn -> live(conn, "/species/new") end

      for path <- ["/species/#{alba}/edit", "/species/#{alba}/sources/new"],
          do: assert(get(conn, path).status == 404)
    end
  end

  describe "not found" do
    test "an unknown species is a 404 with the not-found page", %{conn: conn} do
      {404, _headers, html} =
        assert_error_sent 404, fn -> get(conn, ~p"/species/nonexistent") end

      assert html =~ "<title>Species not found · Oak Compendium</title>"
      assert html =~ ~r{<h1>\s*Species not found\s*</h1>}
      assert html =~ "/species/nonexistent"
      assert html =~ ~s(value="nonexistent")
      assert html =~ ~r{<a href="/species" class="oc-btn">\s*Species list\s*</a>}
    end

    test "the LiveView raises the not-found error", %{conn: conn} do
      assert_raise OaksWeb.NotFoundError, fn -> live(conn, ~p"/species/nonexistent") end
    end
  end

  describe "synonym redirect" do
    test "redirects to canonical species when synonym is found", %{conn: conn, alba: alba} do
      path = "/species/#{alba}"

      assert {:error, {:live_redirect, %{to: ^path}}} =
               live(conn, ~p"/species/#{alba <> " var. repanda"}")
    end

    test "redirects when the stored synonym includes authorship", %{conn: conn} do
      species = species_fixture(synonyms: ["repanda#{System.unique_integer([:positive])} Michx."])
      [synonym, _author] = species |> Oaks.Species.synonyms() |> hd() |> String.split()
      path = "/species/#{species.scientific_name}"

      assert {:error, {:live_redirect, %{to: ^path}}} = live(conn, ~p"/species/#{synonym}")
    end
  end

  defp count(html, needle), do: html |> String.split(needle) |> length() |> Kernel.-(1)
end
