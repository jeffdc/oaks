defmodule Oaks.INaturalist.ParserTest do
  use ExUnit.Case, async: true

  import Oaks.INaturalistFixtures

  alias Oaks.INaturalist.{
    Annotation,
    Comment,
    Identification,
    Observation,
    ObservationField,
    Parser,
    Photo
  }

  defp terms do
    {:ok, terms} = Parser.annotation_terms(controlled_terms_json())
    terms
  end

  defp parse(raw, terms \\ nil) do
    {:ok, observation} = Parser.observation(raw, terms)
    observation
  end

  describe "observation/2" do
    test "reads a taxon's ancestry from either of iNat's forms, ending with itself" do
      ancestry = fn taxon ->
        parse(bare_observation(1, %{"taxon" => Map.put(taxon, "id", 3)})).taxon_ancestor_ids
      end

      assert ancestry.(%{"ancestor_ids" => [1, 2, 3]}) == [1, 2, 3]
      assert ancestry.(%{"ancestor_ids" => [1, 2]}) == [1, 2, 3]
      assert ancestry.(%{"ancestry" => "1/2"}) == [1, 2, 3]
      assert ancestry.(%{}) == [3]
      assert parse(bare_observation(1)).taxon_ancestor_ids == []
    end

    test "reads where, when, who and of what" do
      observation = parse(observation_raw(900_001))

      assert %Observation{
               id: 900_001,
               url: "https://www.inaturalist.org/observations/900001",
               observed_on: ~D[2012-10-01],
               created_at: ~U[2012-10-01 23:06:39Z],
               updated_at: ~U[2022-10-13 02:03:04Z],
               latitude: 37.5625333,
               longitude: -77.5664,
               positional_accuracy: 912,
               public_positional_accuracy: 912,
               obscured: false,
               geoprivacy: nil,
               taxon_geoprivacy: "open",
               place_guess: "Richmond, VA, US",
               observer_id: 500_001,
               observer_login: "observer1",
               observer_name: "Observer 1",
               quality_grade: "needs_id",
               taxon_id: 861_036,
               taxon_name: "Lobatae",
               taxon_rank: "section",
               iconic_taxon_name: "Plantae",
               community_taxon_id: 861_036,
               description: nil
             } = observation

      assert [48_460, 47_126 | _] = observation.taxon_ancestor_ids
      assert Enum.take(observation.taxon_ancestor_ids, -2) == [47_851, 861_036]

      assert is_binary(observation.uuid)
    end

    test "reads an obscured observation's public point and both accuracies" do
      observation = parse(observation_raw(900_002))

      assert observation.obscured
      assert observation.geoprivacy == "obscured"
      assert {observation.latitude, observation.longitude} == {41.8432359, -86.7454476}
      assert observation.positional_accuracy == 258
      assert observation.public_positional_accuracy == 27_723
      assert observation.description == "A description by observer4."
      assert observation.quality_grade == "research"
    end

    test "has no point for a private observation" do
      observation = parse(observation_raw(900_003))

      assert observation.geoprivacy == "private"
      assert observation.obscured

      assert {observation.latitude, observation.longitude, observation.place_guess} ==
               {nil, nil, nil}
    end

    test "reads photos at each size, with their licenses and attribution" do
      assert [%Photo{} = photo] = parse(observation_raw(900_001)).photos
      base = "https://inaturalist-open-data.s3.amazonaws.com/photos/800001"

      assert photo.id == 800_001
      assert photo.square_url == "#{base}/square.jpg"
      assert photo.small_url == "#{base}/small.jpg"
      assert photo.thumbnail_url == "#{base}/medium.jpg"
      assert photo.large_url == "#{base}/large.jpg"
      assert photo.original_url == "#{base}/original.jpg"
      assert photo.license_code == "cc-by-nc-sa"
      assert photo.mapped_license == "CC-BY-NC-SA"
      assert photo.attribution == "(c) Observer 1, some rights reserved (CC BY-NC-SA)"
      refute photo.needs_permission?

      reserved = hd(parse(observation_raw(900_003)).photos)
      assert reserved.license_code == nil
      assert reserved.mapped_license == "All Rights Reserved"
      assert reserved.needs_permission?
      assert reserved.thumbnail_url == "https://static.inaturalist.org/photos/800005/medium.jpeg"
    end

    test "reads every comment, by anyone, with who made it and when" do
      comments = parse(observation_raw(900_001)).comments

      assert [%Comment{}, %Comment{}, %Comment{} = jeffs] = comments
      assert Enum.map(comments, & &1.user_login) == ["observer2", "observer1", "jeffdc"]

      assert %Comment{
               id: 10_573_346,
               user_id: 3_081_415,
               user_login: "jeffdc",
               created_at: ~U[2022-10-13 02:03:04Z],
               hidden: false
             } = jeffs

      assert jeffs.body =~ "impossible to ID"
      assert is_binary(jeffs.uuid)
    end

    test "reads every identification, current or not, with its taxon and category" do
      identifications = parse(observation_raw(900_003)).identifications

      assert length(identifications) == 7

      assert %Identification{
               user_login: "jeffdc",
               taxon_id: 911_347,
               taxon_name: "Neuroterus umbilicatus",
               taxon_rank: "species",
               category: "improving",
               current: true,
               hidden: false
             } = current = Enum.find(identifications, &(&1.id == 201_524_729))

      assert current.body =~ "Fits the description"
      assert %DateTime{} = current.created_at

      withdrawn = Enum.find(identifications, &(&1.id == 201_411_900))
      assert withdrawn.user_login == "jeffdc"
      refute withdrawn.current
      assert withdrawn.taxon_name == "Cynipini"
      assert withdrawn.body == nil, "a blank remark is no remark"
    end

    test "reads observation fields, naming a taxon field's taxon" do
      assert [
               %ObservationField{
                 name: "Host Plant ID",
                 datatype: "taxon",
                 value: "128686",
                 taxon_name: "Quercus montana"
               },
               %ObservationField{
                 name: "Gallformers Code",
                 datatype: "text",
                 value: "q-alba-hairy-donut",
                 taxon_name: nil
               }
             ] = parse(observation_raw(900_003)).fields
    end

    test "labels annotations from the controlled terms" do
      assert [
               %Annotation{
                 attribute_id: 36,
                 attribute: "Leaves",
                 value_id: 38,
                 value: "Green Leaves",
                 vote_score: 0
               }
             ] = parse(observation_raw(900_004), terms()).annotations
    end

    test "leaves an annotation unlabelled when the terms don't name it, or there are none" do
      raw =
        bare_observation(1, %{
          "annotations" => [
            %{"controlled_attribute_id" => 36, "controlled_value_id" => 999},
            %{"controlled_attribute_id" => 998, "controlled_value_id" => 38}
          ]
        })

      assert [
               %Annotation{attribute: "Leaves", value: nil},
               %Annotation{attribute: nil, value: nil, vote_score: nil}
             ] = parse(raw, terms()).annotations

      assert [%Annotation{attribute: nil, value: nil} | _] = parse(raw).annotations
    end

    test "reads an observation with nothing but its ID" do
      observation = parse(%{"id" => 7})

      assert %Observation{id: 7, url: "https://www.inaturalist.org/observations/7"} = observation

      assert Map.take(observation, [:photos, :annotations, :fields, :comments, :identifications]) ==
               %{photos: [], annotations: [], fields: [], comments: [], identifications: []}

      assert [nil] ==
               observation
               |> Map.take([:latitude, :observed_on, :created_at, :observer_login, :taxon_id])
               |> Map.values()
               |> Enum.uniq()
    end

    test "takes what it can from malformed fields" do
      raw = %{
        "id" => 7,
        "location" => "north,west",
        "observed_on" => "someday",
        "created_at" => "2026-13-45T00:00:00Z",
        "positional_accuracy" => "12",
        "public_positional_accuracy" => 12.6,
        "obscured" => "yes",
        "user" => "observer1",
        "taxon" => [],
        "description" => "   ",
        "photos" => [%{"url" => "x"}, "photo", %{"id" => 5}],
        "annotations" => %{"controlled_attribute_id" => 1},
        "ofvs" => [%{"value" => "no name"}, %{"name" => "Count", "value" => 3}],
        "comments" => [%{"body" => "no id"}, %{"id" => 9, "user" => nil, "hidden" => "no"}],
        "identifications" => [%{"id" => 10, "taxon_id" => 47_851, "current" => "yes"}]
      }

      observation = parse(raw)

      assert {observation.latitude, observation.longitude} == {nil, nil}
      assert observation.observed_on == nil
      assert observation.created_at == nil
      assert observation.positional_accuracy == nil
      assert observation.public_positional_accuracy == 13
      assert observation.obscured == nil
      assert observation.observer_login == nil
      assert observation.taxon_id == nil
      assert observation.description == nil

      assert [%Photo{id: 5, thumbnail_url: nil, mapped_license: "All Rights Reserved"}] =
               observation.photos

      assert observation.annotations == []
      assert [%ObservationField{name: "Count", value: "3"}] = observation.fields
      assert [%Comment{id: 9, user_login: nil, hidden: false}] = observation.comments

      assert [%Identification{id: 10, taxon_id: 47_851, taxon_name: nil, current: false}] =
               observation.identifications
    end

    test "refuses coordinates off the globe" do
      assert %Observation{latitude: nil, longitude: nil} =
               parse(%{"id" => 7, "location" => "91.0,10.0"})
    end

    test "refuses an observation without an ID" do
      for raw <- [%{}, %{"id" => "1"}, %{"id" => 0}, nil, []] do
        assert Parser.observation(raw, nil) == {:error, :invalid_response}, inspect(raw)
      end
    end
  end

  describe "annotation_terms/1" do
    test "labels each attribute and its values by ID" do
      terms = terms()

      assert terms[36] == %{
               label: "Leaves",
               values: %{
                 37 => "Breaking Leaf Buds",
                 38 => "Green Leaves",
                 39 => "Colored Leaves",
                 40 => "No Live Leaves"
               }
             }

      assert terms[12].values[14] == "Fruits or Seeds"
    end

    test "skips a term without an ID or label, and refuses anything else" do
      json = %{"results" => [%{"id" => 1}, %{"label" => "x"}, %{"id" => 2, "label" => "Sex"}]}
      assert Parser.annotation_terms(json) == {:ok, %{2 => %{label: "Sex", values: %{}}}}
      assert Parser.annotation_terms(%{}) == {:error, :invalid_response}
    end
  end
end
