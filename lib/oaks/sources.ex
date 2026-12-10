defmodule Oaks.Sources do
  @moduledoc """
  The Sources context.

  Provides functions for querying data sources and species-source
  junction records.

  Sources and a species' source rows are written in the workbench
  (docs/facts-expansion/workbench-editing-step1.md and step3.md): each
  write takes the scope first and refuses without an editor's. The site's
  own two sources, Oak Compendium and Jeff's research (`Source.own?/1`),
  keep their kind and are never deleted. Oak Compendium's text is
  written as sections, so its row is never deleted here, is created only
  empty, by switching a species to Oak Compendium
  (`prefer_oak_compendium/2`), and its ten text fields never change; its
  common names, URL and preferred flag do. A species has at most one
  preferred row: setting one clears the others.
  """

  import Ecto.Query

  alias Ecto.Multi
  alias Oaks.Accounts.Scope
  alias Oaks.Claims
  alias Oaks.Like
  alias Oaks.Repo
  alias Oaks.Sections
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
        authored_date: s.authored_date,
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
  Returns the source of `kind`, the first by id; nil when there is none.
  Oak Compendium and Jeff's research are one of their kind.
  """
  @spec get_source_by_kind(String.t()) :: Source.t() | nil
  def get_source_by_kind(kind) do
    from(s in Source, where: s.kind == ^kind, order_by: [asc: s.id], limit: 1)
    |> Repo.one()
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
  How many species rows each source has, keyed by source id; a source with
  none is absent.
  """
  @spec count_rows_by_source() :: %{integer() => pos_integer()}
  def count_rows_by_source do
    from(ss in SpeciesSource, group_by: ss.source_id, select: {ss.source_id, count(ss.id)})
    |> Repo.all()
    |> Map.new()
  end

  @doc """
  Returns the total count of sources.
  """
  @spec count() :: integer()
  def count do
    Repo.aggregate(Source, :count)
  end

  # -- SpeciesSource queries --

  # The text fields of a species_sources row: each is that source's
  # description of the species for one topic.
  @description_fields ~w(range growth_habit leaves flowers fruits bark twigs buds hardiness_habitat miscellaneous)a

  @doc """
  The text fields of a species' source row, each that source's description
  of one topic (`leaves`, `range` ...), in the order the forms show them.
  """
  @spec description_fields() :: [atom()]
  def description_fields, do: @description_fields

  @doc """
  Returns a species' source rows, each with its source preloaded, ordered by
  the source's name.
  """
  @spec list_species_sources(integer()) :: [SpeciesSource.t()]
  def list_species_sources(species_id) do
    from(ss in SpeciesSource,
      join: s in assoc(ss, :source),
      where: ss.species_id == ^species_id,
      order_by: [asc: s.name, asc: s.id],
      preload: [source: s]
    )
    |> Repo.all()
  end

  @doc """
  Returns how many source rows with any description text each species has,
  as a map of species id to count. Blank fields don't count; species with
  none are absent.
  """
  @spec count_descriptions_by_species() :: %{integer() => pos_integer()}
  def count_descriptions_by_species do
    from(ss in SpeciesSource,
      where: ^any_description(),
      group_by: ss.species_id,
      select: {ss.species_id, count(ss.id)}
    )
    |> Repo.all()
    |> Map.new()
  end

  @doc """
  The ids of the species that a source of `kind` (`"oak_compendium"`, say)
  describes: their row from it has any nonblank description field.
  """
  @spec species_ids_described_by(String.t()) :: MapSet.t(integer())
  def species_ids_described_by(kind) do
    from(ss in SpeciesSource,
      join: s in assoc(ss, :source),
      where: s.kind == ^kind,
      where: ^any_description(),
      distinct: true,
      select: ss.species_id
    )
    |> Repo.all()
    |> MapSet.new()
  end

  defp any_description do
    Enum.reduce(@description_fields, dynamic(false), fn field, acc ->
      dynamic([ss], ^acc or fragment("trim(coalesce(?, '')) != ''", field(ss, ^field)))
    end)
  end

  @doc """
  Finds the description fields that contain every one of `words`,
  case-insensitively (LIKE with ESCAPE, so `%` and `_` match themselves),
  among the rows of the species in `species_ids`, or of every species for
  `:all`. Returns one map per matching field, `%{species_source: row,
  field: field, text: text}`, the row's source preloaded, ordered by species
  id, source name and field. No words find nothing.
  """
  @spec search_descriptions([String.t()], [integer()] | :all) :: [
          %{species_source: SpeciesSource.t(), field: atom(), text: String.t()}
        ]
  def search_descriptions([], _species_ids), do: []
  def search_descriptions(_words, []), do: []

  def search_descriptions(words, species_ids) do
    patterns = Enum.map(words, &Like.contains/1)

    any_match =
      Enum.reduce(@description_fields, dynamic(false), fn field, acc ->
        dynamic([ss], ^acc or ^all_words(field, patterns))
      end)

    from(ss in SpeciesSource,
      join: s in assoc(ss, :source),
      where: ^any_match,
      order_by: [asc: ss.species_id, asc: s.name, asc: s.id],
      preload: [source: s]
    )
    |> in_species(species_ids)
    |> Repo.all()
    # The query finds the rows; the same test in memory picks the fields of
    # each that matched.
    |> Enum.flat_map(fn row ->
      for field <- @description_fields,
          text = Map.get(row, field),
          is_binary(text),
          Like.contains_all?(text, words),
          do: %{species_source: row, field: field, text: text}
    end)
  end

  defp all_words(field, patterns) do
    Enum.reduce(patterns, dynamic(true), fn pattern, acc ->
      dynamic([ss], ^acc and fragment("lower(?) LIKE ? ESCAPE '\\'", field(ss, ^field), ^pattern))
    end)
  end

  defp in_species(query, :all), do: query
  defp in_species(query, ids), do: where(query, [ss], ss.species_id in ^ids)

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
  Returns the sources a species can have data added from: those it has no
  row from yet, but Oak Compendium, whose text is written as sections.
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
      where: is_nil(s.kind) or s.kind != "oak_compendium",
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
  Creates a new source, for an editor's `scope`.
  """
  @spec create_source(Scope.t() | nil, map()) ::
          {:ok, Source.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def create_source(scope, attrs) do
    with :ok <- Scope.require_editor(scope) do
      %Source{}
      |> Source.changeset(attrs)
      |> Repo.insert()
    end
  end

  @doc """
  Updates a source, for an editor's `scope`. The site's own two keep their
  kind: the site finds each by it.
  """
  @spec update_source(Scope.t() | nil, Source.t(), map()) ::
          {:ok, Source.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def update_source(scope, %Source{} = source, attrs) do
    with :ok <- Scope.require_editor(scope) do
      source
      |> Source.changeset(attrs)
      |> keep_own_kind(source)
      |> Repo.update()
    end
  end

  defp keep_own_kind(changeset, source) do
    if Source.own?(source) and Ecto.Changeset.changed?(changeset, :kind) do
      Ecto.Changeset.add_error(
        changeset,
        :kind,
        "can't change: the site finds #{Source.kind_label(source.kind)} by its kind"
      )
    else
      changeset
    end
  end

  @doc """
  Deletes a source, for an editor's `scope`. Returns an error changeset
  for the site's own two, and while species have data from it (and so
  names, which need it), or it makes claims (`Oaks.Claims`) or has
  sections (`Oaks.Sections`).
  """
  @spec delete_source(Scope.t() | nil, Source.t()) ::
          {:ok, Source.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def delete_source(scope, %Source{} = source) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transaction(fn -> delete_unused(source) end)
  end

  defp delete_unused(source) do
    cond do
      Source.own?(source) ->
        refuse_delete(source, "is the site's own source")

      Repo.exists?(from(ss in SpeciesSource, where: ss.source_id == ^source.id)) ->
        refuse_delete(source, "has species data")

      Claims.from_source?(source.id) ->
        refuse_delete(source, "has claims")

      Sections.from_source?(source.id) ->
        refuse_delete(source, "has sections")

      true ->
        delete_or_rollback(source)
    end
  end

  defp refuse_delete(source, message) do
    source
    |> Ecto.Changeset.change()
    |> Ecto.Changeset.add_error(:id, message)
    |> Repo.rollback()
  end

  defp delete_or_rollback(record) do
    case Repo.delete(record) do
      {:ok, deleted} -> deleted
      {:error, changeset} -> Repo.rollback(changeset)
    end
  end

  # -- SpeciesSource mutations --

  @doc """
  Creates a species' source row, with its common names (`local_names`).
  Oak Compendium's row is refused: its text is written as sections.
  """
  @spec create_species_source(Scope.t() | nil, map()) ::
          {:ok, SpeciesSource.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def create_species_source(scope, attrs) do
    with :ok <- Scope.require_editor(scope) do
      changeset =
        %SpeciesSource{}
        |> change_species_source(attrs)
        |> refuse_oak_compendium(:source_id)

      names = Name.changed_list(changeset, :local_names) || []

      Multi.new()
      |> Multi.insert(:species_source, changeset)
      |> clear_other_preferred()
      |> Multi.run(:names, fn _repo, %{species_source: species_source} ->
        replace_common_names(scope, species_source, names)
      end)
      |> commit_species_source()
    end
  end

  @doc """
  Updates a species' source row, and its common names when `attrs` change
  them (`local_names`). Setting it preferred clears the species' other
  preferred rows. Oak Compendium's ten text fields don't change.
  """
  @spec update_species_source(Scope.t() | nil, SpeciesSource.t(), map()) ::
          {:ok, SpeciesSource.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def update_species_source(scope, %SpeciesSource{} = species_source, attrs) do
    with :ok <- Scope.require_editor(scope) do
      changeset =
        species_source
        |> change_species_source(attrs)
        |> refuse_oak_compendium(@description_fields)

      names = Name.changed_list(changeset, :local_names)

      Multi.new()
      |> Multi.update(:species_source, changeset)
      |> clear_other_preferred()
      |> Multi.run(:names, fn _repo, %{species_source: updated} ->
        replace_common_names(scope, updated, names)
      end)
      |> commit_species_source()
    end
  end

  @doc """
  Switches a species to Oak Compendium: makes its Oak Compendium row
  preferred, which clears its other rows' flag, so the public page shows
  Oak Compendium's entry (docs/facts-expansion/workbench-v1-step5-show.md,
  section 5). A species with no Oak Compendium row gets one, empty (no
  text, no URL): this is the one way to make that row outside the import.
  Returns `{:error, :not_oak_compendium}` when there is no Oak Compendium
  source.
  """
  @spec prefer_oak_compendium(Scope.t() | nil, Species.t()) ::
          {:ok, SpeciesSource.t()}
          | {:error, :unauthorized | :not_oak_compendium | Ecto.Changeset.t()}
  def prefer_oak_compendium(scope, %Species{id: species_id}) do
    with :ok <- Scope.require_editor(scope),
         %Source{id: source_id} <-
           get_source_by_kind("oak_compendium") || {:error, :not_oak_compendium} do
      row =
        Repo.get_by(SpeciesSource, species_id: species_id, source_id: source_id) ||
          %SpeciesSource{species_id: species_id, source_id: source_id}

      Multi.new()
      |> Multi.insert_or_update(
        :species_source,
        Ecto.Changeset.change(row, is_preferred: true)
      )
      |> clear_other_preferred()
      |> commit_species_source()
    end
  end

  # The row's common names, when the attrs changed them.
  defp replace_common_names(_scope, _species_source, nil), do: {:ok, []}

  defp replace_common_names(scope, species_source, names) do
    SpeciesContext.replace_source_common_names(
      scope,
      species_source.species_id,
      species_source.source_id,
      names
    )
  end

  # A species has one preferred row: the one just saved, when it is.
  defp clear_other_preferred(multi) do
    Multi.run(multi, :preferred, fn repo, %{species_source: saved} ->
      {n, _} =
        if saved.is_preferred,
          do:
            repo.update_all(
              from(ss in SpeciesSource,
                where:
                  ss.species_id == ^saved.species_id and ss.id != ^saved.id and ss.is_preferred
              ),
              set: [is_preferred: false]
            ),
          else: {0, nil}

      {:ok, n}
    end)
  end

  # Oak Compendium's text is written as sections: its row isn't made here
  # (`:source_id`), and its text fields don't change (the fields).
  defp refuse_oak_compendium(changeset, fields) do
    if oak_compendium_row?(changeset), do: refuse_fields(changeset, fields), else: changeset
  end

  defp refuse_fields(changeset, :source_id),
    do: Ecto.Changeset.add_error(changeset, :source_id, oak_compendium_message())

  defp refuse_fields(changeset, fields) do
    Enum.reduce(fields, changeset, fn field, changeset ->
      if Ecto.Changeset.changed?(changeset, field),
        do: Ecto.Changeset.add_error(changeset, field, oak_compendium_message()),
        else: changeset
    end)
  end

  defp oak_compendium_row?(changeset) do
    source_id = Ecto.Changeset.get_field(changeset, :source_id)
    match?(%{id: ^source_id}, get_source_by_kind("oak_compendium"))
  end

  defp oak_compendium_message, do: "is Oak Compendium, whose text is written as sections"

  defp commit_species_source(multi) do
    case Repo.transaction(multi) do
      {:ok, %{species_source: species_source}} -> {:ok, species_source}
      {:error, :species_source, changeset, _} -> {:error, changeset}
      {:error, :names, changeset, _} -> {:error, changeset}
    end
  end

  @doc """
  Deletes a species' source row; its common names go with it (the
  composite key on `names`). Oak Compendium's row is refused: its text is
  the public page's until it shows sections.
  """
  @spec delete_species_source(Scope.t() | nil, SpeciesSource.t()) ::
          {:ok, SpeciesSource.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def delete_species_source(scope, %SpeciesSource{} = species_source) do
    with :ok <- Scope.require_editor(scope) do
      changeset =
        species_source
        |> Ecto.Changeset.change()
        |> refuse_oak_compendium(:source_id)

      if changeset.valid?, do: Repo.delete(species_source), else: {:error, changeset}
    end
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
      publisher: source.publisher,
      year: Source.authored_year(source),
      url: source.url,
      isbn: source.isbn,
      doi: source.doi,
      notes: source.notes,
      license: source.license,
      license_url: source.license_url
    }
  end
end
