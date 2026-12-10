defmodule Oaks.Workbench.Writing do
  @moduledoc """
  The writing view's read models (wireframe frame F;
  docs/facts-expansion/workbench-v1-step2.md, section 4): a species' or
  taxon's sections as a list and the open one's editor, the species' fact
  sheet, and the pinboard's pins. Everything is read from the loaded
  workspace (`Oaks.Workbench.species_workspace/1` or `taxon_workspace/1`,
  kept fresh by `Oaks.Workbench.reload/2`); nothing new is fetched.
  """

  alias Oaks.Sections.{Kinds, Section}
  alias Oaks.Workbench
  alias Oaks.Workbench.Traits

  @typedoc """
  A section in the sections list: the section, its label (its kind's), its
  first line and how many citations it has.
  """
  @type section_item :: %{
          section: Section.t(),
          label: String.t(),
          first_line: String.t(),
          citations: non_neg_integer()
        }

  @typedoc """
  A row of the fact sheet: one character, with any claim (or, narrowed to
  a section's kind, with none: `empty`). Its title (the navigator's) and
  label (the character's own, which a value inserted into a section's text
  is named by); Oak Compendium's conclusion and its citations as chips
  when there is one; the other sources' claims, also grouped by value; and
  the material linked to the character.
  """
  @type sheet_row :: %{
          key: String.t(),
          title: String.t(),
          label: String.t(),
          empty: boolean(),
          conclusion: Workbench.claim_item() | nil,
          chips: [Traits.chip()],
          sources: [Workbench.claim_item()],
          groups: [Workbench.claim_group()],
          material: [Workbench.material_item()]
        }

  @typedoc "A resolved pin: its ref as the browser keeps it, its kind and what it pins."
  @type pin :: %{
          ref: String.t(),
          kind: :claim | :material | :description | :section,
          item: map(),
          title: String.t() | nil
        }

  @provenances %{
    "typed" => "typed",
    "from_material" => "from material",
    "imported" => "imported",
    "site_text_2026_11" => "site text, 2026-11",
    "agent_assembled" => "assembled by an agent"
  }

  @max_pins 50

  # -- Sections --

  @doc "The workspace's sections in order, as the sections list shows them."
  @spec sections(map()) :: [section_item()]
  def sections(workspace), do: Enum.map(workspace.sections, &section_item(workspace, &1))

  @doc """
  The kinds of section the workspace's species or taxon can still have, in
  order: its subject's kinds (`Kinds.for_subject/1`) it has none of yet.
  """
  @spec addable_kinds(map()) :: [Kinds.t()]
  def addable_kinds(%{subject: {subject, _id}, sections: sections}) do
    have = MapSet.new(sections, & &1.kind)
    subject |> Kinds.for_subject() |> Enum.reject(&MapSet.member?(have, &1.key))
  end

  @doc """
  The kind of section a material item's text is offered to first: the
  kind of the first trait it is placed at that has one (`Kinds.for_trait/1`),
  else `notes`.

      iex> Oaks.Workbench.Writing.material_kind(%{places: [{:part, "plant"}, {:part, "acorn.cup"}]})
      "fruits"

      iex> Oaks.Workbench.Writing.material_kind(%{places: []})
      "notes"
  """
  @spec material_kind(%{places: [Oaks.Workbench.Fields.place()]}) :: Kinds.key()
  def material_kind(%{places: places}) do
    Enum.find_value(places, "notes", fn
      {type, key} when type in [:part, :character] -> Kinds.for_trait(key)
      _entry -> nil
    end)
  end

  defp section_item(workspace, section) do
    %{
      section: section,
      label: Workbench.section_label(section),
      first_line: first_line(section.text),
      citations: workspace.section_citations |> Map.get(section.id, []) |> length()
    }
  end

  defp first_line(text) do
    text
    |> String.split("\n", trim: true)
    |> Enum.find("", &(String.trim(&1) != ""))
    |> String.trim()
  end

  @doc """
  The open section's editor, or nil when `section_id` isn't one of the
  workspace's: its list item, how it came in, its citations as chips, and
  how many lines a draft from traits would make (`draft/2`; nil for a kind
  that doesn't draft, or a taxon's).
  """
  @spec section_editor(map(), integer() | nil) :: map() | nil
  def section_editor(workspace, section_id) do
    case Enum.find(workspace.sections, &(&1.id == section_id)) do
      nil ->
        nil

      section ->
        citations = Map.get(workspace.section_citations, section.id, [])

        workspace
        |> section_item(section)
        |> Map.merge(%{
          target: "section:#{section.id}",
          provenance: provenance_label(section.provenance),
          chips: Traits.citation_chips(workspace, citations),
          drafts:
            if(Map.has_key?(workspace, :claims) and drafts?(section.kind),
              do: length(draft(workspace, section.kind))
            )
        })
    end
  end

  @doc """
  How a section came in, as the editor says it.

      iex> Oaks.Workbench.Writing.provenance_label("site_text_2026_11")
      "site text, 2026-11"
  """
  @spec provenance_label(String.t()) :: String.t()
  def provenance_label(provenance), do: Map.get(@provenances, provenance, provenance)

  # -- The fact sheet --

  @typedoc """
  The fact sheet: its rows, how many of its characters have nothing, and
  the kind it is narrowed to (nil: every trait).
  """
  @type sheet :: %{rows: [sheet_row()], empty: non_neg_integer(), kind: Kinds.t() | nil}

  @doc """
  A species' fact sheet: one row per character with any claim, in the
  navigator's order, Oak Compendium's conclusion first and the sources'
  claims where it has none; and how many characters have nothing.

  Narrowed to a section's kind (`sheet_kind/1`), it has a row for every
  character of the kind (`Kinds.traits?/2`), those with nothing too, so
  the gaps show; a kind with no traits has none.
  """
  @spec fact_sheet(map(), Kinds.key() | nil) :: sheet()
  def fact_sheet(workspace, kind \\ nil) do
    by_place = Enum.group_by(workspace.claims, & &1.place)
    characters = Enum.filter(workspace.outline, &(&1.type == :character))
    claims = &Map.get(by_place, {:character, &1.key}, [])

    case sheet_kind(kind) do
      nil ->
        rows =
          for row <- characters,
              found = claims.(row),
              found != [],
              do: sheet_row(workspace, row, found)

        %{rows: rows, empty: length(characters) - length(rows), kind: nil}

      kind ->
        rows =
          for row <- characters,
              Kinds.traits?(kind.key, row.key),
              do: sheet_row(workspace, row, claims.(row))

        %{rows: rows, empty: Enum.count(rows, & &1.empty), kind: kind}
    end
  end

  @doc """
  The kind the fact sheet narrows to for a section of kind `key`: the kind,
  or nil for none open and for `notes`, which has every trait.

      iex> Oaks.Workbench.Writing.sheet_kind("bark").label
      "Bark"

      iex> Oaks.Workbench.Writing.sheet_kind("notes")
      nil
  """
  @spec sheet_kind(Kinds.key() | nil) :: Kinds.t() | nil
  def sheet_kind(key) do
    case Kinds.get(key) do
      %{traits: :all} -> nil
      kind -> kind
    end
  end

  defp sheet_row(workspace, row, claims) do
    {own, others} = Enum.split_with(claims, &(&1.source.kind == "oak_compendium"))
    conclusion = List.first(own)
    place = {:character, row.key}

    %{
      key: row.key,
      title: Workbench.row_title(row),
      label: row.label,
      empty: claims == [],
      conclusion: conclusion,
      chips: Traits.chips(workspace, conclusion),
      sources: others,
      groups: Workbench.group_claims(others),
      material: Enum.filter(workspace.material, &(place in &1.places))
    }
  end

  @doc """
  The text a claim inserts into a section's text at the cursor: the
  trait's name (its character's label, which names its part) and the value
  the fact sheet shows for the claim, on one line (docs/facts-expansion/
  section-kinds-plan.md, "Insert at the cursor"); nil for a conclusion with
  no value yet.

      iex> Oaks.Workbench.Writing.insert_text("leaf length", %{
      ...>   claim: %{values: [%{}], value_as_written: nil},
      ...>   shown: "10–20 cm"
      ...> })
      "leaf length 10–20 cm"

      iex> Oaks.Workbench.Writing.insert_text("leaf shape", %{
      ...>   claim: %{values: [], value_as_written: "obovate;\\n  elliptic "},
      ...>   shown: "obovate;\\n  elliptic "
      ...> })
      "leaf shape obovate; elliptic"

      iex> Oaks.Workbench.Writing.insert_text("leaf shape", %{
      ...>   claim: %{values: [], value_as_written: nil},
      ...>   shown: "no value yet"
      ...> })
      nil
  """
  @spec insert_text(String.t(), Workbench.claim_item() | map()) :: String.t() | nil
  def insert_text(_label, %{claim: %{values: [], value_as_written: written}})
      when written in [nil, ""],
      do: nil

  def insert_text(label, %{shown: shown}),
    do: String.trim(label <> " " <> String.replace(shown, ~r/\s+/u, " "))

  @doc """
  The text the species' claim `claim_id` inserts into a section's text
  (`insert_text/2`), named by its character's label; nil when the
  workspace has no such claim on a character, or it says nothing yet.
  """
  @spec insert_text_for(map(), integer()) :: String.t() | nil
  def insert_text_for(workspace, claim_id) do
    with %{place: {:character, key}} = item <-
           Enum.find(Map.get(workspace, :claims, []), &(&1.claim.id == claim_id)),
         %{label: label} <-
           Enum.find(workspace.outline, &(&1.type == :character and &1.key == key)) do
      insert_text(label, item)
    else
      _ -> nil
    end
  end

  @doc """
  A draft from traits for a section of kind `key` (docs/facts-expansion/
  section-kinds-plan.md, "Draft from traits"): one line per Oak
  Compendium conclusion with a value on the kind's traits, in the
  navigator's order (`draft_line/1`), each with the claim it cites. Only
  conclusions, never sources' claims; none for a kind with no traits of
  its own to draft from (notes, which has every trait, range and
  overview).
  """
  @spec draft(map(), Kinds.key()) :: [%{claim_id: integer(), line: String.t()}]
  def draft(workspace, key) do
    if Map.has_key?(workspace, :claims) and drafts?(key) do
      for %{conclusion: %{} = conclusion} = row <- fact_sheet(workspace, key).rows,
          text = insert_text(row.label, conclusion),
          text != nil,
          do: %{claim_id: conclusion.claim.id, line: draft_line(text)}
    else
      []
    end
  end

  # Whether a kind drafts from traits: it narrows the fact sheet to some.
  defp drafts?(key) do
    case sheet_kind(key) do
      %{traits: %{parts: [], characters: []}} -> false
      kind -> kind != nil
    end
  end

  @doc """
  A line of a draft from traits: an inserted trait and value
  (`insert_text/2`) as a sentence, its first letter capitalized, ending
  with a period unless it has one.

      iex> Oaks.Workbench.Writing.draft_line("leaf length 10–20 cm")
      "Leaf length 10–20 cm."

      iex> Oaks.Workbench.Writing.draft_line("habitat dry ridges, rocky slopes.")
      "Habitat dry ridges, rocky slopes."
  """
  @spec draft_line(String.t()) :: String.t()
  def draft_line(text) do
    {first, rest} = String.split_at(text, 1)
    line = String.upcase(first) <> rest
    if String.ends_with?(line, "."), do: line, else: line <> "."
  end

  @doc """
  The fact sheet's rows that show: those with a conclusion (`:mine`) or all
  of them (`:all`), whose title, key (which names the part) or values hold
  every word of `query`.
  """
  @spec filter_sheet([sheet_row()], String.t(), :mine | :all) :: [sheet_row()]
  def filter_sheet(rows, query, which) do
    words = String.split(query)

    Enum.filter(rows, fn row ->
      (which == :all or row.conclusion != nil) and
        Oaks.Like.contains_all?(sheet_text(row), words)
    end)
  end

  defp sheet_text(row) do
    Enum.join(
      [
        row.title,
        row.key,
        row.conclusion && row.conclusion.shown | Enum.map(row.groups, & &1.value)
      ],
      " "
    )
  end

  # -- The pinboard --

  @doc """
  The pins a browser keeps for this workspace (refs such as `claim:12`,
  `material:345`, `description:<row id>:<field>`, `section:6`), resolved
  against what the workspace has loaded: a ref it can't find (unknown,
  malformed, or another species') is dropped, as are repeats. At most
  #{@max_pins}.
  """
  @spec resolve_pins(map(), [term()]) :: [pin()]
  def resolve_pins(workspace, refs) when is_list(refs) do
    refs
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
    |> Enum.take(@max_pins)
    |> Enum.flat_map(&List.wrap(resolve(workspace, &1)))
  end

  def resolve_pins(_workspace, _refs), do: []

  @doc "Most pins a browser keeps for one species or taxon."
  @spec max_pins() :: pos_integer()
  def max_pins, do: @max_pins

  defp resolve(workspace, "claim:" <> id) do
    titles =
      Map.new(Map.get(workspace, :outline, []), &{{&1.type, &1.key}, Workbench.row_title(&1)})

    with {n, ""} <- Integer.parse(id),
         %{} = item <- Enum.find(Map.get(workspace, :claims, []), &(&1.claim.id == n)) do
      %{ref: "claim:" <> id, kind: :claim, item: item, title: titles[item.place]}
    else
      _ -> nil
    end
  end

  defp resolve(workspace, "material:" <> id) do
    with {n, ""} <- Integer.parse(id),
         %{} = item <- Enum.find(workspace.material, &(&1.material.id == n)) do
      %{ref: "material:" <> id, kind: :material, item: item, title: nil}
    else
      _ -> nil
    end
  end

  defp resolve(workspace, "description:" <> rest = ref) do
    with [row_id, field] <- String.split(rest, ":", parts: 2),
         %{} = item <-
           Enum.find(
             Map.get(workspace, :descriptions, []),
             &(to_string(&1.row.id) == row_id and to_string(&1.field) == field)
           ) do
      %{ref: ref, kind: :description, item: item, title: nil}
    else
      _ -> nil
    end
  end

  defp resolve(workspace, "section:" <> id) do
    with {n, ""} <- Integer.parse(id),
         %{} = section <- Enum.find(workspace.sections, &(&1.id == n)) do
      %{ref: "section:" <> id, kind: :section, item: section_item(workspace, section), title: nil}
    else
      _ -> nil
    end
  end

  defp resolve(_workspace, _ref), do: nil
end
