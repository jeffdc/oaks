defmodule Oaks.Workbench do
  @moduledoc """
  The workbench's read models: what Jeff's editor-only workbench shows,
  composed in memory from the contexts' public functions. It owns no
  tables, like `Oaks.Search` and `Oaks.Stats`.

    * `index/0`: every species with what it has, and the higher taxa.
    * `species_workspace/1`: one species, loaded once: its names, its
      source rows' descriptions, Jeff's material on it, and the vocabulary
      as the navigator's outline.
    * `taxon_workspace/1`: a higher taxon, its member taxa and species, and
      its material.
    * `context/2`: what the context panel shows for a selection.
    * `filter_material/2`: the material panels' filters.
    * `lookup/2`: the palette's query.

  Sources' descriptions are read in place from `species_sources`, each
  field shown whole and verbatim where `Oaks.Workbench.Fields` places it
  (docs/facts-expansion/workbench-v1-step1.md, section 4). Jeff's material
  is private: this module and `OaksWeb.Workbench.*` are the only callers of
  `Oaks.Materials` (section 6). Step 1 is read-only: nothing here writes.
  """

  alias Oaks.Images
  alias Oaks.Like
  alias Oaks.Materials
  alias Oaks.Materials.Material
  alias Oaks.Sources
  alias Oaks.Sources.SpeciesSource
  alias Oaks.Species
  alias Oaks.Species.Species, as: SpeciesSchema
  alias Oaks.Taxonomy
  alias Oaks.Taxonomy.Taxon
  alias Oaks.Vocabulary
  alias Oaks.Workbench.Fields

  @typedoc "A navigator selection: a part or character by key, or an entry."
  @type selection :: {:part, String.t()} | {:character, String.t()} | {:entry, String.t()} | nil

  @typedoc """
  One source's description for one field: the row it is in, its source, the
  field, its text and where it shows (`Fields.place/1`).
  """
  @type description :: %{
          row: SpeciesSource.t(),
          source: Oaks.Sources.Source.t(),
          field: atom(),
          text: String.t(),
          place: Fields.place()
        }

  @typedoc """
  A row of the navigator's traits outline: a part or a character, its
  depth, and `chain`, the parts from the root down to it (its own part
  last).
  """
  @type outline_row :: %{
          type: :part | :character,
          key: String.t(),
          label: String.t(),
          depth: non_neg_integer(),
          chain: [Vocabulary.Part.t()],
          item: Vocabulary.Part.t() | Vocabulary.Character.t()
        }

  @typedoc """
  A material as a workspace shows it: the material, its role on the
  workspace's species or taxon (about over compares over mentions), where
  its about links place it (parts and characters, by key), and the
  duplicates folded under it.
  """
  @type material_item :: %{
          material: Material.t(),
          role: String.t(),
          places: [Fields.place()],
          duplicates: [Material.t()]
        }

  @typedoc """
  The material panels' filters: the role (`"all"`, `"about"` or
  `"mentions"`), what to show (`"all"`, `"unreviewed"` for never reviewed,
  or `"set_aside"`) and keywords (every word in the text, or one material's
  key).
  """
  @type material_filter :: %{role: String.t(), show: String.t(), keyword: String.t()}

  @entries ~w(names range notes material hybrids)

  @no_material %{about: 0, new: 0, set_aside: 0, unreviewed: 0}

  @doc "The navigator's entries, as `?e=` takes them."
  @spec entries() :: [String.t()]
  def entries, do: @entries

  # -- The index --

  @doc """
  Every species, by name, with how many sources describe it, how much of
  Jeff's material is about it (`Materials.count_by_species/0`), and whether
  he has worked on it (`mine`: Oak Compendium describes it or material is
  about it); and every higher taxon in tree order, with its path below the
  genus (as `taxon_workspace/1` takes it), its depth, its species count and
  its material counts.
  """
  @spec index() :: %{species: [map()], taxa: [map()]}
  def index do
    counts = Sources.count_descriptions_by_species()
    mine = Sources.species_ids_described_by("oak_compendium")
    material = Materials.count_by_species()

    species =
      Enum.map(Species.list_all_species(), fn sp ->
        material = Map.get(material, sp.id, @no_material)

        %{
          name: sp.scientific_name,
          hybrid: sp.is_hybrid,
          descriptions: Map.get(counts, sp.id, 0),
          material: material,
          mine: MapSet.member?(mine, sp.id) or material.about > 0
        }
      end)

    counts = Map.new(Taxonomy.list_taxa_with_counts(), &{&1.id, &1.species_count})
    material = Materials.count_by_taxon()

    taxa =
      Enum.map(taxa_rows(), fn row ->
        Map.merge(row, %{
          species_count: Map.get(counts, row.taxon.id, 0),
          material: Map.get(material, row.taxon.id, @no_material)
        })
      end)

    %{species: species, taxa: taxa}
  end

  # Every taxon in tree order, with its path below the genus and its depth.
  defp taxa_rows do
    Enum.map(Taxonomy.list_taxa_with_ancestors(), fn %{taxon: taxon, ancestors: ancestors} ->
      %{taxon: taxon, path: taxon_path(ancestors ++ [taxon]), depth: length(ancestors)}
    end)
  end

  # A taxon's path below the genus: the names /workbench/taxa/*path takes.
  defp taxon_path(taxa), do: for(t <- taxa, t.level != "genus", do: t.name)

  # -- A species --

  @doc """
  Loads a species' workspace by scientific name, or nil for an unknown
  name: the species (parents and names preloaded), its placement, its
  source rows in the source order (`Species.ordered_sources/1`) and the
  one its public page opens on, its descriptions, the traits outline
  with each row's marker, Jeff's material on it (`material_item/0`s) and
  the outline rows it is placed at or under, its hybrids and its photo
  count.
  """
  @spec species_workspace(String.t()) :: map() | nil
  def species_workspace(name) do
    with %SpeciesSchema{} = species <- Species.get_species_with_parents(name) do
      rows = species.id |> Sources.list_species_sources() |> Species.ordered_sources()
      common_names = Species.common_names_by_source(species.names)
      descriptions = descriptions(rows)
      tree = Vocabulary.tree()
      outline = outline(tree)

      material =
        material_items(Materials.list_for_species(species.id), {:species, species.id}, tree)

      %{
        species: species,
        placement: Species.placement(species),
        common_names: common_names,
        common_name: Enum.find_value(rows, &List.first(Map.get(common_names, &1.source_id, []))),
        synonyms: Species.synonyms(species.names),
        sources: rows,
        shown_source: Species.default_source(rows),
        descriptions: descriptions,
        outline: outline,
        markers: markers(outline, descriptions),
        material: material,
        material_places: material_places(material, outline),
        hybrids: Species.hybrids_with_other_parent(species),
        photo_count: species |> Images.count_by_status() |> Map.get("ready", 0)
      }
    end
  end

  defp descriptions(rows) do
    for row <- rows,
        field <- Fields.fields(),
        text = Map.get(row, field),
        is_binary(text) and String.trim(text) != "",
        do: %{row: row, source: row.source, field: field, text: text, place: Fields.place(field)}
  end

  @doc """
  Flattens the parts tree (`Vocabulary.tree/0`) into the navigator's
  rows: each part, then its characters, then its child parts, depth first.
  A part whose only character bears its name, with no child parts, is that
  character's row alone, so the navigator doesn't list the name twice.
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
    [character_row(character, chain ++ [part], depth)]
  end

  defp outline_part(%{part: part, characters: characters, children: children}, chain, depth) do
    chain = chain ++ [part]

    [%{type: :part, key: part.key, label: part.name, depth: depth, chain: chain, item: part}] ++
      Enum.map(characters, &character_row(&1, chain, depth + 1)) ++
      Enum.flat_map(children, &outline_part(&1, chain, depth + 1))
  end

  defp character_row(character, chain, depth) do
    %{
      type: :character,
      key: character.key,
      label: character.label,
      depth: depth,
      chain: chain,
      item: character
    }
  end

  # Each outline row's marker: :description when a source's description
  # field is placed at it, :none otherwise. Claims add Oak Compendium's
  # and other sources' markers in step 1's fourth PR.
  defp markers(outline, descriptions) do
    placed = MapSet.new(descriptions, & &1.place)
    Map.new(outline, &{&1.key, marker(&1, placed)})
  end

  defp marker(row, placed),
    do: if(MapSet.member?(placed, {row.type, row.key}), do: :description, else: :none)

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

  And Jeff's material: for a character, what is linked to it (`here`),
  then what is linked to the parts it is in (`above`); for a part, what is
  linked to it or anything under it, then to the parts above it; `rest`
  counts the species' other material, one click away. The material entry
  has all of it; anything else has none, and `rest` counts it all.

  An unknown key gives `%{selection: nil, ...}`, as nothing selected.
  """
  @spec context(map(), selection()) :: %{
          selection: selection(),
          row: outline_row() | nil,
          descriptions: [description()],
          material: %{here: [material_item()], above: [material_item()], rest: non_neg_integer()}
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
          material: material_at(workspace, row)
        }
    end
  end

  def context(workspace, {:entry, entry} = selection) when entry in @entries do
    descriptions = Enum.filter(workspace.descriptions, &(&1.place == selection))

    material =
      if entry == "material",
        do: %{here: workspace.material, above: [], rest: 0},
        else: %{here: [], above: [], rest: length(workspace.material)}

    %{selection: selection, row: nil, descriptions: descriptions, material: material}
  end

  def context(workspace, _selection) do
    %{
      selection: nil,
      row: nil,
      descriptions: [],
      material: %{here: [], above: [], rest: length(workspace.material)}
    }
  end

  defp shown_at(workspace, row) do
    above = MapSet.new(row.chain, &{:part, &1.key})

    below =
      if row.type == :part, do: placed_under(workspace.outline, row.item), else: MapSet.new()

    own = {row.type, row.key}

    Enum.filter(workspace.descriptions, fn %{place: place} ->
      place == own or MapSet.member?(above, place) or MapSet.member?(below, place)
    end)
  end

  # The places of the parts and characters under `part`.
  defp placed_under(outline, part) do
    for row <- outline, row.item != part, part in row.chain, into: MapSet.new() do
      {row.type, row.key}
    end
  end

  # -- Material --

  # A species' or taxon's material as items: each with its role there and
  # its about links' places, duplicates folded under their original when
  # it is here too.
  defp material_items(materials, subject, tree) do
    keys = vocabulary_keys(tree)

    items =
      Enum.map(materials, fn m ->
        links = Enum.filter(m.links, &(link_subject(&1) == subject))

        %{
          material: m,
          role: Enum.min_by(Enum.map(links, & &1.role), &role_rank/1, fn -> "mentions" end),
          places:
            for(l <- links, l.role == "about", place = place(l, keys), uniq: true, do: place),
          duplicates: []
        }
      end)

    here = MapSet.new(items, & &1.material.id)

    {dups, originals} =
      Enum.split_with(items, &(&1.material.duplicate_of_id in here))

    folded = Enum.group_by(dups, & &1.material.duplicate_of_id, & &1.material)
    Enum.map(originals, &%{&1 | duplicates: Map.get(folded, &1.material.id, [])})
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
  with the set-aside apart), and by keywords: an item matches when its text
  or a duplicate's contains every word, case-insensitively, or when the
  keyword is its key or a duplicate's.
  """
  @spec filter_material([material_item()], material_filter()) :: [material_item()]
  def filter_material(items, filter) do
    words = String.split(filter.keyword)

    Enum.filter(items, fn item ->
      role?(item, filter.role) and show?(item.material, filter.show) and keyword?(item, words)
    end)
  end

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
  counts, the species placed directly in it, and the material linked to it
  (`material_item/0`s; not its species' material, which is on theirs).
  """
  @spec taxon_workspace([String.t()]) :: map() | nil
  def taxon_workspace(path) do
    with {:ok, taxa} <- Taxonomy.resolve_path(path),
         %Taxon{} = genus <- Taxonomy.get_genus() do
      [taxon | above] = Enum.reverse([genus | taxa])
      materials = Materials.list_for_taxon(taxon.id)

      %{
        taxon: taxon,
        path: path,
        ancestors: Enum.reverse(above),
        children:
          taxon |> Taxonomy.get_children() |> Enum.map(&%{taxon: &1, path: path ++ [&1.name]}),
        species: Taxonomy.get_species_in_taxon(path),
        material: material_items(materials, {:taxon, taxon.id}, Vocabulary.tree())
      }
    else
      _ -> nil
    end
  end

  # -- The palette --

  @max_shown 8

  @doc """
  The palette's query. A word that is a species' or a higher taxon's name
  scopes the rest of the query to it; without one, the query is scoped to
  `scope`: the current species (`{:species, species}`), the current taxon
  (`{:taxon, taxon}`) or everything (`:all`). The genus' name is ignored.
  The other words must all match, case-insensitively.

  Returns the scope used, the other words, and each group's first
  #{@max_shown} items with its total:

    * `go_to`: taxa and species whose name matches, and the scoped
      species' parts and characters whose path, label or key matches (the
      scope itself when there are no other words);
    * `sources_say`: description fields within the scope that contain
      every word;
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
          sources_say: %{items: [map()], total: non_neg_integer()},
          material: %{items: [map()], total: non_neg_integer()}
        }
  def lookup(query, scope) do
    species = Species.list_all_species()
    taxa = taxa_rows()
    genus = Taxonomy.get_genus()

    words =
      query
      |> String.split()
      |> Enum.reject(&(genus && String.downcase(&1) == String.downcase(genus.name)))

    {scope, words} = scope_by_name(words, species, taxa, scope)

    %{
      scope: scope,
      words: words,
      go_to: group(go_to(scope, words, species, taxa)),
      sources_say: group(sources_say(scope, words, species)),
      material: group(material_hits(scope, words, species, taxa))
    }
  end

  @doc "How many items each of the palette's groups shows."
  @spec max_shown() :: pos_integer()
  def max_shown, do: @max_shown

  defp group(items), do: %{items: Enum.take(items, @max_shown), total: length(items)}

  # The first word naming a species (or else a non-genus taxon, the
  # outermost of several with that name) becomes the scope.
  defp scope_by_name(words, species, taxa, scope) do
    Enum.find_value(words, {scope, words}, fn word ->
      case named(word, species, taxa) do
        nil -> nil
        named -> {named, List.delete(words, word)}
      end
    end)
  end

  defp named(word, species, taxa) do
    word = String.downcase(word)

    case Enum.find(species, &(bare(&1.scientific_name) == word)) do
      nil -> named_taxon(word, taxa)
      sp -> {:species, sp}
    end
  end

  defp named_taxon(word, taxa) do
    taxa
    |> Enum.filter(&(&1.path != [] and String.downcase(&1.taxon.name) == word))
    |> Enum.min_by(& &1.depth, fn -> nil end)
    |> case do
      nil -> nil
      row -> {:taxon, row.taxon}
    end
  end

  defp bare(name), do: name |> Species.bare_name() |> String.downcase()

  defp go_to(scope, [], _species, taxa) do
    case scope do
      {:species, sp} ->
        [species_item(sp)]

      {:taxon, taxon} ->
        taxa |> Enum.filter(&(&1.taxon.id == taxon.id)) |> Enum.map(&taxon_item/1)

      :all ->
        []
    end
  end

  defp go_to(scope, words, species, taxa) do
    Enum.map(Enum.filter(taxa, &Like.contains_all?(&1.taxon.name, words)), &taxon_item/1) ++
      Enum.map(
        Enum.filter(species, &Like.contains_all?(&1.scientific_name, words)),
        &species_item/1
      ) ++
      trait_items(scope, words)
  end

  defp trait_items({:species, sp}, words) do
    for row <- outline(Vocabulary.tree()),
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

  defp trait_items(_scope, _words), do: []

  defp trait_label(%{type: :part, chain: chain}), do: Enum.map_join(chain, " › ", & &1.name)

  defp trait_label(%{type: :character, chain: chain, label: label}),
    do: Enum.map_join(chain, " › ", & &1.name) <> " › " <> label

  defp taxon_item(row), do: %{type: :taxon, taxon: row.taxon, path: row.path}
  defp species_item(sp), do: %{type: :species, species: sp.scientific_name, hybrid: sp.is_hybrid}

  defp sources_say(_scope, [], _species), do: []

  defp sources_say(scope, words, species) do
    names = Map.new(species, &{&1.id, &1.scientific_name})

    words
    |> Sources.search_descriptions(scope_species_ids(scope, species))
    |> Enum.map(fn hit ->
      %{
        type: :description,
        species: Map.get(names, hit.species_source.species_id),
        source: hit.species_source.source,
        field: hit.field,
        text: hit.text,
        place: Fields.place(hit.field)
      }
    end)
  end

  defp material_hits(_scope, [], _species, _taxa), do: []

  defp material_hits(scope, words, species, taxa) do
    names = Map.new(species, &{&1.id, &1.scientific_name})
    paths = Map.new(taxa, &{&1.taxon.id, &1.path})

    words
    |> Materials.search(material_scope(scope, species))
    |> Enum.map(fn m ->
      %{type: :material, material: m, home: material_home(m, scope, names, paths)}
    end)
  end

  defp material_scope(:all, _species), do: :all
  defp material_scope({:species, sp}, _species), do: %{species: [sp.id], taxa: []}

  defp material_scope({:taxon, taxon}, species),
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
end
