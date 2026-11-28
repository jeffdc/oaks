defmodule Oaks.Sources do
  @moduledoc """
  The Sources context.

  Provides functions for querying data sources and species-source
  junction records.
  """

  import Ecto.Query

  alias Ecto.Multi
  alias Oaks.Repo
  alias Oaks.Sources.{Source, SpeciesSource}
  alias Oaks.Species, as: SpeciesContext
  alias Oaks.Species.Name
  alias Oaks.Species.Species

  # -- List --

  @doc """
  Returns all sources ordered by name.
  """
  @spec list_sources() :: [Source.t()]
  def list_sources do
    from(s in Source, order_by: [asc: s.name])
    |> Repo.all()
  end

  @doc """
  Returns all sources ordered by name, each with a virtual `species_count`.

  Returns a list of maps with source fields plus `:species_count`.
  """
  @spec list_sources_with_species_count() :: [map()]
  def list_sources_with_species_count do
    from(s in Source,
      left_join: ss in SpeciesSource,
      on: ss.source_id == s.id,
      group_by: s.id,
      order_by: [asc: s.name],
      select: %{
        id: s.id,
        source_type: s.source_type,
        name: s.name,
        description: s.description,
        author: s.author,
        year: s.year,
        url: s.url,
        species_count: count(ss.id)
      }
    )
    |> Repo.all()
  end

  @doc """
  Returns a source by ID, or nil if not found.
  """
  @spec get_source(integer()) :: Source.t() | nil
  def get_source(id) do
    Repo.get(Source, id)
  end

  @doc """
  Returns species associated with a given source, ordered by scientific name.

  Each species is returned with basic fields needed for display and linking.
  """
  @spec get_species_for_source(integer()) :: [Species.t()]
  def get_species_for_source(source_id) do
    from(sp in Species,
      join: ss in SpeciesSource,
      on: ss.species_id == sp.id,
      where: ss.source_id == ^source_id,
      order_by: [asc: sp.scientific_name],
      select: sp
    )
    |> Repo.all()
  end

  @doc """
  Returns the total count of sources.
  """
  @spec count() :: integer()
  def count do
    Repo.aggregate(Source, :count)
  end

  # -- SpeciesSource queries --

  @doc """
  Returns a species_source by ID, preloading source and species.
  Raises if not found.
  """
  @spec get_species_source!(integer()) :: SpeciesSource.t()
  def get_species_source!(id) do
    SpeciesSource
    |> Repo.get!(id)
    |> Repo.preload([:source, :species])
  end

  @doc """
  Returns sources that are NOT already linked to the given species.
  """
  @spec available_sources_for_species(integer()) :: [Source.t()]
  def available_sources_for_species(species_id) do
    linked_source_ids =
      from(ss in SpeciesSource,
        where: ss.species_id == ^species_id,
        select: ss.source_id
      )

    from(s in Source,
      where: s.id not in subquery(linked_source_ids),
      order_by: [asc: s.name]
    )
    |> Repo.all()
  end

  # -- Changesets --

  @doc """
  Returns a changeset for tracking source changes.
  """
  @spec change_source(Source.t(), map()) :: Ecto.Changeset.t()
  def change_source(%Source{} = source, attrs \\ %{}) do
    Source.changeset(source, attrs)
  end

  @doc """
  Returns a changeset for tracking species_source changes.
  """
  @spec change_species_source(SpeciesSource.t(), map()) :: Ecto.Changeset.t()
  def change_species_source(%SpeciesSource{} = species_source, attrs \\ %{}) do
    attrs = Map.new(attrs)

    species_source
    |> put_common_names()
    |> SpeciesSource.changeset(attrs)
    |> Name.cast_text(:local_names, attrs)
  end

  # The edit form shows the row's common names as text, as it did when the
  # column held it. Loaded once; validation passes keep the text.
  defp put_common_names(%SpeciesSource{id: id, local_names: nil} = species_source)
       when not is_nil(id) do
    SpeciesContext.put_source_common_names(species_source)
  end

  defp put_common_names(%SpeciesSource{} = species_source), do: species_source

  # -- Mutations --

  @doc """
  Creates a new source with the given attributes.
  """
  @spec create_source(map()) :: {:ok, Source.t()} | {:error, Ecto.Changeset.t()}
  def create_source(attrs) do
    %Source{}
    |> Source.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a source with the given attributes.
  """
  @spec update_source(Source.t(), map()) :: {:ok, Source.t()} | {:error, Ecto.Changeset.t()}
  def update_source(%Source{} = source, attrs) do
    source
    |> Source.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a source. Returns an error changeset while species have data from it.
  """
  @spec delete_source(Source.t()) :: {:ok, Source.t()} | {:error, Ecto.Changeset.t()}
  def delete_source(%Source{} = source) do
    Repo.transaction(fn ->
      if Repo.exists?(from(ss in SpeciesSource, where: ss.source_id == ^source.id)) do
        source
        |> Ecto.Changeset.change()
        |> Ecto.Changeset.add_error(:id, "has species data")
        |> Repo.rollback()
      else
        delete_or_rollback(source)
      end
    end)
  end

  defp delete_or_rollback(record) do
    case Repo.delete(record) do
      {:ok, deleted} -> deleted
      {:error, changeset} -> Repo.rollback(changeset)
    end
  end

  # -- SpeciesSource mutations --

  @doc """
  Creates a new species_source with the given attributes.
  """
  @spec create_species_source(map()) :: {:ok, SpeciesSource.t()} | {:error, Ecto.Changeset.t()}
  def create_species_source(attrs) do
    changeset = change_species_source(%SpeciesSource{}, attrs)
    names = Name.changed_list(changeset, :local_names) || []

    Multi.new()
    |> Multi.insert(:species_source, changeset)
    |> Multi.run(:names, fn _repo, %{species_source: species_source} ->
      SpeciesContext.replace_source_common_names(
        species_source.species_id,
        species_source.source_id,
        names
      )
    end)
    |> commit_species_source()
  end

  @doc """
  Updates a species_source with the given attributes, and its common names
  when the form changed them.
  """
  @spec update_species_source(SpeciesSource.t(), map()) ::
          {:ok, SpeciesSource.t()} | {:error, Ecto.Changeset.t()}
  def update_species_source(%SpeciesSource{} = species_source, attrs) do
    changeset = change_species_source(species_source, attrs)

    case Name.changed_list(changeset, :local_names) do
      nil -> Repo.update(changeset)
      names -> update_with_common_names(changeset, names)
    end
  end

  defp update_with_common_names(changeset, names) do
    if changeset.valid? do
      Multi.new()
      |> Multi.update(:species_source, changeset)
      |> Multi.run(:names, fn _repo, %{species_source: updated} ->
        SpeciesContext.replace_source_common_names(updated.species_id, updated.source_id, names)
      end)
      |> commit_species_source()
    else
      Repo.update(changeset)
    end
  end

  defp commit_species_source(multi) do
    case Repo.transaction(multi) do
      {:ok, %{species_source: species_source}} -> {:ok, species_source}
      {:error, :species_source, changeset, _} -> {:error, changeset}
      {:error, :names, changeset, _} -> {:error, changeset}
    end
  end

  @doc """
  Deletes a species_source record.
  """
  @spec delete_species_source(SpeciesSource.t()) ::
          {:ok, SpeciesSource.t()} | {:error, Ecto.Changeset.t()}
  def delete_species_source(%SpeciesSource{} = species_source) do
    Repo.delete(species_source)
  end

  # -- Serialization --

  @doc """
  Converts a source struct to an API response map.
  """
  @spec to_map(Source.t()) :: map()
  def to_map(source) do
    %{
      id: source.id,
      source_type: source.source_type,
      name: source.name,
      description: source.description,
      author: source.author,
      year: source.year,
      url: source.url,
      isbn: source.isbn,
      doi: source.doi,
      notes: source.notes,
      license: source.license,
      license_url: source.license_url
    }
  end
end
