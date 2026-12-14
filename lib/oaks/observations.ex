defmodule Oaks.Observations do
  @moduledoc """
  Jeff's iNaturalist observations, his research evidence in the workbench:
  each stored once under its iNat number, placed at the taxon it is of,
  tied to the traits it shows and the taxa it looks like, tagged, and set
  aside when it isn't useful. It owns `observations`,
  `observation_traits`, `observation_lookalikes` and `observation_tags`.

  Only the workbench shows observations for now, but they aren't held
  private as material is: some of this data will likely become public.
  Jeff's comments on an observation are material (`Oaks.Materials`),
  joined by `inat_observation_id`.

  Observations arrive from iNat by import; `create_observation/1` serves
  the fixtures. Jeff's writes take his scope first and refuse without an
  editor's.
  """

  import Ecto.Query

  alias Oaks.Accounts.Scope
  alias Oaks.Observations.{Lookalike, Observation, Tag, Trait}
  alias Oaks.Repo

  @typedoc "A species or a higher taxon by id: what an observation is of or looks like."
  @type subject :: {:species, integer()} | {:taxon, integer()}

  @typedoc "A character or a part by id: what an observation shows."
  @type trait :: {:character, integer()} | {:part, integer()}

  @typedoc """
  What a tag is on: the whole observation, or one trait or part it shows.
  """
  @type tag_on :: :observation | trait()

  @preload [:traits, :lookalikes, :tags]

  # -- Reading --

  @doc "The observation with `id`, with its traits, look-alikes and tags, or nil."
  @spec get_observation(integer() | nil) :: Observation.t() | nil
  def get_observation(nil), do: nil
  def get_observation(id), do: Observation |> Repo.get(id) |> Repo.preload(@preload)

  @doc """
  The observation stored under iNat number `inat_id`, with its traits,
  look-alikes and tags, or nil: how pasting one already stored opens it.
  """
  @spec get_by_inat_id(integer()) :: Observation.t() | nil
  def get_by_inat_id(inat_id),
    do: Observation |> Repo.get_by(inat_id: inat_id) |> Repo.preload(@preload)

  @doc """
  The observations stored under these iNat numbers, keyed by it, with
  their traits, look-alikes and tags: what a load checks its fetch
  against. A number not stored is absent.
  """
  @spec get_by_inat_ids([integer()]) :: %{integer() => Observation.t()}
  def get_by_inat_ids([]), do: %{}

  def get_by_inat_ids(inat_ids) do
    from(o in Observation, where: o.inat_id in ^inat_ids, preload: ^@preload)
    |> Repo.all()
    |> Map.new(&{&1.inat_id, &1})
  end

  @doc """
  The observations placed at a species, newest observed first, undated
  last, with their traits, look-alikes and tags.
  """
  @spec list_for_species(integer()) :: [Observation.t()]
  def list_for_species(species_id),
    do: list_placed(dynamic([o], o.species_id == ^species_id))

  @doc "The observations placed at a higher taxon, as `list_for_species/1`."
  @spec list_for_taxon(integer()) :: [Observation.t()]
  def list_for_taxon(taxon_id), do: list_placed(dynamic([o], o.taxon_id == ^taxon_id))

  defp list_placed(placed) do
    from(o in Observation,
      where: ^placed,
      order_by: [desc_nulls_last: o.observed_on, desc: o.inat_id],
      preload: ^@preload
    )
    |> Repo.all()
  end

  @doc """
  Which of these iNat numbers are stored as set-aside observations: the
  comments on them are hidden with them wherever material is listed.
  """
  @spec set_aside_among([integer()]) :: [integer()]
  def set_aside_among([]), do: []

  def set_aside_among(inat_ids) do
    from(o in Observation, where: o.inat_id in ^inat_ids and o.set_aside, select: o.inat_id)
    |> Repo.all()
  end

  @doc """
  Every tag in use on any observation, once each, in alphabetical order:
  the suggestions for a new one.
  """
  @spec list_tags() :: [String.t()]
  def list_tags,
    do: from(t in Tag, distinct: true, order_by: t.tag, select: t.tag) |> Repo.all()

  @doc """
  Whether any observation is placed at a species or taxon or looks like
  it. Deleting one is refused while any is (`Oaks.Species.delete_changeset/1`,
  `Oaks.Taxonomy.taxon_usage/1`): the keys are RESTRICT, so Jeff's
  placements are never lost to a delete.
  """
  @spec linked?(subject()) :: boolean()
  def linked?({kind, id}) do
    column = subject_column(kind)

    Repo.exists?(from(o in Observation, where: field(o, ^column) == ^id)) or
      Repo.exists?(from(l in Lookalike, where: field(l, ^column) == ^id))
  end

  @doc """
  How many observations show a part or a character, or carry a tag on it.
  Deleting one is refused while any do (`Oaks.Vocabulary.part_usage/1`,
  `Oaks.Vocabulary.character_usage/1`).
  """
  @spec count_using(trait()) :: non_neg_integer()
  def count_using({kind, id}) do
    column = trait_column(kind)
    shown = from(t in Trait, where: field(t, ^column) == ^id, select: t.observation_id)
    tagged = from(t in Tag, where: field(t, ^column) == ^id, select: t.observation_id)

    from(o in Observation, where: o.id in subquery(shown) or o.id in subquery(tagged))
    |> Repo.aggregate(:count)
  end

  @doc "How many observations there are."
  @spec count() :: non_neg_integer()
  def count, do: Repo.aggregate(Observation, :count)

  # -- Creating --

  @doc """
  Creates an observation. Loads from iNat create theirs by import; this
  serves the fixtures.
  """
  @spec create_observation(map()) :: {:ok, Observation.t()} | {:error, Ecto.Changeset.t()}
  def create_observation(attrs),
    do: %Observation{} |> Observation.changeset(attrs) |> Repo.insert()

  # -- Jeff's writes --

  @doc """
  Places an observation at the taxon it is of, a species or a higher
  taxon, or, given nil, clears its place. A taxon among its look-alikes is
  refused (`validate_place/1`).
  """
  @spec place(Scope.t() | nil, integer(), subject() | nil) ::
          {:ok, Observation.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def place(scope, observation_id, subject) do
    attrs =
      case subject do
        nil -> %{species_id: nil, taxon_id: nil}
        {:species, id} -> %{species_id: id, taxon_id: nil}
        {:taxon, id} -> %{species_id: nil, taxon_id: id}
      end

    update_observation(scope, observation_id, attrs)
  end

  @doc "Sets an observation aside (`true`), or back (`false`)."
  @spec set_aside(Scope.t() | nil, integer(), boolean()) ::
          {:ok, Observation.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def set_aside(scope, observation_id, aside?) when is_boolean(aside?),
    do: update_observation(scope, observation_id, %{set_aside: aside?})

  defp update_observation(scope, observation_id, attrs) do
    with :ok <- Scope.require_editor(scope),
         %Observation{} = observation <- get(Observation, observation_id),
         do: observation |> Observation.changeset(attrs) |> validate_place() |> Repo.update()
  end

  @doc "Records that an observation shows a character or a part."
  @spec add_trait(Scope.t() | nil, integer(), trait()) ::
          {:ok, Trait.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def add_trait(scope, observation_id, {kind, id}) do
    add(scope, observation_id, fn observation ->
      %Trait{}
      |> Trait.changeset(%{:observation_id => observation.id, trait_column(kind) => id})
      |> Repo.insert()
    end)
  end

  @doc "Removes a trait from its observation."
  @spec remove_trait(Scope.t() | nil, integer()) ::
          {:ok, Trait.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def remove_trait(scope, trait_id), do: remove(scope, Trait, trait_id)

  @doc """
  Records that an observation looks like a species or a higher taxon,
  other than its own (`validate_lookalike/1`).
  """
  @spec add_lookalike(Scope.t() | nil, integer(), subject()) ::
          {:ok, Lookalike.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def add_lookalike(scope, observation_id, {kind, id}) do
    add(scope, observation_id, fn observation ->
      %Lookalike{}
      |> Lookalike.changeset(%{:observation_id => observation.id, subject_column(kind) => id})
      |> validate_lookalike()
      |> Repo.insert()
    end)
  end

  @doc "Removes a look-alike from its observation."
  @spec remove_lookalike(Scope.t() | nil, integer()) ::
          {:ok, Lookalike.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def remove_lookalike(scope, lookalike_id), do: remove(scope, Lookalike, lookalike_id)

  @doc """
  Tags an observation, on the whole of it or on any one character or part
  (`on`), normalized as claim value tags are
  (`Oaks.ChangesetHelpers.normalize_tag/2`).
  """
  @spec add_tag(Scope.t() | nil, integer(), String.t(), tag_on()) ::
          {:ok, Tag.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def add_tag(scope, observation_id, tag, on \\ :observation) do
    scoped =
      case on do
        :observation -> %{}
        {kind, id} -> %{trait_column(kind) => id}
      end

    add(scope, observation_id, fn observation ->
      %Tag{}
      |> Tag.changeset(Map.merge(%{observation_id: observation.id, tag: tag}, scoped))
      |> Repo.insert()
    end)
  end

  @doc "Removes a tag from its observation."
  @spec remove_tag(Scope.t() | nil, integer()) ::
          {:ok, Tag.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def remove_tag(scope, tag_id), do: remove(scope, Tag, tag_id)

  @doc """
  Checks that a change to where an observation is placed doesn't put it
  at one of its own look-alikes: a CHECK can't read another row. The
  import applies it as its prepare hook.
  """
  @spec validate_place(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def validate_place(changeset) do
    observation_id = Ecto.Changeset.get_field(changeset, :id)
    column = Enum.find([:species_id, :taxon_id], &Ecto.Changeset.get_change(changeset, &1))

    placed_at = column && Ecto.Changeset.get_change(changeset, column)

    if (changeset.valid? and observation_id) && placed_at &&
         lookalike?(observation_id, column, placed_at) do
      Ecto.Changeset.add_error(changeset, column, "is already a look-alike of this observation")
    else
      changeset
    end
  end

  defp lookalike?(observation_id, column, id) do
    Repo.exists?(
      from(l in Lookalike,
        where: l.observation_id == ^observation_id and field(l, ^column) == ^id
      )
    )
  end

  @doc """
  Checks that a look-alike isn't its observation's own taxon, the species
  or taxon it is placed at: a CHECK can't read another row. The import
  applies it as its prepare hook.
  """
  @spec validate_lookalike(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def validate_lookalike(changeset) do
    observation_id = Ecto.Changeset.get_field(changeset, :observation_id)

    case changeset.valid? && observation_id && Repo.get(Observation, observation_id) do
      %Observation{} = observation ->
        Enum.reduce([:species_id, :taxon_id], changeset, &refuse_own(&2, &1, observation))

      _none ->
        changeset
    end
  end

  defp refuse_own(changeset, column, observation) do
    id = Ecto.Changeset.get_field(changeset, column)

    if id && id == Map.fetch!(observation, column),
      do: Ecto.Changeset.add_error(changeset, column, "is the observation's own taxon"),
      else: changeset
  end

  # A row added to an observation. The tables' keys hold the rest: an
  # observation deleted meanwhile fails the insert rather than orphaning it.
  defp add(scope, observation_id, insert) do
    with :ok <- Scope.require_editor(scope),
         %Observation{} = observation <- get(Observation, observation_id),
         do: insert.(observation)
  end

  defp remove(scope, schema, id) do
    with :ok <- Scope.require_editor(scope),
         %{} = row <- get(schema, id),
         do: Repo.delete(row)
  end

  defp get(schema, id), do: (id && Repo.get(schema, id)) || {:error, :not_found}

  defp subject_column(:species), do: :species_id
  defp subject_column(:taxon), do: :taxon_id

  defp trait_column(:character), do: :character_id
  defp trait_column(:part), do: :part_id
end
