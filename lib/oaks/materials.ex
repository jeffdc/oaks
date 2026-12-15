defmodule Oaks.Materials do
  @moduledoc """
  Jeff's material: the texts he wrote (iNat comments and identification
  remarks, manuscript paragraphs, review notes), kept as written, and what
  each is about or mentions. It owns `materials` and `material_links`.

  Material is private. Only the workbench (`Oaks.Workbench` and
  `OaksWeb.Workbench.*`) calls this module: no public page, search, stats
  or API reads it, which `test/oaks_web/material_privacy_test.exs` proves
  by walking every route.

  Material arrives by import (`workbench-material-1`); the create functions
  serve the fixtures. The workbench sets material aside and back
  (`set_aside/3`); a material no one cites can be deleted
  (`delete_material/2`, and the import's `material_deletes`).
  """

  import Ecto.Query

  alias Oaks.Accounts.Scope
  alias Oaks.Citations
  alias Oaks.Like
  alias Oaks.Materials.{Link, Material}
  alias Oaks.Repo

  @typedoc """
  A species or taxon by id: what a link points at, and what the readers
  and `linked?/1` take.
  """
  @type subject :: {:species, integer()} | {:taxon, integer()}

  @typedoc """
  A search's scope: everything, or the material linked to any of these
  species and taxa.
  """
  @type scope :: :all | %{species: [integer()], taxa: [integer()]}

  @typedoc "How much material is about one species or taxon."
  @type counts :: %{
          about: non_neg_integer(),
          new: non_neg_integer(),
          set_aside: non_neg_integer(),
          unreviewed: non_neg_integer()
        }

  # -- Reading --

  @doc """
  The material linked to a species or taxon (about, mentioning or
  comparing it), newest first, undated last, each with all its links
  preloaded.
  """
  @spec list_for_species(integer()) :: [Material.t()]
  def list_for_species(species_id), do: list_linked({:species, species_id})

  @doc "The material linked to a higher taxon, as `list_for_species/1`."
  @spec list_for_taxon(integer()) :: [Material.t()]
  def list_for_taxon(taxon_id), do: list_linked({:taxon, taxon_id})

  defp list_linked(subject) do
    ids = from(l in Link, where: ^subject_is(subject), select: l.material_id)

    from(m in Material,
      where: m.id in subquery(ids),
      order_by: [desc_nulls_last: m.written_on, asc: m.id],
      preload: :links
    )
    |> Repo.all()
  end

  @doc """
  Jeff's comments and identification remarks on these iNat observations
  (by `inat_observation_id`), as `list_for_species/1` orders them, with
  their links: what the workbench shows under each observation.
  """
  @spec list_for_observations([integer()]) :: [Material.t()]
  def list_for_observations([]), do: []

  def list_for_observations(inat_ids) do
    from(m in Material,
      where: m.inat_observation_id in ^inat_ids,
      order_by: [desc_nulls_last: m.written_on, asc: m.id],
      preload: :links
    )
    |> Repo.all()
  end

  @doc "The material with `id`, or nil."
  @spec get_material(integer() | nil) :: Material.t() | nil
  def get_material(nil), do: nil
  def get_material(id), do: Repo.get(Material, id)

  @doc """
  The materials with these `external_key`s, keyed by it: how a review
  note's references are resolved.
  """
  @spec get_by_external_keys([String.t()]) :: %{String.t() => Material.t()}
  def get_by_external_keys([]), do: %{}

  def get_by_external_keys(keys) do
    from(m in Material, where: m.external_key in ^keys, preload: :links)
    |> Repo.all()
    |> Map.new(&{&1.external_key, &1})
  end

  # SQLite caps a statement's parameters; long lists are asked in chunks.
  @chunk 500

  @doc """
  Which of these `external_key`s are stored: how a load of iNat comments
  stores each one once.
  """
  @spec stored_external_keys([String.t()]) :: MapSet.t(String.t())
  def stored_external_keys(keys) do
    keys
    |> Enum.uniq()
    |> Enum.chunk_every(@chunk)
    |> Enum.flat_map(fn chunk ->
      from(m in Material, where: m.external_key in ^chunk, select: m.external_key)
      |> Repo.all()
    end)
    |> MapSet.new()
  end

  @doc """
  Every iNat observation number Jeff's material is on, once each, in
  order: the observations the backfill loads.
  """
  @spec list_inat_observation_ids() :: [pos_integer()]
  def list_inat_observation_ids do
    from(m in Material,
      where: not is_nil(m.inat_observation_id),
      distinct: true,
      order_by: m.inat_observation_id,
      select: m.inat_observation_id
    )
    |> Repo.all()
  end

  @doc """
  For each of these iNat observation numbers, the species and taxa its
  material is linked `about`, each once, set-aside material included:
  where Jeff's own sorting put the observation. A number with none is
  absent.
  """
  @spec about_by_observation([pos_integer()]) :: %{pos_integer() => [subject()]}
  def about_by_observation(inat_ids) do
    inat_ids
    |> Enum.uniq()
    |> Enum.chunk_every(@chunk)
    |> Enum.flat_map(fn chunk ->
      from(l in Link,
        join: m in Material,
        on: m.id == l.material_id,
        where: l.role == "about" and m.inat_observation_id in ^chunk,
        distinct: true,
        order_by: [m.inat_observation_id, l.species_id, l.taxon_id],
        select: {m.inat_observation_id, l.species_id, l.taxon_id}
      )
      |> Repo.all()
    end)
    |> Enum.group_by(&elem(&1, 0), fn
      {_inat_id, nil, taxon_id} -> {:taxon, taxon_id}
      {_inat_id, species_id, _taxon_id} -> {:species, species_id}
    end)
  end

  @doc """
  The latest day Jeff's stored iNat comments and identification remarks
  were written, or nil: the backfill adds none written before it, since
  the ones not stored were left out on purpose.
  """
  @spec latest_inat_written_on() :: Date.t() | nil
  def latest_inat_written_on do
    from(m in Material, where: m.kind in ["inat_comment", "id_remark"], select: max(m.written_on))
    |> Repo.one()
  end

  @doc """
  For each species with material about it, how much: about it, new,
  set aside and never reviewed. Keyed by species id; a species with none is
  absent.
  """
  @spec count_by_species() :: %{integer() => counts()}
  def count_by_species, do: count_about(:species_id)

  @doc "For each higher taxon with material about it, as `count_by_species/0`."
  @spec count_by_taxon() :: %{integer() => counts()}
  def count_by_taxon, do: count_about(:taxon_id)

  defp count_about(column) do
    about =
      from(l in Link,
        where: l.role == "about" and not is_nil(field(l, ^column)),
        distinct: true,
        select: %{subject: field(l, ^column), material_id: l.material_id}
      )

    from(a in subquery(about),
      join: m in Material,
      on: m.id == a.material_id,
      group_by: a.subject,
      select:
        {a.subject,
         %{
           about: count(m.id),
           new: sum(fragment("CASE WHEN ? = 'new' THEN 1 ELSE 0 END", m.triage_state)),
           set_aside: sum(fragment("CASE WHEN ? THEN 1 ELSE 0 END", m.set_aside)),
           unreviewed:
             sum(fragment("CASE WHEN ? = 'unreviewed' THEN 1 ELSE 0 END", m.triage_state))
         }}
    )
    |> Repo.all()
    |> Map.new()
  end

  @doc """
  The material whose text contains every one of `words`,
  case-insensitively (LIKE with ESCAPE, so `%` and `_` match themselves),
  within `scope`: everything, or what is linked to the given species and
  taxa. Newest first, with links preloaded. No words find nothing.
  """
  @spec search([String.t()], scope()) :: [Material.t()]
  def search([], _scope), do: []
  def search(_words, %{species: [], taxa: []}), do: []

  def search(words, scope) do
    words
    |> Enum.reduce(from(m in Material), fn word, query ->
      where(query, [m], fragment("lower(?) LIKE ? ESCAPE '\\'", m.text, ^Like.contains(word)))
    end)
    |> in_scope(scope)
    |> order_by([m], desc_nulls_last: m.written_on, asc: m.id)
    |> preload(:links)
    |> Repo.all()
  end

  defp in_scope(query, :all), do: query

  defp in_scope(query, %{species: species, taxa: taxa}) do
    ids =
      from(l in Link,
        where: l.species_id in ^species or l.taxon_id in ^taxa,
        select: l.material_id
      )

    where(query, [m], m.id in subquery(ids))
  end

  @doc """
  Whether any material is linked to a species or taxon. Deleting one is
  refused while it is (`Oaks.Species.delete_changeset/1`,
  `Oaks.Taxonomy.taxon_usage/1`): the links are RESTRICT, so Jeff's
  material is never lost to a delete.
  """
  @spec linked?(subject()) :: boolean()
  def linked?(subject), do: Repo.exists?(from(l in Link, where: ^subject_is(subject)))

  defp subject_is({:species, id}), do: dynamic([l], l.species_id == ^id)
  defp subject_is({:taxon, id}), do: dynamic([l], l.taxon_id == ^id)

  @doc """
  How many material links place material at a part or a character.
  Deleting one is refused while any do (`Oaks.Vocabulary.part_usage/1`,
  `Oaks.Vocabulary.character_usage/1`).
  """
  @spec count_placed({:part | :character, integer()}) :: non_neg_integer()
  def count_placed({:part, id}),
    do: Repo.aggregate(from(l in Link, where: l.part_id == ^id), :count)

  def count_placed({:character, id}),
    do: Repo.aggregate(from(l in Link, where: l.character_id == ^id), :count)

  @doc "How many materials there are."
  @spec count() :: non_neg_integer()
  def count, do: Repo.aggregate(Material, :count)

  # -- Creating --

  @doc "Creates a material; a duplicate must point at an original."
  @spec create_material(map()) :: {:ok, Material.t()} | {:error, Ecto.Changeset.t()}
  def create_material(attrs) do
    %Material{}
    |> Material.changeset(attrs)
    |> validate_duplicate_of()
    |> Repo.insert()
  end

  @doc """
  Checks that a duplicate points at its group's original: duplicates are
  one level. A material can't be its own duplicate, can't point at another
  duplicate, and can't become a duplicate while others point at it, so
  there are no chains or cycles. The table can't check this, since it
  reads other rows. The import applies it as its prepare hook.
  """
  @spec validate_duplicate_of(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def validate_duplicate_of(changeset) do
    id = Ecto.Changeset.get_field(changeset, :id)
    original_id = Ecto.Changeset.get_field(changeset, :duplicate_of_id)

    cond do
      not changeset.valid? or is_nil(original_id) ->
        changeset

      original_id == id ->
        Ecto.Changeset.add_error(changeset, :duplicate_of_id, "can't be the material itself")

      duplicate?(original_id) ->
        Ecto.Changeset.add_error(changeset, :duplicate_of_id, "is itself a duplicate")

      id && Repo.exists?(from(m in Material, where: m.duplicate_of_id == ^id)) ->
        Ecto.Changeset.add_error(changeset, :duplicate_of_id, "has duplicates of its own")

      true ->
        changeset
    end
  end

  defp duplicate?(id),
    do: Repo.exists?(from(m in Material, where: m.id == ^id and not is_nil(m.duplicate_of_id)))

  # -- Setting aside --

  @doc """
  Sets the materials with `ids` aside, as Jeff's doing, or back. Setting
  aside leaves one already set aside as it is, so a rule's mark stays the
  rule's; setting back clears every mark. All are written or none.
  """
  @spec set_aside(Scope.t() | nil, [integer()], boolean()) ::
          {:ok, non_neg_integer()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def set_aside(scope, ids, aside?) do
    with :ok <- Scope.require_editor(scope) do
      attrs =
        if aside?,
          do: %{set_aside: true, set_aside_by: "jeff"},
          else: %{set_aside: false, set_aside_by: nil}

      Repo.transaction(fn ->
        from(m in Material, where: m.id in ^ids and m.set_aside != ^aside?)
        |> Repo.all()
        |> Enum.map(&(&1 |> Material.changeset(attrs) |> Repo.update()))
        |> Enum.reduce(0, &count_update/2)
      end)
    end
  end

  defp count_update({:ok, _material}, count), do: count + 1
  defp count_update({:error, changeset}, _count), do: Repo.rollback(changeset)

  # -- Deleting --

  @doc """
  Deletes a material, for an editor's `scope`, with its links. Its
  duplicates, if it is a group's original, stop being duplicates (the key
  is SET NULL), so no group is left pointing at nothing. Refused while a
  claim or section cites it (`Oaks.Citations.citers/1`), with how many.
  """
  @spec delete_material(Scope.t() | nil, integer()) ::
          {:ok, Material.t()}
          | {:error, :unauthorized | :not_found | {:cited, map()} | Ecto.Changeset.t()}
  def delete_material(scope, id) do
    with :ok <- Scope.require_editor(scope),
         %Material{} = material <- get_material(id) || {:error, :not_found},
         do: Repo.transact(fn -> delete_if_uncited(material) end)
  end

  # The delete above, by id, in the caller's transaction, with no scope and
  # what cites it as a message: only for the import (`material_deletes`),
  # which runs it in its own transaction behind its agent token (W1), as it
  # does `Oaks.Vocabulary.delete_term_row/1`.
  @doc false
  @spec delete_material_row(integer()) ::
          {:ok, Material.t()} | {:error, String.t() | Ecto.Changeset.t()}
  def delete_material_row(id) do
    case get_material(id) do
      nil ->
        {:error, "no materials record has id #{id}"}

      material ->
        case delete_if_uncited(material) do
          {:error, {:cited, citers}} ->
            name = material.external_key || "material #{id}"
            {:error, "#{name} is still cited by #{citers_phrase(citers)}"}

          deleted ->
            deleted
        end
    end
  end

  defp delete_if_uncited(material) do
    case Citations.citers({:material, material.id}) do
      %{claims: 0, sections: 0} -> Repo.delete(material)
      citers -> {:error, {:cited, citers}}
    end
  end

  defp citers_phrase(%{claims: claims, sections: sections}) do
    [{claims, "claim", "claims"}, {sections, "section", "sections"}]
    |> Enum.reject(fn {n, _one, _many} -> n == 0 end)
    |> Enum.map_join(" and ", fn
      {1, one, _many} -> "1 #{one}"
      {n, _one, many} -> "#{n} #{many}"
    end)
  end

  @doc "Creates a material link."
  @spec create_link(map()) :: {:ok, Link.t()} | {:error, Ecto.Changeset.t()}
  def create_link(attrs), do: %Link{} |> Link.changeset(attrs) |> Repo.insert()
end
