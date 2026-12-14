defmodule OaksWeb.Workbench.ObservationAddTest do
  @moduledoc """
  Adding an observation by its iNat URL in the workbench, from any page,
  in a dialog over it, with iNat stubbed: fetched once, previewed, added
  at iNat's taxon with one key (or Jeff's ID, or one picked), then open
  for classifying where it landed, here or on its page; one already
  stored opens, or the dialog says where; and the observations placed
  nowhere, placed with one key.
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.INaturalistFixtures
  import Oaks.ObservationsFixtures
  import Oaks.SpeciesFixtures

  alias Oaks.Observations
  alias OaksWeb.Workbench

  @moduletag :capture_log

  setup :register_and_log_in_user

  setup do
    inat = species_fixture()
    jeff = species_fixture()
    %{inat: inat, jeff: jeff}
  end

  # Serves 900002 with iNat's taxon and Jeff's current ID set to these
  # names (900003 as it is: a gall wasp), or `status` for anything.
  defp serve(inat_name, jeff_name) do
    stub_api(fn
      "/v1/observations/" <> id, _params ->
        id |> String.to_integer() |> raw(inat_name, jeff_name) |> List.wrap() |> results_json()

      "/v1/controlled_terms", _params ->
        controlled_terms_json()
    end)
  end

  defp raw(900_002, inat_name, jeff_name) do
    raw = observation_raw(900_002)

    identifications =
      Enum.map(raw["identifications"], fn
        %{"user" => %{"login" => "jeffdc"}, "current" => true} = id ->
          put_in(id, ["taxon"], %{"id" => 1, "name" => jeff_name, "rank" => "species"})

        id ->
          id
      end)

    %{
      raw
      | "taxon" => %{raw["taxon"] | "name" => inat_name, "rank" => "species"},
        "identifications" => identifications
    }
  end

  defp raw(id, _inat_name, _jeff_name), do: observation_raw(id)

  defp observations(conn, species),
    do: live(conn, Workbench.species_path(species.scientific_name, {:entry, "observations"}))

  # Opens the add dialog with the list's button, and pastes `input` in it.
  defp paste(view, input) do
    unless has_element?(view, "#observation-add-form") do
      view |> element("[data-add-observation]") |> render_click()
    end

    view |> form("#observation-add-form", %{"url" => input}) |> render_submit()
    render_async(view)
  end

  defp fetches, do: Enum.count(inat_requests(), &match?({"/v1/observations/" <> _, _}, &1))

  defp species_ref(species), do: %{level: "species", name: species.scientific_name}

  # Follows a navigation the page made, to the page it went to.
  defp follow({:error, {:live_redirect, %{to: path}}}, conn) do
    {:ok, view, _html} = live(conn, path)
    {path, view}
  end

  describe "the dialog on a species page" do
    test "fetches a pasted URL once and previews it; Enter adds it here at iNat's taxon, open",
         %{conn: conn} = ctx do
      serve("Quercus #{ctx.inat.scientific_name}", "Quercus #{ctx.inat.scientific_name}")
      {:ok, view, _html} = observations(conn, ctx.inat)
      view |> element("[data-add-observation]") |> render_click()
      assert has_element?(view, "#observation-add-dialog #observation-add-input")

      view
      |> form("#observation-add-form", %{
        "url" => "https://www.inaturalist.org/observations/900002"
      })
      |> render_submit()

      assert has_element?(view, "[data-fetching]")
      render_async(view)

      assert has_element?(view, "#observation-add-preview", "Michigan")
      assert has_element?(view, "#observation-add-preview", "I would say for sure not Q velutina")
      assert has_element?(view, "#observation-add-preview img")
      assert has_element?(view, "#observation-add-preview [data-description]")

      assert has_element?(
               view,
               ~s|#observation-add-preview [data-choice="1"]|,
               ctx.inat.scientific_name
             )

      refute has_element?(view, ~s|#observation-add-preview [data-choice="2"]|)

      view |> element(~s|#observation-add-preview [data-choice="1"]|) |> render_click()

      assert %{id: id, species_id: species_id} = Observations.get_by_inat_id(900_002)
      assert species_id == ctx.inat.id
      assert fetches() == 1
      refute has_element?(view, "#observation-add-dialog")
      assert has_element?(view, "#observation-#{id}-trait-input[data-observation-first]")
    end

    test "adds at Jeff's ID, when it differs, and goes there, open", %{conn: conn} = ctx do
      serve("Quercus #{ctx.inat.scientific_name}", "Quercus #{ctx.jeff.scientific_name}")
      {:ok, view, _html} = observations(conn, ctx.inat)
      paste(view, "900002")

      {path, view} =
        view
        |> element(~s|#observation-add-preview [data-choice="2"]|)
        |> render_click()
        |> follow(conn)

      assert path == Workbench.observations_path(species_ref(ctx.jeff), 900_002)
      assert %{id: id, species_id: species_id} = Observations.get_by_inat_id(900_002)
      assert species_id == ctx.jeff.id
      assert has_element?(view, "#observation-#{id}-trait-input")
    end

    test "with iNat's taxon not one of ours, nothing is chosen and another is picked",
         %{conn: conn} = ctx do
      serve(nil, nil)
      {:ok, view, _html} = observations(conn, ctx.inat)
      paste(view, "900003")

      refute has_element?(view, "#observation-add-preview [data-choice]")
      assert has_element?(view, "#observation-add-preview", "isn't one of ours")
      assert has_element?(view, "#observation-add-subject[data-observation-first]")

      view
      |> form("#observation-add-subject-form", %{"subject" => "Q. #{ctx.inat.scientific_name}"})
      |> render_submit()

      assert Observations.get_by_inat_id(900_003).species_id == ctx.inat.id
    end

    test "one already stored isn't fetched: it opens here, or the dialog says where",
         %{conn: conn} = ctx do
      serve(nil, nil)
      here = observation_fixture(inat_id: 900_002, species_id: ctx.inat.id)
      observation_fixture(inat_id: 900_001, species_id: ctx.jeff.id)
      {:ok, view, _html} = observations(conn, ctx.inat)

      paste(view, "https://www.inaturalist.org/observations/900002")
      refute has_element?(view, "#observation-add-dialog")
      assert has_element?(view, "#observation-#{here.id}-trait-input")

      paste(view, "900001")
      assert has_element?(view, "[data-add-note]", "Already have it, placed at")
      assert has_element?(view, "[data-add-note]", ctx.jeff.scientific_name)

      assert has_element?(
               view,
               ~s|[data-go-stored][href="#{Workbench.observations_path(species_ref(ctx.jeff), 900_001)}"]|
             )

      assert fetches() == 0
    end

    test "fetch errors show under the field, and Esc closes the dialog", %{conn: conn} = ctx do
      {:ok, view, _html} = observations(conn, ctx.inat)

      paste(view, "nigra")
      assert has_element?(view, "[data-field-error=observation-add]", "address or number")

      stub_api(fn _path, _params -> results_json([]) end)
      paste(view, "900009")
      assert has_element?(view, "[data-field-error=observation-add]", "no observation")

      stub_api(fn _path, _params -> 500 end)
      paste(view, "900009")
      assert has_element?(view, "[data-field-error=observation-add]", "Couldn't reach")

      serve(nil, nil)
      paste(view, "900003")
      assert has_element?(view, "#observation-add-preview")
      render_hook(view, "wb:escape", %{})
      refute has_element?(view, "#observation-add-dialog")
      refute Observations.get_by_inat_id(900_003)
    end
  end

  test "observations placed nowhere are listed on the genus' page, and placed with one key",
       %{conn: conn} = ctx do
    unplaced =
      observation_fixture(
        inat_taxon_name: "Quercus #{ctx.inat.scientific_name}",
        inat_taxon_rank: "species",
        jeff_taxon_name: "Quercus #{ctx.jeff.scientific_name}",
        jeff_taxon_rank: "species"
      )

    {:ok, index, _html} = live(conn, ~p"/workbench")
    assert has_element?(index, "#unplaced-observations", "not placed yet")

    {:ok, view, _html} = live(conn, Workbench.taxon_path([]))
    observation = "#unplaced #observation-#{unplaced.id}"
    assert has_element?(view, observation <> ~s| [data-choice="1"]|, ctx.inat.scientific_name)
    assert has_element?(view, observation <> ~s| [data-choice="2"]|, ctx.jeff.scientific_name)

    view |> element(observation <> ~s| [data-choice="1"]|) |> render_click()

    assert Observations.get_observation(unplaced.id).species_id == ctx.inat.id
    refute has_element?(view, observation)
  end

  describe "from the palette" do
    defp palette(view, query) do
      render_hook(view, "wb:palette", %{})
      view |> element("#palette form") |> render_change(%{q: query})
    end

    defp choose(view),
      do: view |> with_target("#palette") |> render_hook("choose", %{"peek" => false})

    test "on the index, a pasted URL opens the dialog there, and the add lands on its page",
         %{conn: conn} = ctx do
      serve("Quercus #{ctx.inat.scientific_name}", "Quercus #{ctx.inat.scientific_name}")
      {:ok, view, _html} = live(conn, ~p"/workbench")

      html = palette(view, "https://www.inaturalist.org/observations/900002")
      assert html =~ "Add iNat 900002"
      refute html =~ "on the genus page"

      choose(view)
      render_async(view)
      assert has_element?(view, "#observation-add-preview", "Michigan")

      {path, view} =
        view
        |> element(~s|#observation-add-preview [data-choice="1"]|)
        |> render_click()
        |> follow(conn)

      assert path == Workbench.observations_path(species_ref(ctx.inat), 900_002)
      %{id: id} = Observations.get_by_inat_id(900_002)
      assert has_element?(view, "#observation-#{id}-trait-input")
      assert fetches() == 1
    end

    test "on a species page, one added elsewhere lands on its own page", %{conn: conn} = ctx do
      serve("Quercus #{ctx.inat.scientific_name}", "Quercus #{ctx.inat.scientific_name}")
      {:ok, view, _html} = live(conn, Workbench.species_path(ctx.jeff.scientific_name, nil))

      palette(view, "900002")
      choose(view)
      render_async(view)

      {path, view} =
        view
        |> element(~s|#observation-add-preview [data-choice="1"]|)
        |> render_click()
        |> follow(conn)

      assert path == Workbench.observations_path(species_ref(ctx.inat), 900_002)
      %{id: id} = Observations.get_by_inat_id(900_002)
      assert has_element?(view, "#context-panel #observation-#{id}-trait-input")
    end

    test "on the sources page, one added unplaced lands with the others", %{conn: conn} do
      serve(nil, nil)
      {:ok, view, _html} = live(conn, ~p"/workbench/sources")

      palette(view, "900003")
      choose(view)
      render_async(view)

      {path, view} =
        view
        |> element("#observation-add-preview button", "add unplaced")
        |> render_click()
        |> follow(conn)

      assert path == Workbench.observations_path(nil, 900_003)
      %{id: id} = Observations.get_by_inat_id(900_003)
      assert has_element?(view, "#unplaced #observation-#{id}-place-input")
    end

    test "a number already stored goes to it, unfetched, open", %{conn: conn} = ctx do
      stored = observation_fixture(species_id: ctx.inat.id)
      {:ok, view, _html} = live(conn, ~p"/workbench")

      html = palette(view, to_string(stored.inat_id))
      assert html =~ "Go to iNat #{stored.inat_id}"
      assert html =~ "placed at"

      choose(view)
      {path, _flash} = assert_redirect(view)
      {:ok, view, _html} = live(conn, path)

      assert has_element?(view, "#observation-#{stored.id}-trait-input")
      assert fetches() == 0
    end

    test "words of \"add observation\" open the dialog on its field, where you are",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/workbench")

      html = palette(view, "add obs")
      assert html =~ "Add observation…"

      choose(view)
      assert has_element?(view, "#observation-add-dialog #observation-add-input")
      refute has_element?(view, "#observation-add-preview")
    end
  end
end
