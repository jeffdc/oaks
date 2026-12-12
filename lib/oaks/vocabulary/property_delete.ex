defmodule Oaks.Vocabulary.PropertyDelete do
  @moduledoc """
  A property delete as an import names it (`property_deletes`): the
  property (`property_id`), deleted by
  `Oaks.Vocabulary.delete_property_row/1` unless a character or term is
  still on it. Not a table: nothing is stored.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{property_id: integer() | nil}

  @primary_key false
  embedded_schema do
    field :property_id, :integer
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(delete, attrs),
    do: delete |> cast(attrs, [:property_id]) |> validate_required(:property_id)
end
