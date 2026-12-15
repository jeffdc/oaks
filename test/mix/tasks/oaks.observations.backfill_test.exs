defmodule Mix.Tasks.Oaks.Observations.BackfillTest do
  @moduledoc """
  The backfill task against iNat's stub: it writes the bodies and the
  report, dry-runs them, and writes nothing to the database.
  """
  use Oaks.DataCase

  import Oaks.INaturalistFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SpeciesFixtures
  import Oaks.VocabularyFixtures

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

  test "writes the bodies, the deletes and their report, and changes nothing", %{tmp_dir: dir} do
    species = species_fixture()

    # Jeff's material: a comment already stored, about a species, the
    # latest of his iNat words; comments older than it on an oak; a gall
    # with material to delete; and an observation iNat hasn't.
    stored =
      material_fixture(
        external_key: "c13996092",
        inat_observation_id: 900_002,
        written_on: ~D[2023-01-01]
      )

    material_link_fixture(material_id: stored.id, species_id: species.id)
    material_fixture(inat_observation_id: 900_001)

    placed = material_fixture(inat_observation_id: 900_003, text: "Gall\non  an oak.")

    material_link_fixture(
      material_id: placed.id,
      species_id: species.id,
      part_id: part_fixture().id
    )

    aside =
      material_fixture(
        kind: "id_remark",
        inat_observation_id: 900_003,
        set_aside: true,
        set_aside_by: "jeff",
        triage_state: "new"
      )

    material_fixture(inat_observation_id: 123_456_789)

    observations = Observations.count()
    materials = Materials.count()

    Backfill.run(["--out", dir, "--import-id", "backfill-test"])

    assert Observations.count() == observations
    assert Materials.count() == materials

    json = File.read!(Path.join(dir, "backfill-test-1.json"))

    assert %{"import_id" => "backfill-test-1", "observations" => created, "materials" => new} =
             Jason.decode!(json)

    created = Map.new(created, &{&1["inat_id"], &1})
    assert Map.keys(created) |> Enum.sort() == [900_001, 900_002]

    assert created[900_002]["species_id"] == %{
             "$find" => %{"scientific_name" => species.scientific_name}
           }

    # The stored comment once, and 900001's from 2022 not at all.
    assert Enum.map(new, & &1["external_key"]) == ["i441868711"]

    deletes = File.read!(Path.join(dir, "backfill-test-deletes.json"))

    assert Jason.decode!(deletes) == %{
             "import_id" => "backfill-test-deletes",
             "material_deletes" => [
               %{"material_id" => %{"$find" => %{"external_key" => placed.external_key}}},
               %{"material_id" => %{"$find" => %{"external_key" => aside.external_key}}}
             ]
           }

    assert File.read!(Path.join(dir, "deletes.txt")) ==
             "900003\tNeuroterus umbilicatus (species)\t#{placed.external_key}\tinat_comment" <>
               "\ttriaged\t-\tGall on an oak.\n" <>
               "900003\tNeuroterus umbilicatus (species)\t#{aside.external_key}\tid_remark" <>
               "\tnew\tset aside\t#{aside.text}\n"

    report = File.read!(Path.join(dir, "report.txt"))
    assert_received {:mix_shell, :info, [^report]}

    assert report =~ "Fetched from iNat: 3\nLeft out, of no oak: 1\n  Insecta: 1\n"

    assert report =~
             "Missing from iNat (deleted, or kept from the public), left alone: 1\n  123456789\n"

    assert report =~ "Observations to create: 2\n"
    assert report =~ "placed by their material's about links: 1\n"

    assert report =~
             "New materials: 1 (0 comments, 1 identification remarks), written after 2023-01-01\n"

    assert report =~
             "Materials to delete, on the observations left out: 2 " <>
               "(1 triaged, 1 set aside, 1 placed at a trait or part)\n"

    sha256 = :crypto.hash(:sha256, json) |> Base.encode16(case: :lower)

    assert report =~
             "backfill-test-1.json: #{byte_size(json)} bytes, 2 observations, sha256 #{sha256}\n"

    assert report =~ "materials 1 create"
    assert report =~ "observations 2 create"
    assert report =~ "backfill-test-deletes.json: #{byte_size(deletes)} bytes"
    assert report =~ "dry run: material_deletes 2 delete\n"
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
