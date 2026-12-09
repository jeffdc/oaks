defmodule Oaks.VocabularyTest do
  use Oaks.DataCase

  import Oaks.AccountsFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Repo
  alias Oaks.Vocabulary
  alias Oaks.Vocabulary.{Character, Part, Property}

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
                 position: 0,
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
                 position: 0,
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
                 label: "cup outer vestiture",
                 position: 2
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
                   position: 0,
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
      assert ["glabrous", "sparse"] == Enum.map(Vocabulary.list_terms(property.id), & &1.name)

      assert {:error, :unauthorized} = Vocabulary.add_term(nil, property.id, "hairy")
    end
  end

  describe "tree/0" do
    test "orders parts and characters by position, with properties" do
      n = System.unique_integer([:positive])
      second = part_fixture(name: "second #{n}", position: 1_000_001)
      first = part_fixture(name: "first #{n}", position: 1_000_000)
      later_child = part_fixture(name: "later", parent_id: first.id, position: 1)
      earlier_child = part_fixture(name: "earlier", parent_id: first.id, position: 0)

      b = character_fixture(part_id: earlier_child.id, position: 1)
      a = character_fixture(part_id: earlier_child.id, position: 0)

      roots = Vocabulary.tree()
      mine = Enum.filter(roots, &(&1.part.id in [first.id, second.id]))

      assert Enum.map(mine, & &1.part.id) == [first.id, second.id]
      assert [%{children: [child, _]}, %{children: []}] = mine
      assert Enum.map(hd(mine).children, & &1.part.id) == [earlier_child.id, later_child.id]
      assert Enum.map(child.characters, & &1.id) == [a.id, b.id]
      assert %Property{} = hd(child.characters).property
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
