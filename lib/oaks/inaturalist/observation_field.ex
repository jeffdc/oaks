defmodule Oaks.INaturalist.ObservationField do
  @moduledoc """
  An observation field's value on an iNaturalist observation: the field's
  `name`, its `datatype` ("text", "numeric", "taxon", ...) and the `value`
  as iNat gives it, as text. A taxon field's value is the taxon's iNat ID;
  `taxon_name` names it.
  """

  @enforce_keys [:name]
  defstruct [:name, :datatype, :value, :taxon_name]

  @type t :: %__MODULE__{
          name: String.t(),
          datatype: String.t() | nil,
          value: String.t() | nil,
          taxon_name: String.t() | nil
        }
end
