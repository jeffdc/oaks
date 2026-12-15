defmodule Oaks.Workbench do
  @moduledoc """
  The workbench's read models: what Jeff's editor-only workbench shows,
  composed in memory from the contexts' public functions. It owns no
  tables, like `Oaks.Search` and `Oaks.Stats`.

    * `index/0`: every species with what it has, and the higher taxa.
    * `species_workspace/1`: one species, loaded once: its names, its
      source rows' descriptions, sources' claims about it, Jeff's material
      on it, and the vocabulary as the navigator's outline.
    * `taxon_workspace/1`: a higher taxon, its member taxa and species, and
      its material and observations.
    * `sources/0`: every source and what uses it, for the sources page.
    * `context/2`: what the context panel shows for a selection.
    * `filter_material/2`: the material panels' filters.
    * `lookup/2`: the palette's query; `cite_lookup/3`, the cite picker's.
    * `reload/2`: a workspace's claims and their citations, or its
      sections and theirs, again after a write.

  The writing view's read models (the sections list, the fact sheet and
  the pinboard) are `Oaks.Workbench.Writing`'s, the trait editor's
  `Oaks.Workbench.Traits`', and the observations'
  `Oaks.Workbench.ObservationItems`'.

  Sources' descriptions are read in place from `species_sources`, each
  field shown whole and verbatim where `Oaks.Workbench.Fields` places it.
  Jeff's material is private: this module and `OaksWeb.Workbench.*` are
  the only callers of `Oaks.Materials`. Sources' claims are grouped by
  value, so that many sources saying the same thing don't swamp the panel,
  with Jeff's own sources first. Nothing here writes: the workbench's
  writes are `Oaks.Workbench.Editing`'s and the contexts', and `reload/2`
  refreshes what they change.
  """

  alias Oaks.Citations
  alias Oaks.Claims
  alias Oaks.Claims.{Claim, ValueText}
  alias Oaks.Entries
  alias Oaks.Images
  alias Oaks.Like
  alias Oaks.Materials
  alias Oaks.Materials.Material
  alias Oaks.Observations
  alias Oaks.Sections
  alias Oaks.Sections.Kinds
  alias Oaks.Sources
  alias Oaks.Sources.{Source, SpeciesSource}
  alias Oaks.Species
  alias Oaks.Species.Species, as: SpeciesSchema
  alias Oaks.Taxonomy
  alias Oaks.Taxonomy.Taxon
  alias Oaks.Vocabulary
  alias Oaks.Workbench.{Fields, ObservationItems}

  @typedoc "A source on the sources page, with how many species rows, claims and sections it has."
  @type source_row :: %{
          source: Source.t(),
          species: non_neg_integer(),
          claims: non_neg_integer(),
          sections: non_neg_integer()
        }

  @typedoc "A navigator selection: a part or character by key, or an entry."
  @type selection :: {:part, String.t()} | {:character, String.t()} | {:entry, String.t()} | nil

  @typedoc """
  One source's description for one field: the row it is in, its source, the
  field, its text and where it shows (`Fields.places/1`).
  """
  @type description :: %{
          row: SpeciesSource.t(),
          source: Oaks.Sources.Source.t(),
          field: atom(),
          text: String.t(),
          places: [Fields.place()]
        }

  @typedoc """
  A row of the navigator's traits outline: a part or a character, its
  depth, and `chain`, the parts from the root down to it (its own part
  last). `merged` marks a character's row that stands for its part too
  (`outline/1`).
  """
  @type outline_row :: %{
          type: :part | :character,
          key: String.t(),
          label: String.t(),
          depth: non_neg_integer(),
          chain: [Vocabulary.Part.t()],
          item: Vocabulary.Part.t() | Vocabulary.Character.t(),
          merged: boolean()
        }

  @typedoc """
  A material as a workspace shows it: the material, its role on the
  workspace's species or taxon (about over compares over mentions; nil for
  a comment on an observation that isn't linked to it), where its about
  links place it (parts and characters, by key), the duplicates folded
  under it, and whether the observation it comments on is set aside
  (`observation_aside`), which hides it with the set-aside material
  without changing its own marks. An original stands for its duplicates:
  its role and places are the strongest and all of theirs.
  """
  @type material_item :: %{
          material: Material.t(),
          role: String.t() | nil,
          places: [Fields.place()],
          duplicates: [Material.t()],
          observation_aside: boolean()
        }

  @typedoc """
  A claim as a workspace shows it: the claim, its source, whether the
  source is Jeff's own (Oak Compendium or his research), where it is
  placed (its character's outline row, by key), and what it says: `shown`,
  the final value (its parsed values as text, or the source's words when
  nothing parsed), and `as_written`, the source's words when they say more
  than `shown` (nil when they only differ in formatting).
  """
  @type claim_item :: %{
          claim: Claim.t(),
          source: Oaks.Sources.Source.t(),
          own: boolean(),
          place: Fields.place(),
          shown: String.t(),
          as_written: String.t() | nil
        }

  @typedoc """
  Claims that show the same value (ignoring case, spacing and dash style):
  the value as the first of them shows it, a key for it that stays the
  same while the value does (whatever the claims' order), and the claims,
  Jeff's own sources first.
  """
  @type claim_group :: %{value: String.t(), key: String.t(), claims: [claim_item()]}

  @typedoc """
  One character's claims in the context panel: its outline row, Oak
  Compendium's claims and the other sources', each grouped by value.
  """
  @type character_claims :: %{
          row: outline_row(),
          oak_compendium: [claim_group()],
          sources: [claim_group()]
        }

  @typedoc """
  The material panels' filters: the role (`"all"`, `"about"` or
  `"mentions"`), what to show (`"all"`, `"unreviewed"` for never reviewed,
  or `"set_aside"`) and keywords (every word in the text, or one material's
  key).
  """
  @type material_filter :: %{role: String.t(), show: String.t(), keyword: String.t()}

  @entries ~w(names text range notes material observations hybrids)

  @no_material %{about: 0, new: 0, set_aside: 0, unreviewed: 0}
  @no_claims %{here: [], others: []}

  @doc "The navigator's entries, as `?e=` takes them."
  @spec entries() :: [String.t()]
  def entries, do: @entries

  # -- The index --

  @doc """
  Every species, by name, with how many sources describe it, how many
  claims sources make about it, how many sections Oak Compendium has on
  it, how much of Jeff's material is about it
  (`Materials.count_by_species/0`), and whether he has worked on it
  (`mine`: Oak Compendium describes it, his own sources make claims about
  it, or material is about it); and every higher taxon in tree order, with its path below the
  genus (as `taxon_workspace/1` takes it), its depth, its species count,
  its section count and its material counts; and how many observations
  are placed nowhere yet (`unplaced`).
  """
  @spec index() :: %{species: [map()], taxa: [map()], unplaced: non_neg_integer()}
  def index do
    counts = Sources.count_descriptions_by_species()
    mine = Sources.species_ids_described_by("oak_compendium")
    material = Materials.count_by_species()
    claims = Claims.count_by_species()
    sections = Sections.count_by_species()
    own = for s <- Sources.list_sources(), Source.own?(s), into: MapSet.new(), do: s.id

    species =
      Enum.map(Species.list_all_species(), fn sp ->
        material = Map.get(material, sp.id, @no_material)
        by_source = Map.get(claims, sp.id, %{})

        %{
          name: sp.scientific_name,
          hybrid: sp.is_hybrid,
          descriptions: Map.get(counts, sp.id, 0),
          claims: by_source |> Map.values() |> Enum.sum(),
          sections: Map.get(sections, sp.id, 0),
          material: material,
          mine:
            MapSet.member?(mine, sp.id) or material.about > 0 or
              Enum.any?(Map.keys(by_source), &MapSet.member?(own, &1))
        }
      end)

    counts = Map.new(Taxonomy.list_taxa_with_counts(), &{&1.id, &1.species_count})
    material = Materials.count_by_taxon()
    sections = Sections.count_by_taxon()

    taxa =
      Enum.map(taxa_rows(), fn row ->
        Map.merge(row, %{
          species_count: Map.get(counts, row.taxon.id, 0),
          sections: Map.get(sections, row.taxon.id, 0),
          material: Map.get(material, row.taxon.id, @no_material)
        })
      end)

    %{species: species, taxa: taxa, unplaced: Observations.count_unplaced()}
  end

  # Every taxon in tree order, with its path below the genus and its depth.
  defp taxa_rows do
    Enum.map(Taxonomy.list_taxa_with_ancestors(), fn %{taxon: taxon, ancestors: ancestors} ->
      %{taxon: taxon, path: taxon_path(ancestors ++ [taxon]), depth: length(ancestors)}
    end)
  end

  @doc """
  Every species, by name, then every higher taxon in tree order, the genus
  first, as what an observation can be of or look like
  (`Oaks.Workbench.ObservationItems.subject_ref/0`s).
  """
  @spec subjects() :: [ObservationItems.subject_ref()]
  def subjects do
    species =
      for sp <- Species.list_all_species() do
        %{subject: {:species, sp.id}, name: sp.scientific_name, level: "species", path: nil}
      end

    taxa =
      for row <- taxa_rows() do
        %{
          subject: {:taxon, row.taxon.id},
          name: row.taxon.name,
          level: row.taxon.level,
          path: row.path
        }
      end

    species ++ taxa
  end

  @doc "A taxon's path below the genus, as `taxon_workspace/1` takes it."
  @spec path_of(Taxon.t()) :: [String.t()]
  def path_of(%Taxon{} = taxon), do: taxon_path(Taxonomy.ancestors(taxon))

  # A taxon's path below the genus: the names /workbench/taxa/*path takes.
  defp taxon_path(taxa), do: for(t <- taxa, t.level != "genus", do: t.name)

  # -- A species --

  @doc """
  Loads a species' workspace by scientific name, or nil for an unknown
  name: the species (parents and names preloaded), its placement, its
  source rows in the source order (`Species.ordered_sources/1`) and what
  its public page shows first (`Oaks.Entries.on_site/1`: whether it is
  switched to Oak Compendium, and the source), its descriptions, sources' claims about it
  (`claim_item/0`s) and how many are unchecked, by source id, the traits
  outline with each row's marker, Jeff's material on it
  (`material_item/0`s) and the outline rows it is placed at or under, the
  observations placed at it (`Oaks.Workbench.ObservationItems`), its
  hybrids, its photo count, and Oak Compendium's sections on it with their
  citations (`subject` is what they are about).
  """
  @spec species_workspace(String.t()) :: map() | nil
  def species_workspace(name) do
    with %SpeciesSchema{} = species <- Species.get_species_with_parents(name) do
      tree = Vocabulary.tree()
      outline = outline(tree)
      claims = claim_items(Claims.list_for_species(species.id), species, tree)
      sections = Sections.list_for({:species, species.id})

      %{
        subject: {:species, species.id},
        claims: claims,
        citations: citations_of(claims),
        tree: tree,
        outline: outline,
        unchecked: Claims.count_unchecked(species.id),
        sections: sections,
        section_citations: section_citations(sections)
      }
      |> Map.merge(evidence({:species, species.id}, tree, outline, false))
      |> Map.merge(record(species))
      |> then(&Map.put(&1, :markers, markers(outline, &1.descriptions, claims)))
    end
  end

  # The species record and its sources' text, which the species and source
  # text editors write (`reload/2`'s `:record`).
  defp record(species) do
    rows = species.id |> Sources.list_species_sources() |> Species.ordered_sources()
    common_names = Species.common_names_by_source(species.names)

    %{
      species: species,
      placement: Species.placement(species),
      common_names: common_names,
      common_name: Enum.find_value(rows, &List.first(Map.get(common_names, &1.source_id, []))),
      synonyms: Species.synonyms(species.names),
      sources: rows,
      on_site: Entries.on_site(species),
      descriptions: descriptions(rows),
      hybrids: Species.hybrids_with_other_parent(species),
      photo_count: species |> Images.count_by_status() |> Map.get("ready", 0)
    }
  end

  @doc """
  Refreshes what a write changes in a workspace: a species' claims (with
  the markers they set) and the citations of Oak Compendium's conclusions
  (`:claims`), a species' or taxon's sections and their citations
  (`:sections`), or the species record and its sources' text, with the
  markers the text sets, or a taxon's record with its path, ancestors,
  member taxa and species, after a rename or a move, or the sources and
  their counts (`:record`; nil when the species or taxon is gone), or a
  species' or taxon's material, with the places it is at, and its
  observations, with the comments on them (`:material` or
  `:observations`: setting either aside hides or shows the other).
  Everything else stays as loaded. A species' workspace loads whole again after a part or
  character changes (`:vocabulary`).
  """
  @spec reload(
          map(),
          :claims | :sections | :record | :vocabulary | :material | :observations
        ) :: map() | nil
  # Every species page shows the whole vocabulary, in its outline, its
  # claims' and material's places and its markers: the workspace loads
  # anew.
  def reload(%{species: %{id: id}}, :vocabulary) do
    with %SpeciesSchema{scientific_name: name} <- Species.get_species(id),
         do: species_workspace(name)
  end

  def reload(%{subject: subject, tree: tree, outline: outline} = workspace, changed)
      when changed in [:material, :observations],
      do: Map.merge(workspace, evidence(subject, tree, outline, workspace[:path] == []))

  def reload(%{subject: subject} = workspace, :sections) do
    sections = Sections.list_for(subject)
    %{workspace | sections: sections, section_citations: section_citations(sections)}
  end

  def reload(%{species: species, tree: tree} = workspace, :claims) do
    claims = claim_items(Claims.list_for_species(species.id), species, tree)

    %{
      workspace
      | claims: claims,
        citations: citations_of(claims),
        markers: markers(workspace.outline, workspace.descriptions, claims),
        unchecked: Claims.count_unchecked(species.id)
    }
  end

  def reload(%{subject: {:sources, :all}}, :record), do: sources()

  def reload(%{subject: {:taxon, id}} = workspace, :record) do
    with %Taxon{} = taxon <- Taxonomy.get_taxon_by_id(id) do
      [_taxon | above] = Enum.reverse(Taxonomy.ancestors(taxon))
      ancestors = Enum.reverse(above)
      Map.merge(workspace, taxon_record(taxon, ancestors, taxon_path(ancestors ++ [taxon])))
    end
  end

  def reload(%{species: %{id: id}} = workspace, :record) do
    with %SpeciesSchema{scientific_name: name} <- Species.get_species(id),
         %SpeciesSchema{} = species <- Species.get_species_with_parents(name) do
      workspace = Map.merge(workspace, record(species))
      %{workspace | markers: markers(workspace.outline, workspace.descriptions, workspace.claims)}
    end
  end

  # The citations of Oak Compendium's conclusions, keyed by claim id.
  defp citations_of(claims) do
    ids = for item <- claims, item.source.kind == "oak_compendium", do: item.claim.id

    %{claims: ids, sections: []}
    |> Citations.list_for()
    |> Map.new(fn {{:claim, id}, citations} -> {id, citations} end)
  end

  # The citations of sections, keyed by section id.
  defp section_citations(sections) do
    %{claims: [], sections: Enum.map(sections, & &1.id)}
    |> Citations.list_for()
    |> Map.new(fn {{:section, id}, citations} -> {id, citations} end)
  end

  defp descriptions(rows) do
    for row <- rows,
        field <- Fields.fields(),
        text = Map.get(row, field),
        is_binary(text) and String.trim(text) != "",
        do: %{
          row: row,
          source: row.source,
          field: field,
          text: text,
          places: Fields.places(field)
        }
  end

  @doc """
  The first of a field's places (`Fields.places/1`) the navigator has: an
  entry, or a part or character in `outline`. Nil when it has none, as for
  a kind whose only part isn't in the vocabulary yet.
  """
  @spec home([Fields.place()], [outline_row()]) :: Fields.place() | nil
  def home(places, outline) do
    Enum.find(places, fn
      {:entry, _entry} -> true
      {type, key} -> Enum.any?(outline, &(&1.type == type and &1.key == key))
    end)
  end

  @doc """
  Flattens the parts tree (`Vocabulary.tree/0`) into the navigator's
  rows: each part, then its characters, then its child parts, depth first.
  A part whose only character bears its name, with no child parts, is that
  character's row alone (`merged`), so the navigator doesn't list the name
  twice.
  """
  @spec outline([Vocabulary.tree_node()]) :: [outline_row()]
  def outline(tree), do: Enum.flat_map(tree, &outline_part(&1, [], 0))

  # A part whose only character has the part's name (leaf › margin, whose
  # character is "margin") is one row, the character's, in the part's place.
  defp outline_part(
         %{part: %{name: name} = part, characters: [%{label: name} = character], children: []},
         chain,
         depth
       ) do
    [%{character_row(character, chain ++ [part], depth) | merged: true}]
  end

  defp outline_part(%{part: part, characters: characters, children: children}, chain, depth) do
    chain = chain ++ [part]

    part_row = %{
      type: :part,
      key: part.key,
      label: part.name,
      depth: depth,
      chain: chain,
      item: part,
      merged: false
    }

    [part_row] ++
      Enum.map(characters, &character_row(&1, chain, depth + 1)) ++
      Enum.flat_map(children, &outline_part(&1, chain, depth + 1))
  end

  @doc """
  An outline row's title: a part's path, or a character's label (which
  names its part) after the parts above its own.
  """
  @spec row_title(outline_row()) :: String.t()
  def row_title(%{type: :part, chain: chain}), do: Enum.map_join(chain, " › ", & &1.name)

  def row_title(%{type: :character, chain: chain, label: label}),
    do: chain |> Enum.drop(-1) |> Enum.map(& &1.name) |> Enum.concat([label]) |> Enum.join(" › ")

  defp character_row(character, chain, depth) do
    %{
      type: :character,
      key: character.key,
      label: character.label,
      depth: depth,
      chain: chain,
      item: character,
      merged: false
    }
  end

  # Each outline row's marker: :oak_compendium when Oak Compendium has a
  # claim at it (or, for a part, at a character under it); :others when
  # only other sources do, or a description field is placed at it; :none
  # otherwise.
  defp markers(outline, descriptions, claims) do
    described = descriptions |> Enum.flat_map(& &1.places) |> MapSet.new()
    {mine, others} = Enum.split_with(claims, &(&1.source.kind == "oak_compendium"))
    mine = MapSet.new(mine, & &1.place)
    others = MapSet.new(others, & &1.place)

    Map.new(outline, fn row ->
      places = row_places(outline, row)

      marker =
        cond do
          Enum.any?(places, &MapSet.member?(mine, &1)) -> :oak_compendium
          Enum.any?(places, &MapSet.member?(others, &1)) -> :others
          MapSet.member?(described, {row.type, row.key}) -> :others
          true -> :none
        end

      {row.key, marker}
    end)
  end

  # A row's own place, and for a part every place under it.
  defp row_places(_outline, %{type: :character} = row), do: [{:character, row.key}]

  defp row_places(outline, row),
    do: [{:part, row.key} | MapSet.to_list(placed_under(outline, row.item))]

  # -- Claims --

  defp claim_items(claims, species, tree) do
    sources = Map.new(Sources.list_sources(), &{&1.id, &1})
    keys = vocabulary_keys(tree)

    terms =
      claims
      |> Enum.flat_map(fn c -> for v <- c.values, v.term_id, do: v.term_id end)
      |> Enum.uniq()
      |> Vocabulary.get_terms()

    parents =
      for p <- [species.parent1, species.parent2], p, into: %{}, do: {p.id, p.scientific_name}

    Enum.map(claims, &claim_item(&1, sources, keys, terms, parents))
  end

  defp claim_item(claim, sources, keys, terms, parents) do
    source = Map.fetch!(sources, claim.source_id)
    written = claim.value_as_written || ""

    shown =
      case Enum.map(claim.values, &value_text(&1, terms, parents)) do
        # A conclusion made by its first citation or note has neither yet.
        [] -> if written == "", do: "no value yet", else: written
        values -> Enum.join(values, "; ")
      end

    %{
      claim: claim,
      source: source,
      own: Source.own?(source),
      place: claim.character_id && {:character, keys.characters[claim.character_id]},
      shown: shown,
      # A conclusion has values and no wording: nothing as written.
      as_written: if(written != "" and says_more?(written, shown), do: written)
    }
  end

  # Whether a source's words say more than the value shown for them: not
  # when they differ only in case, spacing, dash style or the unit the
  # value adds ("10-14(16)" is "10–14 (16)", "3-6" is "3–6 mm").
  defp says_more?(written, shown) do
    unitless = String.replace(shown, ~r/\s(mm|cm|m|in|ft|fraction)$/u, "")
    formatting(written) not in [formatting(shown), formatting(unitless)]
  end

  defp formatting(text),
    do: text |> String.downcase() |> String.replace("–", "-") |> String.replace(~r/\s+/u, "")

  @doc """
  A claim's value as text: a term's name, a measure as "(2) 3–4 (5) cm"
  (an abs min or max shown only where it differs), or a relative value,
  each with its tags in brackets. `terms` and `parents` give the names of
  terms and species by id.
  """
  @spec value_text(Oaks.Claims.ClaimValue.t(), map(), map()) :: String.t()
  def value_text(value, terms, parents) do
    text = value_label(value, terms, parents)

    case value.tags do
      [_ | _] = tags -> text <> " [" <> Enum.map_join(tags, ", ", & &1.tag) <> "]"
      _ -> text
    end
  end

  @doc """
  A measure spelled out, as the trait editor shows its parse beside the
  field: `"abs min 2 · 3–4 · abs max 5 cm"`.
  """
  @spec measure_spelled(Oaks.Claims.ClaimValue.t()) :: String.t()
  def measure_spelled(v) do
    parts = ValueText.measure_parts(v)

    [
      parts.abs_min && "abs min #{parts.abs_min}",
      parts.core,
      parts.abs_max && "abs max #{parts.abs_max}"
    ]
    |> Enum.filter(& &1)
    |> Enum.join(" · ")
    |> Kernel.<>(if v.unit, do: " " <> v.unit, else: "")
  end

  @doc """
  A value as `value_text/3` writes it, without its tags: what the trait
  editor shows beside a value's own tags, and, for a measure, the notation
  `Oaks.Claims.parse_measure/2` reads back.
  """
  @spec value_label(Oaks.Claims.ClaimValue.t(), map(), map()) :: String.t()
  def value_label(value, terms, parents) do
    case ValueText.label(value, terms) do
      {:like_parent, id} -> "like Q. " <> Map.get(parents, id, "##{id}")
      relative when is_atom(relative) -> ValueText.relative_text(relative)
      text -> text
    end
  end

  @doc """
  Groups claims by the value they show (`claim_item/0`'s `shown`),
  ignoring case, spacing and dash style: one group per distinct value, those with Jeff's own sources first, then the
  most claimed, then in the order the claims were made. In a group, Jeff's
  own sources' claims come first, then by source name.
  """
  @spec group_claims([claim_item()]) :: [claim_group()]
  def group_claims(items) do
    items
    |> Enum.with_index()
    |> Enum.group_by(fn {item, _i} -> formatting(item.shown) end)
    |> Enum.sort_by(fn {_key, [{_item, first} | _] = group} ->
      {not Enum.any?(group, fn {item, _} -> item.own end), -length(group), first}
    end)
    |> Enum.map(fn {key, [{first, _} | _] = group} ->
      claims =
        group
        |> Enum.map(&elem(&1, 0))
        |> Enum.sort_by(&{not &1.own, String.downcase(&1.source.name)})

      %{value: first.shown, key: key |> :erlang.phash2() |> to_string(), claims: claims}
    end)
  end

  # A character's claims, Oak Compendium's apart from the other sources'.
  defp character_claims(workspace, row) do
    {mine, others} =
      workspace.claims
      |> Enum.filter(&(&1.place == {:character, row.key}))
      |> Enum.split_with(&(&1.source.kind == "oak_compendium"))

    %{row: row, oak_compendium: group_claims(mine), sources: group_claims(others)}
  end

  # The claims for a selected row: a character's own (`here`) and its
  # part's other characters' (`others`); for a part, every character's at
  # or under it (`here`). Characters without claims are left out, except a
  # selected character.
  defp claims_at(workspace, %{type: :character} = row) do
    part = List.last(row.chain)

    others =
      for other <- workspace.outline,
          other.type == :character and other.key != row.key and List.last(other.chain) == part,
          entry = character_claims(workspace, other),
          has_claims?(entry),
          do: entry

    %{here: [character_claims(workspace, row)], others: others}
  end

  defp claims_at(workspace, row) do
    here =
      for other <- workspace.outline,
          other.type == :character and row.item in other.chain,
          entry = character_claims(workspace, other),
          has_claims?(entry),
          do: entry

    %{here: here, others: []}
  end

  defp has_claims?(entry), do: entry.oak_compendium != [] or entry.sources != []

  # -- The context panel --

  @doc """
  What the context panel shows for `selection` in a species workspace:

    * a character or part: the row and the descriptions shown there, from
      every source, whole (a part's field shows at the part, at every part
      and character under it, and a part also shows what is placed under
      it);
    * `{:entry, "range"}` and `{:entry, "notes"}`: each source's range or
      miscellaneous field;
    * any other entry, or nothing selected: no descriptions.

  Sources' claims (`character_claims/0`s): for a character, its own, then
  its part's other characters' (`others`); for a part, every character's
  at or under it. Entries have none.

  And Jeff's material: for a character, what is linked to it (`here`),
  then what is linked to the parts it is in (`above`); for a part, what is
  linked to it or anything under it, then to the parts above it; `rest`
  counts the species' other material, one click away. The material entry
  has all of it; anything else has none, and `rest` counts it all.

  And Jeff's observations of the species
  (`Oaks.Workbench.ObservationItems.item/0`s): for a character, those that
  show it or carry a tag on it; for a part, those that show or are tagged
  on it or anything under it. The observations entry has all of them;
  anything else has none.

  An unknown key gives `%{selection: nil, ...}`, as nothing selected.
  """
  @spec context(map(), selection()) :: %{
          selection: selection(),
          row: outline_row() | nil,
          descriptions: [description()],
          claims: %{here: [character_claims()], others: [character_claims()]},
          material: %{here: [material_item()], above: [material_item()], rest: non_neg_integer()},
          observations: [ObservationItems.item()]
        }
  def context(workspace, {type, key} = selection) when type in [:part, :character] do
    case Enum.find(workspace.outline, &(&1.type == type and &1.key == key)) do
      nil ->
        context(workspace, nil)

      row ->
        %{
          selection: selection,
          row: row,
          descriptions: shown_at(workspace, row),
          claims: claims_at(workspace, row),
          material: material_at(workspace, row),
          observations: observations_at(workspace, row)
        }
    end
  end

  def context(workspace, {:entry, entry} = selection) when entry in @entries do
    descriptions = Enum.filter(workspace.descriptions, &(selection in &1.places))

    material =
      if entry == "material",
        do: %{here: workspace.material, above: [], rest: 0},
        else: %{here: [], above: [], rest: length(workspace.material)}

    %{
      selection: selection,
      row: nil,
      descriptions: descriptions,
      claims: @no_claims,
      material: material,
      observations: if(entry == "observations", do: workspace.observations, else: [])
    }
  end

  def context(workspace, _selection) do
    %{
      selection: nil,
      row: nil,
      descriptions: [],
      claims: @no_claims,
      material: %{here: [], above: [], rest: length(workspace.material)},
      observations: []
    }
  end

  defp shown_at(workspace, row) do
    above = MapSet.new(row.chain, &{:part, &1.key})

    below =
      if row.type == :part, do: placed_under(workspace.outline, row.item), else: MapSet.new()

    own = {row.type, row.key}

    Enum.filter(workspace.descriptions, fn %{places: places} ->
      Enum.any?(places, fn place ->
        place == own or MapSet.member?(above, place) or MapSet.member?(below, place)
      end)
    end)
  end

  # The observations that show a row or are tagged on it, or, for a part,
  # on anything under it.
  defp observations_at(workspace, row) do
    places =
      if row.type == :part,
        do: MapSet.put(placed_under(workspace.outline, row.item), {:part, row.key}),
        else: MapSet.new([{row.type, row.key}])

    Enum.filter(workspace.observations, fn item ->
      Enum.any?(item.shows ++ item.tags, &MapSet.member?(places, &1.place))
    end)
  end

  # The places of the parts and characters under `part`.
  defp placed_under(outline, part) do
    for row <- outline, row.item != part, part in row.chain, into: MapSet.new() do
      {row.type, row.key}
    end
  end

  # -- Material and observations --

  # A species' or taxon's material and observations, which `reload/2`
  # reloads together: an observation set aside hides its comments among
  # the material. A taxon's material has no navigator to place it in. The
  # genus' page also lists the observations placed nowhere yet
  # (`unplaced?`), for Jeff to place.
  defp evidence(subject, tree, outline, unplaced?) do
    {materials, observations} =
      case subject do
        {:species, id} -> {Materials.list_for_species(id), Observations.list_for_species(id)}
        {:taxon, id} -> {Materials.list_for_taxon(id), Observations.list_for_taxon(id)}
      end

    material = materials |> material_items(subject, tree) |> ObservationItems.mark_aside()

    unplaced = if unplaced?, do: Observations.list_unplaced(), else: []

    %{
      material: material,
      observations: ObservationItems.items(observations, subject, tree, outline),
      unplaced: ObservationItems.items(unplaced, subject, tree, outline)
    }
    |> Map.merge(
      case subject do
        {:species, _id} -> %{material_places: material_places(material, outline)}
        {:taxon, _id} -> %{}
      end
    )
  end

  @doc """
  Materials as a species' or taxon's workspace shows them
  (`material_item/0`s): each with its role there (nil when it isn't
  linked there, as a comment on an observation may not be) and its about
  links' places, keyed through `tree`, duplicates folded under their
  original when it is among them too.
  """
  @spec material_items([Material.t()], ObservationItems.subject(), [Vocabulary.tree_node()]) ::
          [material_item()]
  def material_items(materials, subject, tree) do
    keys = vocabulary_keys(tree)

    items =
      Enum.map(materials, fn m ->
        links = Enum.filter(m.links, &(link_subject(&1) == subject))

        %{
          material: m,
          role: Enum.min_by(Enum.map(links, & &1.role), &role_rank/1, fn -> nil end),
          places:
            for(l <- links, l.role == "about", place = place(l, keys), uniq: true, do: place),
          duplicates: [],
          observation_aside: false
        }
      end)

    here = MapSet.new(items, & &1.material.id)

    {dups, originals} =
      Enum.split_with(items, &(&1.material.duplicate_of_id in here))

    folded = Enum.group_by(dups, & &1.material.duplicate_of_id)
    Enum.map(originals, &fold(&1, Map.get(folded, &1.material.id, [])))
  end

  # An original with its duplicates folded under it stands for them all: it
  # shows wherever any of them is placed, with the strongest role among
  # them.
  defp fold(item, []), do: item

  defp fold(item, dups) do
    group = [item | dups]

    %{
      item
      | role:
          group
          |> Enum.map(& &1.role)
          |> Enum.reject(&is_nil/1)
          |> Enum.min_by(&role_rank/1, fn -> nil end),
        places: group |> Enum.flat_map(& &1.places) |> Enum.uniq(),
        duplicates: Enum.map(dups, & &1.material)
    }
  end

  defp link_subject(%{species_id: id}) when not is_nil(id), do: {:species, id}
  defp link_subject(%{taxon_id: id}), do: {:taxon, id}

  defp role_rank("about"), do: 0
  defp role_rank("compares"), do: 1
  defp role_rank(_mentions), do: 2

  defp place(%{character_id: id}, keys) when not is_nil(id), do: {:character, keys.characters[id]}
  defp place(%{part_id: id}, keys) when not is_nil(id), do: {:part, keys.parts[id]}
  defp place(_link, _keys), do: nil

  # Every part's and character's key by id, from the parts tree.
  defp vocabulary_keys(tree) do
    nodes =
      Stream.unfold(tree, fn
        [] -> nil
        [node | rest] -> {node, node.children ++ rest}
      end)

    Enum.reduce(nodes, %{parts: %{}, characters: %{}}, fn node, acc ->
      %{
        parts: Map.put(acc.parts, node.part.id, node.part.key),
        characters: Map.merge(acc.characters, Map.new(node.characters, &{&1.id, &1.key}))
      }
    end)
  end

  # The outline's rows with material at or under them, by place: what the
  # navigator's "has data" filter keeps.
  defp material_places(items, outline) do
    placed = MapSet.new(Enum.flat_map(items, & &1.places))

    for row <- outline,
        place = {row.type, row.key},
        MapSet.member?(placed, place) or
          (row.type == :part and Enum.any?(placed, &(&1 in placed_under(outline, row.item)))),
        into: MapSet.new(),
        do: place
  end

  defp material_at(workspace, row) do
    own = {row.type, row.key}

    below =
      if row.type == :part, do: placed_under(workspace.outline, row.item), else: MapSet.new()

    above = MapSet.new(row.chain, &{:part, &1.key}) |> MapSet.delete(own)

    {here, others} =
      Enum.split_with(workspace.material, fn item ->
        Enum.any?(item.places, &(&1 == own or MapSet.member?(below, &1)))
      end)

    {above, rest} =
      Enum.split_with(others, fn item -> Enum.any?(item.places, &MapSet.member?(above, &1)) end)

    %{here: here, above: above, rest: length(rest)}
  end

  @doc "The material panels' filters as they start: everything, any role, no keyword."
  @spec material_filter() :: material_filter()
  def material_filter, do: %{role: "all", show: "all", keyword: ""}

  @doc """
  Filters material items: by role (`"about"` or `"mentions"`, compares
  counting as about), by what to show (`"unreviewed"`: never reviewed;
  `"set_aside"`: set aside only; `"all"`: everything, which the panels show
  with the set-aside apart, `set_aside?/1`), and by keywords: an item
  matches when its text or a duplicate's contains every word,
  case-insensitively, or when the keyword is its key or a duplicate's. An
  item shows when it or any of its duplicates is never reviewed or set
  aside, or as set aside when its observation is.
  """
  @spec filter_material([material_item()], material_filter()) :: [material_item()]
  def filter_material(items, filter) do
    words = String.split(filter.keyword)

    Enum.filter(items, fn item ->
      role?(item, filter.role) and
        (Enum.any?([item.material | item.duplicates], &show?(&1, filter.show)) or
           (filter.show == "set_aside" and item.observation_aside)) and
        keyword?(item, words)
    end)
  end

  @doc """
  Whether an item belongs with the set-aside material: it and every
  duplicate folded under it are set aside (`own_set_aside?/1`), or the
  observation it comments on is.
  """
  @spec set_aside?(material_item()) :: boolean()
  def set_aside?(item), do: item.observation_aside or own_set_aside?(item)

  @doc "Whether an item and every duplicate folded under it are set aside, by their own marks."
  @spec own_set_aside?(material_item()) :: boolean()
  def own_set_aside?(item), do: Enum.all?([item.material | item.duplicates], & &1.set_aside)

  defp role?(_item, "all"), do: true
  defp role?(%{role: "mentions"}, role), do: role == "mentions"
  defp role?(_about_or_compares, role), do: role == "about"

  defp show?(%Material{triage_state: state}, "unreviewed"), do: state == "unreviewed"
  defp show?(%Material{set_aside: set_aside}, "set_aside"), do: set_aside
  defp show?(_material, _all), do: true

  defp keyword?(_item, []), do: true

  defp keyword?(item, words) do
    materials = [item.material | item.duplicates]

    Enum.any?(materials, &(&1.external_key in words)) or
      Enum.any?(materials, &Like.contains_all?(&1.text, words))
  end

  # -- A higher taxon --

  @doc """
  Loads a higher taxon's workspace from its path of names below the genus
  (`[]` for the genus), or nil for a path that names no taxon: the taxon,
  the taxa above it (the genus first), its child taxa with their species
  counts, the species placed directly in it, the material linked to it
  (`material_item/0`s; not its species' material, which is on theirs), the
  observations placed at it (and, for the genus, those placed nowhere yet,
  `unplaced`), with the vocabulary as an outline (`tree`, `outline`) for
  what they show, and Oak Compendium's sections on it with their
  citations.
  """
  @spec taxon_workspace([String.t()]) :: map() | nil
  def taxon_workspace(path) do
    with {:ok, taxa} <- Taxonomy.resolve_path(path),
         %Taxon{} = genus <- Taxonomy.get_genus() do
      [taxon | above] = Enum.reverse([genus | taxa])
      sections = Sections.list_for({:taxon, taxon.id})
      tree = Vocabulary.tree()
      outline = outline(tree)

      %{
        subject: {:taxon, taxon.id},
        tree: tree,
        outline: outline,
        sections: sections,
        section_citations: section_citations(sections)
      }
      |> Map.merge(evidence({:taxon, taxon.id}, tree, outline, path == []))
      |> Map.merge(taxon_record(taxon, Enum.reverse(above), path))
    else
      _ -> nil
    end
  end

  # The taxon record and its place in the tree, which the taxon editor
  # writes (`reload/2`'s `:record`).
  defp taxon_record(taxon, ancestors, path) do
    %{
      taxon: taxon,
      path: path,
      ancestors: ancestors,
      children:
        taxon |> Taxonomy.get_children() |> Enum.map(&%{taxon: &1, path: path ++ [&1.name]}),
      species: Taxonomy.get_species_in_taxon(path)
    }
  end

  # -- The sources --

  @doc """
  The sources page's workspace: every source by name, with its authored
  date (`Source.with_authored/1`), and how many species rows, claims and
  sections it has (`source_row/0`s). Its `subject` is `{:sources, :all}`.
  """
  @spec sources() :: %{subject: {:sources, :all}, sources: [source_row()]}
  def sources do
    rows = Sources.count_rows_by_source()
    claims = Claims.count_by_source()
    sections = Sections.count_by_source()

    %{
      subject: {:sources, :all},
      sources:
        for source <- Sources.list_sources() do
          %{
            source: Source.with_authored(source),
            species: Map.get(rows, source.id, 0),
            claims: Map.get(claims, source.id, 0),
            sections: Map.get(sections, source.id, 0)
          }
        end
    }
  end

  # -- The palette --

  @max_shown 8

  @doc """
  The palette's query. The first name in it scopes the rest of the query:
  a species' epithet, alone or after the genus ("alba", "Quercus alba"), or
  a higher taxon's name, after a rank to pick one of several with that
  name ("sect. Quercus"; alone, the outermost). The genus' name alone is a
  word like any other, so "Quercus" finds the taxa and text that say it.
  Without a name, the query is scoped to `scope`: the current species
  (`{:species, species}`), the current taxon (`{:taxon, taxon}`) or
  everything (`:all`). The other words must all match,
  case-insensitively.

  Returns the scope used, the other words, and each group's first
  #{@max_shown} items with its total:

    * `go_to`: taxa and species whose name matches, the scoped species'
      parts and characters whose path, label or key matches, and the
      sources whose name matches, with the sources page when the words
      match "sources" (the scope itself when there are no other words);
    * `sections`: Oak Compendium's sections within the scope (about the
      scoped species, or the scoped taxon, its taxa or its species) whose
      text contains every word, each with what it is about;
    * `sources_say`: sources' claims within the scope whose value as
      written contains every word, then description fields that do;
    * `material`: Jeff's material within the scope (linked to the scoped
      species, or to the scoped taxon, its taxa or its species) whose text
      contains every word, each with its `home`: the scoped species, else
      the species or taxon it is about (or else linked to), else nil for
      material linked to nothing (aimed at an article).
  """
  @spec lookup(String.t(), {:species, SpeciesSchema.t()} | {:taxon, Taxon.t()} | :all) :: %{
          scope: {:species, SpeciesSchema.t()} | {:taxon, Taxon.t()} | :all,
          words: [String.t()],
          go_to: %{items: [map()], total: non_neg_integer()},
          sections: %{items: [map()], total: non_neg_integer()},
          sources_say: %{items: [map()], total: non_neg_integer()},
          material: %{items: [map()], total: non_neg_integer()}
        }
  def lookup(query, scope) do
    species = Species.list_all_species()
    taxa = taxa_rows()
    genus = Taxonomy.get_genus()
    names = %{species: species, taxa: taxa, genus: genus && String.downcase(genus.name)}
    {scope, words} = scope_by_name(String.split(query), names, scope)

    # The traits outline, loaded once for the groups that read it.
    outline = if words == [], do: [], else: outline(Vocabulary.tree())

    %{
      scope: scope,
      words: words,
      go_to: group(go_to(scope, words, species, taxa, outline)),
      sections: group(section_hits(scope, words, species, taxa)),
      sources_say: group(sources_say(scope, words, species, outline)),
      material: group(material_hits(scope, words, species, taxa))
    }
  end

  @doc "How many items each of the palette's groups shows."
  @spec max_shown() :: pos_integer()
  def max_shown, do: @max_shown

  defp group(items), do: %{items: Enum.take(items, @max_shown), total: length(items)}

  @ranks %{
    "subg." => "subgenus",
    "subg" => "subgenus",
    "subgenus" => "subgenus",
    "sect." => "section",
    "sect" => "section",
    "section" => "section",
    "subsect." => "subsection",
    "subsect" => "subsection",
    "subsection" => "subsection",
    "cplx." => "complex",
    "cplx" => "complex",
    "complex" => "complex"
  }

  # The first name in the words (lookup/2) becomes the scope, and its words
  # leave the query.
  defp scope_by_name(words, names, scope) do
    words
    |> Enum.with_index()
    |> Enum.find_value({scope, words}, fn {word, i} ->
      case named(String.downcase(word), next_word(words, i), names) do
        nil -> nil
        {named, 1} -> {named, List.delete_at(words, i)}
        {named, 2} -> {named, words |> List.delete_at(i + 1) |> List.delete_at(i)}
      end
    end)
  end

  defp next_word(words, i) do
    case Enum.at(words, i + 1) do
      nil -> nil
      word -> String.downcase(word)
    end
  end

  # What a word names, with how many words the name takes: a rank and a
  # taxon of that rank, the genus and a species, a species, or a taxon
  # whose name isn't the genus'.
  defp named(word, next, names) do
    ranked_taxon(Map.get(@ranks, word), next, names) ||
      genus_species(word == names.genus, next, names) ||
      one_word(species_named(word, names), 1) ||
      one_word(word != names.genus && taxon_named(word, nil, names), 1)
  end

  defp ranked_taxon(level, next, names) when is_binary(level) and is_binary(next),
    do: one_word(taxon_named(next, level, names), 2)

  defp ranked_taxon(_level, _next, _names), do: nil

  defp genus_species(true, next, names) when is_binary(next),
    do: one_word(species_named(next, names), 2)

  defp genus_species(_genus?, _next, _names), do: nil

  defp one_word(nil, _n), do: nil
  defp one_word(false, _n), do: nil
  defp one_word(named, n), do: {named, n}

  defp species_named(word, names) do
    case Enum.find(names.species, &(bare(&1.scientific_name) == word)) do
      nil -> nil
      sp -> {:species, sp}
    end
  end

  # A higher taxon by name (and rank, when given), the outermost of several.
  defp taxon_named(word, level, names) do
    names.taxa
    |> Enum.filter(
      &(&1.path != [] and String.downcase(&1.taxon.name) == word and
          (is_nil(level) or &1.taxon.level == level))
    )
    |> Enum.min_by(& &1.depth, fn -> nil end)
    |> case do
      nil -> nil
      row -> {:taxon, row.taxon}
    end
  end

  defp bare(name), do: name |> Species.bare_name() |> String.downcase()

  defp go_to(scope, [], _species, taxa, _outline) do
    case scope do
      {:species, sp} ->
        [species_item(sp)]

      {:taxon, taxon} ->
        taxa |> Enum.filter(&(&1.taxon.id == taxon.id)) |> Enum.map(&taxon_item/1)

      :all ->
        []
    end
  end

  defp go_to(scope, words, species, taxa, outline) do
    Enum.map(Enum.filter(taxa, &Like.contains_all?(&1.taxon.name, words)), &taxon_item/1) ++
      Enum.map(
        Enum.filter(species, &Like.contains_all?(&1.scientific_name, words)),
        &species_item/1
      ) ++
      trait_items(scope, words, outline) ++
      source_items(words)
  end

  defp trait_items({:species, sp}, words, outline) do
    for row <- outline,
        Like.contains_all?(
          Enum.map_join(row.chain, " ", & &1.name) <> " " <> row.label <> " " <> row.key,
          words
        ) do
      %{
        type: row.type,
        species: sp.scientific_name,
        key: row.key,
        label: trait_label(row)
      }
    end
  end

  defp trait_items(_scope, _words, _outline), do: []

  defp source_items(words) do
    page = if Like.contains_all?("sources", words), do: [%{type: :sources}], else: []

    page ++
      for source <- Sources.list_sources(),
          Like.contains_all?(source.name, words),
          do: %{type: :source, source: source}
  end

  defp trait_label(%{type: :part, chain: chain}), do: Enum.map_join(chain, " › ", & &1.name)

  defp trait_label(%{type: :character, chain: chain, label: label}),
    do: Enum.map_join(chain, " › ", & &1.name) <> " › " <> label

  defp taxon_item(row), do: %{type: :taxon, taxon: row.taxon, path: row.path}
  defp species_item(sp), do: %{type: :species, species: sp.scientific_name, hybrid: sp.is_hybrid}

  defp sources_say(_scope, [], _species, _outline), do: []

  defp sources_say(scope, words, species, outline) do
    names = Map.new(species, &{&1.id, &1.scientific_name})
    ids = scope_species_ids(scope, species)

    claim_hits(words, ids, names, outline) ++ description_hits(words, ids, names, outline)
  end

  defp claim_hits(words, ids, names, outline) do
    case Claims.search(words, ids) do
      [] ->
        []

      claims ->
        sources = Map.new(Sources.list_sources(), &{&1.id, &1})

        rows =
          for row <- outline,
              row.type == :character,
              into: %{},
              do: {row.item.id, row}

        hits =
          for claim <- claims, row = claim.character_id && rows[claim.character_id] do
            %{
              type: :claim,
              species: Map.get(names, claim.species_id),
              source: Map.fetch!(sources, claim.source_id),
              claim: claim,
              label: trait_label(row),
              text: claim.value_as_written,
              place: {:character, row.key}
            }
          end

        by_species(hits)
    end
  end

  # Hits by species name: the searches order them by species id, which is
  # only the order the species were added in. The sort keeps each species'
  # own hits in the order they came, and puts a taxon's (no species) last.
  defp by_species(hits),
    do: Enum.sort_by(hits, &{is_nil(&1.species), String.downcase(&1.species || "")})

  defp description_hits(words, ids, names, outline) do
    words
    |> Sources.search_descriptions(ids)
    |> Enum.map(fn hit ->
      %{
        type: :description,
        species: Map.get(names, hit.species_source.species_id),
        source: hit.species_source.source,
        field: hit.field,
        text: hit.text,
        place: hit.field |> Fields.places() |> home(outline)
      }
    end)
    |> by_species()
  end

  defp material_hits(_scope, [], _species, _taxa), do: []

  defp material_hits(scope, words, species, taxa) do
    names = Map.new(species, &{&1.id, &1.scientific_name})
    paths = Map.new(taxa, &{&1.taxon.id, &1.path})

    words
    |> Materials.search(subjects_scope(scope, species))
    |> Enum.map(fn m ->
      %{type: :material, material: m, home: material_home(m, scope, names, paths)}
    end)
  end

  defp section_hits(_scope, [], _species, _taxa), do: []

  defp section_hits(scope, words, species, taxa) do
    names = Map.new(species, &{&1.id, &1.scientific_name})
    paths = Map.new(taxa, &{&1.taxon.id, &1})

    for section <- Sections.search(words, subjects_scope(scope, species)) do
      about =
        case section do
          %{species_id: nil, taxon_id: id} -> %{species: nil, taxon: paths[id]}
          %{species_id: id} -> %{species: names[id], taxon: nil}
        end

      %{
        type: :section,
        section: section,
        species: about.species,
        taxon: about.taxon && about.taxon.taxon,
        path: about.taxon && about.taxon.path,
        label: Kinds.label(section.kind),
        text: section.text
      }
    end
    |> by_species()
  end

  # The species and taxa a scope covers, as material and section searches
  # take them: everything, a species, or a taxon with its taxa and their
  # species.
  defp subjects_scope(:all, _species), do: :all
  defp subjects_scope({:species, sp}, _species), do: %{species: [sp.id], taxa: []}

  defp subjects_scope({:taxon, taxon}, species),
    do: %{species: scope_species_ids({:taxon, taxon}, species), taxa: Taxonomy.subtree_ids(taxon)}

  # Where a palette hit opens: the scoped species, else what it is about,
  # else what it is linked to at all.
  defp material_home(_material, {:species, sp}, _names, _paths),
    do: {:species, sp.scientific_name}

  defp material_home(material, _scope, names, paths) do
    links = Enum.sort_by(material.links, &role_rank(&1.role))

    Enum.find_value(links, fn
      %{species_id: id} when not is_nil(id) -> {:species, names[id]}
      %{taxon_id: id} -> {:taxon, paths[id]}
    end)
  end

  defp scope_species_ids(:all, _species), do: :all
  defp scope_species_ids({:species, sp}, _species), do: [sp.id]

  defp scope_species_ids({:taxon, taxon}, species) do
    ids = MapSet.new(Taxonomy.subtree_ids(taxon))
    for sp <- species, MapSet.member?(ids, sp.taxon_id), do: sp.id
  end

  # -- The cite picker --

  @doc """
  The cite picker's query in a workspace, in memory: an iNat observation
  (the query as its number or its URL), then, into a section (`:section`),
  Oak Compendium's conclusions whose character or value holds every word,
  then the sources' claims whose character, value, words or source name
  do, then
  Jeff's material whose text does. Each list shows its first
  #{@max_shown}; claims by trait in the navigator's order, then by source. A taxon's workspace has material only. Claims and
  material cite whole; a passage is cited by selecting it on its card.
  """
  @spec cite_lookup(map(), String.t(), :conclusion | :section) :: %{
          observation: pos_integer() | nil,
          traits: [claim_item()],
          claims: [claim_item()],
          material: [material_item()]
        }
  def cite_lookup(workspace, query, into \\ :conclusion) do
    words = String.split(query)
    outline = Map.get(workspace, :outline, [])
    titles = Map.new(outline, &{{&1.type, &1.key}, row_title(&1)})

    # By trait in the navigator's order, then by source, before the first
    # few are taken: not in the order the claims were made.
    rank = outline |> Enum.with_index() |> Map.new(fn {row, i} -> {{row.type, row.key}, i} end)

    {own, others} =
      workspace
      |> Map.get(:claims, [])
      |> Enum.sort_by(
        &{Map.get(rank, &1.place, length(outline)), String.downcase(&1.source.name)}
      )
      |> Enum.split_with(&oak_compendium?/1)

    %{
      observation: observation_id(query),
      traits:
        if(into == :section,
          do:
            own
            |> Enum.filter(&claim_says?(&1, [titles[&1.place] || ""], words))
            |> Enum.take(@max_shown),
          else: []
        ),
      claims:
        others
        |> Enum.filter(&claim_says?(&1, [titles[&1.place] || ""], words))
        |> Enum.take(@max_shown),
      material:
        workspace.material
        |> Enum.filter(&(words != [] and Like.contains_all?(&1.material.text, words)))
        |> Enum.take(@max_shown)
    }
  end

  defp oak_compendium?(item), do: item.source.kind == "oak_compendium"

  defp claim_says?(_item, _also, []), do: false

  defp claim_says?(item, also, words),
    do:
      Like.contains_all?(
        Enum.join([item.shown, item.as_written || "", item.source.name | also], " "),
        words
      )

  @doc """
  An iNat observation's number from a query, the number itself or an
  observation's URL (`Oaks.INaturalist.parse_observation_id/1`), as an
  integer, or nil.

      iex> Oaks.Workbench.observation_id("https://www.inaturalist.org/observations/12345")
      12345
      iex> Oaks.Workbench.observation_id("12345")
      12345
      iex> Oaks.Workbench.observation_id("nigra")
      nil
  """
  @spec observation_id(String.t()) :: pos_integer() | nil
  def observation_id(query) do
    with {:ok, digits} <- Oaks.INaturalist.parse_observation_id(query),
         n when n > 0 <- String.to_integer(digits) do
      n
    else
      _ -> nil
    end
  end
end
