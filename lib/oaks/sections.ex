defmodule Oaks.Sections do
  @moduledoc """
  Oak Compendium's prose: sections about a species or higher taxon,
  Markdown, labelled by their tags. It owns `sections` and `section_tags`
  (docs/facts-expansion/workbench-v1-step2.md, sections 0 and 1).

  Sections are Oak Compendium's only: prose is Jeff's. A new section's
  source is Oak Compendium, found by its kind, never by id, and every write
  refuses a section of another source with `{:error, :not_oak_compendium}`
  (the import can't make one either: `validate_source/1`). Every write
  takes the scope first and returns `{:error, :unauthorized}` without an
  editor's (`Oaks.Accounts.Scope.editor?/1`).

  The public pages show sections through `Oaks.Entries`: a switched
  species' in place of Oak Compendium's `species_sources` text, and a
  taxon's in place of `taxa.content` (docs/facts-expansion/
  workbench-v1-step5-show.md). This module never calls `Oaks.Citations`,
  which reads it; a section's citations go with it by the table's cascade.
  """

  import Ecto.Query

  alias Oaks.Accounts.Scope
  alias Oaks.Like
  alias Oaks.Repo
  alias Oaks.Sections.{Section, SectionTag}
  alias Oaks.Sources

  @typedoc "A species or higher taxon by id: what a section is about."
  @type subject :: {:species, integer()} | {:taxon, integer()}

  @typedoc """
  A search's scope: everything, or the sections about any of these species
  and taxa.
  """
  @type search_scope :: :all | %{species: [integer()], taxa: [integer()]}

  @type write_error :: :unauthorized | :not_found | :not_oak_compendium | Ecto.Changeset.t()

  # -- Reading --

  @doc "A species' or taxon's sections in order, their tags preloaded."
  @spec list_for(subject()) :: [Section.t()]
  def list_for(subject) do
    from(s in Section, where: ^subject_is(subject), order_by: [asc: s.position, asc: s.id])
    |> preload(:tags)
    |> Repo.all()
  end

  @doc "The section with `id`, its tags preloaded, or nil."
  @spec get_section(integer() | nil) :: Section.t() | nil
  def get_section(nil), do: nil
  def get_section(id), do: Section |> Repo.get(id) |> Repo.preload(:tags)

  @doc """
  Whether any section is about a species or taxon. Deleting one is refused
  while it is (`Oaks.Species.delete_changeset/1`,
  `Oaks.Taxonomy.taxon_usage/1`): Jeff's prose is never lost to a delete.
  """
  @spec about?(subject()) :: boolean()
  def about?(subject), do: Repo.exists?(from(s in Section, where: ^subject_is(subject)))

  @doc """
  Whether a source has sections. Deleting one is refused while it does
  (`Oaks.Sources.delete_source/1`).
  """
  @spec from_source?(integer()) :: boolean()
  def from_source?(source_id),
    do: Repo.exists?(from(s in Section, where: s.source_id == ^source_id))

  @doc "How many sections each species has, keyed by species id; one with none is absent."
  @spec count_by_species() :: %{integer() => pos_integer()}
  def count_by_species, do: count_about(:species_id)

  @doc "How many sections each higher taxon has, as `count_by_species/0`."
  @spec count_by_taxon() :: %{integer() => pos_integer()}
  def count_by_taxon, do: count_about(:taxon_id)

  @doc "How many sections each source has, as `count_by_species/0`."
  @spec count_by_source() :: %{integer() => pos_integer()}
  def count_by_source, do: count_about(:source_id)

  defp count_about(column) do
    from(s in Section,
      where: not is_nil(field(s, ^column)),
      group_by: field(s, ^column),
      select: {field(s, ^column), count(s.id)}
    )
    |> Repo.all()
    |> Map.new()
  end

  @doc """
  The sections whose text contains every one of `words`,
  case-insensitively (LIKE with ESCAPE, so `%` and `_` match themselves),
  within `scope`, by subject and then in order, with tags preloaded. No
  words find nothing.
  """
  @spec search([String.t()], search_scope()) :: [Section.t()]
  def search([], _scope), do: []
  def search(_words, %{species: [], taxa: []}), do: []

  def search(words, scope) do
    words
    |> Enum.reduce(from(s in Section), fn word, query ->
      where(query, [s], fragment("lower(?) LIKE ? ESCAPE '\\'", s.text, ^Like.contains(word)))
    end)
    |> in_scope(scope)
    |> order_by([s], asc: s.species_id, asc: s.taxon_id, asc: s.position, asc: s.id)
    |> preload(:tags)
    |> Repo.all()
  end

  defp in_scope(query, :all), do: query

  defp in_scope(query, %{species: species, taxa: taxa}),
    do: where(query, [s], s.species_id in ^species or s.taxon_id in ^taxa)

  @doc "Every tag on a section, each once, in order: the tag input's suggestions."
  @spec list_tags() :: [String.t()]
  def list_tags do
    from(t in SectionTag, distinct: true, order_by: t.tag, select: t.tag) |> Repo.all()
  end

  @doc "How many sections there are."
  @spec count() :: non_neg_integer()
  def count, do: Repo.aggregate(Section, :count)

  @doc "How many section tags there are."
  @spec count_tags() :: non_neg_integer()
  def count_tags, do: Repo.aggregate(SectionTag, :count)

  # -- Writing --

  @doc """
  Makes an Oak Compendium section about `subject`, after its others unless
  `attrs` gives a `position`. Defaults: empty, `typed`, not agent text.
  """
  @spec create_section(Scope.t() | nil, subject(), map()) ::
          {:ok, Section.t()} | {:error, write_error()}
  def create_section(scope, subject, attrs \\ %{}) do
    with :ok <- Scope.require_editor(scope),
         {:ok, source_id} <- oak_compendium_id(),
         do: Repo.transact(fn -> insert_section(source_id, subject, attrs) end)
  end

  defp insert_section(source_id, subject, attrs) do
    attrs =
      %{"provenance" => "typed", "position" => next_position(subject)}
      |> Map.merge(Map.new(attrs, fn {k, v} -> {to_string(k), v} end))
      |> Map.merge(%{"source_id" => source_id, "species_id" => nil, "taxon_id" => nil})
      |> Map.merge(subject_attrs(subject))

    with {:ok, section} <- %Section{} |> Section.changeset(attrs) |> Repo.insert(),
         do: {:ok, Repo.preload(section, :tags)}
  end

  defp next_position(subject) do
    from(s in Section, where: ^subject_is(subject), select: max(s.position))
    |> Repo.one()
    |> case do
      nil -> 0
      max -> max + 1
    end
  end

  @doc """
  Saves a section's text as typed. `lock_version` is the version the
  editor loaded: if the section was saved since (from a second tab), it
  returns `{:error, :stale}` and changes nothing.
  """
  @spec update_text(Scope.t() | nil, integer(), String.t(), integer()) ::
          {:ok, Section.t()} | {:error, :stale | write_error()}
  def update_text(scope, section_id, text, lock_version) do
    with :ok <- Scope.require_editor(scope),
         {:ok, section} <- fetch_own(section_id) do
      %{section | lock_version: lock_version}
      |> Section.text_changeset(%{text: text})
      |> Ecto.Changeset.optimistic_lock(:lock_version)
      |> Repo.update(stale_error_field: :lock_version)
      |> stale()
    end
  end

  defp stale({:error, %Ecto.Changeset{errors: errors} = changeset}),
    do:
      if(Keyword.has_key?(errors, :lock_version), do: {:error, :stale}, else: {:error, changeset})

  defp stale(saved), do: saved

  @doc """
  Sets or clears a section's agent-text flag: Jeff clears it when he has
  reworked the text, and can set it again.
  """
  @spec set_agent_text(Scope.t() | nil, integer(), boolean()) ::
          {:ok, Section.t()} | {:error, write_error()}
  def set_agent_text(scope, section_id, agent_text) do
    with :ok <- Scope.require_editor(scope),
         {:ok, section} <- fetch_own(section_id) do
      section |> Section.changeset(%{agent_text: agent_text}) |> Repo.update()
    end
  end

  @doc """
  Moves a section up or down one place among its subject's. At either end
  it stays. The sections are renumbered in their new order wherever their
  position differs, so ties from an import sort out too.
  """
  @spec move(Scope.t() | nil, integer(), :up | :down) ::
          {:ok, Section.t()} | {:error, write_error()}
  def move(scope, section_id, direction) when direction in [:up, :down] do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> move_section(section_id, direction) end)
  end

  defp move_section(section_id, direction) do
    with {:ok, section} <- fetch_own(section_id) do
      sections = list_for(subject(section))
      index = Enum.find_index(sections, &(&1.id == section.id))
      other = if direction == :up, do: index - 1, else: index + 1

      sections
      |> swap(index, other)
      |> Enum.with_index()
      |> Enum.reject(fn {s, position} -> s.position == position end)
      |> Enum.each(fn {s, position} ->
        Repo.update_all(from(x in Section, where: x.id == ^s.id), set: [position: position])
      end)

      {:ok, get_section(section.id)}
    end
  end

  defp swap(list, index, other) when other < 0 or other >= length(list) or index == other,
    do: list

  defp swap(list, index, other) do
    list
    |> List.replace_at(index, Enum.at(list, other))
    |> List.replace_at(other, Enum.at(list, index))
  end

  @doc "Adds a tag to a section, normalized (`ChangesetHelpers.normalize_tag/2`)."
  @spec add_tag(Scope.t() | nil, integer(), String.t()) ::
          {:ok, SectionTag.t()} | {:error, write_error()}
  def add_tag(scope, section_id, tag) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> tag_section(section_id, tag) end)
  end

  defp tag_section(section_id, tag) do
    with {:ok, section} <- fetch_own(section_id),
         {:ok, tag} <-
           %SectionTag{}
           |> SectionTag.changeset(%{section_id: section.id, tag: tag})
           |> Repo.insert() do
      touch(section.id)
      {:ok, tag}
    end
  end

  @doc "Removes a tag from a section."
  @spec remove_tag(Scope.t() | nil, integer()) ::
          {:ok, SectionTag.t()} | {:error, write_error()}
  def remove_tag(scope, tag_id) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> untag_section(tag_id) end)
  end

  defp untag_section(tag_id) do
    with %SectionTag{} = tag <- Repo.get(SectionTag, tag_id) || {:error, :not_found},
         {:ok, _section} <- fetch_own(tag.section_id),
         {:ok, tag} <- Repo.delete(tag) do
      touch(tag.section_id)
      {:ok, tag}
    end
  end

  @doc """
  Deletes a section; its tags and citations go with it. Deleting is for
  mistakes: the workbench names what goes before it calls this.
  """
  @spec delete_section(Scope.t() | nil, integer()) ::
          {:ok, Section.t()} | {:error, write_error()}
  def delete_section(scope, section_id) do
    with :ok <- Scope.require_editor(scope),
         {:ok, section} <- fetch_own(section_id) do
      Repo.delete(section)
    end
  end

  @doc """
  Marks a section saved now (its `updated_at`), leaving its lock alone: a
  change to its tags or citations calls it, in the same transaction.
  """
  @spec touch(integer()) :: :ok
  def touch(section_id) do
    from(s in Section, where: s.id == ^section_id)
    |> Repo.update_all(set: [updated_at: DateTime.utc_now(:second)])

    :ok
  end

  @doc """
  Checks that a section is Oak Compendium's, which the table can't, since
  it reads the source's kind. The import applies it as its prepare hook.
  """
  @spec validate_source(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def validate_source(changeset) do
    source_id = Ecto.Changeset.get_field(changeset, :source_id)

    case oak_compendium_id() do
      {:ok, ^source_id} -> changeset
      _ -> Ecto.Changeset.add_error(changeset, :source_id, "must be Oak Compendium")
    end
  end

  @doc "Whether a section is Oak Compendium's."
  @spec oak_compendium?(Section.t()) :: boolean()
  def oak_compendium?(%Section{source_id: source_id}), do: oak_compendium_id() == {:ok, source_id}

  # The section with `id`, if it is Oak Compendium's.
  defp fetch_own(id) do
    case get_section(id) do
      nil ->
        {:error, :not_found}

      section ->
        if oak_compendium?(section), do: {:ok, section}, else: {:error, :not_oak_compendium}
    end
  end

  defp oak_compendium_id do
    case Sources.get_source_by_kind("oak_compendium") do
      %{id: id} -> {:ok, id}
      nil -> {:error, :not_oak_compendium}
    end
  end

  defp subject(%Section{species_id: nil, taxon_id: id}), do: {:taxon, id}
  defp subject(%Section{species_id: id}), do: {:species, id}

  defp subject_attrs({:species, id}), do: %{"species_id" => id}
  defp subject_attrs({:taxon, id}), do: %{"taxon_id" => id}

  defp subject_is({:species, id}), do: dynamic([s], s.species_id == ^id)
  defp subject_is({:taxon, id}), do: dynamic([s], s.taxon_id == ^id)
end
