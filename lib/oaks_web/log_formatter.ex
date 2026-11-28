defmodule OaksWeb.LogFormatter do
  @moduledoc """
  Production's log formatter: LoggerJSON's `Basic` formatter, given each
  event without its `conn`.

  Bandit logs every 5xx crash with the request's `conn` in the metadata,
  and `Basic` turns any `conn` into a `request` block: the client's IP
  address (from `x-forwarded-for`, which on Fly is the visitor's), its user
  agent and the path, which for a setup link holds the live token. The
  privacy page promises IP addresses are never logged (rule W6), so the
  `conn` is dropped first. A crash line keeps its message, stack trace and
  request ID, which is enough to find it.

  Set in `config/runtime.exs`'s production block:

      config :logger, :default_handler, formatter: OaksWeb.LogFormatter.new(metadata: :all)
  """

  alias LoggerJSON.Formatters.Basic

  @doc "The formatter for the logger handler, taking `Basic.new/1`'s options."
  @spec new(keyword()) :: {module(), {module(), term()}}
  def new(opts \\ []), do: {__MODULE__, Basic.new(opts)}

  @doc false
  @spec format(:logger.log_event(), {module(), term()}) :: iodata()
  def format(%{meta: meta} = event, {formatter, config}) do
    formatter.format(%{event | meta: Map.delete(meta, :conn)}, config)
  end
end
