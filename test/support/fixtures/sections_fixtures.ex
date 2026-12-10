defmodule Oaks.SectionsFixtures do
  @moduledoc """
  Oak Compendium's sections for tests (`Oaks.Sections`), written as an
  editor.
  """

  alias Oaks.AccountsFixtures
  alias Oaks.Sections
  alias Oaks.Sections.{Kinds, Section}
  alias Oaks.SourcesFixtures
  alias Oaks.SpeciesFixtures

  @doc """
  Makes an Oak Compendium section. Defaults: about a new species (unless
  `species_id` or `taxon_id` is given), the first of its subject's kinds it
  has no section of yet (so sections made in turn list in that order), a
  unique text, typed.
  """
  @spec section_fixture(map() | keyword()) :: Section.t()
  def section_fixture(attrs \\ %{}) do
    attrs = Map.new(attrs)
    SourcesFixtures.oak_compendium_fixture()

    subject =
      cond do
        attrs[:taxon_id] -> {:taxon, attrs.taxon_id}
        attrs[:species_id] -> {:species, attrs.species_id}
        true -> {:species, SpeciesFixtures.species_fixture().id}
      end

    attrs =
      %{text: "Section text #{System.unique_integer([:positive])}."}
      |> Map.merge(Map.drop(attrs, [:species_id, :taxon_id]))
      |> Map.put_new_lazy(:kind, fn -> free_kind(subject) end)

    {:ok, section} =
      Sections.create_section(AccountsFixtures.editor_scope_fixture(), subject, attrs)

    section
  end

  # The first of the subject's kinds it has no section of yet.
  defp free_kind({type, _id} = subject) do
    have = subject |> Sections.list_for() |> MapSet.new(& &1.kind)
    type |> Kinds.keys() |> Enum.find(&(not MapSet.member?(have, &1)))
  end
end
