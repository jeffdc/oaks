defmodule Oaks.Repo.Migrations.CreateObservations do
  @moduledoc """
  Creates Jeff's iNaturalist observations, owned by `Oaks.Observations`.

  - `observations`: one iNat observation, one individual, stored once under
    its iNat number (`inat_id`, unique). It is of at most one taxon: a
    species or a higher taxon (`species_id` or `taxon_id`, never both;
    neither until it is placed). Everything iNat gives is optional, as
    fetched: the observed date, coordinates (both or neither) with their
    accuracy in metres and whether iNat obscured them, the place, the
    observer, the quality grade, iNat's taxon and Jeff's current iNat ID
    (each an iNat taxon id, name and rank, not a link), the description, the
    photos and iNat's annotations (JSON arrays belonging to the row, never
    queried: D4), and when it was last fetched. `set_aside` is Jeff's.
    Jeff's comments on it stay in `materials`, joined by
    `materials.inat_observation_id = observations.inat_id`.
  - `observation_traits`: what it shows: exactly one character or part,
    each once per observation. The unique keys are plain column pairs, not
    a `COALESCE` expression: exactly one of the two is set, and SQLite
    treats NULLs as distinct, which is what lets a part's row and a
    character's row coexist.
  - `observation_lookalikes`: the other taxa it looks like: exactly one
    species or taxon, each once per observation, unique as the traits are.
    A look-alike is never the observation's own taxon: that is
    `Oaks.Observations`' check, since a CHECK can't read another row.
  - `observation_tags`: free tags, on the whole observation or on any one
    character or part (not both), whether or not the observation shows it.
    Unique over the observation, the tag and its scope, through an
    expression index on `COALESCE(col, 0)`, since the scope is optional.

  The species, taxa, characters and parts are RESTRICT, so none can be
  deleted while an observation points at it (`Species.delete_changeset/1`,
  `Taxonomy.taxon_usage/1`, `Vocabulary.part_usage/1` and
  `Vocabulary.character_usage/1` say so first); an observation's traits,
  look-alikes and tags go with it.

  Every CHECK is named, so the changesets declare it and an import reports
  a record error rather than raising, and is written null-safe (`IS`, `IS
  NOT`). Every foreign key column is indexed, by its own index or as the
  leading column of a unique one.

  The tables start empty: observations are loaded from iNat.
  """
  use Ecto.Migration

  @tables ~w(observation_tags observation_lookalikes observation_traits observations)

  def up do
    execute("""
    CREATE TABLE observations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        inat_id INTEGER NOT NULL
          CONSTRAINT observations_inat_id CHECK (inat_id > 0),
        species_id INTEGER REFERENCES species(id) ON DELETE RESTRICT,
        taxon_id INTEGER REFERENCES taxa(id) ON DELETE RESTRICT,
        observed_on DATE,
        latitude REAL
          CONSTRAINT observations_latitude CHECK (latitude IS NULL OR latitude BETWEEN -90 AND 90),
        longitude REAL
          CONSTRAINT observations_longitude
          CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180),
        positional_accuracy INTEGER
          CONSTRAINT observations_positional_accuracy
          CHECK (positional_accuracy IS NULL OR positional_accuracy >= 0),
        obscured BOOLEAN,
        place_guess TEXT,
        observer_login TEXT,
        observer_name TEXT,
        quality_grade TEXT
          CONSTRAINT observations_quality_grade
          CHECK (quality_grade IN ('research', 'needs_id', 'casual')),
        inat_taxon_id INTEGER,
        inat_taxon_name TEXT,
        inat_taxon_rank TEXT,
        jeff_taxon_id INTEGER,
        jeff_taxon_name TEXT,
        jeff_taxon_rank TEXT,
        description TEXT,
        photos TEXT NOT NULL DEFAULT '[]',
        annotations TEXT NOT NULL DEFAULT '[]',
        fetched_at TEXT,
        set_aside BOOLEAN NOT NULL DEFAULT false,
        inserted_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        CONSTRAINT observations_taxon CHECK (species_id IS NULL OR taxon_id IS NULL),
        CONSTRAINT observations_coordinates CHECK ((latitude IS NULL) IS (longitude IS NULL))
    )
    """)

    execute("CREATE UNIQUE INDEX idx_observations_inat_id ON observations(inat_id)")
    execute("CREATE INDEX idx_observations_species ON observations(species_id)")
    execute("CREATE INDEX idx_observations_taxon ON observations(taxon_id)")

    execute("""
    CREATE TABLE observation_traits (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        observation_id INTEGER NOT NULL REFERENCES observations(id) ON DELETE CASCADE,
        character_id INTEGER REFERENCES characters(id) ON DELETE RESTRICT,
        part_id INTEGER REFERENCES parts(id) ON DELETE RESTRICT,
        CONSTRAINT observation_traits_trait CHECK ((character_id IS NULL) IS NOT (part_id IS NULL))
    )
    """)

    execute("""
    CREATE UNIQUE INDEX idx_observation_traits_character
    ON observation_traits(observation_id, character_id)
    """)

    execute("""
    CREATE UNIQUE INDEX idx_observation_traits_part ON observation_traits(observation_id, part_id)
    """)

    execute(
      "CREATE INDEX idx_observation_traits_by_character ON observation_traits(character_id)"
    )

    execute("CREATE INDEX idx_observation_traits_by_part ON observation_traits(part_id)")

    execute("""
    CREATE TABLE observation_lookalikes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        observation_id INTEGER NOT NULL REFERENCES observations(id) ON DELETE CASCADE,
        species_id INTEGER REFERENCES species(id) ON DELETE RESTRICT,
        taxon_id INTEGER REFERENCES taxa(id) ON DELETE RESTRICT,
        CONSTRAINT observation_lookalikes_subject
          CHECK ((species_id IS NULL) IS NOT (taxon_id IS NULL))
    )
    """)

    execute("""
    CREATE UNIQUE INDEX idx_observation_lookalikes_species
    ON observation_lookalikes(observation_id, species_id)
    """)

    execute("""
    CREATE UNIQUE INDEX idx_observation_lookalikes_taxon
    ON observation_lookalikes(observation_id, taxon_id)
    """)

    execute(
      "CREATE INDEX idx_observation_lookalikes_by_species ON observation_lookalikes(species_id)"
    )

    execute(
      "CREATE INDEX idx_observation_lookalikes_by_taxon ON observation_lookalikes(taxon_id)"
    )

    execute("""
    CREATE TABLE observation_tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        observation_id INTEGER NOT NULL REFERENCES observations(id) ON DELETE CASCADE,
        tag TEXT NOT NULL
          CONSTRAINT observation_tags_tag CHECK (length(trim(tag)) > 0),
        character_id INTEGER REFERENCES characters(id) ON DELETE RESTRICT,
        part_id INTEGER REFERENCES parts(id) ON DELETE RESTRICT,
        CONSTRAINT observation_tags_scope CHECK (character_id IS NULL OR part_id IS NULL)
    )
    """)

    execute("""
    CREATE UNIQUE INDEX idx_observation_tags_unique ON observation_tags(
        observation_id, tag, COALESCE(character_id, 0), COALESCE(part_id, 0)
    )
    """)

    execute("CREATE INDEX idx_observation_tags_tag ON observation_tags(tag)")
    execute("CREATE INDEX idx_observation_tags_character ON observation_tags(character_id)")
    execute("CREATE INDEX idx_observation_tags_part ON observation_tags(part_id)")

    # The checks below read the new tables, so the DDL must have run: Ecto
    # queues it until a flush.
    flush()

    check_created!()
    check_foreign_keys!()
  end

  # Jeff's placements, traits, look-alikes and tags exist nowhere else, so
  # a rollback refuses to drop them: empty the tables first, on purpose, if
  # that is the intent.
  def down do
    for table <- @tables do
      %{rows: [[count]]} = repo().query!("SELECT COUNT(*) FROM #{table}")
      if count != 0, do: raise("#{table} has #{count} rows; refusing to drop Jeff's observations")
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
