defmodule Oaks.MaterialsTest do
  use Oaks.DataCase

  import Oaks.AccountsFixtures, only: [editor_scope_fixture: 0]
  import Oaks.CitationsFixtures

  import Oaks.MaterialsFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Materials
  alias Oaks.Materials.Material
  alias Oaks.Repo
  alias Oaks.Species
  alias Oaks.Taxonomy

  describe "list_for_observations/1" do
    test "lists Jeff's comments on the observations, newest first, with their links" do
      n = System.unique_integer([:positive])
      species = species_fixture()
      old = material_fixture(inat_observation_id: n, written_on: ~D[2024-01-01])
      new = material_fixture(inat_observation_id: n, written_on: ~D[2025-01-01])
      material_link_fixture(material_id: new.id, species_id: species.id)
      material_fixture(inat_observation_id: n + 1)

      assert [first, second] = Materials.list_for_observations([n])
      assert {first.id, second.id} == {new.id, old.id}
      assert [%{species_id: species_id}] = first.links
      assert species_id == species.id
      assert Materials.list_for_observations([]) == []
    end
  end

  describe "delete_material/2" do
    test "deletes a material with its links, as an editor" do
      material = material_fixture()
      link = material_link_fixture(material_id: material.id, species_id: species_fixture().id)

      assert {:error, :unauthorized} = Materials.delete_material(nil, material.id)
      assert {:ok, _deleted} = Materials.delete_material(editor_scope_fixture(), material.id)
      refute Materials.get_material(material.id)
      refute Repo.get(Materials.Link, link.id)

      assert {:error, :not_found} = Materials.delete_material(editor_scope_fixture(), material.id)
    end

    test "is refused while a claim or section cites it" do
      material = material_fixture()
      citation_fixture(material_id: material.id)

      assert {:error, {:cited, %{claims: 1, sections: 0}}} =
               Materials.delete_material(editor_scope_fixture(), material.id)

      assert Materials.get_material(material.id)
    end
  end

  describe "the backfill's reads" do
    test "the latest day of Jeff's iNat comments and remarks, and the observations they're on" do
      latest = Materials.latest_inat_written_on()
      day = Date.add(latest || ~D[2026-01-01], 30)
      n = System.unique_integer([:positive])

      material_fixture(kind: "id_remark", inat_observation_id: n, written_on: day)
      material_fixture(kind: "manuscript", written_on: Date.add(day, 1))

      assert Materials.latest_inat_written_on() == day
      assert n in Materials.list_inat_observation_ids()
    end
  end

  describe "set_aside/3" do
    test "sets materials aside as Jeff's doing, and back" do
      scope = editor_scope_fixture()
      a = material_fixture()
      b = material_fixture()

      assert {:ok, 2} = Materials.set_aside(scope, [a.id, b.id], true)
      assert %{set_aside: true, set_aside_by: "jeff"} = Materials.get_material(a.id)

      assert {:ok, 2} = Materials.set_aside(scope, [a.id, b.id], false)
      assert %{set_aside: false, set_aside_by: nil} = Materials.get_material(b.id)
    end

    test "leaves a rule's mark as it is when setting aside, and clears it when setting back" do
      scope = editor_scope_fixture()
      by_rule = material_fixture(set_aside: true, set_aside_by: "rule")

      assert {:ok, 0} = Materials.set_aside(scope, [by_rule.id], true)
      assert Materials.get_material(by_rule.id).set_aside_by == "rule"

      assert {:ok, 1} = Materials.set_aside(scope, [by_rule.id], false)
      refute Materials.get_material(by_rule.id).set_aside
    end

    test "is refused without an editor's scope" do
      material = material_fixture()

      assert {:error, :unauthorized} = Materials.set_aside(nil, [material.id], true)
      refute Materials.get_material(material.id).set_aside
    end
  end

  describe "materials" do
    test "keep their text exactly as sent, untrimmed, and never change it" do
      text = "  Bristle tips make this an oak in the Red Oak Section.\n\n  "
      material = material_fixture(text: text, location: "  Monroe Lake  ")

      stored = Repo.get!(Material, material.id)
      assert stored.text == text
      assert stored.location == "Monroe Lake"

      changeset = Material.changeset(stored, %{text: "Corrected."})
      assert %{text: ["can't be changed once stored"]} = errors_on(changeset)
      assert Material.changeset(stored, %{triage_state: "triaged"}).valid?
    end

    test "check their kind, authorship and triage state" do
      assert {:error, changeset} =
               Materials.create_material(%{
                 kind: "tweet",
                 text: "x",
                 authorship: "someone",
                 triage_state: "maybe"
               })

      assert %{kind: [_], authorship: [_], triage_state: [_]} = errors_on(changeset)
    end

    test "say who set them aside exactly when they are set aside" do
      assert {:error, changeset} = Materials.create_material(%{base() | set_aside: true})
      assert %{set_aside_by: ["is required when set aside"]} = errors_on(changeset)

      assert {:error, changeset} = Materials.create_material(%{base() | set_aside_by: "rule"})
      assert %{set_aside_by: ["is only for set-aside material"]} = errors_on(changeset)

      assert {:error, changeset} =
               Materials.create_material(%{base() | set_aside: true, set_aside_by: "agent"})

      assert %{set_aside_by: [_]} = errors_on(changeset)

      assert {:ok, %Material{set_aside_by: "rule"}} =
               Materials.create_material(%{base() | set_aside: true, set_aside_by: "rule"})
    end

    test "start new, and have unique external keys" do
      material = material_fixture()
      assert {:ok, fresh} = Materials.create_material(Map.delete(base(), :triage_state))
      assert fresh.triage_state == "new"

      assert {:error, changeset} =
               Materials.create_material(%{base() | external_key: material.external_key})

      assert %{external_key: ["has already been taken"]} = errors_on(changeset)
    end

    test "a duplicate points at an original, never at another duplicate" do
      original = material_fixture()
      duplicate = material_fixture(duplicate_of_id: original.id)
      assert duplicate.duplicate_of_id == original.id

      assert {:error, changeset} =
               Materials.create_material(%{base() | duplicate_of_id: duplicate.id})

      assert %{duplicate_of_id: ["is itself a duplicate"]} = errors_on(changeset)
    end

    test "an update can't chain duplicates, point a material at itself or make a cycle" do
      original = material_fixture()
      duplicate = material_fixture(duplicate_of_id: original.id)
      other = material_fixture()

      update = fn material, of ->
        material
        |> Material.changeset(%{duplicate_of_id: of})
        |> Materials.validate_duplicate_of()
      end

      assert %{duplicate_of_id: ["has duplicates of its own"]} =
               errors_on(update.(original, other.id))

      assert %{duplicate_of_id: ["can't be the material itself"]} =
               errors_on(update.(other, other.id))

      assert %{duplicate_of_id: ["is itself a duplicate"]} =
               errors_on(update.(original, duplicate.id))

      assert update.(other, original.id).valid?
    end

    test "inspect never shows the private fields" do
      material =
        material_fixture(
          text: "zqprivate text",
          url: "https://example.org/zqprivate",
          location: "zqprivate place",
          jeff_id_as_written: "Quercus zqprivate",
          community_id_as_written: "Quercus zqprivate"
        )

      refute inspect(material) =~ "zqprivate"
      refute inspect(%{nested: [material]}) =~ "zqprivate"
    end
  end

  describe "links" do
    setup do
      %{
        species: species_fixture(),
        taxon: taxon_fixture(level: "section"),
        material: material_fixture()
      }
    end

    test "name exactly one species or taxon", %{species: species, taxon: taxon, material: m} do
      assert {:error, changeset} = Materials.create_link(%{material_id: m.id, role: "about"})
      assert %{species_id: ["needs a species or a taxon"]} = errors_on(changeset)

      assert {:error, changeset} =
               Materials.create_link(%{
                 material_id: m.id,
                 role: "about",
                 species_id: species.id,
                 taxon_id: taxon.id
               })

      assert %{species_id: ["can't be set with a taxon"]} = errors_on(changeset)
    end

    test "name a character or a part, not both", %{species: species, material: m} do
      character = character_fixture()

      assert {:error, changeset} =
               Materials.create_link(%{
                 material_id: m.id,
                 role: "about",
                 species_id: species.id,
                 character_id: character.id,
                 part_id: character.part_id
               })

      assert %{part_id: ["can't be set with a character"]} = errors_on(changeset)

      assert {:ok, _} =
               Materials.create_link(%{
                 material_id: m.id,
                 role: "about",
                 species_id: species.id,
                 part_id: character.part_id
               })
    end

    test "check their role", %{species: species, material: m} do
      assert {:error, changeset} =
               Materials.create_link(%{material_id: m.id, role: "cites", species_id: species.id})

      assert %{role: [_]} = errors_on(changeset)
    end

    test "a duplicate link, NULL columns and all, is a changeset error",
         %{species: species, material: m} do
      attrs = %{material_id: m.id, role: "about", species_id: species.id}
      assert {:ok, _} = Materials.create_link(attrs)
      assert {:error, changeset} = Materials.create_link(attrs)
      assert %{material_id: ["already has this link"]} = errors_on(changeset)

      # Another role, or a part, is another link.
      assert {:ok, _} = Materials.create_link(%{attrs | role: "mentions"})
      assert {:ok, _} = Materials.create_link(Map.put(attrs, :part_id, part_fixture().id))
    end

    test "a material's links go with it", %{species: species, material: m} do
      material_link_fixture(material_id: m.id, species_id: species.id)
      Repo.delete!(m)
      refute Materials.linked?({:species, species.id})
    end
  end

  describe "reading" do
    setup do
      species = species_fixture()
      other = species_fixture()
      taxon = taxon_fixture(level: "section")

      old = material_fixture(written_on: ~D[2024-05-01], text: "Old oak note")

      new =
        material_fixture(written_on: ~D[2026-01-01], text: "New oak note", triage_state: "new")

      undated = material_fixture(text: "A manuscript paragraph", kind: "manuscript")

      aside =
        material_fixture(text: "Set aside", set_aside: true, set_aside_by: "jeff")

      for m <- [old, new, undated, aside],
          do: material_link_fixture(material_id: m.id, species_id: species.id)

      material_link_fixture(material_id: old.id, species_id: other.id, role: "mentions")
      on_taxon = material_fixture(text: "On the section", triage_state: "unreviewed")
      material_link_fixture(material_id: on_taxon.id, taxon_id: taxon.id)

      %{
        species: species,
        other: other,
        taxon: taxon,
        old: old,
        new: new,
        undated: undated,
        aside: aside,
        on_taxon: on_taxon
      }
    end

    test "list a species' material newest first, undated last, links preloaded", ctx do
      ids = Enum.map(Materials.list_for_species(ctx.species.id), & &1.id)
      assert Enum.take(ids, 2) == [ctx.new.id, ctx.old.id]
      assert List.last(ids) == ctx.undated.id or List.last(ids) == ctx.aside.id
      assert MapSet.new(ids) == MapSet.new([ctx.old.id, ctx.new.id, ctx.undated.id, ctx.aside.id])

      assert [%{links: links}] = Materials.list_for_species(ctx.other.id)
      assert length(links) == 2

      assert [%{id: id}] = Materials.list_for_taxon(ctx.taxon.id)
      assert id == ctx.on_taxon.id
    end

    test "count what is about each species and taxon", ctx do
      assert Materials.count_by_species()[ctx.species.id] ==
               %{about: 4, new: 1, set_aside: 1, unreviewed: 0}

      # A mention isn't about it.
      refute Map.has_key?(Materials.count_by_species(), ctx.other.id)

      assert Materials.count_by_taxon()[ctx.taxon.id] ==
               %{about: 1, new: 0, set_aside: 0, unreviewed: 1}
    end

    test "search every word, LIKE escaped, within a scope", ctx do
      assert [%{id: id}] = Materials.search(["OAK", "old"], %{species: [ctx.other.id], taxa: []})
      assert id == ctx.old.id

      hits = Materials.search(["oak"], %{species: [ctx.species.id], taxa: []})
      assert Enum.map(hits, & &1.id) == [ctx.new.id, ctx.old.id]

      assert [] = Materials.search(["section"], %{species: [ctx.species.id], taxa: []})
      assert [_] = Materials.search(["section"], %{species: [], taxa: [ctx.taxon.id]})
      assert ctx.on_taxon.id in Enum.map(Materials.search(["section"], :all), & &1.id)

      percent = material_fixture(text: "About 50% of them")
      material_link_fixture(material_id: percent.id, species_id: ctx.species.id)
      assert [%{id: id}] = Materials.search(["50%"], %{species: [ctx.species.id], taxa: []})
      assert id == percent.id
      assert [] = Materials.search(["5_%"], %{species: [ctx.species.id], taxa: []})
      assert [] = Materials.search([], :all)
    end

    test "linked?/1 says whether anything points at a species or taxon", ctx do
      assert Materials.linked?({:species, ctx.species.id})
      assert Materials.linked?({:species, ctx.other.id})
      assert Materials.linked?({:taxon, ctx.taxon.id})
      refute Materials.linked?({:species, species_fixture().id})
    end
  end

  describe "deleting what material points at" do
    test "a species with material can't be deleted" do
      species = species_fixture()
      material_link_fixture(species_id: species.id, role: "mentions")

      assert {:error, changeset} = Species.delete_species(editor_scope_fixture(), species)
      assert {"has material linked to it in the workbench", _} = changeset.errors[:base]
      assert Repo.get(Oaks.Species.Species, species.id)
    end

    test "a taxon with material can't be deleted, though a taxon without can" do
      taxon = taxon_fixture(level: "section")
      material_link_fixture(taxon_id: taxon.id)

      assert %{material: true} = Taxonomy.taxon_usage(taxon)

      assert {:error, {:in_use, %{material: true}}} =
               Taxonomy.delete_taxon(editor_scope_fixture(), taxon)

      bare = taxon_fixture(level: "section")
      assert %{material: false} = Taxonomy.taxon_usage(bare)
      assert {:ok, _} = Taxonomy.delete_taxon(editor_scope_fixture(), bare)
    end
  end

  defp base do
    %{
      kind: "id_remark",
      text: "A remark #{System.unique_integer([:positive])}.",
      authorship: "jeff",
      set_aside: false,
      set_aside_by: nil,
      duplicate_of_id: nil,
      triage_state: "triaged",
      external_key: "i#{System.unique_integer([:positive])}"
    }
  end
end
