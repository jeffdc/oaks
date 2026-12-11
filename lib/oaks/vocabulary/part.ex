defmodule Oaks.Vocabulary.Part do
  @moduledoc """
  A place on the plant, in a tree: leaf › lower surface; acorn › cup ›
  scales. A part's name is unique under its parent (root parts included),
  not across the tree: `scales` is under both bud and cup. `position` orders
  the root parts, from 0, in a reading order (plant, bark, branch, …); a
  sub-part has one too, but sub-parts are listed by name.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [trim_strings: 1]

  alias Oaks.Vocabulary.Key

  @type t :: %__MODULE__{
          id: integer() | nil,
          key: String.t() | nil,
          name: String.t() | nil,
          parent_id: integer() | nil,
          position: integer() | nil
        }

  schema "parts" do
    field :key, :string
    field :name, :string
    field :position, :integer

    belongs_to :parent, __MODULE__
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(part, attrs) do
    part
    |> cast(attrs, [:key, :name, :parent_id, :position])
    |> trim_strings()
    |> validate_required([:key, :name, :position])
    |> validate_number(:position, greater_than_or_equal_to: 0)
    |> Key.validate()
    |> foreign_key_constraint(:parent_id)
    |> unique_constraint(:key)
    |> unique_constraint(:name,
      name: :idx_parts_parent_name,
      message: "is already a part under this parent"
    )
  end
end
