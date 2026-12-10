defmodule Oaks.ClaimsTest do
  use Oaks.DataCase

  import Oaks.AccountsFixtures
  import Oaks.ClaimsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Claims
  alias Oaks.Claims.{Claim, ClaimValue}
  alias Oaks.Repo
  alias Oaks.Sources
  alias Oaks.Species
  alias Oaks.Vocabulary

  defp measure_character,
    do: character_fixture(property_id: property_fixture(kind: "measure", unit: "cm").id)

  defp count_character, do: character_fixture(property_id: property_fixture(kind: "count").id)

  defp scope, do: editor_scope_fixture()

  describe "claims" do
    test "a trait needs a character, and only a trait has one" do
      base = %{
        source_id: source_fixture().id,
        species_id: species_fixture().id,
        value_as_written: "x"
      }

      assert {:error, changeset} = Claims.create_claim(scope(), Map.put(base, :kind, "trait"))
      assert %{character_id: ["is required for a trait"]} = errors_on(changeset)

      assert {:error, changeset} =
               Claims.create_claim(
                 scope(),
                 Map.merge(base, %{kind: "range", character_id: character_fixture().id})
               )

      assert %{character_id: ["is only for a trait"]} = errors_on(changeset)

      assert {:ok, %Claim{kind: "range"}} =
               Claims.create_claim(scope(), Map.put(base, :kind, "range"))
    end

    test "keep their character once stored" do
      {:ok, claim} =
        Claims.create_claim(scope(), %{
          source_id: source_fixture().id,
          species_id: species_fixture().id,
          kind: "trait",
          character_id: measure_character().id,
          value_as_written: "3-4 cm"
        })

      changeset = Claim.changeset(claim, %{character_id: count_character().id})
      assert %{character_id: ["can't be changed once stored"]} = errors_on(changeset)
      assert Claim.changeset(claim, %{page: "12"}).valid?
    end

    test "need their value as written, a source and a species" do
      assert {:error, changeset} = Claims.create_claim(scope(), %{kind: "trait"})

      assert %{value_as_written: [_], source_id: [_], species_id: [_], character_id: [_]} =
               errors_on(changeset)
    end

    test "take a stated date with its precision, and a certainty from 1 to 4" do
      claim = claim_fixture(stated_date: ~D[1897-05-01], stated_precision: :month, certainty: 4)
      assert Claim.certainty_label(claim.certainty) == "sure"

      assert {:error, changeset} =
               Claims.create_claim(scope(), claim_attrs(stated_date: ~D[1897-05-01]))

      assert %{stated_precision: ["must be set together with the stated date"]} =
               errors_on(changeset)

      assert {:error, changeset} =
               Claims.create_claim(
                 scope(),
                 claim_attrs(stated_date: ~D[1897-05-14], stated_precision: :year)
               )

      assert %{stated_date: ["must be the first day of its year"]} = errors_on(changeset)

      assert {:error, changeset} = Claims.create_claim(scope(), claim_attrs(certainty: 5))
      assert %{certainty: [_]} = errors_on(changeset)
    end

    test "the table's CHECKs come back as changeset errors" do
      valid = Claim.changeset(%Claim{}, claim_attrs(made_by: "code"))
      assert valid.valid?

      for {field, value, constraint_field} <- [
            {:kind, "rumour", :kind},
            {:made_by, "someone", :made_by},
            {:character_id, nil, :character_id},
            {:certainty, 9, :certainty},
            {:stated_date, ~D[2000-01-01], :stated_precision}
          ] do
        assert {:error, changeset} =
                 valid |> Ecto.Changeset.force_change(field, value) |> Repo.insert()

        assert Map.has_key?(errors_on(changeset), constraint_field), inspect(field)
      end
    end

    test "a species with claims about it can't be deleted" do
      species = species_fixture()
      claim_fixture(species_id: species.id)

      assert {:error, changeset} = Species.delete_species(editor_scope_fixture(), species)
      assert {"has sources' claims about it", _} = changeset.errors[:base]
    end

    test "a species a hybrid's value is like can't be deleted" do
      parent = species_fixture()
      claim = claim_fixture()

      claim_value_fixture(
        claim_id: claim.id,
        kind: "relative",
        relation: "like_parent",
        relative_to_id: parent.id
      )

      assert Claims.about_species?(parent.id)
      assert {:error, _changeset} = Species.delete_species(editor_scope_fixture(), parent)
    end

    test "a source with claims can't be deleted" do
      source = source_fixture()
      claim_fixture(source_id: source.id)

      assert {:error, changeset} = Sources.delete_source(editor_scope_fixture(), source)
      assert %{id: ["has claims"]} = errors_on(changeset)
    end
  end

  describe "values" do
    test "a term must be a term of the character's property" do
      character = character_fixture()
      claim = claim_fixture(character_id: character.id)
      own = term_fixture(property_id: character.property_id)

      assert %ClaimValue{} =
               claim_value_fixture(claim_id: claim.id, kind: "term", term_id: own.id)

      assert {:error, changeset} =
               add_value(%{
                 claim_id: claim.id,
                 position: 1,
                 kind: "term",
                 term_id: term_fixture().id
               })

      assert %{term_id: ["is a term of another property"]} = errors_on(changeset)
    end

    test "a claim holds several terms, or one measure, or one relative value" do
      character = character_fixture()
      claim = claim_fixture(character_id: character.id)

      claim_value_fixture(
        claim_id: claim.id,
        kind: "term",
        term_id: term_fixture(property_id: character.property_id).id
      )

      claim_value_fixture(
        claim_id: claim.id,
        position: 1,
        kind: "term",
        term_id: term_fixture(property_id: character.property_id).id
      )

      assert {:error, changeset} =
               add_value(%{
                 claim_id: claim.id,
                 position: 2,
                 kind: "relative",
                 relation: "intermediate"
               })

      assert %{kind: ["a claim holds several terms, or one measure, or one relative value"]} =
               errors_on(changeset)

      measured = claim_fixture(character_id: measure_character().id)
      claim_value_fixture(claim_id: measured.id, kind: "measure", min: 2, max: 4, unit: "cm")

      assert {:error, changeset} =
               add_value(%{
                 claim_id: measured.id,
                 position: 1,
                 kind: "measure",
                 min: 5,
                 unit: "cm"
               })

      assert %{kind: [_]} = errors_on(changeset)
    end

    test "a measure fits a measure or count character, with a unit only for a measure" do
      categorical = claim_fixture()

      assert {:error, changeset} =
               add_value(%{
                 claim_id: categorical.id,
                 position: 0,
                 kind: "measure",
                 min: 2
               })

      assert %{kind: ["a measure value doesn't fit a categorical character"]} =
               errors_on(changeset)

      measured = claim_fixture(character_id: measure_character().id)

      assert {:error, changeset} =
               add_value(%{claim_id: measured.id, position: 0, kind: "measure", min: 2})

      assert %{unit: ["is required for a measure"]} = errors_on(changeset)

      assert {:error, changeset} =
               add_value(%{
                 claim_id: measured.id,
                 position: 0,
                 kind: "measure",
                 min: 2,
                 unit: "yd"
               })

      assert %{unit: [_]} = errors_on(changeset)

      counted = claim_fixture(character_id: count_character().id)

      assert {:error, changeset} =
               add_value(%{
                 claim_id: counted.id,
                 position: 0,
                 kind: "measure",
                 min: 2.5
               })

      assert %{min: ["a count is in whole numbers"]} = errors_on(changeset)

      assert {:error, changeset} =
               add_value(%{
                 claim_id: counted.id,
                 position: 0,
                 kind: "measure",
                 min: 2,
                 unit: "cm"
               })

      assert %{unit: ["is not for a count"]} = errors_on(changeset)

      assert %ClaimValue{abs_min: +0.0, max: 3.0} =
               claim_value_fixture(
                 claim_id: counted.id,
                 kind: "measure",
                 abs_min: 0,
                 min: 1,
                 max: 3
               )
    end

    test "each kind sets only its own columns, a measure's numbers in order" do
      claim = claim_fixture()
      base = %{claim_id: claim.id, position: 0}

      assert %{term_id: ["a term value needs its term"]} =
               value_errors(Map.put(base, :kind, "term"))

      assert %{min: ["is not for a term value"]} =
               value_errors(Map.merge(base, %{kind: "term", term_id: term_fixture().id, min: 1}))

      assert %{min: ["a measure needs a min or a max"]} =
               value_errors(Map.put(base, :kind, "measure"))

      assert %{min: ["must be in order: abs min, min, max, abs max"]} =
               value_errors(Map.merge(base, %{kind: "measure", abs_min: 3, max: 2}))

      assert %{relative_to_id: ["is required when like one parent"]} =
               value_errors(Map.merge(base, %{kind: "relative", relation: "like_parent"}))

      assert %{relative_to_id: ["is only for a value like one parent"]} =
               value_errors(
                 Map.merge(base, %{
                   kind: "relative",
                   relation: "intermediate",
                   relative_to_id: species_fixture().id
                 })
               )

      assert %{unit: ["is not for a relative value"]} =
               value_errors(
                 Map.merge(base, %{kind: "relative", relation: "beyond_parents", unit: "cm"})
               )
    end

    test "the table's CHECKs come back as changeset errors" do
      claim = claim_fixture(character_id: measure_character().id)

      valid =
        ClaimValue.changeset(%ClaimValue{}, %{
          claim_id: claim.id,
          position: 0,
          kind: "measure",
          min: 1,
          unit: "cm"
        })

      assert valid.valid?

      for {changes, field} <- [
            {[kind: "size"], :kind},
            {[kind: "term"], :term_id},
            {[min: nil, max: nil], :min},
            {[abs_max: 0.5], :min},
            {[kind: "relative", min: nil, unit: nil, relation: "like_parent"], :relation},
            {[relation: "sideways"], :relation}
          ] do
        changeset =
          Enum.reduce(changes, valid, fn {f, v}, cs -> Ecto.Changeset.force_change(cs, f, v) end)

        assert {:error, changeset} = Repo.insert(changeset)
        assert Map.has_key?(errors_on(changeset), field), inspect(changes)
      end
    end

    test "are unique by position on their claim, and tags by value" do
      claim = claim_fixture(character_id: measure_character().id)
      value = claim_value_fixture(claim_id: claim.id, kind: "measure", min: 1, unit: "cm")

      assert {:error, changeset} =
               %ClaimValue{}
               |> ClaimValue.changeset(%{
                 claim_id: claim.id,
                 position: 0,
                 kind: "measure",
                 min: 1,
                 unit: "cm"
               })
               |> Repo.insert()

      assert %{position: ["is already a value of this claim"]} = errors_on(changeset)

      assert {:ok, _tag} = Claims.add_tag(scope(), value.id, "young leaves")
      assert {:error, changeset} = Claims.add_tag(scope(), value.id, " Young  Leaves")

      assert %{tag: ["is already a tag of this value"]} = errors_on(changeset)
    end
  end

  describe "reading" do
    test "list_for_species/1 preloads values in order and their tags" do
      claim = claim_fixture()
      character = Vocabulary.get_character(claim.character_id)
      second = term_fixture(property_id: character.property_id)
      first = term_fixture(property_id: character.property_id)

      Claims.replace_values(scope(), claim.id, [
        %{kind: "term", term_id: first.id, tags: ["shade"]},
        %{kind: "term", term_id: second.id}
      ])

      assert [%Claim{values: [%{term_id: t0, tags: [%{tag: "shade"}]}, %{term_id: t1}]}] =
               Claims.list_for_species(claim.species_id)

      assert {t0, t1} == {first.id, second.id}
    end

    test "source_ids/1 gives each claim's source" do
      [a, b] = [claim_fixture(), claim_fixture()]

      assert Claims.source_ids([a.id, b.id, -1]) == %{a.id => a.source_id, b.id => b.source_id}
      assert Claims.source_ids([]) == %{}
    end

    test "count_by_species/0 counts each source's claims per species" do
      species = species_fixture()
      [a, b] = [source_fixture(), source_fixture()]
      for _ <- 1..2, do: claim_fixture(species_id: species.id, source_id: a.id)
      claim_fixture(species_id: species.id, source_id: b.id)

      assert Claims.count_by_species()[species.id] == %{a.id => 2, b.id => 1}
    end

    test "search/2 matches every word in the value as written, escaping % and _" do
      species = species_fixture()

      hit =
        claim_fixture(
          species_id: species.id,
          value_as_written: "Shallowly 3 lobed, 50% of leaves"
        )

      claim_fixture(species_id: species.id, value_as_written: "entire")
      other = claim_fixture(value_as_written: "shallowly lobed")

      assert [hit.id] ==
               Enum.map(Claims.search(["lobed", "SHALLOWLY", "50%"], [species.id]), & &1.id)

      assert [] = Claims.search(["5_%"], [species.id])
      assert other.id in Enum.map(Claims.search(["shallowly", "lobed"], :all), & &1.id)
      assert [] = Claims.search([], :all)
    end
  end

  describe "sources' claims, written as an editor" do
    test "are created, updated and deleted; Oak Compendium's are conclusions instead" do
      claim = claim_fixture(value_as_written: "glabrous")

      assert {:ok, %Claim{value_as_written: "sparsely hairy", page: "12"}} =
               Claims.update_claim(scope(), claim.id, %{
                 value_as_written: "sparsely hairy",
                 page: "12"
               })

      assert {:error, changeset} = Claims.update_claim(scope(), claim.id, %{value_as_written: ""})
      assert %{value_as_written: [_]} = errors_on(changeset)

      assert {:ok, _deleted} = Claims.delete_claim(scope(), claim.id)
      assert Claims.get_claim(claim.id) == nil

      oc = oak_compendium_fixture()
      assert {:error, changeset} = Claims.create_claim(scope(), claim_attrs(source_id: oc.id))

      assert %{source_id: ["is Oak Compendium, whose claims are conclusions"]} =
               errors_on(changeset)
    end

    test "one claim per source, species and character" do
      claim = claim_fixture()

      assert {:error, changeset} =
               Claims.create_claim(
                 scope(),
                 claim_attrs(
                   source_id: claim.source_id,
                   species_id: claim.species_id,
                   character_id: claim.character_id
                 )
               )

      assert %{character_id: ["already has a claim of this source for this species"]} =
               errors_on(changeset)

      # A range or status has no character, so a source may make several.
      base = %{source_id: claim.source_id, species_id: claim.species_id, value_as_written: "x"}
      assert {:ok, _} = Claims.create_claim(scope(), Map.put(base, :kind, "range"))
      assert {:ok, _} = Claims.create_claim(scope(), Map.put(base, :kind, "range"))
    end
  end

  describe "conclusions" do
    setup do
      oak_compendium_fixture()
      %{species: species_fixture(), character: character_fixture()}
    end

    test "one per species and character, with no wording", %{
      species: species,
      character: character
    } do
      assert {:ok, %Claim{id: id, value_as_written: nil, values: []} = claim} =
               Claims.ensure_conclusion(scope(), species.id, character.id)

      assert Claims.oak_compendium?(claim)
      assert {:ok, %Claim{id: ^id}} = Claims.ensure_conclusion(scope(), species.id, character.id)
      assert %Claim{id: ^id} = Claims.get_conclusion(species.id, character.id)

      # Even past the check, the unique index holds.
      assert {:error, changeset} =
               %Claim{}
               |> Claim.conclusion_changeset(%{
                 source_id: claim.source_id,
                 species_id: species.id,
                 kind: "trait",
                 character_id: character.id
               })
               |> Repo.insert()

      assert %{character_id: [_]} = errors_on(changeset)
    end

    test "take a note and how sure, and nothing else, once made", %{species: s, character: c} do
      {:ok, claim} = Claims.ensure_conclusion(scope(), s.id, c.id)

      assert {:ok, %Claim{note: "Checked in the field.", certainty: 2, value_as_written: nil}} =
               Claims.update_claim(scope(), claim.id, %{
                 note: " Checked in the field. ",
                 certainty: 2,
                 value_as_written: "sneaked in"
               })

      assert Claim.certainty_label(2) == "tentative"
      assert {:error, changeset} = Claims.update_claim(scope(), claim.id, %{certainty: 5})
      assert %{certainty: [_]} = errors_on(changeset)
    end

    test "changing values or tags touches the claim", %{species: s} do
      character = measure_character()
      {:ok, claim} = Claims.ensure_conclusion(scope(), s.id, character.id)
      past = ~U[2020-01-01 00:00:00Z]
      Repo.update_all(from(c in Claim, where: c.id == ^claim.id), set: [updated_at: past])

      {:ok, value} = Claims.add_value(scope(), claim.id, %{kind: "measure", min: 2, unit: "cm"})
      assert DateTime.after?(Claims.get_claim(claim.id).updated_at, past)

      Repo.update_all(from(c in Claim, where: c.id == ^claim.id), set: [updated_at: past])
      {:ok, _tag} = Claims.add_tag(scope(), value.id, "shade")
      assert DateTime.after?(Claims.get_claim(claim.id).updated_at, past)
    end
  end

  describe "the checked mark" do
    test "a claim made in the app is Jeff's and checked, whatever the attrs say" do
      assert {:ok, %Claim{made_by: "jeff", checked_at: %DateTime{}}} =
               Claims.create_claim(scope(), claim_attrs(made_by: "agent", checked_at: nil))

      oak_compendium_fixture()

      assert {:ok, %Claim{made_by: "jeff", checked_at: %DateTime{}}} =
               Claims.ensure_conclusion(scope(), species_fixture().id, character_fixture().id)
    end

    test "made_by is required, and one of jeff, code or agent" do
      changeset = Claim.changeset(%Claim{}, claim_attrs([]))
      assert %{made_by: ["can't be blank"]} = errors_on(changeset)

      changeset = Claim.changeset(%Claim{}, claim_attrs(made_by: "someone"))
      assert %{made_by: ["is invalid"]} = errors_on(changeset)
    end

    test "an edit checks a claim; who made it never changes, and attrs can't say when" do
      claim = extracted_claim_fixture(page: "3")

      assert {:ok, %Claim{checked_at: nil}} = Claims.update_claim(scope(), claim.id, %{page: "3"})

      assert {:ok, %Claim{page: "4", made_by: "agent", checked_at: %DateTime{}}} =
               Claims.update_claim(scope(), claim.id, %{
                 "page" => "4",
                 "made_by" => "jeff",
                 "checked_at" => nil
               })
    end

    test "every value and tag write checks the claim" do
      character = character_fixture()
      [a, b] = for _ <- 1..2, do: term_fixture(property_id: character.property_id)
      claim = extracted_claim_fixture(character_id: character.id)

      checks = fn write ->
        {:ok, _} = Claims.uncheck_claim(scope(), claim.id)
        assert {:ok, result} = write.()
        assert %DateTime{} = Claims.get_claim(claim.id).checked_at
        result
      end

      value =
        checks.(fn -> Claims.add_value(scope(), claim.id, %{kind: "term", term_id: a.id}) end)

      checks.(fn -> Claims.update_value(scope(), value.id, %{term_id: b.id}) end)
      tag = checks.(fn -> Claims.add_tag(scope(), value.id, "shade") end)
      checks.(fn -> Claims.remove_tag(scope(), tag.id) end)
      checks.(fn -> Claims.remove_value(scope(), value.id) end)

      checks.(fn ->
        Claims.replace_values(scope(), claim.id, [%{kind: "term", term_id: a.id}])
      end)
    end

    test "check, uncheck, and check all of a source's on a species, counted by source" do
      species = species_fixture()
      [flora, sibley] = [source_fixture(), source_fixture()]

      unchecked = fn source ->
        extracted_claim_fixture(species_id: species.id, source_id: source.id)
      end

      [one, two] = [unchecked.(flora), unchecked.(flora)]
      other = unchecked.(sibley)
      elsewhere = extracted_claim_fixture(source_id: flora.id)
      past = ~U[2020-01-01 00:00:00Z]
      Repo.update_all(from(c in Claim, where: c.id == ^one.id), set: [updated_at: past])

      assert Claims.count_unchecked(species.id) == %{flora.id => 2, sibley.id => 1}

      # Checking isn't an edit: the claim's updated_at stays.
      assert {:ok, %Claim{checked_at: %DateTime{}, updated_at: ^past}} =
               Claims.check_claim(scope(), one.id)

      assert {:ok, %Claim{checked_at: nil}} = Claims.uncheck_claim(scope(), one.id)
      assert {:error, :not_found} = Claims.check_claim(scope(), -1)

      assert {:ok, 2} = Claims.check_source_claims(scope(), species.id, flora.id)
      assert {:ok, 0} = Claims.check_source_claims(scope(), species.id, flora.id)
      assert Claims.count_unchecked(species.id) == %{sibley.id => 1}

      for claim <- [one, two], do: assert(%DateTime{} = Claims.get_claim(claim.id).checked_at)
      for claim <- [other, elsewhere], do: assert(Claims.get_claim(claim.id).checked_at == nil)
    end
  end

  describe "a claim's values, as a set" do
    test "are checked as a whole inside the write: a switch from a measure to terms" do
      character = character_fixture()
      claim = claim_fixture(character_id: character.id)
      own = fn -> term_fixture(property_id: character.property_id) end
      [a, b] = [own.(), own.()]

      {:ok, [_]} = Claims.replace_values(scope(), claim.id, [%{kind: "term", term_id: a.id}])

      assert {:ok, [%{term_id: a_id, tags: [%{tag: "young leaves"}]}, %{term_id: b_id}]} =
               Claims.replace_values(scope(), claim.id, [
                 %{"kind" => "term", "term_id" => a.id, "tags" => ["Young leaves"]},
                 %{kind: "term", term_id: b.id}
               ])

      assert {a_id, b_id} == {a.id, b.id}
    end

    test "a set that breaks the rule changes nothing" do
      character = character_fixture()
      claim = claim_fixture(character_id: character.id)
      term = term_fixture(property_id: character.property_id)
      value = claim_value_fixture(claim_id: claim.id, kind: "term", term_id: term.id)

      assert {:error, changeset} =
               Claims.replace_values(
                 scope(),
                 claim.id,
                 [
                   %{kind: "term", term_id: term.id},
                   %{kind: "relative", relation: "intermediate"}
                 ],
                 parents: :any
               )

      assert %{kind: [_]} = errors_on(changeset)
      assert [%{id: id}] = Claims.get_claim(claim.id).values
      assert id == value.id

      assert {:error, changeset} =
               Claims.add_value(scope(), claim.id, %{kind: "term", term_id: term.id})

      assert %{term_id: ["is already a value of this claim"]} = errors_on(changeset)
    end

    test "an update and a removal keep the set" do
      claim = claim_fixture(character_id: measure_character().id)
      value = claim_value_fixture(claim_id: claim.id, kind: "measure", min: 2, max: 3, unit: "cm")

      assert {:ok, %{max: 4.0}} = Claims.update_value(scope(), value.id, %{max: 4})
      assert {:error, changeset} = Claims.update_value(scope(), value.id, %{unit: "yd"})
      assert %{unit: [_]} = errors_on(changeset)

      assert {:ok, _} = Claims.remove_value(scope(), value.id)
      assert Claims.get_claim(claim.id).values == []
    end

    test "a relative value is only a hybrid's, naming one of its parents" do
      claim = claim_fixture()
      [p1, p2, other] = [species_fixture(), species_fixture(), species_fixture()]

      like = fn parent ->
        %{kind: "relative", relation: "like_parent", relative_to_id: parent.id}
      end

      assert {:error, changeset} = Claims.add_value(scope(), claim.id, like.(p1))
      assert %{relation: ["is only for a hybrid with both parents"]} = errors_on(changeset)

      assert {:error, changeset} =
               Claims.add_value(scope(), claim.id, like.(other), parents: [p1.id, p2.id])

      assert %{relative_to_id: ["must be one of the hybrid's parents"]} = errors_on(changeset)

      assert {:ok, %ClaimValue{relative_to_id: id}} =
               Claims.add_value(scope(), claim.id, like.(p2), parents: [p1.id, p2.id])

      assert id == p2.id
    end
  end

  describe "parse_measure/2" do
    test "reads the import's notation, the unit defaulting to the character's" do
      measure = Vocabulary.get_character(measure_character().id)

      assert {:ok, %{kind: "measure", abs_min: 2.0, min: 3.0, max: 4.0, abs_max: 5.0, unit: "cm"}} =
               Claims.parse_measure("(2)3–4(5)", measure)

      assert {:ok, %{min: 9.0, max: 9.0, unit: "cm"}} = Claims.parse_measure("9", measure)

      assert {:ok, %{min: nil, max: 5.0, unit: "mm"}} = Claims.parse_measure("to 5 mm", measure)

      assert {:ok, %{min: 1.5, max: 2.0}} = Claims.parse_measure("1.5 - 2", measure)
      assert {:ok, %{min: 1.0, max: 2.0}} = Claims.parse_measure("1—2", measure)
      assert {:error, _} = Claims.parse_measure("3–", measure)
      assert {:error, _} = Claims.parse_measure("4–3", measure)
      assert {:error, _} = Claims.parse_measure("3 yd", measure)
    end

    test "a count takes whole numbers and no unit; other characters take none" do
      count = Vocabulary.get_character(count_character().id)
      assert {:ok, %{min: 3.0, max: 5.0, unit: nil}} = Claims.parse_measure("3-5", count)
      assert {:error, "a count is in whole numbers"} = Claims.parse_measure("3.5", count)
      assert {:error, "a count has no unit"} = Claims.parse_measure("3 cm", count)

      categorical = Vocabulary.get_character(character_fixture().id)
      assert {:error, _} = Claims.parse_measure("3", categorical)
    end
  end

  describe "value tags" do
    test "are normalized, at most 40 characters, and offered back" do
      claim = claim_fixture(character_id: measure_character().id)
      value = claim_value_fixture(claim_id: claim.id, kind: "measure", min: 1, unit: "cm")

      assert {:ok, %{tag: "young leaves", id: tag_id}} =
               Claims.add_tag(scope(), value.id, "  Young \t LEAVES ")

      assert {:error, changeset} = Claims.add_tag(scope(), value.id, String.duplicate("a", 41))
      assert %{tag: [_]} = errors_on(changeset)
      assert "young leaves" in Claims.list_value_tags()

      assert {:ok, _} = Claims.remove_tag(scope(), tag_id)
      assert Claims.get_claim(claim.id).values |> hd() |> Map.fetch!(:tags) == []
    end
  end

  defp claim_attrs(attrs) do
    Map.merge(
      %{
        kind: "trait",
        value_as_written: "x",
        source_id: source_fixture().id,
        species_id: species_fixture().id,
        character_id: character_fixture().id
      },
      Map.new(attrs)
    )
  end

  # A value added as an editor; a relative value may name any species.
  defp add_value(%{claim_id: claim_id} = attrs),
    do:
      Claims.add_value(scope(), claim_id, Map.drop(attrs, [:claim_id, :position]), parents: :any)

  defp value_errors(attrs) do
    assert {:error, changeset} = add_value(attrs)
    errors_on(changeset)
  end
end
