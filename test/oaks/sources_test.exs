defmodule Oaks.SourcesTest do
  @moduledoc """
  Tests for the Sources context module.
  """
  use Oaks.DataCase

  import Oaks.AccountsFixtures, only: [editor_scope_fixture: 0]
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures

  alias Oaks.Sources
  alias Oaks.Sources.SpeciesSource

  # Two sources: `ootw` has alba and rubra, `compendium` has stellata.
  setup do
    n = System.unique_integer([:positive])
    alba = species_fixture(scientific_name: "alba#{n}")
    rubra = species_fixture(scientific_name: "rubra#{n}")
    stellata = species_fixture(scientific_name: "stellata#{n}")

    ootw = source_fixture(name: "Oaks of the World #{n}")
    compendium = source_fixture(name: "Oak Compendium #{n}", source_type: "personal_observation")

    species_source_fixture(rubra, ootw)
    species_source_fixture(alba, ootw)
    species_source_fixture(stellata, compendium)

    %{alba: alba, rubra: rubra, stellata: stellata, ootw: ootw, compendium: compendium}
  end

  describe "list_sources/0" do
    test "returns all sources ordered by name", %{ootw: ootw, compendium: compendium} do
      sources = Sources.list_sources()
      assert length(sources) == Sources.count()
      names = Enum.map(sources, & &1.name)
      assert names == Enum.sort(names)
      assert ootw.name in names
      assert compendium.name in names
    end
  end

  describe "list_sources_with_species_count/0" do
    test "returns all sources with species counts", %{ootw: ootw, compendium: compendium} do
      sources = Sources.list_sources_with_species_count()
      assert length(sources) == Sources.count()

      assert Enum.find(sources, &(&1.id == ootw.id)).species_count == 2
      assert Enum.find(sources, &(&1.id == compendium.id)).species_count == 1
    end

    test "counts zero for a source with no species" do
      unused = source_fixture()

      sources = Sources.list_sources_with_species_count()
      assert Enum.find(sources, &(&1.id == unused.id)).species_count == 0
    end

    test "returns expected fields" do
      [source | _] = Sources.list_sources_with_species_count()
      assert Map.has_key?(source, :id)
      assert Map.has_key?(source, :name)
      assert Map.has_key?(source, :source_type)
      assert Map.has_key?(source, :species_count)
    end

    test "sources are ordered by name" do
      sources = Sources.list_sources_with_species_count()
      names = Enum.map(sources, & &1.name)
      assert names == Enum.sort(names)
    end
  end

  describe "get_source/1" do
    test "returns the source for a valid ID", %{ootw: ootw} do
      source = Sources.get_source(ootw.id)
      assert source.name == ootw.name
      assert source.source_type == "website"
    end

    test "returns nil for unknown ID" do
      assert Sources.get_source(-1) == nil
    end
  end

  describe "get_species_for_source/1" do
    test "returns species associated with a source", ctx do
      species = Sources.get_species_for_source(ctx.ootw.id)
      assert length(species) == 2
      names = Enum.map(species, & &1.scientific_name)
      assert ctx.alba.scientific_name in names
      assert ctx.rubra.scientific_name in names
    end

    test "returns species ordered by scientific name", %{ootw: ootw} do
      species = Sources.get_species_for_source(ootw.id)
      names = Enum.map(species, & &1.scientific_name)
      assert names == Enum.sort(names)
    end

    test "returns the one species of a single-species source", ctx do
      assert [species] = Sources.get_species_for_source(ctx.compendium.id)
      assert species.id == ctx.stellata.id
    end

    test "returns empty list for nonexistent source" do
      assert Sources.get_species_for_source(-1) == []
    end
  end

  describe "list_species_sources/1" do
    test "returns a species' rows with their sources, by source name", ctx do
      species_source_fixture(ctx.alba, ctx.compendium)

      assert [first, second] = Sources.list_species_sources(ctx.alba.id)
      assert first.source.id == ctx.compendium.id
      assert second.source.id == ctx.ootw.id
    end
  end

  describe "count_descriptions_by_species/0" do
    test "counts rows with any nonblank description field", ctx do
      species_source_fixture(ctx.alba, ctx.compendium, leaves: "Lobed.")
      species_source_fixture(ctx.rubra, ctx.compendium, bark: "  ", url: "https://example.org/r")

      counts = Sources.count_descriptions_by_species()

      assert counts[ctx.alba.id] == 1
      refute Map.has_key?(counts, ctx.rubra.id)
    end
  end

  describe "search_descriptions/2" do
    setup ctx do
      species_source_fixture(ctx.alba, ctx.compendium,
        leaves: "Lobed, 5-9 lobes",
        bark: "Pale, lobed plates"
      )

      species_source_fixture(ctx.rubra, ctx.compendium, leaves: "Bristle-tipped lobes")
      :ok
    end

    test "returns each field containing every word, case-insensitively", ctx do
      hits = Sources.search_descriptions(["LOBED"], [ctx.alba.id, ctx.rubra.id])

      assert Enum.map(hits, &{&1.species_source.species_id, &1.field}) ==
               [{ctx.alba.id, :leaves}, {ctx.alba.id, :bark}]

      assert [%{field: :bark}] = Sources.search_descriptions(["lobed", "plates"], :all)
    end

    test "searches only the given species", ctx do
      assert Sources.search_descriptions(["bristle"], [ctx.alba.id]) == []
      assert [%{text: "Bristle-tipped lobes"}] = Sources.search_descriptions(["bristle"], :all)
    end

    test "finds nothing for no words or no species", ctx do
      assert Sources.search_descriptions([], :all) == []
      assert Sources.search_descriptions(["lobed"], []) == []
      assert Sources.search_descriptions(["lobed%"], [ctx.alba.id]) == []
    end
  end

  describe "count/0" do
    test "returns total number of sources" do
      before = Sources.count()
      source_fixture()
      assert Sources.count() == before + 1
    end
  end

  describe "delete_source/2" do
    test "returns an error while species have data from the source", %{ootw: ootw} do
      assert {:error, changeset} = Sources.delete_source(editor_scope_fixture(), ootw)
      assert %{id: ["has species data"]} = errors_on(changeset)
      assert Sources.get_source(ootw.id)
    end

    test "deletes a source with no species data" do
      source = source_fixture()
      assert {:ok, _} = Sources.delete_source(editor_scope_fixture(), source)
      refute Sources.get_source(source.id)
    end

    test "refuses the site's own two, even with nothing using them" do
      for source <- [oak_compendium_fixture(), jeff_research_fixture()] do
        assert {:error, changeset} = Sources.delete_source(editor_scope_fixture(), source)
        assert %{id: ["is the site's own source"]} = errors_on(changeset)
        assert Sources.get_source(source.id)
      end
    end
  end

  describe "update_source/3" do
    test "the site's own two keep their kind; their other fields change" do
      for source <- [oak_compendium_fixture(), jeff_research_fixture()] do
        assert {:error, changeset} =
                 Sources.update_source(editor_scope_fixture(), source, %{kind: "book"})

        assert %{kind: ["can't change: the site finds " <> _]} = errors_on(changeset)
        assert Sources.get_source(source.id).kind == source.kind

        assert {:ok, %{author: "Jeff Clark"}} =
                 Sources.update_source(editor_scope_fixture(), source, %{author: "Jeff Clark"})
      end
    end

    test "another source can't take a one-of kind that is taken" do
      oak_compendium_fixture()
      source = source_fixture()

      assert {:error, changeset} =
               Sources.update_source(editor_scope_fixture(), source, %{kind: "oak_compendium"})

      assert %{kind: ["there is already a source of this kind"]} = errors_on(changeset)
    end
  end

  describe "count_rows_by_source/0" do
    test "counts each source's species rows; one with none is absent", ctx do
      counts = Sources.count_rows_by_source()
      assert counts[ctx.ootw.id] == 2
      assert counts[ctx.compendium.id] == 1
      refute Map.has_key?(counts, source_fixture().id)
    end
  end

  describe "a species' source rows, written in the workbench" do
    defp scope, do: editor_scope_fixture()

    test "Oak Compendium's row is never added or deleted, and its text never changes", ctx do
      oc = oak_compendium_fixture()
      species = species_fixture()

      assert {:error, changeset} =
               Sources.create_species_source(scope(), %{species_id: species.id, source_id: oc.id})

      assert %{source_id: ["is Oak Compendium, whose text is written as sections"]} =
               errors_on(changeset)

      refute oc.id in Enum.map(Sources.available_sources_for_species(species.id), & &1.id)
      assert ctx.ootw.id in Enum.map(Sources.available_sources_for_species(species.id), & &1.id)

      # The import makes one, as the fixture does.
      row = species_source_fixture(species, oc, leaves: "Jeff's words.")

      assert {:error, changeset} = Sources.update_species_source(scope(), row, %{leaves: "x"})
      assert %{leaves: [_]} = errors_on(changeset)

      assert {:ok, %{url: "https://example.com/a", is_preferred: true}} =
               Sources.update_species_source(scope(), row, %{
                 url: "https://example.com/a",
                 is_preferred: true,
                 local_names: "white oak"
               })

      assert [%{name: "white oak"}] = Oaks.Species.source_common_names(species.id, oc.id)
      assert {:error, %Ecto.Changeset{}} = Sources.delete_species_source(scope(), row)
      assert Repo.get(SpeciesSource, row.id)
    end

    test "prefer_oak_compendium/2 switches a species, making its row when missing", ctx do
      oc = oak_compendium_fixture()
      species = species_fixture()
      other = species_source_fixture(species, ctx.ootw, leaves: "Lobed.", is_preferred: true)

      assert {:ok, %SpeciesSource{is_preferred: true} = row} =
               Sources.prefer_oak_compendium(scope(), species)

      assert %{source_id: source_id, url: nil, leaves: nil} = Repo.get!(SpeciesSource, row.id)
      assert source_id == oc.id
      refute Repo.get!(SpeciesSource, other.id).is_preferred

      # Again, and after switching back: the same row, preferred.
      assert {:ok, _} = Sources.update_species_source(scope(), other, %{is_preferred: true})
      refute Repo.get!(SpeciesSource, row.id).is_preferred
      assert {:ok, %{id: same}} = Sources.prefer_oak_compendium(scope(), species)
      assert same == row.id
      assert Repo.get!(SpeciesSource, row.id).is_preferred
      refute Repo.get!(SpeciesSource, other.id).is_preferred

      # A row the import made keeps its text and names.
      kept = species_fixture()

      existing =
        species_source_fixture(kept, oc, leaves: "Jeff's words.", local_names: ["an oak"])

      assert {:ok, %{id: id}} = Sources.prefer_oak_compendium(scope(), kept)
      assert id == existing.id
      assert %{leaves: "Jeff's words.", is_preferred: true} = Repo.get!(SpeciesSource, id)
      assert [%{name: "an oak"}] = Oaks.Species.source_common_names(kept.id, oc.id)
    end

    test "a species has one preferred row: setting one clears the others", ctx do
      species = species_fixture()

      [a, b] =
        for source <- [ctx.ootw, ctx.compendium], do: species_source_fixture(species, source)

      assert {:ok, _} = Sources.update_species_source(scope(), a, %{is_preferred: true})
      assert {:ok, _} = Sources.update_species_source(scope(), b, %{is_preferred: true})

      assert {Repo.get!(SpeciesSource, a.id).is_preferred,
              Repo.get!(SpeciesSource, b.id).is_preferred} == {false, true}

      third = source_fixture()

      assert {:ok, c} =
               Sources.create_species_source(scope(), %{
                 species_id: species.id,
                 source_id: third.id,
                 is_preferred: true
               })

      preferred =
        for row <- Sources.list_species_sources(species.id), row.is_preferred, do: row.id

      assert preferred == [c.id]

      # Oak Compendium's row can be the preferred one too.
      oc_row = species_source_fixture(species, oak_compendium_fixture())
      assert {:ok, _} = Sources.update_species_source(scope(), oc_row, %{is_preferred: true})

      preferred =
        for row <- Sources.list_species_sources(species.id), row.is_preferred, do: row.id

      assert preferred == [oc_row.id]

      # Another species' preferred row isn't touched.
      other = species_fixture()
      d = species_source_fixture(other, ctx.ootw, is_preferred: true)
      assert Repo.get!(SpeciesSource, d.id).is_preferred
    end

    test "a field saves alone, and an edit keeps the other fields", ctx do
      species = species_fixture()
      row = species_source_fixture(species, ctx.ootw, leaves: "Leaves.", bark: "Bark.")

      assert {:ok, %{leaves: "New leaves.", bark: "Bark."}} =
               Sources.update_species_source(scope(), row, %{"leaves" => "New leaves."})
    end
  end
end
