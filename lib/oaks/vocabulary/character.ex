defmodule Oaks.Vocabulary.Character do
  @moduledoc """
  A part × property pair that makes sense ("leaf lower surface:
  vestiture"), with its own label and order: the slot a claim fills.

  Unique by `key` and by label on its part, but not by part × property: cup
  outer and inner vestiture share both. `position` orders it among its
  part's characters, from 0. `unit`, when set, overrides the property's
  (bud length in mm where length is in cm); it is only for a measure, which
  `Oaks.Vocabulary.validate_character/1` checks, since the kind is on the
  property.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [trim_strings: 1]

  alias Oaks.Vocabulary.{Key, Part, Property}

  @type t :: %__MODULE__{
          id: integer() | nil,
          key: String.t() | nil,
          part_id: integer() | nil,
          property_id: integer() | nil,
          label: String.t() | nil,
          position: integer() | nil,
          unit: String.t() | nil
        }

  schema "characters" do
    field :key, :string
    field :label, :string
    field :position, :integer
    field :unit, :string

    belongs_to :part, Part
    belongs_to :property, Property
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(character, attrs) do
    character
    |> cast(attrs, [:key, :part_id, :property_id, :label, :position, :unit])
    |> trim_strings()
    |> validate_required([:key, :part_id, :property_id, :label, :position])
    |> validate_number(:position, greater_than_or_equal_to: 0)
    |> Key.validate()
    |> foreign_key_constraint(:part_id)
    |> foreign_key_constraint(:property_id)
    |> unique_constraint(:key)
    |> unique_constraint([:part_id, :label],
      error_key: :label,
      message: "is already a character of this part"
    )
  end
end
