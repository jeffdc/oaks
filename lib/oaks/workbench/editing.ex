defmodule Oaks.Workbench.Editing do
  @moduledoc """
  The workbench's writes that span contexts, each in one transaction:
  citing into a conclusion or section, saving a section's text with the
  citations of what was inserted into it, using a source's claim, extracting a
  source's words into its claim, deleting a claim with the citations to
  it, and adding a material item's text or a passage of a taxon's site
  text to a section.

  It calls `Oaks.Claims`, `Oaks.Sections`, `Oaks.Citations`,
  `Oaks.Materials`, `Oaks.Species` and `Oaks.Taxonomy`; none of them calls
  it. Each takes the scope first and passes it on, so every context write
  checks it too.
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
  alias Oaks.Taxonomy
  alias Oaks.Taxonomy.Taxon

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

  @doc """
  Runs `fun` on a claim in one transaction: the claim named by id, or Oak
  Compendium's conclusion on a species' character, made by this first
  write. If `fun` fails, nothing is kept, the new conclusion included.
  """
  @spec on_claim(
          Scope.t() | nil,
          {:claim, integer()} | {:character, integer(), integer()},
          (Claim.t() -> {:ok, term()} | {:error, term()})
        ) :: {:ok, term()} | {:error, term()}
  def on_claim(scope, target, fun) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> run_on_claim(scope, target, fun) end)
  end

  defp run_on_claim(scope, target, fun),
    do: with({:ok, claim} <- claim(scope, target), do: fun.(claim))

  defp claim(scope, {:character, species_id, character_id}),
    do: Claims.ensure_conclusion(scope, species_id, character_id)

  defp claim(_scope, {:claim, id}) do
    case Claims.get_claim(id) do
      nil -> {:error, :not_found}
      claim -> {:ok, claim}
    end
  end

  @doc "Cites `cited` into `target`, making the conclusion if the target is a character."
  @spec cite(Scope.t() | nil, target(), cited()) ::
          {:ok, Citation.t()} | {:error, Citations.write_error() | :no_oak_compendium}
  def cite(scope, target, cited) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> cite_into(scope, target, cited) end)
  end

  @typedoc """
  Text the workbench put into a section's field (a claim's trait and
  value, or a line of a draft from traits) that the section cites once
  the text is saved: the claim, the text, and whether it came from a
  draft.
  """
  @type inserted :: %{claim_id: integer(), text: String.t(), draft: boolean()}

  @doc """
  Saves a section's text as typed (`Sections.update_text/4`, under the
  same lock) and, in the same transaction, cites what the saved text holds
  of `inserted`: the section cites each held one's claim (once: a claim it
  cites already isn't cited again) and, when any came from a draft, is
  flagged agent text, since the drafted words aren't Jeff's. Text inserted
  but never saved (deleted first, a save refused, the tab closed) cites
  nothing. Returns the section and the held ones; the rest may come in a
  later save.
  """
  @spec save_section_text(Scope.t() | nil, integer(), String.t(), integer(), [inserted()]) ::
          {:ok, {Section.t(), [inserted()]}}
          | {:error, :stale | Citations.write_error() | Sections.write_error()}
  def save_section_text(scope, section_id, text, lock_version, inserted) do
    with :ok <- Scope.require_editor(scope),
         do:
           Repo.transact(fn ->
             save_and_cite(scope, section_id, text, lock_version, inserted)
           end)
  end

  defp save_and_cite(scope, section_id, text, lock_version, inserted) do
    with {:ok, saved} <- Sections.update_text(scope, section_id, text, lock_version) do
      held = Enum.filter(inserted, &String.contains?(saved.text, &1.text))

      with :ok <- cite_claims(scope, section_id, held),
           {:ok, section} <- flag_drafted(scope, saved, held),
           do: {:ok, {section, held}}
    end
  end

  defp cite_claims(scope, section_id, held) do
    held
    |> Enum.map(& &1.claim_id)
    |> Enum.uniq()
    |> Enum.reduce_while(:ok, fn id, :ok ->
      case cite_into(scope, {:section, section_id}, {:claim, id}) do
        {:ok, _citation} -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp flag_drafted(scope, saved, held) do
    if Enum.any?(held, & &1.draft),
      do: Sections.set_agent_text(scope, saved.id, true),
      else: {:ok, saved}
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
  Extracts a source's words (selected in its description, `species_sources`)
  into its claim on a species' character: a new claim with those words,
  or, when the source already has one there, the words added to its own
  after a semicolon. Its values are then chosen on the claim. Oak Compendium's
  text isn't extracted: its claims are conclusions.
  """
  @spec extract(Scope.t() | nil, integer(), integer(), integer(), String.t()) ::
          {:ok, Claim.t()} | {:error, :unauthorized | :not_found | Ecto.Changeset.t()}
  def extract(scope, species_id, source_id, character_id, words) do
    with :ok <- Scope.require_editor(scope),
         do:
           Repo.transact(fn ->
             extract_words(scope, species_id, source_id, character_id, words)
           end)
  end

  defp extract_words(scope, species_id, source_id, character_id, words) do
    words = String.trim(words)

    case Claims.get_source_claim(source_id, species_id, character_id) do
      nil ->
        Claims.create_claim(scope, %{
          source_id: source_id,
          species_id: species_id,
          kind: "trait",
          character_id: character_id,
          value_as_written: words
        })

      claim ->
        Claims.update_claim(scope, claim.id, %{
          value_as_written: claim.value_as_written <> "; " <> words
        })
    end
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
  Adds a material item's text to `subject`'s Oak Compendium section of
  `kind`: at its end, after a blank line, or as a new section of that kind with
  provenance `from_material` when the subject has none. The section cites
  the item whole, unless it already does.
  """
  @spec section_from_material(Scope.t() | nil, Sections.subject(), integer(), String.t()) ::
          {:ok, Section.t()} | {:error, :stale | Sections.write_error()}
  def section_from_material(scope, subject, material_id, kind) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> material_section(scope, subject, material_id, kind) end)
  end

  defp material_section(scope, subject, material_id, kind) do
    with %{text: text} <- Materials.get_material(material_id) || {:error, :not_found},
         {:ok, section} <-
           add_to_section(scope, subject, kind, text, %{provenance: "from_material"}),
         {:ok, _citation} <- cite_once(scope, section, material_id) do
      {:ok, Sections.get_section(section.id)}
    end
  end

  # The text at the end of the subject's section of `kind`, or a new
  # section of it made with `attrs`.
  defp add_to_section(scope, subject, kind, text, attrs) do
    case Enum.find(Sections.list_for(subject), &(&1.kind == kind)) do
      nil -> Sections.create_section(scope, subject, Map.merge(attrs, %{kind: kind, text: text}))
      section -> Sections.append_text(scope, section.id, text)
    end
  end

  # A section adding the same item's text again cites it once.
  defp cite_once(scope, section, material_id) do
    cited =
      %{claims: [], sections: [section.id]}
      |> Citations.list_for()
      |> Map.get({:section, section.id}, [])
      |> Enum.any?(&(&1.material_id == material_id and is_nil(&1.span_start)))

    if cited,
      do: {:ok, :already},
      else: Citations.create_citation(scope, %{section_id: section.id, material_id: material_id})
  end

  @doc """
  Adds a passage of a taxon's site text (`content`), verbatim but for the
  whitespace around it, to the taxon's `overview` section: at its end,
  after a blank line, or as the overview with provenance
  `site_text_2026_11` when the taxon has none.
  Either way the section is flagged as agent text, as the 2026-11 load's
  sections are, since it now holds site text. The passage must be
  in the saved text; `content:` in `opts` saves the text first, in the same
  transaction, so a passage of edits not yet saved is found. Refused with
  `{:error, :not_in_content}` (nothing saved) otherwise. The passage stays
  in the text.
  """
  @spec section_from_content(Scope.t() | nil, integer(), String.t(), keyword()) ::
          {:ok, Section.t()} | {:error, :not_in_content | Sections.write_error()}
  def section_from_content(scope, taxon_id, passage, opts \\ []) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> content_section(scope, taxon_id, passage, opts) end)
  end

  defp content_section(scope, taxon_id, passage, opts) do
    with %Taxon{} = taxon <- Taxonomy.get_taxon_by_id(taxon_id) || {:error, :not_found},
         {:ok, taxon} <- save_content(scope, taxon, opts[:content]),
         {:ok, text} <- passage_in(taxon.content, passage),
         {:ok, section} <-
           add_to_section(scope, {:taxon, taxon.id}, "overview", text, %{
             provenance: "site_text_2026_11"
           }) do
      Sections.set_agent_text(scope, section.id, true)
    end
  end

  defp save_content(_scope, taxon, nil), do: {:ok, taxon}

  defp save_content(scope, taxon, content),
    do: Taxonomy.update_taxon(scope, taxon, %{"content" => content})

  # The passage, trimmed, when the text holds it; line ends compared as
  # `\n`, since a browser's textarea gives them so whatever was saved.
  defp passage_in(content, passage) when is_binary(content) and is_binary(passage) do
    passage = passage |> unix_lines() |> String.trim()

    if passage != "" and String.contains?(unix_lines(content), passage),
      do: {:ok, passage},
      else: {:error, :not_in_content}
  end

  defp passage_in(_content, _passage), do: {:error, :not_in_content}

  defp unix_lines(text), do: String.replace(text, "\r\n", "\n")
end
