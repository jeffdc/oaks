defmodule Oaks.Repo.Migrations.CreateClaims do
  @moduledoc """
  Creates claims (Workbench v1, step 1, PR 4;
  docs/facts-expansion/workbench-v1-step1.md, section 2), owned by
  `Oaks.Claims`.

  - `claims`: what one source says about one species: a trait (a
    character's value), a range or a status. `value_as_written` is the
    source's words; a trait names its character, and only a trait does.
    The stated date is a partial date (`Oaks.PartialDate`), its date and
    precision set together. Oak Compendium's claims carry a note and a
    certainty, 1 to 4 (its labels are in code). The species and source are
    RESTRICT, so a species or source with claims can't be deleted
    (`Species.delete_changeset/1` and `Sources.delete_source/1` say so
    first).
  - `claim_values`: a claim's parsed values, in order: a term, a measure
    ((abs min) min–max (abs max), with its unit) or a value relative to a
    hybrid's parents (`relative_to_id` exactly when it is like one parent).
    Each kind sets only its own columns, and a measure's numbers are in
    order wherever both sides are set. Which kinds a claim may hold follows
    its character's property, which a CHECK can't read: that is
    `Oaks.Claims.validate_value/1`.
  - `value_tags`: loose qualifier tags on a value, as rows (D4).

  SQLite reports a failed unique index on plain columns by its columns, so
  the changesets declare those by their columns. Every CHECK is named, so
  the changesets declare it and an import reports a record error rather
  than raising, and is written null-safe (`IS`, `IS NOT`). Every foreign
  key column is indexed, by its own index or as the leading column of
  another.

  The tables start empty: the spreadsheet's claims are an import
  (`workbench-sheet-1`).
  """
  use Ecto.Migration

  @tables ~w(value_tags claim_values claims)

  def up do
    execute("""
    CREATE TABLE claims (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source_id INTEGER NOT NULL REFERENCES sources(id) ON DELETE RESTRICT,
        species_id INTEGER NOT NULL REFERENCES species(id) ON DELETE RESTRICT,
        kind TEXT NOT NULL
          CONSTRAINT claims_kind CHECK (kind IN ('trait', 'range', 'status')),
        character_id INTEGER REFERENCES characters(id) ON DELETE RESTRICT,
        value_as_written TEXT,
        quote TEXT,
        page TEXT,
        url TEXT,
        stated_date DATE,
        stated_precision TEXT
          CONSTRAINT claims_stated_precision CHECK (stated_precision IN ('year', 'month', 'day')),
        note TEXT,
        certainty INTEGER
          CONSTRAINT claims_certainty CHECK (certainty IS NULL OR certainty BETWEEN 1 AND 4),
        inserted_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        CONSTRAINT claims_trait_character CHECK ((kind IS 'trait') IS (character_id IS NOT NULL)),
        CONSTRAINT claims_stated CHECK ((stated_date IS NULL) IS (stated_precision IS NULL))
    )
    """)

    execute("CREATE INDEX idx_claims_species_character ON claims(species_id, character_id)")
    execute("CREATE INDEX idx_claims_source ON claims(source_id)")
    execute("CREATE INDEX idx_claims_character ON claims(character_id)")

    execute("""
    CREATE TABLE claim_values (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        claim_id INTEGER NOT NULL REFERENCES claims(id) ON DELETE CASCADE,
        position INTEGER NOT NULL,
        kind TEXT NOT NULL
          CONSTRAINT claim_values_kind CHECK (kind IN ('term', 'measure', 'relative')),
        term_id INTEGER REFERENCES terms(id) ON DELETE RESTRICT,
        abs_min REAL,
        min REAL,
        max REAL,
        abs_max REAL,
        unit TEXT,
        relation TEXT
          CONSTRAINT claim_values_relation
          CHECK (relation IN ('intermediate', 'like_parent', 'beyond_parents')),
        relative_to_id INTEGER REFERENCES species(id) ON DELETE RESTRICT,
        CONSTRAINT claim_values_term CHECK (
          kind IS NOT 'term' OR (
            term_id IS NOT NULL AND abs_min IS NULL AND min IS NULL AND max IS NULL
            AND abs_max IS NULL AND unit IS NULL AND relation IS NULL AND relative_to_id IS NULL
          )
        ),
        CONSTRAINT claim_values_measure CHECK (
          kind IS NOT 'measure' OR (
            (min IS NOT NULL OR max IS NOT NULL) AND term_id IS NULL AND relation IS NULL
            AND relative_to_id IS NULL
          )
        ),
        CONSTRAINT claim_values_relative CHECK (
          kind IS NOT 'relative' OR (
            relation IS NOT NULL AND (relation IS 'like_parent') IS (relative_to_id IS NOT NULL)
            AND term_id IS NULL AND abs_min IS NULL AND min IS NULL AND max IS NULL
            AND abs_max IS NULL AND unit IS NULL
          )
        ),
        CONSTRAINT claim_values_order CHECK (
          (abs_min IS NULL OR min IS NULL OR abs_min <= min)
          AND (abs_min IS NULL OR max IS NULL OR abs_min <= max)
          AND (abs_min IS NULL OR abs_max IS NULL OR abs_min <= abs_max)
          AND (min IS NULL OR max IS NULL OR min <= max)
          AND (min IS NULL OR abs_max IS NULL OR min <= abs_max)
          AND (max IS NULL OR abs_max IS NULL OR max <= abs_max)
        )
    )
    """)

    execute("CREATE UNIQUE INDEX idx_claim_values_position ON claim_values(claim_id, position)")
    execute("CREATE INDEX idx_claim_values_term ON claim_values(term_id)")
    execute("CREATE INDEX idx_claim_values_relative_to ON claim_values(relative_to_id)")

    execute("""
    CREATE TABLE value_tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        claim_value_id INTEGER NOT NULL REFERENCES claim_values(id) ON DELETE CASCADE,
        tag TEXT NOT NULL
    )
    """)

    execute("CREATE UNIQUE INDEX idx_value_tags_value_tag ON value_tags(claim_value_id, tag)")
    execute("CREATE INDEX idx_value_tags_tag ON value_tags(tag)")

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
