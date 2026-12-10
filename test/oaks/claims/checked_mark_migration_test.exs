defmodule Oaks.Claims.CheckedMarkMigrationTest do
  @moduledoc """
  The checked mark's migration (`AddMadeByAndCheckedAtToClaims`) on a
  database of its own, migrated to just before it, holding claims: after
  it, every claim is Jeff's and checked when it was made.
  """
  use ExUnit.Case, async: false

  alias Oaks.Repo

  @before 20_261_209_120_000
  @version 20_261_209_130_000

  setup do
    path =
      Path.join(
        System.tmp_dir!(),
        "oaks_checked_mark_#{System.unique_integer([:positive])}.sqlite"
      )

    pid =
      start_supervised!(
        {Repo, name: nil, database: path, pool: DBConnection.ConnectionPool, pool_size: 1}
      )

    Repo.put_dynamic_repo(pid)

    on_exit(fn ->
      for suffix <- ["", "-wal", "-shm"], do: File.rm(path <> suffix)
    end)

    %{pid: pid}
  end

  defp migrate(pid, to),
    do:
      Ecto.Migrator.run(Repo, Ecto.Migrator.migrations_path(Repo), :up,
        to: to,
        dynamic_repo: pid,
        log: false
      )

  test "makes every existing claim Jeff's, checked when it was made", %{pid: pid} do
    migrate(pid, @before)

    Repo.query!("INSERT INTO sources (source_type, name, kind) VALUES ('Book', 'Flora', 'flora')")
    Repo.query!("INSERT INTO species (scientific_name) VALUES ('alba')")

    for {made, i} <- Enum.with_index(["2026-12-01T10:00:00Z", "2026-12-08T09:30:00Z"]) do
      Repo.query!(
        """
        INSERT INTO claims (source_id, species_id, kind, value_as_written, inserted_at, updated_at)
        VALUES (1, 1, 'range', ?1, ?2, '2026-12-09T00:00:00Z')
        """,
        ["range #{i}", made]
      )
    end

    assert [@version] = migrate(pid, @version)

    assert %{
             rows: [
               ["jeff", "2026-12-01T10:00:00Z"],
               ["jeff", "2026-12-08T09:30:00Z"]
             ]
           } = Repo.query!("SELECT made_by, checked_at FROM claims ORDER BY id")

    assert_raise Exqlite.Error, ~r/CHECK constraint failed: claims_made_by/, fn ->
      Repo.query!("UPDATE claims SET made_by = 'someone' WHERE id = 1")
    end
  end
end
