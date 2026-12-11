defmodule Oaks.Repo.Migrations.DropPositionFromCharacters do
  @moduledoc """
  Drops `characters.position` (Jeff, 2026-12-11): a part's characters are
  listed alphabetically (`Oaks.Vocabulary.character_sort_key/2`), since the
  stored order was only the order they were added in. No index uses the
  column.

  `down` puts it back, numbering each part's characters from 0 in id order.
  """
  use Ecto.Migration

  def up do
    execute("ALTER TABLE characters DROP COLUMN position")
  end

  def down do
    execute("ALTER TABLE characters ADD COLUMN position INTEGER NOT NULL DEFAULT 0")

    execute("""
    UPDATE characters SET position = (
      SELECT COUNT(*) FROM characters earlier
      WHERE earlier.part_id = characters.part_id AND earlier.id < characters.id
    )
    """)
  end
end
