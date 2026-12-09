defmodule Oaks.SpeciesFixtures do
  @moduledoc """
  Species and hybrids for tests (`Oaks.Species`).

  Every fixture gets a unique name, so tests never depend on what the seeds
  hold, and sits in the genus unless `taxon_id` places it elsewhere. Pass an
  Elixir list for `synonyms`; it's encoded before the insert.
  """

  alias Oaks.AccountsFixtures
  alias Oaks.Species
  alias Oaks.Species.Species, as: SpeciesSchema
  alias Oaks.TaxonomyFixtures

  @json_list_fields [:synonyms]

  @doc "A unique species name (no ×), for fixtures and form input."
  def unique_species_name, do: "species#{System.unique_integer([:positive])}"

  @doc """
  Creates a non-hybrid species through `Species.create_species/2`, as an
  editor.
  Defaults: a unique `scientific_name`, `is_hybrid: false` and the genus as
  its taxon.
  """
  @spec species_fixture(map() | keyword()) :: SpeciesSchema.t()
  def species_fixture(attrs \\ %{}) do
    create(%{scientific_name: unique_species_name(), is_hybrid: false}, attrs)
  end

  @doc """
  Creates a hybrid through `Species.create_species/2`, as an editor. Defaults: a unique
  `scientific_name` starting with ×, `is_hybrid: true` and the genus as its
  taxon.
  """
  @spec hybrid_fixture(map() | keyword()) :: SpeciesSchema.t()
  def hybrid_fixture(attrs \\ %{}) do
    name = "×hybrid#{System.unique_integer([:positive])}"
    create(%{scientific_name: name, is_hybrid: true}, attrs)
  end

  defp create(defaults, attrs) do
    attrs =
      attrs
      |> Map.new()
      |> Map.new(fn
        {key, value} when key in @json_list_fields and is_list(value) ->
          {key, Jason.encode!(value)}

        pair ->
          pair
      end)

    {:ok, species} =
      defaults
      |> Map.put(:taxon_id, TaxonomyFixtures.genus_id())
      |> Map.merge(attrs)
      |> then(&Species.create_species(AccountsFixtures.editor_scope_fixture(), &1))

    species
  end
end
