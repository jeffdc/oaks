defmodule Oaks.Materials.MaterialDelete do
  @moduledoc """
  A material delete as an import names it (`material_deletes`): the
  material (`material_id`), deleted with its links by
  `Oaks.Materials.delete_material_row/1` unless a claim or section cites
  it. Not a table: nothing is stored.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{material_id: integer() | nil}

  @primary_key false
  embedded_schema do
    field :material_id, :integer
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(delete, attrs),
    do: delete |> cast(attrs, [:material_id]) |> validate_required(:material_id)
end
