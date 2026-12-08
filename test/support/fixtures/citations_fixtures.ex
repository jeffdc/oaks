defmodule Oaks.CitationsFixtures do
  @moduledoc """
  Citations for tests (`Oaks.Citations`), written as an editor.
  """

  alias Oaks.AccountsFixtures
  alias Oaks.Citations
  alias Oaks.Citations.Citation
  alias Oaks.ClaimsFixtures
  alias Oaks.MaterialsFixtures

  @doc """
  Makes a citation. Defaults: a new conclusion citing a new material
  whole, unless the attrs name the citer (`claim_id` or `section_id`) or
  what it cites (`cited_claim_id`, `material_id` or
  `inat_observation_id`, with a `quote` and `hint` for a passage).
  """
  @spec citation_fixture(map() | keyword()) :: Citation.t()
  def citation_fixture(attrs \\ %{}) do
    attrs = Map.new(attrs)

    citer =
      if Map.has_key?(attrs, :claim_id) or Map.has_key?(attrs, :section_id),
        do: %{},
        else: %{claim_id: ClaimsFixtures.conclusion_fixture().id}

    cited =
      if Enum.any?(
           [:cited_claim_id, :material_id, :inat_observation_id],
           &Map.has_key?(attrs, &1)
         ),
         do: %{},
         else: %{material_id: MaterialsFixtures.material_fixture().id}

    {:ok, citation} =
      Citations.create_citation(
        AccountsFixtures.editor_scope_fixture(),
        citer |> Map.merge(cited) |> Map.merge(attrs)
      )

    citation
  end
end
