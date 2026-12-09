defmodule Oaks.MaterialsFixtures do
  @moduledoc """
  Jeff's material for tests (`Oaks.Materials`): materials with a unique
  external key, and their links.
  """

  alias Oaks.Materials
  alias Oaks.Materials.{Link, Material}

  @doc """
  Creates a material. Defaults: an iNat comment by Jeff, a unique text and
  external key, triaged.
  """
  @spec material_fixture(map() | keyword()) :: Material.t()
  def material_fixture(attrs \\ %{}) do
    n = System.unique_integer([:positive])

    defaults = %{
      kind: "inat_comment",
      text: "Material text #{n}.",
      authorship: "jeff",
      triage_state: "triaged",
      external_key: "c#{n}"
    }

    {:ok, material} = defaults |> Map.merge(Map.new(attrs)) |> Materials.create_material()
    material
  end

  @doc """
  Creates a material link. Defaults: about, and a new material unless
  `material_id` is given. Give a `species_id` or a `taxon_id`.
  """
  @spec material_link_fixture(map() | keyword()) :: Link.t()
  def material_link_fixture(attrs) do
    attrs = Map.new(attrs)

    defaults = %{
      role: "about",
      material_id: Map.get_lazy(attrs, :material_id, fn -> material_fixture().id end)
    }

    {:ok, link} = defaults |> Map.merge(attrs) |> Materials.create_link()
    link
  end
end
