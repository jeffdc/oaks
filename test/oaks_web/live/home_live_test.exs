defmodule OaksWeb.HomeLiveTest do
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.ImagesFixtures, only: [ready_image_fixture: 1, ready_image_fixture: 2]
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures

  alias Oaks.Images.Image
  alias Oaks.Sources
  alias Oaks.Species
  alias Oaks.Taxonomy

  test "sets the title page with the search across its edge", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/")

    assert html =~ ~r{<h1 id="title-page-title" class="oc-tp-title">\s*Oak <em>Compendium</em>}
    assert html =~ "Oaks, their varieties and their hybrids, and how to tell them apart"
    assert has_element?(view, ~s(form.oc-tp-search[action="/search"] input[name="q"]))
    refute html =~ "29,000"
    refute html =~ "Proposed copy"
  end

  test "counts species apart from hybrids, and the sections and sources", %{conn: conn} do
    species_fixture()
    hybrid_fixture()

    hybrids = Species.count_hybrids()
    species = Species.count() - hybrids
    sections = length(Taxonomy.list_taxa_by_level("section"))
    sources = Sources.list_sources() |> Enum.reject(&(&1.kind == "inaturalist")) |> length()

    {:ok, view, _html} = live(conn, ~p"/")

    for text <- [
          "#{species} species",
          "#{hybrids} hybrids",
          "#{sections} sections",
          "#{sources} sources"
        ] do
      assert has_element?(view, ".oc-tp-counts span", text)
    end
  end

  test "lists the contents, linking only the parts that exist", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    for path <- ~w(/species /taxonomy /sources /about) do
      assert has_element?(view, ~s(#contents a.oc-contents-row[href="#{path}"]))
    end

    assert has_element?(view, "#contents .oc-contents-off", "Identify")
    assert has_element?(view, "#contents .oc-contents-off .oc-status", "In preparation")
  end

  test "features a non-hybrid oak with where it sits and its hybrids", %{conn: conn} do
    name = unique_species_name()
    hybrid_name = "× #{unique_species_name()}"
    formula = "#{name} × palmeri"

    subgenus = taxon_fixture(level: "subgenus")
    section = taxon_fixture(level: "section", parent_id: subgenus.id)
    # Hybrids, so the page's featured oak is the species under test.
    macrocarpa = hybrid_fixture(scientific_name: "macrocarpa")
    palmeri = hybrid_fixture(scientific_name: "palmeri")

    featured =
      species_fixture(
        scientific_name: name,
        author: "Nutt.",
        taxon_id: section.id
      )

    hybrid_fixture(
      scientific_name: hybrid_name,
      parent1_id: featured.id,
      parent2_id: macrocarpa.id
    )

    hybrid_fixture(scientific_name: formula, parent1_id: featured.id, parent2_id: palmeri.id)

    {:ok, view, _html} = live(conn, ~p"/")
    html = render(view)

    assert has_element?(view, "#oak-at-random .oc-sci-e", name)
    assert has_element?(view, "#oak-at-random", "Nutt.")

    assert has_element?(
             view,
             ~s(#random-band a[href="/taxonomy/#{subgenus.name}/#{section.name}"])
           )

    assert html =~
             ~r{with\s*<span class="oc-sci oc-sci-regular[^"]*"><span class="oc-sci-n"><i class="oc-sci-e">macrocarpa</i>}

    # A formula already names both parents, so it has no "with".
    assert has_element?(view, "#oak-at-random .oc-specimen-about", "palmeri")

    refute html =~
             ~r{with\s*<span class="oc-sci oc-sci-regular[^"]*"><span class="oc-sci-n"><i class="oc-sci-e">palmeri</i>}

    assert has_element?(view, ~s(#oak-at-random a[href="/species/#{name}"]), "Open the page")
  end

  test "Show another features a different oak", %{conn: conn} do
    first = species_fixture()
    second = species_fixture()
    hybrid_fixture()

    {:ok, view, _html} = live(conn, ~p"/")
    render(view)

    shown = fn ->
      Enum.find([first, second], fn s ->
        has_element?(view, ~s(#oak-at-random a[href="/species/#{s.scientific_name}"]))
      end)
    end

    before = shown.()
    assert before

    view |> element("button", "Show another") |> render_click()

    assert shown.()
    refute shown.() == before
  end

  test "the live mount keeps the oak the static render picked", %{conn: conn} do
    species_fixture()
    picked = species_fixture()
    species_fixture()

    {:ok, view, _html} =
      conn
      |> put_connect_params(%{"featured" => picked.scientific_name})
      |> live(~p"/")

    assert has_element?(view, ~s(#oak-at-random a[href="/species/#{picked.scientific_name}"]))

    assert has_element?(
             view,
             ~s(#oak-at-random[data-connect-key="featured"][data-connect-value="#{picked.scientific_name}"])
           )
  end

  describe "with photos" do
    test "features only an oak with a photo, its first beside the text", %{conn: conn} do
      species_fixture()
      pictured = species_fixture()
      ready_image_fixture(pictured, %{sort_order: 1, creator: "second"})
      first = ready_image_fixture(pictured, %{sort_order: 0, creator: "first - First Person"})
      ready_image_fixture(species_fixture(), %{status: "failed", path: nil})

      for _ <- 1..5 do
        {:ok, view, _html} = live(conn, ~p"/")

        assert has_element?(
                 view,
                 "#oak-at-random.oc-specimen-plate .oc-sci-e",
                 pictured.scientific_name
               )

        assert has_element?(
                 view,
                 ~s(#oak-at-random .oc-specimen-photo a[href="/species/#{pictured.scientific_name}"] img[src="#{Image.url(first, :medium)}"])
               )

        assert has_element?(view, "#oak-at-random figcaption", "first - First Person")
        assert has_element?(view, "#oak-at-random figcaption", "CC-BY")

        assert has_element?(
                 view,
                 ~s(#oak-at-random figcaption a[href="#{first.sourcelink}"]),
                 "iNaturalist observation"
               )
      end
    end

    test "Show another stays with the oaks that have photos", %{conn: conn} do
      species_fixture()
      pictured = for _ <- 1..2, do: species_fixture()
      Enum.each(pictured, &ready_image_fixture/1)

      {:ok, view, _html} = live(conn, ~p"/")

      for _ <- 1..4 do
        view |> element("button", "Show another") |> render_click()

        assert Enum.any?(pictured, fn s ->
                 has_element?(
                   view,
                   ~s(#oak-at-random a[href="/species/#{s.scientific_name}"]),
                   "Open the page"
                 )
               end)

        assert has_element?(view, "#oak-at-random .oc-specimen-photo img")
      end
    end

    test "a hybrid with a photo isn't featured", %{conn: conn} do
      oak = species_fixture()
      ready_image_fixture(hybrid_fixture())

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(
               view,
               ~s(#oak-at-random a[href="/species/#{oak.scientific_name}"]),
               "Open the page"
             )

      refute has_element?(view, "#oak-at-random .oc-specimen-photo")
    end
  end

  test "lists Oak Compendium first and leaves iNaturalist out, by kind", %{conn: conn} do
    source = source_fixture(name: "Aaa first by name")
    oak_compendium = oak_compendium_fixture()
    inat = source_fixture(name: "Aaa iNaturalist", kind: "inaturalist")

    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, ~s(#home-sources a[href="/sources/#{source.id}"]))
    refute has_element?(view, ~s(#home-sources a[href="/sources/#{inat.id}"]))

    assert has_element?(
             view,
             ~s(#home-sources li:first-child a[href="/sources/#{oak_compendium.id}"])
           )

    assert has_element?(view, "#home-sources li:first-child", "Primary")
  end
end
