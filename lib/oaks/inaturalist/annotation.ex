defmodule Oaks.INaturalist.Annotation do
  @moduledoc """
  One of iNaturalist's annotations on an observation: a controlled attribute
  ("Leaves") with its value ("Green Leaves"), by their iNat IDs and their
  labels. A label is nil when iNat's controlled terms don't name the ID.
  `vote_score` is the agreeing votes less the disagreeing ones.
  """

  @enforce_keys [:attribute_id, :value_id]
  defstruct [:attribute_id, :attribute, :value_id, :value, :vote_score]

  @type t :: %__MODULE__{
          attribute_id: pos_integer(),
          attribute: String.t() | nil,
          value_id: pos_integer(),
          value: String.t() | nil,
          vote_score: integer() | nil
        }

  @typedoc """
  iNat's controlled terms, as the labels of each attribute and its values by
  their IDs (`Oaks.INaturalist.fetch_annotation_terms/0`).
  """
  @type terms :: %{
          pos_integer() => %{label: String.t(), values: %{pos_integer() => String.t()}}
        }
end
