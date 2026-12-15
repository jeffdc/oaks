defmodule Oaks.Observations.BuildTest do
  @moduledoc """
  The build: what one fetch found, against what is stored, as import
  bodies. It reads only; the bodies are checked by decoding them, and
  their import by `Oaks.Observations.LoadTest`.
  """
  use Oaks.DataCase

  import Oaks.AccountsFixtures, only: [editor_scope_fixture: 0]
  import Oaks.INaturalistFixtures
  import Oaks.MaterialsFixtures
  import Oaks.ObservationsFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures

  alias Oaks.INaturalist.{Page, Parser}
  alias Oaks.Observations
  alias Oaks.Observations.Build

  @terms %{36 => %{label: "Leaves", values: %{38 => "Green Leaves"}}}
  @fetched_at ~U[2026-12-14 12:00:00Z]

  defp page(raws, missing \\ []) do
    observations =
      Enum.map(raws, fn raw ->
        {:ok, observation} = Parser.observation(raw, @terms)
        observation
      end)

    %Page{observations: observations, missing: missing}
  end

  defp build(raws, opts \\ []),
    do: raws |> page() |> Build.build(Keyword.put_new(opts, :fetched_at, @fetched_at))

  defp decoded(build), do: Enum.map(build.bodies, &Jason.decode!(&1.json))

  defp body(build) do
    [body] = decoded(build)
    body
  end

  defp uid, do: System.unique_integer([:positive]) + 50_000_000

  # An observation as iNat gives it, of a taxon none of ours is.
  defp raw(attrs \\ %{}) do
    bare_observation(
      uid(),
      Map.merge(%{"taxon" => taxon("Neuroterus saltatorius", "species")}, attrs)
    )
  end

  defp taxon(name, rank), do: %{"id" => uid(), "name" => name, "rank" => rank}

  defp comment(login, body, at, extra \\ %{}) do
    Map.merge(
      %{"id" => uid(), "body" => body, "created_at" => at, "user" => %{"login" => login}},
      extra
    )
  end

  defp identification(login, taxon, at, extra \\ %{}) do
    Map.merge(
      %{
        "id" => uid(),
        "taxon" => taxon,
        "created_at" => at,
        "user" => %{"login" => login},
        "current" => true
      },
      extra
    )
  end

  defp entry(build, inat_id), do: Enum.find(build.observations, &(&1.inat_id == inat_id))

  describe "a new observation" do
    test "is created with what iNat gives, and Jeff's comments become new material" do
      species = species_fixture()
      raw = observation_raw(900_002)

      raw =
        Map.put(
          raw,
          "taxon",
          Map.put(raw["taxon"], "name", "Quercus " <> species.scientific_name)
        )

      build = build([raw])

      assert %{
               "import_id" => "observations-20261214T120000Z-" <> _random,
               "materials" => [comment, remark],
               "material_links" => [comment_link, remark_link],
               "observations" => [observation]
             } = body(build)

      assert observation == %{
               "inat_id" => 900_002,
               "species_id" => %{"$find" => %{"scientific_name" => species.scientific_name}},
               "observed_on" => "2017-04-29",
               "latitude" => 41.8432359,
               "longitude" => -86.7454476,
               # Obscured: the public point's uncertainty, not the observer's.
               "positional_accuracy" => 27_723,
               "obscured" => true,
               "place_guess" => "Michigan, US",
               "observer_login" => "observer4",
               "observer_name" => "Observer 4",
               "quality_grade" => "research",
               "inat_taxon_id" => 49_005,
               "inat_taxon_name" => "Quercus " <> species.scientific_name,
               "inat_taxon_rank" => "species",
               "jeff_taxon_id" => 49_005,
               "jeff_taxon_name" => "Quercus rubra",
               "jeff_taxon_rank" => "species",
               "description" => "A description by observer4.",
               "photos" => observation["photos"],
               "annotations" => [],
               "fetched_at" => "2026-12-14T12:00:00Z"
             }

      assert [
               %{
                 "inat_id" => 800_002,
                 "url" =>
                   "https://inaturalist-open-data.s3.amazonaws.com/photos/800002/medium.jpeg",
                 "license_code" => "cc0",
                 "attribution" => attribution
               },
               %{"inat_id" => 800_003} | _more
             ] = observation["photos"]

      assert is_binary(attribution)

      # Jeff's current ID, though he made it after writing this.
      assert comment == %{
               "$ref" => "c13996092",
               "external_key" => "c13996092",
               "kind" => "inat_comment",
               "text" => comment["text"],
               "written_on" => "2024-01-09",
               "url" => "https://www.inaturalist.org/observations/900002",
               "inat_observation_id" => 900_002,
               "location" => "Michigan, US",
               "jeff_id_as_written" => "Quercus rubra",
               "community_id_as_written" => "Quercus rubra",
               "authorship" => "jeff",
               "triage_state" => "new"
             }

      assert comment["text"] =~ "I would say for sure not Q velutina"

      assert %{
               "$ref" => "i441868711",
               "kind" => "id_remark",
               "text" => "Seems then very likely that it is indeed Q rubra.",
               "jeff_id_as_written" => "Quercus rubra",
               "written_on" => "2024-01-09"
             } = remark

      refute Map.has_key?(remark, "community_id_as_written")

      for {link, key} <- [{comment_link, "c13996092"}, {remark_link, "i441868711"}] do
        assert link == %{
                 "material_id" => %{"$ref" => key},
                 "role" => "about",
                 "species_id" => %{"$find" => %{"scientific_name" => species.scientific_name}}
               }
      end

      assert %{action: :create, placed_by: :inat, materials: ["c13996092", "i441868711"]} =
               entry(build, 900_002)
    end

    test "keeps the observer's accuracy when iNat didn't obscure it, and iNat's labelled annotations" do
      assert %{"observations" => [observation]} = body(build([observation_raw(900_004)]))

      assert %{
               "positional_accuracy" => 88,
               "obscured" => false,
               "annotations" => [%{"attribute" => "Leaves", "value" => "Green Leaves"}],
               "jeff_taxon_id" => nil
             } = observation

      refute Map.has_key?(observation, "fields")
    end

    test "leaves out an annotation iNat can't label or that was voted down" do
      annotations = [
        %{"controlled_attribute_id" => 36, "controlled_value_id" => 38, "vote_score" => -1},
        %{"controlled_attribute_id" => 99, "controlled_value_id" => 98, "vote_score" => 2}
      ]

      assert %{"observations" => [%{"annotations" => []}]} =
               body(build([raw(%{"annotations" => annotations})]))
    end

    test "has no coordinates, nor their accuracy, when iNat keeps them private" do
      assert %{"observations" => [observation]} = body(build([observation_raw(900_003)]))

      assert %{"latitude" => nil, "longitude" => nil, "positional_accuracy" => nil} =
               observation
    end
  end

  describe "placing a new observation" do
    test "puts it where it was placed, even nowhere" do
      species = species_fixture()
      taxon = taxon_fixture(level: "section")
      matching = raw(%{"taxon" => taxon("Quercus " <> species.scientific_name, "species")})
      other = raw()

      build =
        build([matching, other],
          placements: %{matching["id"] => nil, other["id"] => {:taxon, taxon.id}}
        )

      assert %{"observations" => [unplaced, placed]} = body(build)
      refute Map.has_key?(unplaced, "species_id") or Map.has_key?(unplaced, "taxon_id")
      assert placed["taxon_id"] == %{"$find" => %{"level" => "section", "name" => taxon.name}}

      assert %{placed_by: :none, placement: nil} = entry(build, matching["id"])
      assert %{placed_by: :explicit, placement: {:taxon, _}} = entry(build, other["id"])
    end

    test "refuses a placement that isn't one of ours" do
      observation = raw()

      assert_raise ArgumentError, ~r/isn't one of ours/, fn ->
        build([observation], placements: %{observation["id"] => {:species, -1}})
      end
    end

    test "puts it where its material is linked about, when that is one taxon" do
      species = species_fixture()
      taxon = taxon_fixture()
      observation = raw(%{"taxon" => taxon("Quercus " <> species.scientific_name, "species")})

      for _two <- 1..2 do
        material = material_fixture(inat_observation_id: observation["id"])
        material_link_fixture(material_id: material.id, taxon_id: taxon.id)
      end

      # Mentioning another doesn't count.
      material_link_fixture(
        material_id: material_fixture(inat_observation_id: observation["id"]).id,
        role: "mentions",
        species_id: species.id
      )

      build = build([observation])

      assert %{"observations" => [%{"taxon_id" => %{"$find" => %{"name" => name}}}]} =
               body(build)

      assert name == taxon.name
      assert %{placed_by: :comments, placement: {:taxon, id}} = entry(build, observation["id"])
      assert id == taxon.id
    end

    test "falls back on iNat's taxon when its material is linked about several" do
      species = species_fixture()
      observation = raw(%{"taxon" => taxon("Quercus " <> species.scientific_name, "species")})
      material = material_fixture(inat_observation_id: observation["id"])
      material_link_fixture(material_id: material.id, taxon_id: taxon_fixture().id)
      material_link_fixture(material_id: material.id, species_id: species_fixture().id)

      build = build([observation])

      assert %{"observations" => [%{"species_id" => %{"$find" => %{"scientific_name" => name}}}]} =
               body(build)

      assert name == species.scientific_name
      assert %{placed_by: :inat} = entry(build, observation["id"])
    end

    test "leaves it unplaced when iNat's taxon isn't one of ours" do
      observation = raw()
      build = build([observation])

      assert %{"observations" => [created]} = body(build)
      refute Map.has_key?(created, "species_id") or Map.has_key?(created, "taxon_id")

      assert %{placed_by: :none, inat_taxon_name: "Neuroterus saltatorius"} =
               entry(build, observation["id"])
    end
  end

  describe "a stored observation" do
    test "is refreshed with what iNat gives, keeping its place, mark, traits and tags" do
      species = species_fixture()
      raw = raw(%{"quality_grade" => "needs_id"})

      stored =
        observation_fixture(inat_id: raw["id"], species_id: species.id, quality_grade: "casual")

      observation_tag_fixture(stored, "exemplar")

      jeff = comment("jeffdc", "Lobes deep.", "2025-05-01T10:00:00Z")
      build = build([Map.put(raw, "comments", [jeff])])

      assert %{
               "materials" => [%{"$ref" => key}],
               "material_links" => [link],
               "observations" => [observation]
             } = body(build)

      assert %{"$find" => %{"inat_id" => inat_id}, "quality_grade" => "needs_id"} = observation
      assert inat_id == raw["id"]

      for kept <- ~w(species_id taxon_id set_aside inat_id traits lookalikes tags),
          do: refute(Map.has_key?(observation, kept))

      # Its new material is about where it is placed.
      assert link["species_id"] == %{"$find" => %{"scientific_name" => species.scientific_name}}
      assert %{action: :update, placed_by: nil, materials: [^key]} = entry(build, raw["id"])
    end

    test "set aside, isn't refreshed, but still gets Jeff's new comments" do
      taxon = taxon_fixture()
      raw = raw(%{"comments" => [comment("jeffdc", "Look again.", "2025-05-01T10:00:00Z")]})
      observation_fixture(inat_id: raw["id"], taxon_id: taxon.id, set_aside: true)

      build = build([raw])

      assert %{"materials" => [%{"kind" => "inat_comment"}], "material_links" => [link]} =
               body = body(build)

      refute Map.has_key?(body, "observations")
      assert link["taxon_id"] == %{"$find" => %{"level" => "subgenus", "name" => taxon.name}}
      assert %{action: :set_aside} = entry(build, raw["id"])
    end

    test "set aside with nothing new makes no body" do
      raw = raw()
      observation_fixture(inat_id: raw["id"], set_aside: true)

      assert %Build{bodies: [], observations: [%{action: :set_aside, materials: []}]} =
               build([raw])
    end
  end

  describe "Jeff's material" do
    test "is only what isn't stored, isn't hidden and is his, with a remark" do
      stored = comment("jeffdc", "Stored already.", "2025-01-01T10:00:00Z")
      material_fixture(external_key: "c#{stored["id"]}")
      hidden = comment("jeffdc", "Hidden.", "2025-01-02T10:00:00Z", %{"hidden" => true})
      theirs = comment("observer1", "Not Jeff's.", "2025-01-03T10:00:00Z")
      new = comment("jeffdc", "New.", "2025-01-04T10:00:00Z")
      silent = identification("jeffdc", taxon("Quercus", "genus"), "2025-01-05T10:00:00Z")

      remarked =
        identification("jeffdc", taxon("Quercus", "genus"), "2025-01-06T10:00:00Z", %{
          "body" => "Genus only."
        })

      raw =
        raw(%{
          "comments" => [stored, hidden, theirs, new],
          "identifications" => [silent, remarked]
        })

      build = build([raw])

      assert %{"materials" => materials} = body(build)
      assert Enum.map(materials, & &1["external_key"]) == ["c#{new["id"]}", "i#{remarked["id"]}"]
    end

    test "carries Jeff's current ID on the observation, whenever he wrote it" do
      withdrawn =
        identification("jeffdc", taxon("Quercus alba", "species"), "2025-01-02T10:00:00Z", %{
          "current" => false,
          "body" => "Alba, I think."
        })

      current =
        identification("jeffdc", taxon("Quercus stellata", "species"), "2025-03-01T10:00:00Z")

      other =
        identification("observer1", taxon("Quercus bicolor", "species"), "2025-04-03T10:00:00Z")

      raw =
        raw(%{
          "comments" => [
            comment("jeffdc", "Before any ID.", "2025-01-01T10:00:00Z"),
            comment("jeffdc", "After them.", "2025-05-01T10:00:00Z")
          ],
          "identifications" => [withdrawn, current, other]
        })

      assert %{"materials" => materials} = body(build([raw]))

      assert Enum.map(materials, &{&1["text"], &1["jeff_id_as_written"]}) == [
               {"Before any ID.", "Quercus stellata"},
               {"Alba, I think.", "Quercus stellata"},
               {"After them.", "Quercus stellata"}
             ]

      # Withdrawn, his only ID is no current one.
      raw = raw(%{"comments" => [comment("jeffdc", "No ID.", "2025-01-01T10:00:00Z")]})
      raw = Map.put(raw, "identifications", [withdrawn])

      assert %{"materials" => materials} = body(build([raw]))
      assert Enum.all?(materials, &(not Map.has_key?(&1, "jeff_id_as_written")))
    end

    test "is dated by Jeff's local day, in the configured time zone" do
      # 22:03 the evening before in New York; the identification's offset
      # is converted too.
      evening = comment("jeffdc", "Evening.", "2022-10-13T02:03:04+00:00")

      remark =
        identification("jeffdc", taxon("Quercus", "genus"), "2022-10-12T23:30:00-04:00", %{
          "body" => "Late."
        })

      raw = raw(%{"comments" => [evening], "identifications" => [remark]})

      assert %{"materials" => materials} = body(build([raw]))
      assert Enum.map(materials, & &1["written_on"]) == ["2022-10-12", "2022-10-12"]

      config = Application.fetch_env!(:oaks, Observations)
      on_exit(fn -> Application.put_env(:oaks, Observations, config) end)
      Application.put_env(:oaks, Observations, Keyword.put(config, :time_zone, "Asia/Tokyo"))

      assert %{"materials" => materials} = body(build([raw]))
      assert Enum.map(materials, & &1["written_on"]) == ["2022-10-13", "2022-10-13"]
    end
  end

  describe "the backfill's filters" do
    # Life, Plantae, ..., Fagaceae, Quercus, as iNat sends their ids.
    @oak_ancestry [48_460, 47_126, 211_194, 47_125, 47_124, 71_328, 47_853, 47_851]

    defp of(id, name, rank, ancestry) do
      %{"id" => id, "name" => name, "rank" => rank, "ancestor_ids" => ancestry}
    end

    test "oaks_only keeps oaks and the coarse IDs above them, and leaves out the rest" do
      jeff = fn -> [comment("jeffdc", "On it.", "2025-01-01T10:00:00Z")] end

      oak = raw(%{"taxon" => of(54_779, "Quercus prinoides", "species", @oak_ancestry)})
      genus = raw(%{"taxon" => of(47_851, "Quercus", "genus", Enum.drop(@oak_ancestry, -1))})
      family = raw(%{"taxon" => of(47_853, "Fagaceae", "family", Enum.take(@oak_ancestry, 6))})

      gall =
        raw(%{
          "taxon" =>
            Map.put(
              of(911_347, "Neuroterus umbilicatus", "species", [48_460, 1]),
              "iconic_taxon_name",
              "Insecta"
            ),
          "comments" => jeff.()
        })

      hickory =
        raw(%{
          "taxon" =>
            of(53_799, "Carya ovata", "species", Enum.take(@oak_ancestry, 6) ++ [54_773]),
          "comments" => jeff.()
        })

      unknown = raw(%{"comments" => jeff.()}) |> Map.delete("taxon")

      raws = [oak, genus, family, gall, hickory, unknown]
      build = build(raws, oaks_only: true)

      assert Enum.map(build.observations, & &1.inat_id) ==
               Enum.map([oak, genus, family], & &1["id"])

      assert %{"observations" => kept} = body = body(build)
      assert length(kept) == 3
      refute Map.has_key?(body, "materials")

      assert [
               %{
                 inat_id: gall_id,
                 taxon_name: "Neuroterus umbilicatus",
                 taxon_rank: "species",
                 iconic_taxon_name: "Insecta"
               },
               %{taxon_name: "Carya ovata"},
               %{taxon_name: nil}
             ] = build.left_out

      assert gall_id == gall["id"]

      # Off, as adding by URL builds: everything is kept.
      assert %Build{left_out: [], observations: all} = build(raws)
      assert length(all) == 6
    end

    test "written_after stores only Jeff's words from after that day, his local one" do
      raw =
        raw(%{
          "comments" => [
            comment("jeffdc", "That day, in New York.", "2026-11-19T03:00:00Z"),
            comment("jeffdc", "The day after.", "2026-11-19T06:00:00Z")
          ],
          "identifications" => [
            identification("jeffdc", taxon("Quercus", "genus"), "2026-11-10T10:00:00Z", %{
              "body" => "Before."
            })
          ]
        })

      assert %{"materials" => [%{"text" => "The day after."}]} =
               body(build([raw], written_after: ~D[2026-11-18]))

      assert %{"materials" => [_, _, _]} = body(build([raw]))
    end
  end

  describe "deletes_body/2" do
    test "deletes materials by their keys, or ids without one" do
      keyed = material_fixture(inat_observation_id: 5)
      unkeyed = material_fixture(inat_observation_id: 6, external_key: nil)

      assert %{import_id: "x-deletes", inat_ids: [5, 6], json: json} =
               Build.deletes_body([keyed, unkeyed], "x-deletes")

      assert Jason.decode!(json) == %{
               "import_id" => "x-deletes",
               "material_deletes" => [
                 %{"material_id" => %{"$find" => %{"external_key" => keyed.external_key}}},
                 %{"material_id" => unkeyed.id}
               ]
             }
    end
  end

  describe "what iNat didn't return" do
    test "is reported and left alone" do
      stored = observation_fixture()
      build = [] |> page([stored.inat_id, 12]) |> Build.build()

      assert %Build{bodies: [], observations: [], missing: missing} = build
      assert missing == [stored.inat_id, 12]
    end
  end

  describe "the bodies" do
    test "split under max_bytes, each observation whole, refs within their body" do
      raws =
        for n <- 1..12 do
          raw(%{
            "description" => String.duplicate("x", 300),
            "comments" => [comment("jeffdc", "Comment #{n}.", "2025-01-01T10:00:00Z")]
          })
        end

      species = species_fixture()
      placements = Map.new(raws, &{&1["id"], {:species, species.id}})

      build = build(raws, max_bytes: 3_000, placements: placements, import_id: "obs-test")

      assert length(build.bodies) > 1

      assert Enum.map(build.bodies, & &1.import_id) ==
               Enum.map(1..length(build.bodies), &"obs-test-#{&1}")

      assert Enum.flat_map(build.bodies, & &1.inat_ids) == Enum.map(raws, & &1["id"])

      for body <- build.bodies do
        assert byte_size(body.json) <= 3_000
        decoded = Jason.decode!(body.json)
        assert decoded["import_id"] == body.import_id

        refs = MapSet.new(decoded["materials"], & &1["$ref"])
        assert Enum.all?(decoded["material_links"], &(&1["material_id"]["$ref"] in refs))

        assert Enum.map(decoded["observations"], & &1["inat_id"]) == body.inat_ids
        assert Enum.map(decoded["materials"], & &1["inat_observation_id"]) == body.inat_ids
      end
    end
  end

  describe "match_inat_taxon/1" do
    test "matches a species by its name or a synonym, and a hybrid by its formula" do
      species = species_fixture()
      synonymised = species_fixture()

      {:ok, _names} =
        Oaks.Species.replace_synonyms(editor_scope_fixture(), synonymised, [
          "oldname#{species.id} L."
        ])

      hybrid = hybrid_fixture()
      "×" <> epithet = hybrid.scientific_name

      assert Observations.match_inat_taxon(%{
               name: "Quercus " <> species.scientific_name,
               rank: "species"
             }) == {:species, species.id}

      assert Observations.match_inat_taxon(%{
               name: "Quercus oldname#{species.id}",
               rank: "species"
             }) == {:species, synonymised.id}

      assert Observations.match_inat_taxon(%{name: "Quercus × " <> epithet, rank: "hybrid"}) ==
               {:species, hybrid.id}
    end

    test "matches a higher taxon by its rank and name, and the genus" do
      %{section: section, subsection: subsection} = taxon_tree_fixture()

      assert Observations.match_inat_taxon(%{name: section.name, rank: "section"}) ==
               {:taxon, section.id}

      assert Observations.match_inat_taxon(%{name: subsection.name, rank: "subsection"}) ==
               {:taxon, subsection.id}

      assert Observations.match_inat_taxon(%{name: section.name, rank: "subsection"}) == nil

      genus = Oaks.Taxonomy.get_genus()

      assert Observations.match_inat_taxon(%{name: genus.name, rank: "genus"}) ==
               {:taxon, genus.id}
    end

    test "matches nothing outside our oaks" do
      assert Observations.match_inat_taxon(%{name: "Neuroterus saltatorius", rank: "species"}) ==
               nil

      assert Observations.match_inat_taxon(%{name: "Cynipini", rank: "tribe"}) == nil
      assert Observations.match_inat_taxon(%{name: nil, rank: nil}) == nil
    end
  end
end
