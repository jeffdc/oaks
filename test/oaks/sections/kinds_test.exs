defmodule Oaks.Sections.KindsTest do
  use ExUnit.Case, async: true

  alias Oaks.Sections.Kinds
  alias Oaks.Workbench.Fields

  doctest Kinds

  # The vocabulary's root parts (docs/facts-expansion/section-kinds-plan.md,
  # "Decided"): plant's characters go one by one, the others whole.
  @root_parts ~w(plant bark branch twig bud leaf flower acorn trunk)

  test "the list, in order: the species' kinds, then the taxa's" do
    assert Kinds.keys(:species) ==
             ~w(range growth_habit leaves flowers fruits bark twigs buds hardiness_habitat
                phenology notes)

    assert Kinds.keys(:taxon) == ["overview"]
    assert Kinds.keys() == Kinds.keys(:species) ++ Kinds.keys(:taxon)
    assert Enum.map(Kinds.keys(), &Kinds.order/1) == Enum.to_list(0..11)
    assert Kinds.order("miscellaneous") > Kinds.order("overview")
    assert Kinds.label("growth_habit") == "Growth habit"
    assert Kinds.label("twigs") == "Twigs and branches"
  end

  describe "traits?/2" do
    test "a root part's every part and character belongs to its kind" do
      assert Kinds.traits?("leaves", "leaf")
      assert Kinds.traits?("leaves", "leaf.lobes")
      assert Kinds.traits?("leaves", "leaf.lobes.count")
      assert Kinds.traits?("fruits", "acorn.cup.scales")
      assert Kinds.traits?("twigs", "twig.color")
      assert Kinds.traits?("twigs", "branch.angle")
      assert Kinds.traits?("growth_habit", "trunk.diameter")
      assert Kinds.traits?("buds", "bud.stipules")
      refute Kinds.traits?("leaves", "leafy.thing")
      refute Kinds.traits?("bark", "leaf.length")
    end

    test "plant's characters belong one by one" do
      assert Kinds.traits?("growth_habit", "plant.height")
      assert Kinds.traits?("leaves", "plant.fall-color")
      assert Kinds.traits?("hardiness_habitat", "plant.hardiness-zone")
      assert Kinds.traits?("phenology", "plant.leaf-out-time")
      refute Kinds.traits?("phenology", "plant.height")
      refute Kinds.traits?("growth_habit", "plant")
    end

    test "notes has every trait; range, overview and unknown kinds none" do
      assert Kinds.traits?("notes", "leaf.length")
      assert Kinds.traits?("notes", "plant.anything")
      refute Kinds.traits?("range", "plant.habitat")
      refute Kinds.traits?("overview", "leaf.length")
      refute Kinds.traits?("miscellaneous", "leaf.length")
    end

    test "every root part but plant, and every plant character named, is in one kind besides notes" do
      for part <- @root_parts -- ["plant"] do
        assert [_one] = kinds_of(part), part
      end

      characters =
        for %{traits: %{characters: characters}} <- Kinds.all(),
            character <- characters,
            do: character

      assert characters == Enum.uniq(characters)
      for character <- characters, do: assert([_one] = kinds_of(character), character)
    end
  end

  test "for_field/1 maps every old site field to its kind" do
    for field <- Fields.fields() do
      assert Kinds.get(Kinds.for_field(field)).subject == :species, inspect(field)
    end

    assert Kinds.for_field(:twigs) == "twigs"
    assert Kinds.for_field(:overview) == nil
  end

  # Kinds.for_field/1 goes by the field's name; the workbench places the
  # field's text by Fields' own list. They must agree on where it belongs.
  test "an old site field's kind is the kind of the trait or entry the workbench shows it at" do
    for field <- Fields.fields() do
      shown_at =
        case Fields.place(field) do
          {:entry, key} -> key
          {_trait, key} -> Kinds.for_trait(key)
        end

      assert Kinds.for_field(field) == shown_at, inspect(field)
    end
  end

  defp kinds_of(key),
    do: for(kind <- Kinds.keys(:species), kind != "notes", Kinds.traits?(kind, key), do: kind)
end
