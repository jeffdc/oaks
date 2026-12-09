defmodule Oaks.Species do
  @moduledoc """
  The Species context.

  Provides functions for querying and managing species records,
  including their relationships to sources, taxonomy, and hybrids. Links are
  keys: a species points at its lowest taxon (`taxon_id`) and, when it is a
  hybrid, at its two parents (`parent1_id`, `parent2_id`). The ranks above
  its taxon come from walking `taxa.parent_id`.

  Species are written in the workbench
  (docs/facts-expansion/workbench-editing-step1.md): each write takes the
  scope first and refuses without an editor's.
  """

  import Ecto.Query

  alias Ecto.Multi
  alias Oaks.Accounts.Scope
  alias Oaks.Claims
  alias Oaks.Images
  alias Oaks.Like
  alias Oaks.Links
  alias Oaks.Materials
  alias Oaks.Repo
  alias Oaks.Sections
  alias Oaks.Sources
  alias Oaks.Sources.{Source, SpeciesSource}
  alias Oaks.Species.Name
  alias Oaks.Species.Species
  alias Oaks.Taxonomy

  @default_limit 50
  @max_limit 500

  # -- List --

  @doc """
  Returns all species matching the given filters, ordered by scientific_name.

  No pagination — intended for the LiveView list page.

  ## Options
    * `"search"` - case-insensitive name search
    * `"subgenus"`, `"section"`, `"subsection"`, `"complex"` - include the
      species in that taxon and every taxon below it, by name
    * `"hybrid"` - filter by hybrid status
  """
  @spec list_all_species(map()) :: [Species.t()]
  def list_all_species(params \\ %{}) do
    params
    |> species_filter_query()
    |> maybe_filter_search(params["search"])
    |> order_by([s], asc: s.scientific_name)
    |> preload(names: ^names_query())
    |> Repo.all()
  end

  @doc """
  Returns a paginated list of species with optional filters.

  ## Options
    * `:limit` - max results (default 50, max 500)
    * `:offset` - skip N results (default 0)
    * `:subgenus`, `:section`, `:subsection`, `:complex` - include the species
      in that taxon and every taxon below it, by name
    * `:hybrid` - filter by hybrid status (boolean)
  """
  @spec list_species(map()) :: {[Species.t()], integer()}
  def list_species(params \\ %{}) do
    limit = clamp_limit(params["limit"])
    offset = clamp_offset(params["offset"])

    base = species_filter_query(params)
    count = Repo.aggregate(base, :count)

    results =
      base
      |> order_by([s], asc: s.scientific_name)
      |> limit(^limit)
      |> offset(^offset)
      |> preload(names: ^names_query())
      |> Repo.all()

    {results, count}
  end

  @doc "The species with `id`, or nil."
  @spec get_species(integer()) :: Species.t() | nil
  def get_species(id), do: Repo.get(Species, id)

  @doc """
  Returns a species by scientific name, or nil if not found.
  """
  @spec get_species_by_name(String.t()) :: Species.t() | nil
  def get_species_by_name(name) do
    Repo.get_by(Species, scientific_name: name)
  end

  @doc """
  Returns a species with all source data and its hybrid parents preloaded.

  Sources are ordered with preferred source first.
  """
  @spec get_species_full(String.t()) :: Species.t() | nil
  def get_species_full(name) do
    case Repo.get_by(Species, scientific_name: name) do
      nil ->
        nil

      species ->
        species
        |> Repo.preload([
          :parent1,
          :parent2,
          names: names_query(),
          species_sources:
            from(ss in SpeciesSource,
              join: s in Source,
              on: s.id == ss.source_id,
              order_by: [desc: ss.is_preferred],
              preload: [source: s]
            )
        ])
        |> put_common_names()
    end
  end

  # The names of one species, in the order the editor sees them: by
  # position, then id for rows written before positions existed.
  defp names_query do
    from(n in Name, order_by: [asc: n.position, asc: n.id])
  end

  @doc """
  Returns a species with its hybrid parents preloaded, for the edit form.
  """
  @spec get_species_with_parents(String.t()) :: Species.t() | nil
  def get_species_with_parents(name) do
    case Repo.get_by(Species, scientific_name: name) do
      nil -> nil
      species -> Repo.preload(species, [:parent1, :parent2, names: names_query()])
    end
  end

  @doc """
  Searches species by name. Case-insensitive LIKE match.
  """
  @spec search_species(String.t(), integer()) :: [Species.t()]
  def search_species(query, limit \\ @default_limit) do
    limit = clamp_limit(limit)
    search_term = Like.contains(query)

    from(s in Species,
      where: fragment("lower(?) LIKE ? ESCAPE '\\'", s.scientific_name, ^search_term),
      order_by: [asc: s.scientific_name],
      limit: ^limit,
      preload: [names: ^names_query()]
    )
    |> Repo.all()
  end

  @doc """
  Finds the species that lists the given name as a synonym.

  Synonym entries often carry authorship (e.g. `"handeliana A.Camus"`), so an
  entry matches when it equals the name exactly or when the name is followed by
  an author citation (a word starting with an uppercase letter or `(`). Entries
  that continue with a rank or further epithet (`"reticulata var. retifolia"`)
  do not match a lookup for `"reticulata"`. Exact matches win over
  author-suffixed ones; ties go to the lowest species id.
  """
  @spec find_synonym(String.t()) :: Species.t() | nil
  def find_synonym(name) do
    target = normalize_synonym_name(name)

    case String.split(target) do
      [] ->
        nil

      words ->
        words
        |> List.last()
        |> synonym_candidates()
        |> Enum.map(fn {species, synonym} -> {synonym_match_rank(synonym, target), species} end)
        |> Enum.reject(fn {rank, _species} -> is_nil(rank) end)
        |> Enum.min_by(fn {rank, _species} -> rank end, fn -> {nil, nil} end)
        |> elem(1)
    end
  end

  # Coarse SQL prefilter on one word of the name; exact matching happens in
  # Elixir. Rows come in species id order, so a tie keeps the lowest id, as
  # before.
  defp synonym_candidates(word) do
    search = Like.contains(word)

    from(n in Name,
      join: s in Species,
      on: s.id == n.species_id,
      where: n.kind == "synonym",
      where: fragment("lower(?) LIKE ? ESCAPE '\\'", n.name, ^search),
      order_by: [asc: s.id, asc: n.position, asc: n.id],
      select: {s, n.name}
    )
    |> Repo.all()
  end

  # Returns 0 for an exact match, 1 for name + author, nil for no match.
  defp synonym_match_rank(entry, target) when is_binary(entry) do
    entry = String.trim(entry)
    normalized = normalize_synonym_name(entry)

    cond do
      normalized == target -> 0
      String.starts_with?(normalized, target <> " ") and author_follows?(entry, target) -> 1
      true -> nil
    end
  end

  defp synonym_match_rank(_entry, _target), do: nil

  # Checks the original-case text after the name to see if it starts like an
  # author citation rather than a rank marker or another epithet.
  defp author_follows?(entry, target) do
    rest =
      entry
      |> String.split()
      |> strip_name_prefix()
      |> Enum.drop(length(String.split(target)))

    case rest do
      [word | _] -> Regex.match?(~r/^[(\p{Lu}]/u, word)
      [] -> false
    end
  end

  defp strip_name_prefix(["Quercus" | rest]), do: strip_name_prefix(rest)
  defp strip_name_prefix(["×" | rest]), do: rest
  defp strip_name_prefix(["×" <> word | rest]) when word != "", do: [word | rest]
  defp strip_name_prefix(words), do: words

  defp normalize_synonym_name(name) do
    name
    |> String.split()
    |> strip_name_prefix()
    |> Enum.join(" ")
    |> String.downcase()
  end

  @doc """
  Returns the total count of species.
  """
  @spec count() :: integer()
  def count do
    Repo.aggregate(Species, :count)
  end

  @doc """
  Returns the count of hybrid species.
  """
  @spec count_hybrids() :: integer()
  def count_hybrids do
    from(s in Species, where: s.is_hybrid == true)
    |> Repo.aggregate(:count)
  end

  @doc """
  Returns where a species sits under the genus, outermost first: its taxon and
  the ranks above it (subgenus, section, subsection, complex as it has them),
  then, for a variety or subspecies, the species it belongs to. Each entry is a
  map with `level`, `name` and `hybrid` (true only for a named hybrid's
  species, as in `"× kerneri montserratii"`).

  A variety is any name of more than one word that isn't a formula
  (`"acutissima kingii"`); its species is the first word, with a named
  hybrid's sign, when that species exists.
  """
  @spec placement(Species.t()) :: [%{level: String.t(), name: String.t(), hybrid: boolean()}]
  def placement(%Species{} = species) do
    taxon_ranks(species.taxon_id) ++ parent_species(species)
  end

  defp taxon_ranks(taxon_id) do
    taxon_id
    |> Taxonomy.ancestry()
    |> Enum.reject(&(&1.level == "genus"))
    |> Enum.map(&%{level: &1.level, name: &1.name, hybrid: false})
  end

  defp parent_species(%Species{scientific_name: name}) do
    with false <- String.match?(name, ~r/\S\s*×/u),
         [_, sign, first, _rest] <- Regex.run(~r/^(×\s*)?(\S+)\s+(.+)$/u, name),
         parent when not is_nil(parent) <- get_species_by_name(sign <> first) do
      [%{level: "species", name: parent.scientific_name, hybrid: parent.is_hybrid}]
    else
      _ -> []
    end
  end

  # -- Source text: the data display contract (docs/species-photos-plan.md, Phase 4) --

  @oak_compendium 3
  @oaks_of_the_world 2

  @doc """
  Returns a species' source rows in the source order: the row marked
  preferred, then Oak Compendium, then Oaks of the World, then the rest by
  the source's name (ties by id, so the order is stable). Each row needs
  its `source` preloaded, as `get_species_full/1` does.

  The species page shows its tabs in this order and opens the first with
  any text (`default_source/1`); the title's common name is the first
  nonempty one in it (`common_name/1`). "Preferred" only decides the order;
  it is never shown.
  """
  @spec ordered_sources([SpeciesSource.t()]) :: [SpeciesSource.t()]
  def ordered_sources(species_sources) do
    Enum.sort_by(species_sources, fn ss ->
      rank =
        cond do
          ss.is_preferred -> 0
          ss.source_id == @oak_compendium -> 1
          ss.source_id == @oaks_of_the_world -> 2
          true -> 3
        end

      {rank, String.downcase(ss.source.name), ss.source_id}
    end)
  end

  @doc """
  Returns the row a species page opens on: the first in `rows` (already in
  the source order) with any text, or the first row when none has any; nil
  for no rows.
  """
  @spec default_source([SpeciesSource.t()]) :: SpeciesSource.t() | nil
  def default_source(rows), do: Enum.find(rows, &has_text?/1) || List.first(rows)

  @doc """
  Whether a source row has any text: a common name or a nonempty field.
  Blank and whitespace-only values don't count.
  """
  @spec has_text?(SpeciesSource.t()) :: boolean()
  def has_text?(%SpeciesSource{} = ss) do
    common_names(ss) != [] or Enum.any?(Sources.description_fields(), &present?(Map.get(ss, &1)))
  end

  @doc """
  Returns a source row's common names, in order. The row carries them after
  `get_species_full/1` or `put_source_common_names/1` loaded them.
  """
  @spec common_names(SpeciesSource.t()) :: [String.t()]
  def common_names(%SpeciesSource{common_names: names}), do: names

  @doc """
  Returns a species' synonyms, in order.
  """
  @spec synonyms(Species.t() | integer() | [Name.t()]) :: [String.t()]
  def synonyms(%Species{} = species), do: synonyms(list_names(species))
  def synonyms(id) when is_integer(id), do: synonyms(list_names(id))

  def synonyms(names) when is_list(names) do
    for %Name{kind: "synonym", name: name} <- names, do: name
  end

  @doc """
  Returns a species' name rows, ordered by position. Uses the preloaded
  association when the species has one, and queries otherwise.
  """
  @spec list_names(Species.t() | integer()) :: [Name.t()]
  def list_names(%Species{id: nil}), do: []

  def list_names(%Species{names: %Ecto.Association.NotLoaded{}} = species),
    do: list_names(species.id)

  def list_names(%Species{names: names}), do: names

  def list_names(id) when is_integer(id) do
    from(n in names_for(id), order_by: [asc: n.position, asc: n.id])
    |> Repo.all()
  end

  @doc """
  Returns one species source row's common name rows, in order.
  """
  @spec source_common_names(integer(), integer()) :: [Name.t()]
  def source_common_names(species_id, source_id) do
    from(n in names_for(species_id),
      where: n.kind == "common_name" and n.source_id == ^source_id,
      order_by: [asc: n.position, asc: n.id]
    )
    |> Repo.all()
  end

  @doc """
  Returns the text the species form shows for its synonyms: a JSON array,
  or nil for none.
  """
  @spec synonyms_text(Species.t() | integer()) :: String.t() | nil
  def synonyms_text(species), do: species |> synonyms() |> Name.format_text()

  @doc """
  Returns the text the source form shows for its common names.
  """
  @spec common_names_text(SpeciesSource.t()) :: String.t() | nil
  def common_names_text(species_source),
    do: species_source |> common_names() |> Name.format_text()

  @doc """
  Groups name rows into each source's common names, in order.
  """
  @spec common_names_by_source([Name.t()]) :: %{integer() => [String.t()]}
  def common_names_by_source(names) do
    names
    |> Enum.filter(&(&1.kind == "common_name"))
    |> Enum.group_by(& &1.source_id, & &1.name)
  end

  @doc """
  Fills each of a species' source rows with its common names from the
  species' name rows.
  """
  @spec put_common_names(Species.t()) :: Species.t()
  def put_common_names(%Species{species_sources: species_sources} = species)
      when is_list(species_sources) do
    by_source = species |> list_names() |> common_names_by_source()

    species_sources =
      Enum.map(species_sources, fn ss ->
        %{ss | common_names: Map.get(by_source, ss.source_id, [])}
      end)

    %{species | species_sources: species_sources}
  end

  def put_common_names(%Species{} = species), do: species

  @doc """
  Fills one source row's common names from a species' name rows, for the
  source form.
  """
  @spec put_source_common_names(SpeciesSource.t()) :: SpeciesSource.t()
  def put_source_common_names(%SpeciesSource{species_id: species_id, source_id: source_id} = ss) do
    names =
      species_id
      |> source_common_names(source_id)
      |> Enum.map(& &1.name)

    %{ss | common_names: names, local_names: Name.format_text(names)}
  end

  defp names_for(species_id), do: from(n in Name, where: n.species_id == ^species_id)

  @doc """
  Returns the common name for a species' title, with the row that supplies
  it: the first name of the first row in `rows` (already in the source
  order) that has one; nil when none does.
  """
  @spec common_name([SpeciesSource.t()]) :: {String.t(), SpeciesSource.t()} | nil
  def common_name(rows) do
    Enum.find_value(rows, fn ss ->
      case common_names(ss) do
        [name | _] -> {name, ss}
        [] -> nil
      end
    end)
  end

  @doc """
  Whether the Oak Compendium covers a species: its Oak Compendium row has
  any text. A taxon it doesn't cover gets the not-covered notice.
  """
  @spec covered?([SpeciesSource.t()]) :: boolean()
  def covered?(species_sources) do
    Enum.any?(species_sources, &(&1.source_id == @oak_compendium and has_text?(&1)))
  end

  defp present?(value) when is_binary(value), do: String.trim(value) != ""
  defp present?(_value), do: false

  @doc """
  Returns a species' hybrids, each with its other parent: maps with
  `name` and `other` (the hybrid's parent that isn't this species, without
  its genus or sign; nil when it isn't recorded), ordered by name.
  """
  @spec hybrids_with_other_parent(Species.t()) :: [%{name: String.t(), other: String.t() | nil}]
  def hybrids_with_other_parent(%Species{} = species) do
    species
    |> references_to()
    |> Repo.preload([:parent1, :parent2])
    |> Enum.map(fn hybrid ->
      other =
        cond do
          hybrid.parent1_id == species.id -> hybrid.parent2
          hybrid.parent2_id == species.id -> hybrid.parent1
          true -> nil
        end

      %{name: hybrid.scientific_name, other: other && bare_name(other.scientific_name)}
    end)
  end

  @doc """
  A name without its genus or leading hybrid sign, as a word in a query
  names it.

      iex> Oaks.Species.bare_name("× bebbiana")
      "bebbiana"

      iex> Oaks.Species.bare_name("Quercus alba")
      "alba"
  """
  @spec bare_name(String.t() | nil) :: String.t()
  def bare_name(name) do
    (name || "")
    |> String.replace(~r/^Quercus\s+/, "")
    |> String.replace(~r/^×\s*/, "")
    |> String.trim()
  end

  @doc """
  Returns the taxa beside a species in its group, for the siblings menu of
  the taxonomy band: `%{level: level, name: name, names: names}`, where the
  group is the last entry of `placement/1` and `names` are, for a rank
  (subgenus to complex), the species placed at it (not hybrids, varieties
  or subspecies) and, for a variety's species, that species' varieties and
  subspecies; sorted by name. The species itself is among them unless it
  is a hybrid. Nil when it has no group, or nothing else is in it.
  """
  @spec siblings(Species.t()) ::
          %{level: String.t(), name: String.t(), names: [String.t()]} | nil
  def siblings(%Species{} = species) do
    case List.last(placement(species)) do
      nil ->
        nil

      %{level: "species", name: name} ->
        species_group(species, "species", name, sibling_names("species", name))

      %{level: level, name: name} ->
        case Taxonomy.get_taxon(level, name) do
          nil -> nil
          taxon -> species_group(species, level, name, names_at(taxon))
        end
    end
  end

  defp species_group(species, level, name, names) do
    if Enum.any?(names, &(&1 != species.scientific_name)),
      do: %{level: level, name: name, names: names},
      else: nil
  end

  # The species in the taxon's subtree: as the stored rank name did, this
  # includes the species in its child taxa, so a section lists everything in
  # the section.
  defp names_at(taxon) do
    ids = Taxonomy.subtree_ids(taxon)

    from(s in Species,
      where: s.taxon_id in ^ids,
      where: s.is_hybrid == false and not like(s.scientific_name, "% %"),
      order_by: s.scientific_name,
      select: s.scientific_name
    )
    |> Repo.all()
  end

  defp sibling_names("species", name) do
    pattern = Like.escape(name) <> " %"

    from(s in Species,
      where: fragment("? LIKE ? ESCAPE '\\'", s.scientific_name, ^pattern),
      where: s.is_hybrid == false and not like(s.scientific_name, "%×%"),
      order_by: s.scientific_name,
      select: s.scientific_name
    )
    |> Repo.all()
  end

  # -- Write operations --

  @doc """
  Returns a changeset for tracking species changes.

  The parent fields are names as typed in the form; this resolves them to
  `parent1_id` and `parent2_id`, adding a field error for a name that
  matches no species.
  """
  @spec change_species(Species.t(), map()) :: Ecto.Changeset.t()
  def change_species(%Species{} = species, attrs \\ %{}) do
    attrs = Map.new(attrs)
    species = put_synonym_text(species)

    species
    |> Species.changeset(attrs)
    |> Name.cast_text(:synonyms, attrs)
    |> put_parent_name_defaults(species, attrs)
    |> resolve_parent_names(attrs)
    |> Species.validate_parents({:parent1_name, :parent2_name})
  end

  # The edit form shows the species' synonyms as text, as it did when the
  # column held it.
  defp put_synonym_text(%Species{id: nil} = species), do: %{species | synonyms: nil}
  defp put_synonym_text(%Species{} = species), do: %{species | synonyms: synonyms_text(species)}

  @doc """
  Creates a species and its synonyms.

  Returns `{:ok, species}` on success, `{:error, changeset}` on failure.
  """
  @spec create_species(Scope.t() | nil, map()) ::
          {:ok, Species.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def create_species(scope, attrs) do
    with :ok <- Scope.require_editor(scope) do
      changeset = change_species(%Species{}, attrs)
      names = Name.changed_list(changeset, :synonyms) || []

      Multi.new()
      |> Multi.insert(:species, changeset)
      |> Multi.run(:names, fn _repo, %{species: species} ->
        replace_synonyms(scope, species, names)
      end)
      |> commit_species()
    end
  end

  @doc """
  Updates a species and, when the form changed them or the name changed,
  its synonyms.

  A rename changes only this row and adds the old name as a synonym (once,
  matched by `Name.key/1`) so existing links still resolve. The parents'
  keys are untouched.

  A hybrid's claims may hold values relative to its parents
  (`Claims.relative_values/1`): a parent such a value names can't be
  changed or cleared, nor the species stop being a hybrid while it has
  any; the changeset names them.

  Returns `{:ok, species}` on success, `{:error, changeset}` on failure.
  """
  @spec update_species(Scope.t() | nil, Species.t(), map()) ::
          {:ok, Species.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def update_species(scope, %Species{} = species, attrs) do
    with :ok <- Scope.require_editor(scope) do
      species
      |> change_species(attrs)
      |> keep_relative_parents(species)
      |> save_species(scope, species)
    end
  end

  defp save_species(changeset, scope, species) do
    changed_names = Name.changed_list(changeset, :synonyms)
    renamed? = renamed?(changeset, species)

    cond do
      not changeset.valid? ->
        Repo.update(changeset)

      is_nil(changed_names) and not renamed? ->
        Repo.update(changeset)

      true ->
        names = changed_names || synonyms(species)
        names = if renamed?, do: add_old_name(names, species.scientific_name), else: names

        Multi.new()
        |> Multi.update(:species, changeset)
        |> Multi.run(:names, fn _repo, %{species: updated} ->
          replace_synonyms(scope, updated, names)
        end)
        |> commit_species()
    end
  end

  # The parents a hybrid's relative values name stay its parents.
  defp keep_relative_parents(changeset, species) do
    old = Enum.reject([species.parent1_id, species.parent2_id], &is_nil/1)
    hybrid? = Ecto.Changeset.get_field(changeset, :is_hybrid)

    new =
      if hybrid?,
        do: [
          Ecto.Changeset.get_field(changeset, :parent1_id),
          Ecto.Changeset.get_field(changeset, :parent2_id)
        ],
        else: []

    lost = old -- new

    cond do
      lost == [] and (hybrid? or not species.is_hybrid) ->
        changeset

      not hybrid? ->
        refuse_unhybrid(changeset, Claims.relative_values(species.id))

      true ->
        values = Claims.relative_values(species.id)
        Enum.reduce(lost, changeset, &refuse_lost_parent(&2, species, &1, values))
    end
  end

  defp refuse_unhybrid(changeset, []), do: changeset

  defp refuse_unhybrid(changeset, values) do
    labels = values |> Enum.map(&elem(&1, 1)) |> Enum.uniq()

    Ecto.Changeset.add_error(
      changeset,
      :is_hybrid,
      "#{relative_count(labels)} relative to its parents (#{Enum.join(labels, ", ")}): change them first"
    )
  end

  defp refuse_lost_parent(changeset, species, parent_id, values) do
    case for({^parent_id, label} <- values, do: label) do
      [] ->
        changeset

      labels ->
        field = if parent_id == species.parent1_id, do: :parent1_name, else: :parent2_name
        name = parent_id |> get_species() |> Map.get(:scientific_name)

        Ecto.Changeset.add_error(
          changeset,
          field,
          "#{relative_count(labels)} relative to #{name} (#{Enum.join(labels, ", ")}): change them first"
        )
    end
  end

  defp relative_count([_]), do: "1 of its claims' values is"
  defp relative_count(labels), do: "#{length(labels)} of its claims' values are"

  defp renamed?(changeset, species) do
    case Ecto.Changeset.fetch_change(changeset, :scientific_name) do
      {:ok, new_name} -> Name.key(new_name) != Name.key(species.scientific_name)
      :error -> false
    end
  end

  defp add_old_name(names, old_name) do
    if Enum.any?(names, &(Name.key(&1) == Name.key(old_name))),
      do: names,
      else: names ++ [old_name]
  end

  defp commit_species(multi) do
    case Repo.transaction(multi) do
      {:ok, %{species: species}} ->
        {:ok, Repo.preload(species, [names: names_query()], force: true)}

      {:error, :species, changeset, _} ->
        {:error, changeset}

      {:error, :names, changeset, _} ->
        {:error, changeset}
    end
  end

  @doc """
  Replaces a species' synonyms with `names`, in the given order.
  """
  @spec replace_synonyms(Scope.t() | nil, Species.t(), [String.t()]) ::
          {:ok, [Name.t()]} | {:error, :unauthorized | Ecto.Changeset.t()}
  def replace_synonyms(scope, %Species{} = species, names) do
    with :ok <- Scope.require_editor(scope),
         do: replace_names(species.id, "synonym", nil, names)
  end

  @doc """
  Replaces one source's common names on a species with `names`, in order.
  """
  @spec replace_source_common_names(Scope.t() | nil, integer(), integer(), [String.t()]) ::
          {:ok, [Name.t()]} | {:error, :unauthorized | Ecto.Changeset.t()}
  def replace_source_common_names(scope, species_id, source_id, names) do
    with :ok <- Scope.require_editor(scope),
         do: replace_names(species_id, "common_name", source_id, names)
  end

  defp replace_names(species_id, kind, source_id, names) do
    Repo.transaction(fn ->
      query = from(n in Name, where: n.species_id == ^species_id and n.kind == ^kind)

      query =
        if is_nil(source_id),
          do: where(query, [n], is_nil(n.source_id)),
          else: where(query, [n], n.source_id == ^source_id)

      Repo.delete_all(query)

      case insert_names(species_id, kind, source_id, names) do
        {:ok, rows} -> rows
        {:error, changeset} -> Repo.rollback(changeset)
      end
    end)
  end

  defp insert_names(species_id, kind, source_id, names) do
    names
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {name, position}, {:ok, rows} ->
      attrs = %{
        species_id: species_id,
        kind: kind,
        name: name,
        source_id: source_id,
        position: position
      }

      case Repo.insert(Name.changeset(%Name{}, attrs)) do
        {:ok, row} -> {:cont, {:ok, [row | rows]}}
        {:error, changeset} -> {:halt, {:error, changeset}}
      end
    end)
    |> case do
      {:ok, rows} -> {:ok, Enum.reverse(rows)}
      {:error, changeset} -> {:error, changeset}
    end
  end

  @doc "Every species' scientific name, in order: the parent inputs' suggestions."
  @spec scientific_names() :: [String.t()]
  def scientific_names,
    do: from(s in Species, order_by: s.scientific_name, select: s.scientific_name) |> Repo.all()

  @doc """
  Returns the hybrids that name this species as a parent, ordered by name.
  """
  @spec references_to(Species.t()) :: [Species.t()]
  def references_to(%Species{} = species) do
    from(h in Species,
      where: h.parent1_id == ^species.id or h.parent2_id == ^species.id,
      order_by: [asc: h.scientific_name]
    )
    |> Repo.all()
  end

  @doc """
  Returns the changeset for deleting a species: a species a hybrid names as
  a parent, that Jeff's material is linked to, or that claims or sections
  are about, can't be deleted, and the changeset says so instead of the
  database raising. Deleting is for mistakes; material, claims and
  sections are never lost to it.
  """
  @spec delete_changeset(Species.t()) :: Ecto.Changeset.t()
  def delete_changeset(%Species{} = species) do
    species
    |> Ecto.Changeset.change()
    |> refuse_parent(references_to(species))
    |> refuse_material(Materials.linked?({:species, species.id}))
    |> refuse_claims(Claims.about_species?(species.id))
    |> refuse_sections(Sections.about?({:species, species.id}))
  end

  defp refuse_parent(changeset, []), do: changeset

  defp refuse_parent(changeset, hybrids) do
    names = Enum.map_join(hybrids, ", ", & &1.scientific_name)
    Ecto.Changeset.add_error(changeset, :base, "is a parent of #{names}")
  end

  defp refuse_material(changeset, false), do: changeset

  defp refuse_material(changeset, true),
    do: Ecto.Changeset.add_error(changeset, :base, "has material linked to it in the workbench")

  defp refuse_claims(changeset, false), do: changeset

  defp refuse_claims(changeset, true),
    do: Ecto.Changeset.add_error(changeset, :base, "has sources' claims about it")

  defp refuse_sections(changeset, false), do: changeset

  defp refuse_sections(changeset, true),
    do: Ecto.Changeset.add_error(changeset, :base, "has Oak Compendium sections about it")

  @doc """
  Deletes a species.

  Species_sources records are deleted via ON DELETE CASCADE in the database.
  Its photos are removed by `Oaks.Images.delete_species_images/2` in the same
  transaction, which records their files for cleanup after it commits.
  A species a hybrid names as a parent, with material linked to it, or
  with claims or sections about it, is refused (see `delete_changeset/1`).

  Returns `{:ok, species}` on success, `{:error, changeset}` on failure.
  """
  @spec delete_species(Scope.t() | nil, Species.t()) ::
          {:ok, Species.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def delete_species(scope, %Species{} = species) do
    with :ok <- Scope.require_editor(scope),
         do: delete_unused_species(species)
  end

  defp delete_unused_species(species) do
    changeset = delete_changeset(species)

    if changeset.valid? do
      Multi.new()
      |> Images.delete_species_images(species)
      |> Multi.delete(:species, species)
      |> Repo.transaction()
      |> case do
        {:ok, %{species: deleted}} -> {:ok, deleted}
        {:error, _step, %Ecto.Changeset{} = changeset, _} -> {:error, changeset}
      end
    else
      {:error, changeset}
    end
  end

  # -- Serialization helpers --

  @doc """
  Converts a species struct to an API response map.
  """
  @spec to_map(Species.t()) :: map()
  def to_map(species) do
    %{
      id: species.id,
      scientific_name: species.scientific_name,
      author: species.author,
      is_hybrid: species.is_hybrid,
      conservation_status: species.conservation_status,
      taxon_id: species.taxon_id,
      parent1_id: species.parent1_id,
      parent2_id: species.parent2_id,
      synonyms: synonyms(species),
      external_links: Enum.map(species.external_links, &Links.to_map/1)
    }
  end

  @doc """
  Converts a species with preloaded sources to a full API response map.
  """
  @spec to_full_map(Species.t()) :: map()
  def to_full_map(species) do
    base = to_map(species)
    common_names = species |> list_names() |> common_names_by_source()

    sources =
      Enum.map(species.species_sources, fn ss ->
        %{
          source_id: ss.source.id,
          source_name: ss.source.name,
          source_url: ss.source.url,
          is_preferred: ss.is_preferred,
          local_names: Map.get(common_names, ss.source_id, []),
          range: ss.range,
          growth_habit: ss.growth_habit,
          leaves: ss.leaves,
          flowers: ss.flowers,
          fruits: ss.fruits,
          bark: ss.bark,
          twigs: ss.twigs,
          buds: ss.buds,
          hardiness_habitat: ss.hardiness_habitat,
          miscellaneous: ss.miscellaneous,
          url: ss.url
        }
      end)

    Map.put(base, :sources, sources)
  end

  # -- Private --

  defp species_filter_query(params) do
    Species
    |> maybe_filter_taxon("subgenus", params["subgenus"])
    |> maybe_filter_taxon("section", params["section"])
    |> maybe_filter_taxon("subsection", params["subsection"])
    |> maybe_filter_taxon("complex", params["complex"])
    |> maybe_filter_hybrid(params["hybrid"])
  end

  defp maybe_filter_taxon(query, _level, ""), do: query
  defp maybe_filter_taxon(query, _level, nil), do: query

  defp maybe_filter_taxon(query, level, name) when is_binary(name) do
    case Taxonomy.get_taxon(level, name) do
      nil ->
        where(query, [s], false)

      taxon ->
        ids = Taxonomy.subtree_ids(taxon)
        where(query, [s], s.taxon_id in ^ids)
    end
  end

  defp maybe_filter_taxon(query, _level, _name), do: query

  defp maybe_filter_search(query, ""), do: query

  defp maybe_filter_search(query, search) when is_binary(search) do
    search_term = Like.contains(search)
    where(query, [s], fragment("lower(?) LIKE ? ESCAPE '\\'", s.scientific_name, ^search_term))
  end

  defp maybe_filter_search(query, _search), do: query

  defp maybe_filter_hybrid(query, nil), do: query
  defp maybe_filter_hybrid(query, ""), do: query

  defp maybe_filter_hybrid(query, value) when is_binary(value) do
    case value do
      v when v in ["true", "1"] -> where(query, [s], s.is_hybrid == true)
      v when v in ["false", "0"] -> where(query, [s], s.is_hybrid == false)
      _ -> query
    end
  end

  defp maybe_filter_hybrid(query, _value), do: query

  # On the edit form the parents' names show even when the form didn't send
  # them; the keys themselves are already loaded.
  defp put_parent_name_defaults(changeset, species, attrs) do
    Enum.reduce([:parent1, :parent2], changeset, fn field, changeset ->
      name_field = :"#{field}_name"

      with false <- Map.has_key?(attrs, name_field),
           nil <- Ecto.Changeset.get_field(changeset, name_field),
           %Species{scientific_name: name} <- Map.get(species, field) do
        Ecto.Changeset.put_change(changeset, name_field, name)
      else
        _ -> changeset
      end
    end)
  end

  # Resolves the typed parent names to keys, matching as Name.key/1
  # does (case, spacing and the hybrid sign). A name that matches nothing is
  # a field error, not a silent blank; a blank name clears the key. The names
  # come from the submitted attributes, since Ecto drops an empty string
  # before the changeset sees it.
  defp resolve_parent_names(changeset, attrs) do
    pairs =
      for field <- [:parent1, :parent2],
          name = attr(attrs, :"#{field}_name"),
          is_binary(name),
          do: {field, String.trim(name)}

    if pairs == [] do
      changeset
    else
      by_key =
        Species
        |> select([s], {s.id, s.scientific_name})
        |> Repo.all()
        |> Map.new(fn {id, name} -> {Name.key(name), id} end)

      Enum.reduce(pairs, changeset, fn {field, name}, changeset ->
        resolve_parent_name(changeset, by_key, field, name)
      end)
    end
  end

  defp resolve_parent_name(changeset, by_key, field, name) do
    cond do
      name == "" ->
        Ecto.Changeset.put_change(changeset, :"#{field}_id", nil)

      id = Map.get(by_key, Name.key(name)) ->
        Ecto.Changeset.put_change(changeset, :"#{field}_id", id)

      true ->
        Ecto.Changeset.add_error(changeset, :"#{field}_name", "does not match any species")
    end
  end

  defp attr(attrs, key) do
    Map.get(attrs, key, Map.get(attrs, Atom.to_string(key)))
  end

  @doc """
  Parses a requested page size, defaulting to #{@default_limit} and capping at #{@max_limit}.
  """
  @spec clamp_limit(term()) :: pos_integer()
  def clamp_limit(val) do
    case parse_int(val) do
      nil -> @default_limit
      n when n < 1 -> @default_limit
      n when n > @max_limit -> @max_limit
      n -> n
    end
  end

  @doc """
  Parses a requested offset, defaulting to 0 and never negative.
  """
  @spec clamp_offset(term()) :: non_neg_integer()
  def clamp_offset(val), do: max(parse_int(val) || 0, 0)

  defp parse_int(nil), do: nil
  defp parse_int(val) when is_integer(val), do: val

  defp parse_int(val) when is_binary(val) do
    case Integer.parse(val) do
      {n, ""} -> n
      _ -> nil
    end
  end

  defp parse_int(_val), do: nil
end
