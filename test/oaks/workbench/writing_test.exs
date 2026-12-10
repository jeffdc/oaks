defmodule Oaks.Workbench.WritingTest do
  @moduledoc """
  The writing view's read models (docs/facts-expansion/
  workbench-v1-step2.md, sections 4 and 7), and what `Oaks.Workbench` adds
  for them: sections in the workspaces, their reload, the palette's and
  the index's sections, and the cite picker's traits.
  """
  use Oaks.DataCase

  import Oaks.CitationsFixtures
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SectionsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Sections.Kinds
  alias Oaks.Workbench
  alias Oaks.Workbench.Writing

  doctest Writing

  setup do
    oak_compendium_fixture()
    leaf = part_fixture(key: "leaf", name: "leaf", position: 0)
    bark = part_fixture(key: "bark", name: "bark", position: 1)
    shape = character_fixture(key: "leaf.shape", label: "shape", part_id: leaf.id, position: 0)
    lobes = character_fixture(key: "leaf.lobes", label: "lobes", part_id: leaf.id, position: 1)
    color = character_fixture(key: "bark.color", label: "color", part_id: bark.id)
    character_fixture(key: "bark.texture", label: "texture", part_id: bark.id)
    species = species_fixture()
    flora = source_fixture(name: "Flora #{System.unique_integer([:positive])}")

    %{species: species, flora: flora, shape: shape, lobes: lobes, color: color}
  end

  defp workspace(ctx), do: Workbench.species_workspace(ctx.species.scientific_name)

  describe "the fact sheet" do
    test "a row per character with a claim, in the navigator's order, conclusion first", ctx do
      claim_fixture(
        source_id: ctx.flora.id,
        species_id: ctx.species.id,
        character_id: ctx.color.id
      )

      claim_fixture(
        source_id: ctx.flora.id,
        species_id: ctx.species.id,
        character_id: ctx.shape.id
      )

      conclusion = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.shape.id)

      claim_fixture(
        source_id: ctx.flora.id,
        species_id: ctx.species.id,
        character_id: ctx.lobes.id
      )

      sheet = Writing.fact_sheet(workspace(ctx))

      assert Enum.map(sheet.rows, & &1.key) == ~w(leaf.shape leaf.lobes bark.color)
      assert [shape, lobes, _color] = sheet.rows
      assert shape.conclusion.claim.id == conclusion.id
      assert [_] = shape.sources
      assert lobes.conclusion == nil
      assert [%{value: _}] = lobes.groups
      assert sheet.empty == Enum.count(workspace(ctx).outline, &(&1.type == :character)) - 3

      assert ["leaf.shape"] = Writing.filter_sheet(sheet.rows, "", :mine) |> Enum.map(& &1.key)

      assert ["bark.color"] =
               Writing.filter_sheet(sheet.rows, "bark color", :all) |> Enum.map(& &1.key)
    end

    test "a row's material is what is linked to its character", ctx do
      claim_fixture(
        source_id: ctx.flora.id,
        species_id: ctx.species.id,
        character_id: ctx.shape.id
      )

      linked = material_fixture()

      material_link_fixture(
        material_id: linked.id,
        species_id: ctx.species.id,
        character_id: ctx.shape.id
      )

      material_link_fixture(material_id: material_fixture().id, species_id: ctx.species.id)

      [row] = Writing.fact_sheet(workspace(ctx)).rows
      assert Enum.map(row.material, & &1.material.id) == [linked.id]
    end
  end

  describe "the fact sheet, narrowed to a section's kind" do
    setup ctx do
      plant = part_fixture(key: "plant", name: "plant", position: 2)
      fall = character_fixture(key: "plant.fall-color", label: "fall color", part_id: plant.id)
      character_fixture(key: "plant.height", label: "height", part_id: plant.id, position: 1)

      conclusion_fixture(species_id: ctx.species.id, character_id: ctx.shape.id)

      for character <- [ctx.shape, ctx.color, fall],
          do:
            claim_fixture(
              source_id: ctx.flora.id,
              species_id: ctx.species.id,
              character_id: character.id
            )

      :ok
    end

    test "lists every trait of the kind in the navigator's order, those with nothing too", ctx do
      sheet = Writing.fact_sheet(workspace(ctx), "leaves")

      assert sheet.kind.key == "leaves"
      assert Enum.map(sheet.rows, & &1.key) == ~w(leaf.shape leaf.lobes plant.fall-color)
      assert [%{empty: false}, %{empty: true, conclusion: nil, sources: []}, _fall] = sheet.rows
      assert sheet.empty == 1
    end

    test "with no kind, or notes, every character with a claim, as before", ctx do
      ws = workspace(ctx)
      all = Writing.fact_sheet(ws)

      assert all.kind == nil
      assert Enum.map(all.rows, & &1.key) == ~w(leaf.shape bark.color plant.fall-color)
      assert Enum.all?(all.rows, &(!&1.empty))
      assert all.empty == Enum.count(ws.outline, &(&1.type == :character)) - 3
      assert Writing.fact_sheet(ws, "notes") == all
    end

    test "range and overview have no traits", ctx do
      ws = workspace(ctx)

      for kind <- ~w(range overview) do
        assert %{rows: [], empty: 0, kind: %{key: ^kind}} = Writing.fact_sheet(ws, kind)
      end
    end

    test "the filter and mine work within the kind", ctx do
      %{rows: rows} = Writing.fact_sheet(workspace(ctx), "leaves")
      keys = &Enum.map(Writing.filter_sheet(rows, &1, &2), fn row -> row.key end)

      assert keys.("", :mine) == ["leaf.shape"]
      assert keys.("lobes", :all) == ["leaf.lobes"]
      assert keys.("color", :all) == ["plant.fall-color"]
      assert keys.("bark", :all) == []
    end
  end

  describe "a draft from traits" do
    test "Oak Compendium's conclusions with a value on the kind's traits, in order, a line each",
         ctx do
      plant = part_fixture(key: "plant", name: "plant", position: 2)
      fall = character_fixture(key: "plant.fall-color", label: "fall color", part_id: plant.id)
      leaf = Oaks.Vocabulary.get_part_by_key("leaf")
      apex = character_fixture(key: "leaf.apex", label: "apex", part_id: leaf.id, position: 2)

      valued = fn character, name ->
        conclusion = conclusion_fixture(species_id: ctx.species.id, character_id: character.id)
        term = term_fixture(property_id: character.property_id, name: name)
        claim_value_fixture(claim_id: conclusion.id, kind: "term", term_id: term.id)
        conclusion
      end

      lobes = valued.(ctx.lobes, "deeply lobed")
      shape = valued.(ctx.shape, "obovate")
      fall_color = valued.(fall, "red")
      valued.(ctx.color, "gray")

      # A conclusion with no value yet, and a source's claim: neither drafts.
      conclusion_fixture(species_id: ctx.species.id, character_id: apex.id)

      claim_fixture(
        source_id: ctx.flora.id,
        species_id: ctx.species.id,
        character_id: apex.id,
        value_as_written: "acute"
      )

      ws = workspace(ctx)
      draft = Writing.draft(ws, "leaves")

      assert Enum.map(draft, & &1.line) == [
               "Shape obovate.",
               "Lobes deeply lobed.",
               "Fall color red."
             ]

      assert Enum.map(draft, & &1.claim_id) == [shape.id, lobes.id, fall_color.id]
      assert [%{line: "Color gray."}] = Writing.draft(ws, "bark")

      for kind <- ~w(notes range overview buds), do: assert(Writing.draft(ws, kind) == [])
    end
  end

  describe "sections" do
    test "the list in the kinds' order: label, first line and citation count; the editor's chips",
         ctx do
      section =
        section_fixture(
          species_id: ctx.species.id,
          kind: "leaves",
          text: "\n\n  First line.\nSecond."
        )

      citation_fixture(section_id: section.id, claim_id: nil)
      bare = section_fixture(species_id: ctx.species.id, kind: "range", text: "")

      ws = workspace(ctx)

      assert [
               %{label: "Geographic range"},
               %{label: "Leaves", first_line: "First line.", citations: 1}
             ] = Writing.sections(ws)

      assert %{target: "section:" <> _, provenance: "typed", chips: [_chip]} =
               Writing.section_editor(ws, section.id)

      assert Writing.section_editor(ws, bare.id).chips == []
      assert Writing.section_editor(ws, section_fixture().id) == nil
    end

    test "addable_kinds/1: the subject's kinds it has no section of yet, in order", ctx do
      assert ctx |> workspace() |> Writing.addable_kinds() |> Enum.map(& &1.key) ==
               Kinds.keys(:species)

      section_fixture(species_id: ctx.species.id, kind: "leaves")
      section_fixture(species_id: ctx.species.id, kind: "range")
      keys = ctx |> workspace() |> Writing.addable_kinds() |> Enum.map(& &1.key)
      assert hd(keys) == "growth_habit"
      refute "leaves" in keys or "range" in keys or "overview" in keys

      tree = taxon_tree_fixture()
      path = [tree.subgenus.name, tree.section.name]
      assert [%{key: "overview"}] = path |> Workbench.taxon_workspace() |> Writing.addable_kinds()
      section_fixture(taxon_id: tree.section.id)
      assert [] = path |> Workbench.taxon_workspace() |> Writing.addable_kinds()
    end

    test "reload(:sections) refreshes sections and their citations only", ctx do
      ws = workspace(ctx)
      section = section_fixture(species_id: ctx.species.id)
      citation_fixture(section_id: section.id, claim_id: nil)

      reloaded = Workbench.reload(ws, :sections)
      assert [%{id: id}] = reloaded.sections
      assert id == section.id
      assert [_] = reloaded.section_citations[section.id]
      assert reloaded.claims == ws.claims
    end

    test "a taxon's workspace has its sections", _ctx do
      tree = taxon_tree_fixture()
      section = section_fixture(taxon_id: tree.section.id)

      ws = Workbench.taxon_workspace([tree.subgenus.name, tree.section.name])
      assert ws.subject == {:taxon, tree.section.id}
      assert Enum.map(ws.sections, & &1.id) == [section.id]
    end

    test "the palette finds sections in its scope, each with what it is about", ctx do
      word = "zqx#{System.unique_integer([:positive])}"
      here = section_fixture(species_id: ctx.species.id, text: "Leaves #{word}.")
      section_fixture(text: "Elsewhere #{word}.")
      tree = taxon_tree_fixture()
      on_taxon = section_fixture(taxon_id: tree.section.id, text: "Overview #{word}.")

      result = Workbench.lookup(word, {:species, ctx.species})
      assert [%{type: :section, species: name, section: %{id: id}}] = result.sections.items
      assert {name, id} == {ctx.species.scientific_name, here.id}

      assert %{total: 3} = Workbench.lookup(word, :all).sections

      assert [%{taxon: taxon, path: path, section: %{id: taxon_id}}] =
               Workbench.lookup("#{tree.section.name} #{word}", :all).sections.items

      assert {taxon.id, path, taxon_id} ==
               {tree.section.id, [tree.subgenus.name, tree.section.name], on_taxon.id}
    end

    test "the index counts sections per species and per taxon", ctx do
      section_fixture(species_id: ctx.species.id)
      section_fixture(species_id: ctx.species.id)
      tree = taxon_tree_fixture()
      section_fixture(taxon_id: tree.section.id)

      index = Workbench.index()
      assert Enum.find(index.species, &(&1.name == ctx.species.scientific_name)).sections == 2
      assert Enum.find(index.taxa, &(&1.taxon.id == tree.section.id)).sections == 1
    end
  end

  describe "the cite picker" do
    test "into a section it offers Oak Compendium's traits; into a conclusion it doesn't", ctx do
      conclusion_fixture(species_id: ctx.species.id, character_id: ctx.shape.id)
      ws = workspace(ctx)

      assert [%{place: {:character, "leaf.shape"}}] =
               Workbench.cite_lookup(ws, "shape", :section).traits

      assert Workbench.cite_lookup(ws, "shape").traits == []
    end

    test "sources' claims match by their character too", ctx do
      claim_fixture(
        source_id: ctx.flora.id,
        species_id: ctx.species.id,
        character_id: ctx.lobes.id,
        value_as_written: "3–5"
      )

      assert [_] = Workbench.cite_lookup(workspace(ctx), "lobes").claims
    end
  end

  describe "the pins" do
    test "resolve against the workspace; unknown, malformed and other species' refs drop", ctx do
      claim =
        claim_fixture(
          source_id: ctx.flora.id,
          species_id: ctx.species.id,
          character_id: ctx.shape.id
        )

      material = material_fixture()
      material_link_fixture(material_id: material.id, species_id: ctx.species.id)
      section = section_fixture(species_id: ctx.species.id)
      row = species_source_fixture(ctx.species, ctx.flora, leaves: "Obovate.")
      elsewhere = claim_fixture()

      refs = [
        "claim:#{claim.id}",
        "claim:#{claim.id}",
        "material:#{material.id}",
        "section:#{section.id}",
        "description:#{row.id}:leaves",
        "description:#{row.id}:bark",
        "claim:#{elsewhere.id}",
        "claim:12abc",
        "nonsense",
        42
      ]

      pins = Writing.resolve_pins(workspace(ctx), refs)

      assert Enum.map(pins, & &1.ref) == [
               "claim:#{claim.id}",
               "material:#{material.id}",
               "section:#{section.id}",
               "description:#{row.id}:leaves"
             ]

      assert [%{title: "shape"} | _] = pins
      assert Writing.resolve_pins(workspace(ctx), "nope") == []
    end
  end
end
