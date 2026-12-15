defmodule Oaks.INaturalist.Page do
  @moduledoc """
  One response's worth of observations, from `Oaks.INaturalist`'s fetches.

  - By number: the `observations` iNat returned and the requested IDs it
    didn't (`missing`: deleted, or kept from the public).
  - By search: the `observations`, the highest observation ID on the page
    (`last_id`, where the next page starts) and iNat's count of the matches
    from this page on (`total_results`).
  """

  alias Oaks.INaturalist.Observation

  defstruct observations: [], missing: [], last_id: nil, total_results: nil

  @type t :: %__MODULE__{
          observations: [Observation.t()],
          missing: [pos_integer()],
          last_id: pos_integer() | nil,
          total_results: non_neg_integer() | nil
        }
end
