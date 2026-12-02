defmodule Oaks.Repo.Migrations.DropOldColumns do
  @moduledoc """
  Drops the name-link and JSON-list columns that the keys (PR 3) and the
  `names` and `article_tags` tables (PR 5) replaced, unread since:

  - `species`: `subgenus`, `section`, `subsection`, `complex`, `parent1`,
    `parent2`, `hybrids`, `closely_related_to`, `subspecies_varieties` and
    `synonyms`
  - `species_sources.local_names`
  - `articles.tags`
  - `taxa.parent`

  The three indexes on those columns go first, since SQLite won't drop an
  indexed column. `species.taxon_id` stays nullable in the table (SQLite
  can't change that without rebuilding `species`); the changeset requires it,
  so this refuses to run while any species lacks one.

  Raises unless every species has a `taxon_id` before the drop, and after it
  the columns are gone, every table keeps its row count and no foreign key
  is broken. The checks are structural, so they hold on the empty test
  database too.
  """
  use Ecto.Migration

  @indexes ~w(idx_species_subgenus idx_species_section idx_taxa_parent)

  @columns %{
    "species" => ~w(subgenus section subsection complex parent1 parent2 hybrids closely_related_to
         subspecies_varieties synonyms),
    "species_sources" => ~w(local_names),
    "articles" => ~w(tags),
    "taxa" => ~w(parent)
  }

  def up do
    check_placed!()
    before = row_counts()

    for index <- @indexes, do: execute("DROP INDEX IF EXISTS #{index}")

    for {table, columns} <- @columns, column <- columns do
      execute("ALTER TABLE #{table} DROP COLUMN #{column}")
    end

    # The checks below read the altered tables, so the drops must have run:
    # Ecto queues them until a flush.
    flush()

    check_dropped!()
    check_counts!(before, row_counts())
    check_foreign_keys!()
  end

  def down do
    raise Ecto.MigrationError, "the old columns can't be restored"
  end

  defp check_placed! do
    %{rows: [[unplaced]]} = repo().query!("SELECT COUNT(*) FROM species WHERE taxon_id IS NULL")

    if unplaced != 0 do
      raise "species: #{unplaced} species have no taxon_id; place them before the drop"
    end
  end

  defp row_counts do
    Map.new(Map.keys(@columns), fn table ->
      %{rows: [[count]]} = repo().query!("SELECT COUNT(*) FROM #{table}")
      {table, count}
    end)
  end

  defp check_dropped! do
    for {table, columns} <- @columns do
      %{rows: rows} = repo().query!("SELECT name FROM pragma_table_info('#{table}')")
      left = MapSet.intersection(MapSet.new(columns), MapSet.new(List.flatten(rows)))

      if MapSet.size(left) != 0 do
        raise "#{table}: #{Enum.join(left, ", ")} not dropped"
      end
    end

    %{rows: rows} =
      repo().query!(
        "SELECT name FROM sqlite_master WHERE type = 'index' AND name IN ('#{Enum.join(@indexes, "', '")}')"
      )

    if rows != [] do
      raise "indexes not dropped: #{rows |> List.flatten() |> Enum.join(", ")}"
    end
  end

  defp check_counts!(before, after_drop) do
    if before != after_drop do
      raise "row counts changed: #{inspect(before)} before, #{inspect(after_drop)} after"
    end
  end

  defp check_foreign_keys! do
    case repo().query!("PRAGMA foreign_key_check") do
      %{rows: []} -> :ok
      %{rows: rows} -> raise "foreign key violations after the drop: #{inspect(rows)}"
    end
  end
end
