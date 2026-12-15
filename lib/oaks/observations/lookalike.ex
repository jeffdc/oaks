defmodule Oaks.Observations.Lookalike do
  @moduledoc """
  Another taxon an observation looks like: exactly one species or higher
  taxon, each once per observation, and never the one it is placed at
  (`Oaks.Observations.validate_lookalike/1`, since it reads another row). The species or taxon is RESTRICT, so
  neither can be deleted while an observation looks like it; the
  look-alike goes with its observation. The species and taxon are other
  contexts' rows, held as plain ids.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [validate_one_of: 4]

  alias Oaks.Observations.Observation

  @type t :: %__MODULE__{
          id: integer() | nil,
          observation_id: integer() | nil,
          species_id: integer() | nil,
          taxon_id: integer() | nil
        }

  schema "observation_lookalikes" do
    # Foreign keys into other contexts' tables, as plain ids: no
    # associations across contexts (S1).
    field :species_id, :integer
    field :taxon_id, :integer

    belongs_to :observation, Observation
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(lookalike, attrs) do
    lookalike
    |> cast(attrs, [:observation_id, :species_id, :taxon_id])
    |> validate_required([:observation_id])
    |> validate_one_of(:species_id, :taxon_id,
      none: "needs a species or a taxon",
      both: "can't be set with a taxon"
    )
    |> check_constraint(:species_id, name: :observation_lookalikes_subject)
    |> foreign_key_constraint(:observation_id)
    |> foreign_key_constraint(:species_id)
    |> foreign_key_constraint(:taxon_id)
    |> unique_constraint([:observation_id, :species_id],
      error_key: :species_id,
      message: "is already a look-alike of this observation"
    )
    |> unique_constraint([:observation_id, :taxon_id],
      error_key: :taxon_id,
      message: "is already a look-alike of this observation"
    )
  end
end
