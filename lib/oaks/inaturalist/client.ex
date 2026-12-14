defmodule Oaks.INaturalist.Client do
  @moduledoc """
  Requests to iNaturalist's API. Every one names the app, never a person,
  waits its turn with `Oaks.INaturalist.Pacer`, and is tried again, after a
  growing wait, when iNat is busy (429), failing (5xx) or out of reach.

  Set in `config :oaks, Oaks.INaturalist`:

  - `pace_ms`: the least time between two requests (1000).
  - `max_retries`: how many times a request is tried again (4).
  - `retry_base_ms`: the wait before the first retry, doubling for each
    one after (2000). A `retry-after` header from iNat is waited for when
    it is longer.
  - `max_backoff_ms`: the longest wait before a retry (60 000).
  - `req_options`: Req options added to every request (tests route them to
    a `Req.Test` stub, so no test reaches iNaturalist).

  Tests set `pace_ms` and `max_backoff_ms` to 0, so they never wait.
  """

  require Logger

  alias Oaks.INaturalist.Pacer

  @api_base "https://api.inaturalist.org/v1"
  @user_agent "OakCompendium/1.0 (oakcompendium.org)"

  @retry_statuses [429, 500, 502, 503, 504]

  @doc """
  GETs an API path (under `/v1`) with query `params`, as JSON.

  Errors: `:not_found`, `:invalid_response` (a 200 that isn't a JSON object),
  `{:http_error, status}`, or the transport's exception.
  """
  @spec get_json(String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def get_json(path, params \\ []), do: get_json(path, params, 0)

  defp get_json(path, params, retries) do
    pace()

    case Req.get(
           "#{@api_base}/#{path}",
           Keyword.merge(request_options(), params: params, retry: false)
         ) do
      {:ok, %Req.Response{status: 200, body: body}} when is_map(body) ->
        {:ok, body}

      {:ok, %Req.Response{status: 200}} ->
        {:error, :invalid_response}

      {:ok, %Req.Response{status: 404}} ->
        {:error, :not_found}

      {:ok, %Req.Response{status: status} = response} when status in @retry_statuses ->
        retry_or_fail(path, params, retries, "returned #{status}", retry_after(response), {
          :http_error,
          status
        })

      {:ok, %Req.Response{status: status}} ->
        # The path alone: a search's params can name a person.
        Logger.warning("iNaturalist API returned #{status} for #{path}")
        {:error, {:http_error, status}}

      {:error, exception} ->
        retry_or_fail(path, params, retries, Exception.message(exception), nil, exception)
    end
  end

  defp retry_or_fail(path, params, retries, what, retry_after, error) do
    if retries < config(:max_retries, 4) do
      wait =
        backoff_ms(
          retries + 1,
          retry_after,
          config(:retry_base_ms, 2_000),
          config(:max_backoff_ms, 60_000)
        )

      Logger.warning("iNaturalist API #{what} for #{path}; retrying in #{wait}ms")
      sleep(wait)
      get_json(path, params, retries + 1)
    else
      Logger.warning("iNaturalist API #{what} for #{path}; giving up")
      {:error, error}
    end
  end

  @doc """
  The wait before retry number `retry` (from 1): `base_ms` doubled for each
  retry before it, or iNat's `retry-after` (in seconds) when that is longer,
  but never more than `max_ms`.

      iex> for retry <- 1..4, do: Oaks.INaturalist.Client.backoff_ms(retry, nil, 2_000, 60_000)
      [2_000, 4_000, 8_000, 16_000]

      iex> Oaks.INaturalist.Client.backoff_ms(1, 30, 2_000, 60_000)
      30_000

      iex> Oaks.INaturalist.Client.backoff_ms(7, nil, 2_000, 60_000)
      60_000
  """
  @spec backoff_ms(pos_integer(), non_neg_integer() | nil, non_neg_integer(), non_neg_integer()) ::
          non_neg_integer()
  def backoff_ms(retry, retry_after_s, base_ms, max_ms) do
    min(max(base_ms * Integer.pow(2, retry - 1), (retry_after_s || 0) * 1_000), max_ms)
  end

  # Only the delay-seconds form: iNat isn't known to send the date form.
  defp retry_after(response) do
    with [value | _] <- Req.Response.get_header(response, "retry-after"),
         {seconds, ""} when seconds >= 0 <- Integer.parse(String.trim(value)) do
      seconds
    else
      _ -> nil
    end
  end

  defp pace, do: sleep(Pacer.reserve(config(:pace_ms, 1_000)))

  defp sleep(0), do: :ok
  defp sleep(ms), do: Process.sleep(ms)

  @doc """
  The Req options every iNaturalist request is made with: the app's user
  agent and a timeout, then the configured `req_options`.
  """
  @spec request_options() :: keyword()
  def request_options do
    [headers: [{"user-agent", @user_agent}], receive_timeout: 30_000] ++ config(:req_options, [])
  end

  defp config(key, default),
    do: Keyword.get(Application.get_env(:oaks, Oaks.INaturalist, []), key, default)
end
