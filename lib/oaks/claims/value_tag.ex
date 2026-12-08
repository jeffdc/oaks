defmodule Oaks.Claims.ValueTag do
  @moduledoc """
  A loose qualifier tag on a claim's value ("young leaves", "shade"), as a
  row (D4), unique per value. There is no tags table until tags are
  promoted into the vocabulary. Normalized as section tags are
  (`Oaks.ChangesetHelpers.normalize_tag/2`): "Young  Leaves" is "young
  leaves".
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [normalize_tag: 2]

  alias Oaks.Claims.ClaimValue

  @type t :: %__MODULE__{
          id: integer() | nil,
          claim_value_id: integer() | nil,
          tag: String.t() | nil
        }

  schema "value_tags" do
    field :tag, :string

    belongs_to :claim_value, ClaimValue
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(tag, attrs) do
    tag
    |> cast(attrs, [:claim_value_id, :tag])
    |> normalize_tag(:tag)
    |> validate_required([:claim_value_id, :tag])
    |> foreign_key_constraint(:claim_value_id)
    |> unique_constraint([:claim_value_id, :tag],
      error_key: :tag,
      message: "is already a tag of this value"
    )
  end
end
