defmodule Oaks.Species.NameTest do
  @moduledoc """
  Tests for name rows and the editing text, and for rename keeping the old
  name as a synonym. Each test builds a small world: ×bebbiana has parents
  alba × macrocarpa. Names carry a unique suffix.
  """
  use Oaks.DataCase

  import Oaks.AccountsFixtures, only: [editor_scope_fixture: 0]

  import Oaks.SpeciesFixtures

  alias Oaks.Species
  alias Oaks.Species.Name

  doctest Oaks.Species.Name

  setup do
    n = System.unique_integer([:positive])
    alba = "alba#{n}"
    macrocarpa = "macrocarpa#{n}"

    alba_species = species_fixture(scientific_name: alba)
    macrocarpa_species = species_fixture(scientific_name: macrocarpa)

    bebbiana =
      hybrid_fixture(
        scientific_name: "×bebbiana#{n}",
        parent1_id: alba_species.id,
        parent2_id: macrocarpa_species.id
      )

    %{
      n: n,
      alba: alba,
      alba_species: alba_species,
      macrocarpa_species: macrocarpa_species,
      bebbiana: bebbiana.scientific_name,
      bebbiana_species: bebbiana,
      rubra: species_fixture(scientific_name: "rubra#{n}").scientific_name
    }
  end

  describe "parse_text/1" do
    test "takes a comma-separated list or a JSON array, dropping blanks" do
      assert Name.parse_text(" alba, rubra ,, ") == {:ok, ["alba", "rubra"]}
      assert Name.parse_text(~s(["alba", "rubra"])) == {:ok, ["alba", "rubra"]}
      assert Name.parse_text("") == {:ok, []}
      assert Name.parse_text(nil) == {:ok, []}
    end

    test "refuses anything that is not a name" do
      assert Name.parse_text(~s([{"name": "alba"}])) == {:error, "must contain only names"}
      assert Name.parse_text("[") == {:error, "must be a JSON array or a comma-separated list"}
    end

    test "drops a repeat rather than breaking the unique index" do
      assert Name.parse_text("alba, alba") == {:ok, ["alba"]}
    end
  end

  describe "changeset/2" do
    test "a nil name is a required-field error, not a crash" do
      changeset =
        Name.changeset(%Name{}, %{species_id: 1, kind: "synonym", name: nil, position: 0})

      refute changeset.valid?
      assert changeset.errors[:name]
    end
  end

  describe "renaming a species" do
    test "changes only its own row and keeps the old name as a synonym", ctx do
      new_name = "alba-renamed#{ctx.n}"

      {:ok, renamed} =
        Species.update_species(editor_scope_fixture(), Species.get_species_by_name(ctx.alba), %{
          "scientific_name" => new_name
        })

      assert renamed.scientific_name == new_name
      assert ctx.alba in Species.synonyms(renamed)
      assert Species.find_synonym(ctx.alba).scientific_name == new_name
      # The hybrid's parent key still points at this row.
      assert Species.get_species_by_name(ctx.bebbiana).parent1_id == renamed.id
    end

    test "adds the old name once, when it is already a synonym", ctx do
      alba = Species.get_species_by_name(ctx.alba)
      {:ok, _} = Species.replace_synonyms(editor_scope_fixture(), alba, [ctx.alba])

      {:ok, renamed} =
        Species.update_species(editor_scope_fixture(), Species.get_species_by_name(ctx.alba), %{
          "scientific_name" => "alba-x#{ctx.n}"
        })

      assert Species.synonyms(renamed) == [ctx.alba]
    end

    test "leaves a hybrid's own parent keys alone when the hybrid is renamed", ctx do
      new_name = "× bebbiana-x#{ctx.n}"

      {:ok, renamed} =
        Species.update_species(
          editor_scope_fixture(),
          Species.get_species_by_name(ctx.bebbiana),
          %{
            "scientific_name" => new_name
          }
        )

      assert renamed.parent1_id == ctx.alba_species.id
      assert renamed.parent2_id == ctx.macrocarpa_species.id
      assert ctx.bebbiana in Species.synonyms(renamed)
    end

    test "a failed rename changes nothing", ctx do
      alba = Species.get_species_by_name(ctx.alba)

      assert {:error, changeset} =
               Species.update_species(editor_scope_fixture(), alba, %{
                 "scientific_name" => ctx.rubra
               })

      assert changeset.errors[:scientific_name]
      assert Species.get_species_by_name(ctx.bebbiana).parent1_id == ctx.alba_species.id
    end

    test "edits that keep the name don't touch the synonyms", ctx do
      alba = Species.get_species_by_name(ctx.alba)
      {:ok, updated} = Species.update_species(editor_scope_fixture(), alba, %{"author" => "L."})

      assert Species.synonyms(updated) == Species.synonyms(alba)
      assert updated.parent1_id == nil
    end
  end

  describe "editing text" do
    test "round-trips synonyms through the species form" do
      species = species_fixture(synonyms: ["alba var. repanda", "alba var. alba"])

      form = Species.change_species(Species.get_species_with_parents(species.scientific_name))

      assert {:ok, ["alba var. repanda", "alba var. alba"]} = Name.parse_text(form.data.synonyms)
    end

    test "replaces a species' synonyms from the editor's text" do
      species = species_fixture(synonyms: ["old one"])

      {:ok, updated} =
        Species.update_species(
          editor_scope_fixture(),
          Species.get_species_with_parents(species.scientific_name),
          %{
            "synonyms" => "new one, newer one"
          }
        )

      assert Species.synonyms(updated) == ["new one", "newer one"]
    end

    test "a failed replacement leaves the names in place" do
      species = species_fixture(synonyms: ["keep me"])
      species = Species.get_species_with_parents(species.scientific_name)

      assert {:error, _changeset} =
               Species.replace_synonyms(editor_scope_fixture(), species, ["repeat", "repeat"])

      assert Species.synonyms(species.id) == ["keep me"]
    end

    test "shows JsonList's visible error for bad input" do
      species = species_fixture()

      changeset =
        Species.change_species(species, %{"synonyms" => ~s([{"name": "x"}])})

      refute changeset.valid?
      assert changeset.errors[:synonyms] == {"must contain only names", []}
    end
  end
end
