defmodule Oaks.Vocabulary.Property do
  @moduledoc """
  A kind of observation, defined once and reused across parts: vestiture
  means the same on a twig, a bud and a leaf surface, with one term list.

  `kind` is categorical, measure, count or presence; only a measure has a
  `unit`. `advanced` marks a property that needs magnification or
  specialist vocabulary (trichome type), so the ID tool can keep its first
  filters to what anyone can see.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [trim_strings: 1]

  @kinds ~w(categorical measure count presence)

  @type t :: %__MODULE__{
          id: integer() | nil,
          name: String.t() | nil,
          kind: String.t() | nil,
          unit: String.t() | nil,
          definition: String.t() | nil,
          advanced: boolean()
        }

  schema "properties" do
    field :name, :string
    field :kind, :string
    field :unit, :string
    field :definition, :string
    field :advanced, :boolean, default: false
  end

  @doc "The kinds a property can be."
  @spec kinds() :: [String.t()]
  def kinds, do: @kinds

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(property, attrs) do
    property
    |> cast(attrs, [:name, :kind, :unit, :definition, :advanced])
    |> trim_strings()
    |> validate_required([:name, :kind])
    |> validate_inclusion(:kind, @kinds)
    |> validate_unit()
    |> check_constraint(:kind, name: :properties_kind)
    |> check_constraint(:unit, name: :properties_unit)
    |> unique_constraint(:name)
  end

  defp validate_unit(changeset) do
    if get_field(changeset, :unit) && get_field(changeset, :kind) != "measure",
      do: add_error(changeset, :unit, "is only for a measure"),
      else: changeset
  end
end
