defmodule Oaks.Citations do
  @moduledoc """
  What Oak Compendium's conclusions and sections cite: a claim of any
  source, a material item (whole, or a passage of it) or an iNat
  observation. It owns `citations`.

  Citations go from Oak Compendium only: the citer, a claim or a section,
  is always Oak Compendium's, and a source's claim never cites anything.
  Every write checks it (reading `Oaks.Claims` and `Oaks.Sections`, which
  never call this module) and refuses another source's citer with
  `{:error, :not_oak_compendium}`; every write takes the scope first and
  returns `{:error, :unauthorized}` without an editor's. A change touches
  the citer, whose `updated_at` is then when it was last saved.

  Citations are private, like material: a quote is material text. The
  workbench (`Oaks.Workbench` and `OaksWeb.Workbench.*`) calls this module,
  and the public side reads only `references/1`, which returns the cited
  claims and observations and never a material, span or quote.

  A passage is located in the material's text by `locate/3`, in
  codepoints, the measure SQLite's `length()` and `substr()` use.
  """

  import Ecto.Query

  alias Oaks.Accounts.Scope
  alias Oaks.Citations.Citation
  alias Oaks.Claims
  alias Oaks.Materials
  alias Oaks.Repo
  alias Oaks.Sections

  @typedoc "A citer: an Oak Compendium claim or section."
  @type citer :: {:claim, integer()} | {:section, integer()}

  @type write_error :: :unauthorized | :not_found | :not_oak_compendium | Ecto.Changeset.t()

  @keys [
    :claim_id,
    :section_id,
    :cited_claim_id,
    :material_id,
    :span_start,
    :span_length,
    :inat_observation_id
  ]

  # -- Reading --

  @doc """
  The citations of these claims and sections, keyed by citer, each list in
  the order the citations were made. A citer with none is absent.
  """
  @spec list_for(%{claims: [integer()], sections: [integer()]}) :: %{citer() => [Citation.t()]}
  def list_for(%{claims: claims, sections: sections}) do
    from(c in Citation,
      where: c.claim_id in ^claims or c.section_id in ^sections,
      order_by: [asc: c.id]
    )
    |> Repo.all()
    |> Enum.group_by(&citer/1)
  end

  @doc """
  What these claims and sections cite that can be public: the ids of the
  cited claims and of the cited iNat observations, each once, in the order
  first cited. A citation of material contributes nothing: no material
  id, span or quote is ever in the result. It is the one public read of
  `citations` (`Oaks.Entries`).
  """
  @spec references(%{claims: [integer()], sections: [integer()]}) :: %{
          claims: [integer()],
          observations: [integer()]
        }
  def references(%{claims: claims, sections: sections}) do
    rows =
      from(c in Citation,
        where:
          (c.claim_id in ^claims or c.section_id in ^sections) and is_nil(c.material_id) and
            (not is_nil(c.cited_claim_id) or not is_nil(c.inat_observation_id)),
        order_by: [asc: c.id],
        select: {c.cited_claim_id, c.inat_observation_id}
      )
      |> Repo.all()

    %{
      claims: for({id, nil} <- rows, uniq: true, do: id),
      observations: for({nil, id} <- rows, uniq: true, do: id)
    }
  end

  @doc "The citations to a claim: what deleting it would remove, for its warning."
  @spec citing({:claim, integer()}) :: [Citation.t()]
  def citing({:claim, id}),
    do: from(c in Citation, where: c.cited_claim_id == ^id, order_by: [asc: c.id]) |> Repo.all()

  @doc "Whether anything cites a claim or a material."
  @spec cited?({:claim, integer()} | {:material, integer()}) :: boolean()
  def cited?({:claim, id}), do: Repo.exists?(from(c in Citation, where: c.cited_claim_id == ^id))
  def cited?({:material, id}), do: Repo.exists?(from(c in Citation, where: c.material_id == ^id))

  @doc """
  How many claims and sections cite a material: deleting it is refused
  while any do (`Oaks.Materials.delete_material/2`).
  """
  @spec citers({:material, integer()}) :: %{
          claims: non_neg_integer(),
          sections: non_neg_integer()
        }
  def citers({:material, id}) do
    from(c in Citation,
      where: c.material_id == ^id,
      select: %{
        claims: count(c.claim_id, :distinct),
        sections: count(c.section_id, :distinct)
      }
    )
    |> Repo.one()
  end

  @doc "How many citations there are."
  @spec count() :: non_neg_integer()
  def count, do: Repo.aggregate(Citation, :count)

  # -- Writing --

  @doc """
  Makes a citation: `attrs` names the citer (`claim_id` or `section_id`,
  an Oak Compendium claim or section) and what it cites (`cited_claim_id`,
  `material_id` or `inat_observation_id`). A passage of a material is given
  as its `quote` and a `hint`, where the browser thought it starts: the
  quote's occurrence nearest the hint is stored (`locate/3`), and a quote
  not in the text is refused. Citing the same thing twice returns the
  citation already made.
  """
  @spec create_citation(Scope.t() | nil, map()) :: {:ok, Citation.t()} | {:error, write_error()}
  def create_citation(scope, attrs) do
    attrs = Map.new(attrs, fn {k, v} -> {to_string(k), v} end)
    with :ok <- Scope.require_editor(scope), do: Repo.transact(fn -> cite(attrs) end)
  end

  defp cite(attrs) do
    with {:ok, citer} <- check_citer(attrs),
         :ok <- check_cited(attrs),
         {:ok, attrs} <- put_passage(attrs) do
      %Citation{} |> Citation.changeset(attrs) |> insert_once(citer)
    end
  end

  # The same citation twice is the one already made.
  defp insert_once(changeset, citer) do
    case changeset.valid? && existing(changeset) do
      %Citation{} = citation ->
        {:ok, citation}

      _ ->
        with {:ok, citation} <- Repo.insert(changeset) do
          touch(citer)
          {:ok, citation}
        end
    end
  end

  defp check_citer(attrs) do
    case {attrs["claim_id"], attrs["section_id"]} do
      {id, nil} when not is_nil(id) -> own_claim(id)
      {nil, id} when not is_nil(id) -> own_section(id)
      # None or both: the changeset says so.
      _ -> {:ok, nil}
    end
  end

  defp own_claim(id) do
    case Claims.get_claim(id) do
      nil ->
        {:error, :not_found}

      claim ->
        if Claims.oak_compendium?(claim),
          do: {:ok, {:claim, id}},
          else: {:error, :not_oak_compendium}
    end
  end

  defp own_section(id) do
    case Sections.get_section(id) do
      nil ->
        {:error, :not_found}

      section ->
        if Sections.oak_compendium?(section),
          do: {:ok, {:section, id}},
          else: {:error, :not_oak_compendium}
    end
  end

  # SQLite reports a missing foreign key row without naming it, which the
  # changeset can't map: the rows are checked first.
  defp check_cited(attrs) do
    cond do
      attrs["cited_claim_id"] && is_nil(Claims.get_claim(attrs["cited_claim_id"])) ->
        {:error, :not_found}

      attrs["material_id"] && is_nil(Materials.get_material(attrs["material_id"])) ->
        {:error, :not_found}

      true ->
        :ok
    end
  end

  # A passage given by its quote and a hint becomes its span.
  defp put_passage(%{"material_id" => id, "quote" => quote} = attrs)
       when not is_nil(id) and is_binary(quote) do
    material = Materials.get_material(id)

    case locate(material.text, quote, attrs["hint"] || 0) do
      {:ok, {start, length}} ->
        {:ok, Map.merge(attrs, %{"span_start" => start, "span_length" => length})}

      {:error, :not_found} ->
        {:error,
         %Citation{}
         |> Citation.changeset(attrs)
         |> Ecto.Changeset.add_error(:quote, "isn't in the material's text")}
    end
  end

  defp put_passage(attrs), do: {:ok, attrs}

  defp existing(changeset) do
    @keys
    |> Enum.reduce(from(c in Citation), fn key, query ->
      case Ecto.Changeset.get_field(changeset, key) do
        nil -> where(query, [c], is_nil(field(c, ^key)))
        value -> where(query, [c], field(c, ^key) == ^value)
      end
    end)
    |> Repo.one()
  end

  @doc "Removes a citation."
  @spec delete_citation(Scope.t() | nil, integer()) ::
          {:ok, Citation.t()} | {:error, write_error()}
  def delete_citation(scope, citation_id) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> uncite(citation_id) end)
  end

  defp uncite(citation_id) do
    with %Citation{} = citation <- Repo.get(Citation, citation_id) || {:error, :not_found},
         {:ok, citer} <- own_citer(citation),
         {:ok, citation} <- Repo.delete(citation) do
      touch(citer)
      {:ok, citation}
    end
  end

  defp own_citer(%Citation{claim_id: nil, section_id: id}), do: own_section(id)
  defp own_citer(%Citation{claim_id: id}), do: own_claim(id)

  @doc """
  Removes every citation to a claim, touching their citers: the first step
  of deleting it (`Oaks.Workbench.Editing.delete_claim/2`). Returns how
  many there were.
  """
  @spec delete_citations_of(Scope.t() | nil, {:claim, integer()}) ::
          {:ok, non_neg_integer()} | {:error, :unauthorized}
  def delete_citations_of(scope, {:claim, id} = cited) do
    with :ok <- Scope.require_editor(scope) do
      Repo.transact(fn ->
        citations = citing(cited)
        {count, _} = Repo.delete_all(from(c in Citation, where: c.cited_claim_id == ^id))
        citations |> Enum.map(&citer/1) |> Enum.uniq() |> Enum.each(&touch/1)
        {:ok, count}
      end)
    end
  end

  defp citer(%Citation{claim_id: nil, section_id: id}), do: {:section, id}
  defp citer(%Citation{claim_id: id}), do: {:claim, id}

  defp touch(nil), do: :ok
  defp touch({:claim, id}), do: Claims.touch(id)
  defp touch({:section, id}), do: Sections.touch(id)

  # -- Passages --

  @doc """
  Finds `quote` in a material's `text`, choosing the occurrence that
  starts nearest `hint` (a codepoint offset; the browser's may be off, as
  its selection counts UTF-16 units). Returns its start and length in
  codepoints, which `substr(text, start + 1, length)` in SQLite slices back
  to the quote; an empty quote, or one not in the text, is `:not_found`.
  Byte offsets from `:binary.matches/2` are converted by counting the
  prefix's codepoints, never with `String.length/1`, which counts
  graphemes.
  """
  @spec locate(String.t(), String.t(), integer()) ::
          {:ok, {non_neg_integer(), pos_integer()}} | {:error, :not_found}
  def locate(_text, "", _hint), do: {:error, :not_found}

  def locate(text, quote, hint) do
    case :binary.matches(text, quote) do
      [] ->
        {:error, :not_found}

      matches ->
        start =
          matches
          |> Enum.map(fn {byte, _length} -> codepoints(binary_part(text, 0, byte)) end)
          |> Enum.min_by(&abs(&1 - hint))

        {:ok, {start, codepoints(quote)}}
    end
  end

  defp codepoints(text), do: text |> String.codepoints() |> length()
end
