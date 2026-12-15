defmodule Oaks.INaturalistFixtures do
  @moduledoc """
  iNaturalist API test helpers: real responses, trimmed, and a `Req.Test`
  stub of the API (no test reaches iNaturalist).

  `inaturalist/observations.json` is `/v1/observations?id=...` for four
  observations: one with coordinates, one obscured, one private with
  observation fields, one annotated. Every user but jeffdc, their words, and
  the IDs that lead back to the real observations and photos are made up,
  as are the taxa's ancestries (`ancestor_ids`), but for Quercus (47851)
  and its ancestors.
  `inaturalist/controlled_terms.json` is `/v1/controlled_terms`.
  """

  alias Oaks.INaturalist

  @observations Path.expand("inaturalist/observations.json", __DIR__)
  @controlled_terms Path.expand("inaturalist/controlled_terms.json", __DIR__)
  @external_resource @observations
  @external_resource @controlled_terms

  @doc "The batch response, decoded."
  def observations_json, do: @observations |> File.read!() |> Jason.decode!()

  @doc "One observation of the batch response, by its ID."
  def observation_raw(id), do: Enum.find(observations_json()["results"], &(&1["id"] == id))

  @doc "`/v1/controlled_terms`, decoded."
  def controlled_terms_json, do: @controlled_terms |> File.read!() |> Jason.decode!()

  @doc "A bare observation as the API gives it, with `id`, and `attrs` merged in."
  def bare_observation(id, attrs \\ %{}) do
    Map.merge(%{"id" => id, "quality_grade" => "research", "photos" => []}, attrs)
  end

  @doc "A search or batch response of `results`, with `total` as its count."
  def results_json(results, total \\ nil) do
    %{"total_results" => total || length(results), "page" => 1, "results" => results}
  end

  @doc """
  Stubs the API with `respond`, given the request's path and its query
  params (a map), and returning a JSON map to send, a status, or
  `{status, headers}`. Sends the test `{:inat_request, path, params}` for
  each request.
  """
  def stub_api(respond) do
    test_pid = self()

    Req.Test.stub(INaturalist, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      send(test_pid, {:inat_request, conn.request_path, conn.query_params})

      respond(conn, respond.(conn.request_path, conn.query_params))
    end)
  end

  defp respond(conn, json) when is_map(json), do: Req.Test.json(conn, json)
  defp respond(conn, status) when is_integer(status), do: respond(conn, {status, []})

  defp respond(conn, {status, headers}) do
    headers
    |> Enum.reduce(conn, fn {k, v}, conn -> Plug.Conn.put_resp_header(conn, k, v) end)
    |> Plug.Conn.send_resp(status, "")
  end

  @doc "The requests the stub has seen so far, oldest first, as `{path, params}`."
  def inat_requests do
    receive do
      {:inat_request, path, params} -> [{path, params} | inat_requests()]
    after
      0 -> []
    end
  end
end
