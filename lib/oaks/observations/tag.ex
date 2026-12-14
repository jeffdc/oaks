defmodule Oaks.Observations.Tag do
  @moduledoc """
  A free tag on an observation ("exemplar"), on the whole observation or
  on any one character or part (`character_id` or `part_id`, not both),
  whether or not the observation shows it, as a row (D4). Normalized as claim value tags are
  (`Oaks.ChangesetHelpers.normalize_tag/2`): "Exemplar " is "exemplar".
  Unique over its observation, tag and scope (the table's expression index
  `idx_observation_tags_unique`). Its character or part is RESTRICT, so
  neither can be deleted while a tag is on it. The character and part are
  another context's rows, held as plain ids.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [normalize_tag: 2, validate_one_of: 4]

  alias Oaks.Observations.Observation

  @type t :: %__MODULE__{
          id: integer() | nil,
          observation_id: integer() | nil,
          tag: String.t() | nil,
          character_id: integer() | nil,
          part_id: integer() | nil
        }

  schema "observation_tags" do
    field :tag, :string
    # What it is on, if not the whole observation: another context's rows,
    # as plain ids (S1).
    field :character_id, :integer
    field :part_id, :integer

    belongs_to :observation, Observation
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(tag, attrs) do
    tag
    |> cast(attrs, [:observation_id, :tag, :character_id, :part_id])
    |> normalize_tag(:tag)
    |> validate_required([:observation_id, :tag])
    |> validate_one_of(:part_id, :character_id, both: "can't be set with a character")
    |> check_constraint(:tag, name: :observation_tags_tag)
    |> check_constraint(:part_id, name: :observation_tags_scope)
    |> foreign_key_constraint(:observation_id)
    |> foreign_key_constraint(:character_id)
    |> foreign_key_constraint(:part_id)
    |> unique_constraint(:tag,
      name: :idx_observation_tags_unique,
      message: "is already a tag of this observation"
    )
  end
end
