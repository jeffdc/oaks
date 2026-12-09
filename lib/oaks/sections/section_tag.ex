defmodule Oaks.Sections.SectionTag do
  @moduledoc """
  A tag on a section ("leaves", "overview"), which labels it: the first
  is its label in the workbench. Normalized as value tags are
  (`Oaks.ChangesetHelpers.normalize_tag/2`), unique per section.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [normalize_tag: 2]

  alias Oaks.Sections.Section

  @type t :: %__MODULE__{
          id: integer() | nil,
          section_id: integer() | nil,
          tag: String.t() | nil
        }

  schema "section_tags" do
    field :tag, :string

    belongs_to :section, Section
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(tag, attrs) do
    tag
    |> cast(attrs, [:section_id, :tag])
    |> normalize_tag(:tag)
    |> validate_required([:section_id, :tag])
    |> check_constraint(:tag, name: :section_tags_tag)
    |> foreign_key_constraint(:section_id)
    |> unique_constraint([:section_id, :tag],
      error_key: :tag,
      message: "is already a tag of this section"
    )
  end
end
