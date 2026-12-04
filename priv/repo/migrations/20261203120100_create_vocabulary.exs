defmodule Oaks.Repo.Migrations.CreateVocabulary do
  @moduledoc """
  Creates the vocabulary that trait claims are written in (Workbench v1,
  step 1, PR 1; docs/facts-expansion/workbench-v1-step1.md), owned by
  `Oaks.Vocabulary`:

  - `parts`: places on the plant, a tree (leaf › lower surface). Unique by
    `key`, and by name under one parent, root parts included (an expression
    index on `COALESCE(parent_id, 0)`, since SQLite treats NULLs as
    distinct): `scales` is under both bud and cup.
  - `properties`: kinds of observation, each categorical, measure, count or
    presence. Only a measure has a unit.
  - `characters`: a part × property pair with its own label and order, the
    slot a claim fills. Unique by `key` and by label on a part, but not by
    part × property: cup outer and inner vestiture share both. A
    character's `unit` overrides its property's (bud length in mm, leaf
    length in cm); like the property's, it is only for a measure, which is
    `Oaks.Vocabulary`'s check, since the kind is on the property's row.
  - `terms`: a property's values, with an optional broader term.
  - `term_mappings`: a source's wording mapped onto a term, unique per
    property and wording, case-insensitively. That the term belongs to the
    property is `Oaks.Vocabulary`'s check, since a CHECK can't look at
    another row.

  SQLite reports a failed unique index on plain columns by its columns
  (`parts.key`), so the changesets declare those by their columns, and an
  expression index by its name (`idx_parts_parent_name`,
  `idx_term_mappings_wording`), so those are declared by name.

  `key` is a stable dotted slug (`leaf.lower-surface.domatia`); its format
  and its immutability are the changesets' rules. Every CHECK is named, so
  the changesets declare it and an import reports a record error rather
  than raising. Every foreign key column is indexed, by its own index or as
  the leading column of a unique one.

  The tables start empty: the seed vocabulary is an import
  (`workbench-vocabulary-1`).
  """
  use Ecto.Migration

  @tables ~w(term_mappings terms characters properties parts)

  def up do
    execute("""
    CREATE TABLE parts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        key TEXT NOT NULL,
        name TEXT NOT NULL,
        parent_id INTEGER REFERENCES parts(id) ON DELETE RESTRICT,
        position INTEGER NOT NULL
    )
    """)

    execute("CREATE UNIQUE INDEX idx_parts_key ON parts(key)")
    execute("CREATE UNIQUE INDEX idx_parts_parent_name ON parts(COALESCE(parent_id, 0), name)")
    execute("CREATE INDEX idx_parts_parent ON parts(parent_id)")

    execute("""
    CREATE TABLE properties (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        kind TEXT NOT NULL
          CONSTRAINT properties_kind CHECK (kind IN ('categorical', 'measure', 'count', 'presence')),
        unit TEXT,
        definition TEXT,
        advanced BOOLEAN NOT NULL DEFAULT false,
        CONSTRAINT properties_unit CHECK (unit IS NULL OR kind IS 'measure')
    )
    """)

    execute("CREATE UNIQUE INDEX idx_properties_name ON properties(name)")

    execute("""
    CREATE TABLE characters (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        key TEXT NOT NULL,
        part_id INTEGER NOT NULL REFERENCES parts(id) ON DELETE RESTRICT,
        property_id INTEGER NOT NULL REFERENCES properties(id) ON DELETE RESTRICT,
        label TEXT NOT NULL,
        position INTEGER NOT NULL,
        unit TEXT
    )
    """)

    execute("CREATE UNIQUE INDEX idx_characters_key ON characters(key)")
    execute("CREATE UNIQUE INDEX idx_characters_part_label ON characters(part_id, label)")
    execute("CREATE INDEX idx_characters_property ON characters(property_id)")

    execute("""
    CREATE TABLE terms (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        property_id INTEGER NOT NULL REFERENCES properties(id) ON DELETE RESTRICT,
        name TEXT NOT NULL,
        definition TEXT,
        broader_id INTEGER REFERENCES terms(id) ON DELETE RESTRICT,
        position INTEGER NOT NULL
    )
    """)

    execute("CREATE UNIQUE INDEX idx_terms_property_name ON terms(property_id, name)")
    execute("CREATE INDEX idx_terms_broader ON terms(broader_id)")

    execute("""
    CREATE TABLE term_mappings (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        property_id INTEGER NOT NULL REFERENCES properties(id) ON DELETE RESTRICT,
        wording TEXT NOT NULL,
        term_id INTEGER NOT NULL REFERENCES terms(id) ON DELETE CASCADE
    )
    """)

    execute("""
    CREATE UNIQUE INDEX idx_term_mappings_wording ON term_mappings(property_id, lower(wording))
    """)

    execute("CREATE INDEX idx_term_mappings_term ON term_mappings(term_id)")

    # The checks below read the new tables, so the DDL must have run: Ecto
    # queues it until a flush.
    flush()

    check_created!()
    check_foreign_keys!()
  end

  def down do
    for table <- @tables, do: execute("DROP TABLE #{table}")
  end

  defp check_created! do
    for table <- @tables do
      %{rows: [[count]]} = repo().query!("SELECT COUNT(*) FROM #{table}")
      if count != 0, do: raise("#{table}: expected empty, has #{count} rows")
    end
  end

  defp check_foreign_keys! do
    case repo().query!("PRAGMA foreign_key_check") do
      %{rows: []} -> :ok
      %{rows: rows} -> raise "foreign key violations: #{inspect(rows)}"
    end
  end
end
