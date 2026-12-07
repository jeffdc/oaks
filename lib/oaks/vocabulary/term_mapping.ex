defmodule Oaks.Vocabulary.TermMapping do
  @moduledoc """
  How a source's wording maps onto a term of a property ("hairless" →
  glabrous; `yes` → present). Unique per property and wording,
  case-insensitively. The term must belong to the property: that is
  `Oaks.Vocabulary.validate_term_mapping/1`, which the context and the
  import both apply, since it reads another row.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [trim_strings: 1]

  alias Oaks.Vocabulary.{Property, Term}

  @type t :: %__MODULE__{
          id: integer() | nil,
          property_id: integer() | nil,
          wording: String.t() | nil,
          term_id: integer() | nil
        }

  schema "term_mappings" do
    field :wording, :string

    belongs_to :property, Property
    belongs_to :term, Term
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(mapping, attrs) do
    mapping
    |> cast(attrs, [:property_id, :wording, :term_id])
    |> trim_strings()
    |> validate_required([:property_id, :wording, :term_id])
    |> foreign_key_constraint(:property_id)
    |> foreign_key_constraint(:term_id)
    |> unique_constraint(:wording,
      name: :idx_term_mappings_wording,
      message: "is already mapped for this property"
    )
  end
end
