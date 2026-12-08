defmodule Oaks.ClaimsFixtures do
  @moduledoc """
  Claims for tests (`Oaks.Claims`): sources' claims, Oak Compendium's
  conclusions and their values, written as an editor.
  """

  alias Oaks.AccountsFixtures
  alias Oaks.Claims
  alias Oaks.Claims.{Claim, ClaimValue}
  alias Oaks.SourcesFixtures
  alias Oaks.SpeciesFixtures
  alias Oaks.VocabularyFixtures

  @doc """
  Creates a source's trait claim. Defaults: a unique value as written, and
  a new source, species and character unless `source_id`, `species_id` and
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

    {:ok, claim} =
      Claims.create_claim(AccountsFixtures.editor_scope_fixture(), Map.merge(defaults, attrs))

    claim
  end

  @doc """
  Makes Oak Compendium's conclusion on a species' character. Defaults: a
  new species and character unless `species_id` and `character_id` are
  given.
  """
  @spec conclusion_fixture(map() | keyword()) :: Claim.t()
  def conclusion_fixture(attrs \\ %{}) do
    attrs = Map.new(attrs)
    SourcesFixtures.oak_compendium_fixture()
    species_id = Map.get_lazy(attrs, :species_id, fn -> SpeciesFixtures.species_fixture().id end)

    character_id =
      Map.get_lazy(attrs, :character_id, fn -> VocabularyFixtures.character_fixture().id end)

    {:ok, claim} =
      Claims.ensure_conclusion(AccountsFixtures.editor_scope_fixture(), species_id, character_id)

    claim
  end

  @doc """
  Adds a value to a claim, after its others. Give a `claim_id` and the
  value's kind and columns. A relative value may name any species: the
  fixture skips the hybrid's parents check (`parents: :any`) unless `opts`
  give parents.
  """
  @spec claim_value_fixture(map() | keyword(), Claims.value_opts()) :: ClaimValue.t()
  def claim_value_fixture(attrs, opts \\ [parents: :any]) do
    attrs = Map.new(attrs)
    scope = AccountsFixtures.editor_scope_fixture()
    {:ok, value} = Claims.add_value(scope, attrs.claim_id, Map.delete(attrs, :claim_id), opts)
    value
  end
end
