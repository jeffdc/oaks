defmodule Oaks.Sections do
  @moduledoc """
  Oak Compendium's prose: sections about a species or higher taxon,
  Markdown, each of a fixed kind (`Oaks.Sections.Kinds`), which labels it
  and orders it, one per kind. It owns `sections`
  (docs/facts-expansion/workbench-v1-step2.md, sections 0 and 1;
  docs/facts-expansion/section-kinds-plan.md).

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
  alias Oaks.Sections.{Kinds, Section}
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

  @doc "A species' or taxon's sections in order: their kinds' order (`Kinds.order/1`)."
  @spec list_for(subject()) :: [Section.t()]
  def list_for(subject) do
    from(s in Section, where: ^subject_is(subject))
    |> Repo.all()
    |> Enum.sort_by(&{Kinds.order(&1.kind), &1.id})
  end

  @doc "The section with `id`, or nil."
  @spec get_section(integer() | nil) :: Section.t() | nil
  def get_section(nil), do: nil
  def get_section(id), do: Repo.get(Section, id)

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
  within `scope`, by subject and then in order. No words find nothing.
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
    |> Repo.all()
    |> Enum.sort_by(&{&1.species_id, &1.taxon_id, Kinds.order(&1.kind), &1.id})
  end

  defp in_scope(query, :all), do: query

  defp in_scope(query, %{species: species, taxa: taxa}),
    do: where(query, [s], s.species_id in ^species or s.taxon_id in ^taxa)

  @doc "How many sections there are."
  @spec count() :: non_neg_integer()
  def count, do: Repo.aggregate(Section, :count)

  # -- Writing --

  @doc """
  Makes an Oak Compendium section about `subject` of the `kind` in `attrs`,
  which is required: one of the subject's kinds that it doesn't have yet.
  Defaults: empty, `typed`, not agent text.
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
      %{"provenance" => "typed"}
      |> Map.merge(Map.new(attrs, fn {k, v} -> {to_string(k), v} end))
      |> Map.merge(%{"source_id" => source_id, "species_id" => nil, "taxon_id" => nil})
      |> Map.merge(subject_attrs(subject))

    %Section{} |> Section.changeset(attrs) |> Repo.insert()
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
         {:ok, section} <- fetch_own(section_id),
         do: save_text(%{section | lock_version: lock_version}, text)
  end

  @doc """
  Adds `text` to the end of a section's, after a blank line (in place of
  an empty text). It saves under the same lock as `update_text/4`, so a tab
  that loaded the section before is refused its next save rather than
  overwriting what was added.
  """
  @spec append_text(Scope.t() | nil, integer(), String.t()) ::
          {:ok, Section.t()} | {:error, :stale | write_error()}
  def append_text(scope, section_id, text) do
    with :ok <- Scope.require_editor(scope),
         {:ok, section} <- fetch_own(section_id),
         do: save_text(section, appended(section.text, text))
  end

  defp appended(text, more) do
    if String.trim(text) == "",
      do: more,
      else: String.trim_trailing(text) <> "\n\n" <> more
  end

  defp save_text(section, text) do
    section
    |> Section.text_changeset(%{text: text})
    |> Ecto.Changeset.optimistic_lock(:lock_version)
    |> Repo.update(stale_error_field: :lock_version)
    |> stale()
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
  Deletes a section; its citations go with it. Deleting is for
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
  change to its citations calls it, in the same transaction.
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

  defp subject_attrs({:species, id}), do: %{"species_id" => id}
  defp subject_attrs({:taxon, id}), do: %{"taxon_id" => id}

  defp subject_is({:species, id}), do: dynamic([s], s.species_id == ^id)
  defp subject_is({:taxon, id}), do: dynamic([s], s.taxon_id == ^id)
end
