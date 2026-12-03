defmodule Oaks.Vocabulary.Term do
  @moduledoc """
  One of the values a property allows (glabrous, puberulent, tomentose…),
  with an optional definition and broader term. Unique by name within its
  property; `position` orders the property's list, from 0.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [trim_strings: 1]

  alias Oaks.Vocabulary.Property

  @type t :: %__MODULE__{
          id: integer() | nil,
          property_id: integer() | nil,
          name: String.t() | nil,
          definition: String.t() | nil,
          broader_id: integer() | nil,
          position: integer() | nil
        }

  schema "terms" do
    field :name, :string
    field :definition, :string
    field :position, :integer

    belongs_to :property, Property
    belongs_to :broader, __MODULE__
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(term, attrs) do
    term
    |> cast(attrs, [:property_id, :name, :definition, :broader_id, :position])
    |> trim_strings()
    |> validate_required([:property_id, :name, :position])
    |> validate_number(:position, greater_than_or_equal_to: 0)
    |> foreign_key_constraint(:property_id)
    |> foreign_key_constraint(:broader_id)
    |> unique_constraint([:property_id, :name],
      error_key: :name,
      message: "is already a term of this property"
    )
  end
end
