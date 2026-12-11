defmodule Oaks.Workbench.Traits do
  @moduledoc """
  The trait editor's read model: for a species' character, Oak
  Compendium's conclusion with its values and tags, the property's terms,
  a hybrid's parents and their conclusions, the conclusion's citations as
  chips, and Jeff's view over time. It reads the loaded workspace
  (`Oaks.Workbench.species_workspace/1`, kept fresh by
  `Oaks.Workbench.reload/2`), adding only the property's terms and the
  parents' conclusions.
  """

  alias Oaks.Citations
  alias Oaks.Citations.Citation
  alias Oaks.Claims
  alias Oaks.Sections.Kinds
  alias Oaks.Vocabulary
  alias Oaks.Workbench

  @typedoc "A citation as a chip: what it cites, in a line."
  @type chip :: %{
          id: integer(),
          kind: :claim | :material | :observation,
          label: String.t(),
          text: String.t() | nil,
          url: String.t() | nil
        }

  @doc """
  The editor for a character row of a species workspace:

    * `target`, what a citation goes into: `claim:<id>` once the
      conclusion exists, `character:<key>` before (its first write makes
      it); `dom_id`, the stable base of its fields' ids;
    * `conclusion`, its claim item or nil, and `values`, each value with
      its text and tags;
    * `terms`, the property's terms in order, and `unit`, the character's;
    * `parents`, a hybrid's two parents (id and name) when both are known,
      and `parent_conclusions`, what Oak Compendium concludes for each;
    * `citations`, the conclusion's, as chips;
    * `over_time`, `view_over_time/2`.
  """
  @spec editor(map(), Workbench.outline_row()) :: map()
  def editor(workspace, %{type: :character, item: character} = row) do
    conclusion = conclusion(workspace, row)

    workspace
    |> values_editor(row, conclusion)
    |> Map.merge(%{
      target: if(conclusion, do: "claim:#{conclusion.claim.id}", else: "character:#{row.key}"),
      # Stable across the first write, which makes the conclusion and so
      # changes the target: the field being typed in keeps its focus.
      dom_id: "conclusion-#{row.key}",
      conclusion: conclusion,
      parent_conclusions: parent_conclusions(parents(workspace.species), character),
      citations: chips(workspace, conclusion),
      over_time: view_over_time(workspace, row)
    })
  end

  @doc """
  A source's claim's editor (its words and the rest are its claim item's;
  its values as `editor/2`'s), or nil when the claim isn't a trait of this
  workspace's species.
  """
  @spec claim_editor(map(), integer()) :: map() | nil
  def claim_editor(workspace, claim_id) do
    with %{place: {:character, key}} = item <-
           Enum.find(workspace.claims, &(&1.claim.id == claim_id)),
         %{} = row <- Enum.find(workspace.outline, &(&1.type == :character and &1.key == key)) do
      workspace
      |> values_editor(row, item)
      |> Map.merge(%{target: "claim:#{claim_id}", dom_id: "claim-#{claim_id}", item: item})
    else
      _ -> nil
    end
  end

  # What editing a claim's values takes: the character, its property's
  # kind, terms and unit, the values with their text, and a hybrid's
  # parents.
  defp values_editor(workspace, %{item: character} = row, item) do
    parents = parents(workspace.species)
    names = Map.new(parents, &{&1.id, &1.name})
    values = if item, do: item.claim.values, else: []
    terms = Vocabulary.list_terms(character.property_id)
    term_map = Map.new(terms, &{&1.id, &1})

    %{
      row: row,
      character: character,
      kind: character.property.kind,
      unit: Vocabulary.unit(character),
      values: Enum.map(values, &%{value: &1, text: Workbench.value_label(&1, term_map, names)}),
      terms: terms,
      parents: parents
    }
  end

  defp conclusion(workspace, row) do
    Enum.find(
      workspace.claims,
      &(&1.source.kind == "oak_compendium" and &1.place == {:character, row.key})
    )
  end

  # A hybrid's parents, when both are known: what its relative values name.
  defp parents(%{is_hybrid: true, parent1: %{} = p1, parent2: %{} = p2}),
    do: [%{id: p1.id, name: p1.scientific_name}, %{id: p2.id, name: p2.scientific_name}]

  defp parents(_species), do: []

  defp parent_conclusions(parents, character) do
    for parent <- parents do
      shown =
        case Claims.get_conclusion(parent.id, character.id) do
          nil ->
            nil

          %{values: []} ->
            nil

          claim ->
            terms = claim.values |> Enum.map(& &1.term_id) |> Enum.reject(&is_nil/1)
            term_map = Vocabulary.get_terms(terms)
            Enum.map_join(claim.values, "; ", &Workbench.value_text(&1, term_map, %{}))
        end

      Map.put(parent, :shown, shown)
    end
  end

  @doc "A conclusion's citations as chips, in the order they were made."
  @spec chips(map(), Workbench.claim_item() | nil) :: [chip()]
  def chips(_workspace, nil), do: []

  def chips(workspace, conclusion),
    do: citation_chips(workspace, Map.get(workspace.citations, conclusion.claim.id, []))

  @doc """
  Citations as chips, from what the workspace has loaded: a conclusion's
  or a section's (a taxon's workspace has no claims, so a claim it cites
  is named by id), alphabetically by label.
  """
  @spec citation_chips(map(), [Citation.t()]) :: [chip()]
  def citation_chips(workspace, citations) do
    citations
    |> Enum.map(&chip(workspace, &1))
    |> Enum.sort_by(&{String.downcase(&1.label), &1.id})
  end

  defp chip(workspace, %Citation{cited_claim_id: id} = c) when not is_nil(id) do
    case Enum.find(Map.get(workspace, :claims, []), &(&1.claim.id == id)) do
      nil -> %{id: c.id, kind: :claim, label: "claim ##{id}", text: nil, url: nil}
      item -> %{id: c.id, kind: :claim, label: item.source.name, text: item.shown, url: nil}
    end
  end

  defp chip(workspace, %Citation{material_id: id} = c) when not is_nil(id) do
    material = find_material(workspace, id)
    key = (material && material.external_key) || "##{id}"
    date = material && material.written_on

    %{
      id: c.id,
      kind: :material,
      label: Enum.join(Enum.reject([key, date && Date.to_iso8601(date)], &is_nil/1), " · "),
      text: c.quote,
      url: nil
    }
  end

  defp chip(_workspace, %Citation{inat_observation_id: n} = c) do
    %{
      id: c.id,
      kind: :observation,
      label: "observation #{n}",
      text: nil,
      url: "https://www.inaturalist.org/observations/#{n}"
    }
  end

  defp find_material(workspace, id) do
    Enum.find_value(workspace.material, fn item ->
      Enum.find([item.material | item.duplicates], &(&1.id == id))
    end)
  end

  @doc """
  What deleting a claim would take with it, for its inline warning: how
  many values and citations of its own it has, and what cites it (each
  citer as a line: a conclusion by its character's label, a section by
  its kind's label, `Oaks.Sections.Kinds.label/1`).
  """
  @spec delete_warning(map(), integer()) :: %{
          values: non_neg_integer(),
          citations: non_neg_integer(),
          cited_by: [String.t()]
        }
  def delete_warning(workspace, claim_id) do
    item = Enum.find(workspace.claims, &(&1.claim.id == claim_id))
    labels = Map.new(workspace.outline, &{{&1.type, &1.key}, &1.label})

    %{
      values: if(item, do: length(item.claim.values), else: 0),
      citations: workspace.citations |> Map.get(claim_id, []) |> length(),
      cited_by:
        for citation <- Citations.citing({:claim, claim_id}) do
          citer_label(workspace, citation, labels)
        end
    }
  end

  defp citer_label(workspace, %Citation{claim_id: nil, section_id: id}, _labels) do
    case Enum.find(workspace.sections, &(&1.id == id)) do
      nil -> "a section (##{id})"
      section -> "the section “#{Kinds.label(section.kind)}”"
    end
  end

  defp citer_label(workspace, %Citation{claim_id: id}, labels) do
    case Enum.find(workspace.claims, &(&1.claim.id == id)) do
      %{place: place} when not is_nil(place) -> "the conclusion on #{labels[place] || "a trait"}"
      _ -> "a conclusion on another species"
    end
  end

  @doc """
  Jeff's view over time for a character: his research source's claims on
  it, by stated date (undated last), and his material linked to it, by the
  date it was written (undated last), oldest first. From the loaded
  workspace: nothing new is fetched.
  """
  @spec view_over_time(map(), Workbench.outline_row()) :: %{
          claims: [Workbench.claim_item()],
          material: [Workbench.material_item()]
        }
  def view_over_time(workspace, row) do
    place = {:character, row.key}

    %{
      claims:
        workspace.claims
        |> Enum.filter(&(&1.source.kind == "jeff_research" and &1.place == place))
        |> Enum.sort_by(&dated(&1.claim.stated_date)),
      material:
        workspace.material
        |> Enum.filter(&(place in &1.places))
        |> Enum.sort_by(&dated(&1.material.written_on))
    }
  end

  # Oldest first, undated last.
  defp dated(nil), do: {1, nil}
  defp dated(date), do: {0, Date.to_gregorian_days(date)}
end
