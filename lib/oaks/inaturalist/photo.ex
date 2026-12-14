defmodule Oaks.INaturalist.Photo do
  @moduledoc """
  A photo of an iNaturalist observation: its iNat ID, its URLs at each size
  iNat serves (`thumbnail_url` is the medium one, about 500px), and its
  license, both as iNat's code and as the license an image stores
  (`Oaks.INaturalist.map_license/1`), with iNat's own `attribution` line. A
  `needs_permission?` photo (All Rights Reserved, which includes an
  `unrecognized_license?` one) can be imported only with the editor's
  confirmation that its creator has given permission.
  """

  @enforce_keys [:id, :mapped_license]
  defstruct [
    :id,
    :square_url,
    :small_url,
    :thumbnail_url,
    :large_url,
    :original_url,
    :license_code,
    :mapped_license,
    :attribution,
    needs_permission?: true,
    unrecognized_license?: false
  ]

  @type t :: %__MODULE__{
          id: pos_integer(),
          square_url: String.t() | nil,
          small_url: String.t() | nil,
          thumbnail_url: String.t() | nil,
          large_url: String.t() | nil,
          original_url: String.t() | nil,
          license_code: String.t() | nil,
          mapped_license: String.t(),
          attribution: String.t() | nil,
          needs_permission?: boolean(),
          unrecognized_license?: boolean()
        }
end
