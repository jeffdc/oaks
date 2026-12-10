defmodule Oaks.SourcesFixtures do
  @moduledoc """
  Sources and species–source links for tests (`Oaks.Sources`).

  Every source gets a unique name, so tests never depend on the seeded
  sources.
  """

  alias Oaks.AccountsFixtures
  alias Oaks.Repo
  alias Oaks.Sources
  alias Oaks.Sources.{Source, SpeciesSource}
  alias Oaks.Species, as: SpeciesContext
  alias Oaks.Species.{Name, Species}

  @doc """
  Creates a source through `Sources.create_source/2`, as an editor.
  Defaults: a unique `name`, `source_type: "website"` and `kind:
  "website"`, with no URL.
  """
  @spec source_fixture(map() | keyword()) :: Source.t()
  def source_fixture(attrs \\ %{}) do
    defaults = %{
      name: "Source #{System.unique_integer([:positive])}",
      source_type: "website",
      kind: "website"
    }

    attrs = Map.merge(defaults, Map.new(attrs))
    {:ok, source} = Sources.create_source(AccountsFixtures.editor_scope_fixture(), attrs)
    source
  end

  @doc """
  The Oak Compendium source: the one this test made already, else a new
  one. There can be only one of its kind, so a test that asks twice gets
  the same source. The seeds' Oak Compendium has no kind, so this never
  reads it.
  """
  @spec oak_compendium_fixture() :: Source.t()
  def oak_compendium_fixture do
    Sources.get_source_by_kind("oak_compendium") ||
      source_fixture(name: "Oak Compendium", kind: "oak_compendium")
  end

  @doc """
  Jeff's research source, as `oak_compendium_fixture/0` gives Oak
  Compendium: the one this test made already, else a new one.
  """
  @spec jeff_research_fixture() :: Source.t()
  def jeff_research_fixture do
    Sources.get_source_by_kind("jeff_research") ||
      source_fixture(name: "Jeff Clark (field research)", kind: "jeff_research")
  end

  @doc """
  Links `species` to `source` through `Sources.create_species_source/2`, as
  an editor, with any per-source data in `attrs`. A list given for
  `local_names` is encoded as JSON. Oak Compendium's row, which the
  context refuses (its text is written as sections), is inserted through
  its changeset, as the import does.
  """
  @spec species_source_fixture(Species.t(), Source.t(), map() | keyword()) :: SpeciesSource.t()
  def species_source_fixture(%Species{} = species, %Source{} = source, attrs \\ %{}) do
    attrs =
      attrs
      |> Map.new()
      |> Map.update(:local_names, nil, fn
        names when is_list(names) -> Jason.encode!(names)
        names -> names
      end)

    attrs = Map.merge(attrs, %{species_id: species.id, source_id: source.id})
    {:ok, species_source} = create_species_source(source, attrs)
    species_source
  end

  defp create_species_source(%Source{kind: "oak_compendium"}, attrs) do
    scope = AccountsFixtures.editor_scope_fixture()
    changeset = Sources.change_species_source(%SpeciesSource{}, attrs)
    species_source = Repo.insert!(changeset)
    names = Name.changed_list(changeset, :local_names) || []

    {:ok, _names} =
      SpeciesContext.replace_source_common_names(scope, attrs.species_id, attrs.source_id, names)

    {:ok, species_source}
  end

  defp create_species_source(_source, attrs),
    do: Sources.create_species_source(AccountsFixtures.editor_scope_fixture(), attrs)
end
