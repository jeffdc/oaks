defmodule Oaks.VocabularyTest do
  use Oaks.DataCase

  import Oaks.AccountsFixtures
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SpeciesFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Repo
  alias Oaks.Vocabulary
  alias Oaks.Vocabulary.{Character, Part, Property, TermMapping}

  doctest Oaks.Vocabulary

  describe "keys" do
    test "are dotted lowercase slugs" do
      for key <- ["leaf", "leaf.lower-surface", "leaf.lower-surface.domatia", "a1.b-2"] do
        assert {:ok, _} =
                 Vocabulary.create_part(%{
                   key: key <> "#{System.unique_integer([:positive])}",
                   name: key,
                   position: 0
                 })
      end

      for key <- ["Leaf", "leaf.", ".leaf", "leaf..surface", "leaf surface", "leaf_surface"] do
        assert {:error, changeset} = Vocabulary.create_part(%{key: key, name: "x", position: 0})
        assert %{key: [_]} = errors_on(changeset)
      end

      assert {:error, changeset} =
               Vocabulary.create_character(%{
                 key: "Bad Key",
                 label: "x",
                 part_id: part_fixture().id,
                 property_id: property_fixture().id
               })

      assert %{key: [_]} = errors_on(changeset)
    end

    test "can't change once set" do
      part = part_fixture()
      changeset = Part.changeset(part, %{key: part.key <> "-renamed", name: "renamed"})
      assert %{key: ["can't be changed once set"]} = errors_on(changeset)

      character = character_fixture()
      changeset = Character.changeset(character, %{key: character.key <> "-x"})
      assert %{key: ["can't be changed once set"]} = errors_on(changeset)

      assert Character.changeset(character, %{label: "relabelled"}).valid?
    end

    test "are unique" do
      part = part_fixture()

      assert {:error, changeset} =
               Vocabulary.create_part(%{key: part.key, name: "other", position: 0})

      assert %{key: ["has already been taken"]} = errors_on(changeset)

      character = character_fixture()

      assert {:error, changeset} =
               Vocabulary.create_character(%{
                 key: character.key,
                 label: "other",
                 part_id: character.part_id,
                 property_id: character.property_id
               })

      assert %{key: ["has already been taken"]} = errors_on(changeset)
    end
  end

  describe "parts" do
    test "are unique by name under one parent, root parts included" do
      n = System.unique_integer([:positive])
      root = part_fixture(name: "root #{n}")

      assert {:error, changeset} =
               Vocabulary.create_part(%{key: "root-again-#{n}", name: "root #{n}", position: 1})

      assert %{name: ["is already a part under this parent"]} = errors_on(changeset)

      bud = part_fixture(name: "bud #{n}")
      cup = part_fixture(name: "cup #{n}")
      part_fixture(name: "scales", parent_id: bud.id)
      part_fixture(name: "scales", parent_id: cup.id)

      assert {:error, changeset} =
               Vocabulary.create_part(%{
                 key: "scales-#{n}",
                 name: "scales",
                 parent_id: cup.id,
                 position: 1
               })

      assert %{name: ["is already a part under this parent"]} = errors_on(changeset)
      assert root.parent_id == nil
    end
  end

  describe "properties" do
    test "only a measure has a unit" do
      assert %Property{unit: "cm"} = property_fixture(kind: "measure", unit: "cm")
      assert %Property{unit: nil} = property_fixture(kind: "count")

      for kind <- ["categorical", "count", "presence"] do
        assert {:error, changeset} =
                 Vocabulary.create_property(%{
                   name: "p#{System.unique_integer()}",
                   kind: kind,
                   unit: "cm"
                 })

        assert %{unit: ["is only for a measure"]} = errors_on(changeset)
      end

      assert {:error, changeset} = Vocabulary.create_property(%{name: "p", kind: "size"})
      assert %{kind: ["is invalid"]} = errors_on(changeset)
    end

    test "the table's CHECKs come back as changeset errors" do
      valid =
        Property.changeset(%Property{}, %{
          name: "checked #{System.unique_integer()}",
          kind: "count"
        })

      assert {:error, changeset} =
               valid |> Ecto.Changeset.force_change(:unit, "cm") |> Repo.insert()

      assert %{unit: ["is invalid"]} = errors_on(changeset)

      assert {:error, changeset} =
               valid |> Ecto.Changeset.force_change(:kind, "size") |> Repo.insert()

      assert %{kind: ["is invalid"]} = errors_on(changeset)
    end

    test "are unique by name" do
      property = property_fixture()

      assert {:error, changeset} =
               Vocabulary.create_property(%{name: property.name, kind: "count"})

      assert %{name: ["has already been taken"]} = errors_on(changeset)
    end
  end

  describe "characters" do
    test "are unique by label on a part, but not by part × property" do
      part = part_fixture()
      vestiture = property_fixture()

      character_fixture(part_id: part.id, property_id: vestiture.id, label: "cup outer vestiture")
      character_fixture(part_id: part.id, property_id: vestiture.id, label: "cup inner vestiture")

      assert {:error, changeset} =
               Vocabulary.create_character(%{
                 key: "dup-#{System.unique_integer([:positive])}",
                 part_id: part.id,
                 property_id: property_fixture().id,
                 label: "cup outer vestiture"
               })

      assert %{label: ["is already a character of this part"]} = errors_on(changeset)

      other_part = part_fixture()
      character_fixture(part_id: other_part.id, label: "cup outer vestiture")
    end

    test "a unit of their own, only on a measure, overrides the property's" do
      length = property_fixture(kind: "measure", unit: "cm")
      bud = character_fixture(property_id: length.id, unit: "mm")
      leaf = character_fixture(property_id: length.id)

      assert Vocabulary.unit(Repo.preload(bud, :property)) == "mm"
      assert Vocabulary.unit(Repo.preload(leaf, :property)) == "cm"
      assert Vocabulary.unit(Repo.preload(character_fixture(), :property)) == nil

      for kind <- ["categorical", "count", "presence"] do
        assert {:error, changeset} =
                 Vocabulary.create_character(%{
                   key: "unit-#{System.unique_integer([:positive])}",
                   label: "x",
                   part_id: part_fixture().id,
                   property_id: property_fixture(kind: kind).id,
                   unit: "mm"
                 })

        assert %{unit: ["is only for a measure"]} = errors_on(changeset)
      end
    end
  end

  describe "terms and mappings" do
    test "a term is unique by name within its property" do
      term = term_fixture()
      term_fixture(name: term.name)

      assert {:error, changeset} =
               Vocabulary.create_term(%{
                 property_id: term.property_id,
                 name: term.name,
                 position: 1
               })

      assert %{name: ["is already a term of this property"]} = errors_on(changeset)
    end

    test "a mapping's term must belong to its property" do
      presence = property_fixture(kind: "presence")
      present = term_fixture(property_id: presence.id, name: "present")
      other = term_fixture()

      assert {:ok, mapping} =
               Vocabulary.create_term_mapping(%{
                 property_id: presence.id,
                 wording: "yes",
                 term_id: present.id
               })

      assert mapping.term_id == present.id

      assert {:error, changeset} =
               Vocabulary.create_term_mapping(%{
                 property_id: presence.id,
                 wording: "seen",
                 term_id: other.id
               })

      assert %{term_id: ["is a term of another property"]} = errors_on(changeset)
    end

    test "a wording maps once per property, whatever its case" do
      presence = property_fixture(kind: "presence")
      present = term_fixture(property_id: presence.id, name: "present")

      {:ok, _} =
        Vocabulary.create_term_mapping(%{
          property_id: presence.id,
          wording: "yes",
          term_id: present.id
        })

      assert {:error, changeset} =
               Vocabulary.create_term_mapping(%{
                 property_id: presence.id,
                 wording: "YES",
                 term_id: present.id
               })

      assert %{wording: ["is already mapped for this property"]} = errors_on(changeset)

      other = property_fixture(kind: "presence")
      other_present = term_fixture(property_id: other.id, name: "present")

      assert {:ok, _} =
               Vocabulary.create_term_mapping(%{
                 property_id: other.id,
                 wording: "yes",
                 term_id: other_present.id
               })
    end
  end

  describe "adding terms from the workbench" do
    test "add_term/3 adds to the property, after its others, and finds a case variant" do
      property = property_fixture()
      term_fixture(property_id: property.id, name: "glabrous", position: 4)
      scope = editor_scope_fixture()

      assert {:ok, %{name: "sparse", position: 5} = sparse} =
               Vocabulary.add_term(scope, property.id, " sparse ")

      assert {:ok, %{id: id}} = Vocabulary.add_term(scope, property.id, "Sparse")
      assert id == sparse.id
      # The same name as the picker's (same_name?/2): spacing and hyphens too.
      assert {:ok, %{id: ^id}} = Vocabulary.add_term(scope, property.id, " SPARSE ")
      {:ok, very} = Vocabulary.add_term(scope, property.id, "very-sparse")
      assert {:ok, %{id: very_id}} = Vocabulary.add_term(scope, property.id, "very  sparse")
      assert very_id == very.id

      assert ["glabrous", "sparse", "very-sparse"] ==
               Enum.map(Vocabulary.list_terms(property.id), & &1.name)

      assert {:error, :unauthorized} = Vocabulary.add_term(nil, property.id, "hairy")
    end

    test "list_terms/1 lists a property's terms alphabetically, ignoring case and the order added" do
      property = property_fixture()

      for {name, i} <- Enum.with_index(["tawny", "Brown", "green", "black"]),
          do: term_fixture(property_id: property.id, name: name, position: i)

      assert ["black", "Brown", "green", "tawny"] ==
               Enum.map(Vocabulary.list_terms(property.id), & &1.name)
    end

    test "match_names/2 finds every word anywhere, the equal one first, then by start" do
      names = [
        "acidic soil",
        "dry upland",
        "dry",
        "moist soil",
        "sandy",
        "dry soil",
        "gray-brown"
      ]

      assert ["dry", "dry upland", "dry soil"] == Vocabulary.match_names(names, " DRY ")
      assert ["acidic soil", "moist soil", "dry soil"] == Vocabulary.match_names(names, "soil")
      assert ["dry soil"] == Vocabulary.match_names(names, "soil dr")
      assert ["dry upland", "sandy"] == Vocabulary.match_names(names, "and")
      assert ["gray-brown"] == Vocabulary.match_names(names, "gray brown")
      assert [] == Vocabulary.match_names(names, "  ")

      property = property_fixture()
      term = term_fixture(property_id: property.id, name: "Glabrous", position: 0)
      assert [term] == Vocabulary.match_names([term], "glab")
    end

    test "similar_names/3 offers close ones, the most alike first, never the equal one" do
      names = ["dry", "dry upland", "acidic soil", "sandy", "dry soil", "rocky"]

      assert ["dry soil", "dry", "dry upland", "acidic soil"] ==
               Vocabulary.similar_names(names, "dry soils")

      assert ["acidic soil", "dry soil"] == Vocabulary.similar_names(names, "soil")
      assert ["rocky"] == Vocabulary.similar_names(names, "rockey")
      assert [] == Vocabulary.similar_names(names, "Sandy")
      assert ["dry soil"] == Vocabulary.similar_names(names, "dry soils", 1)
      assert Vocabulary.same_name?("Well-drained  soil", "well drained soil")
      refute Vocabulary.same_name?("dry soil", "dry soils")
    end
  end

  describe "merging terms" do
    setup do
      habitat = property_fixture()
      character = character_fixture(property_id: habitat.id)

      [acidic, acidic_soil, very] =
        for {name, i} <- [{"acidic", 0}, {"acidic soil", 1}, {"very acidic", 2}],
            do: term_fixture(property_id: habitat.id, name: name, position: i)

      Repo.update!(Ecto.Changeset.change(very, broader_id: acidic.id))

      {:ok, mapping} =
        Vocabulary.create_term_mapping(%{
          property_id: habitat.id,
          wording: "acid",
          term_id: acidic.id
        })

      %{
        scope: editor_scope_fixture(),
        habitat: habitat,
        character: character,
        acidic: acidic,
        acidic_soil: acidic_soil,
        very: very,
        mapping: mapping
      }
    end

    defp term_claim(ctx, terms_and_tags) do
      claim = extracted_claim_fixture(character_id: ctx.character.id)

      for {term, tags} <- terms_and_tags do
        value = claim_value_fixture(claim_id: claim.id, kind: "term", term_id: term.id)

        for tag <- tags, do: {:ok, _} = Oaks.Claims.add_tag(ctx.scope, value.id, tag)
      end

      Oaks.Claims.get_claim(claim.id)
    end

    test "moves values, wordings and narrower terms to the kept term, then deletes the other",
         ctx do
      only = term_claim(ctx, [{ctx.acidic, ["often"]}])
      both = term_claim(ctx, [{ctx.acidic_soil, ["rarely"]}, {ctx.acidic, ["rarely", "locally"]}])

      assert {:ok, merge} = Vocabulary.merge_terms(ctx.scope, ctx.acidic.id, ctx.acidic_soil.id)

      assert %{values_moved: 1, values_merged: 1, mappings: 1, narrower: 1} = merge
      assert merge.old.id == ctx.acidic.id and merge.kept.id == ctx.acidic_soil.id
      assert Vocabulary.get_term(ctx.acidic.id) == nil

      shown = fn claim ->
        for v <- Oaks.Claims.get_claim(claim.id).values,
            do: {v.term_id, v.tags |> Enum.map(& &1.tag) |> Enum.sort()}
      end

      assert [{ctx.acidic_soil.id, ["often"]}] == shown.(only)
      assert [{ctx.acidic_soil.id, ["locally", "rarely"]}] == shown.(both)

      # What the claims say hasn't changed, so neither has whether they were checked.
      assert Oaks.Claims.get_claim(both.id).checked_at == both.checked_at

      assert Repo.reload!(ctx.mapping).term_id == ctx.acidic_soil.id
      assert Repo.reload!(ctx.very).broader_id == ctx.acidic_soil.id
    end

    test "a term narrower than the merged one, kept, has no broader term after", ctx do
      assert {:ok, %{narrower: 0}} = Vocabulary.merge_terms(ctx.scope, ctx.acidic.id, ctx.very.id)
      assert Repo.reload!(ctx.very).broader_id == nil
    end

    test "a kept term narrower at any depth takes the merged one's place, with no cycle", ctx do
      top = term_fixture(property_id: ctx.habitat.id, name: "soil", position: 3)
      Repo.update!(Ecto.Changeset.change(ctx.acidic, broader_id: top.id))
      grandchild = term_fixture(property_id: ctx.habitat.id, name: "pH 4", position: 4)
      Repo.update!(Ecto.Changeset.change(grandchild, broader_id: ctx.very.id))

      # soil > acidic > very acidic > pH 4, and pH 4 is kept.
      assert {:ok, %{narrower: 1}} =
               Vocabulary.merge_terms(ctx.scope, ctx.acidic.id, grandchild.id)

      # soil > pH 4 > very acidic.
      assert Repo.reload!(grandchild).broader_id == top.id
      assert Repo.reload!(ctx.very).broader_id == grandchild.id
    end

    test "the merged name becomes a wording of the kept term, which takes its definition", ctx do
      Repo.update!(Ecto.Changeset.change(ctx.acidic, definition: "pH below 7"))

      assert {:ok, %{wording_added: true, definition_taken: true}} =
               Vocabulary.merge_terms(ctx.scope, ctx.acidic.id, ctx.acidic_soil.id)

      kept = Vocabulary.get_term(ctx.acidic_soil.id)
      assert kept.definition == "pH below 7"

      wordings =
        Repo.all(from m in TermMapping, where: m.term_id == ^kept.id, select: m.wording)

      assert Enum.sort(wordings) == ["acid", "acidic"]

      # A wording the property maps already is left alone, as is a definition.
      {:ok, _} =
        Vocabulary.create_term_mapping(%{
          property_id: ctx.habitat.id,
          wording: "Acidic Soil",
          term_id: ctx.very.id
        })

      Repo.update!(Ecto.Changeset.change(ctx.very, definition: "pH below 5"))

      assert {:ok, %{wording_added: false, definition_taken: false}} =
               Vocabulary.merge_terms(ctx.scope, ctx.acidic_soil.id, ctx.very.id)

      assert Vocabulary.get_term(ctx.very.id).definition == "pH below 5"
    end

    test "is refused into itself, across properties, for a missing term, or without an editor",
         ctx do
      other = term_fixture(property_id: property_fixture().id, name: "acidic")

      assert {:error, "a term can't be merged into itself"} =
               Vocabulary.merge_terms(ctx.scope, ctx.acidic.id, ctx.acidic.id)

      assert {:error, "acidic and acidic are terms of different properties"} =
               Vocabulary.merge_terms(ctx.scope, ctx.acidic.id, other.id)

      assert {:error, "no term has id 0"} = Vocabulary.merge_terms(ctx.scope, 0, ctx.acidic.id)

      assert {:error, :unauthorized} =
               Vocabulary.merge_terms(nil, ctx.acidic.id, ctx.acidic_soil.id)

      assert Vocabulary.get_term(ctx.acidic.id)
    end
  end

  describe "editing parts and characters from the workbench" do
    setup do
      scope = editor_scope_fixture()
      part = part_fixture()
      %{scope: scope, part: part, property: property_fixture()}
    end

    test "a rename changes the name or label, never the key", ctx do
      character = character_fixture(part_id: ctx.part.id)

      assert {:ok, %{name: "inner bark", key: key}} =
               Vocabulary.rename_part(ctx.scope, ctx.part, " inner bark ")

      assert key == ctx.part.key

      assert {:ok, %{label: "inner bark color", key: key}} =
               Vocabulary.rename_character(ctx.scope, character, "inner bark color")

      assert key == character.key
      assert {:error, %{errors: [name: _]}} = Vocabulary.rename_part(ctx.scope, ctx.part, " ")
    end

    test "a stored key refuses a change through the changeset", ctx do
      changeset = Part.changeset(ctx.part, %{key: "renamed"})
      assert {"can't be changed once set", _} = changeset.errors[:key]
    end

    test "add_character/3 derives the key from the label, in its alphabetical place", ctx do
      zest = character_fixture(part_id: ctx.part.id, label: "zest")
      apex = character_fixture(part_id: ctx.part.id, label: "apex")

      assert {:ok, character} =
               Vocabulary.add_character(ctx.scope, ctx.part, %{
                 "property_id" => to_string(ctx.property.id),
                 "label" => "Inner bark colour",
                 "key" => ""
               })

      assert character.key == "#{ctx.part.key}.inner-bark-colour"
      assert character.part_id == ctx.part.id

      node = Enum.find(Vocabulary.tree(), &(&1.part.id == ctx.part.id))
      assert Enum.map(node.characters, & &1.id) == [apex.id, character.id, zest.id]
    end

    test "add_part/3 keys a sub-part by its parent and name, in its alphabetical place", ctx do
      zone = part_fixture(name: "zone", parent_id: ctx.part.id, position: 2)

      assert {:ok, part} = Vocabulary.add_part(ctx.scope, ctx.part, " Upper surface ")
      assert %{name: "Upper surface", position: 3} = part
      assert part.key == "#{ctx.part.key}.upper-surface"
      assert part.parent_id == ctx.part.id

      node = Enum.find(Vocabulary.tree(), &(&1.part.id == ctx.part.id))
      assert Enum.map(node.children, & &1.part.id) == [part.id, zone.id]

      assert {:error, %{errors: [name: _]}} =
               Vocabulary.add_part(ctx.scope, ctx.part, "Upper surface")

      assert {:error, :unauthorized} = Vocabulary.add_part(nil, ctx.part, "lower surface")
    end

    test "add_character/3 keeps an edited key, which must be a valid one", ctx do
      attrs = %{"property_id" => ctx.property.id, "label" => "texture"}

      assert {:ok, %{key: "bark.flaking"}} =
               Vocabulary.add_character(
                 ctx.scope,
                 ctx.part,
                 Map.put(attrs, "key", "bark.flaking")
               )

      assert {:error, %{errors: [key: _]}} =
               Vocabulary.add_character(
                 ctx.scope,
                 ctx.part,
                 Map.put(attrs, "key", "Bark Flaking")
               )

      assert {:error, %{errors: [key: {"has already been taken", _}]}} =
               Vocabulary.add_character(
                 ctx.scope,
                 ctx.part,
                 Map.merge(attrs, %{"label" => "flaking", "key" => "bark.flaking"})
               )
    end

    test "add_character/3 takes a unit only on a measure's", ctx do
      measure = property_fixture(kind: "measure", unit: "cm")

      assert {:ok, %{unit: "mm"}} =
               Vocabulary.add_character(ctx.scope, ctx.part, %{
                 "property_id" => measure.id,
                 "label" => "length",
                 "unit" => "mm"
               })

      assert {:error, %{errors: [unit: {"is only for a measure", _}]}} =
               Vocabulary.add_character(ctx.scope, ctx.part, %{
                 "property_id" => ctx.property.id,
                 "label" => "colour",
                 "unit" => "mm"
               })
    end

    test "a part is deleted only when nothing uses it, and the refusal says what does", ctx do
      child = part_fixture(parent_id: ctx.part.id)
      assert {:error, {:in_use, %{children: 1}}} = Vocabulary.delete_part(ctx.scope, ctx.part)

      character = character_fixture(part_id: child.id)

      assert {:error, {:in_use, %{characters: 1, children: 0}}} =
               Vocabulary.delete_part(ctx.scope, child)

      assert {:ok, _} = Vocabulary.delete_character(ctx.scope, character)

      link = material_link_fixture(species_id: species_fixture().id, part_id: child.id)
      assert {:error, {:in_use, %{material: 1}}} = Vocabulary.delete_part(ctx.scope, child)
      Repo.delete!(link)

      assert {:ok, _} = Vocabulary.delete_part(ctx.scope, child)
      assert {:ok, _} = Vocabulary.delete_part(ctx.scope, ctx.part)
      refute Vocabulary.get_part_by_key(ctx.part.key)
    end

    test "a part or character a source text field is placed at can't be deleted", ctx do
      bark = part_fixture(key: "bark", name: "bark")
      assert %{fields: [:bark]} = Vocabulary.part_usage(bark)
      assert {:error, {:in_use, %{fields: [:bark]}}} = Vocabulary.delete_part(ctx.scope, bark)

      plant = part_fixture(key: "plant", name: "plant")
      habit = character_fixture(part_id: plant.id, key: "plant.growth-form")

      assert {:error, {:in_use, %{fields: [:growth_habit]}}} =
               Vocabulary.delete_character(ctx.scope, habit)
    end

    test "a character is deleted only when no claim or material uses it", ctx do
      character = character_fixture(part_id: ctx.part.id)
      species = species_fixture()
      claim = claim_fixture(species_id: species.id, character_id: character.id)

      assert {:error, {:in_use, %{claims: 1, material: 0}}} =
               Vocabulary.delete_character(ctx.scope, character)

      Repo.delete!(claim)
      link = material_link_fixture(species_id: species.id, character_id: character.id)

      assert {:error, {:in_use, %{claims: 0, material: 1}}} =
               Vocabulary.delete_character(ctx.scope, character)

      Repo.delete!(link)
      assert {:ok, _} = Vocabulary.delete_character(ctx.scope, character)
      refute Vocabulary.get_character_by_key(character.key)
    end

    test "a term is deleted, with its wordings, only when no claim value or narrower term uses it",
         ctx do
      term = term_fixture(property_id: ctx.property.id)
      narrower = term_fixture(property_id: ctx.property.id, broader_id: term.id)
      character = character_fixture(property_id: ctx.property.id)
      claim = claim_fixture(species_id: species_fixture().id, character_id: character.id)
      value = claim_value_fixture(claim_id: claim.id, kind: "term", term_id: term.id)

      {:ok, mapping} =
        Vocabulary.create_term_mapping(%{
          property_id: ctx.property.id,
          wording: "a wording",
          term_id: term.id
        })

      assert {:error, {:in_use, usage}} = Vocabulary.delete_term(ctx.scope, term)
      assert usage == %{claim_values: 1, narrower: 1}

      assert Vocabulary.usage_phrase(Vocabulary.term_usage(term)) ==
               "1 claim value, 1 term mapping and 1 narrower term"

      Repo.delete!(value)
      assert {:ok, _} = Vocabulary.delete_term(ctx.scope, narrower)
      assert {:ok, _} = Vocabulary.delete_term(ctx.scope, term)
      refute Vocabulary.get_term(term.id)
      refute Repo.get(TermMapping, mapping.id)
    end

    test "a property is deleted only when no character or term is on it", ctx do
      character = character_fixture(property_id: ctx.property.id)
      term = term_fixture(property_id: ctx.property.id)

      assert {:error, {:in_use, %{characters: 1, terms: 1}}} =
               Vocabulary.delete_property(ctx.scope, ctx.property)

      assert {:ok, _} = Vocabulary.delete_term(ctx.scope, term)
      assert {:ok, _} = Vocabulary.delete_character(ctx.scope, character)
      assert {:ok, _} = Vocabulary.delete_property(ctx.scope, ctx.property)
      refute Repo.get(Property, ctx.property.id)
    end
  end

  describe "tree/0" do
    test "orders root parts by position and sub-parts by name, with properties" do
      n = System.unique_integer([:positive])
      second = part_fixture(name: "a second #{n}", position: 1_000_001)
      first = part_fixture(name: "z first #{n}", position: 1_000_000)
      zebra = part_fixture(name: "Zebra", parent_id: first.id, position: 0)
      apple = part_fixture(name: "apple", parent_id: first.id, position: 2)
      mango = part_fixture(name: "mango", parent_id: first.id, position: 1)

      roots = Vocabulary.tree()
      mine = Enum.filter(roots, &(&1.part.id in [first.id, second.id]))

      assert Enum.map(mine, & &1.part.id) == [first.id, second.id]
      assert [%{children: children}, %{children: []}] = mine
      assert Enum.map(children, & &1.part.id) == [apple.id, mango.id, zebra.id]

      character = character_fixture(part_id: apple.id)

      [%{children: [%{characters: [found]} | _]}] =
        Enum.filter(Vocabulary.tree(), &(&1.part.id == first.id))

      assert found.id == character.id
      assert %Property{} = found.property
    end

    test "orders a part's characters by label, without the part's name in front" do
      leaf = part_fixture()
      surface = part_fixture(name: "lower surface", parent_id: leaf.id)

      labelled = fn label -> character_fixture(part_id: surface.id, label: label).id end
      sinus = labelled.("sinus depth")
      prefixed_color = labelled.("lower surface: color")
      hair = labelled.("Lower surface hair color")
      awns = labelled.("awns per lower surface")
      color = labelled.("color")

      [%{children: [node]}] = Enum.filter(Vocabulary.tree(), &(&1.part.id == leaf.id))

      # "color" and "lower surface: color" sort alike, so by id.
      assert Enum.map(node.characters, & &1.id) == [awns, prefixed_color, color, hair, sinus]
    end
  end

  describe "finding characters" do
    test "by key, with part and property" do
      character = character_fixture()
      found = Vocabulary.get_character_by_key(character.key)

      assert found.id == character.id
      assert %Part{} = found.part
      assert %Property{} = found.property
      assert Vocabulary.get_character_by_key("no.such-key") == nil
    end

    test "search matches every word in the label or the key, escaping % and _" do
      n = System.unique_integer([:positive])
      leaf = part_fixture(key: "leaf#{n}", name: "leaf")

      surface =
        part_fixture(key: "leaf#{n}.lower-surface", name: "lower surface", parent_id: leaf.id)

      vestiture =
        character_fixture(
          key: "leaf#{n}.lower-surface.vestiture",
          label: "Lower surface: vestiture #{n}",
          part_id: surface.id
        )

      character_fixture(
        key: "leaf#{n}.lower-surface.color",
        label: "lower surface: color #{n}",
        part_id: surface.id
      )

      assert ids("leaf#{n} VESTITURE") == [vestiture.id]
      assert ids("vestiture #{n}") == [vestiture.id]
      assert length(ids("leaf#{n} lower")) == 2
      assert ids("leaf#{n} %") == []
      assert ids("leaf#{n} _") == []
      assert Vocabulary.search_characters("   ") == []
    end
  end

  defp ids(query), do: query |> Vocabulary.search_characters() |> Enum.map(& &1.id)
end
