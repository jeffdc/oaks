defmodule Oaks.Repo.Migrations.GiveSectionsKinds do
  @moduledoc """
  Gives every section a fixed kind and drops tags and positions (section
  kinds, step 1; docs/facts-expansion/section-kinds-plan.md, "The data"),
  in `Oaks.Sections`' tables.

  - `sections.kind`: one of the kinds in `Oaks.Sections.Kinds`, set from
    the section's one tag, with `miscellaneous` becoming `notes`. SQLite
    adds a NOT NULL column only with a default, and `sections` can't be
    rebuilt here (`citations` points at it, and foreign keys can't be
    switched off inside the migration's transaction), so the column is
    nullable; the changeset requires it, and this refuses to finish with a
    section left without one. The list of kinds is the changeset's to
    check, not a CHECK's: a new kind is a deploy, and SQLite can't change a
    CHECK without a rebuild. The keys are copied here, not read from
    `Kinds`, so the migration means the same when the list changes.
  - One section per kind: unique indexes on `(species_id, kind)` and
    `(taxon_id, kind)`, which also index the two foreign keys in place of
    the dropped `(…, position)` indexes.
  - `section_tags` is dropped, and `sections.position` with its indexes:
    the kind's place in the list orders sections.

  Raises, changing nothing, unless every section has exactly one tag, a
  kind for its subject (a species' any but `overview`, a taxon's only
  `overview`), and no species or taxon has two sections of one kind; and
  after it, unless every section has a kind and no foreign key is broken.
  The checks are structural, so they hold on the empty test database too.

  `down` puts tags and positions back from the kinds (`notes` becoming
  `miscellaneous`, positions in the list's order); sections keep their
  text and citations either way.
  """
  use Ecto.Migration

  @species_kinds ~w(range growth_habit leaves flowers fruits bark twigs buds hardiness_habitat
                    phenology notes)
  @taxon_kinds ~w(overview)

  def up do
    check_tags!()

    execute("ALTER TABLE sections ADD COLUMN kind TEXT")

    # The update below writes the new column, so the DDL must have run: Ecto
    # queues it until a flush.
    flush()

    repo().query!("""
    UPDATE sections SET kind = (
      SELECT CASE tag WHEN 'miscellaneous' THEN 'notes' ELSE tag END
      FROM section_tags WHERE section_tags.section_id = sections.id
    )
    """)

    check_kinds!()

    execute("CREATE UNIQUE INDEX idx_sections_species_kind ON sections(species_id, kind)")
    execute("CREATE UNIQUE INDEX idx_sections_taxon_kind ON sections(taxon_id, kind)")
    execute("DROP INDEX idx_sections_species")
    execute("DROP INDEX idx_sections_taxon")
    execute("ALTER TABLE sections DROP COLUMN position")
    execute("DROP TABLE section_tags")

    flush()

    check_after!()
    check_foreign_keys!()
  end

  def down do
    execute("ALTER TABLE sections ADD COLUMN position INTEGER NOT NULL DEFAULT 0")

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

    flush()

    positions =
      (@species_kinds ++ @taxon_kinds)
      |> Enum.with_index()
      |> Enum.map_join(" ", fn {kind, i} -> "WHEN '#{kind}' THEN #{i}" end)

    repo().query!("UPDATE sections SET position = CASE kind #{positions} ELSE 0 END")

    repo().query!("""
    INSERT INTO section_tags (section_id, tag)
    SELECT id, CASE kind WHEN 'notes' THEN 'miscellaneous' ELSE kind END
    FROM sections WHERE kind IS NOT NULL ORDER BY id
    """)

    execute("DROP INDEX idx_sections_species_kind")
    execute("DROP INDEX idx_sections_taxon_kind")
    execute("CREATE INDEX idx_sections_species ON sections(species_id, position)")
    execute("CREATE INDEX idx_sections_taxon ON sections(taxon_id, position)")
    execute("ALTER TABLE sections DROP COLUMN kind")
  end

  # Each section's kind is its one tag's; one with none or several has no
  # kind to take.
  defp check_tags! do
    %{rows: rows} =
      repo().query!("""
      SELECT s.id, COUNT(t.id) FROM sections s
      LEFT JOIN section_tags t ON t.section_id = s.id
      GROUP BY s.id HAVING COUNT(t.id) != 1
      """)

    if rows != [] do
      raise "sections: these [id, tag count] need exactly one tag first: #{inspect(rows)}"
    end
  end

  defp check_kinds! do
    %{rows: wrong} =
      repo().query!("""
      SELECT id, kind FROM sections
      WHERE (species_id IS NOT NULL AND (kind IS NULL OR kind NOT IN (#{list(@species_kinds)})))
         OR (taxon_id IS NOT NULL AND (kind IS NULL OR kind NOT IN (#{list(@taxon_kinds)})))
      """)

    if wrong != [] do
      raise "sections: these [id, kind] aren't a kind for their species or taxon: " <>
              inspect(wrong)
    end

    %{rows: twice} =
      repo().query!("""
      SELECT species_id, taxon_id, kind, COUNT(*) FROM sections
      GROUP BY species_id, taxon_id, kind HAVING COUNT(*) > 1
      """)

    if twice != [] do
      raise "sections: more than one of a kind for these [species_id, taxon_id, kind, count]: " <>
              inspect(twice)
    end
  end

  defp check_after! do
    %{rows: [[without]]} = repo().query!("SELECT COUNT(*) FROM sections WHERE kind IS NULL")
    if without != 0, do: raise("sections: #{without} have no kind")

    %{rows: columns} = repo().query!("SELECT name FROM pragma_table_info('sections')")
    if ["position"] in columns, do: raise("sections: position not dropped")

    %{rows: [[tables]]} =
      repo().query!(
        "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'section_tags'"
      )

    if tables != 0, do: raise("section_tags: not dropped")
  end

  defp check_foreign_keys! do
    case repo().query!("PRAGMA foreign_key_check") do
      %{rows: []} -> :ok
      %{rows: rows} -> raise "foreign key violations: #{inspect(rows)}"
    end
  end

  defp list(kinds), do: Enum.map_join(kinds, ", ", &"'#{&1}'")
end
