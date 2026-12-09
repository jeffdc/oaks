defmodule Oaks.SpeciesTest do
  @moduledoc """
  Tests for the Species context module.
  """
  use Oaks.DataCase

  import Oaks.AccountsFixtures, only: [editor_scope_fixture: 0]

  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures

  alias Oaks.Species

  doctest Oaks.Species

  defp unique(prefix), do: "#{prefix}#{System.unique_integer([:positive])}"

  describe "list_all_species/1" do
    setup do
      subgenus = taxon_fixture(level: "subgenus")
      section = taxon_fixture(level: "section", parent_id: subgenus.id)
      other_subgenus = taxon_fixture(level: "subgenus")
      other_section = taxon_fixture(level: "section", parent_id: other_subgenus.id)

      %{
        subgenus: subgenus.name,
        section: section.name,
        other_subgenus: other_subgenus.name,
        alba: species_fixture(scientific_name: unique("zalba"), taxon_id: section.id),
        stellata: species_fixture(scientific_name: unique("zstellata"), taxon_id: section.id),
        rubra: species_fixture(scientific_name: unique("zrubra"), taxon_id: other_section.id)
      }
    end

    test "returns all species ordered by name", ctx do
      names = Enum.map(Species.list_all_species(), & &1.scientific_name)
      assert length(names) == Species.count()
      assert names == Enum.sort(names)
      assert ctx.alba.scientific_name in names
    end

    test "filters by subgenus", ctx do
      species = Species.list_all_species(%{"subgenus" => ctx.subgenus})
      assert Enum.map(species, & &1.id) == Enum.map([ctx.alba, ctx.stellata], & &1.id)
    end

    test "filters by section", ctx do
      species = Species.list_all_species(%{"section" => ctx.section})
      assert length(species) == 2
    end

    test "a taxon filter includes the species in its child taxa", ctx do
      subsection =
        taxon_fixture(
          level: "subsection",
          parent_id: Oaks.Taxonomy.get_taxon("section", ctx.section).id
        )

      species_fixture(taxon_id: subsection.id)

      species = Species.list_all_species(%{"subgenus" => ctx.subgenus})
      assert length(species) == 3
    end

    test "filters by search term", ctx do
      assert [found] = Species.list_all_species(%{"search" => ctx.alba.scientific_name})
      assert found.id == ctx.alba.id
    end

    test "search is case-insensitive", ctx do
      query = String.upcase(ctx.rubra.scientific_name)
      assert [found] = Species.list_all_species(%{"search" => query})
      assert found.id == ctx.rubra.id
    end

    test "combines search and taxonomy filters", ctx do
      species = Species.list_all_species(%{"search" => "z", "subgenus" => ctx.subgenus})
      ids = Enum.map(species, & &1.id)
      assert ctx.alba.id in ids
      assert ctx.stellata.id in ids
      refute ctx.rubra.id in ids
    end

    test "returns empty list when no matches" do
      species = Species.list_all_species(%{"search" => "zzzznonexistent"})
      assert species == []
    end
  end

  describe "get_species_by_name/1" do
    test "returns species when found" do
      created = species_fixture(author: "L. 1753")
      species = Species.get_species_by_name(created.scientific_name)
      assert species.id == created.id
      assert species.author == "L. 1753"
    end

    test "returns nil when not found" do
      assert Species.get_species_by_name("nonexistent") == nil
    end
  end

  describe "get_species_full/1" do
    setup do
      species = species_fixture()
      species_source_fixture(species, source_fixture(), is_preferred: false)
      preferred = source_fixture()
      species_source_fixture(species, preferred, is_preferred: true)
      %{species: species, preferred: preferred}
    end

    test "returns species with preloaded sources", %{species: species, preferred: preferred} do
      full = Species.get_species_full(species.scientific_name)
      assert full.id == species.id
      assert length(full.species_sources) == 2

      found = Enum.find(full.species_sources, & &1.is_preferred)
      assert found.source.name == preferred.name
    end

    test "preferred source comes first", %{species: species} do
      [first | _] = Species.get_species_full(species.scientific_name).species_sources
      assert first.is_preferred == true
    end

    test "returns nil when species not found" do
      assert Species.get_species_full("nonexistent") == nil
    end
  end

  describe "create_species/2" do
    test "creates species with valid attrs" do
      name = unique_species_name()
      attrs = %{scientific_name: name, is_hybrid: false, author: "Muenchh.", taxon_id: genus_id()}
      assert {:ok, species} = Species.create_species(editor_scope_fixture(), attrs)
      assert species.scientific_name == name
      assert species.author == "Muenchh."
      refute species.is_hybrid
    end

    test "fails with duplicate scientific_name" do
      attrs = %{
        scientific_name: species_fixture().scientific_name,
        is_hybrid: false,
        taxon_id: genus_id()
      }

      assert {:error, changeset} = Species.create_species(editor_scope_fixture(), attrs)
      assert %{scientific_name: ["has already been taken"]} = errors_on(changeset)
    end

    test "fails without required fields" do
      assert {:error, changeset} = Species.create_species(editor_scope_fixture(), %{})
      errors = errors_on(changeset)
      assert errors[:scientific_name]
      assert errors[:taxon_id] == ["can't be blank"]
    end

    test "validates conservation_status values" do
      attrs = %{scientific_name: "test_sp", is_hybrid: false, conservation_status: "INVALID"}
      assert {:error, changeset} = Species.create_species(editor_scope_fixture(), attrs)
      assert %{conservation_status: [_]} = errors_on(changeset)
    end

    test "accepts valid conservation_status" do
      attrs = %{
        scientific_name: unique_species_name(),
        is_hybrid: false,
        conservation_status: "VU",
        taxon_id: genus_id()
      }

      assert {:ok, species} = Species.create_species(editor_scope_fixture(), attrs)
      assert species.conservation_status == "VU"
    end
  end

  describe "update_species/2" do
    test "updates species with valid attrs" do
      species = species_fixture()

      assert {:ok, updated} =
               Species.update_species(editor_scope_fixture(), species, %{author: "Linnaeus"})

      assert updated.author == "Linnaeus"
      assert updated.scientific_name == species.scientific_name
    end

    test "fails with invalid attrs" do
      species = species_fixture()

      assert {:error, changeset} =
               Species.update_species(editor_scope_fixture(), species, %{scientific_name: ""})

      assert %{scientific_name: [_]} = errors_on(changeset)
    end
  end

  describe "a hybrid's parents and its relative values" do
    setup do
      [p1, p2, p3] = for _ <- 1..3, do: species_fixture()
      hybrid = hybrid_fixture(parent1_id: p1.id, parent2_id: p2.id)
      character = Oaks.VocabularyFixtures.character_fixture()
      claim = Oaks.ClaimsFixtures.claim_fixture(species_id: hybrid.id, character_id: character.id)

      Oaks.ClaimsFixtures.claim_value_fixture(
        claim_id: claim.id,
        kind: "relative",
        relation: "like_parent",
        relative_to_id: p1.id
      )

      %{p1: p1, p2: p2, p3: p3, hybrid: hybrid, character: character}
    end

    defp reload(hybrid), do: Species.get_species_with_parents(hybrid.scientific_name)

    test "a parent a value names can't change, nor the hybrid flag go", ctx do
      hybrid = reload(ctx.hybrid)

      assert {:error, changeset} =
               Species.update_species(editor_scope_fixture(), hybrid, %{
                 "parent1_name" => ctx.p3.scientific_name
               })

      assert %{parent1_name: [message]} = errors_on(changeset)
      assert message =~ "1 of its claims' values is relative to #{ctx.p1.scientific_name}"
      assert message =~ ctx.character.label

      assert {:error, changeset} =
               Species.update_species(editor_scope_fixture(), hybrid, %{"is_hybrid" => "false"})

      assert %{is_hybrid: messages} = errors_on(changeset)
      assert Enum.any?(messages, &(&1 =~ "relative to its parents"))
      assert %{parent1_id: p1_id} = reload(ctx.hybrid)
      assert p1_id == ctx.p1.id
    end

    test "the other parent changes, and the two can swap", ctx do
      hybrid = reload(ctx.hybrid)

      assert {:ok, %{parent2_id: p3_id}} =
               Species.update_species(editor_scope_fixture(), hybrid, %{
                 "parent2_name" => ctx.p3.scientific_name
               })

      assert p3_id == ctx.p3.id

      assert {:ok, %{parent1_id: p3, parent2_id: p1}} =
               Species.update_species(editor_scope_fixture(), reload(ctx.hybrid), %{
                 "parent1_name" => ctx.p3.scientific_name,
                 "parent2_name" => ctx.p1.scientific_name
               })

      assert {p3, p1} == {ctx.p3.id, ctx.p1.id}
    end
  end

  describe "delete_species/1" do
    test "deletes species" do
      species = species_fixture()
      assert {:ok, _} = Species.delete_species(editor_scope_fixture(), species)
      assert Species.get_species_by_name(species.scientific_name) == nil
    end

    test "cascades to species_sources" do
      species = species_fixture()
      link = species_source_fixture(species, source_fixture())

      assert {:ok, _} = Species.delete_species(editor_scope_fixture(), species)
      assert Species.get_species_by_name(species.scientific_name) == nil
      assert Oaks.Repo.get(Oaks.Sources.SpeciesSource, link.id) == nil
    end

    test "cascades to its names" do
      species = species_fixture(synonyms: ["a synonym"])

      assert {:ok, _} = Species.delete_species(editor_scope_fixture(), species)
      assert Species.synonyms(species.id) == []
    end
  end

  describe "deleting a source's data on a species" do
    test "removes its common names and leaves the synonyms" do
      species = species_fixture(synonyms: ["a synonym"])
      source = source_fixture()

      species_source =
        species_source_fixture(species, source, local_names: ["white oak"])

      assert [%{name: "white oak"}] = Species.source_common_names(species.id, source.id)

      assert {:ok, _} = Oaks.Sources.delete_species_source(editor_scope_fixture(), species_source)

      assert Species.source_common_names(species.id, source.id) == []
      assert Species.synonyms(species) == ["a synonym"]
    end
  end

  describe "references_to/1" do
    test "returns the hybrids naming the species as a parent" do
      parent = species_fixture()
      other = species_fixture()
      hybrid = hybrid_fixture(parent1_id: parent.id, parent2_id: other.id)

      assert [%{scientific_name: name}] = Species.references_to(parent)
      assert name == hybrid.scientific_name
      assert Species.references_to(species_fixture()) == []
    end
  end

  describe "change_species/2" do
    test "returns a changeset" do
      changeset = Species.change_species(species_fixture())
      assert %Ecto.Changeset{} = changeset
    end
  end

  describe "find_synonym/1" do
    # Synonym epithets carry the suffix `n` so seeded synonyms can't match.
    setup do
      n = System.unique_integer([:positive])

      %{
        n: n,
        alba: species_fixture(scientific_name: "alba#{n}", synonyms: ["alba#{n} var. repanda"]),
        rubra: species_fixture(scientific_name: "rubra#{n}")
      }
    end

    test "finds species with matching synonym", %{n: n, alba: alba} do
      assert Species.find_synonym("alba#{n} var. repanda").id == alba.id
    end

    test "returns nil when no synonym match" do
      assert Species.find_synonym("nonexistent synonym") == nil
    end

    test "matches synonyms that carry authorship", %{n: n, rubra: rubra} do
      set_synonyms(rubra, [
        "handeliana#{n} A.Camus",
        "argentata#{n} (Korth.) Oerst. 1867",
        "shumardii#{n} var. acerifolia E.J.Palmer 1927"
      ])

      assert Species.find_synonym("handeliana#{n}").id == rubra.id
      assert Species.find_synonym("argentata#{n}").id == rubra.id
      assert Species.find_synonym("shumardii#{n} var. acerifolia").id == rubra.id
    end

    test "does not match a name followed by a rank or another epithet", %{n: n, rubra: rubra} do
      set_synonyms(rubra, [
        "reticulata#{n} var. retifolia Liebm. 1869",
        "falcata#{n} pagodifolia"
      ])

      assert Species.find_synonym("reticulata#{n}") == nil
      assert Species.find_synonym("falcata#{n}") == nil
    end

    test "ignores case, extra whitespace, Quercus prefix, and hybrid sign", %{n: n, rubra: rubra} do
      set_synonyms(rubra, ["Quercus  Borealis#{n} Michx.f.", "×  fernaldii#{n} Trel."])

      assert Species.find_synonym("borealis#{n}").id == rubra.id
      assert Species.find_synonym("×fernaldii#{n}").id == rubra.id
      assert Species.find_synonym("× fernaldii#{n}").id == rubra.id
    end

    test "prefers an exact match over an author-suffixed one", %{n: n, alba: alba, rubra: rubra} do
      set_synonyms(alba, ["repanda#{n} Michx."])
      set_synonyms(rubra, ["repanda#{n}"])

      assert Species.find_synonym("repanda#{n}").id == rubra.id
    end

    test "treats LIKE wildcards in the lookup literally", %{n: n} do
      assert Species.find_synonym("%") == nil
      assert Species.find_synonym("alba#{n} var. repand_") == nil
    end

    test "returns nil for a blank name" do
      assert Species.find_synonym("  ") == nil
    end
  end

  describe "parent names" do
    test "resolve to keys, as References.key/1 compares them" do
      parent = species_fixture(scientific_name: "alba#{System.unique_integer([:positive])}")
      other = species_fixture()

      changeset =
        Species.change_species(%Oaks.Species.Species{}, %{
          scientific_name: "× test-hybrid",
          is_hybrid: true,
          taxon_id: genus_id(),
          parent1_name: "  #{String.upcase(parent.scientific_name)}  ",
          parent2_name: other.scientific_name
        })

      assert Ecto.Changeset.get_field(changeset, :parent1_id) == parent.id
      assert Ecto.Changeset.get_field(changeset, :parent2_id) == other.id
      assert changeset.valid?
    end

    test "the same species twice is an error on the second parent's name" do
      parent = species_fixture()

      changeset =
        Species.change_species(%Oaks.Species.Species{}, %{
          scientific_name: "× test-hybrid",
          is_hybrid: true,
          taxon_id: genus_id(),
          parent1_name: parent.scientific_name,
          parent2_name: parent.scientific_name
        })

      assert {"must differ from the first parent", _} = changeset.errors[:parent2_name]
    end

    test "a species can't name itself as a parent" do
      hybrid = hybrid_fixture()

      changeset = Species.change_species(hybrid, %{parent1_name: hybrid.scientific_name})

      assert {"can't be the species itself", _} = changeset.errors[:parent1_name]
    end

    test "the keys are checked too, as an import sets them" do
      parent = species_fixture()
      hybrid = hybrid_fixture()

      same =
        Oaks.Species.Species.changeset(hybrid, %{parent1_id: parent.id, parent2_id: parent.id})

      assert {"must differ from the first parent", _} = same.errors[:parent2_id]

      itself = Oaks.Species.Species.changeset(hybrid, %{parent2_id: hybrid.id})
      assert {"can't be the species itself", _} = itself.errors[:parent2_id]
    end

    test "an unknown name is a field error" do
      changeset =
        Species.change_species(%Oaks.Species.Species{}, %{
          scientific_name: "× test-hybrid",
          is_hybrid: true,
          taxon_id: genus_id(),
          parent1_name: "nowhere at all"
        })

      refute changeset.valid?
      assert changeset.errors[:parent1_name]
    end

    test "a blank name clears the key" do
      parent = species_fixture()
      hybrid = hybrid_fixture(parent1_id: parent.id)

      changeset = Species.change_species(hybrid, %{parent1_name: "  "})
      assert is_nil(Ecto.Changeset.get_field(changeset, :parent1_id))
    end
  end

  describe "change_species/2 hybrid flag" do
    test "requires the hybrid flag for names containing ×" do
      changeset = Species.change_species(%Oaks.Species.Species{}, %{scientific_name: "× foo"})
      assert changeset.errors[:is_hybrid]

      changeset =
        Species.change_species(%Oaks.Species.Species{}, %{
          scientific_name: "× foo",
          is_hybrid: true
        })

      refute changeset.errors[:is_hybrid]
    end
  end

  describe "placement/1" do
    defp steps(species), do: Enum.map(Species.placement(species), &{&1.level, &1.name})

    defp tree do
      subgenus = taxon_fixture(level: "subgenus")
      section = taxon_fixture(level: "section", parent_id: subgenus.id)
      subsection = taxon_fixture(level: "subsection", parent_id: section.id)
      complex = taxon_fixture(level: "complex", parent_id: subsection.id)
      %{subgenus: subgenus, section: section, subsection: subsection, complex: complex}
    end

    test "lists a species' taxon and the ranks above it, outermost first" do
      tree = tree()
      species = species_fixture(taxon_id: tree.complex.id)

      assert steps(species) == [
               {"subgenus", tree.subgenus.name},
               {"section", tree.section.name},
               {"subsection", tree.subsection.name},
               {"complex", tree.complex.name}
             ]
    end

    test "skips the ranks a species does not have below its taxon" do
      tree = tree()
      species = species_fixture(taxon_id: tree.section.id)

      assert steps(species) == [
               {"subgenus", tree.subgenus.name},
               {"section", tree.section.name}
             ]
    end

    test "keeps a hybrid's own taxon" do
      tree = tree()
      hybrid = hybrid_fixture(taxon_id: tree.section.id)

      assert steps(hybrid) == [
               {"subgenus", tree.subgenus.name},
               {"section", tree.section.name}
             ]
    end

    test "places a variety under its species, after the species' ranks" do
      tree = tree()
      species = species_fixture(taxon_id: tree.section.id)

      variety =
        species_fixture(
          scientific_name: "#{species.scientific_name} kingii",
          taxon_id: tree.section.id
        )

      assert %{level: "species", name: name, hybrid: false} =
               List.last(Species.placement(variety))

      assert name == species.scientific_name
    end

    test "places a named hybrid's subspecies under it, and never a formula under a word of it" do
      named = hybrid_fixture()
      nothosubspecies = hybrid_fixture(scientific_name: "#{named.scientific_name} montserratii")

      assert [%{level: "species", hybrid: true, name: name}] = Species.placement(nothosubspecies)
      assert name == named.scientific_name

      a = species_fixture()
      formula = hybrid_fixture(scientific_name: "#{a.scientific_name} × parvula")
      assert Species.placement(formula) == []
    end
  end

  defp set_synonyms(species, synonyms) do
    {:ok, _rows} = Species.replace_synonyms(editor_scope_fixture(), species, synonyms)
    species
  end

  # -- The data display contract (docs/species-photos-plan.md, Phase 4) --

  # A source row as get_species_full/1 preloads it, without the database.
  defp row(source_id, name, attrs \\ []) do
    struct(
      %Oaks.Sources.SpeciesSource{
        id: System.unique_integer([:positive]),
        source_id: source_id,
        source: %Oaks.Sources.Source{id: source_id, name: name}
      },
      attrs
    )
  end

  defp names(rows), do: Enum.map(rows, & &1.source.name)

  describe "ordered_sources/1" do
    test "puts the preferred row first, then Oak Compendium, Oaks of the World and the rest by name" do
      rows = [
        row(10, "zeta"),
        row(2, "Oaks of the World"),
        row(11, "Alpha"),
        row(3, "Oak Compendium"),
        row(12, "beta", is_preferred: true)
      ]

      assert names(Species.ordered_sources(rows)) ==
               ["beta", "Oak Compendium", "Oaks of the World", "Alpha", "zeta"]
    end

    test "keeps Oak Compendium ahead of Oaks of the World when neither is preferred, and is stable on ties" do
      rows = [
        row(21, "Same"),
        row(2, "Oaks of the World"),
        row(20, "Same"),
        row(3, "Oak Compendium")
      ]

      ordered = Species.ordered_sources(rows)

      assert names(ordered) == ["Oak Compendium", "Oaks of the World", "Same", "Same"]
      assert Enum.map(ordered, & &1.source_id) |> Enum.take(-2) == [20, 21]
      assert Species.ordered_sources(Enum.reverse(rows)) == ordered
    end
  end

  describe "default_source/1 and has_text?/1" do
    test "opens on the first row with any text, skipping blank and whitespace-only values" do
      blank = row(3, "Oak Compendium", leaves: "  ", common_names: [])
      texty = row(2, "Oaks of the World", range: "Missouri;")

      refute Species.has_text?(blank)
      assert Species.has_text?(texty)
      assert Species.default_source([blank, texty]) == texty
    end

    test "counts a common name alone as text" do
      assert Species.has_text?(row(4, "Sibley", common_names: ["Shumard Oak"]))
    end

    test "falls back to the first row when none has text, and nil for none" do
      first = row(3, "Oak Compendium")
      assert Species.default_source([first, row(2, "Oaks of the World")]) == first
      assert Species.default_source([]) == nil
    end
  end

  describe "common_name/1" do
    test "takes the first nonempty name of the first row in order that has one" do
      oc = row(3, "Oak Compendium", common_names: [])
      ootw = row(2, "Oaks of the World", common_names: ["Shumard's oak", "Other"])
      sibley = row(4, "Sibley", common_names: ["Shumard Oak"])

      assert Species.common_name([oc, ootw, sibley]) == {"Shumard's oak", ootw}
      assert Species.common_names(ootw) == ["Shumard's oak", "Other"]
    end

    test "is nil when no row has a name" do
      assert Species.common_name([row(3, "Oak Compendium"), row(2, "Oaks of the World")]) == nil
    end

    test "follows the rows' position, through get_species_full/1" do
      species = species_fixture()
      source = source_fixture()
      species_source_fixture(species, source)

      {:ok, _} =
        Species.replace_source_common_names(editor_scope_fixture(), species.id, source.id, [
          "first oak",
          "second oak"
        ])

      full = Species.get_species_full(species.scientific_name)
      rows = Species.ordered_sources(full.species_sources)

      assert Species.common_name(rows) == {"first oak", hd(rows)}
      assert Species.common_names(hd(rows)) == ["first oak", "second oak"]
    end
  end

  describe "covered?/1" do
    test "is true only when the Oak Compendium row has text" do
      refute Species.covered?([
               row(3, "Oak Compendium", miscellaneous: " "),
               row(2, "Oaks of the World", leaves: "x")
             ])

      refute Species.covered?([row(2, "Oaks of the World", leaves: "x")])
      assert Species.covered?([row(3, "Oak Compendium", twigs: "green")])
    end
  end

  describe "hybrids_with_other_parent/1" do
    test "pairs each hybrid with its parent that isn't this species" do
      parent = species_fixture()
      rubra = species_fixture(scientific_name: "rubra#{System.unique_integer([:positive])}")
      named = hybrid_fixture(parent1_id: parent.id, parent2_id: rubra.id)
      lone = hybrid_fixture(parent1_id: parent.id)

      assert parent |> Species.hybrids_with_other_parent() |> Enum.sort_by(& &1.name) ==
               Enum.sort_by(
                 [
                   %{name: named.scientific_name, other: rubra.scientific_name},
                   %{name: lone.scientific_name, other: nil}
                 ],
                 & &1.name
               )
    end

    test "is ordered by hybrid name" do
      parent = species_fixture()
      names = for _ <- 1..3, do: hybrid_fixture(parent1_id: parent.id).scientific_name

      assert Enum.map(Species.hybrids_with_other_parent(parent), & &1.name) == Enum.sort(names)
    end
  end

  describe "siblings/1" do
    test "lists the species in its taxon's subtree, without hybrids or varieties" do
      section = taxon_fixture(level: "section", parent_id: taxon_fixture(level: "subgenus").id)
      complex = taxon_fixture(level: "complex", parent_id: section.id)

      a = species_fixture(scientific_name: unique("a"), taxon_id: complex.id)
      b = species_fixture(scientific_name: unique("b"), taxon_id: complex.id)

      _variety =
        species_fixture(scientific_name: a.scientific_name <> " minor", taxon_id: complex.id)

      hybrid = hybrid_fixture(taxon_id: complex.id)

      assert %{level: "complex", name: name, names: names} = Species.siblings(a)
      assert name == complex.name
      assert names == Enum.sort([a.scientific_name, b.scientific_name])
      assert Species.siblings(hybrid).names == names
    end

    test "lists a variety's sister varieties under its species" do
      species = species_fixture()
      v1 = species_fixture(scientific_name: species.scientific_name <> " one")
      v2 = species_fixture(scientific_name: species.scientific_name <> " two")

      assert %{level: "species", names: names} = Species.siblings(v1)
      assert names == [v1.scientific_name, v2.scientific_name]
    end

    test "is nil with no group or no one else in it" do
      assert Species.siblings(species_fixture()) == nil

      alone = taxon_fixture(level: "complex", parent_id: taxon_fixture(level: "subsection").id)
      assert Species.siblings(species_fixture(taxon_id: alone.id)) == nil
    end
  end
end
