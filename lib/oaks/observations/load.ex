defmodule Oaks.Observations.Load do
  @moduledoc """
  Loads observations from iNat in the app: fetches them once
  (`Oaks.INaturalist`), builds the import bodies (`Oaks.Observations.Build`)
  and runs each through the import (`Oaks.Import`), dry run then apply, as
  the endpoint does. What is applied is what was built from the one fetch:
  iNat is never asked again to apply it.

  The bodies apply one at a time, so a load that fails part way keeps the
  bodies before the one that failed. Loading again is safe: a comment
  already stored isn't stored twice, and an observation stored is
  refreshed.
  """

  require Logger

  alias Oaks.Import
  alias Oaks.INaturalist
  alias Oaks.INaturalist.Page
  alias Oaks.Observations
  alias Oaks.Observations.Build

  @typedoc """
  What a load did: every observation fetched, by iNat number, with its id
  now stored; the iNat numbers it created, refreshed (`updated`), and left
  as they were because they are set aside; the new ones it left unplaced;
  how many materials it stored; and the numbers iNat didn't return
  (`missing`: deleted, or kept from the public), which it left alone.
  """
  @type summary :: %{
          observations: %{pos_integer() => integer()},
          created: [pos_integer()],
          updated: [pos_integer()],
          set_aside: [pos_integer()],
          unplaced: [pos_integer()],
          materials: non_neg_integer(),
          missing: [pos_integer()]
        }

  @typedoc """
  Why a load stopped: the fetch's error (`{:fetch, reason}`) or a body the
  import refused (`{:import, import_id, errors}`: its records' errors,
  `:plan_changed` or `:import_id_conflict`).
  """
  @type error :: {:fetch, term()} | {:import, String.t(), term()}

  @doc """
  Loads the observations with these iNat numbers, or those of a page
  already fetched. Options as `Oaks.Observations.Build.build/2`:
  `placements` and `import_id`.
  """
  @spec load([pos_integer()] | Page.t(), keyword()) :: {:ok, summary()} | {:error, error()}
  def load(source, opts \\ []) do
    with {:ok, page} <- fetch(source) do
      build =
        Build.build(page,
          placements: Keyword.get(opts, :placements, %{}),
          import_id: opts[:import_id],
          fetched_at: DateTime.utc_now(:second)
        )

      with :ok <- apply_bodies(build.bodies), do: {:ok, summary(build)}
    end
  end

  defp fetch(%Page{} = page), do: {:ok, page}

  defp fetch(inat_ids) when is_list(inat_ids) do
    case INaturalist.fetch_observations(inat_ids) do
      {:ok, page} -> {:ok, page}
      {:error, reason} -> {:error, {:fetch, reason}}
    end
  end

  @doc """
  Dry-runs a body (`Oaks.Import.dry_run/2`) from its JSON bytes, as the
  endpoint takes them, writing nothing.
  """
  @spec dry_run(Build.body()) ::
          {:ok, Import.report(), binary()}
          | {:already_applied, Oaks.Import.AppliedImport.t()}
          | {:error, term()}
  def dry_run(%{json: json}), do: Import.dry_run(Jason.decode!(json), sha256(json))

  # Dry run, then apply what the dry run planned.
  defp apply_body(%{json: json} = body) do
    with {:ok, _report, plan_digest} <- dry_run(body),
         do: Import.apply(Jason.decode!(json), sha256(json), plan_digest)
  end

  defp sha256(json), do: :crypto.hash(:sha256, json)

  defp apply_bodies(bodies) do
    Enum.reduce_while(bodies, :ok, fn body, :ok ->
      case apply_body(body) do
        {:ok, _report} ->
          {:cont, :ok}

        {:already_applied, _entry} ->
          {:cont, :ok}

        {:error, reason} ->
          # The body's name only: its errors can quote what was sent.
          Logger.warning("Observations load: #{body.import_id} was refused")
          {:halt, {:error, {:import, body.import_id, reason}}}
      end
    end)
  end

  defp summary(build) do
    stored = build.observations |> Enum.map(& &1.inat_id) |> Observations.get_by_inat_ids()
    inat_ids = fn action -> for e <- build.observations, e.action == action, do: e.inat_id end

    %{
      observations: Map.new(stored, fn {inat_id, observation} -> {inat_id, observation.id} end),
      created: inat_ids.(:create),
      updated: inat_ids.(:update),
      set_aside: inat_ids.(:set_aside),
      unplaced: for(e <- build.observations, e.placed_by == :none, do: e.inat_id),
      materials: build.observations |> Enum.map(&length(&1.materials)) |> Enum.sum(),
      missing: build.missing
    }
  end
end
