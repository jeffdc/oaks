defmodule Oaks.INaturalist.Observation do
  @moduledoc """
  An iNaturalist observation, as `Oaks.INaturalist` parses it. Every field
  but `id` and `url` is optional: iNat leaves out what it doesn't have or
  won't show.

  - **When:** `observed_on`, and iNat's own `created_at` and `updated_at`.
  - **Where:** `latitude` and `longitude` (nil when iNat keeps them private),
    the observer's `place_guess`, and whether iNat `obscured` them, because of
    the observer's `geoprivacy` or the taxon's (`taxon_geoprivacy`): "open",
    "obscured" or "private". `public_positional_accuracy` (metres) is the
    uncertainty of the coordinates given; `positional_accuracy` is the
    observer's own, of the true point, which an obscured observation hides.
  - **Who and of what:** the observer (`observer_id`, `_login`, `_name`),
    iNat's taxon for it (`taxon_id`, `_name`, `_rank`, and
    `taxon_ancestor_ids`, its ancestry from the root down to itself, with
    the `iconic_taxon_name` iNat files it under: "Plantae", "Insecta"...),
    the community's
    (`community_taxon_id`), and its `quality_grade` ("research", "needs_id"
    or "casual").
  - **What it shows:** its `description`, `photos`, `annotations` and
    observation `fields`.
  - **What people said:** all its `comments` and `identifications`, by
    anyone. The fetch doesn't pick anyone's out.
  """

  alias Oaks.INaturalist.{Annotation, Comment, Identification, ObservationField, Photo}

  @enforce_keys [:id, :url]
  defstruct [
    :id,
    :uuid,
    :url,
    :observed_on,
    :created_at,
    :updated_at,
    :latitude,
    :longitude,
    :positional_accuracy,
    :public_positional_accuracy,
    :obscured,
    :geoprivacy,
    :taxon_geoprivacy,
    :place_guess,
    :observer_id,
    :observer_login,
    :observer_name,
    :quality_grade,
    :taxon_id,
    :taxon_name,
    :taxon_rank,
    :iconic_taxon_name,
    :community_taxon_id,
    :description,
    taxon_ancestor_ids: [],
    photos: [],
    annotations: [],
    fields: [],
    comments: [],
    identifications: []
  ]

  @type t :: %__MODULE__{
          id: pos_integer(),
          uuid: String.t() | nil,
          url: String.t(),
          observed_on: Date.t() | nil,
          created_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil,
          latitude: float() | nil,
          longitude: float() | nil,
          positional_accuracy: integer() | nil,
          public_positional_accuracy: integer() | nil,
          obscured: boolean() | nil,
          geoprivacy: String.t() | nil,
          taxon_geoprivacy: String.t() | nil,
          place_guess: String.t() | nil,
          observer_id: integer() | nil,
          observer_login: String.t() | nil,
          observer_name: String.t() | nil,
          quality_grade: String.t() | nil,
          taxon_id: integer() | nil,
          taxon_name: String.t() | nil,
          taxon_rank: String.t() | nil,
          taxon_ancestor_ids: [pos_integer()],
          iconic_taxon_name: String.t() | nil,
          community_taxon_id: integer() | nil,
          description: String.t() | nil,
          photos: [Photo.t()],
          annotations: [Annotation.t()],
          fields: [ObservationField.t()],
          comments: [Comment.t()],
          identifications: [Identification.t()]
        }
end
