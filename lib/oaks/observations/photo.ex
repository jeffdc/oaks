defmodule Oaks.Observations.Photo do
  @moduledoc """
  One of an observation's photos, as iNat gives it: its iNat photo id, its
  URL, its license code (none when all rights are reserved) and its
  attribution. Embedded in `observations.photos` (D4): it belongs to its
  observation and is never queried. Photos are shown from iNat, never
  copied.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [trim_strings: 1, validate_url: 2]

  @primary_key false
  embedded_schema do
    field :inat_id, :integer
    field :url, :string
    field :license_code, :string
    field :attribution, :string
  end

  @type t :: %__MODULE__{
          inat_id: integer() | nil,
          url: String.t() | nil,
          license_code: String.t() | nil,
          attribution: String.t() | nil
        }

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(photo, attrs) do
    photo
    |> cast(attrs, [:inat_id, :url, :license_code, :attribution])
    |> trim_strings()
    |> validate_required([:inat_id, :url])
    |> validate_number(:inat_id, greater_than: 0)
    |> validate_url(:url)
  end
end
