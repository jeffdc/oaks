defmodule Oaks.ObservationsTest do
  use Oaks.DataCase

  import Oaks.AccountsFixtures, only: [editor_scope_fixture: 0]

  import Oaks.ObservationsFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Observations
  alias Oaks.Observations.{Annotation, Lookalike, Observation, Photo, Tag, Trait}
  alias Oaks.Repo
  alias Oaks.Species
  alias Oaks.Taxonomy
  alias Oaks.Vocabulary

  describe "observations" do
    test "keep what iNat gives, photos and annotations included" do
      fetched_at = ~U[2026-12-01 10:00:00Z]

      observation =
        observation_fixture(
          observed_on: ~D[2025-06-14],
          latitude: 39.1,
          longitude: -86.5,
          positional_accuracy: 12,
          obscured: true,
          place_guess: "  Monroe Lake, IN  ",
          observer_login: "jeffdc",
          observer_name: "Jeff",
          quality_grade: "needs_id",
          inat_taxon_id: 54_779,
          inat_taxon_name: "Quercus prinoides",
          inat_taxon_rank: "species",
          jeff_taxon_id: 47_851,
          jeff_taxon_name: "Quercus",
          jeff_taxon_rank: "genus",
          description: "A dwarf chinquapin oak.",
          photos: [
            %{
              inat_id: 101,
              url: "https://inaturalist-open-data.s3.amazonaws.com/photos/101/medium.jpg",
              license_code: "cc-by-nc",
              attribution: "(c) Jeff, some rights reserved (CC BY-NC)"
            },
            %{inat_id: 102, url: "https://static.inaturalist.org/photos/102/medium.jpg"}
          ],
          annotations: [%{attribute: "Leaves", value: "Green Leaves"}],
          fetched_at: fetched_at
        )

      stored = Observations.get_observation(observation.id)
      assert stored.observed_on == ~D[2025-06-14]
      assert {stored.latitude, stored.longitude} == {39.1, -86.5}
      assert stored.obscured
      assert stored.place_guess == "Monroe Lake, IN"
      assert stored.fetched_at == fetched_at
      assert {stored.inat_taxon_rank, stored.jeff_taxon_rank} == {"species", "genus"}
      refute stored.set_aside

      assert [%Photo{inat_id: 101, license_code: "cc-by-nc"}, %Photo{license_code: nil}] =
               stored.photos

      assert [%Annotation{attribute: "Leaves", value: "Green Leaves"}] = stored.annotations
    end

    test "need only their iNat number, which is unique" do
      assert {:ok, bare} = Observations.create_observation(%{inat_id: unique()})
      assert %{photos: [], annotations: [], species_id: nil, set_aside: false} = bare

      assert {:error, changeset} = Observations.create_observation(%{inat_id: bare.inat_id})
      assert %{inat_id: ["is already stored"]} = errors_on(changeset)

      assert {:error, changeset} = Observations.create_observation(%{inat_id: 0})
      assert %{inat_id: [_]} = errors_on(changeset)
      assert {:error, changeset} = Observations.create_observation(%{})
      assert %{inat_id: ["can't be blank"]} = errors_on(changeset)
    end

    test "check the quality grade, the coordinates and the accuracy" do
      assert {:error, changeset} =
               Observations.create_observation(%{
                 inat_id: unique(),
                 quality_grade: "great",
                 latitude: 91.0,
                 positional_accuracy: -1
               })

      assert %{
               quality_grade: [_],
               latitude: [_],
               longitude: ["is required with a latitude"],
               positional_accuracy: [_]
             } = errors_on(changeset)

      assert {:error, changeset} =
               Observations.create_observation(%{inat_id: unique(), longitude: -181.0})

      assert %{latitude: ["is required with a longitude"], longitude: [_]} = errors_on(changeset)
    end

    test "check each photo and annotation" do
      assert {:error, changeset} =
               Observations.create_observation(%{
                 inat_id: unique(),
                 photos: [%{inat_id: 1, url: "not a url"}, %{url: "https://example.org/p.jpg"}],
                 annotations: [%{attribute: "Leaves"}]
               })

      assert %{
               photos: [%{url: [_]}, %{inat_id: ["can't be blank"]}],
               annotations: [%{value: ["can't be blank"]}]
             } = errors_on(changeset)
    end

    test "are of a species or a taxon, never both" do
      assert {:error, changeset} =
               Observations.create_observation(%{
                 inat_id: unique(),
                 species_id: species_fixture().id,
                 taxon_id: taxon_fixture().id
               })

      assert %{species_id: ["can't be set with a taxon"]} = errors_on(changeset)
    end
  end

  describe "the tables" do
    test "hold an observation to one taxon and both coordinates or neither" do
      raw = %Observation{inat_id: unique(), photos: [], annotations: []}

      assert_raise Ecto.ConstraintError, ~r/observations_taxon/, fn ->
        Repo.insert!(%{raw | species_id: species_fixture().id, taxon_id: taxon_fixture().id})
      end

      assert_raise Ecto.ConstraintError, ~r/observations_coordinates/, fn ->
        Repo.insert!(%{raw | latitude: 39.1})
      end

      assert_raise Ecto.ConstraintError, ~r/observations_quality_grade/, fn ->
        Repo.insert!(%{raw | quality_grade: "great"})
      end
    end

    test "hold a trait to one character or part, and a look-alike to one taxon" do
      observation = observation_fixture()
      character = character_fixture()

      assert_raise Ecto.ConstraintError, ~r/observation_traits_trait/, fn ->
        Repo.insert!(%Trait{observation_id: observation.id})
      end

      assert_raise Ecto.ConstraintError, ~r/observation_traits_trait/, fn ->
        Repo.insert!(%Trait{
          observation_id: observation.id,
          character_id: character.id,
          part_id: character.part_id
        })
      end

      assert_raise Ecto.ConstraintError, ~r/observation_lookalikes_subject/, fn ->
        Repo.insert!(%Lookalike{observation_id: observation.id})
      end
    end

    test "hold a tag to at most one character or part, and to a real one" do
      observation = observation_fixture()
      character = character_fixture()

      assert_raise Ecto.ConstraintError, ~r/observation_tags_scope/, fn ->
        Repo.insert!(%Tag{
          observation_id: observation.id,
          tag: "x",
          character_id: character.id,
          part_id: character.part_id
        })
      end

      assert_raise Ecto.ConstraintError, fn ->
        Repo.insert!(%Tag{observation_id: observation.id, tag: "x", part_id: -1})
      end

      assert_raise Ecto.ConstraintError, ~r/observation_tags_tag/, fn ->
        Repo.insert!(%Tag{observation_id: observation.id, tag: "  "})
      end
    end

    test "take an observation's traits, look-alikes and tags with it" do
      observation = observation_fixture()
      part = part_fixture()
      species = species_fixture()
      observation_trait_fixture({:part, part.id}, observation)
      observation_lookalike_fixture({:species, species.id}, observation)
      observation_tag_fixture(observation, "exemplar", {:part, part.id})

      Repo.delete!(observation)

      assert Observations.count_using({:part, part.id}) == 0
      refute Observations.linked?({:species, species.id})
      refute Repo.exists?(from(t in Tag, where: t.observation_id == ^observation.id))
    end

    test "refuse deleting a character, part, species or taxon an observation uses" do
      character = character_fixture()
      observation_trait_fixture({:character, character.id})
      taxon = taxon_fixture()
      observation_fixture(taxon_id: taxon.id)

      assert_raise Ecto.ConstraintError, fn -> Repo.delete!(character) end
      assert_raise Ecto.ConstraintError, fn -> Repo.delete!(taxon) end
    end
  end

  describe "reading" do
    setup do
      species = species_fixture()
      taxon = taxon_fixture(level: "section")
      old = observation_fixture(species_id: species.id, observed_on: ~D[2024-05-01])
      new = observation_fixture(species_id: species.id, observed_on: ~D[2026-01-01])
      undated = observation_fixture(species_id: species.id)
      on_taxon = observation_fixture(taxon_id: taxon.id)
      %{species: species, taxon: taxon, old: old, new: new, undated: undated, on_taxon: on_taxon}
    end

    test "list a species' and a taxon's observations, newest first, undated last", ctx do
      part = part_fixture()
      observation_trait_fixture({:part, part.id}, ctx.old)
      observation_tag_fixture(ctx.old, "exemplar")

      assert [new, old, undated] = Observations.list_for_species(ctx.species.id)
      assert {new.id, old.id, undated.id} == {ctx.new.id, ctx.old.id, ctx.undated.id}
      assert [%Trait{part_id: part_id}] = old.traits
      assert part_id == part.id
      assert [%Tag{tag: "exemplar"}] = old.tags
      assert old.lookalikes == []

      assert [%{id: id}] = Observations.list_for_taxon(ctx.taxon.id)
      assert id == ctx.on_taxon.id
    end

    test "find observations by iNat number, one or many", ctx do
      assert Observations.get_by_inat_id(ctx.old.inat_id).id == ctx.old.id
      assert %{tags: []} = Observations.get_by_inat_id(ctx.old.inat_id)
      refute Observations.get_by_inat_id(unique())
      refute Observations.get_observation(nil)

      missing = unique()
      found = Observations.get_by_inat_ids([ctx.old.inat_id, ctx.new.inat_id, missing])
      assert Map.keys(found) |> Enum.sort() == Enum.sort([ctx.old.inat_id, ctx.new.inat_id])
      assert found[ctx.new.inat_id].id == ctx.new.id
      assert Observations.get_by_inat_ids([]) == %{}
    end

    test "count them" do
      before = Observations.count()
      observation_fixture()
      assert Observations.count() == before + 1
    end

    test "list the tags in use, once each, alphabetically", ctx do
      prefix = "zq#{unique()}"
      observation_tag_fixture(ctx.old, "#{prefix} b")
      observation_tag_fixture(ctx.new, "#{prefix} b")
      observation_tag_fixture(ctx.new, "#{prefix} a")

      assert Enum.filter(Observations.list_tags(), &String.starts_with?(&1, prefix)) ==
               ["#{prefix} a", "#{prefix} b"]
    end

    test "say which iNat numbers are stored set aside", ctx do
      {:ok, _} = Observations.set_aside(editor_scope_fixture(), ctx.old.id, true)

      assert Observations.set_aside_among([ctx.old.inat_id, ctx.new.inat_id, unique()]) ==
               [ctx.old.inat_id]

      assert Observations.set_aside_among([]) == []
    end

    test "say whether observations are of or like a species or taxon", ctx do
      assert Observations.linked?({:species, ctx.species.id})
      assert Observations.linked?({:taxon, ctx.taxon.id})

      lookalike = species_fixture()
      refute Observations.linked?({:species, lookalike.id})
      observation_lookalike_fixture({:species, lookalike.id}, ctx.old)
      assert Observations.linked?({:species, lookalike.id})
    end
  end

  describe "placing what a load left unplaced" do
    test "lists and counts the observations placed nowhere" do
      species = species_fixture()
      unplaced = observation_fixture()
      placed = observation_fixture(species_id: species.id)
      before = Observations.count_unplaced()

      ids = Enum.map(Observations.list_unplaced(), & &1.id)
      assert unplaced.id in ids
      refute placed.id in ids

      observation_fixture()
      assert Observations.count_unplaced() == before + 1
    end

    test "match what was stored of iNat's taxon and Jeff's ID to ours, by name and rank" do
      species = species_fixture()
      section = taxon_fixture(level: "section")
      subsection = taxon_fixture(level: "subsection", name: section.name, parent: section)

      assert %{inat: {:species, species_id}, jeff: {:taxon, taxon_id}} =
               Observations.stored_choices(
                 observation_fixture(
                   inat_taxon_name: "Quercus #{species.scientific_name}",
                   inat_taxon_rank: "species",
                   jeff_taxon_name: section.name,
                   jeff_taxon_rank: "subsection"
                 )
               )

      assert {species_id, taxon_id} == {species.id, subsection.id}

      assert %{inat: nil, jeff: nil} =
               Observations.stored_choices(
                 observation_fixture(
                   inat_taxon_name: "Neuroterus umbilicatus",
                   inat_taxon_rank: "species",
                   jeff_taxon_name: section.name
                 )
               )
    end

    test "pick out Jeff's own words on a fetched observation" do
      {:ok, fetched} =
        Oaks.INaturalist.parse_observation_response(
          Oaks.INaturalistFixtures.results_json([
            Oaks.INaturalistFixtures.observation_raw(900_002)
          ])
        )

      assert [_ | _] = remarks = Observations.jeff_remarks(fetched)
      assert Enum.all?(remarks, &(&1.user_login == "jeffdc"))
    end
  end

  describe "Jeff's writes" do
    setup do
      %{scope: editor_scope_fixture(), observation: observation_fixture()}
    end

    test "place an observation at a species or taxon, or clear it", ctx do
      species = species_fixture()
      taxon = taxon_fixture()

      assert {:ok, %{species_id: species_id, taxon_id: nil}} =
               Observations.place(ctx.scope, ctx.observation.id, {:species, species.id})

      assert species_id == species.id

      assert {:ok, %{species_id: nil, taxon_id: taxon_id}} =
               Observations.place(ctx.scope, ctx.observation.id, {:taxon, taxon.id})

      assert taxon_id == taxon.id

      assert {:ok, %{species_id: nil, taxon_id: nil}} =
               Observations.place(ctx.scope, ctx.observation.id, nil)

      assert {:error, :not_found} = Observations.place(ctx.scope, -1, nil)
    end

    test "set an observation aside and back", ctx do
      assert {:ok, %{set_aside: true}} =
               Observations.set_aside(ctx.scope, ctx.observation.id, true)

      assert Observations.get_observation(ctx.observation.id).set_aside

      assert {:ok, %{set_aside: false}} =
               Observations.set_aside(ctx.scope, ctx.observation.id, false)
    end

    test "add and remove traits, each once", ctx do
      character = character_fixture()

      assert {:ok, trait} =
               Observations.add_trait(ctx.scope, ctx.observation.id, {:character, character.id})

      assert {:error, changeset} =
               Observations.add_trait(ctx.scope, ctx.observation.id, {:character, character.id})

      assert %{character_id: ["is already shown by this observation"]} = errors_on(changeset)

      # Its part is another trait.
      assert {:ok, _} =
               Observations.add_trait(ctx.scope, ctx.observation.id, {:part, character.part_id})

      assert {:ok, _} = Observations.remove_trait(ctx.scope, trait.id)
      assert Observations.count_using({:character, character.id}) == 0
      assert Observations.count_using({:part, character.part_id}) == 1
      assert {:error, :not_found} = Observations.remove_trait(ctx.scope, trait.id)
      assert {:error, :not_found} = Observations.add_trait(ctx.scope, -1, {:part, 1})
    end

    test "add and remove look-alikes, each once", ctx do
      taxon = taxon_fixture()

      assert {:ok, lookalike} =
               Observations.add_lookalike(ctx.scope, ctx.observation.id, {:taxon, taxon.id})

      assert {:error, changeset} =
               Observations.add_lookalike(ctx.scope, ctx.observation.id, {:taxon, taxon.id})

      assert %{taxon_id: ["is already a look-alike of this observation"]} = errors_on(changeset)

      assert {:ok, _} = Observations.remove_lookalike(ctx.scope, lookalike.id)
      refute Observations.linked?({:taxon, taxon.id})
    end

    test "never make the observation's own taxon a look-alike, or the reverse", ctx do
      species = species_fixture()
      taxon = taxon_fixture()
      {:ok, _} = Observations.place(ctx.scope, ctx.observation.id, {:species, species.id})

      assert {:error, changeset} =
               Observations.add_lookalike(ctx.scope, ctx.observation.id, {:species, species.id})

      assert %{species_id: ["is the observation's own taxon"]} = errors_on(changeset)

      assert {:ok, _} =
               Observations.add_lookalike(ctx.scope, ctx.observation.id, {:taxon, taxon.id})

      assert {:error, changeset} =
               Observations.place(ctx.scope, ctx.observation.id, {:taxon, taxon.id})

      assert %{taxon_id: ["is already a look-alike of this observation"]} = errors_on(changeset)
      assert Observations.get_observation(ctx.observation.id).species_id == species.id

      # Setting it aside or back doesn't trip the check.
      assert {:ok, _} = Observations.set_aside(ctx.scope, ctx.observation.id, true)
    end

    test "tag the whole observation, normalized, each tag once", ctx do
      assert {:ok, %Tag{tag: "young leaves", character_id: nil, part_id: nil} = tag} =
               Observations.add_tag(ctx.scope, ctx.observation.id, "  Young   LEAVES ")

      assert {:error, changeset} =
               Observations.add_tag(ctx.scope, ctx.observation.id, "young leaves")

      assert %{tag: ["is already a tag of this observation"]} = errors_on(changeset)

      assert {:error, changeset} =
               Observations.add_tag(ctx.scope, ctx.observation.id, String.duplicate("a", 41))

      assert %{tag: [_]} = errors_on(changeset)
      assert {:error, changeset} = Observations.add_tag(ctx.scope, ctx.observation.id, "  ")
      assert %{tag: ["can't be blank"]} = errors_on(changeset)

      assert {:ok, _} = Observations.remove_tag(ctx.scope, tag.id)
      assert Observations.get_observation(ctx.observation.id).tags == []
    end

    test "tag any character or part, shown or not, and keep the tag with the trait gone",
         ctx do
      character = character_fixture()
      part = part_fixture()
      trait = observation_trait_fixture({:character, character.id}, ctx.observation)

      assert {:ok, %Tag{character_id: character_id}} =
               Observations.add_tag(
                 ctx.scope,
                 ctx.observation.id,
                 "exemplar",
                 {:character, character.id}
               )

      assert character_id == character.id

      assert {:ok, %Tag{part_id: part_id}} =
               Observations.add_tag(ctx.scope, ctx.observation.id, "exemplar", {:part, part.id})

      assert part_id == part.id

      # The same tag on the whole observation is another tag.
      assert {:ok, _} = Observations.add_tag(ctx.scope, ctx.observation.id, "exemplar")

      assert {:error, changeset} =
               Observations.add_tag(ctx.scope, ctx.observation.id, "Exemplar", {:part, part.id})

      assert %{tag: ["is already a tag of this observation"]} = errors_on(changeset)

      assert {:ok, _} = Observations.remove_trait(ctx.scope, trait.id)
      assert length(Observations.get_observation(ctx.observation.id).tags) == 3
    end
  end

  describe "deleting what observations use" do
    test "a species an observation is of, or looks like, can't be deleted" do
      placed = species_fixture()
      observation_fixture(species_id: placed.id)
      lookalike = species_fixture()
      observation_lookalike_fixture({:species, lookalike.id})

      for species <- [placed, lookalike] do
        assert {:error, changeset} = Species.delete_species(editor_scope_fixture(), species)

        assert {"has observations of it or like it in the workbench", _} =
                 changeset.errors[:base]
      end
    end

    test "a taxon an observation is of, or looks like, can't be deleted" do
      placed = taxon_fixture(level: "section")
      observation_fixture(taxon_id: placed.id)
      lookalike = taxon_fixture(level: "section")
      observation_lookalike_fixture({:taxon, lookalike.id})

      for taxon <- [placed, lookalike] do
        assert %{observations: true} = Taxonomy.taxon_usage(taxon)

        assert {:error, {:in_use, %{observations: true}}} =
                 Taxonomy.delete_taxon(editor_scope_fixture(), taxon)
      end

      assert %{observations: false} = Taxonomy.taxon_usage(taxon_fixture(level: "section"))
    end

    test "a part or character an observation shows or is tagged on can't be deleted" do
      scope = editor_scope_fixture()
      character = character_fixture()
      part = part_fixture()
      observation_tag_fixture(observation_fixture(), "exemplar", {:character, character.id})
      observation_trait_fixture({:part, part.id})
      both = observation_fixture()
      observation_trait_fixture({:part, part.id}, both)
      observation_tag_fixture(both, "exemplar", {:part, part.id})

      assert %{observations: 1} = Vocabulary.character_usage(character)
      # Counted once each, the observation both showing and tagged on it too.
      assert %{observations: 2} = Vocabulary.part_usage(part)

      assert {:error, {:in_use, %{observations: 1}}} =
               Vocabulary.delete_character(scope, character)

      assert {:error, {:in_use, %{observations: 2} = usage}} = Vocabulary.delete_part(scope, part)
      assert Vocabulary.usage_phrase(usage) == "2 observations"
    end
  end

  defp unique, do: System.unique_integer([:positive])
end
