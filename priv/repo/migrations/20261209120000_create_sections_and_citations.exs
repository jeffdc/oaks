defmodule Oaks.Repo.Migrations.CreateSectionsAndCitations do
  @moduledoc """
  Creates sections and citations (Workbench v1, step 2, PR 1;
  docs/facts-expansion/workbench-v1-step2.md, sections 0 and 1), and adds
  two rules from the step 1 reviews to step 1's tables.

  - `sections`, owned by `Oaks.Sections`: Oak Compendium's prose about
    exactly one species or higher taxon, Markdown, in order by `position`
    then id. `provenance` is how the section came in and never changes;
    `agent_text` flags text that still holds agent-written words.
    `lock_version` is Ecto's optimistic lock on the text. `external_key` is
    the import's natural key, unique where set. The species, taxon and
    source are RESTRICT, so one with sections can't be deleted
    (`Species.delete_changeset/1`, `Taxonomy.taxon_usage/1` and
    `Sources.delete_source/1` say so first).
  - `section_tags`: a section's tags, which label it. They go with it.
  - `citations`, owned by `Oaks.Citations`: an Oak Compendium claim or
    section (exactly one) citing a claim of any source, a material item
    (whole, or a passage of it) or an iNat observation (exactly one). A
    passage is `span_start` and `span_length` in codepoints of the
    material's text, from 0, with the `quote` as sliced, which SQLite's
    `length()` and `substr()` count the same way. A citer's citations go
    with it; a cited claim or material is RESTRICT, so deleting a claim
    removes the citations to it first (`Oaks.Workbench.Editing`). Unique
    over all seven key columns through an expression index on `COALESCE`
    (0 for ids, -1 for spans), since SQLite treats NULLs as distinct.
  - `claims` gains a unique index on its source, species and character:
    one claim per source, species and character, so a double event or two
    tabs can't make two. A claim with no character (a range or status) is
    left out, as SQLite treats NULLs as distinct.
  - `materials.text` can't change: a trigger raises on an update that
    changes it, beside the changeset's rule, since citations' spans depend
    on it.

  Every CHECK is named, so the changesets declare it, and is written
  null-safe (`IS`, `IS NOT`, and a sum of `IS NOT NULL` for "exactly
  one"). Every foreign key column is indexed.

  The new tables start empty: Oak Compendium's text becomes sections by an
  import (`workbench-sections-1`).
  """
  use Ecto.Migration

  @tables ~w(citations section_tags sections)

  def up do
    check_no_duplicate_claims!()

    execute("""
    CREATE TABLE sections (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source_id INTEGER NOT NULL REFERENCES sources(id) ON DELETE RESTRICT,
        species_id INTEGER REFERENCES species(id) ON DELETE RESTRICT,
        taxon_id INTEGER REFERENCES taxa(id) ON DELETE RESTRICT,
        text TEXT NOT NULL DEFAULT '',
        position INTEGER NOT NULL,
        provenance TEXT NOT NULL
          CONSTRAINT sections_provenance CHECK (
            provenance IN ('typed', 'from_material', 'imported', 'site_text_2026_11',
                           'agent_assembled')
          ),
        agent_text BOOLEAN NOT NULL DEFAULT false,
        external_key TEXT,
        lock_version INTEGER NOT NULL DEFAULT 1,
        inserted_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        CONSTRAINT sections_subject CHECK ((species_id IS NOT NULL) + (taxon_id IS NOT NULL) = 1)
    )
    """)

    execute("CREATE UNIQUE INDEX idx_sections_external_key ON sections(external_key)")
    execute("CREATE INDEX idx_sections_species ON sections(species_id, position)")
    execute("CREATE INDEX idx_sections_taxon ON sections(taxon_id, position)")
    execute("CREATE INDEX idx_sections_source ON sections(source_id)")

    execute("""
    CREATE TABLE section_tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        section_id INTEGER NOT NULL REFERENCES sections(id) ON DELETE CASCADE,
        tag TEXT NOT NULL
          CONSTRAINT section_tags_tag CHECK (length(trim(tag)) > 0)
    )
    """)

    execute("CREATE UNIQUE INDEX idx_section_tags_section_tag ON section_tags(section_id, tag)")
    execute("CREATE INDEX idx_section_tags_tag ON section_tags(tag)")

    execute("""
    CREATE TABLE citations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        claim_id INTEGER REFERENCES claims(id) ON DELETE CASCADE,
        section_id INTEGER REFERENCES sections(id) ON DELETE CASCADE,
        cited_claim_id INTEGER REFERENCES claims(id) ON DELETE RESTRICT,
        material_id INTEGER REFERENCES materials(id) ON DELETE RESTRICT,
        span_start INTEGER,
        span_length INTEGER,
        quote TEXT,
        inat_observation_id INTEGER
          CONSTRAINT citations_observation
          CHECK (inat_observation_id IS NULL OR inat_observation_id > 0),
        inserted_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        CONSTRAINT citations_citing CHECK ((claim_id IS NOT NULL) + (section_id IS NOT NULL) = 1),
        CONSTRAINT citations_cited CHECK (
          (cited_claim_id IS NOT NULL) + (material_id IS NOT NULL)
          + (inat_observation_id IS NOT NULL) = 1
        ),
        CONSTRAINT citations_span CHECK (
          (span_start IS NULL) IS (span_length IS NULL)
          AND (span_start IS NULL) IS (quote IS NULL)
          AND (span_start IS NULL OR (
            material_id IS NOT NULL AND span_start >= 0 AND span_length > 0
            AND length(quote) IS span_length
          ))
        ),
        CONSTRAINT citations_not_self CHECK (claim_id IS NULL OR claim_id IS NOT cited_claim_id)
    )
    """)

    execute("""
    CREATE UNIQUE INDEX idx_citations_unique ON citations(
        COALESCE(claim_id, 0), COALESCE(section_id, 0), COALESCE(cited_claim_id, 0),
        COALESCE(material_id, 0), COALESCE(span_start, -1), COALESCE(span_length, -1),
        COALESCE(inat_observation_id, 0)
    )
    """)

    execute("CREATE INDEX idx_citations_claim ON citations(claim_id)")
    execute("CREATE INDEX idx_citations_section ON citations(section_id)")
    execute("CREATE INDEX idx_citations_cited_claim ON citations(cited_claim_id)")
    execute("CREATE INDEX idx_citations_material ON citations(material_id)")
    execute("CREATE INDEX idx_citations_observation ON citations(inat_observation_id)")

    execute("""
    CREATE UNIQUE INDEX idx_claims_source_species_character
    ON claims(source_id, species_id, character_id)
    """)

    execute("""
    CREATE TRIGGER materials_text_immutable
    BEFORE UPDATE OF text ON materials
    WHEN NEW.text IS NOT OLD.text
    BEGIN
        SELECT RAISE(ABORT, 'materials.text can''t be changed once stored');
    END
    """)

    # The checks below read the new tables, so the DDL must have run: Ecto
    # queues it until a flush.
    flush()

    check_created!()
    check_foreign_keys!()
  end

  # Sections hold Jeff's writing, which exists nowhere else once he edits
  # it, so a rollback refuses to drop them: empty the tables first, on
  # purpose, if that is the intent.
  def down do
    for table <- @tables do
      %{rows: [[count]]} = repo().query!("SELECT COUNT(*) FROM #{table}")
      if count != 0, do: raise("#{table} has #{count} rows; refusing to drop them")
    end

    execute("DROP TRIGGER materials_text_immutable")
    execute("DROP INDEX idx_claims_source_species_character")
    for table <- @tables, do: execute("DROP TABLE #{table}")
  end

  # The unique index would fail on duplicates with SQLite's bare message;
  # this names them instead.
  defp check_no_duplicate_claims! do
    %{rows: rows} =
      repo().query!("""
      SELECT source_id, species_id, character_id, COUNT(*) FROM claims
      WHERE character_id IS NOT NULL
      GROUP BY source_id, species_id, character_id HAVING COUNT(*) > 1
      """)

    if rows != [],
      do: raise("claims: more than one per source, species and character: #{inspect(rows)}")
  end

  defp check_created! do
    for table <- @tables do
      %{rows: [[count]]} = repo().query!("SELECT COUNT(*) FROM #{table}")
      if count != 0, do: raise("#{table}: expected empty, has #{count} rows")
    end

    %{rows: [[triggers]]} =
      repo().query!(
        "SELECT COUNT(*) FROM sqlite_master WHERE type = 'trigger' AND name = 'materials_text_immutable'"
      )

    if triggers != 1, do: raise("materials_text_immutable: expected the trigger")
  end

  defp check_foreign_keys! do
    case repo().query!("PRAGMA foreign_key_check") do
      %{rows: []} -> :ok
      %{rows: rows} -> raise "foreign key violations: #{inspect(rows)}"
    end
  end
end
