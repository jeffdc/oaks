defmodule Oaks.Vocabulary.TermDelete do
  @moduledoc """
  A term delete as an import names it (`term_deletes`): the term
  (`term_id`), deleted with its term mappings by
  `Oaks.Vocabulary.delete_term_row/1` unless a claim value or narrower term
  uses it. Not a table: nothing is stored.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{term_id: integer() | nil}

  @primary_key false
  embedded_schema do
    field :term_id, :integer
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(delete, attrs),
    do: delete |> cast(attrs, [:term_id]) |> validate_required(:term_id)
end
