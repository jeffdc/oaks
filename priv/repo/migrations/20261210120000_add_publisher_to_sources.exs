defmodule Oaks.Repo.Migrations.AddPublisherToSources do
  @moduledoc """
  Gives `sources` a publisher (Jeff, 2026-12-10): who published a book,
  flora or paper, such as "Princeton University Press". Nullable, like the
  other metadata; no existing source has one, and an import fills them.
  """
  use Ecto.Migration

  def change do
    alter table(:sources) do
      add :publisher, :string
    end
  end
end
