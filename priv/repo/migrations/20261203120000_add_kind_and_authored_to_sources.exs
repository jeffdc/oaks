defmodule Oaks.Repo.Migrations.AddKindAndAuthoredToSources do
  @moduledoc """
  Gives `sources` a kind and an authored partial date (Workbench v1, step 1,
  PR 1; docs/facts-expansion/workbench-v1-step1.md).

  - `kind`: what sort of work the source is. Nullable in the table, since
    SQLite can't add a NOT NULL column without a default and `sources` can't
    be rebuilt here (`species_sources` and `names` point at it, and foreign
    keys can't be switched off inside the migration's transaction); the
    changeset requires it. A named CHECK holds the list.
  - `authored_date` and `authored_precision`: the first day of the period a
    source was authored in, and whether the year, month or day is known
    (`Oaks.PartialDate`). The CHECK on the second column added says they are
    set together, and the precision is one of the three.
  - `idx_sources_one_of_kind`: at most one Oak Compendium and one Jeff's
    research source.

  The five existing sources get their kinds by name, and their authored
  date from `year`, at year precision. `source_type` and `year` stay: the
  public pages read them.

  Raises unless, after it, every source has a kind, every source with a year
  has its authored date and no other source has one, and no foreign key is
  broken. The checks are structural, so they hold on the empty test database
  too.
  """
  use Ecto.Migration

  @kinds ~w(book flora paper website database inaturalist dataset jeff_research oak_compendium legacy)

  @kinds_by_name %{
    "iNaturalist" => "inaturalist",
    "Oaks of the World" => "website",
    "Oak Compendium" => "oak_compendium",
    "The Sibley Guide to Trees" => "book",
    "Botanical Gazette:  Notes on North American Trees. I. Quercus" => "paper"
  }

  def up do
    execute("""
    ALTER TABLE sources ADD COLUMN kind TEXT
      CONSTRAINT sources_kind CHECK (kind IN (#{quoted(@kinds)}))
    """)

    execute("ALTER TABLE sources ADD COLUMN authored_date DATE")

    execute("""
    ALTER TABLE sources ADD COLUMN authored_precision TEXT
      CONSTRAINT sources_authored CHECK (
        (authored_date IS NULL AND authored_precision IS NULL) OR
        (authored_date IS NOT NULL AND authored_precision IS NOT NULL AND
          authored_precision IN ('year', 'month', 'day'))
      )
    """)

    execute("""
    CREATE UNIQUE INDEX idx_sources_one_of_kind ON sources(kind)
    WHERE kind IN ('oak_compendium', 'jeff_research')
    """)

    # The updates below write the new columns, so the DDL must have run: Ecto
    # queues it until a flush.
    flush()

    for {name, kind} <- @kinds_by_name do
      repo().query!("UPDATE sources SET kind = ?1 WHERE name = ?2", [kind, name])
    end

    repo().query!("""
    UPDATE sources
    SET authored_date = printf('%04d-01-01', year), authored_precision = 'year'
    WHERE year IS NOT NULL
    """)

    check_kinds!()
    check_authored!()
    check_foreign_keys!()
  end

  def down do
    execute("DROP INDEX idx_sources_one_of_kind")
    execute("ALTER TABLE sources DROP COLUMN authored_precision")
    execute("ALTER TABLE sources DROP COLUMN authored_date")
    execute("ALTER TABLE sources DROP COLUMN kind")
  end

  defp quoted(values), do: Enum.map_join(values, ", ", &"'#{&1}'")

  defp check_kinds! do
    %{rows: rows} = repo().query!("SELECT id, name FROM sources WHERE kind IS NULL ORDER BY id")

    if rows != [] do
      raise "sources without a kind: #{Enum.map_join(rows, "; ", fn [id, name] -> "#{id} #{name}" end)}"
    end
  end

  defp check_authored! do
    %{rows: [[missing, extra]]} =
      repo().query!("""
      SELECT
        SUM(year IS NOT NULL AND authored_date IS NOT printf('%04d-01-01', year)),
        SUM(year IS NULL AND authored_date IS NOT NULL)
      FROM sources
      """)

    if (missing || 0) != 0 or (extra || 0) != 0 do
      raise "sources: #{missing} with a year lack its authored date, #{extra} without one have one"
    end
  end

  defp check_foreign_keys! do
    case repo().query!("PRAGMA foreign_key_check") do
      %{rows: []} -> :ok
      %{rows: rows} -> raise "foreign key violations: #{inspect(rows)}"
    end
  end
end
