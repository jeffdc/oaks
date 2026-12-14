defmodule Oaks.Observations.Annotation do
  @moduledoc """
  One of iNat's annotations on an observation, by its labels: the
  attribute ("Leaves") and its value ("Green Leaves"). Embedded in
  `observations.annotations` (D4): it belongs to its observation and is
  never queried.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [trim_strings: 1]

  @primary_key false
  embedded_schema do
    field :attribute, :string
    field :value, :string
  end

  @type t :: %__MODULE__{attribute: String.t() | nil, value: String.t() | nil}

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(annotation, attrs) do
    annotation
    |> cast(attrs, [:attribute, :value])
    |> trim_strings()
    |> validate_required([:attribute, :value])
  end
end
