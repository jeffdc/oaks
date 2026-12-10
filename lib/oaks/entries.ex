defmodule Oaks.Entries do
  @moduledoc """
  The public entry of a species or higher taxon: what its page shows from
  its sources (docs/facts-expansion/workbench-v1-step5-show.md, sections 1
  to 3, 6 and 7). It owns no tables, like `Oaks.Search`: it reads
  `Species`, `Sources`, `Sections`, `Claims`, `Vocabulary` and `Citations`
  through their public functions, and never `Oaks.Materials` or
  `Oaks.Workbench`, so nothing private reaches a public page through it.

  A species shows Oak Compendium's entry when it is switched: its Oak
  Compendium row is preferred (`switched?/1`). The entry, its sections, its
  conclusions and what they cite, replaces Oak Compendium's frozen
  `species_sources` text, in the first tab. A species not switched shows no
  Oak Compendium tab at all, except to an editor in the preview
  (`preview: true`). Every other source's tab shows its text as today, and
  never its claims. Oak Compendium is found by its kind, never by id.
  """

  alias Oaks.Citations
  alias Oaks.Claims
  alias Oaks.Claims.{Claim, ValueText}
  alias Oaks.Sections
  alias Oaks.Sources
  alias Oaks.Sources.{Source, SpeciesSource}
  alias Oaks.Species
  alias Oaks.Species.Species, as: SpeciesSchema
  alias Oaks.Taxonomy.Taxon
  alias Oaks.Vocabulary

  @typedoc "A section as the page shows it: its label and Markdown text."
  @type section :: %{label: String.t(), text: String.t()}

  @typedoc """
  One value of a trait: plain text (a term, a measure, or a relative value
  that names no parent) or `like:` a hybrid's parent's name, with its tags.
  """
  @type value :: %{text: String.t(), tags: [String.t()]} | %{like: String.t(), tags: [String.t()]}

  @typedoc "One conclusion: the trait's name under its part, its values, certainty word and note."
  @type trait_row :: %{
          name: String.t(),
          values: [value()],
          certainty: String.t() | nil,
          note: String.t() | nil
        }

  @type entry :: %{
          common_names: [String.t()],
          sections: [section()],
          traits: [%{part: String.t(), rows: [trait_row()]}],
          references: %{sources: [Source.t()], observations: [integer()]}
        }

  @type tab :: %{
          source: Source.t(),
          url: String.t() | nil,
          content: {:text, SpeciesSource.t()} | {:entry, entry()}
        }

  @type t :: %{
          tabs: [tab()],
          opens: integer() | nil,
          covered: boolean(),
          common_name: {String.t(), Source.t()} | nil,
          switched: boolean()
        }

  # The site's field labels, in the fields' order: a text tab's, and an
  # Oak Compendium section's whose tag is a field's name, so the cut-over
  # reads the same.
  @field_labels [
    range: "Geographic range",
    growth_habit: "Growth habit",
    leaves: "Leaves",
    flowers: "Flowers",
    fruits: "Fruits",
    bark: "Bark",
    twigs: "Twigs",
    buds: "Buds",
    hardiness_habitat: "Hardiness and habitat",
    miscellaneous: "Additional information"
  ]

  @tag_labels Map.new(@field_labels, fn {field, label} -> {Atom.to_string(field), label} end)

  # A conclusion's certainty shows unless Jeff is sure (or didn't say).
  @sure 4

  # -- Species --

  @doc """
  What a species' page shows: its tabs in order, the tab it opens on (the
  first with content), whether Oak Compendium covers it, the title's
  common name with the source that gives it, and whether it is switched.

  The species' source rows are its `species_sources` when preloaded (with
  their sources and common names, as `Species.get_species_full/1` loads
  them), and are read otherwise. A switched species' first tab is Oak
  Compendium's entry; with `preview: true` it is so whatever the row says,
  even with no Oak Compendium row at all. Covered means the entry shows
  and has a section, a trait or a common name.
  """
  @spec for_species(SpeciesSchema.t(), keyword()) :: t()
  def for_species(%SpeciesSchema{} = species, opts \\ []) do
    rows = source_rows(species)
    oak_compendium = Sources.get_source_by_kind("oak_compendium")
    switched = switched?(rows)
    shows_entry = oak_compendium != nil and (switched or Keyword.get(opts, :preview, false))

    text_tabs =
      for ss <- rows,
          not oak_compendium?(ss),
          do: %{source: ss.source, url: ss.url, content: {:text, ss}}

    tabs =
      if shows_entry,
        do: [entry_tab(species, rows, oak_compendium) | text_tabs],
        else: text_tabs

    %{
      tabs: tabs,
      opens: opens(tabs),
      covered: shows_entry and content?(hd(tabs)),
      common_name: Enum.find_value(tabs, &first_common_name/1),
      switched: switched
    }
  end

  @doc """
  Whether a species is switched to Oak Compendium: among its source rows
  (each with its source preloaded), Oak Compendium's is preferred.
  """
  @spec switched?([SpeciesSource.t()]) :: boolean()
  def switched?(rows), do: Enum.any?(rows, &(oak_compendium?(&1) and &1.is_preferred))

  @doc """
  What the workbench's header says is on the site: whether the species is
  switched, and the source its page shows first, Oak Compendium when it
  is, else the first other source with text (nil when it has none).
  """
  @spec on_site(SpeciesSchema.t()) :: %{switched: boolean(), source: Source.t() | nil}
  def on_site(%SpeciesSchema{} = species) do
    rows = source_rows(species)

    if switched?(rows) do
      %{switched: true, source: Enum.find(rows, &oak_compendium?/1).source}
    else
      shown = Enum.reject(rows, &oak_compendium?/1)
      %{switched: false, source: shown |> Species.default_source() |> source_of()}
    end
  end

  defp source_of(nil), do: nil
  defp source_of(ss), do: ss.source

  @doc """
  A source row's nonempty text fields, in the site's order, each with its
  label; its common names first, when it has any.
  """
  @spec text_fields(SpeciesSource.t()) :: [{String.t(), {:names, [String.t()]} | String.t()}]
  def text_fields(%SpeciesSource{} = ss) do
    names =
      case Species.common_names(ss) do
        [] -> []
        names -> [{"Common names", {:names, names}}]
      end

    names ++
      for {field, label} <- @field_labels,
          value = Map.get(ss, field),
          present?(value),
          do: {label, value}
  end

  @doc """
  A switched species' sections by field, for the source comparison: each
  field whose name tags a section, its sections' text joined in order.
  Sections with other tags don't count. A species not switched has none.
  """
  @spec oak_compendium_fields(SpeciesSchema.t()) :: %{atom() => String.t()}
  def oak_compendium_fields(%SpeciesSchema{} = species) do
    if switched?(source_rows(species)) do
      fields = Map.new(@field_labels, fn {field, _label} -> {Atom.to_string(field), field} end)

      {:species, species.id}
      |> Sections.list_for()
      |> Enum.filter(&present?(&1.text))
      |> Enum.flat_map(fn section ->
        case section.tags do
          [%{tag: tag} | _] when is_map_key(fields, tag) -> [{fields[tag], section.text}]
          _ -> []
        end
      end)
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Map.new(fn {field, texts} -> {field, Enum.join(texts, "\n\n")} end)
    else
      %{}
    end
  end

  defp source_rows(%SpeciesSchema{species_sources: rows}) when is_list(rows),
    do: Species.ordered_sources(rows)

  defp source_rows(%SpeciesSchema{} = species) do
    %{species | species_sources: Sources.list_species_sources(species.id)}
    |> Species.put_common_names()
    |> Map.fetch!(:species_sources)
    |> Species.ordered_sources()
  end

  defp oak_compendium?(%SpeciesSource{source: %Source{kind: "oak_compendium"}}), do: true
  defp oak_compendium?(_ss), do: false

  defp opens([]), do: nil
  defp opens(tabs), do: (Enum.find(tabs, &content?/1) || hd(tabs)).source.id

  defp content?(%{content: {:text, ss}}), do: Species.has_text?(ss)

  defp content?(%{content: {:entry, entry}}),
    do: entry.common_names != [] or entry.sections != [] or entry.traits != []

  defp first_common_name(%{source: source, content: content}) do
    names =
      case content do
        {:text, ss} -> Species.common_names(ss)
        {:entry, entry} -> entry.common_names
      end

    case names do
      [name | _] -> {name, source}
      [] -> nil
    end
  end

  # -- Oak Compendium's entry --

  defp entry_tab(species, rows, oak_compendium) do
    row = Enum.find(rows, &oak_compendium?/1)
    sections = shown_sections({:species, species.id})

    conclusions =
      species.id
      |> Claims.list_for_species()
      |> Enum.filter(&(&1.source_id == oak_compendium.id and shown_conclusion?(&1)))

    entry = %{
      common_names: if(row, do: Species.common_names(row), else: []),
      sections: Enum.map(sections, &section_view/1),
      traits: traits(conclusions, species),
      references: references(conclusions, sections)
    }

    %{source: oak_compendium, url: row && row.url, content: {:entry, entry}}
  end

  # A conclusion with no values and no note doesn't show.
  defp shown_conclusion?(%Claim{values: values, note: note}), do: values != [] or present?(note)

  defp shown_sections(subject),
    do: subject |> Sections.list_for() |> Enum.filter(&present?(&1.text))

  defp section_view(section), do: %{label: section_label(section), text: section.text}

  @doc """
  A section's label on the site, from its first tag: a field's name takes
  the field's label ("hardiness_habitat" is "Hardiness and habitat"),
  "overview" is "Overview", any other tag is shown as written with its
  first letter capitalized and `-` or `_` as spaces, and an untagged
  section is "Notes".

      iex> Oaks.Entries.section_label(%{tags: [%{tag: "miscellaneous"}]})
      "Additional information"

      iex> Oaks.Entries.section_label(%{tags: [%{tag: "field_marks"}]})
      "Field marks"

      iex> Oaks.Entries.section_label(%{tags: []})
      "Notes"
  """
  @spec section_label(%{tags: [%{tag: String.t()}]}) :: String.t()
  def section_label(%{tags: [%{tag: tag} | _]}) do
    Map.get_lazy(@tag_labels, tag, fn ->
      tag |> String.replace(["-", "_"], " ") |> capitalize()
    end)
  end

  def section_label(_section), do: "Notes"

  # Conclusions in vocabulary order, grouped by root part in the parts'
  # order: a part's own characters, then its child parts', each by
  # position. A part with no conclusions doesn't show.
  defp traits([], _species), do: []

  defp traits(conclusions, species) do
    by_character = Map.new(conclusions, &{&1.character_id, &1})
    values = Enum.flat_map(conclusions, & &1.values)
    terms = values |> Enum.map(& &1.term_id) |> Enum.reject(&is_nil/1) |> Vocabulary.get_terms()
    parents = parent_names(species, values)

    for node <- Vocabulary.tree(),
        rows = trait_rows(node, node.part.name, by_character, terms, parents),
        rows != [],
        do: %{part: capitalize(node.part.name), rows: rows}
  end

  defp trait_rows(node, root, by_character, terms, parents) do
    own =
      for character <- node.characters,
          claim = by_character[character.id],
          do: %{
            name: trait_name(character.label, root),
            values: Enum.map(claim.values, &value(&1, terms, parents)),
            certainty: certainty(claim.certainty),
            note: if(present?(claim.note), do: claim.note)
          }

    own ++ Enum.flat_map(node.children, &trait_rows(&1, root, by_character, terms, parents))
  end

  @doc """
  A trait's name under its root part's heading: the character's label with
  the part's word dropped from its front, first letter capitalized. A label
  that doesn't start with the word, or is only the word, keeps it.

      iex> Oaks.Entries.trait_name("leaf length", "leaf")
      "Length"

      iex> Oaks.Entries.trait_name("cup scale color", "acorn")
      "Cup scale color"

      iex> Oaks.Entries.trait_name("leaf", "leaf")
      "Leaf"
  """
  @spec trait_name(String.t(), String.t()) :: String.t()
  def trait_name(label, part) do
    label |> String.replace_prefix(part <> " ", "") |> capitalize()
  end

  defp value(value, terms, parents) do
    tags = Enum.map(value.tags, & &1.tag)

    case ValueText.label(value, terms) do
      {:like_parent, id} -> like_parent(parents[id], tags)
      relative when is_atom(relative) -> %{text: ValueText.relative_text(relative), tags: tags}
      text -> %{text: text, tags: tags}
    end
  end

  # A parent that can't be found is never shown by its id.
  defp like_parent(nil, tags), do: %{text: "like a parent", tags: tags}
  defp like_parent(name, tags), do: %{like: name, tags: tags}

  # The names of the parents a hybrid's values are like.
  defp parent_names(species, values) do
    ids = for %{relation: "like_parent", relative_to_id: id} <- values, uniq: true, do: id

    for id <- ids, %SpeciesSchema{} = parent <- [known_parent(species, id)], into: %{} do
      {id, parent.scientific_name}
    end
  end

  defp known_parent(species, id) do
    [Map.get(species, :parent1), Map.get(species, :parent2)]
    |> Enum.find(&match?(%SpeciesSchema{id: ^id}, &1))
    |> Kernel.||(Species.get_species(id))
  end

  defp certainty(nil), do: nil
  defp certainty(@sure), do: nil
  defp certainty(certainty), do: Claim.certainty_label(certainty)

  # What the shown conclusions and sections cite that can be public: the
  # cited claims' sources, once each, by name, then the observations.
  defp references(conclusions, sections) do
    cited =
      Citations.references(%{
        claims: Enum.map(conclusions, & &1.id),
        sections: Enum.map(sections, & &1.id)
      })

    source_ids = cited.claims |> Claims.source_ids() |> Map.values() |> MapSet.new()

    sources =
      Sources.list_sources()
      |> Enum.filter(&MapSet.member?(source_ids, &1.id))
      |> Enum.sort_by(&{String.downcase(&1.name), &1.id})

    %{sources: sources, observations: cited.observations}
  end

  # -- Taxa --

  @doc """
  A higher taxon's sections as its page shows them, in order (blank ones
  skipped), and when the newest was saved (nil with none). A taxon has no
  preferred source: its sections show as saved.
  """
  @spec for_taxon(Taxon.t()) :: %{sections: [section()], updated_at: DateTime.t() | nil}
  def for_taxon(%Taxon{id: id}) do
    sections = shown_sections({:taxon, id})

    %{
      sections: Enum.map(sections, &section_view/1),
      updated_at: sections |> Enum.map(& &1.updated_at) |> Enum.max(DateTime, fn -> nil end)
    }
  end

  defp capitalize(""), do: ""

  defp capitalize(text) do
    {first, rest} = String.split_at(text, 1)
    String.upcase(first) <> rest
  end

  defp present?(value), do: is_binary(value) and String.trim(value) != ""
end
