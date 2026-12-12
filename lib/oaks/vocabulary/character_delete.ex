defmodule Oaks.Vocabulary.CharacterDelete do
  @moduledoc """
  A character delete as an import names it (`character_deletes`): the
  character (`character_id`), deleted by
  `Oaks.Vocabulary.delete_character_row/1` unless a claim, placed material
  or source text field uses it. Not a table: nothing is stored.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{character_id: integer() | nil}

  @primary_key false
  embedded_schema do
    field :character_id, :integer
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(delete, attrs),
    do: delete |> cast(attrs, [:character_id]) |> validate_required(:character_id)
end
