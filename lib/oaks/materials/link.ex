defmodule Oaks.Materials.Link do
  @moduledoc """
  What a material is `about`, `mentions` or `compares`: exactly one species
  or taxon, and optionally a character or a part, not both. A link may name
  a part where the model's names a character, since Jeff's 2026-11 sorting
  put texts under a part ("leaves") more often than a character.

  A link is unique over all its columns, NULLs included (the table's
  expression index `idx_material_links_unique`). Its species or taxon is
  RESTRICT, so neither can be deleted while material points at it. The
  species, taxon, character and part are other contexts' rows, held as
  plain ids.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [validate_one_of: 4]

  alias Oaks.Materials.Material

  @roles ~w(about mentions compares)

  @type t :: %__MODULE__{
          id: integer() | nil,
          material_id: integer() | nil,
          species_id: integer() | nil,
          taxon_id: integer() | nil,
          role: String.t() | nil,
          character_id: integer() | nil,
          part_id: integer() | nil
        }

  schema "material_links" do
    field :role, :string
    # Foreign keys into other contexts' tables, as plain ids: no
    # associations across contexts (S1). The workbench composes them.
    field :species_id, :integer
    field :taxon_id, :integer
    field :character_id, :integer
    field :part_id, :integer

    belongs_to :material, Material
  end

  @doc "The roles a link can have."
  @spec roles() :: [String.t()]
  def roles, do: @roles

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(link, attrs) do
    link
    |> cast(attrs, [:material_id, :species_id, :taxon_id, :role, :character_id, :part_id])
    |> validate_required([:material_id, :role])
    |> validate_inclusion(:role, @roles)
    |> validate_one_of(:species_id, :taxon_id,
      none: "needs a species or a taxon",
      both: "can't be set with a taxon"
    )
    |> validate_one_of(:part_id, :character_id, both: "can't be set with a character")
    |> check_constraint(:role, name: :material_links_role)
    |> check_constraint(:species_id, name: :material_links_subject)
    |> check_constraint(:part_id, name: :material_links_detail)
    |> foreign_key_constraint(:material_id)
    |> foreign_key_constraint(:species_id)
    |> foreign_key_constraint(:taxon_id)
    |> foreign_key_constraint(:character_id)
    |> foreign_key_constraint(:part_id)
    |> unique_constraint(:material_id,
      name: :idx_material_links_unique,
      message: "already has this link"
    )
  end
end
