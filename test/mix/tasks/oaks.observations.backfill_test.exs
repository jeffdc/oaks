defmodule Mix.Tasks.Oaks.Observations.BackfillTest do
  @moduledoc """
  The backfill task against iNat's stub: it writes the bodies and the
  report, dry-runs them, and writes nothing to the database.
  """
  use Oaks.DataCase

  import Oaks.INaturalistFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SpeciesFixtures

  alias Mix.Tasks.Oaks.Observations.Backfill
  alias Oaks.Materials
  alias Oaks.Observations

  @moduletag :capture_log
  @moduletag :tmp_dir

  setup do
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(Mix.Shell.IO) end)

    stub_api(fn
      "/v1/observations", %{"id" => ids} ->
        ids
        |> String.split(",")
        |> Enum.map(&String.to_integer/1)
        |> Enum.map(&observation_raw/1)
        |> Enum.reject(&is_nil/1)
        |> results_json()

      "/v1/controlled_terms", _params ->
        controlled_terms_json()
    end)

    :ok
  end

  test "writes the bodies and their report, and changes nothing", %{tmp_dir: dir} do
    species = species_fixture()

    # Jeff's material: a comment already stored, about a species, and
    # observations iNat has and hasn't.
    stored = material_fixture(external_key: "c13996092", inat_observation_id: 900_002)
    material_link_fixture(material_id: stored.id, species_id: species.id)
    material_fixture(inat_observation_id: 900_003)
    material_fixture(inat_observation_id: 123_456_789)

    observations = Observations.count()
    materials = Materials.count()

    Backfill.run(["--out", dir, "--import-id", "backfill-test"])

    assert Observations.count() == observations
    assert Materials.count() == materials

    assert File.exists?(Path.join(dir, "report.txt"))
    json = File.read!(Path.join(dir, "backfill-test-1.json"))

    assert %{"import_id" => "backfill-test-1", "observations" => created, "materials" => new} =
             Jason.decode!(json)

    created = Map.new(created, &{&1["inat_id"], &1})

    assert created[900_002]["species_id"] == %{
             "$find" => %{"scientific_name" => species.scientific_name}
           }

    refute Map.has_key?(created[900_003], "species_id")
    refute "c13996092" in Enum.map(new, & &1["external_key"])

    report = File.read!(Path.join(dir, "report.txt"))
    assert_received {:mix_shell, :info, [^report]}

    assert report =~
             "Missing from iNat (deleted, or kept from the public), left alone: 1\n  123456789\n"

    assert report =~ "placed by their material's about links: 1\n"
    assert report =~ "unplaced, for Jeff to place: 1\n"
    assert report =~ "  900003  Neuroterus umbilicatus\n"
    assert report =~ "New materials: 4 (2 comments, 2 identification remarks)"

    sha256 = :crypto.hash(:sha256, json) |> Base.encode16(case: :lower)

    assert report =~
             "backfill-test-1.json: #{byte_size(json)} bytes, 2 observations, sha256 #{sha256}\n"

    assert report =~ "dry run: material_links 1 create, 0 unchanged, 0 update; materials 4 create"
    assert report =~ "observations 2 create"
  end

  test "splits the bodies under --max-bytes", %{tmp_dir: dir} do
    material_fixture(inat_observation_id: 900_001)
    material_fixture(inat_observation_id: 900_004)

    Backfill.run(["--out", dir, "--import-id", "split", "--max-bytes", "2500"])

    assert ["split-1.json", "split-2.json"] =
             dir |> File.ls!() |> Enum.filter(&String.ends_with?(&1, ".json")) |> Enum.sort()

    for file <- ["split-1.json", "split-2.json"] do
      assert byte_size(File.read!(Path.join(dir, file))) <= 2500
    end
  end

  test "requires --out" do
    assert_raise Mix.Error, ~r/--out DIR/, fn -> Backfill.run([]) end
  end
end
