defmodule Oaks.Vocabulary.TermMerge do
  @moduledoc """
  A term merge as an import names it (`term_merges`, docs/import.md): the
  near-duplicate term (`from_id`), merged into and replaced by another of
  the same property (`into_id`) by `Oaks.Vocabulary.merge_term_rows/2`. Not
  a table: nothing is stored but the merge's effect.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{from_id: integer() | nil, into_id: integer() | nil}

  @primary_key false
  embedded_schema do
    field :from_id, :integer
    field :into_id, :integer
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(merge, attrs) do
    merge
    |> cast(attrs, [:from_id, :into_id])
    |> validate_required([:from_id, :into_id])
  end
end
