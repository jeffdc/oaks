defmodule Oaks.Observations.Observation do
  @moduledoc """
  One iNaturalist observation, one individual, stored once under its iNat
  number (`inat_id`, unique).

  It is of at most one taxon, at any rank: a species (a hybrid included) or
  a higher taxon (`species_id` or `taxon_id`, never both); neither until
  Jeff places it; never one of its own look-alikes
  (`Oaks.Observations.validate_place/1`, since it reads other rows). What it shows, what it looks like and its tags are its
  `traits`, `lookalikes` and `tags`.

  Everything else is what iNat gave when it was last fetched
  (`fetched_at`), all optional: the observed date, the coordinates (both
  or neither) with their accuracy in metres and whether iNat obscured
  them, the place, the observer, the quality grade, iNat's taxon and
  Jeff's current iNat ID (each an iNat taxon id, name and rank as iNat
  gave them, not a link to ours), the description, the photos
  (`Oaks.Observations.Photo`) and iNat's annotations
  (`Oaks.Observations.Annotation`). `set_aside` is Jeff's: an observation
  of no use to him, kept so it isn't loaded again.

  Jeff's comments on it are material (`Oaks.Materials`), whose
  `inat_observation_id` is this observation's `inat_id`.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [trim_strings: 1, validate_one_of: 4]

  alias Oaks.Observations.{Annotation, Lookalike, Photo, Tag, Trait}

  @quality_grades ~w(research needs_id casual)

  @type t :: %__MODULE__{
          id: integer() | nil,
          inat_id: integer() | nil,
          species_id: integer() | nil,
          taxon_id: integer() | nil,
          observed_on: Date.t() | nil,
          latitude: float() | nil,
          longitude: float() | nil,
          positional_accuracy: integer() | nil,
          obscured: boolean() | nil,
          place_guess: String.t() | nil,
          observer_login: String.t() | nil,
          observer_name: String.t() | nil,
          quality_grade: String.t() | nil,
          inat_taxon_id: integer() | nil,
          inat_taxon_name: String.t() | nil,
          inat_taxon_rank: String.t() | nil,
          jeff_taxon_id: integer() | nil,
          jeff_taxon_name: String.t() | nil,
          jeff_taxon_rank: String.t() | nil,
          description: String.t() | nil,
          photos: [Photo.t()],
          annotations: [Annotation.t()],
          fetched_at: DateTime.t() | nil,
          set_aside: boolean(),
          traits: [Trait.t()] | Ecto.Association.NotLoaded.t(),
          lookalikes: [Lookalike.t()] | Ecto.Association.NotLoaded.t(),
          tags: [Tag.t()] | Ecto.Association.NotLoaded.t(),
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "observations" do
    field :inat_id, :integer
    # The taxon it is of, in other contexts' tables, as plain ids: no
    # associations across contexts (S1).
    field :species_id, :integer
    field :taxon_id, :integer
    field :observed_on, :date
    field :latitude, :float
    field :longitude, :float
    field :positional_accuracy, :integer
    field :obscured, :boolean
    field :place_guess, :string
    field :observer_login, :string
    field :observer_name, :string
    field :quality_grade, :string
    field :inat_taxon_id, :integer
    field :inat_taxon_name, :string
    field :inat_taxon_rank, :string
    field :jeff_taxon_id, :integer
    field :jeff_taxon_name, :string
    field :jeff_taxon_rank, :string
    field :description, :string
    embeds_many :photos, Photo, on_replace: :delete
    embeds_many :annotations, Annotation, on_replace: :delete
    field :fetched_at, :utc_datetime
    field :set_aside, :boolean, default: false

    has_many :traits, Trait
    has_many :lookalikes, Lookalike
    has_many :tags, Tag

    timestamps(type: :utc_datetime)
  end

  @doc "iNat's quality grades."
  @spec quality_grades() :: [String.t()]
  def quality_grades, do: @quality_grades

  @fields ~w(inat_id species_id taxon_id observed_on latitude longitude positional_accuracy
             obscured place_guess observer_login observer_name quality_grade inat_taxon_id
             inat_taxon_name inat_taxon_rank jeff_taxon_id jeff_taxon_name jeff_taxon_rank
             description fetched_at set_aside)a

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(observation, attrs) do
    observation
    |> cast(attrs, @fields)
    |> trim_strings()
    |> cast_embed(:photos)
    |> cast_embed(:annotations)
    |> validate_required([:inat_id, :set_aside])
    |> validate_number(:inat_id, greater_than: 0)
    |> validate_number(:latitude, greater_than_or_equal_to: -90, less_than_or_equal_to: 90)
    |> validate_number(:longitude, greater_than_or_equal_to: -180, less_than_or_equal_to: 180)
    |> validate_number(:positional_accuracy, greater_than_or_equal_to: 0)
    |> validate_inclusion(:quality_grade, @quality_grades)
    |> validate_one_of(:species_id, :taxon_id, both: "can't be set with a taxon")
    |> validate_coordinates()
    |> check_constraint(:inat_id, name: :observations_inat_id)
    |> check_constraint(:latitude, name: :observations_latitude)
    |> check_constraint(:longitude, name: :observations_longitude)
    |> check_constraint(:positional_accuracy, name: :observations_positional_accuracy)
    |> check_constraint(:quality_grade, name: :observations_quality_grade)
    |> check_constraint(:species_id, name: :observations_taxon)
    |> check_constraint(:latitude, name: :observations_coordinates)
    |> foreign_key_constraint(:species_id)
    |> foreign_key_constraint(:taxon_id)
    |> unique_constraint(:inat_id, message: "is already stored")
  end

  defp validate_coordinates(changeset) do
    case {get_field(changeset, :latitude), get_field(changeset, :longitude)} do
      {nil, nil} -> changeset
      {_lat, nil} -> add_error(changeset, :longitude, "is required with a latitude")
      {nil, _lng} -> add_error(changeset, :latitude, "is required with a longitude")
      _both -> changeset
    end
  end
end
