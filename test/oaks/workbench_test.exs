defmodule Oaks.WorkbenchTest do
  use Oaks.DataCase

  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Sources
  alias Oaks.Workbench
  alias Oaks.Workbench.Fields

  doctest Oaks.Workbench.Fields

  # The parts and characters the old fields are placed at, as the seed
  # vocabulary keys them: leaf › lower surface › domatia, acorn, and plant ›
  # growth form.
  defp vocabulary(_context) do
    plant = part_fixture(key: "plant", name: "plant", position: 0)
    leaf = part_fixture(key: "leaf", name: "leaf", position: 1)
    lower = part_fixture(key: "leaf.lower-surface", name: "lower surface", parent_id: leaf.id)
    acorn = part_fixture(key: "acorn", name: "acorn", position: 2)

    presence = property_fixture(kind: "presence")

    domatia =
      character_fixture(
        key: "leaf.lower-surface.domatia",
        label: "lower surface: domatia",
        part_id: lower.id,
        property_id: presence.id
      )

    growth_form =
      character_fixture(key: "plant.growth-form", label: "growth form", part_id: plant.id)

    %{
      plant: plant,
      leaf: leaf,
      lower: lower,
      acorn: acorn,
      domatia: domatia,
      growth_form: growth_form
    }
  end

  describe "Fields" do
    test "places every description field of a source row" do
      assert Enum.sort(Fields.fields()) == Enum.sort(Sources.description_fields())
    end

    test "puts each old field at the traits of the section kind it became" do
      assert Fields.places(:leaves) == [{:part, "leaf"}, {:character, "plant.fall-color"}]
      assert Fields.places(:fruits) == [{:part, "acorn"}]
      assert Fields.places(:buds) == [{:part, "bud"}]
      assert Fields.places(:twigs) == [{:part, "twig"}, {:part, "branch"}]
      assert Fields.places(:bark) == [{:part, "bark"}]
      assert Fields.places(:flowers) == [{:part, "flower"}]
      assert {:character, "plant.height"} in Fields.places(:growth_habit)
      assert {:character, "plant.growth-form"} in Fields.places(:growth_habit)
      assert {:character, "plant.hardiness"} in Fields.places(:hardiness_habitat)
      assert Fields.places(:range) == [{:entry, "range"}]
      assert Fields.places(:miscellaneous) == [{:entry, "notes"}]
      assert Fields.places(:url) == []
    end
  end

  describe "species_workspace/1 and context/2" do
    setup :vocabulary

    setup do
      species = species_fixture()
      book = source_fixture(name: "Book #{System.unique_integer([:positive])}", kind: "book")
      website = source_fixture()

      species_source_fixture(species, book,
        leaves: "Leaves of the book.",
        fruits: "Acorns of the book.",
        growth_habit: "A tree.",
        range: "Book range.",
        miscellaneous: "Book notes."
      )

      species_source_fixture(species, website,
        leaves: "Leaves of the site.",
        bark: "   ",
        url: "https://example.org/sp"
      )

      %{species: species, book: book, website: website}
    end

    test "is nil for an unknown name" do
      assert Workbench.species_workspace("no-such-species") == nil
    end

    test "loads the species' descriptions, blank fields left out", %{species: species} do
      ws = Workbench.species_workspace(species.scientific_name)

      assert ws.species.id == species.id
      fields = Enum.map(ws.descriptions, &{&1.source.name, &1.field})
      refute Enum.any?(fields, fn {_source, field} -> field == :bark end)
      assert length(ws.descriptions) == 6
    end

    test "a character shows its part's field, from every source, whole", %{species: species} do
      ws = Workbench.species_workspace(species.scientific_name)
      context = Workbench.context(ws, {:character, "leaf.lower-surface.domatia"})

      assert context.row.key == "leaf.lower-surface.domatia"

      assert Enum.map(context.descriptions, & &1.text) |> Enum.sort() ==
               ["Leaves of the book.", "Leaves of the site."]
    end

    test "a part shows its own field and what is placed under it", %{species: species} do
      ws = Workbench.species_workspace(species.scientific_name)

      assert [%{text: "Acorns of the book."}] =
               Workbench.context(ws, {:part, "acorn"}).descriptions

      assert [%{text: "A tree.", field: :growth_habit}] =
               Workbench.context(ws, {:part, "plant"}).descriptions

      assert [%{text: "A tree."}] =
               Workbench.context(ws, {:character, "plant.growth-form"}).descriptions

      assert length(Workbench.context(ws, {:part, "leaf.lower-surface"}).descriptions) == 2
    end

    test "a field shows at every character of its section kind, linked from the first",
         %{species: species, plant: plant} do
      character_fixture(key: "plant.height", label: "height", part_id: plant.id)
      ws = Workbench.species_workspace(species.scientific_name)

      assert [%{text: "A tree.", places: places}] =
               Workbench.context(ws, {:character, "plant.height"}).descriptions

      assert ws.markers["plant.height"] == :others
      # The kind's part trunk isn't in the vocabulary.
      assert hd(places) == {:part, "trunk"}
      assert Workbench.home(places, ws.outline) == {:character, "plant.growth-form"}
    end

    test "the range and notes entries show those fields", %{species: species} do
      ws = Workbench.species_workspace(species.scientific_name)

      assert [%{text: "Book range."}] = Workbench.context(ws, {:entry, "range"}).descriptions
      assert [%{text: "Book notes."}] = Workbench.context(ws, {:entry, "notes"}).descriptions
    end

    test "an unknown key selects nothing", %{species: species} do
      ws = Workbench.species_workspace(species.scientific_name)
      assert %{selection: nil, descriptions: []} = Workbench.context(ws, {:character, "nope"})
    end

    test "marks the rows a description is placed at", %{species: species} do
      ws = Workbench.species_workspace(species.scientific_name)

      assert ws.markers["leaf"] == :others
      assert ws.markers["acorn"] == :others
      assert ws.markers["plant.growth-form"] == :others
      assert ws.markers["leaf.lower-surface"] == :none
      assert ws.markers["leaf.lower-surface.domatia"] == :none
    end

    test "the outline lists a part, its characters, then its child parts", %{species: species} do
      ws = Workbench.species_workspace(species.scientific_name)

      keys = Enum.map(ws.outline, & &1.key)

      assert Enum.take(keys, 6) == [
               "plant",
               "plant.growth-form",
               "leaf",
               "leaf.lower-surface",
               "leaf.lower-surface.domatia",
               "acorn"
             ]
    end
  end

  describe "outline/1" do
    test "folds a part's only character into one row when they share a name" do
      leaf = part_fixture(key: "fold-leaf", name: "fold leaf")
      margin = part_fixture(key: "fold-leaf.margin", name: "margin", parent_id: leaf.id)
      character_fixture(key: "fold-leaf.margin.form", label: "margin", part_id: margin.id)
      lobes = part_fixture(key: "fold-leaf.lobes", name: "lobes", parent_id: leaf.id)

      character_fixture(
        key: "fold-leaf.lobes.per-side",
        label: "lobes per side",
        part_id: lobes.id
      )

      rows =
        Oaks.Vocabulary.tree()
        |> Workbench.outline()
        |> Enum.filter(&String.starts_with?(&1.key, "fold-leaf"))
        |> Enum.map(&{&1.type, &1.key, &1.depth})

      assert rows == [
               {:part, "fold-leaf", 0},
               {:part, "fold-leaf.lobes", 1},
               {:character, "fold-leaf.lobes.per-side", 2},
               {:character, "fold-leaf.margin.form", 1}
             ]
    end
  end

  describe "taxon_workspace/1" do
    test "resolves a path to its taxon, ancestors, children and species" do
      tree = taxon_tree_fixture()
      species = species_fixture(taxon_id: tree.section.id)
      path = [tree.subgenus.name, tree.section.name]

      ws = Workbench.taxon_workspace(path)

      assert ws.taxon.id == tree.section.id
      assert Enum.map(ws.ancestors, & &1.level) == ["genus", "subgenus"]
      assert [%{taxon: %{id: sub_id}, path: child_path}] = ws.children
      assert sub_id == tree.subsection.id
      assert child_path == path ++ [tree.subsection.name]
      assert Enum.map(ws.species, & &1.id) == [species.id]
    end

    test "the empty path is the genus, and a bad path is nil" do
      assert Workbench.taxon_workspace([]).taxon.level == "genus"
      assert Workbench.taxon_workspace(["no such taxon"]) == nil
    end
  end

  describe "index/0" do
    test "counts each species' sources with description text" do
      described = species_fixture()
      bare = species_fixture()
      species_source_fixture(described, source_fixture(), leaves: "Some text.")
      species_source_fixture(described, source_fixture(), range: "More.")
      species_source_fixture(bare, source_fixture(), url: "https://example.org/bare")

      rows = Map.new(Workbench.index().species, &{&1.name, &1.descriptions})

      assert rows[described.scientific_name] == 2
      assert rows[bare.scientific_name] == 0
    end
  end

  describe "lookup/2" do
    setup :vocabulary

    setup do
      n = System.unique_integer([:positive])
      tree = taxon_tree_fixture()
      here = species_fixture(scientific_name: "hereis#{n}", taxon_id: tree.subsection.id)
      there = species_fixture(scientific_name: "thereis#{n}")
      source = source_fixture()

      # Unescaped, "50%" would also match "150 mm" and "0_p" would match "10xp".
      species_source_fixture(here, source,
        fruits: "cup saucer-shaped, 50% covered",
        leaves: "glossy, 10xp"
      )

      species_source_fixture(there, source,
        fruits: "cup saucer-shaped, deep",
        leaves: "100_percent, 150 mm"
      )

      %{here: here, there: there, tree: tree, n: n}
    end

    test "a species name scopes the rest of the query", %{here: here, there: there} do
      result = Workbench.lookup("#{there.scientific_name} saucer", {:species, here})

      assert {:species, %{id: id}} = result.scope
      assert id == there.id
      assert result.words == ["saucer"]
      assert [%{species: name, field: :fruits}] = result.sources_say.items
      assert name == there.scientific_name
    end

    test "without a name, the page's scope holds", %{here: here} do
      result = Workbench.lookup("saucer", {:species, here})

      assert [%{species: name}] = result.sources_say.items
      assert name == here.scientific_name
      assert result.sources_say.total == 1
    end

    test "a taxon name scopes to the species in its subtree", %{here: here, tree: tree} do
      result = Workbench.lookup("#{tree.section.name} saucer", :all)

      assert {:taxon, %{id: id}} = result.scope
      assert id == tree.section.id
      assert Enum.map(result.sources_say.items, & &1.species) == [here.scientific_name]
    end

    test "every other word must match, in the same field", %{here: here, there: there} do
      result = Workbench.lookup("saucer deep", :all)
      names = Enum.map(result.sources_say.items, & &1.species)

      assert there.scientific_name in names
      refute here.scientific_name in names
      assert Workbench.lookup("saucer glossy", {:species, here}).sources_say.items == []
    end

    test "what sources say lists by species name, not in the order the species were added",
         %{n: n} do
      word = "zigzagged#{n}"
      later = species_fixture(scientific_name: "zz#{n}")
      earlier = species_fixture(scientific_name: "aa#{n}")
      species_source_fixture(later, source_fixture(), leaves: word)
      species_source_fixture(earlier, source_fixture(), leaves: word)

      names = Enum.map(Workbench.lookup(word, :all).sources_say.items, & &1.species)

      assert names == [earlier.scientific_name, later.scientific_name]
    end

    test "% and _ match themselves", %{here: here, there: there} do
      percent = Enum.map(Workbench.lookup("50%", :all).sources_say.items, & &1.species)
      assert here.scientific_name in percent
      refute there.scientific_name in percent

      underscore = Enum.map(Workbench.lookup("0_p", :all).sources_say.items, & &1.species)
      assert there.scientific_name in underscore
      refute here.scientific_name in underscore
    end

    test "go to finds the scoped species' parts and characters", %{here: here} do
      result = Workbench.lookup("lower domatia", {:species, here})

      assert [%{type: :character, key: "leaf.lower-surface.domatia", species: name}] =
               Enum.filter(result.go_to.items, &(&1.type in [:part, :character]))

      assert name == here.scientific_name
    end

    test "go to finds species and taxa by name", %{n: n, tree: tree} do
      species = Enum.filter(Workbench.lookup("is#{n}", :all).go_to.items, &(&1.type == :species))
      assert length(species) == 2

      assert [%{type: :taxon, path: path}] =
               Workbench.lookup(tree.subsection.name, :all).go_to.items

      assert List.last(path) == tree.subsection.name
    end

    test "the genus' name scopes only before an epithet; a rank picks a taxon", %{here: here} do
      genus = Oaks.Taxonomy.get_genus()
      subgenus = taxon_fixture(level: "subgenus", parent_id: genus.id)
      section = taxon_fixture(level: "section", name: genus.name, parent_id: subgenus.id)
      epithet = here.scientific_name

      result = Workbench.lookup("#{genus.name} #{epithet} saucer", :all)
      assert {:species, %{id: id}} = result.scope
      assert id == here.id
      assert result.words == ["saucer"]

      result = Workbench.lookup("sect. #{String.downcase(genus.name)} saucer", :all)
      assert {:taxon, %{id: id}} = result.scope
      assert id == section.id
      assert result.words == ["saucer"]

      # Alone, the genus' name is a word: it finds the taxa that bear it.
      result = Workbench.lookup(genus.name, :all)
      assert result.scope == :all
      assert result.words == [genus.name]
      assert section.id in for(%{type: :taxon, taxon: t} <- result.go_to.items, do: t.id)
    end

    test "each group shows at most 8, with its total" do
      for _ <- 1..10,
          do: species_source_fixture(species_fixture(), source_fixture(), bark: "zzplated")

      result = Workbench.lookup("zzplated", :all)
      assert length(result.sources_say.items) == 8
      assert result.sources_say.total == 10
    end
  end

  describe "material" do
    setup :vocabulary

    setup %{leaf: leaf, lower: lower, domatia: domatia, acorn: acorn} do
      n = System.unique_integer([:positive])
      tree = taxon_tree_fixture()
      species = species_fixture(scientific_name: "matsp#{n}", taxon_id: tree.subsection.id)
      other = species_fixture(scientific_name: "matother#{n}")

      on = fn attrs, links ->
        m = material_fixture(attrs)
        for link <- links, do: material_link_fixture(Map.put(link, :material_id, m.id))
        m
      end

      domatia_note =
        on.(%{text: "Tufts in the vein axils #{n}.", written_on: ~D[2026-01-03]}, [
          %{species_id: species.id, character_id: domatia.id}
        ])

      leaf_note =
        on.(%{text: "Leaves glossy above #{n}.", written_on: ~D[2026-01-02]}, [
          %{species_id: species.id, part_id: leaf.id}
        ])

      lower_note =
        on.(%{text: "Lower surface pale #{n}.", written_on: ~D[2026-01-01]}, [
          %{species_id: species.id, part_id: lower.id}
        ])

      acorn_aside =
        on.(%{text: "Acorn set aside #{n}.", set_aside: true, set_aside_by: "jeff"}, [
          %{species_id: species.id, part_id: acorn.id}
        ])

      mention =
        on.(%{text: "Compare with matsp #{n}.", triage_state: "unreviewed"}, [
          %{species_id: other.id},
          %{species_id: species.id, role: "mentions"}
        ])

      copy =
        on.(%{text: "The same, copied #{n}.", duplicate_of_id: leaf_note.id}, [
          %{species_id: species.id}
        ])

      on_section = on.(%{text: "Red oaks bristle #{n}."}, [%{taxon_id: tree.section.id}])
      nowhere = material_fixture(text: "An article's paragraph #{n}.")

      %{
        n: n,
        tree: tree,
        species: species,
        other: other,
        domatia_note: domatia_note,
        leaf_note: leaf_note,
        lower_note: lower_note,
        acorn_aside: acorn_aside,
        mention: mention,
        copy: copy,
        on_section: on_section,
        nowhere: nowhere
      }
    end

    defp ids(items), do: Enum.map(items, & &1.material.id)

    test "a species' material: roles, places, duplicates folded under their original", ctx do
      ws = Workbench.species_workspace(ctx.species.scientific_name)
      items = Map.new(ws.material, &{&1.material.id, &1})

      refute Map.has_key?(items, ctx.copy.id)
      assert [%{id: copy_id}] = items[ctx.leaf_note.id].duplicates
      assert copy_id == ctx.copy.id
      assert items[ctx.leaf_note.id].places == [{:part, "leaf"}]
      assert items[ctx.domatia_note.id].places == [{:character, "leaf.lower-surface.domatia"}]
      assert items[ctx.mention.id].role == "mentions"
      refute Map.has_key?(items, ctx.on_section.id)
    end

    test "a character's context: its material, then its parts', then the rest's count", ctx do
      ws = Workbench.species_workspace(ctx.species.scientific_name)
      context = Workbench.context(ws, {:character, "leaf.lower-surface.domatia"})

      assert ids(context.material.here) == [ctx.domatia_note.id]
      assert ids(context.material.above) == [ctx.leaf_note.id, ctx.lower_note.id]
      # The acorn's and the mention: the rest of the species' material.
      assert context.material.rest == 2
    end

    test "a part shows what is linked to it or under it, then above it", ctx do
      ws = Workbench.species_workspace(ctx.species.scientific_name)

      leaf = Workbench.context(ws, {:part, "leaf"})
      assert ids(leaf.material.here) == [ctx.domatia_note.id, ctx.leaf_note.id, ctx.lower_note.id]
      assert leaf.material.above == []

      lower = Workbench.context(ws, {:part, "leaf.lower-surface"})
      assert ids(lower.material.here) == [ctx.domatia_note.id, ctx.lower_note.id]
      assert ids(lower.material.above) == [ctx.leaf_note.id]

      assert MapSet.member?(ws.material_places, {:part, "leaf"})
      assert MapSet.member?(ws.material_places, {:part, "acorn"})
      refute MapSet.member?(ws.material_places, {:character, "plant.growth-form"})
    end

    test "the material entry has it all; other entries count it as the rest", ctx do
      ws = Workbench.species_workspace(ctx.species.scientific_name)

      assert length(Workbench.context(ws, {:entry, "material"}).material.here) == 5
      assert Workbench.context(ws, {:entry, "range"}).material.rest == 5
      assert Workbench.context(ws, nil).material.rest == 5
    end

    test "filters: role, never reviewed, set aside and keywords or a key", ctx do
      items = Workbench.species_workspace(ctx.species.scientific_name).material
      filter = Workbench.material_filter()

      assert ids(Workbench.filter_material(items, %{filter | role: "mentions"})) ==
               [ctx.mention.id]

      refute ctx.mention.id in ids(Workbench.filter_material(items, %{filter | role: "about"}))

      assert ids(Workbench.filter_material(items, %{filter | show: "unreviewed"})) ==
               [ctx.mention.id]

      assert ids(Workbench.filter_material(items, %{filter | show: "set_aside"})) ==
               [ctx.acorn_aside.id]

      assert ids(Workbench.filter_material(items, %{filter | keyword: "GLOSSY above"})) ==
               [ctx.leaf_note.id]

      # A duplicate's key finds the original it is folded under.
      assert ids(Workbench.filter_material(items, %{filter | keyword: ctx.copy.external_key})) ==
               [ctx.leaf_note.id]

      assert length(Workbench.filter_material(items, filter)) == 5
    end

    test "an original stands for its duplicates: their places, role and state", ctx do
      # As coccinea's c8394522, linked to leaf and acorn, folded under an
      # original linked to the species alone.
      original =
        material_fixture(%{
          text: "The original #{ctx.n}.",
          set_aside: true,
          set_aside_by: "jeff"
        })

      material_link_fixture(
        material_id: original.id,
        species_id: ctx.species.id,
        role: "mentions"
      )

      copy =
        material_fixture(%{
          text: "Its copy #{ctx.n}.",
          duplicate_of_id: original.id,
          triage_state: "unreviewed"
        })

      for part <- [ctx.leaf, ctx.acorn],
          do:
            material_link_fixture(
              material_id: copy.id,
              species_id: ctx.species.id,
              part_id: part.id
            )

      ws = Workbench.species_workspace(ctx.species.scientific_name)
      item = Enum.find(ws.material, &(&1.material.id == original.id))

      assert item.role == "about"
      assert Enum.sort(item.places) == [{:part, "acorn"}, {:part, "leaf"}]
      assert original.id in ids(Workbench.context(ws, {:part, "leaf"}).material.here)
      assert original.id in ids(Workbench.context(ws, {:part, "acorn"}).material.here)

      filter = Workbench.material_filter()

      assert original.id in ids(
               Workbench.filter_material(ws.material, %{filter | show: "unreviewed"})
             )

      assert original.id in ids(
               Workbench.filter_material(ws.material, %{filter | show: "set_aside"})
             )

      assert original.id in ids(Workbench.filter_material(ws.material, %{filter | role: "about"}))

      # Its copy isn't set aside, so it stays with the live material.
      refute Workbench.set_aside?(item)
      assert Workbench.set_aside?(Enum.find(ws.material, &(&1.material.id == ctx.acorn_aside.id)))
    end

    test "a taxon's workspace lists only its own material", ctx do
      section = Workbench.taxon_workspace([ctx.tree.subgenus.name, ctx.tree.section.name])
      assert ids(section.material) == [ctx.on_section.id]

      subsection =
        Workbench.taxon_workspace([
          ctx.tree.subgenus.name,
          ctx.tree.section.name,
          ctx.tree.subsection.name
        ])

      assert subsection.material == []
    end

    test "the index counts material about each species and taxon", ctx do
      index = Workbench.index()
      rows = Map.new(index.species, &{&1.name, &1})

      assert rows[ctx.species.scientific_name].material ==
               %{about: 5, new: 0, set_aside: 1, unreviewed: 0}

      assert rows[ctx.species.scientific_name].mine
      assert rows[ctx.other.scientific_name].material.unreviewed == 1

      section = Enum.find(index.taxa, &(&1.taxon.id == ctx.tree.section.id))
      assert section.material.about == 1
    end

    test "the palette finds material in its scope, and only there", ctx do
      n = ctx.n

      result = Workbench.lookup("glossy #{n}", {:species, ctx.species})
      assert [%{type: :material, home: home} = hit] = result.material.items
      assert hit.material.id == ctx.leaf_note.id
      assert home == {:species, ctx.species.scientific_name}

      # The other species' name scopes to it: its material only.
      result = Workbench.lookup("#{ctx.other.scientific_name} #{n}", {:species, ctx.species})
      assert ids_of(result.material.items) == [ctx.mention.id]

      # A taxon scopes to its own material and its species'.
      result = Workbench.lookup("#{ctx.tree.section.name} #{n}", :all)
      found = ids_of(result.material.items)
      assert ctx.on_section.id in found and ctx.leaf_note.id in found
      refute ctx.nowhere.id in found

      # Everything: material linked to nothing too, with no home.
      assert [%{home: nil}] = Workbench.lookup("article's paragraph #{n}", :all).material.items

      # Escaped, and every word must match.
      assert Workbench.lookup("glossy% #{n}", :all).material.items == []
      assert Workbench.lookup("glossy pale #{n}", :all).material.items == []
    end

    defp ids_of(items), do: Enum.map(items, & &1.material.id)
  end

  describe "claims" do
    setup :vocabulary

    setup ctx do
      species = species_fixture()
      present = term_fixture(property_id: ctx.domatia.property_id, name: "present")

      jeff =
        jeff_research_fixture()

      [fna, sibley, flora] =
        for name <- ~w(FNA Sibley Flora),
            do: source_fixture(name: "#{name} #{System.unique_integer([:positive])}")

      claim = fn source, character, written ->
        claim_fixture(
          source_id: source.id,
          species_id: species.id,
          character_id: character.id,
          value_as_written: written
        )
      end

      # Two say yes, parsed as present (one in other words), one says no,
      # unparsed; Jeff's own says something else.
      for {source, written} <- [{fna, "yes"}, {sibley, "in mature leaves"}] do
        claim = claim.(source, ctx.domatia, written)
        claim_value_fixture(claim_id: claim.id, kind: "term", term_id: present.id)
      end

      claim.(flora, ctx.domatia, " NO ")
      mine = claim.(jeff, ctx.domatia, "in some axils")

      %{species: species, jeff: jeff, fna: fna, sibley: sibley, flora: flora, mine: mine}
    end

    test "a character's claims are grouped by the value they show, Jeff's own first", ctx do
      ws = Workbench.species_workspace(ctx.species.scientific_name)
      context = Workbench.context(ws, {:character, "leaf.lower-surface.domatia"})

      assert [%{row: %{key: "leaf.lower-surface.domatia"}, oak_compendium: [], sources: groups}] =
               context.claims.here

      assert [
               %{value: "in some axils", claims: [%{own: true}]},
               %{value: "present", claims: [first, second]},
               %{value: "NO", claims: [no]}
             ] = groups

      # The source's words show only when they say more than the value.
      assert {first.source.id, first.as_written} == {ctx.fna.id, "yes"}
      assert {second.source.id, second.as_written} == {ctx.sibley.id, "in mature leaves"}
      assert no.as_written == nil
      assert context.claims.others == []
    end

    test "a character shows its part's other characters' claims; a part, all under it", ctx do
      other =
        character_fixture(
          key: "leaf.lower-surface.vestiture",
          label: "lower surface: vestiture",
          part_id: ctx.lower.id
        )

      claim_fixture(
        source_id: ctx.fna.id,
        species_id: ctx.species.id,
        character_id: other.id,
        value_as_written: "glabrous"
      )

      ws = Workbench.species_workspace(ctx.species.scientific_name)

      assert [%{row: %{key: "leaf.lower-surface.vestiture"}, sources: [%{value: "glabrous"}]}] =
               Workbench.context(ws, {:character, "leaf.lower-surface.domatia"}).claims.others

      assert ["leaf.lower-surface.domatia", "leaf.lower-surface.vestiture"] =
               Enum.map(Workbench.context(ws, {:part, "leaf"}).claims.here, & &1.row.key)

      assert Workbench.context(ws, {:entry, "range"}).claims == %{here: [], others: []}
    end

    test "a conclusion with no values yet groups as such, not as an empty value", ctx do
      conclusion_fixture(species_id: ctx.species.id, character_id: ctx.domatia.id)
      ws = Workbench.species_workspace(ctx.species.scientific_name)
      context = Workbench.context(ws, {:character, "leaf.lower-surface.domatia"})

      assert [%{oak_compendium: [%{value: "no value yet", claims: [%{as_written: nil}]}]}] =
               context.claims.here
    end

    test "a conclusion shows its values, with nothing as written", ctx do
      conclusion = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.domatia.id)
      [term | _] = Oaks.Vocabulary.list_terms(ctx.domatia.property_id)
      claim_value_fixture(claim_id: conclusion.id, kind: "term", term_id: term.id)

      ws = Workbench.species_workspace(ctx.species.scientific_name)
      context = Workbench.context(ws, {:character, "leaf.lower-surface.domatia"})

      assert [%{oak_compendium: [%{value: shown, claims: [item]}]}] = context.claims.here
      assert {shown, item.as_written} == {term.name, nil}
    end

    test "markers: ● Oak Compendium has a claim, ◐ only others do, up the parts", ctx do
      ws = Workbench.species_workspace(ctx.species.scientific_name)

      assert ws.markers["leaf.lower-surface.domatia"] == :others
      assert ws.markers["leaf.lower-surface"] == :others
      assert ws.markers["acorn"] == :none

      conclusion_fixture(species_id: ctx.species.id, character_id: ctx.domatia.id)

      ws = Workbench.species_workspace(ctx.species.scientific_name)
      assert ws.markers["leaf.lower-surface.domatia"] == :oak_compendium
      assert ws.markers["leaf"] == :oak_compendium
      assert ws.markers["plant"] == :none
    end

    test "the index counts claims, and Jeff's own sources' make a species his", ctx do
      rows = Map.new(Workbench.index().species, &{&1.name, &1})

      assert rows[ctx.species.scientific_name].claims == 4
      assert rows[ctx.species.scientific_name].mine

      only_others = species_fixture()
      claim_fixture(species_id: only_others.id, source_id: ctx.fna.id)

      rows = Map.new(Workbench.index().species, &{&1.name, &1})
      refute rows[only_others.scientific_name].mine
    end

    test "the palette's sources say finds claims by their words, in scope", ctx do
      result = Workbench.lookup("axils", {:species, ctx.species})

      assert [%{type: :claim, place: {:character, "leaf.lower-surface.domatia"}} = hit] =
               result.sources_say.items

      assert hit.source.id == ctx.jeff.id
      assert hit.label == "leaf › lower surface › lower surface: domatia"
      assert Workbench.lookup("axils", {:species, species_fixture()}).sources_say.total == 0
    end

    test "a measure shows its final value; the words only when they say more", ctx do
      count = property_fixture(kind: "count")
      length = property_fixture(kind: "measure", unit: "mm")
      lobes = character_fixture(part_id: ctx.leaf.id, property_id: count.id, label: "lobes")
      petiole = character_fixture(part_id: ctx.leaf.id, property_id: length.id, label: "petiole")

      for {character, written, value} <- [
            {lobes, "10-14(16)", %{abs_min: 10, min: 10, max: 14, abs_max: 16}},
            {petiole, "1-5(-6)", %{min: 1, max: 5, abs_max: 6, unit: "mm"}}
          ] do
        claim =
          claim_fixture(
            source_id: ctx.jeff.id,
            species_id: ctx.species.id,
            character_id: character.id,
            value_as_written: written
          )

        claim_value_fixture(Map.merge(value, %{claim_id: claim.id, kind: "measure"}))
      end

      ws = Workbench.species_workspace(ctx.species.scientific_name)
      shown = for item <- ws.claims, into: %{}, do: {item.claim.value_as_written, item}

      assert %{shown: "10–14 (16)", as_written: nil} = shown["10-14(16)"]
      assert %{shown: "1–5 (6) mm", as_written: "1-5(-6)"} = shown["1-5(-6)"]
    end

    test "value_text/3 writes terms, measures and relative values" do
      measure = fn attrs ->
        struct(Oaks.Claims.ClaimValue, Map.merge(%{kind: "measure", tags: []}, attrs))
      end

      assert Workbench.value_text(
               measure.(%{abs_min: 2.0, min: 3.0, max: 4.0, abs_max: 5.0, unit: "cm"}),
               %{},
               %{}
             ) ==
               "(2) 3–4 (5) cm"

      assert Workbench.value_text(measure.(%{min: 9.0, max: 9.0, unit: "mm"}), %{}, %{}) == "9 mm"
      assert Workbench.value_text(measure.(%{max: 0.5, unit: "cm"}), %{}, %{}) == "to 0.5 cm"

      assert Workbench.value_text(
               measure.(%{abs_min: 0.0, min: 0.0, max: 0.0, abs_max: 2.0}),
               %{},
               %{}
             ) == "0 (2)"

      like = %Oaks.Claims.ClaimValue{
        kind: "relative",
        relation: "like_parent",
        relative_to_id: 7,
        tags: [%{tag: "shade"}]
      }

      assert Workbench.value_text(like, %{}, %{7 => "alba"}) == "like Q. alba [shade]"
    end
  end
end
