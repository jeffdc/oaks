defmodule Oaks.Import do
  @moduledoc """
  Bulk changes through one endpoint, so nothing bypasses the app: a JSON
  body shaped like the data model, one key per table (`Oaks.Import.Tables`),
  whose records go through their schemas' changesets and apply in one
  transaction or not at all.

  Every import is dry-run first. `dry_run/2` reports what
  would change, writes nothing, and returns a digest of that plan;
  `OaksWeb.ImportDryRunToken` signs the digest with the body's hash into the
  token an apply must carry. `apply/3` runs the body again and commits only
  if the plan is the same, so what Jeff read in the dry-run report is what
  applies.

  Every applied body is recorded (`Oaks.Import.AppliedImport`), so sending
  it again, or another body with the same `import_id`, changes nothing.

  Creates and updates, no upserts, and few deletes: a term merged into
  another (`term_merges`), which cleans up near-duplicate terms, and a term
  no claim value or narrower term uses (with its term mappings), a
  character or a property nothing uses (`term_deletes`, `character_deletes`,
  `property_deletes`), for restructuring the vocabulary, and a material no
  claim or section cites (`material_deletes`), with its links.
  """

  require Logger

  alias Oaks.Import.AppliedImport
  alias Oaks.Import.Body
  alias Oaks.Import.Runner
  alias Oaks.Import.Tables

  @type error :: Body.error()
  @type record_report :: %{
          required(:table) => String.t(),
          required(:index) => non_neg_integer(),
          required(:ref) => String.t() | nil,
          required(:action) => String.t(),
          optional(:id) => integer(),
          required(:changes) => map()
        }
  @type report :: %{
          summary: %{String.t() => %{atom() => integer()}},
          records: [record_report()]
        }

  @doc """
  Validates `body` (the decoded request body, whose raw bytes hash to
  `body_sha256`) and reports what applying it would do, writing nothing.

  Returns the report and the plan digest to sign into the dry-run token,
  the ledger entry if this import was already applied, or the errors.
  """
  @spec dry_run(map(), binary()) ::
          {:ok, report(), binary()}
          | {:already_applied, AppliedImport.t()}
          | {:error, [error()]}
          | {:error, :import_id_conflict}
  def dry_run(body, body_sha256) do
    with :not_applied <- previously_applied(body, body_sha256),
         {:ok, parsed} <- Body.parse(body),
         {:ok, results} <- Runner.run(parsed, body_sha256, :dry_run) do
      {:ok, report(parsed, results, :dry_run), Runner.plan_digest(results)}
    end
  end

  @doc """
  Applies `body` if it still does what its dry run reported:
  `expected_plan_digest` comes from the dry-run token. Records the import in
  the ledger in the same transaction.

  Returns `{:error, :plan_changed}`, writing nothing, if the database has
  changed since the dry run so that the result would differ.
  """
  @spec apply(map(), binary(), binary()) ::
          {:ok, report()}
          | {:already_applied, AppliedImport.t()}
          | {:error, [error()]}
          | {:error, :plan_changed}
          | {:error, :import_id_conflict}
  def apply(body, body_sha256, expected_plan_digest) do
    with :not_applied <- previously_applied(body, body_sha256),
         {:ok, parsed} <- Body.parse(body),
         {:ok, results} <- Runner.run(parsed, body_sha256, {:apply, expected_plan_digest}) do
      report = report(parsed, results, :apply)
      log_apply(parsed, body_sha256, report)
      {:ok, report}
    end
  end

  @doc """
  The private tables (`Oaks.Import.Tables.private/0`) that `body` names, in
  processing order: material, which only a token trusted with it may
  import.
  """
  @spec private_tables(map()) :: [String.t()]
  def private_tables(body) when is_map(body),
    do: Enum.filter(Tables.private(), &Map.has_key?(body, &1))

  def private_tables(_body), do: []

  @doc """
  Looks an import up in the ledger: `{:already_applied, entry}` if this body
  was applied (or its `import_id` was, with this body),
  `{:error, :import_id_conflict}` if its `import_id` was applied with another
  body, `:not_applied` otherwise. `dry_run/2` and `apply/3` check this
  themselves; the endpoint also checks it before the dry-run token.
  """
  @spec previously_applied(map(), binary()) ::
          :not_applied | {:already_applied, AppliedImport.t()} | {:error, :import_id_conflict}
  def previously_applied(body, body_sha256) do
    case Runner.ledger(body_sha256, Body.import_id(body)) do
      :import_id_conflict -> {:error, :import_id_conflict}
      other -> other
    end
  end

  # Creates show their ids only once applied: a dry run's are rolled back,
  # and SQLite may hand the same ids to other rows.
  defp report(parsed, results, mode) do
    # A term merge or a delete is counted as one; any other record is a
    # create, an update or unchanged.
    summary =
      Map.new(parsed.tables, fn name ->
        case Tables.get(name) do
          %{op: {action, _op}} -> {name, %{action => 0}}
          _table -> {name, %{create: 0, update: 0, unchanged: 0}}
        end
      end)

    summary =
      Enum.reduce(results, summary, fn result, summary ->
        update_in(summary, [result.table, result.action], &(&1 + 1))
      end)

    records =
      Enum.map(results, fn result ->
        record = %{
          table: result.table,
          index: result.index,
          ref: result.ref,
          action: Atom.to_string(result.action),
          changes: shown_changes(result)
        }

        if result.action == :create and mode == :dry_run,
          do: record,
          else: Map.put(record, :id, result.id)
      end)

    %{summary: summary, records: records}
  end

  # An update to a private table reports only the new values: its stored
  # ones (`from`) would make a dry run a way to read material. The plan
  # digest still covers them, so a change since the dry run is caught.
  defp shown_changes(%{table: table, changes: changes}) do
    if Tables.private?(table),
      do: Map.new(changes, fn {field, change} -> {field, without_from(change)} end),
      else: changes
  end

  defp without_from(%{"from" => _} = change), do: Map.delete(change, "from")
  defp without_from(change), do: change

  defp log_apply(parsed, body_sha256, report) do
    counts =
      Enum.map_join(parsed.tables, ", ", fn name ->
        case Map.fetch!(report.summary, name) do
          %{merge: merged} -> "#{name} #{merged} merged"
          %{delete: deleted} -> "#{name} #{deleted} deleted"
          c -> "#{name} #{c.create}/#{c.update}/#{c.unchanged}"
        end
      end)

    hash = body_sha256 |> Base.encode16(case: :lower) |> binary_part(0, 12)

    Logger.info(
      "Import applied: import_id=#{inspect(parsed.import_id)} body=#{hash} " <>
        "(created/updated/unchanged) #{counts}"
    )
  end
end
