defmodule Oaks.DeleteChecksTest do
  @moduledoc """
  Every foreign key that blocks deleting a species, taxon or source
  (RESTRICT, or NO ACTION, which blocks the same way) is checked before the
  delete: SQLite reports a failed foreign key without naming it, so the
  app would crash instead of saying why.

  The keys are read from the database with `PRAGMA foreign_key_list`, so a
  new table that points at species, taxa or sources fails here until its
  key is added below with a row that proves the check refuses.
  """
  use Oaks.DataCase

  import Oaks.AccountsFixtures, only: [editor_scope_fixture: 0]
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.ObservationsFixtures
  import Oaks.SectionsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures

  alias Oaks.Repo
  alias Oaks.Sources
  alias Oaks.Species
  alias Oaks.Taxonomy

  # Each blocking key, and a row of its table pointing at a new parent,
  # returning the parent. `images.species_id` is the one key the delete
  # handles rather than refuses: `Species.delete_species/1` deletes a
  # species' photos in its own transaction (`images_test.exs`, "delete").
  @handled [{"images", "species_id", "species"}]

  defp referencing_rows do
    %{
      {"species", "parent1_id", "species"} => fn ->
        parent = species_fixture()
        hybrid_fixture(parent1_id: parent.id, parent2_id: species_fixture().id)
        parent
      end,
      {"species", "parent2_id", "species"} => fn ->
        parent = species_fixture()
        hybrid_fixture(parent1_id: species_fixture().id, parent2_id: parent.id)
        parent
      end,
      {"material_links", "species_id", "species"} => fn ->
        species = species_fixture()
        material_link_fixture(species_id: species.id)
        species
      end,
      {"observations", "species_id", "species"} => fn ->
        species = species_fixture()
        observation_fixture(species_id: species.id)
        species
      end,
      {"observation_lookalikes", "species_id", "species"} => fn ->
        species = species_fixture()
        observation_lookalike_fixture({:species, species.id})
        species
      end,
      {"claims", "species_id", "species"} => fn ->
        species = species_fixture()
        claim_fixture(species_id: species.id)
        species
      end,
      {"claim_values", "relative_to_id", "species"} => fn ->
        parent = species_fixture()

        claim_value_fixture(
          claim_id: claim_fixture().id,
          kind: "relative",
          relation: "like_parent",
          relative_to_id: parent.id
        )

        parent
      end,
      {"sections", "species_id", "species"} => fn ->
        species = species_fixture()
        section_fixture(species_id: species.id)
        species
      end,
      {"species", "taxon_id", "taxa"} => fn ->
        taxon = taxon_tree_fixture().section
        species_fixture(taxon_id: taxon.id)
        taxon
      end,
      {"taxa", "parent_id", "taxa"} => fn -> taxon_tree_fixture().subgenus end,
      {"material_links", "taxon_id", "taxa"} => fn ->
        taxon = taxon_fixture()
        material_link_fixture(taxon_id: taxon.id)
        taxon
      end,
      {"observations", "taxon_id", "taxa"} => fn ->
        taxon = taxon_fixture()
        observation_fixture(taxon_id: taxon.id)
        taxon
      end,
      {"observation_lookalikes", "taxon_id", "taxa"} => fn ->
        taxon = taxon_fixture()
        observation_lookalike_fixture({:taxon, taxon.id})
        taxon
      end,
      {"sections", "taxon_id", "taxa"} => fn ->
        taxon = taxon_fixture()
        section_fixture(taxon_id: taxon.id)
        taxon
      end,
      {"species_sources", "source_id", "sources"} => fn ->
        source = source_fixture()
        species_source_fixture(species_fixture(), source)
        source
      end,
      # A name's source comes with its species' row for that source (the
      # composite key), which the species-data check finds.
      {"names", "source_id", "sources"} => fn ->
        source = source_fixture()
        species_source_fixture(species_fixture(), source, local_names: ["Roble"])
        source
      end,
      {"claims", "source_id", "sources"} => fn ->
        source = source_fixture()
        claim_fixture(source_id: source.id)
        source
      end,
      {"sections", "source_id", "sources"} => fn ->
        # Oak Compendium, whose sections they are, is refused anyway as the
        # site's own: a section moved to another source shows the check.
        source = source_fixture()
        section_fixture() |> Ecto.Changeset.change(source_id: source.id) |> Repo.update!()
        source
      end
    }
  end

  test "every key blocking a delete of a species, taxon or source is checked first" do
    blocking = blocking_keys()
    listed = MapSet.new(Map.keys(referencing_rows()) ++ @handled)

    assert MapSet.new(blocking) == listed,
           "unchecked: #{inspect(MapSet.difference(MapSet.new(blocking), listed))}; " <>
             "gone: #{inspect(MapSet.difference(listed, MapSet.new(blocking)))}"

    for {{_table, _column, parent} = key, build} <- referencing_rows() do
      assert refused?(parent, build.()), "#{inspect(key)} isn't checked before a delete"
    end
  end

  test "a parent with nothing pointing at it can be deleted" do
    refute refused?("species", species_fixture())
    refute refused?("taxa", taxon_fixture())
    refute refused?("sources", source_fixture())
  end

  defp blocking_keys do
    %{rows: tables} =
      Repo.query!(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"
      )

    for [table] <- tables,
        [column, parent, on_delete] <-
          Repo.query!(
            ~s|SELECT "from", "table", on_delete FROM pragma_foreign_key_list(?)|,
            [table]
          ).rows,
        parent in ~w(species taxa sources),
        on_delete in ["RESTRICT", "NO ACTION"],
        do: {table, column, parent}
  end

  defp refused?("species", species), do: not Species.delete_changeset(species).valid?

  defp refused?("taxa", taxon) do
    usage = Taxonomy.taxon_usage(taxon)
    usage.species + usage.children > 0 or usage.material or usage.observations or usage.sections
  end

  defp refused?("sources", source),
    do: match?({:error, _}, Sources.delete_source(editor_scope_fixture(), source))
end
