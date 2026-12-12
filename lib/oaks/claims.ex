defmodule Oaks.Claims do
  @moduledoc """
  What sources say about species, claim by claim: a trait's value as the
  source wrote it, its parsed values (a term, a measure, or a value
  relative to a hybrid's parents) and their tags. It owns `claims`,
  `claim_values` and `value_tags`.

  Claims arrive by import (`workbench-sheet-1`) and from the workbench.
  Every source is facts: a source's claims are created, edited and deleted
  here (`create_claim/2`, `update_claim/3`), and Oak Compendium's are
  Jeff's conclusions (`ensure_conclusion/3`), with values and no wording.
  Oak Compendium is found by its kind, never by id.

  Every write takes the scope first and returns `{:error, :unauthorized}`
  without an editor's (`Oaks.Accounts.Scope.editor?/1`). A claim's values
  are checked as a whole set inside the write's transaction (`add_value/4`,
  `update_value/4`, `replace_values/4`): several terms, or one measure, or
  one relative value. A relative value names a hybrid's parents, which
  this module can't read (`Oaks.Species` calls it), so the caller passes
  them (`parents:`); without them a relative value is refused. Changing a
  claim's values or tags touches the claim (`touch/1`), whose `updated_at`
  is then when it was last saved.

  A claim says who made it and whether Jeff has checked it. The extraction
  tool's claims arrive by import, made by code or an agent and unchecked.
  Claims made here are Jeff's and checked when made, and an edit checks a
  claim: `update_claim/3` and every value or tag write, through `touch/1`.
  Otherwise Jeff checks a claim, or all of a source's on a species, by hand
  (`check_claim/2`, `check_source_claims/3`), and undoes a check with
  `uncheck_claim/2`.

  A claim is deleted only through `Oaks.Workbench.Editing.delete_claim/2`,
  which removes the citations to it first: this module never calls
  `Oaks.Citations`, which reads it. Sources, species, characters and terms
  are held as plain ids: the workbench composes them.
  """

  import Ecto.Query

  alias Oaks.Accounts.Scope
  alias Oaks.Claims.{Claim, ClaimValue, ValueTag}
  alias Oaks.Like
  alias Oaks.Repo
  alias Oaks.Sources
  alias Oaks.Vocabulary
  alias Oaks.Vocabulary.Character

  @typedoc """
  Options for the values writes: `parents:`, the ids of the species'
  parents when it is a hybrid with both known, which a relative value must
  name. The import passes `:any`, as it can't know them.
  """
  @type value_opts :: [parents: [integer()] | :any]

  @units ~w(mm cm m in ft fraction)

  # -- Reading --

  @doc """
  A species' claims, each with its values in order and their tags
  preloaded, in the order they were made.
  """
  @spec list_for_species(integer()) :: [Claim.t()]
  def list_for_species(species_id) do
    from(c in Claim,
      where: c.species_id == ^species_id,
      order_by: [asc: c.id],
      preload: [values: :tags]
    )
    |> Repo.all()
  end

  @doc """
  Each of these claims' source, keyed by claim id; an id that is no claim
  is absent. The public species page names a cited claim by its source
  (`Oaks.Entries`).
  """
  @spec source_ids([integer()]) :: %{integer() => integer()}
  def source_ids([]), do: %{}

  def source_ids(claim_ids) do
    from(c in Claim, where: c.id in ^claim_ids, select: {c.id, c.source_id})
    |> Repo.all()
    |> Map.new()
  end

  @doc "How many claims each source makes, keyed by source id; one with none is absent."
  @spec count_by_source() :: %{integer() => pos_integer()}
  def count_by_source do
    from(c in Claim, group_by: c.source_id, select: {c.source_id, count(c.id)})
    |> Repo.all()
    |> Map.new()
  end

  @doc """
  For each species with claims, how many each source makes: keyed by
  species id, then by source id. A species with none is absent.
  """
  @spec count_by_species() :: %{integer() => %{integer() => pos_integer()}}
  def count_by_species do
    from(c in Claim,
      group_by: [c.species_id, c.source_id],
      select: {c.species_id, c.source_id, count(c.id)}
    )
    |> Repo.all()
    |> Enum.reduce(%{}, fn {species, source, n}, acc ->
      Map.update(acc, species, %{source => n}, &Map.put(&1, source, n))
    end)
  end

  @doc """
  The claims whose value as written contains every one of `words`,
  case-insensitively (LIKE with ESCAPE, so `%` and `_` match themselves),
  for `species_ids` (`:all` for every species), by species, then in the
  order they were made, with values preloaded. No words find nothing.
  """
  @spec search([String.t()], [integer()] | :all) :: [Claim.t()]
  def search([], _species_ids), do: []
  def search(_words, []), do: []

  def search(words, species_ids) do
    words
    |> Enum.reduce(from(c in Claim), fn word, query ->
      where(
        query,
        [c],
        fragment("lower(?) LIKE ? ESCAPE '\\'", c.value_as_written, ^Like.contains(word))
      )
    end)
    |> in_species(species_ids)
    |> order_by([c], asc: c.species_id, asc: c.id)
    |> preload(values: :tags)
    |> Repo.all()
  end

  defp in_species(query, :all), do: query
  defp in_species(query, ids), do: where(query, [c], c.species_id in ^ids)

  @doc """
  Whether any claim is about a species, or names it as the parent a
  hybrid's value is like. Deleting one is refused while it is
  (`Oaks.Species.delete_changeset/1`): claims are never lost to a delete.
  """
  @spec about_species?(integer()) :: boolean()
  def about_species?(species_id) do
    Repo.exists?(from(c in Claim, where: c.species_id == ^species_id)) or
      Repo.exists?(from(v in ClaimValue, where: v.relative_to_id == ^species_id))
  end

  @doc """
  A species' claims' relative values, each as the parent it names (nil for
  intermediate or beyond both) and its character's label ("leaf shape"),
  each pair once, by label. A hybrid's parents can't change while a value
  names them (`Oaks.Species.update_species/3`).
  """
  @spec relative_values(integer()) :: [{integer() | nil, String.t()}]
  def relative_values(species_id) do
    from(v in ClaimValue,
      join: c in Claim,
      on: c.id == v.claim_id,
      where: c.species_id == ^species_id and v.kind == "relative",
      distinct: true,
      select: {v.relative_to_id, c.character_id}
    )
    |> Repo.all()
    |> Enum.map(fn {parent, character_id} -> {parent, character_label(character_id)} end)
    |> Enum.sort_by(&elem(&1, 1))
  end

  defp character_label(nil), do: "a claim"

  defp character_label(id) do
    case Vocabulary.get_character(id) do
      %{part: %{name: part}, label: label} -> "#{part} #{label}"
      nil -> "a claim"
    end
  end

  @doc """
  Whether a source makes any claim. Deleting one is refused while it does
  (`Oaks.Sources.delete_source/1`).
  """
  @spec from_source?(integer()) :: boolean()
  def from_source?(source_id),
    do: Repo.exists?(from(c in Claim, where: c.source_id == ^source_id))

  @doc "The claim with `id`, its values in order and their tags preloaded, or nil."
  @spec get_claim(integer()) :: Claim.t() | nil
  def get_claim(id), do: Claim |> Repo.get(id) |> Repo.preload(values: :tags)

  @doc """
  Oak Compendium's conclusion on a species' character, its values and tags
  preloaded, or nil.
  """
  @spec get_conclusion(integer(), integer()) :: Claim.t() | nil
  def get_conclusion(species_id, character_id) do
    with %{id: source_id} <- Sources.get_source_by_kind("oak_compendium"),
         do: get_source_claim(source_id, species_id, character_id)
  end

  @doc "A source's claim on a species' character, or nil: there is at most one."
  @spec get_source_claim(integer(), integer(), integer()) :: Claim.t() | nil
  def get_source_claim(source_id, species_id, character_id) do
    from(c in Claim,
      where:
        c.source_id == ^source_id and c.species_id == ^species_id and
          c.character_id == ^character_id,
      preload: [values: :tags]
    )
    |> Repo.one()
  end

  @doc "Whether a claim is Oak Compendium's: one of Jeff's conclusions."
  @spec oak_compendium?(Claim.t()) :: boolean()
  def oak_compendium?(%Claim{source_id: source_id}) do
    match?(%{id: ^source_id}, Sources.get_source_by_kind("oak_compendium"))
  end

  @doc "Every tag on a value, each once, in order: the tag input's suggestions."
  @spec list_value_tags() :: [String.t()]
  def list_value_tags do
    from(t in ValueTag, distinct: true, order_by: t.tag, select: t.tag) |> Repo.all()
  end

  @doc "How many claims there are."
  @spec count() :: non_neg_integer()
  def count, do: Repo.aggregate(Claim, :count)

  @doc """
  How many of a species' claims are unchecked, by source id. A source with
  none unchecked is absent.
  """
  @spec count_unchecked(integer()) :: %{integer() => pos_integer()}
  def count_unchecked(species_id) do
    from(c in Claim,
      where: c.species_id == ^species_id and is_nil(c.checked_at),
      group_by: c.source_id,
      select: {c.source_id, count(c.id)}
    )
    |> Repo.all()
    |> Map.new()
  end

  @doc """
  How many claims, any source's and any species', fill a character.
  Deleting one is refused while any do (`Oaks.Vocabulary.character_usage/1`).
  """
  @spec count_for_character(integer()) :: non_neg_integer()
  def count_for_character(character_id),
    do: Repo.aggregate(from(c in Claim, where: c.character_id == ^character_id), :count)

  @doc """
  How many claim values, any claim's, hold a term. Deleting one is refused
  while any do (`Oaks.Vocabulary.term_usage/1`).
  """
  @spec count_values_for_term(integer()) :: non_neg_integer()
  def count_values_for_term(term_id),
    do: Repo.aggregate(from(v in ClaimValue, where: v.term_id == ^term_id), :count)

  # -- Writing claims --

  @doc """
  Oak Compendium's conclusion on a species' character, made if there is
  none yet (empty: a conclusion is made by its first write). A second call
  returns the same one: there is one claim per source, species and
  character.
  """
  @spec ensure_conclusion(Scope.t() | nil, integer(), integer()) ::
          {:ok, Claim.t()} | {:error, :unauthorized | :no_oak_compendium | Ecto.Changeset.t()}
  def ensure_conclusion(scope, species_id, character_id) do
    with :ok <- Scope.require_editor(scope),
         {:ok, source_id} <- oak_compendium_id(),
         do: Repo.transact(fn -> get_or_make_conclusion(source_id, species_id, character_id) end)
  end

  defp get_or_make_conclusion(source_id, species_id, character_id) do
    case get_conclusion(species_id, character_id) do
      nil ->
        attrs = %{
          source_id: source_id,
          species_id: species_id,
          kind: "trait",
          character_id: character_id
        }

        with {:ok, claim} <-
               %Claim{}
               |> Claim.conclusion_changeset(attrs)
               |> Ecto.Changeset.change(made_by: "jeff", checked_at: now())
               |> Repo.insert(),
             do: {:ok, Repo.preload(claim, values: :tags)}

      claim ->
        {:ok, claim}
    end
  end

  @doc """
  Creates a source's claim, its words required. It is Jeff's and checked
  now, whatever `attrs` say. Oak Compendium's claims are conclusions, made
  by `ensure_conclusion/3`.
  """
  @spec create_claim(Scope.t() | nil, map()) ::
          {:ok, Claim.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def create_claim(scope, attrs) do
    with :ok <- Scope.require_editor(scope) do
      %Claim{}
      |> Claim.changeset(claim_attrs(attrs, %{made_by: "jeff", checked_at: now()}))
      |> refuse_conclusion()
      |> Repo.insert()
    end
  end

  defp refuse_conclusion(changeset) do
    source_id = Ecto.Changeset.get_field(changeset, :source_id)

    case Sources.get_source_by_kind("oak_compendium") do
      %{id: ^source_id} ->
        Ecto.Changeset.add_error(
          changeset,
          :source_id,
          "is Oak Compendium, whose claims are conclusions"
        )

      _ ->
        changeset
    end
  end

  @doc """
  Updates a claim: a conclusion's note and how sure Jeff is
  (`Claim.conclusion_changeset/2`), or a source's claim's words and the
  rest (`Claim.changeset/2`). The character never changes, and nor does
  who made the claim. A change checks the claim; `attrs` can't set when.
  """
  @spec update_claim(Scope.t() | nil, integer(), map()) ::
          {:ok, Claim.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def update_claim(scope, claim_id, attrs) do
    with :ok <- Scope.require_editor(scope),
         {:ok, claim} <- fetch(Claim, claim_id) do
      attrs = claim_attrs(attrs, %{})

      changeset =
        if oak_compendium?(claim),
          do: Claim.conclusion_changeset(claim, attrs),
          else: Claim.changeset(claim, attrs)

      changeset
      |> check_on_change()
      |> Repo.update()
    end
  end

  # A claim's attrs without who made it or when it was checked, which only
  # this module sets.
  defp claim_attrs(attrs, extra), do: string_attrs(attrs, ["made_by", "checked_at"], extra)

  # An edit checks the claim; saving it unchanged doesn't.
  defp check_on_change(%Ecto.Changeset{changes: changes} = changeset) when changes == %{},
    do: changeset

  defp check_on_change(changeset), do: Ecto.Changeset.put_change(changeset, :checked_at, now())

  @doc """
  Marks a claim checked by Jeff now. Checking isn't an edit: its
  `updated_at` stays.
  """
  @spec check_claim(Scope.t() | nil, integer()) ::
          {:ok, Claim.t()} | {:error, :unauthorized | :not_found}
  def check_claim(scope, claim_id), do: set_checked(scope, claim_id, now())

  @doc "Marks a claim unchecked: how a check made by mistake is undone."
  @spec uncheck_claim(Scope.t() | nil, integer()) ::
          {:ok, Claim.t()} | {:error, :unauthorized | :not_found}
  def uncheck_claim(scope, claim_id), do: set_checked(scope, claim_id, nil)

  defp set_checked(scope, claim_id, checked_at) do
    with :ok <- Scope.require_editor(scope),
         {:ok, claim} <- fetch(Claim, claim_id) do
      from(c in Claim, where: c.id == ^claim.id) |> Repo.update_all(set: [checked_at: checked_at])
      {:ok, get_claim(claim.id)}
    end
  end

  @doc """
  Checks every unchecked claim of a source on a species, in one update.
  Returns how many it checked.
  """
  @spec check_source_claims(Scope.t() | nil, integer(), integer()) ::
          {:ok, non_neg_integer()} | {:error, :unauthorized}
  def check_source_claims(scope, species_id, source_id) do
    with :ok <- Scope.require_editor(scope) do
      {n, _} =
        from(c in Claim,
          where:
            c.species_id == ^species_id and c.source_id == ^source_id and is_nil(c.checked_at)
        )
        |> Repo.update_all(set: [checked_at: now()])

      {:ok, n}
    end
  end

  @doc """
  Deletes a claim; its values, tags and own citations go with it. The last
  step of `Oaks.Workbench.Editing.delete_claim/2`, which removes the
  citations to the claim first: called on a claim something still cites,
  the database refuses it.
  """
  @spec delete_claim(Scope.t() | nil, integer()) ::
          {:ok, Claim.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def delete_claim(scope, claim_id) do
    with :ok <- Scope.require_editor(scope),
         {:ok, claim} <- fetch(Claim, claim_id) do
      Repo.delete(claim)
    end
  end

  @doc """
  Marks a claim saved now, its `updated_at`, and checked now, since it was
  edited. A change to its values, tags or citations calls it, in the same
  transaction.
  """
  @spec touch(integer()) :: :ok
  def touch(claim_id) do
    now = now()

    from(c in Claim, where: c.id == ^claim_id)
    |> Repo.update_all(set: [updated_at: now, checked_at: now])

    :ok
  end

  defp now, do: DateTime.utc_now(:second)

  # -- Writing values and tags --

  # Moves every value of term `old_id` to term `kept_id`, for a merge of the
  # two (`Oaks.Vocabulary.merge_terms/3`), in the caller's transaction. A
  # claim that already holds the kept term keeps that value, which takes the
  # other's tags, and loses the other. The claims aren't touched: what they
  # say hasn't changed, so neither has whether Jeff checked them. Returns how
  # many values moved, and how many were folded into one their claim had.
  # It takes no scope: only Vocabulary's merge calls it, for the import
  # (W1) and `merge_terms/3`, which checks the scope first.
  @doc false
  @spec retarget_term(integer(), integer()) :: %{
          moved: non_neg_integer(),
          merged: non_neg_integer()
        }
  def retarget_term(old_id, kept_id) do
    values = Repo.all(from(v in ClaimValue, where: v.term_id == ^old_id, preload: :tags))
    claim_ids = Enum.map(values, & &1.claim_id)

    kept =
      from(v in ClaimValue, where: v.term_id == ^kept_id and v.claim_id in ^claim_ids)
      |> Repo.all()
      |> Map.new(&{&1.claim_id, &1})

    Enum.reduce(values, %{moved: 0, merged: 0}, fn value, counts ->
      case kept[value.claim_id] do
        nil ->
          Repo.update_all(from(v in ClaimValue, where: v.id == ^value.id),
            set: [term_id: kept_id]
          )

          %{counts | moved: counts.moved + 1}

        keep ->
          fold_value(value, keep)
          %{counts | merged: counts.merged + 1}
      end
    end)
  end

  # A merged term's value on a claim that holds the kept one too: its tags
  # go to the kept value, and it goes.
  defp fold_value(value, keep) do
    for tag <- value.tags,
        do: Repo.insert!(%ValueTag{claim_value_id: keep.id, tag: tag.tag}, on_conflict: :nothing)

    Repo.delete!(value)
  end

  @doc """
  Adds a value to a claim, after its others: it must fit the claim's
  character and, with the others, make several terms, or one measure, or
  one relative value (a relative one names a hybrid's parents: `t:value_opts/0`).
  """
  @spec add_value(Scope.t() | nil, integer(), map(), value_opts()) ::
          {:ok, ClaimValue.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def add_value(scope, claim_id, attrs, opts \\ []) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> insert_value(claim_id, attrs, opts) end)
  end

  defp insert_value(claim_id, attrs, opts) do
    with {:ok, claim} <- fetch_claim(claim_id),
         position = claim.values |> Enum.map(& &1.position) |> Enum.max(fn -> -1 end),
         new = new_value(claim, attrs, position + 1),
         {:ok, _set} <- check_set(claim, Enum.map(claim.values, &change/1) ++ [new], opts),
         {:ok, value} <- Repo.insert(new) do
      touch(claim.id)
      {:ok, Repo.preload(value, :tags)}
    end
  end

  defp new_value(claim, attrs, position),
    do:
      ClaimValue.changeset(
        %ClaimValue{},
        value_attrs(attrs, %{claim_id: claim.id, position: position})
      )

  @doc "Changes a value, which must still fit with its claim's others (`add_value/4`)."
  @spec update_value(Scope.t() | nil, integer(), map(), value_opts()) ::
          {:ok, ClaimValue.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def update_value(scope, value_id, attrs, opts \\ []) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> change_value(value_id, attrs, opts) end)
  end

  defp change_value(value_id, attrs, opts) do
    with {:ok, value} <- fetch(ClaimValue, value_id),
         {:ok, claim} <- fetch_claim(value.claim_id),
         changeset = ClaimValue.changeset(value, value_attrs(attrs, %{})),
         set = Enum.map(claim.values, &if(&1.id == value.id, do: changeset, else: change(&1))),
         {:ok, _set} <- check_set(claim, set, opts),
         {:ok, value} <- Repo.update(changeset) do
      touch(claim.id)
      {:ok, Repo.preload(value, :tags, force: true)}
    end
  end

  @doc "Removes a value and its tags."
  @spec remove_value(Scope.t() | nil, integer()) ::
          {:ok, ClaimValue.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def remove_value(scope, value_id) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> delete_value(value_id) end)
  end

  defp delete_value(value_id) do
    with {:ok, value} <- fetch(ClaimValue, value_id),
         {:ok, value} <- Repo.delete(value) do
      touch(value.claim_id)
      {:ok, value}
    end
  end

  @doc """
  Replaces a claim's values with `values`, in that order, each with its
  `tags` (a list of strings), in one transaction: how a claim switches
  between kinds (terms to a measure, stated to relative), which adding one
  at a time can't, since a measure never sits beside terms. The new set is
  checked as a whole first (`add_value/4`); nothing changes if it fails.
  """
  @spec replace_values(Scope.t() | nil, integer(), [map()], value_opts()) ::
          {:ok, [ClaimValue.t()]} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def replace_values(scope, claim_id, values, opts \\ []) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> put_values(claim_id, values, opts) end)
  end

  defp put_values(claim_id, values, opts) do
    with {:ok, claim} <- fetch_claim(claim_id),
         set = values |> Enum.with_index() |> Enum.map(fn {v, i} -> new_value(claim, v, i) end),
         {:ok, set} <- check_set(claim, set, opts) do
      Repo.delete_all(from(v in ClaimValue, where: v.claim_id == ^claim.id))
      insert_values(claim.id, set, Enum.map(values, &(attr(&1, :tags) || [])))
    end
  end

  defp insert_values(claim_id, set, tags) do
    set
    |> Enum.zip(tags)
    |> Enum.reduce_while(:ok, fn {changeset, tags}, :ok ->
      with {:ok, value} <- Repo.insert(changeset),
           :ok <- insert_tags(value.id, tags) do
        {:cont, :ok}
      else
        error -> {:halt, error}
      end
    end)
    |> case do
      :ok ->
        touch(claim_id)
        {:ok, claim_id |> get_claim() |> Map.fetch!(:values)}

      error ->
        error
    end
  end

  defp insert_tags(value_id, tags) do
    Enum.reduce_while(tags, :ok, fn tag, :ok ->
      case insert_tag(value_id, tag) do
        {:ok, _tag} -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp insert_tag(value_id, tag),
    do: %ValueTag{} |> ValueTag.changeset(%{claim_value_id: value_id, tag: tag}) |> Repo.insert()

  @doc "Adds a tag to a value, normalized (`ChangesetHelpers.normalize_tag/2`)."
  @spec add_tag(Scope.t() | nil, integer(), String.t()) ::
          {:ok, ValueTag.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def add_tag(scope, value_id, tag) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> tag_value(value_id, tag) end)
  end

  defp tag_value(value_id, tag) do
    with {:ok, value} <- fetch(ClaimValue, value_id),
         {:ok, tag} <- insert_tag(value.id, tag) do
      touch(value.claim_id)
      {:ok, tag}
    end
  end

  @doc "Removes a tag from a value."
  @spec remove_tag(Scope.t() | nil, integer()) ::
          {:ok, ValueTag.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def remove_tag(scope, tag_id) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> untag_value(tag_id) end)
  end

  defp untag_value(tag_id) do
    with {:ok, tag} <- fetch(ValueTag, tag_id),
         {:ok, value} <- fetch(ClaimValue, tag.claim_value_id),
         {:ok, tag} <- Repo.delete(tag) do
      touch(value.claim_id)
      {:ok, tag}
    end
  end

  defp fetch(schema, id) do
    case id && Repo.get(schema, id) do
      nil -> {:error, :not_found}
      row -> {:ok, row}
    end
  end

  defp fetch_claim(id) do
    case id && get_claim(id) do
      nil -> {:error, :not_found}
      claim -> {:ok, claim}
    end
  end

  defp oak_compendium_id do
    case Sources.get_source_by_kind("oak_compendium") do
      %{id: id} -> {:ok, id}
      nil -> {:error, :no_oak_compendium}
    end
  end

  # A value's attrs. Tags are written separately.
  defp value_attrs(attrs, extra),
    do: string_attrs(attrs, ["tags", "claim_id", "position", "id"], extra)

  # Attrs without the keys in `drop`, with `extra` over them, all as string
  # keys (a form's params are strings, a caller's often atoms; cast takes
  # one kind).
  defp string_attrs(attrs, drop, extra) do
    attrs
    |> Map.new(fn {k, v} -> {to_string(k), v} end)
    |> Map.drop(drop)
    |> Map.merge(Map.new(extra, fn {k, v} -> {to_string(k), v} end))
  end

  defp attr(attrs, key), do: Map.get(attrs, key) || Map.get(attrs, to_string(key))

  defp change(value), do: Ecto.Changeset.change(value)

  # -- Checking values --

  @doc """
  Checks that a value fits its claim, which the tables can't, since it
  reads the claim's character and property and the claim's other values.
  The import applies it as its prepare hook, which runs after the claim's
  earlier values are written: the claim's set is read from the database
  and checked as a whole, as the workbench's writes check theirs.

    * A term is a term of the character's property, and only a categorical
      or presence character takes terms; a claim names each term once.
    * A measure is for a measure or count character. A count's numbers are
      whole and it has no unit; a measure has a unit, one of
      #{Enum.join(@units, ", ")}.
    * A claim holds several terms, or one measure, or one relative value.

  A claim with no character (a range or status) is checked only for the
  last.
  """
  @spec validate_value(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def validate_value(changeset) do
    claim_id = Ecto.Changeset.get_field(changeset, :claim_id)
    id = Ecto.Changeset.get_field(changeset, :id)

    with true <- changeset.valid?,
         %Claim{} = claim <- claim_id && Repo.preload(Repo.get(Claim, claim_id), :values) do
      siblings = for v <- claim.values, v.id != id, do: change(v)

      case check_set(claim, siblings ++ [changeset], parents: :any) do
        {:ok, set} -> List.last(set)
        {:error, failed} -> failed
      end
    else
      _ -> changeset
    end
  end

  # Checks a claim's whole set of values: each new or changed one against
  # the character, then the set's shape. Returns the set, or the first
  # changeset with an error.
  defp check_set(claim, set, opts) do
    character = claim.character_id && Vocabulary.get_character(claim.character_id)
    parents = Keyword.get(opts, :parents, [])

    set =
      set
      |> Enum.map(fn changeset ->
        if changeset.valid? and changeset.changes != %{},
          do: changeset |> fit_property(character) |> fit_parent(parents),
          else: changeset
      end)
      |> check_shape()
      |> check_terms_once()

    case Enum.find(set, &(not &1.valid?)) do
      nil -> {:ok, set}
      failed -> {:error, failed}
    end
  end

  defp fit_property(changeset, nil), do: changeset

  defp fit_property(changeset, character) do
    kind = Ecto.Changeset.get_field(changeset, :kind)
    fit_kind(changeset, kind, character.property)
  end

  defp fit_kind(changeset, "term", %{kind: kind} = property)
       when kind in ~w(categorical presence) do
    term_id = Ecto.Changeset.get_field(changeset, :term_id)

    case Vocabulary.get_term(term_id) do
      %{property_id: id} when id != property.id ->
        Ecto.Changeset.add_error(changeset, :term_id, "is a term of another property")

      _ ->
        changeset
    end
  end

  defp fit_kind(changeset, "measure", %{kind: "count"}) do
    numbers = for f <- ClaimValue.numbers(), n = Ecto.Changeset.get_field(changeset, f), do: n

    cond do
      Ecto.Changeset.get_field(changeset, :unit) ->
        Ecto.Changeset.add_error(changeset, :unit, "is not for a count")

      Enum.any?(numbers, &(&1 != trunc(&1))) ->
        Ecto.Changeset.add_error(changeset, :min, "a count is in whole numbers")

      true ->
        changeset
    end
  end

  defp fit_kind(changeset, "measure", %{kind: "measure"}) do
    case Ecto.Changeset.get_field(changeset, :unit) do
      nil -> Ecto.Changeset.add_error(changeset, :unit, "is required for a measure")
      unit when unit in @units -> changeset
      _ -> Ecto.Changeset.add_error(changeset, :unit, "must be one of #{Enum.join(@units, ", ")}")
    end
  end

  defp fit_kind(changeset, "relative", _property), do: changeset

  defp fit_kind(changeset, kind, property) do
    Ecto.Changeset.add_error(
      changeset,
      :kind,
      "a #{kind} value doesn't fit a #{property.kind} character"
    )
  end

  # A relative value is a hybrid's, naming one of its parents when it is
  # like one.
  defp fit_parent(changeset, :any), do: changeset

  defp fit_parent(changeset, parents) do
    case {Ecto.Changeset.get_field(changeset, :kind),
          Ecto.Changeset.get_field(changeset, :relative_to_id)} do
      {"relative", _parent} when parents == [] ->
        Ecto.Changeset.add_error(changeset, :relation, "is only for a hybrid with both parents")

      {"relative", parent} when not is_nil(parent) ->
        if parent in parents,
          do: changeset,
          else:
            Ecto.Changeset.add_error(
              changeset,
              :relative_to_id,
              "must be one of the hybrid's parents"
            )

      _ ->
        changeset
    end
  end

  # Several terms, or one measure, or one relative value: the error goes on
  # the first value that breaks it.
  defp check_shape(set) do
    kinds = Enum.map(set, &Ecto.Changeset.get_field(&1, :kind))

    breaking =
      case kinds do
        [first, _ | _] when first != "term" -> 1
        [_, _ | _] -> Enum.find_index(kinds, &(&1 != "term"))
        _ -> nil
      end

    List.update_at(set, breaking || length(set), fn changeset ->
      Ecto.Changeset.add_error(
        changeset,
        :kind,
        "a claim holds several terms, or one measure, or one relative value"
      )
    end)
  end

  defp check_terms_once(set) do
    {set, _seen} = Enum.map_reduce(set, MapSet.new(), &check_term_once/2)
    set
  end

  defp check_term_once(changeset, seen) do
    term_id = Ecto.Changeset.get_field(changeset, :term_id)

    cond do
      is_nil(term_id) ->
        {changeset, seen}

      term_id in seen ->
        {Ecto.Changeset.add_error(changeset, :term_id, "is already a value of this claim"), seen}

      true ->
        {changeset, MapSet.put(seen, term_id)}
    end
  end

  # -- Measures --

  @number "(\\d+(?:\\.\\d+)?)"
  @measure_range Regex.compile!(
                   ("^(?:\\(\\s*(?<abs_min>N)\\s*\\)\\s*)?(?<min>N)(?:\\s*[-–—]\\s*(?<max>N))?" <>
                      "\\s*(?:\\(\\s*(?<abs_max>N)\\s*\\))?\\s*(?<unit>[a-z]+)?$")
                   |> String.replace("N", @number),
                   "u"
                 )
  @measure_to Regex.compile!(
                "^to\\s+(?<max>N)\\s*(?:\\(\\s*(?<abs_max>N)\\s*\\))?\\s*(?<unit>[a-z]+)?$"
                |> String.replace("N", @number),
                "u"
              )

  @doc """
  Reads a measure in the import's notation for `character` (its property
  preloaded): `(abs min) min–max (abs max) unit`, `min` alone (min = max),
  or `to max unit`, with a hyphen, en dash or em dash and decimals with a
  point ("(2)3–4(5)", "9", "to 5 cm"). The unit defaults to the
  character's (`Vocabulary.unit/1`). A count takes whole numbers and no
  unit. Returns a measure value's attrs, or why the text isn't one.
  """
  @spec parse_measure(String.t(), Character.t()) :: {:ok, map()} | {:error, String.t()}
  def parse_measure(text, %Character{property: %{kind: kind}} = character)
      when kind in ~w(measure count) do
    text = String.trim(text)

    with {:ok, captures} <- match_measure(text),
         {:ok, numbers} <- measure_numbers(captures),
         {:ok, unit} <- measure_unit(kind, captures["unit"], character, numbers) do
      {:ok, Map.merge(%{kind: "measure", unit: unit}, numbers)}
    end
  end

  def parse_measure(_text, %Character{property: %{kind: kind}}),
    do: {:error, "a #{kind} character takes no measure"}

  defp match_measure(text) do
    case Regex.named_captures(@measure_range, text) || Regex.named_captures(@measure_to, text) do
      nil -> {:error, "isn't a measure: write it as (2)3–4(5) cm, 9 or to 5 cm"}
      captures -> {:ok, captures}
    end
  end

  defp measure_numbers(captures) do
    numbers =
      Map.new(ClaimValue.numbers(), fn field ->
        case Map.get(captures, to_string(field), "") do
          "" -> {field, nil}
          n -> {field, n |> Float.parse() |> elem(0)}
        end
      end)

    # "9" alone is min = max = 9; "to 5" has a max alone.
    numbers =
      if numbers.min && is_nil(numbers.max), do: %{numbers | max: numbers.min}, else: numbers

    set = for f <- ClaimValue.numbers(), n = numbers[f], do: n

    if set == Enum.sort(set),
      do: {:ok, numbers},
      else: {:error, "must be in order: abs min, min, max, abs max"}
  end

  defp measure_unit("count", "", _character, numbers) do
    if Enum.all?(Map.values(numbers), &(is_nil(&1) or &1 == trunc(&1))),
      do: {:ok, nil},
      else: {:error, "a count is in whole numbers"}
  end

  defp measure_unit("count", _unit, _character, _numbers), do: {:error, "a count has no unit"}

  defp measure_unit("measure", unit, character, _numbers) do
    case if(unit == "", do: Vocabulary.unit(character), else: unit) do
      nil -> {:error, "needs a unit: one of #{Enum.join(@units, ", ")}"}
      unit when unit in @units -> {:ok, unit}
      _ -> {:error, "the unit must be one of #{Enum.join(@units, ", ")}"}
    end
  end
end
