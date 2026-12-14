defmodule Oaks.Observations.LoadWorker do
  @moduledoc """
  Loads a list of iNat observations (`Oaks.Observations.load/2`): what a
  sync queues for the observations that changed
  (`Oaks.Observations.enqueue_load/1`).

  A failed fetch is tried again later, as is a body whose database changed
  between its dry run and its apply; a body whose records the import
  refuses is not, since they would fail the same way. A load that ran part way
  is safe to run again: it stores nothing twice.
  """
  use Oban.Worker,
    queue: :observations,
    max_attempts: 3,
    unique: [keys: [:inat_ids], states: [:available, :scheduled, :retryable]]

  require Logger

  alias Oaks.Observations

  # Within Lifeline's 10 minutes, so a run still going is never started
  # again beside itself.
  @timeout :timer.minutes(8)

  @doc "The job that loads these iNat numbers."
  @spec new_load([pos_integer()]) :: Oban.Job.changeset()
  def new_load(inat_ids), do: new(%{inat_ids: Enum.uniq(inat_ids)})

  @impl Oban.Worker
  def timeout(_job), do: @timeout

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"inat_ids" => inat_ids}}) do
    case Observations.load(inat_ids) do
      {:ok, summary} ->
        # Counts only: never who observed what, or Jeff's words.
        Logger.info(
          "Observations load: #{length(summary.created)} created, " <>
            "#{length(summary.updated)} refreshed, #{length(summary.set_aside)} set aside, " <>
            "#{summary.materials} materials, #{length(summary.missing)} missing"
        )

        :ok

      {:error, {:fetch, _reason} = error} ->
        {:error, error}

      # The database changed between the dry run and the apply: built again,
      # it may well go through.
      {:error, {:import, import_id, :plan_changed}} ->
        {:error, "the database changed under #{import_id}"}

      {:error, {:import, import_id, _reason}} ->
        {:cancel, "the import refused #{import_id}"}
    end
  end
end
