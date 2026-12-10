defmodule Oaks.Sections.KindsMigrationTest do
  @moduledoc """
  The section kinds' migration (`GiveSectionsKinds`) on a database of its
  own, migrated to just before it, holding tagged sections: up, each
  section's one tag becomes its kind (`miscellaneous` becoming `notes`), and
  tags and positions go; down, they come back from the kinds; citations
  survive both. It refuses, changing nothing, a section it can't give a
  kind to.
  """
  use ExUnit.Case, async: false

  alias Oaks.Repo

  @before 20_261_210_120_000
  @version 20_261_210_130_000

  setup do
    path =
      Path.join(
        System.tmp_dir!(),
        "oaks_section_kinds_#{System.unique_integer([:positive])}.sqlite"
      )

    pid =
      start_supervised!(
        {Repo, name: nil, database: path, pool: DBConnection.ConnectionPool, pool_size: 1}
      )

    Repo.put_dynamic_repo(pid)

    on_exit(fn ->
      for suffix <- ["", "-wal", "-shm"], do: File.rm(path <> suffix)
    end)

    migrate(pid, :up, @before)

    Repo.query!(
      "INSERT INTO sources (source_type, name, kind) VALUES ('Website', 'Oak Compendium', 'oak_compendium')"
    )

    Repo.query!("INSERT INTO species (scientific_name) VALUES ('alba'), ('rubra')")
    %{rows: [[taxon]]} = Repo.query!("SELECT id FROM taxa ORDER BY id LIMIT 1")

    %{pid: pid, taxon: taxon}
  end

  # Each run loads the migration files again; their "redefining module"
  # warnings aren't this test's to show.
  defp migrate(pid, direction, to) do
    {versions, _warnings} =
      ExUnit.CaptureIO.with_io(:stderr, fn ->
        Ecto.Migrator.run(Repo, Ecto.Migrator.migrations_path(Repo), direction,
          to: to,
          dynamic_repo: pid,
          log: false
        )
      end)

    versions
  end

  # A section of species 1 or 2 ({:species, n}) or of the taxon, with its tags.
  defp section(subject, tags, ctx) do
    {species, taxon} =
      case subject do
        {:species, n} -> {n, nil}
        :taxon -> {nil, ctx.taxon}
      end

    %{rows: [[id]]} =
      Repo.query!(
        """
        INSERT INTO sections (source_id, species_id, taxon_id, text, position, provenance,
                              inserted_at, updated_at)
        VALUES (1, ?1, ?2, 'Some text.', 0, 'typed', '2026-12-10T00:00:00Z', '2026-12-10T00:00:00Z')
        RETURNING id
        """,
        [species, taxon]
      )

    for tag <- tags,
        do: Repo.query!("INSERT INTO section_tags (section_id, tag) VALUES (?1, ?2)", [id, tag])

    id
  end

  defp cite(section),
    do:
      Repo.query!(
        """
        INSERT INTO citations (section_id, inat_observation_id, inserted_at, updated_at)
        VALUES (?1, 7, '2026-12-10T00:00:00Z', '2026-12-10T00:00:00Z')
        """,
        [section]
      )

  defp rows(sql), do: Repo.query!(sql).rows

  defp columns(table),
    do: rows("SELECT name FROM pragma_table_info('#{table}')") |> List.flatten()

  test "up gives each section its tag's kind; down puts tags and positions back",
       %{pid: pid} = ctx do
    leaves = section({:species, 1}, ["leaves"], ctx)
    misc = section({:species, 1}, ["miscellaneous"], ctx)
    overview = section(:taxon, ["overview"], ctx)
    Enum.each([leaves, overview], &cite/1)

    assert [@version] = migrate(pid, :up, @version)

    assert rows("SELECT id, kind FROM sections ORDER BY id") ==
             [[leaves, "leaves"], [misc, "notes"], [overview, "overview"]]

    refute "position" in columns("sections")
    assert rows("SELECT name FROM sqlite_master WHERE name = 'section_tags'") == []
    assert rows("SELECT section_id FROM citations ORDER BY id") == [[leaves], [overview]]

    assert [@version] = migrate(pid, :down, @version)

    refute "kind" in columns("sections")

    assert rows("SELECT section_id, tag FROM section_tags ORDER BY section_id") ==
             [[leaves, "leaves"], [misc, "miscellaneous"], [overview, "overview"]]

    # Positions in the kinds' order: leaves third, notes eleventh, overview last.
    assert rows("SELECT id, position FROM sections ORDER BY id") ==
             [[leaves, 2], [misc, 10], [overview, 11]]

    assert rows("SELECT section_id FROM citations ORDER BY id") == [[leaves], [overview]]

    # The old indexes are back under their names.
    indexes = rows("SELECT name FROM sqlite_master WHERE type = 'index'") |> List.flatten()
    assert "idx_sections_species" in indexes
    assert "idx_section_tags_section_tag" in indexes
    refute "idx_sections_species_kind" in indexes
  end

  test "refuses, changing nothing, a section it can't give one kind to", %{pid: pid} = ctx do
    cases = [
      {"no tag", [{{:species, 1}, []}], ~r/need exactly one tag/},
      {"two tags", [{{:species, 1}, ["leaves", "bark"]}], ~r/need exactly one tag/},
      {"an unknown tag", [{{:species, 1}, ["acorns"]}], ~r/aren't a kind/},
      {"overview on a species", [{{:species, 1}, ["overview"]}], ~r/aren't a kind/},
      {"a species' tag on a taxon", [{:taxon, ["leaves"]}], ~r/aren't a kind/},
      {"two of one kind", [{{:species, 1}, ["bark"]}, {{:species, 1}, ["bark"]}],
       ~r/more than one of a kind/},
      {"notes and miscellaneous",
       [{{:species, 2}, ["notes"]}, {{:species, 2}, ["miscellaneous"]}],
       ~r/more than one of a kind/}
    ]

    for {name, sections, message} <- cases do
      Repo.query!("DELETE FROM section_tags")
      Repo.query!("DELETE FROM sections")
      Enum.each(sections, fn {subject, tags} -> section(subject, tags, ctx) end)
      section({:species, 2}, ["bark"], ctx)

      assert_raise RuntimeError, message, fn -> migrate(pid, :up, @version) end

      # Rolled back: still before the migration, tags and all.
      assert "position" in columns("sections"), name
      refute "kind" in columns("sections"), name
      assert [[_]] = rows("SELECT COUNT(*) FROM section_tags"), name
    end
  end
end
