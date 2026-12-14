defmodule Oaks.Observations.Trait do
  @moduledoc """
  What an observation shows: exactly one character or part, each once per
  observation. The character or part is RESTRICT, so neither can be
  deleted while an observation shows it; the trait goes with its
  observation, and its tags go with it. The character and part are
  another context's rows, held as plain ids.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [validate_one_of: 4]

  alias Oaks.Observations.Observation

  @type t :: %__MODULE__{
          id: integer() | nil,
          observation_id: integer() | nil,
          character_id: integer() | nil,
          part_id: integer() | nil
        }

  schema "observation_traits" do
    # Foreign keys into another context's tables, as plain ids: no
    # associations across contexts (S1).
    field :character_id, :integer
    field :part_id, :integer

    belongs_to :observation, Observation
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(trait, attrs) do
    trait
    |> cast(attrs, [:observation_id, :character_id, :part_id])
    |> validate_required([:observation_id])
    |> validate_one_of(:character_id, :part_id,
      none: "needs a character or a part",
      both: "can't be set with a part"
    )
    |> check_constraint(:character_id, name: :observation_traits_trait)
    |> foreign_key_constraint(:observation_id)
    |> foreign_key_constraint(:character_id)
    |> foreign_key_constraint(:part_id)
    |> unique_constraint([:observation_id, :character_id],
      error_key: :character_id,
      message: "is already shown by this observation"
    )
    |> unique_constraint([:observation_id, :part_id],
      error_key: :part_id,
      message: "is already shown by this observation"
    )
  end
end
