defmodule Oaks.ClaimsFixtures do
  @moduledoc """
  Sources' claims for tests (`Oaks.Claims`): claims and their values.
  """

  alias Oaks.Claims
  alias Oaks.Claims.{Claim, ClaimValue}
  alias Oaks.SourcesFixtures
  alias Oaks.SpeciesFixtures
  alias Oaks.VocabularyFixtures

  @doc """
  Creates a trait claim. Defaults: a unique value as written, and a new
  source, species and character unless `source_id`, `species_id` and
  `character_id` are given.
  """
  @spec claim_fixture(map() | keyword()) :: Claim.t()
  def claim_fixture(attrs \\ %{}) do
    attrs = Map.new(attrs)

    defaults = %{
      kind: "trait",
      value_as_written: "value #{System.unique_integer([:positive])}",
      source_id: Map.get_lazy(attrs, :source_id, fn -> SourcesFixtures.source_fixture().id end),
      species_id:
        Map.get_lazy(attrs, :species_id, fn -> SpeciesFixtures.species_fixture().id end),
      character_id:
        Map.get_lazy(attrs, :character_id, fn -> VocabularyFixtures.character_fixture().id end)
    }

    {:ok, claim} = defaults |> Map.merge(attrs) |> Claims.create_claim()
    claim
  end

  @doc """
  Creates a claim's value. Defaults: position 0. Give a `claim_id` and the
  value's kind and columns.
  """
  @spec claim_value_fixture(map() | keyword()) :: ClaimValue.t()
  def claim_value_fixture(attrs) do
    {:ok, value} = %{position: 0} |> Map.merge(Map.new(attrs)) |> Claims.create_value()
    value
  end
end
