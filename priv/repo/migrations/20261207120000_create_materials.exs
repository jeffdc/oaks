defmodule Oaks.Repo.Migrations.CreateMaterials do
  @moduledoc """
  Creates Jeff's material (Workbench v1, step 1, PR 3;
  docs/facts-expansion/workbench-v1-step1.md, section 2), owned by
  `Oaks.Materials`. Material is private: only the workbench shows it.

  - `materials`: a text of Jeff's (an iNat comment or identification
    remark, a manuscript paragraph, a review note) as written, with where
    and when it was written and his ID at the time. `text` is stored exactly
    as sent and never changes, since step 2's citations quote spans of it by
    offset; that is the changeset's rule. A set-aside item says who set it
    aside (`set_aside_by`, Jeff or a rule), set exactly when `set_aside`
    is. `triage_state` is `new` (what the inbox shows, step 4),
    `unreviewed` (never looked at: shown in a species' material, never in
    the inbox) or `triaged`. A duplicate points at its group's original
    (`duplicate_of_id`, one level: `Oaks.Materials`' check, since a CHECK
    can't read another row). `external_key` is the item's id where it came
    from (`c…`, `i…`, `s…`), unique where set.
  - `material_links`: what an item is about, mentions or compares: exactly
    one species or taxon, and optionally a character or a part (not both),
    since Jeff's 2026-11 sorting put texts under a part ("leaves") more
    often than a character. Unique over all its key columns, through an
    expression index on `COALESCE(col, 0)`, since SQLite treats NULLs as
    distinct. A link to a species or taxon is RESTRICT, so a species or
    taxon with material can't be deleted (`Species.delete_changeset/1` and
    `Taxonomy.taxon_usage/1` say so first); a material's links go with it.

  Every CHECK is named, so the changesets declare it and an import reports
  a record error rather than raising, and is written null-safe (`IS`, `IS
  NOT`). Every foreign key column is indexed, by its own index or as the
  leading column of the links' unique one.

  The tables start empty: Jeff's material is an import
  (`workbench-material-1`).
  """
  use Ecto.Migration

  @tables ~w(material_links materials)

  def up do
    execute("""
    CREATE TABLE materials (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        kind TEXT NOT NULL
          CONSTRAINT materials_kind
          CHECK (kind IN ('inat_comment', 'id_remark', 'manuscript', 'review_note', 'workbench_note')),
        text TEXT NOT NULL,
        written_on DATE,
        url TEXT,
        inat_observation_id INTEGER,
        location TEXT,
        jeff_id_as_written TEXT,
        community_id_as_written TEXT,
        authorship TEXT NOT NULL
          CONSTRAINT materials_authorship CHECK (authorship IN ('jeff', 'cited', 'not_jeff')),
        set_aside BOOLEAN NOT NULL DEFAULT false,
        set_aside_by TEXT
          CONSTRAINT materials_set_aside_by CHECK (set_aside_by IN ('jeff', 'rule')),
        duplicate_of_id INTEGER REFERENCES materials(id) ON DELETE SET NULL,
        triage_state TEXT NOT NULL DEFAULT 'new'
          CONSTRAINT materials_triage_state CHECK (triage_state IN ('new', 'unreviewed', 'triaged')),
        external_key TEXT,
        inserted_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        CONSTRAINT materials_set_aside CHECK ((set_aside_by IS NOT NULL) IS (set_aside = 1))
    )
    """)

    execute("CREATE UNIQUE INDEX idx_materials_external_key ON materials(external_key)")
    execute("CREATE INDEX idx_materials_inat_observation ON materials(inat_observation_id)")
    execute("CREATE INDEX idx_materials_duplicate_of ON materials(duplicate_of_id)")

    execute("""
    CREATE INDEX idx_materials_new ON materials(triage_state) WHERE triage_state = 'new'
    """)

    execute("""
    CREATE TABLE material_links (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        material_id INTEGER NOT NULL REFERENCES materials(id) ON DELETE CASCADE,
        species_id INTEGER REFERENCES species(id) ON DELETE RESTRICT,
        taxon_id INTEGER REFERENCES taxa(id) ON DELETE RESTRICT,
        role TEXT NOT NULL
          CONSTRAINT material_links_role CHECK (role IN ('about', 'mentions', 'compares')),
        character_id INTEGER REFERENCES characters(id) ON DELETE RESTRICT,
        part_id INTEGER REFERENCES parts(id) ON DELETE RESTRICT,
        CONSTRAINT material_links_subject CHECK ((species_id IS NULL) IS NOT (taxon_id IS NULL)),
        CONSTRAINT material_links_detail CHECK (character_id IS NULL OR part_id IS NULL)
    )
    """)

    execute("""
    CREATE UNIQUE INDEX idx_material_links_unique ON material_links(
        material_id, COALESCE(species_id, 0), COALESCE(taxon_id, 0), role,
        COALESCE(character_id, 0), COALESCE(part_id, 0)
    )
    """)

    execute("CREATE INDEX idx_material_links_species ON material_links(species_id, role)")
    execute("CREATE INDEX idx_material_links_taxon ON material_links(taxon_id, role)")
    execute("CREATE INDEX idx_material_links_character ON material_links(character_id)")
    execute("CREATE INDEX idx_material_links_part ON material_links(part_id)")

    # The checks below read the new tables, so the DDL must have run: Ecto
    # queues it until a flush.
    flush()

    check_created!()
    check_foreign_keys!()
  end

  # Jeff's material exists nowhere else in the app, so a rollback refuses
  # to drop it: empty the tables first, on purpose, if that is the intent.
  def down do
    for table <- @tables do
      %{rows: [[count]]} = repo().query!("SELECT COUNT(*) FROM #{table}")
      if count != 0, do: raise("#{table} has #{count} rows; refusing to drop Jeff's material")
    end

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
