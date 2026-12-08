defmodule Oaks.Workbench.Editing do
  @moduledoc """
  The workbench's writes that span contexts, each in one transaction
  (docs/facts-expansion/workbench-v1-step2.md, sections 0 and 2): citing
  into a conclusion or section, using a source's claim, deleting a claim
  with the citations to it, and making a section from a material item.

  It calls `Oaks.Claims`, `Oaks.Sections`, `Oaks.Citations`,
  `Oaks.Materials` and `Oaks.Species`; none of them calls it. Each takes
  the scope first and passes it on, so every context write checks it too.
  """

  alias Oaks.Accounts.Scope
  alias Oaks.Citations
  alias Oaks.Citations.Citation
  alias Oaks.Claims
  alias Oaks.Claims.{Claim, ClaimValue}
  alias Oaks.Materials
  alias Oaks.Repo
  alias Oaks.Sections
  alias Oaks.Sections.Section
  alias Oaks.Species

  @typedoc """
  Where a citation goes: an Oak Compendium claim or section, or a species'
  character whose conclusion is made by this first write.
  """
  @type target :: {:claim, integer()} | {:section, integer()} | {:character, integer(), integer()}

  @typedoc """
  What a citation cites: a claim of any source, a material item whole, a
  passage of one (its quote, and where the browser thought it starts, in
  codepoints) or an iNat observation.
  """
  @type cited ::
          {:claim, integer()}
          | {:material, integer()}
          | {:passage, integer(), String.t(), integer()}
          | {:observation, integer()}

  @doc """
  The options the values writes in `Oaks.Claims` take for a species: its
  parents when it is a hybrid with both, which a relative value must name.
  `Claims` can't read species, so the workbench passes them.
  """
  @spec value_opts(integer()) :: Claims.value_opts()
  def value_opts(species_id) do
    case Species.get_species(species_id) do
      %{is_hybrid: true, parent1_id: p1, parent2_id: p2} when not is_nil(p1) and not is_nil(p2) ->
        [parents: [p1, p2]]

      _ ->
        [parents: []]
    end
  end

  @doc "Cites `cited` into `target`, making the conclusion if the target is a character."
  @spec cite(Scope.t() | nil, target(), cited()) ::
          {:ok, Citation.t()} | {:error, Citations.write_error() | :no_oak_compendium}
  def cite(scope, target, cited) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> cite_into(scope, target, cited) end)
  end

  defp cite_into(scope, target, cited) do
    with {:ok, citer} <- citer(scope, target),
         do: Citations.create_citation(scope, Map.merge(citer, cited_attrs(cited)))
  end

  defp citer(scope, {:character, species_id, character_id}) do
    with {:ok, claim} <- Claims.ensure_conclusion(scope, species_id, character_id),
         do: {:ok, %{claim_id: claim.id}}
  end

  defp citer(_scope, {:claim, id}), do: {:ok, %{claim_id: id}}
  defp citer(_scope, {:section, id}), do: {:ok, %{section_id: id}}

  defp cited_attrs({:claim, id}), do: %{cited_claim_id: id}
  defp cited_attrs({:material, id}), do: %{material_id: id}

  defp cited_attrs({:passage, id, quote, hint}),
    do: %{material_id: id, quote: quote, hint: hint}

  defp cited_attrs({:observation, id}), do: %{inat_observation_id: id}

  @doc """
  Uses a source's claim on a species' character: copies its values and
  their tags into Oak Compendium's conclusion (made if there is none) and
  cites the claim. Terms are added where the conclusion hasn't them yet;
  anything else (a measure, a relative value, or terms where the
  conclusion holds a measure) replaces the conclusion's values. A claim
  with no parsed values can only be cited (`{:error, :no_values}`).
  """
  @spec use_claim(Scope.t() | nil, integer(), integer(), integer()) ::
          {:ok, Claim.t()}
          | {:error, :no_values | :no_oak_compendium | Citations.write_error()}
  def use_claim(scope, species_id, character_id, claim_id) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> use_source_claim(scope, species_id, character_id, claim_id) end)
  end

  defp use_source_claim(scope, species_id, character_id, claim_id) do
    with {:ok, source_claim} <- source_claim(claim_id, species_id, character_id),
         {:ok, conclusion} <- Claims.ensure_conclusion(scope, species_id, character_id),
         :ok <- copy_values(scope, conclusion, source_claim, value_opts(species_id)),
         {:ok, _citation} <-
           Citations.create_citation(scope, %{
             claim_id: conclusion.id,
             cited_claim_id: source_claim.id
           }) do
      {:ok, Claims.get_claim(conclusion.id)}
    end
  end

  defp source_claim(claim_id, species_id, character_id) do
    case Claims.get_claim(claim_id) do
      %Claim{species_id: ^species_id, character_id: ^character_id, values: []} ->
        {:error, :no_values}

      %Claim{species_id: ^species_id, character_id: ^character_id} = claim ->
        {:ok, claim}

      _ ->
        {:error, :not_found}
    end
  end

  defp copy_values(scope, conclusion, source_claim, opts) do
    if all_terms?(conclusion.values) and all_terms?(source_claim.values),
      do: add_terms(scope, conclusion, source_claim.values, opts),
      else: replace(scope, conclusion, source_claim.values, opts)
  end

  defp all_terms?(values), do: Enum.all?(values, &(&1.kind == "term"))

  defp add_terms(scope, conclusion, values, opts) do
    have = MapSet.new(conclusion.values, & &1.term_id)

    values
    |> Enum.reject(&(&1.term_id in have))
    |> Enum.reduce_while(:ok, fn value, :ok ->
      with {:ok, added} <- Claims.add_value(scope, conclusion.id, value_attrs(value), opts),
           :ok <- add_tags(scope, added.id, value.tags) do
        {:cont, :ok}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp add_tags(scope, value_id, tags) do
    Enum.reduce_while(tags, :ok, fn tag, :ok ->
      case Claims.add_tag(scope, value_id, tag.tag) do
        {:ok, _tag} -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp replace(scope, conclusion, values, opts) do
    attrs =
      Enum.map(values, &Map.put(value_attrs(&1), :tags, Enum.map(&1.tags, fn t -> t.tag end)))

    with {:ok, _values} <- Claims.replace_values(scope, conclusion.id, attrs, opts), do: :ok
  end

  defp value_attrs(%ClaimValue{} = value) do
    Map.take(value, [:kind, :term_id, :unit, :relation, :relative_to_id | ClaimValue.numbers()])
  end

  @doc """
  Deletes a claim of any source: first the citations to it (Jeff's
  conclusions and sections citing it; the workbench's confirm names them,
  `Citations.citing/1`), then the claim, whose values, tags and own
  citations go with it. A cited claim's delete is warned, not blocked.
  """
  @spec delete_claim(Scope.t() | nil, integer()) ::
          {:ok, Claim.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def delete_claim(scope, claim_id) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> delete_cited_claim(scope, claim_id) end)
  end

  defp delete_cited_claim(scope, claim_id) do
    with {:ok, _count} <- Citations.delete_citations_of(scope, {:claim, claim_id}),
         do: Claims.delete_claim(scope, claim_id)
  end

  @doc """
  Makes an Oak Compendium section about `subject` from a material item:
  its text, provenance `from_material`, citing the item whole.
  """
  @spec section_from_material(Scope.t() | nil, Sections.subject(), integer()) ::
          {:ok, Section.t()} | {:error, Sections.write_error()}
  def section_from_material(scope, subject, material_id) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> material_section(scope, subject, material_id) end)
  end

  defp material_section(scope, subject, material_id) do
    with %{text: text} <- Materials.get_material(material_id) || {:error, :not_found},
         {:ok, section} <-
           Sections.create_section(scope, subject, %{text: text, provenance: "from_material"}),
         {:ok, _citation} <-
           Citations.create_citation(scope, %{section_id: section.id, material_id: material_id}) do
      {:ok, Sections.get_section(section.id)}
    end
  end
end
