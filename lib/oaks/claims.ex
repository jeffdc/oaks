defmodule Oaks.Claims do
  @moduledoc """
  What sources say about species, claim by claim: a trait's value as the
  source wrote it, its parsed values (a term, a measure, or a value
  relative to a hybrid's parents) and their tags. It owns `claims`,
  `claim_values` and `value_tags` (docs/facts-expansion/workbench-v1-step1.md,
  section 2).

  Claims arrive by import (`workbench-sheet-1`) in step 1; the create
  functions serve the fixtures until the workbench writes them (step 2).
  Sources, species, characters and terms are held as plain ids: the
  workbench composes them.
  """

  import Ecto.Query

  alias Oaks.Claims.{Claim, ClaimValue, ValueTag}
  alias Oaks.Like
  alias Oaks.Repo
  alias Oaks.Vocabulary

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
  Whether a source makes any claim. Deleting one is refused while it does
  (`Oaks.Sources.delete_source/1`).
  """
  @spec from_source?(integer()) :: boolean()
  def from_source?(source_id),
    do: Repo.exists?(from(c in Claim, where: c.source_id == ^source_id))

  @doc "How many claims there are."
  @spec count() :: non_neg_integer()
  def count, do: Repo.aggregate(Claim, :count)

  # -- Creating --

  @doc "Creates a claim."
  @spec create_claim(map()) :: {:ok, Claim.t()} | {:error, Ecto.Changeset.t()}
  def create_claim(attrs), do: %Claim{} |> Claim.changeset(attrs) |> Repo.insert()

  @doc "Creates a claim's value; it must fit the claim's character (`validate_value/1`)."
  @spec create_value(map()) :: {:ok, ClaimValue.t()} | {:error, Ecto.Changeset.t()}
  def create_value(attrs) do
    %ClaimValue{}
    |> ClaimValue.changeset(attrs)
    |> validate_value()
    |> Repo.insert()
  end

  @doc "Creates a tag on a claim's value."
  @spec create_tag(map()) :: {:ok, ValueTag.t()} | {:error, Ecto.Changeset.t()}
  def create_tag(attrs), do: %ValueTag{} |> ValueTag.changeset(attrs) |> Repo.insert()

  @doc """
  Checks that a value fits its claim, which the tables can't, since it
  reads the claim's character and property and the claim's other values.
  The import applies it as its prepare hook.

    * A term is a term of the character's property, and only a categorical
      or presence character takes terms.
    * A measure is for a measure or count character. A count's numbers are
      whole and it has no unit; a measure has a unit, one of
      #{Enum.join(@units, ", ")}.
    * A claim holds several terms, or one measure, or one relative value.

  A claim with no character (a range or status) isn't checked here yet.
  """
  @spec validate_value(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def validate_value(changeset) do
    claim_id = Ecto.Changeset.get_field(changeset, :claim_id)

    with true <- changeset.valid?,
         %Claim{character_id: character_id} when not is_nil(character_id) <-
           Repo.get(Claim, claim_id),
         character when not is_nil(character) <- Vocabulary.get_character(character_id) do
      changeset
      |> fit_property(character)
      |> only_value(claim_id)
    else
      _ -> changeset
    end
  end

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

  # Several terms, or one measure, or one relative value.
  defp only_value(changeset, claim_id) do
    id = Ecto.Changeset.get_field(changeset, :id)
    kind = Ecto.Changeset.get_field(changeset, :kind)

    others =
      from(v in ClaimValue, where: v.claim_id == ^claim_id, select: v.kind)
      |> then(fn q -> if id, do: where(q, [v], v.id != ^id), else: q end)
      |> Repo.all()

    if others != [] and (kind != "term" or Enum.any?(others, &(&1 != "term"))),
      do:
        Ecto.Changeset.add_error(
          changeset,
          :kind,
          "a claim holds several terms, or one measure, or one relative value"
        ),
      else: changeset
  end
end
