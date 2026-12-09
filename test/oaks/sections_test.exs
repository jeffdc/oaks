defmodule Oaks.SectionsTest do
  use Oaks.DataCase

  import Oaks.AccountsFixtures
  import Oaks.CitationsFixtures
  import Oaks.SectionsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures

  alias Oaks.Citations
  alias Oaks.Import.Tables
  alias Oaks.Repo
  alias Oaks.Sections
  alias Oaks.Sections.{Section, SectionTag}
  alias Oaks.Sources
  alias Oaks.Species
  alias Oaks.Taxonomy

  defp scope, do: editor_scope_fixture()

  describe "making sections" do
    test "Oak Compendium's, about a species or a taxon, after the subject's others" do
      oc = oak_compendium_fixture()
      species = species_fixture()

      assert {:ok,
              %Section{position: 0, provenance: "typed", text: "", agent_text: false} = first} =
               Sections.create_section(scope(), {:species, species.id})

      assert first.source_id == oc.id

      assert {:ok, %Section{position: 1}} =
               Sections.create_section(scope(), {:species, species.id})

      taxon = taxon_fixture()

      assert {:ok, %Section{taxon_id: id, species_id: nil}} =
               Sections.create_section(scope(), {:taxon, taxon.id}, %{provenance: "imported"})

      assert id == taxon.id
      assert [_, _] = Sections.list_for({:species, species.id})
    end

    test "are about exactly one species or taxon (the subject CHECK)" do
      section = section_fixture()
      changeset = Section.changeset(%Section{}, Map.from_struct(section) |> Map.drop([:id]))

      assert %{species_id: ["can't be set with a taxon"]} =
               errors_on(
                 Section.changeset(%Section{}, %{
                   source_id: section.source_id,
                   species_id: section.species_id,
                   taxon_id: taxon_fixture().id,
                   position: 0,
                   provenance: "typed"
                 })
               )

      for {field, value} <- [taxon_id: taxon_fixture().id, species_id: nil] do
        assert {:error, failed} =
                 changeset |> Ecto.Changeset.force_change(field, value) |> Repo.insert()

        assert %{species_id: [_]} = errors_on(failed), inspect(field)
      end

      assert {:error, failed} =
               changeset |> Ecto.Changeset.force_change(:provenance, "rumour") |> Repo.insert()

      assert %{provenance: [_]} = errors_on(failed)
    end
  end

  describe "a section's text" do
    test "is kept as typed: untrimmed, with \\r\\n made \\n, at most 20,000 characters" do
      section = section_fixture()

      assert {:ok, %Section{text: "\n  Two lines\nand a space ", lock_version: 2}} =
               Sections.update_text(scope(), section.id, "\n  Two lines\r\nand a space ", 1)

      assert {:ok, %Section{text: ""}} = Sections.update_text(scope(), section.id, "", 2)

      assert {:error, changeset} =
               Sections.update_text(scope(), section.id, String.duplicate("é", 20_001), 3)

      assert %{text: [_]} = errors_on(changeset)
    end

    test "a save from a stale version returns :stale and changes nothing" do
      section = section_fixture(text: "first")
      assert {:ok, saved} = Sections.update_text(scope(), section.id, "from tab one", 1)
      assert {:error, :stale} = Sections.update_text(scope(), section.id, "from tab two", 1)
      assert Sections.get_section(section.id).text == "from tab one"

      assert {:ok, _} =
               Sections.update_text(scope(), section.id, "tab two, reloaded", saved.lock_version)
    end

    test "the agent flag is set and cleared only on purpose" do
      section = section_fixture(agent_text: true)

      assert {:ok, %{agent_text: true}} =
               Sections.update_text(scope(), section.id, "fixed a typo", 1)

      assert {:ok, %{agent_text: false}} = Sections.set_agent_text(scope(), section.id, false)
      assert {:ok, %{agent_text: true}} = Sections.set_agent_text(scope(), section.id, true)
    end
  end

  describe "order" do
    test "move swaps a section with its neighbour, and stays at either end" do
      species = species_fixture()
      [a, b, c] = for _ <- 1..3, do: section_fixture(species_id: species.id)
      order = fn -> Enum.map(Sections.list_for({:species, species.id}), & &1.id) end

      assert {:ok, _} = Sections.move(scope(), c.id, :up)
      assert order.() == [a.id, c.id, b.id]
      assert {:ok, _} = Sections.move(scope(), a.id, :up)
      assert order.() == [a.id, c.id, b.id]
      assert {:ok, _} = Sections.move(scope(), a.id, :down)
      assert order.() == [c.id, a.id, b.id]
    end

    test "ties from an import sort out on a move" do
      species = species_fixture()
      [a, b] = for _ <- 1..2, do: section_fixture(species_id: species.id, position: 0)
      assert {:ok, _} = Sections.move(scope(), b.id, :up)

      assert [{b.id, 0}, {a.id, 1}] ==
               Enum.map(Sections.list_for({:species, species.id}), &{&1.id, &1.position})
    end
  end

  describe "tags" do
    test "are normalized and unique per section, and offered back" do
      section = section_fixture()

      assert {:ok, %SectionTag{tag: "growth habit"} = tag} =
               Sections.add_tag(scope(), section.id, " Growth   Habit ")

      assert {:error, changeset} = Sections.add_tag(scope(), section.id, "growth habit")
      assert %{tag: ["is already a tag of this section"]} = errors_on(changeset)
      assert {:error, changeset} = Sections.add_tag(scope(), section.id, "   ")
      assert %{tag: [_]} = errors_on(changeset)
      assert "growth habit" in Sections.list_tags()

      assert {:ok, _} = Sections.remove_tag(scope(), tag.id)
      assert Sections.get_section(section.id).tags == []
    end
  end

  describe "deleting" do
    test "a section takes its tags and citations with it" do
      section = section_fixture()
      section_tag_fixture(section_id: section.id)
      citation = citation_fixture(section_id: section.id)
      tags = Sections.count_tags()

      assert {:ok, _} = Sections.delete_section(scope(), section.id)
      assert Sections.get_section(section.id) == nil
      assert Sections.count_tags() == tags - 1
      refute Citations.cited?({:material, citation.material_id})
    end

    test "a species, taxon or source with sections can't be deleted" do
      species = species_fixture()
      section_fixture(species_id: species.id)
      assert {:error, changeset} = Species.delete_species(editor_scope_fixture(), species)
      assert {"has Oak Compendium sections about it", _} = changeset.errors[:base]

      taxon = taxon_fixture()
      section_fixture(taxon_id: taxon.id)
      assert %{sections: true} = Taxonomy.taxon_usage(taxon)

      assert {:error, {:in_use, %{sections: true}}} =
               Taxonomy.delete_taxon(editor_scope_fixture(), taxon)

      source = oak_compendium_fixture()
      assert {:error, changeset} = Sources.delete_source(editor_scope_fixture(), source)
      assert %{id: [_]} = errors_on(changeset)
      assert Sections.from_source?(source.id)
    end
  end

  describe "Oak Compendium only" do
    test "a section of another source is refused by every write, and by the import" do
      oak_compendium_fixture()
      other = source_fixture()

      {:ok, section} =
        %Section{}
        |> Section.changeset(%{
          source_id: other.id,
          species_id: species_fixture().id,
          position: 0,
          provenance: "imported",
          text: "Not Jeff's."
        })
        |> Repo.insert()

      {:ok, tag} =
        %SectionTag{}
        |> SectionTag.changeset(%{section_id: section.id, tag: "x"})
        |> Repo.insert()

      for write <- [
            fn -> Sections.update_text(scope(), section.id, "changed", 1) end,
            fn -> Sections.set_agent_text(scope(), section.id, true) end,
            fn -> Sections.move(scope(), section.id, :up) end,
            fn -> Sections.add_tag(scope(), section.id, "y") end,
            fn -> Sections.remove_tag(scope(), tag.id) end,
            fn -> Sections.delete_section(scope(), section.id) end
          ] do
        assert {:error, :not_oak_compendium} = write.()
      end

      assert %Section{text: "Not Jeff's.", tags: [_]} = Sections.get_section(section.id)

      sections = Enum.find(Tables.all(), &(&1.name == "sections"))

      refute sections.prepare.(Section.changeset(%Section{}, %{source_id: other.id}), :create).valid?
    end
  end

  describe "reading" do
    test "counts by species and taxon, and searches the text" do
      species = species_fixture()
      taxon = taxon_fixture()
      word = "zqsec#{System.unique_integer([:positive])}"
      hit = section_fixture(species_id: species.id, text: "Bark #{word}, 50% furrowed")
      section_fixture(species_id: species.id)
      section_fixture(taxon_id: taxon.id, text: "Overview #{word}")

      assert Sections.count_by_species()[species.id] == 2
      assert Sections.count_by_taxon()[taxon.id] == 1
      assert [hit.id] == Enum.map(Sections.search([word, "50%"], :all), & &1.id)

      assert [] = Sections.search([word], %{species: [], taxa: []})
      assert [_] = Sections.search([word], %{species: [], taxa: [taxon.id]})
      assert Sections.about?({:species, species.id})
      refute Sections.about?({:species, species_fixture().id})
    end
  end
end
