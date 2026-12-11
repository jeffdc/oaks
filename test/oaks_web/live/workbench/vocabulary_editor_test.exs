defmodule OaksWeb.Workbench.VocabularyEditorTest do
  @moduledoc """
  Parts and characters in the workbench: each change sent as the page
  sends it, then the vocabulary shows it saved, here and in another tab.
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.ClaimsFixtures
  import Oaks.SpeciesFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Vocabulary
  alias OaksWeb.Workbench

  setup :register_and_log_in_user

  setup do
    n = System.unique_integer([:positive])
    bark = part_fixture(key: "bark-#{n}", name: "bark #{n}")
    inner = part_fixture(key: "bark-#{n}.inner", name: "inner #{n}", parent_id: bark.id)
    colour = property_fixture(name: "colour #{n}")
    length = property_fixture(name: "length #{n}", kind: "measure", unit: "cm")

    character =
      character_fixture(
        part_id: inner.id,
        property_id: colour.id,
        key: "bark-#{n}.inner.color",
        label: "inner bark color #{n}"
      )

    %{
      species: species_fixture(),
      bark: bark,
      inner: inner,
      colour: colour,
      length: length,
      character: character
    }
  end

  defp open(conn, species, selection), do: live(conn, to(species, selection))

  defp to(species, selection), do: Workbench.species_path(species.scientific_name, selection)

  describe "a part" do
    test "is renamed, its key kept, and the navigator shows it", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.species, {:part, ctx.inner.key})

      view
      |> form("#part-name-form", %{"name" => "inner bark"})
      |> render_submit()

      assert %{name: "inner bark", key: key} = Vocabulary.get_part_by_key(ctx.inner.key)
      assert key == ctx.inner.key
      assert has_element?(view, "#navigator [aria-current]", "inner bark")
    end

    test "a name already under its parent isn't saved, and says why", %{conn: conn} = ctx do
      part_fixture(name: "outer", parent_id: ctx.bark.id, key: "#{ctx.bark.key}.outer")
      {:ok, view, _html} = open(conn, ctx.species, {:part, ctx.inner.key})

      view
      |> form("#part-name-form", %{"name" => "outer"})
      |> render_submit()

      assert has_element?(
               view,
               "[data-field-error=part_name]",
               "already a part under this parent"
             )

      assert Vocabulary.get_part_by_key(ctx.inner.key).name == ctx.inner.name
    end

    test "is deleted when nothing uses it, and the page moves to its parent",
         %{conn: conn} = ctx do
      outer = part_fixture(name: "outer", parent_id: ctx.bark.id, key: "#{ctx.bark.key}.outer")
      {:ok, view, _html} = open(conn, ctx.species, {:part, outer.key})

      view |> element("button", "Delete the part outer") |> render_click()
      assert has_element?(view, "#confirm-part_delete", "Delete the part outer")

      view |> element("#confirm-part_delete button", "Delete") |> render_click()

      refute Vocabulary.get_part_by_key(outer.key)
      assert_patch(view, to(ctx.species, {:part, ctx.bark.key}))
    end

    test "in use, its confirm names what uses it and offers no Delete", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.species, {:part, ctx.inner.key})

      view |> element("button", "Delete the part") |> render_click()

      assert has_element?(view, "#confirm-part_delete", "Still used by 1 character")
      refute has_element?(view, "#confirm-part_delete button", "Delete")

      # Sent anyway, it is refused with the reason.
      render_click(view, "w:part_delete", %{"part" => ctx.inner.key})
      assert has_element?(view, "[data-field-error=part_delete]", "Still used by 1 character")
      assert Vocabulary.get_part_by_key(ctx.inner.key)
    end
  end

  describe "a part's view" do
    test "shows the part's block open and its material folded", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.species, {:part, ctx.inner.key})

      assert has_element?(view, "section#part-block #part-name-form")
      assert has_element?(view, "details#part-material")
      assert has_element?(view, "#navigator a", "#{ctx.bark.name} › #{ctx.inner.name}")
    end

    test "adds a sub-part and opens it", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.species, {:part, ctx.inner.key})

      view
      |> form("#new-part-form-#{String.replace(ctx.inner.key, ".", "\\.")}", %{"name" => "phloem"})
      |> render_submit()

      assert %{name: "phloem", parent_id: parent} =
               Vocabulary.get_part_by_key("#{ctx.inner.key}.phloem")

      assert parent == ctx.inner.id
      assert_patch(view, to(ctx.species, {:part, "#{ctx.inner.key}.phloem"}))
      assert has_element?(view, "#navigator [aria-current]", "phloem")
    end

    test "a sub-part's name already under the part isn't added, and says why",
         %{conn: conn} = ctx do
      part_fixture(name: "phloem", parent_id: ctx.inner.id, key: "#{ctx.inner.key}.phloem")
      {:ok, view, _html} = open(conn, ctx.species, {:part, ctx.inner.key})

      render_submit(view, "w:part_add", %{"part" => ctx.inner.key, "name" => "phloem"})
      assert has_element?(view, "[data-field-error=new_part]")
    end
  end

  describe "adding a character" do
    test "the key follows the label until edited, then stays", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.species, {:part, ctx.inner.key})
      draft = &render_change(view, "wb:character_draft", %{"new_character" => &1})

      draft.(%{"property_id" => ctx.colour.id, "label" => "Inner bark taste", "key" => ""})
      derived = "#{ctx.inner.key}.inner-bark-taste"
      assert has_element?(view, "#new-character-key[value='#{derived}']")

      draft.(%{"label" => "Inner bark flavour", "key" => derived})
      assert has_element?(view, "#new-character-key[value='#{ctx.inner.key}.inner-bark-flavour']")

      draft.(%{"label" => "Inner bark flavour", "key" => "bark.taste"})
      draft.(%{"label" => "Inner bark smell", "key" => "bark.taste"})
      assert has_element?(view, "#new-character-key[value='bark.taste']")
    end

    test "adds it after the part's others, with the key given", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.species, {:part, ctx.inner.key})
      key = "#{ctx.inner.key}.taste"

      view
      |> form("#new-character-form", %{
        "new_character" => %{"property_id" => ctx.colour.id, "label" => "taste", "key" => key}
      })
      |> render_submit()

      assert %{label: "taste", position: 1} = Vocabulary.get_character_by_key(key)
      assert has_element?(view, "#navigator", "taste")
      assert has_element?(view, "#new-character-label[value='']")
    end

    test "offers a unit only for a measure", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.species, {:part, ctx.inner.key})
      refute has_element?(view, "#new-character-unit")

      render_change(view, "wb:character_draft", %{
        "new_character" => %{"property_id" => to_string(ctx.length.id), "label" => "depth"}
      })

      assert has_element?(view, "#new-character-unit")

      view
      |> form("#new-character-form", %{
        "new_character" => %{
          "property_id" => ctx.length.id,
          "label" => "depth",
          "key" => "",
          "unit" => "mm"
        }
      })
      |> render_submit()

      assert %{unit: "mm"} = Vocabulary.get_character_by_key("#{ctx.inner.key}.depth")
    end

    test "an invalid key is shown under it and nothing is added", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.species, {:part, ctx.inner.key})

      view
      |> form("#new-character-form", %{
        "new_character" => %{"property_id" => ctx.colour.id, "label" => "x", "key" => "Not A Key"}
      })
      |> render_submit()

      assert has_element?(view, "[data-field-error=new_character_key]", "lowercase words")
      refute Vocabulary.get_character_by_key("Not A Key")
    end
  end

  describe "a character" do
    test "is relabelled, its key kept", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.species, {:character, ctx.character.key})

      view
      |> form("#character-label-form", %{"label" => "inner bark colour"})
      |> render_submit()

      assert %{label: "inner bark colour"} = Vocabulary.get_character_by_key(ctx.character.key)
      assert has_element?(view, "#navigator [aria-current]", "inner bark colour")
    end

    test "in no section kind but Notes, is marked; a mapped one isn't", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.species, {:character, ctx.character.key})
      assert has_element?(view, "#character-block summary", "in no section kind; only Notes")

      bark = part_fixture(key: "bark", name: "bark")
      texture = character_fixture(key: "bark.texture", label: "texture", part_id: bark.id)
      {:ok, view, _html} = open(conn, ctx.species, {:character, texture.key})
      assert has_element?(view, "#character-block")
      refute has_element?(view, "#character-unmapped")
    end

    test "with a claim, can't be deleted, and says so", %{conn: conn} = ctx do
      claim_fixture(species_id: ctx.species.id, character_id: ctx.character.id)
      {:ok, view, _html} = open(conn, ctx.species, {:character, ctx.character.key})

      view |> element("button", "Delete the character") |> render_click()
      assert has_element?(view, "#confirm-character_delete", "Still used by 1 claim")
      assert Vocabulary.get_character_by_key(ctx.character.key)
    end

    test "is deleted when nothing uses it, and the page moves to its part", %{conn: conn} = ctx do
      {:ok, view, _html} = open(conn, ctx.species, {:character, ctx.character.key})

      view |> element("button", "Delete the character") |> render_click()
      view |> element("#confirm-character_delete button", "Delete") |> render_click()

      refute Vocabulary.get_character_by_key(ctx.character.key)
      assert_patch(view, to(ctx.species, {:part, ctx.inner.key}))
    end

    test "standing for its part, shows the part's block too", %{conn: conn} = ctx do
      margin = part_fixture(key: "#{ctx.bark.key}.margin", name: "margin", parent_id: ctx.bark.id)
      only = character_fixture(part_id: margin.id, key: "#{margin.key}.shape", label: "margin")
      {:ok, view, _html} = open(conn, ctx.species, {:character, only.key})

      assert has_element?(view, "#character-block")
      assert has_element?(view, "#part-block input[name=part][value='#{margin.key}']")
    end
  end

  test "another tab's navigator reloads after a rename or delete", %{conn: conn} = ctx do
    other = species_fixture()
    {:ok, view, _html} = open(conn, ctx.species, {:part, ctx.inner.key})
    {:ok, tab, _html} = open(conn, other, {:character, ctx.character.key})

    view
    |> form("#part-name-form", %{"name" => "inner bark"})
    |> render_submit()

    assert render(tab) =~ "inner bark"

    view |> element("#navigator a", ctx.character.label) |> render_click()
    view |> element("button", "Delete the character") |> render_click()
    view |> element("#confirm-character_delete button", "Delete") |> render_click()

    assert_patch(tab, to(other, {:part, ctx.inner.key}))
    refute has_element?(tab, "#navigator", ctx.character.label)
  end
end
