defmodule Oaks.Sources.SpeciesSource do
  @moduledoc """
  Ecto schema for the species_sources junction table.

  Links a species to a source with per-source descriptive data
  (morphology, range, local names, etc.).
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers

  alias Oaks.Sources.Source
  alias Oaks.Species.Species

  @required_fields [:species_id, :source_id]

  @type t :: %__MODULE__{}

  schema "species_sources" do
    # The common names from `names` for this row, in order, filled by
    # Oaks.Species when a page loads them. `local_names` is the editor's
    # text, parsed to rows by Oaks.Sources.
    field :common_names, {:array, :string}, virtual: true, default: []
    field :local_names, :string, virtual: true
    field :range, :string
    field :growth_habit, :string
    field :leaves, :string
    field :flowers, :string
    field :fruits, :string
    field :bark, :string
    field :twigs, :string
    field :buds, :string
    field :hardiness_habitat, :string
    field :miscellaneous, :string
    field :url, :string
    field :is_preferred, :boolean, default: false

    belongs_to :species, Species
    belongs_to :source, Source
  end

  def changeset(species_source, attrs) do
    species_source
    |> cast(attrs, [
      :species_id,
      :source_id,
      :range,
      :growth_habit,
      :leaves,
      :flowers,
      :fruits,
      :bark,
      :twigs,
      :buds,
      :hardiness_habitat,
      :miscellaneous,
      :url,
      :is_preferred
    ])
    |> trim_strings()
    |> validate_required(@required_fields)
    |> validate_length(:range, max: 5000)
    |> validate_length(:growth_habit, max: 5000)
    |> validate_length(:leaves, max: 8000)
    |> validate_length(:flowers, max: 3000)
    |> validate_length(:fruits, max: 5000)
    |> validate_length(:bark, max: 3000)
    |> validate_length(:twigs, max: 3000)
    |> validate_length(:buds, max: 3000)
    |> validate_length(:hardiness_habitat, max: 5000)
    |> validate_length(:miscellaneous, max: 3000)
    |> validate_url(:url)
    |> validate_length(:url, max: 1000)
    |> foreign_key_constraint(:species_id)
    |> foreign_key_constraint(:source_id)
    |> unique_constraint([:species_id, :source_id],
      error_key: :source_id,
      message: "already has data for this species"
    )
  end
end
