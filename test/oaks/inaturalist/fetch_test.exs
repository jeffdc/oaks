defmodule Oaks.INaturalist.FetchTest do
  @moduledoc "Observations by number, in batches, and by a paged search."
  use ExUnit.Case, async: true

  import Oaks.INaturalistFixtures

  alias Oaks.INaturalist
  alias Oaks.INaturalist.{Annotation, Observation, Page}

  @moduletag :capture_log

  # Serves the observations of `ids` that `known` holds, as iNat's batch
  # endpoint does: the ones it doesn't hold are left out.
  defp serve_batches(known, extra \\ fn _path, _params -> 404 end) do
    stub_api(fn
      "/v1/observations", %{"id" => ids} ->
        ids
        |> String.split(",")
        |> Enum.map(&String.to_integer/1)
        |> Enum.filter(&(&1 in known))
        |> Enum.map(&bare_observation/1)
        |> results_json()

      path, params ->
        extra.(path, params)
    end)
  end

  describe "fetch_observation/2" do
    test "labels an annotated observation's annotations, fetching the terms for it" do
      stub_api(fn
        "/v1/observations/900004", _ -> results_json([observation_raw(900_004)])
        "/v1/controlled_terms", _ -> controlled_terms_json()
      end)

      assert {:ok,
              %Observation{annotations: [%Annotation{attribute: "Leaves", value: "Green Leaves"}]}} =
               INaturalist.fetch_observation("900004")

      assert [{"/v1/observations/900004", _}, {"/v1/controlled_terms", _}] = inat_requests()
    end

    test "fetches no terms for an observation without annotations, or when it's given them" do
      stub_api(fn "/v1/observations/" <> id, _ ->
        results_json([observation_raw(String.to_integer(id))])
      end)

      assert {:ok, %Observation{id: 900_001}} = INaturalist.fetch_observation("900001")
      assert [{"/v1/observations/900001", _}] = inat_requests()

      assert {:ok, %Observation{annotations: [%Annotation{attribute: "Given"}]}} =
               INaturalist.fetch_observation("900004",
                 terms: %{36 => %{label: "Given", values: %{}}}
               )

      assert [{"/v1/observations/900004", _}] = inat_requests()
    end

    test "is an error when the terms can't be fetched" do
      stub_api(fn
        "/v1/observations/900004", _ -> results_json([observation_raw(900_004)])
        "/v1/controlled_terms", _ -> 400
      end)

      assert INaturalist.fetch_observation("900004") == {:error, {:http_error, 400}}
    end
  end

  describe "fetch_observations/2" do
    test "fetches the real responses' observations, whole" do
      ids = [900_001, 900_002, 900_003, 900_004]

      stub_api(fn
        "/v1/observations", %{"id" => "900001,900002,900003,900004", "per_page" => "200"} ->
          observations_json()

        "/v1/controlled_terms", _ ->
          controlled_terms_json()
      end)

      assert {:ok, %Page{observations: observations, missing: []}} =
               INaturalist.fetch_observations(ids)

      assert Enum.map(observations, & &1.id) == ids
      assert Enum.sum_by(observations, &length(&1.comments)) == 19
      assert [%Annotation{value: "Green Leaves"}] = List.last(observations).annotations
    end

    test "asks for 200 at a time, each once, and reports the ones iNat doesn't return" do
      ids = Enum.to_list(1..450)
      known = MapSet.new(Enum.reject(ids, &(&1 in [3, 201, 450])))
      serve_batches(known)

      assert {:ok, %Page{observations: observations, missing: [3, 201, 450]}} =
               INaturalist.fetch_observations(ids ++ [1, 2])

      assert length(observations) == 447
      requests = inat_requests()

      assert Enum.map(requests, fn {_, params} -> length(String.split(params["id"], ",")) end) ==
               [200, 200, 50]

      assert Enum.all?(requests, fn {path, params} ->
               path == "/v1/observations" and params["per_page"] == "200"
             end)
    end

    test "is nothing to fetch for no IDs" do
      serve_batches([])
      assert INaturalist.fetch_observations([]) == {:ok, %Page{}}
      assert inat_requests() == []
    end

    test "refuses an ID that isn't a positive integer" do
      for id <- ["12", 0, -1, nil] do
        assert_raise ArgumentError, fn -> INaturalist.fetch_observations([1, id]) end
      end
    end

    test "fetches the terms once, for the first batch with annotations" do
      annotated = fn id ->
        bare_observation(id, %{
          "annotations" => [%{"controlled_attribute_id" => 36, "controlled_value_id" => 38}]
        })
      end

      stub_api(fn
        "/v1/observations", %{"id" => ids} ->
          ids
          |> String.split(",")
          |> Enum.map(&annotated.(String.to_integer(&1)))
          |> results_json()

        "/v1/controlled_terms", _ ->
          controlled_terms_json()
      end)

      assert {:ok, %Page{observations: observations}} =
               INaturalist.fetch_observations(Enum.to_list(1..401))

      assert Enum.all?(
               observations,
               &match?([%Annotation{value: "Green Leaves"}], &1.annotations)
             )

      assert Enum.map(inat_requests(), &elem(&1, 0)) ==
               [
                 "/v1/observations",
                 "/v1/controlled_terms",
                 "/v1/observations",
                 "/v1/observations"
               ]
    end

    test "is the error of a batch that fails" do
      stub_api(fn _path, _params -> 403 end)
      assert INaturalist.fetch_observations([1, 2]) == {:error, {:http_error, 403}}
    end

    test "is an invalid response when iNat gives no results" do
      stub_api(fn _path, _params -> %{"error" => "nope"} end)
      assert INaturalist.fetch_observations([1]) == {:error, :invalid_response}
    end
  end

  describe "stream_observations/2" do
    test "keeps the batches before one that fails, and ends at it" do
      stub_api(fn "/v1/observations", %{"id" => ids} ->
        if String.starts_with?(ids, "201,"), do: 400, else: results_json([bare_observation(1)])
      end)

      assert [{:ok, %Page{observations: [%Observation{id: 1}]}}, {:error, {:http_error, 400}}] =
               Enum.to_list(INaturalist.stream_observations(Enum.to_list(1..600)))

      assert length(inat_requests()) == 2
    end

    test "fetches nothing until it is read" do
      serve_batches(MapSet.new(1..400))
      stream = INaturalist.stream_observations(Enum.to_list(1..400))
      assert inat_requests() == []

      assert [{:ok, %Page{}}] = Enum.take(stream, 1)
      assert length(inat_requests()) == 1
    end
  end

  describe "search_observations/2" do
    # Serves the observations of `ids` matching a search, from id_above,
    # per_page at a time, counting what is left as iNat does.
    defp serve_search(ids) do
      stub_api(fn "/v1/observations", params ->
        above = String.to_integer(params["id_above"])
        left = Enum.filter(ids, &(&1 > above))

        left
        |> Enum.take(String.to_integer(params["per_page"]))
        |> Enum.map(&bare_observation/1)
        |> results_json(length(left))
      end)
    end

    test "walks the pages by ID, each from the last one's highest" do
      ids = Enum.to_list(1..450)
      serve_search(ids)

      pages = Enum.to_list(INaturalist.search_observations(%{taxon_id: 47_851}))

      assert [{:ok, first}, {:ok, second}, {:ok, third}] = pages
      assert {first.last_id, first.total_results} == {200, 450}
      assert {second.last_id, second.total_results} == {400, 250}
      assert {third.last_id, third.total_results} == {450, 50}

      assert Enum.flat_map(pages, fn {:ok, page} -> Enum.map(page.observations, & &1.id) end) ==
               ids

      assert Enum.map(inat_requests(), fn {_, params} -> params["id_above"] end) == [
               "0",
               "200",
               "400"
             ],
             "no request past the last page"
    end

    test "passes the search's params through, and sets the paging its own way" do
      serve_search([])

      params = [
        taxon_id: 47_851,
        user_login: "someone",
        quality_grade: ["research", "needs_id"],
        updated_since: ~U[2026-12-01 08:00:00Z],
        d1: ~D[2026-01-01],
        place_id: nil,
        order: "desc",
        order_by: "observed_on",
        page: 3
      ]

      assert Enum.to_list(INaturalist.search_observations(params)) == []

      assert [{"/v1/observations", sent}] = inat_requests()

      assert sent == %{
               "taxon_id" => "47851",
               "user_login" => "someone",
               "quality_grade" => "research,needs_id",
               "updated_since" => "2026-12-01T08:00:00Z",
               "d1" => "2026-01-01",
               "order" => "asc",
               "order_by" => "id",
               "per_page" => "200",
               "id_above" => "0"
             }
    end

    test "starts after a given id_above, a page of per_page at most 200" do
      serve_search(Enum.to_list(1..30))

      pages = Enum.to_list(INaturalist.search_observations(%{"id_above" => 10, "per_page" => 15}))

      assert [{:ok, %Page{last_id: 25}}, {:ok, %Page{last_id: 30}}] = pages

      assert Enum.map(inat_requests(), fn {_, p} -> {p["id_above"], p["per_page"]} end) == [
               {"10", "15"},
               {"25", "15"}
             ]

      serve_search([])
      Enum.to_list(INaturalist.search_observations(per_page: 1000))
      Enum.to_list(INaturalist.search_observations(%{"per_page" => "50", "id_above" => "7"}))
      Enum.to_list(INaturalist.search_observations(per_page: "many", id_above: -3))

      assert Enum.map(inat_requests(), fn {_, p} -> {p["id_above"], p["per_page"]} end) ==
               [{"0", "200"}, {"7", "50"}, {"0", "200"}]
    end

    test "can be read a page at a time" do
      serve_search(Enum.to_list(1..1000))

      assert [{:ok, %Page{last_id: 200}}] = Enum.take(INaturalist.search_observations(%{}), 1)
      assert length(inat_requests()) == 1
    end

    test "ends at an empty page when iNat gives no count" do
      stub_api(fn "/v1/observations", %{"id_above" => above} ->
        if above == "0", do: %{"results" => [bare_observation(5)]}, else: %{"results" => []}
      end)

      assert [{:ok, %Page{last_id: 5, total_results: nil}}] =
               Enum.to_list(INaturalist.search_observations(%{}))

      assert length(inat_requests()) == 2
    end

    test "ends with an error, after the pages before it" do
      stub_api(fn "/v1/observations", %{"id_above" => above} ->
        if above == "0", do: results_json([bare_observation(5)], 10), else: 502
      end)

      assert [{:ok, %Page{}}, {:error, {:http_error, 502}}] =
               Enum.to_list(INaturalist.search_observations(%{}))
    end

    test "is an invalid response when a page doesn't move past the last" do
      stub_api(fn "/v1/observations", _ -> results_json([bare_observation(5)], 10) end)

      assert [{:ok, %Page{last_id: 5}}, {:error, :invalid_response}] =
               Enum.to_list(INaturalist.search_observations(%{}))

      stub_api(fn "/v1/observations", _ -> results_json([%{"id" => "x"}], 10) end)
      assert [{:error, :invalid_response}] = Enum.to_list(INaturalist.search_observations(%{}))
    end

    test "moves past an observation it can't read, leaving it out" do
      stub_api(fn "/v1/observations", _ ->
        results_json([bare_observation(5), %{"id" => "x"}, bare_observation(9)])
      end)

      assert [{:ok, %Page{last_id: 9, observations: observations}}] =
               Enum.to_list(INaturalist.search_observations(%{}))

      assert Enum.map(observations, & &1.id) == [5, 9]
    end
  end
end
