defmodule Oaks.Observations.LoadTest do
  @moduledoc """
  Loads from iNat, end to end against its stub: fetched once, built, and
  applied through the import. Also the worker that runs one, and adding
  one observation as pasting its URL does.
  """
  use Oaks.DataCase
  use Oban.Testing, repo: Oaks.Repo, engine: Oban.Engines.Lite

  import Oaks.AccountsFixtures, only: [editor_scope_fixture: 0]
  import Oaks.INaturalistFixtures
  import Oaks.ObservationsFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures

  alias Oaks.INaturalist
  alias Oaks.Materials
  alias Oaks.Observations
  alias Oaks.Observations.LoadWorker

  @moduletag :capture_log

  # Serves the fixtures' observations, with `changes` merged into each by
  # its number, as iNat's batch endpoint does: the numbers it doesn't hold
  # are left out.
  defp serve(changes \\ %{}) do
    stub_api(fn
      "/v1/observations", %{"id" => ids} ->
        ids
        |> String.split(",")
        |> Enum.map(&String.to_integer/1)
        |> Enum.map(&{observation_raw(&1), Map.get(changes, &1, %{})})
        |> Enum.reject(&match?({nil, _changes}, &1))
        |> Enum.map(fn {raw, changes} -> Map.merge(raw, changes) end)
        |> results_json()

      "/v1/controlled_terms", _params ->
        controlled_terms_json()
    end)
  end

  defp batch_requests, do: Enum.filter(inat_requests(), &match?({"/v1/observations", _}, &1))

  defp of_taxon(name, rank), do: %{"taxon" => %{"id" => 1, "name" => name, "rank" => rank}}

  describe "load/2" do
    test "fetches once, and stores the observations, Jeff's comments and their links" do
      species = species_fixture()
      materials = Materials.count()

      serve(%{900_002 => of_taxon("Quercus " <> species.scientific_name, "species")})

      assert {:ok, summary} = Observations.load([900_002, 900_003, 123])

      assert [_one] = batch_requests()

      assert %{
               created: [900_002, 900_003],
               updated: [],
               set_aside: [],
               unplaced: [900_003],
               materials: 5,
               missing: [123]
             } = summary

      assert Materials.count() == materials + 5

      placed = Observations.get_by_inat_id(900_002)
      assert summary.observations[900_002] == placed.id
      assert placed.species_id == species.id
      assert placed.positional_accuracy == 27_723
      assert placed.jeff_taxon_name == "Quercus rubra"
      assert %DateTime{} = placed.fetched_at

      assert %{"c13996092" => comment, "i441868711" => remark} =
               Materials.get_by_external_keys(["c13996092", "i441868711"])

      assert %{kind: "inat_comment", triage_state: "new", authorship: "jeff"} = comment
      assert [%{role: "about", species_id: species_id}] = comment.links
      assert species_id == species.id
      assert %{kind: "id_remark", jeff_id_as_written: "Quercus rubra"} = remark

      # A gall, not one of our taxa: stored unplaced, its comments unlinked.
      unplaced = Observations.get_by_inat_id(900_003)

      assert %{species_id: nil, taxon_id: nil, inat_taxon_name: "Neuroterus umbilicatus"} =
               unplaced

      assert %{"c7663892" => %{links: []}} = Materials.get_by_external_keys(["c7663892"])
    end

    test "loaded again, refreshes what iNat gives and stores nothing twice" do
      serve()
      {:ok, _summary} = Observations.load([900_003])
      materials = Materials.count()

      observation = Observations.get_by_inat_id(900_003)
      taxon = taxon_fixture()

      {:ok, _placed} =
        Observations.place(editor_scope_fixture(), observation.id, {:taxon, taxon.id})

      serve(%{900_003 => %{"quality_grade" => "casual"}})

      assert {:ok, %{created: [], updated: [900_003], materials: 0}} =
               Observations.load([900_003])

      assert Materials.count() == materials
      assert %{quality_grade: "casual", taxon_id: taxon_id} = Observations.get_by_inat_id(900_003)
      assert taxon_id == taxon.id
    end

    test "a set-aside observation keeps its data and gets Jeff's new comments" do
      stored = observation_fixture(inat_id: 900_001, set_aside: true, quality_grade: "casual")
      serve()

      assert {:ok, %{set_aside: [900_001], materials: 2}} = Observations.load([900_001])
      assert %{quality_grade: "casual", fetched_at: nil} = Observations.get_observation(stored.id)
      assert map_size(Materials.get_by_external_keys(["c10573346", "i305336506"])) == 2
    end

    test "is the fetch's error when iNat fails, storing nothing" do
      stub_api(fn _path, _params -> 500 end)
      count = Observations.count()

      assert {:error, {:fetch, {:http_error, 500}}} = Observations.load([900_002])
      assert Observations.count() == count
    end

    test "stops at a body the import refuses, keeping the ones before it" do
      serve()
      assert {:ok, _summary} = Observations.load([900_004], import_id: "clash")
      count = Observations.count()

      # The same name for other bodies: the import refuses it.
      assert {:error, {:import, "clash-1", :import_id_conflict}} =
               Observations.load([900_001], import_id: "clash")

      assert Observations.count() == count
    end
  end

  defp fetched(inat_id) do
    {:ok, observation} =
      INaturalist.parse_observation_response(results_json([observation_raw(inat_id)]))

    observation
  end

  describe "add_from_inat/3" do
    test "adds one observation at Jeff's taxon, and returns its id" do
      taxon = taxon_fixture()
      serve()

      assert {:ok, id} =
               Observations.add_from_inat(editor_scope_fixture(), 900_004, {:taxon, taxon.id})

      assert %{inat_id: 900_004, taxon_id: taxon_id} = Observations.get_observation(id)
      assert taxon_id == taxon.id
    end

    test "stores the observation already fetched, without asking iNat again" do
      serve()
      observation = fetched(900_004)
      inat_requests()

      assert {:ok, id} = Observations.add_from_inat(editor_scope_fixture(), observation, nil)
      assert inat_requests() == []

      assert %{inat_id: 900_004, species_id: nil, taxon_id: nil} =
               Observations.get_observation(id)
    end

    test "returns the stored one's id, refreshed, keeping its place" do
      species = species_fixture()
      stored = observation_fixture(inat_id: 900_004, species_id: species.id)
      serve()

      assert {:ok, id} =
               Observations.add_from_inat(editor_scope_fixture(), 900_004, {:taxon, genus_id()})

      assert id == stored.id
      assert %{species_id: species_id, fetched_at: %DateTime{}} = Observations.get_observation(id)
      assert species_id == species.id
    end

    test "is not found when iNat hasn't it, and refuses a taxon that isn't ours" do
      serve()
      count = Observations.count()

      assert {:error, :not_found} = Observations.add_from_inat(editor_scope_fixture(), 123)

      assert {:error, :unknown_placement} =
               Observations.add_from_inat(editor_scope_fixture(), 900_004, {:species, -1})

      assert Observations.count() == count
    end

    test "refuses without an editor's scope, asking iNat nothing" do
      serve()
      assert {:error, :unauthorized} = Observations.add_from_inat(nil, 900_004)
      assert inat_requests() == []
    end
  end

  describe "placement_choices/1" do
    test "are iNat's taxon and Jeff's current ID, matched to ours" do
      species = species_fixture()
      %{section: section} = taxon_tree_fixture()

      observation =
        fetched(900_001)
        |> Map.put(:taxon_name, "Quercus " <> species.scientific_name)
        |> Map.put(:taxon_rank, "species")

      jeff = Enum.find(observation.identifications, &(&1.user_login == "jeffdc"))
      jeff = %{jeff | taxon_name: section.name, taxon_rank: "section"}
      observation = %{observation | identifications: [jeff]}

      assert Observations.placement_choices(observation) == %{
               inat: {:species, species.id},
               jeff: {:taxon, section.id}
             }

      assert %{jeff: nil} = Observations.placement_choices(%{observation | identifications: []})
    end
  end

  describe "LoadWorker" do
    test "loads the observations it is given" do
      serve()

      assert {:ok, _job} = Observations.enqueue_load([900_004])
      assert_enqueued(worker: LoadWorker, args: %{inat_ids: [900_004]})

      assert :ok = perform_job(LoadWorker, %{inat_ids: [900_004]})
      assert %{inat_id: 900_004} = Observations.get_by_inat_id(900_004)
    end

    test "tries a failed fetch again" do
      stub_api(fn _path, _params -> 500 end)
      assert {:error, {:fetch, _reason}} = perform_job(LoadWorker, %{inat_ids: [900_004]})
    end
  end
end
