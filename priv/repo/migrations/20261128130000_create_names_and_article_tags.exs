defmodule Oaks.Repo.Migrations.CreateNamesAndArticleTags do
  @moduledoc """
  Moves synonyms, common names and article tags out of JSON TEXT columns
  into rows.

  `names` holds a species' synonyms (`kind = 'synonym'`, no source) and its
  common names (`kind = 'common_name'`, with the source that gives the
  name). `position` is the name's place in the list it came from, from 0.
  A common name also points at its `species_sources` row through the
  composite key `(species_id, source_id)`, so deleting a source's data on a
  species removes its common names and leaves its synonyms alone; the
  single-column `species_id` key cascades from the species.

  Uniqueness is two partial indexes: `(species_id, name)` for synonyms and
  `(species_id, source_id, name)` for common names. One index over all four
  columns would not hold, since SQLite treats every null `source_id` as
  distinct.

  The data moves verbatim: authority stays inside the name string, as the
  page already shows it. Object entries, blank names and repeats within one
  list are refused, so a rehearsal fails rather than quietly cleaning data.
  The counts checked are read from this database, so they hold on the empty
  test database too.

  The old columns (`species.synonyms`, `species_sources.local_names`,
  `articles.tags`) stay, unread, until they are dropped.
  """
  use Ecto.Migration

  def up do
    execute("""
    CREATE TABLE names (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        species_id INTEGER NOT NULL REFERENCES species(id) ON DELETE CASCADE,
        kind TEXT NOT NULL CHECK (kind IN ('synonym', 'common_name')),
        name TEXT NOT NULL,
        source_id INTEGER REFERENCES sources(id),
        position INTEGER NOT NULL,
        CHECK (
          (kind = 'synonym' AND source_id IS NULL) OR
          (kind = 'common_name' AND source_id IS NOT NULL)
        ),
        CONSTRAINT names_species_source_fkey
          FOREIGN KEY (species_id, source_id)
          REFERENCES species_sources(species_id, source_id) ON DELETE CASCADE
    )
    """)

    execute("""
    CREATE UNIQUE INDEX idx_names_synonym
    ON names(species_id, name) WHERE kind = 'synonym'
    """)

    execute("""
    CREATE UNIQUE INDEX idx_names_common_name
    ON names(species_id, source_id, name) WHERE kind = 'common_name'
    """)

    execute("CREATE INDEX idx_names_species_position ON names(species_id, kind, position)")

    execute("""
    CREATE INDEX idx_names_source_position
    ON names(species_id, source_id, position) WHERE kind = 'common_name'
    """)

    execute("CREATE INDEX idx_names_source ON names(source_id)")

    execute("""
    CREATE TABLE article_tags (
        article_id INTEGER NOT NULL REFERENCES articles(id) ON DELETE CASCADE,
        tag TEXT NOT NULL
    )
    """)

    execute("CREATE UNIQUE INDEX idx_article_tags_pair ON article_tags(article_id, tag)")
    execute("CREATE INDEX idx_article_tags_tag ON article_tags(tag)")

    # The moves below read the new tables, so the DDL must have run: Ecto
    # queues it until a flush.
    flush()

    synonyms = move_synonyms()
    common_names = move_common_names()
    tags = move_article_tags()

    check!(synonyms, common_names, tags)
  end

  def down do
    raise Ecto.MigrationError, "the names and article tags migration can't be rolled back"
  end

  defp move_synonyms do
    %{rows: rows} = repo().query!("SELECT id, synonyms FROM species ORDER BY id")

    entries =
      for [id, raw] <- rows, list = decode_list(raw, "species #{id} synonyms"), list != [] do
        insert_names(id, "synonym", nil, list)
        length(list)
      end

    Enum.sum(entries)
  end

  defp move_common_names do
    %{rows: rows} =
      repo().query!(
        "SELECT id, species_id, source_id, local_names FROM species_sources ORDER BY id"
      )

    entries =
      for [id, species_id, source_id, raw] <- rows,
          list = decode_list(raw, "species_sources #{id} local_names"),
          list != [] do
        insert_names(species_id, "common_name", source_id, list)
        length(list)
      end

    Enum.sum(entries)
  end

  defp move_article_tags do
    %{rows: rows} = repo().query!("SELECT id, tags FROM articles ORDER BY id")

    entries =
      for [id, raw] <- rows, list = decode_list(raw, "articles #{id} tags"), list != [] do
        for tag <- list do
          repo().query!(
            "INSERT INTO article_tags (article_id, tag) VALUES (?1, ?2)",
            [id, tag]
          )
        end

        length(list)
      end

    Enum.sum(entries)
  end

  defp insert_names(species_id, kind, source_id, list) do
    for {name, position} <- Enum.with_index(list) do
      repo().query!(
        "INSERT INTO names (species_id, kind, name, source_id, position) VALUES (?1, ?2, ?3, ?4, ?5)",
        [species_id, kind, name, source_id, position]
      )
    end
  end

  # The column's list, refusing anything the rows can't hold verbatim: an
  # object entry, a blank name, or the same name twice.
  defp decode_list(nil, _where), do: []
  defp decode_list("", _where), do: []

  defp decode_list(raw, where) when is_binary(raw) do
    list =
      case Jason.decode(raw) do
        {:ok, list} when is_list(list) -> list
        _ -> raise "#{where}: not a JSON array"
      end

    for entry <- list do
      unless is_binary(entry) and String.trim(entry) != "" do
        raise "#{where}: entry #{inspect(entry)} is not a non-empty name"
      end
    end

    if length(Enum.uniq(list)) != length(list) do
      raise "#{where}: the list repeats a name"
    end

    list
  end

  defp check!(synonyms, common_names, tags) do
    check_count!("synonyms", synonyms, "kind = 'synonym'")
    check_count!("common names", common_names, "kind = 'common_name'")
    check_count!("article tags", tags, nil)
  end

  defp check_count!(what, expected, condition) do
    sql =
      case condition do
        nil -> "SELECT COUNT(*) FROM article_tags"
        condition -> "SELECT COUNT(*) FROM names WHERE #{condition}"
      end

    %{rows: [[written]]} = repo().query!(sql)

    if written != expected do
      raise "names: wrote #{written} #{what} rows, but read #{expected} entries"
    end
  end
end
