defmodule Oaks.EntriesTest do
  @moduledoc """
  The public entry of a species and a taxon (docs/facts-expansion/
  workbench-v1-step5-show.md, sections 1 to 3, 6 and 7, and 11).
  """
  use Oaks.DataCase

  import Oaks.AccountsFixtures
  import Oaks.CitationsFixtures
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SectionsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Claims
  alias Oaks.Entries
  alias Oaks.Sections
  alias Oaks.Species

  doctest Entries

  setup do
    n = System.unique_integer([:positive])
    oc = oak_compendium_fixture()
    ootw = source_fixture(name: "Oaks of the World #{n}")
    sibley = source_fixture(name: "Sibley #{n}")
    %{oc: oc, ootw: ootw, sibley: sibley}
  end

  defp full(species), do: Species.get_species_full(species.scientific_name)
  defp tab_ids(result), do: Enum.map(result.tabs, & &1.source.id)

  defp entry(result) do
    Enum.find_value(result.tabs, fn
      %{content: {:entry, entry}} -> entry
      _tab -> nil
    end)
  end

  defp tag(section, tag), do: section_tag_fixture(section_id: section.id, tag: tag)

  describe "switched or not" do
    test "by the Oak Compendium row's preferred flag, the source found by its kind", ctx do
      species = species_fixture()
      row = species_source_fixture(species, ctx.oc, local_names: ["our oak"])
      species_source_fixture(species, ctx.ootw, leaves: "Lobed.", is_preferred: true)
      section_fixture(species_id: species.id, text: "Ours.")

      result = Entries.for_species(full(species))
      refute result.switched
      assert tab_ids(result) == [ctx.ootw.id]
      refute entry(result)

      {:ok, _} =
        Oaks.Sources.update_species_source(editor_scope_fixture(), row, %{is_preferred: true})

      result = Entries.for_species(full(species))
      assert result.switched
      assert tab_ids(result) == [ctx.oc.id, ctx.ootw.id]
      assert %{common_names: ["our oak"], sections: [%{text: "Ours."}]} = entry(result)
    end

    test "a species with sections but not switched shows no Oak Compendium tab; the preview does",
         ctx do
      species = species_fixture()
      species_source_fixture(species, ctx.ootw, leaves: "Lobed.")
      section_fixture(species_id: species.id, text: "Ours.")

      result = Entries.for_species(full(species))
      assert tab_ids(result) == [ctx.ootw.id]
      refute result.covered

      # No Oak Compendium row at all: the tab is built from the source.
      preview = Entries.for_species(full(species), preview: true)
      refute preview.switched
      assert tab_ids(preview) == [ctx.oc.id, ctx.ootw.id]
      assert %{url: nil, content: {:entry, %{common_names: []}}} = hd(preview.tabs)
      assert preview.opens == ctx.oc.id
      assert preview.covered
    end

    test "switched?/1 reads the rows", ctx do
      species = species_fixture()
      species_source_fixture(species, ctx.oc, is_preferred: true)
      assert Entries.switched?(full(species).species_sources)
      refute Entries.switched?([])
    end

    test "on_site/1 names what the page shows first", ctx do
      species = species_fixture()
      assert Entries.on_site(species) == %{switched: false, source: nil}

      species_source_fixture(species, ctx.sibley)
      species_source_fixture(species, ctx.ootw, leaves: "Lobed.")
      assert %{switched: false, source: %{id: id}} = Entries.on_site(species)
      assert id == ctx.ootw.id

      species_source_fixture(species, ctx.oc, is_preferred: true)
      assert %{switched: true, source: %{id: id}} = Entries.on_site(species)
      assert id == ctx.oc.id
    end
  end

  describe "the page around the tabs" do
    test "not switched: tabs, opening tab, common name and covered as before", ctx do
      species = species_fixture()
      species_source_fixture(species, ctx.sibley, leaves: "S.", local_names: ["Sibley's oak"])
      species_source_fixture(species, ctx.ootw, local_names: ["their oak"])
      species_source_fixture(species, ctx.oc, leaves: "Old words.", local_names: ["our oak"])

      result = Entries.for_species(full(species))

      # Oaks of the World ahead of the rest by name; Oak Compendium hidden.
      assert tab_ids(result) == [ctx.ootw.id, ctx.sibley.id]
      assert result.opens == ctx.ootw.id
      assert {"their oak", %{id: id}} = result.common_name
      assert id == ctx.ootw.id
      refute result.covered

      # The first tab with text opens.
      bare = species_fixture()
      species_source_fixture(bare, ctx.ootw)
      species_source_fixture(bare, ctx.sibley, leaves: "S.")
      assert Entries.for_species(full(bare)).opens == ctx.sibley.id

      assert Entries.for_species(full(species_fixture())) ==
               %{tabs: [], opens: nil, covered: false, common_name: nil, switched: false}
    end

    test "switched with nothing but common names: covered, its tab first and open", ctx do
      species = species_fixture()
      species_source_fixture(species, ctx.ootw, leaves: "O.", local_names: ["their oak"])
      species_source_fixture(species, ctx.oc, is_preferred: true, local_names: ["our oak"])

      result = Entries.for_species(full(species))
      assert result.covered
      assert result.opens == ctx.oc.id
      assert {"our oak", %{id: id}} = result.common_name
      assert id == ctx.oc.id
    end

    test "switched and empty: not covered, it opens on the next tab with content", ctx do
      species = species_fixture()
      species_source_fixture(species, ctx.ootw, leaves: "O.", local_names: ["their oak"])
      species_source_fixture(species, ctx.oc, is_preferred: true, leaves: "Frozen text.")
      section_fixture(species_id: species.id, text: "  ")

      result = Entries.for_species(full(species))
      assert result.switched
      assert tab_ids(result) == [ctx.oc.id, ctx.ootw.id]
      refute result.covered
      assert result.opens == ctx.ootw.id
      assert {"their oak", _source} = result.common_name
      assert %{common_names: [], sections: [], traits: []} = entry(result)
    end

    test "another source's tab is its text, and never its claims", ctx do
      species = species_fixture()
      row = species_source_fixture(species, ctx.ootw, leaves: "O.")
      claim_fixture(species_id: species.id, source_id: ctx.ootw.id)

      assert [%{content: {:text, text}, url: nil}] = Entries.for_species(full(species)).tabs
      assert text.id == row.id

      assert Entries.text_fields(text) == [{"Leaves", "O."}]
    end
  end

  describe "sections" do
    test "in position order, blank ones skipped, labelled by their first tag", ctx do
      species = species_fixture()
      species_source_fixture(species, ctx.oc, is_preferred: true)

      labelled =
        for {tag, text} <- [
              {"hardiness_habitat", "Hardy."},
              {"miscellaneous", "More."},
              {"overview", "Over."},
              {"field-marks", "Marks."},
              {nil, "Untagged."},
              {"leaves", " "},
              {"range", "Range."}
            ] do
          section = section_fixture(species_id: species.id, text: text)
          if tag, do: tag(section, tag)
          section
        end

      range = List.last(labelled)
      {:ok, _} = Sections.move(editor_scope_fixture(), range.id, :up)
      {:ok, _} = Sections.move(editor_scope_fixture(), range.id, :up)

      assert entry(Entries.for_species(full(species))).sections == [
               %{label: "Hardiness and habitat", text: "Hardy."},
               %{label: "Additional information", text: "More."},
               %{label: "Overview", text: "Over."},
               %{label: "Field marks", text: "Marks."},
               %{label: "Geographic range", text: "Range."},
               %{label: "Notes", text: "Untagged."}
             ]
    end

    test "a section's first tag is its label; a second doesn't change it" do
      section = section_fixture(text: "Lobed.")
      tag(section, "growth_habit")
      tag(section, "leaves")

      assert Entries.section_label(Sections.get_section(section.id)) == "Growth habit"
    end
  end

  describe "traits" do
    setup ctx do
      plant =
        part_fixture(key: "p#{System.unique_integer([:positive])}", name: "plant", position: 0)

      leaf =
        part_fixture(key: "l#{System.unique_integer([:positive])}", name: "leaf", position: 5)

      bud = part_fixture(key: "b#{System.unique_integer([:positive])}", name: "bud", position: 4)
      surface = part_fixture(name: "lower surface", parent_id: leaf.id, position: 0)
      measure = property_fixture(kind: "measure", unit: "cm")
      color = property_fixture()

      species = species_fixture()
      species_source_fixture(species, ctx.oc, is_preferred: true)

      character = fn part, label, position, property ->
        character_fixture(
          part_id: part.id,
          label: label,
          position: position,
          property_id: property.id
        )
      end

      %{
        species: species,
        plant: plant,
        leaf: leaf,
        bud: bud,
        length: character.(leaf, "leaf length", 0, measure),
        shape: character.(leaf, "shape", 1, color),
        domatia: character.(surface, "lower surface: domatia", 0, color),
        leaf_only: character.(leaf, "leaf", 2, color),
        bud_color: character.(bud, "bud color", 0, color),
        habit: character.(plant, "growth form", 0, color),
        color: color
      }
    end

    defp conclude(ctx, character, values, attrs \\ %{}) do
      claim = conclusion_fixture(species_id: ctx.species.id, character_id: character.id)
      {:ok, _} = Claims.replace_values(editor_scope_fixture(), claim.id, values, parents: :any)

      if attrs != %{},
        do: {:ok, _} = Claims.update_claim(editor_scope_fixture(), claim.id, attrs)

      claim
    end

    defp traits(ctx), do: entry(Entries.for_species(full(ctx.species))).traits

    test "by root part in part order, nested parts and characters by position", ctx do
      [obovate, lobed] =
        for name <- ~w(obovate lobed), do: term_fixture(property_id: ctx.color.id, name: name)

      brown = term_fixture(property_id: ctx.color.id, name: "brown")

      conclude(ctx, ctx.domatia, [%{kind: "term", term_id: lobed.id}])

      conclude(ctx, ctx.shape, [
        %{kind: "term", term_id: obovate.id, tags: ["often"]},
        %{kind: "term", term_id: lobed.id}
      ])

      conclude(ctx, ctx.length, [
        %{kind: "measure", abs_min: 2.0, min: 3.0, max: 4.0, abs_max: 5.0, unit: "cm"}
      ])

      conclude(ctx, ctx.bud_color, [%{kind: "term", term_id: brown.id}])
      conclude(ctx, ctx.leaf_only, [%{kind: "term", term_id: lobed.id}])

      assert [
               %{part: "Bud", rows: [%{name: "Color"}]},
               %{part: "Leaf", rows: rows}
             ] = traits(ctx)

      assert Enum.map(rows, & &1.name) == ["Length", "Shape", "Leaf", "Lower surface: domatia"]

      assert [
               %{values: [%{text: "(2) 3–4 (5) cm", tags: []}]},
               %{values: [%{text: "obovate", tags: ["often"]}, %{text: "lobed", tags: []}]}
               | _
             ] = rows
    end

    test "certainty words, notes, and an empty conclusion skipped", ctx do
      [a, b] =
        for name <- ~w(reddish gray), do: term_fixture(property_id: ctx.color.id, name: name)

      conclude(ctx, ctx.bud_color, [%{kind: "term", term_id: a.id}], %{certainty: 4})

      conclude(ctx, ctx.shape, [%{kind: "term", term_id: b.id}], %{
        certainty: 2,
        note: "Hard to see.\nIn shade."
      })

      conclude(ctx, ctx.domatia, [], %{note: "Not diagnostic."})
      conclude(ctx, ctx.habit, [], %{certainty: 3})

      conclude(ctx, ctx.length, [%{kind: "measure", min: 9.0, max: 9.0, unit: "cm"}], %{
        certainty: 1
      })

      assert [
               %{part: "Bud", rows: [%{name: "Color", certainty: nil, note: nil}]},
               %{part: "Leaf", rows: rows}
             ] = traits(ctx)

      assert [
               %{name: "Length", certainty: "unconfirmed", values: [%{text: "9 cm"}]},
               %{name: "Shape", certainty: "tentative", note: "Hard to see.\nIn shade."},
               %{name: "Lower surface: domatia", values: [], note: "Not diagnostic."}
             ] = rows

      # Another source's claims never show here.
      claim_fixture(
        species_id: ctx.species.id,
        character_id: ctx.habit.id,
        source_id: ctx.ootw.id
      )

      refute Enum.any?(traits(ctx), &(&1.part == "Plant"))
    end

    test "a hybrid's relative values: intermediate, beyond, like a parent", ctx do
      [p1, p2] = [species_fixture(), species_fixture()]
      hybrid = hybrid_fixture(parent1_id: p1.id, parent2_id: p2.id)
      species_source_fixture(hybrid, ctx.oc, is_preferred: true)
      ctx = %{ctx | species: hybrid}

      conclude(ctx, ctx.shape, [
        %{kind: "relative", relation: "like_parent", relative_to_id: p2.id, tags: ["often"]}
      ])

      conclude(ctx, ctx.length, [%{kind: "relative", relation: "intermediate"}])
      conclude(ctx, ctx.bud_color, [%{kind: "relative", relation: "beyond_parents"}])

      assert [
               %{rows: [%{values: [%{text: "beyond the parents"}]}]},
               %{
                 rows: [
                   %{values: [%{text: "intermediate between the parents"}]},
                   %{values: [like]}
                 ]
               }
             ] = traits(ctx)

      assert like == %{like: p2.scientific_name, tags: ["often"]}
    end
  end

  describe "references" do
    test "cited claims' sources once each, by name, then observations; material adds nothing",
         ctx do
      species = species_fixture()
      species_source_fixture(species, ctx.oc, is_preferred: true)
      research = jeff_research_fixture()
      section = section_fixture(species_id: species.id, text: "Ours.")
      blank = section_fixture(species_id: species.id, text: " ")
      character = character_fixture()
      term = term_fixture(property_id: character.property_id)
      conclusion = conclusion_fixture(species_id: species.id, character_id: character.id)

      {:ok, _} =
        Claims.replace_values(editor_scope_fixture(), conclusion.id, [
          %{kind: "term", term_id: term.id}
        ])

      empty = conclusion_fixture(species_id: species.id, character_id: character_fixture().id)
      material = material_fixture(text: "A private note.")

      [sib, oo, own, hidden] =
        for source <- [ctx.sibley, ctx.ootw, research, ctx.ootw] do
          claim_fixture(species_id: species_fixture().id, source_id: source.id)
        end

      citation_fixture(claim_id: conclusion.id, cited_claim_id: sib.id)
      citation_fixture(claim_id: conclusion.id, cited_claim_id: oo.id)
      citation_fixture(section_id: section.id, cited_claim_id: own.id)
      citation_fixture(section_id: section.id, cited_claim_id: sib.id)
      citation_fixture(section_id: section.id, inat_observation_id: 42)
      citation_fixture(claim_id: conclusion.id, inat_observation_id: 7)

      citation_fixture(
        claim_id: conclusion.id,
        material_id: material.id,
        quote: "private",
        hint: 0
      )

      citation_fixture(section_id: section.id, material_id: material.id)
      # What isn't shown cites nothing on the page.
      citation_fixture(claim_id: empty.id, cited_claim_id: hidden.id)
      citation_fixture(section_id: blank.id, inat_observation_id: 99)

      %{sources: sources, observations: observations} =
        entry(Entries.for_species(full(species))).references

      assert Enum.map(sources, & &1.id) ==
               [research, ctx.ootw, ctx.sibley]
               |> Enum.sort_by(&String.downcase(&1.name))
               |> Enum.map(& &1.id)

      assert Enum.sort(observations) == [7, 42]
      refute inspect(sources) =~ "private"
    end
  end

  describe "the source comparison" do
    test "oak_compendium_fields/1: a switched species' sections by field tag", ctx do
      species = species_fixture()
      row = species_source_fixture(species, ctx.oc, leaves: "Frozen.")

      for {tag, text} <- [
            {"leaves", "One."},
            {"overview", "Over."},
            {"leaves", "Two."},
            {"bark", "Gray."}
          ],
          do: [species_id: species.id, text: text] |> section_fixture() |> tag(tag)

      assert Entries.oak_compendium_fields(species) == %{}

      {:ok, _} =
        Oaks.Sources.update_species_source(editor_scope_fixture(), row, %{is_preferred: true})

      assert Entries.oak_compendium_fields(species) == %{leaves: "One.\n\nTwo.", bark: "Gray."}
    end
  end

  describe "a taxon" do
    test "its sections in order, labelled, and when the newest was saved" do
      taxon = taxon_fixture(level: "section", content: "Old text.")
      assert Entries.for_taxon(taxon) == %{sections: [], updated_at: nil}

      first = section_fixture(taxon_id: taxon.id, text: "Lobed.")
      tag(first, "overview")
      section_fixture(taxon_id: taxon.id, text: "")
      second = section_fixture(taxon_id: taxon.id, text: "Biennial.")
      tag(second, "acorns")

      past = ~U[2020-01-01 00:00:00Z]

      Oaks.Repo.update_all(
        from(s in Oaks.Sections.Section, where: s.id == ^first.id),
        set: [updated_at: past]
      )

      %{sections: sections, updated_at: updated_at} = Entries.for_taxon(taxon)

      assert sections == [
               %{label: "Overview", text: "Lobed."},
               %{label: "Acorns", text: "Biennial."}
             ]

      assert DateTime.after?(updated_at, past)
    end
  end
end
