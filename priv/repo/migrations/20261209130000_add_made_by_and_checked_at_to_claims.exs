defmodule Oaks.Repo.Migrations.AddMadeByAndCheckedAtToClaims do
  @moduledoc """
  Gives `claims` the checked mark (source extraction, step 1;
  docs/facts-expansion/source-extraction-plan.md, "In the app: the checked
  mark"), owned by `Oaks.Claims`.

  - `made_by`: who made the claim: `jeff` (typed in the workbench, or
    transcribed by him, as the spreadsheet was), `code` (parsed by the
    extraction tool's scripts) or `agent` (mapped by an agent). A named
    CHECK holds the list. SQLite adds a NOT NULL column only with a
    default, and `claims` can't be rebuilt here (`claim_values` and
    `citations` point at it, and foreign keys can't be switched off inside
    the migration's transaction), so the default is `jeff`: it is what
    every existing claim gets. The changeset requires the field, so no
    write through the app relies on the default.
  - `checked_at`: when Jeff checked the claim; null while unchecked.

  Every existing claim is Jeff's, typed in the workbench or transcribed by
  him (Jeff, 2026-12-09): `made_by` is `jeff` and `checked_at` its
  `inserted_at`.

  Raises unless, after it, every claim is Jeff's and checked when it was
  made, and no foreign key is broken. The checks are structural, so they
  hold on the empty test database too.
  """
  use Ecto.Migration

  def up do
    execute("""
    ALTER TABLE claims ADD COLUMN made_by TEXT NOT NULL DEFAULT 'jeff'
      CONSTRAINT claims_made_by CHECK (made_by IN ('jeff', 'code', 'agent'))
    """)

    execute("ALTER TABLE claims ADD COLUMN checked_at TEXT")

    # The update below writes the new column, so the DDL must have run: Ecto
    # queues it until a flush.
    flush()

    repo().query!("UPDATE claims SET checked_at = inserted_at")

    check_backfill!()
    check_foreign_keys!()
  end

  def down do
    execute("ALTER TABLE claims DROP COLUMN checked_at")
    execute("ALTER TABLE claims DROP COLUMN made_by")
  end

  defp check_backfill! do
    %{rows: [[not_jeff, unchecked]]} =
      repo().query!("""
      SELECT
        SUM(made_by IS NOT 'jeff'),
        SUM(checked_at IS NOT inserted_at)
      FROM claims
      """)

    if (not_jeff || 0) != 0 or (unchecked || 0) != 0 do
      raise "claims: #{not_jeff} not made by jeff, #{unchecked} not checked when made"
    end
  end

  defp check_foreign_keys! do
    case repo().query!("PRAGMA foreign_key_check") do
      %{rows: []} -> :ok
      %{rows: rows} -> raise "foreign key violations: #{inspect(rows)}"
    end
  end
end
