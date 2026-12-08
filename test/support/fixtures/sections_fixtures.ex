defmodule Oaks.SectionsFixtures do
  @moduledoc """
  Oak Compendium's sections for tests (`Oaks.Sections`), written as an
  editor.
  """

  alias Oaks.AccountsFixtures
  alias Oaks.Sections
  alias Oaks.Sections.{Section, SectionTag}
  alias Oaks.SourcesFixtures
  alias Oaks.SpeciesFixtures

  @doc """
  Makes an Oak Compendium section. Defaults: about a new species (unless
  `species_id` or `taxon_id` is given), a unique text, typed.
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

    {:ok, section} =
      Sections.create_section(AccountsFixtures.editor_scope_fixture(), subject, attrs)

    section
  end

  @doc "Tags a section. Defaults: a new section and a unique tag."
  @spec section_tag_fixture(map() | keyword()) :: SectionTag.t()
  def section_tag_fixture(attrs \\ %{}) do
    attrs = Map.new(attrs)
    section_id = Map.get_lazy(attrs, :section_id, fn -> section_fixture().id end)
    tag = Map.get(attrs, :tag, "tag #{System.unique_integer([:positive])}")
    {:ok, tag} = Sections.add_tag(AccountsFixtures.editor_scope_fixture(), section_id, tag)
    tag
  end
end
