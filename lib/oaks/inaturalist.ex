defmodule Oaks.INaturalist do
  @moduledoc """
  The iNaturalist API client: the one fetch observations are loaded with,
  and what species photos are imported with.

  - **Observations** come by URL or ID (`fetch_observation/2`), by their IDs
    in batches (`fetch_observations/2`, `stream_observations/2`), or by a
    search, walked a page at a time past iNat's 10,000-result cap
    (`search_observations/2`). All parse to `Oaks.INaturalist.Observation`,
    with everything iNat gives: who said what about it included, picked out
    by no one.
  - **Photos** are downloaded from iNat's photo hosts only
    (`download_photo/1`), and their license codes and observers mapped to
    the values an image stores.

  Every API request names the app, never a person, shares one pace with
  every other, and is retried when iNat is busy or down
  (`Oaks.INaturalist.Client`).
  """

  alias Oaks.INaturalist.{Annotation, Client, Observation, Page, Parser}
  alias Oaks.Licenses

  # iNat's most observations to a request.
  @per_page 200

  @license_map %{
    "cc0" => "Public Domain / CC0",
    "cc-by" => "CC-BY",
    "cc-by-sa" => "CC-BY-SA",
    "cc-by-nc" => "CC-BY-NC",
    "cc-by-nc-sa" => "CC-BY-NC-SA",
    "cc-by-nd" => "CC-BY-ND",
    "cc-by-nc-nd" => "CC-BY-NC-ND"
  }

  @observation_url_pattern ~r{\Ahttps?://(?:www\.)?inaturalist\.org/observations/(\d+)(?:[/?#]|\z)}

  # Photos are downloaded only from iNaturalist's own photo hosts: a photo
  # URL is stored with its import attempt and fetched later by a worker, so
  # nothing else should ever be fetched through it.
  @photo_hosts ["inaturalist-open-data.s3.amazonaws.com", "static.inaturalist.org"]
  @max_photo_redirects 3
  @max_photo_bytes 20_000_000

  @doc """
  The license an image stores for an iNat `license_code`. No code is iNat's
  way of saying All Rights Reserved; a code this list doesn't know is stored
  as All Rights Reserved too (no license we know of was given). Either can be
  imported only with the creator's permission (`Oaks.Licenses`).
  """
  @spec map_license(String.t() | nil) :: String.t()
  def map_license(code) when is_binary(code),
    do: Map.get(@license_map, String.downcase(code), Licenses.all_rights_reserved())

  def map_license(_code), do: Licenses.all_rights_reserved()

  @doc """
  Whether an iNat `license_code` is one this client doesn't know: not a
  Creative Commons code and not the missing (or blank) code that means All
  Rights Reserved. The editor sees such a photo as "No license given"
  (Jeff, 2026-11-25).
  """
  @spec unrecognized_license?(String.t() | nil) :: boolean()
  def unrecognized_license?(code) when is_binary(code),
    do: String.trim(code) != "" and not Map.has_key?(@license_map, String.downcase(code))

  def unrecognized_license?(_code), do: false

  @doc """
  The observation ID in an iNaturalist observation URL or a bare ID.

      iex> Oaks.INaturalist.parse_observation_id("https://www.inaturalist.org/observations/12345?locale=en")
      {:ok, "12345"}
  """
  @spec parse_observation_id(String.t()) :: {:ok, String.t()} | {:error, :invalid_input}
  def parse_observation_id(input) when is_binary(input) do
    input = String.trim(input)

    cond do
      Regex.match?(~r/\A\d+\z/, input) ->
        {:ok, input}

      match = Regex.run(@observation_url_pattern, input) ->
        {:ok, Enum.at(match, 1)}

      true ->
        {:error, :invalid_input}
    end
  end

  def parse_observation_id(_input), do: {:error, :invalid_input}

  @doc """
  Fetches an iNaturalist observation by URL or ID.

  Its annotations are labelled from `opts[:terms]`, or, when it has any,
  from iNat's controlled terms, fetched for it.

  Errors: `:invalid_input`, `:not_found`, `:invalid_response`,
  `{:http_error, status}`, or the transport's exception.
  """
  @spec fetch_observation(String.t(), keyword()) :: {:ok, Observation.t()} | {:error, term()}
  def fetch_observation(input, opts \\ []) do
    with {:ok, id} <- parse_observation_id(input),
         {:ok, json} <- Client.get_json("observations/#{id}"),
         {:ok, results} <- results(json),
         {:ok, terms} <- terms_for(results, opts[:terms]) do
      parse_observation_response(json, terms)
    end
  end

  @doc """
  Fetches observations by their iNat IDs, as one page: those iNat returned,
  and the IDs it didn't (`missing`: deleted, or kept from the public). An
  error in any batch is the result (`stream_observations/2` keeps the
  batches fetched before it).

  Options: `terms`, iNat's controlled terms, to label annotations with;
  without them they are fetched once, when an observation has annotations.
  """
  @spec fetch_observations([pos_integer()], keyword()) :: {:ok, Page.t()} | {:error, term()}
  def fetch_observations(ids, opts \\ []) do
    ids
    |> stream_observations(opts)
    |> Enum.reduce_while({:ok, []}, fn
      {:ok, page}, {:ok, pages} -> {:cont, {:ok, [page | pages]}}
      {:error, _} = error, _pages -> {:halt, error}
    end)
    |> case do
      {:ok, pages} ->
        pages = Enum.reverse(pages)

        {:ok,
         %Page{
           observations: Enum.flat_map(pages, & &1.observations),
           missing: Enum.flat_map(pages, & &1.missing)
         }}

      error ->
        error
    end
  end

  @doc """
  A lazy stream of observations by their iNat IDs, #{@per_page} to a request
  (iNat's most), duplicates asked for once: `{:ok, page}` for each batch,
  its `missing` the batch's IDs iNat didn't return. A batch that fails is
  `{:error, reason}`, and ends the stream. Options as `fetch_observations/2`.

  Raises `ArgumentError` for an ID that isn't a positive integer.
  """
  @spec stream_observations([pos_integer()], keyword()) ::
          Enumerable.t({:ok, Page.t()} | {:error, term()})
  def stream_observations(ids, opts \\ []) do
    Enum.each(ids, fn
      id when is_integer(id) and id > 0 -> :ok
      id -> raise ArgumentError, "not an iNaturalist observation ID: #{inspect(id)}"
    end)

    ids
    |> Enum.uniq()
    |> Enum.chunk_every(@per_page)
    |> Stream.transform({:ok, opts[:terms]}, fn
      _batch, :halted ->
        {:halt, :halted}

      batch, {:ok, terms} ->
        case fetch_batch(batch, terms) do
          {:ok, page, terms} -> {[{:ok, page}], {:ok, terms}}
          {:error, _} = error -> {[error], :halted}
        end
    end)
  end

  defp fetch_batch(ids, terms) do
    with {:ok, json} <-
           Client.get_json("observations", id: Enum.join(ids, ","), per_page: @per_page),
         {:ok, results} <- results(json),
         {:ok, terms} <- terms_for(results, terms) do
      observations = parse_results(results, terms)
      returned = MapSet.new(observations, & &1.id)

      {:ok, %Page{observations: observations, missing: Enum.reject(ids, &(&1 in returned))},
       terms}
    end
  end

  @doc """
  A lazy stream of the observations an iNat search finds, a page at a time:
  `{:ok, page}` for each page that has any, or `{:error, reason}`, which
  ends the stream. Reduce it, or take from it, to hold no more than a page.

  `params` are iNat's observation search params (`taxon_id`, `user_login`,
  `quality_grade`, `updated_since`, ...), as a map or keyword list, passed
  as they are: a list is joined with commas, a date or time is sent in ISO
  8601. The stream walks in observation ID order, each page starting above
  the last one's highest ID (`id_above`), so it isn't held to the 10,000
  results iNat pages to: an `id_above` param starts it after that ID, and
  `per_page` (#{@per_page}, iNat's most) sets the page size. `order`,
  `order_by` and `page` are the stream's own, and are ignored.

  Options as `fetch_observations/2`.
  """
  @spec search_observations(map() | keyword(), keyword()) ::
          Enumerable.t({:ok, Page.t()} | {:error, term()})
  def search_observations(params, opts \\ []) do
    {id_above, per_page, query} = search_query(params)

    Stream.unfold({id_above, opts[:terms]}, fn
      :done ->
        nil

      {id_above, terms} ->
        case search_page(query, per_page, id_above, terms) do
          {:ok, :empty} -> nil
          {:ok, page, :last, _terms} -> {{:ok, page}, :done}
          {:ok, page, :more, terms} -> {{:ok, page}, {page.last_id, terms}}
          {:error, _} = error -> {error, :done}
        end
    end)
  end

  defp search_page(query, per_page, id_above, terms) do
    params =
      query ++ [order_by: "id", order: "asc", per_page: per_page, id_above: id_above]

    with {:ok, json} <- Client.get_json("observations", params),
         {:ok, results} <- results(json) do
      ids = for %{"id" => id} <- results, is_integer(id), do: id

      cond do
        results == [] -> {:ok, :empty}
        ids == [] or Enum.max(ids) <= id_above -> {:error, :invalid_response}
        true -> search_result(json, results, Enum.max(ids), terms)
      end
    end
  end

  defp search_result(json, results, last_id, terms) do
    with {:ok, terms} <- terms_for(results, terms) do
      total = json["total_results"]

      page = %Page{
        observations: parse_results(results, terms),
        last_id: last_id,
        total_results: if(is_integer(total), do: total)
      }

      # With id_above, iNat counts what is left from this page on.
      more = if is_integer(total) and total <= length(results), do: :last, else: :more
      {:ok, page, more, terms}
    end
  end

  @reserved_params ~w(order order_by page id_above per_page)

  defp search_query(params) do
    params = Map.new(params, fn {key, value} -> {to_string(key), value} end)

    query =
      for {key, value} <- Enum.sort(params),
          key not in @reserved_params,
          value = param_value(value),
          value != nil,
          do: {key, value}

    id_above = count_param(params["id_above"], 0)
    per_page = params["per_page"] |> count_param(@per_page) |> min(@per_page) |> max(1)
    {id_above, per_page, query}
  end

  defp count_param(n, _default) when is_integer(n) and n >= 0, do: n

  defp count_param(text, default) when is_binary(text) do
    case Integer.parse(text) do
      {n, ""} when n >= 0 -> n
      _ -> default
    end
  end

  defp count_param(_value, default), do: default

  defp param_value(nil), do: nil
  defp param_value([]), do: nil
  defp param_value(list) when is_list(list), do: Enum.map_join(list, ",", &param_value/1)
  defp param_value(%Date{} = date), do: Date.to_iso8601(date)
  defp param_value(%DateTime{} = time), do: DateTime.to_iso8601(time)
  defp param_value(%NaiveDateTime{} = time), do: NaiveDateTime.to_iso8601(time)
  defp param_value(value), do: to_string(value)

  @doc """
  iNat's controlled terms, the labels of the attributes and values its
  annotations name. Fetch them once for a run of fetches and pass them as
  their `terms` option.
  """
  @spec fetch_annotation_terms() :: {:ok, Annotation.terms()} | {:error, term()}
  def fetch_annotation_terms do
    with {:ok, json} <- Client.get_json("controlled_terms") do
      Parser.annotation_terms(json)
    end
  end

  defp terms_for(_results, terms) when is_map(terms), do: {:ok, terms}

  defp terms_for(results, nil) do
    if Enum.any?(results, &match?(%{"annotations" => [_ | _]}, &1)),
      do: fetch_annotation_terms(),
      else: {:ok, nil}
  end

  defp results(%{"results" => results}) when is_list(results), do: {:ok, results}
  defp results(_json), do: {:error, :invalid_response}

  # An observation iNat gave without an ID is left out.
  defp parse_results(results, terms) do
    for raw <- results, {:ok, observation} <- [Parser.observation(raw, terms)], do: observation
  end

  @doc """
  Downloads a photo's bytes from one of iNaturalist's photo hosts.

  A redirect is followed only to another of those hosts, and at most
  #{@max_photo_redirects} times. A photo larger than #{div(@max_photo_bytes, 1_000_000)} MB is
  refused, so one download can't exhaust the machine's memory.

  Errors: `:invalid_url` for any other URL (or a redirect to one),
  `:too_many_redirects`, `:too_large`, `{:http_error, status}`, or the
  transport's exception.
  """
  @spec download_photo(String.t()) :: {:ok, binary()} | {:error, term()}
  def download_photo(url) when is_binary(url), do: download_photo(url, @max_photo_redirects)

  defp download_photo(url, redirects_left) do
    if photo_url?(url) do
      url
      |> Req.get(Keyword.merge(Client.request_options(), redirect: false, into: &collect_photo/2))
      |> photo_response(url, redirects_left)
    else
      {:error, :invalid_url}
    end
  end

  defp photo_response({:ok, %Req.Response{} = response}, url, redirects_left) do
    cond do
      Req.Response.get_private(response, :too_large) -> {:error, :too_large}
      response.status in [301, 302, 303, 307, 308] -> follow(response, url, redirects_left)
      response.status == 200 and response.body != "" -> {:ok, response.body}
      true -> {:error, {:http_error, response.status}}
    end
  end

  defp photo_response({:error, exception}, _url, _redirects_left), do: {:error, exception}

  defp follow(_response, _url, 0), do: {:error, :too_many_redirects}

  defp follow(response, url, redirects_left) do
    case Req.Response.get_header(response, "location") do
      [location | _] ->
        download_photo(URI.to_string(URI.merge(url, location)), redirects_left - 1)

      [] ->
        {:error, {:http_error, response.status}}
    end
  end

  # Collects the body as it streams in, stopping once it passes the limit.
  defp collect_photo({:data, data}, {request, response}) do
    body = if is_binary(response.body), do: response.body <> data, else: data

    if byte_size(body) > @max_photo_bytes do
      {:halt, {request, Req.Response.put_private(%{response | body: ""}, :too_large, true)}}
    else
      {:cont, {request, %{response | body: body}}}
    end
  end

  @doc "Whether `url` is on one of iNaturalist's photo hosts, over HTTPS."
  @spec photo_url?(String.t()) :: boolean()
  def photo_url?(url) when is_binary(url) do
    match?(%URI{scheme: "https", host: host} when host in @photo_hosts, URI.parse(url))
  end

  @doc """
  Parses the API's response for one observation, its annotations labelled
  from `terms` (`fetch_annotation_terms/0`).
  """
  @spec parse_observation_response(map(), Annotation.terms() | nil) ::
          {:ok, Observation.t()} | {:error, :not_found | :invalid_response}
  def parse_observation_response(json, terms \\ nil)

  def parse_observation_response(%{"results" => [raw | _]}, terms),
    do: Parser.observation(raw, terms)

  def parse_observation_response(%{"results" => []}, _terms), do: {:error, :not_found}
  def parse_observation_response(_json, _terms), do: {:error, :invalid_response}

  @doc """
  The creator an image credits: the observer's login, followed by their
  display name when they have one that differs from it.

      iex> Oaks.INaturalist.format_creator("janedoe", "Jane Doe")
      "janedoe - Jane Doe"
  """
  @spec format_creator(String.t(), String.t() | nil) :: String.t()
  def format_creator(login, name) do
    case name && String.trim(name) do
      blank when blank in [nil, "", login] -> login
      name -> "#{login} - #{name}"
    end
  end
end
