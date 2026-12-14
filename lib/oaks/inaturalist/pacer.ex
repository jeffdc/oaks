defmodule Oaks.INaturalist.Pacer do
  @moduledoc """
  Spaces the app's requests to iNaturalist's API: iNat asks for no more than
  60 a minute. There is one pacer for the whole app, so a backfill, a sync
  and an editor's fetch share the one budget.

  A caller reserves the next free slot and waits for it itself
  (`Oaks.INaturalist.Client`), so callers go in the order they asked and the
  pacer is never held up by a wait.
  """

  use GenServer

  @doc "Starts the pacer, registered as `:name` (this module by default)."
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, :ok, name: Keyword.get(opts, :name, __MODULE__))
  end

  @doc """
  Reserves the next slot for a request, at least `interval_ms` after the one
  reserved before it, and returns how long the caller must wait for it, in
  milliseconds.
  """
  @spec reserve(non_neg_integer(), GenServer.server()) :: non_neg_integer()
  def reserve(interval_ms, server \\ __MODULE__)
      when is_integer(interval_ms) and interval_ms >= 0,
      do: GenServer.call(server, {:reserve, interval_ms})

  @doc """
  The wait for a request at `now`, and the next free slot, when `free_at` is
  the current one (all in milliseconds).

      iex> Oaks.INaturalist.Pacer.next_slot(5_000, 4_200, 1_000)
      {800, 6_000}

      iex> Oaks.INaturalist.Pacer.next_slot(5_000, 9_000, 1_000)
      {0, 10_000}
  """
  @spec next_slot(integer(), integer(), non_neg_integer()) :: {non_neg_integer(), integer()}
  def next_slot(free_at, now, interval_ms) do
    slot = max(free_at, now)
    {slot - now, slot + interval_ms}
  end

  @impl true
  def init(:ok), do: {:ok, System.monotonic_time(:millisecond)}

  @impl true
  def handle_call({:reserve, interval_ms}, _from, free_at) do
    {wait, free_at} = next_slot(free_at, System.monotonic_time(:millisecond), interval_ms)
    {:reply, wait, free_at}
  end
end
