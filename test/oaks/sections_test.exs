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
  alias Oaks.Sections.Section
  alias Oaks.Sources
  alias Oaks.Species
  alias Oaks.Taxonomy

  defp scope, do: editor_scope_fixture()

  describe "making sections" do
    test "Oak Compendium's, about a species or a taxon, listed in the kinds' order" do
      oc = oak_compendium_fixture()
      species = species_fixture()

      assert {:ok,
              %Section{kind: "notes", provenance: "typed", text: "", agent_text: false} = notes} =
               Sections.create_section(scope(), {:species, species.id}, %{kind: "notes"})

      assert notes.source_id == oc.id

      assert {:ok, %Section{kind: "range"} = range} =
               Sections.create_section(scope(), {:species, species.id}, %{"kind" => "range"})

      taxon = taxon_fixture()

      assert {:ok, %Section{taxon_id: id, species_id: nil, kind: "overview"}} =
               Sections.create_section(scope(), {:taxon, taxon.id}, %{
                 kind: "overview",
                 provenance: "imported"
               })

      assert id == taxon.id
      assert [range.id, notes.id] == Enum.map(Sections.list_for({:species, species.id}), & &1.id)
    end

    test "need a kind of their subject's, one of each" do
      oak_compendium_fixture()
      species = species_fixture()
      taxon = taxon_fixture()

      for {subject, attrs, message} <- [
            {{:species, species.id}, %{}, "can't be blank"},
            {{:species, species.id}, %{kind: "miscellaneous"}, "isn't a species kind"},
            {{:species, species.id}, %{kind: "overview"}, "isn't a species kind"},
            {{:taxon, taxon.id}, %{kind: "leaves"}, "isn't a taxon kind"}
          ] do
        assert {:error, changeset} = Sections.create_section(scope(), subject, attrs)
        assert %{kind: [^message]} = errors_on(changeset)
      end

      assert {:ok, _} = Sections.create_section(scope(), {:species, species.id}, %{kind: "bark"})

      assert {:error, changeset} =
               Sections.create_section(scope(), {:species, species.id}, %{kind: "bark"})

      assert %{kind: ["is already a section of this species"]} = errors_on(changeset)

      assert {:ok, _} = Sections.create_section(scope(), {:taxon, taxon.id}, %{kind: "overview"})

      assert {:error, changeset} =
               Sections.create_section(scope(), {:taxon, taxon.id}, %{kind: "overview"})

      assert %{kind: ["is already a section of this taxon"]} = errors_on(changeset)

      # Another species can have the same kind.
      assert {:ok, _} =
               Sections.create_section(scope(), {:species, species_fixture().id}, %{kind: "bark"})
    end

    test "a section's kind never changes" do
      section = section_fixture(kind: "bark")
      changeset = Section.changeset(section, %{kind: "buds"})
      assert %{kind: ["can't be changed once stored"]} = errors_on(changeset)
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
                   kind: "notes",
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

    test "append_text adds to the end after a blank line, under the lock" do
      section = section_fixture(text: "First.\n\n\n")

      assert {:ok, %Section{text: "First.\n\nSecond.", lock_version: 2}} =
               Sections.append_text(scope(), section.id, "Second.")

      # A tab that loaded the section before is refused its save.
      assert {:error, :stale} = Sections.update_text(scope(), section.id, "stale", 1)

      empty = section_fixture(text: "  \n")
      assert {:ok, %Section{text: "Only."}} = Sections.append_text(scope(), empty.id, "Only.")
    end

    test "the agent flag is set and cleared only on purpose" do
      section = section_fixture(agent_text: true)

      assert {:ok, %{agent_text: true}} =
               Sections.update_text(scope(), section.id, "fixed a typo", 1)

      assert {:ok, %{agent_text: false}} = Sections.set_agent_text(scope(), section.id, false)
      assert {:ok, %{agent_text: true}} = Sections.set_agent_text(scope(), section.id, true)
    end
  end

  describe "deleting" do
    test "a section takes its citations with it" do
      section = section_fixture()
      citation = citation_fixture(section_id: section.id)

      assert {:ok, _} = Sections.delete_section(scope(), section.id)
      assert Sections.get_section(section.id) == nil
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
          kind: "notes",
          provenance: "imported",
          text: "Not Jeff's."
        })
        |> Repo.insert()

      for write <- [
            fn -> Sections.update_text(scope(), section.id, "changed", 1) end,
            fn -> Sections.append_text(scope(), section.id, "more") end,
            fn -> Sections.set_agent_text(scope(), section.id, true) end,
            fn -> Sections.delete_section(scope(), section.id) end
          ] do
        assert {:error, :not_oak_compendium} = write.()
      end

      assert %Section{text: "Not Jeff's."} = Sections.get_section(section.id)

      sections = Enum.find(Tables.all(), &(&1.name == "sections"))

      refute sections.prepare.(Section.changeset(%Section{}, %{source_id: other.id}), :create).valid?
    end
  end

  describe "reading" do
    test "counts by species and taxon, and searches the text" do
      species = species_fixture()
      taxon = taxon_fixture()
      word = "zqsec#{System.unique_integer([:positive])}"

      hit =
        section_fixture(species_id: species.id, kind: "bark", text: "Bark #{word}, 50% furrowed")

      first = section_fixture(species_id: species.id, kind: "range", text: "Range #{word}")
      section_fixture(taxon_id: taxon.id, text: "Overview #{word}")

      assert Sections.count_by_species()[species.id] == 2
      assert Sections.count_by_taxon()[taxon.id] == 1
      assert [hit.id] == Enum.map(Sections.search([word, "50%"], :all), & &1.id)

      assert [first.id, hit.id] ==
               Enum.map(Sections.search([word], %{species: [species.id], taxa: []}), & &1.id)

      assert [] = Sections.search([word], %{species: [], taxa: []})
      assert [_] = Sections.search([word], %{species: [], taxa: [taxon.id]})
      assert Sections.about?({:species, species.id})
      refute Sections.about?({:species, species_fixture().id})
    end
  end
end
