defmodule OaksWeb.Workbench.TraitEditorTest do
  @moduledoc """
  The trait editor and the context panel's writing: each change sent as
  the page sends it, then a fresh mount shows it saved.
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.CitationsFixtures
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Citations
  alias Oaks.Claims
  alias Oaks.Vocabulary
  alias OaksWeb.Workbench
  alias OaksWeb.Workbench.Keys
  alias OaksWeb.Workbench.Writes

  # An astral character and a combining accent before the passage, so the
  # browser's offset (UTF-16) and the stored one (codepoints) differ.
  @text "Leaf 🌳 vs. café: tufts of hair in the vein axils."

  setup :register_and_log_in_user

  setup do
    oak_compendium_fixture()
    leaf = part_fixture(key: "leaf", name: "leaf", position: 0)
    vestiture = property_fixture(name: "vestiture")

    [glabrous, hairy] =
      for {name, i} <- [{"glabrous", 0}, {"hairy", 1}],
          do: term_fixture(property_id: vestiture.id, name: name, position: i)

    hairs =
      character_fixture(
        key: "leaf.vestiture",
        label: "vestiture",
        part_id: leaf.id,
        property_id: vestiture.id
      )

    presence = property_fixture(name: "presence", kind: "presence")
    present = term_fixture(property_id: presence.id, name: "present", position: 0)
    term_fixture(property_id: presence.id, name: "absent", position: 1)

    domatia =
      character_fixture(
        key: "leaf.domatia",
        label: "domatia",
        part_id: leaf.id,
        property_id: presence.id
      )

    length =
      character_fixture(
        key: "leaf.length",
        label: "length",
        part_id: leaf.id,
        property_id: property_fixture(name: "length", kind: "measure", unit: "cm").id
      )

    species = species_fixture()
    flora = source_fixture(name: "Flora #{System.unique_integer([:positive])}", kind: "flora")
    species_source_fixture(species, flora, leaves: "Leaves glabrous above, tufted below.")

    flora_claim =
      claim_fixture(
        source_id: flora.id,
        species_id: species.id,
        character_id: hairs.id,
        value_as_written: "hairy"
      )

    claim_value_fixture(claim_id: flora_claim.id, kind: "term", term_id: hairy.id)

    material = material_fixture(text: @text, inat_observation_id: 4242)

    material_link_fixture(
      material_id: material.id,
      species_id: species.id,
      character_id: hairs.id
    )

    %{
      species: species,
      hairs: hairs,
      domatia: domatia,
      length: length,
      glabrous: glabrous,
      hairy: hairy,
      present: present,
      vestiture: vestiture,
      flora: flora,
      flora_claim: flora_claim,
      material: material
    }
  end

  defp open(ctx, key),
    do: live(ctx.conn, Workbench.species_path(ctx.species.scientific_name, {:character, key}))

  defp conclusion(ctx, character), do: Claims.get_conclusion(ctx.species.id, character.id)

  # The ids of the context panel's claim groups and new claim form, whose
  # open or shut the browser keeps.
  defp fold_ids(view) do
    view
    |> element("#context-panel")
    |> render()
    |> then(&Regex.scan(~r/<details[^>]* id="((?:source-claims|oc-claims|new-claim)[^"]*)"/, &1))
    |> Enum.map(fn [_, id] -> id end)
  end

  describe "the editor" do
    test "opens for a character, with nothing yet, and not for a part", ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")

      assert has_element?(view, ~s|#trait-editor[data-cite-target="character:leaf.vestiture"]|)
      assert has_element?(view, "#saved-state", "nothing yet")
      assert has_element?(view, "#no-citation")

      {:ok, part, _html} =
        live(ctx.conn, Workbench.species_path(ctx.species.scientific_name, {:part, "leaf"}))

      refute has_element?(part, "#trait-editor")
    end

    test "a note and how sure save, and the first makes the conclusion", ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")

      view
      |> form("#conclusion-note", %{"note" => "Checked on 12 trees."})
      |> render_change(%{"target" => "character:leaf.vestiture"})

      assert %{note: "Checked on 12 trees."} = claim = conclusion(ctx, ctx.hairs)
      assert has_element?(view, "#saved-state", "saved")
      assert has_element?(view, ~s|#trait-editor[data-cite-target="claim:#{claim.id}"]|)

      view
      |> form("#conclusion-certainty", %{"certainty" => "2"})
      |> render_change(%{"target" => "claim:#{claim.id}"})

      {:ok, fresh, _html} = open(ctx, "leaf.vestiture")
      assert render(fresh) =~ "Checked on 12 trees."
      assert has_element?(fresh, ~s|#conclusion-certainty option[selected][value="2"]|)
    end

    test "a term picked, and a new one added to the property's terms", ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")

      view |> form(~s|form[phx-submit="w:term"]|, %{"term" => "Glabrous"}) |> render_submit()
      assert [%{term_id: id}] = conclusion(ctx, ctx.hairs).values
      assert id == ctx.glabrous.id

      view |> form(~s|form[phx-submit="w:term"]|, %{"term" => "sparse"}) |> render_submit()
      assert has_element?(view, "#term-offer", "Add 'sparse' to vestiture's terms")
      view |> element("#term-offer button", "Add 'sparse'") |> render_click()

      assert "sparse" in Enum.map(Vocabulary.list_terms(ctx.vestiture.id), & &1.name)
      {:ok, fresh, _html} = open(ctx, "leaf.vestiture")
      assert has_element?(fresh, "#trait-editor [data-value]", "glabrous")
      assert has_element?(fresh, "#trait-editor [data-value]", "sparse")
    end

    test "a presence's terms are buttons, one chosen", ctx do
      {:ok, view, _html} = open(ctx, "leaf.domatia")

      view
      |> element(~s|#trait-editor button[phx-value-term_id="#{ctx.present.id}"]|)
      |> render_click()

      assert [%{term_id: id}] = conclusion(ctx, ctx.domatia).values
      assert id == ctx.present.id
      assert has_element?(view, ~s|button[aria-pressed="true"]|, "present")
    end

    test "a measure saves in the character's unit, an invalid one shows why and saves nothing",
         ctx do
      {:ok, view, _html} = open(ctx, "leaf.length")

      view
      |> form(~s|form[phx-change="w:measure"]|, %{"text" => "3–"})
      |> render_change(%{"target" => "character:leaf.length"})

      assert has_element?(view, ~s|[data-field-error="measure"]|, "isn't a measure")
      assert conclusion(ctx, ctx.length) == nil

      view
      |> form(~s|form[phx-change="w:measure"]|, %{"text" => "(2)3–4(5)"})
      |> render_change(%{"target" => "character:leaf.length"})

      assert [%{abs_min: 2.0, min: 3.0, max: 4.0, abs_max: 5.0, unit: "cm"}] =
               conclusion(ctx, ctx.length).values

      assert has_element?(view, "[data-measure-parse]", "abs min 2 · 3–4 · abs max 5 cm")
      # The first write makes the conclusion; the field keeps its id (and
      # so the browser keeps its focus).
      assert has_element?(view, ~s|form[id="measure-conclusion-leaf.length"]|)
      refute has_element?(view, ~s|[data-field-error="measure"]|)
    end

    test "a value's tags are added normalized and removed", ctx do
      claim = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.hairs.id)
      value = claim_value_fixture(claim_id: claim.id, kind: "term", term_id: ctx.glabrous.id)
      {:ok, view, _html} = open(ctx, "leaf.vestiture")

      render_hook(view, "w:tag_add", %{"value_id" => value.id, "tag" => "Young  Leaves"})
      assert has_element?(view, "#trait-editor [data-tag]", "young leaves")

      [tag] = hd(conclusion(ctx, ctx.hairs).values).tags
      view |> element(~s|button[phx-value-tag="#{tag.id}"]|) |> render_click()
      refute has_element?(view, "#trait-editor [data-tag]")
    end

    test "another species' value isn't tagged", ctx do
      claim = claim_fixture(character_id: ctx.hairs.id)
      value = claim_value_fixture(claim_id: claim.id, kind: "term", term_id: ctx.hairy.id)
      {:ok, view, _html} = open(ctx, "leaf.vestiture")

      render_hook(view, "w:tag_add", %{"value_id" => value.id, "tag" => "young leaves"})

      assert [%{tags: []}] = Claims.get_claim(claim.id).values
    end

    test "the term picker filters as typed; arrows and Enter pick the highlighted, even closed",
         ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      picker = "#term-picker-conclusion-leaf\\.vestiture"
      input = "term-input-conclusion-leaf.vestiture"

      view |> form(picker, %{"term" => "AIR"}) |> render_change()
      assert has_element?(view, ~s|[role="option"][aria-selected="true"]|, "hairy")
      refute has_element?(view, ~s|[role="option"]|, "glabrous")

      view |> form(picker, %{"term" => "a"}) |> render_change()
      assert has_element?(view, ~s|[role="option"][aria-selected="true"]|, "glabrous")
      assert has_element?(view, ~s|[role="option"]|, "Add 'a' as a new term…")

      # A move sent before the picker shows what it was typed after is dropped.
      render_hook(view, "wb:pick_move", %{"picker" => input, "by" => 1, "query" => "ai"})
      assert has_element?(view, ~s|[role="option"][aria-selected="true"]|, "glabrous")

      render_hook(view, "wb:pick_move", %{"picker" => input, "by" => 1, "query" => "a "})
      assert has_element?(view, ~s|[role="option"][aria-selected="true"]|, "hairy")

      assert has_element?(
               view,
               ~s|[id="#{input}"][aria-expanded="true"][aria-activedescendant="#{input}-option-1"]|
             )

      assert has_element?(view, ~s|[id="#{input}-option-1"][aria-selected="true"]|)

      # Esc: the options hide, the highlight stays for Enter.
      render_hook(view, "wb:pick_close", %{"picker" => input})
      refute has_element?(view, ~s|[role="listbox"]|)
      view |> form(picker, %{"term" => "a"}) |> render_submit()
      assert [%{term_id: id}] = conclusion(ctx, ctx.hairs).values
      assert id == ctx.hairy.id
      refute has_element?(view, ~s|[role="listbox"]|)
      refute has_element?(view, ~s|[data-picker-input][value]|)
      # The page can't empty a focused input: the hook does.
      assert_push_event(view, "picker:clear", %{id: ^input})

      assert has_element?(
               view,
               ~s|[id="#{input}"][aria-expanded="false"]:not([aria-activedescendant])|
             )
    end

    test "an option clicked sends itself, whatever the options are by then", ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      picker = "#term-picker-conclusion-leaf\\.vestiture"
      input = "term-input-conclusion-leaf.vestiture"

      view |> form(picker, %{"term" => "a"}) |> render_change()
      view |> element(~s|[role="option"]|, "Add 'a' as a new term") |> render_click()
      assert has_element?(view, "#term-offer", "Add 'a'")
      assert conclusion(ctx, ctx.hairs) == nil

      view |> form(picker, %{"term" => "a"}) |> render_change()
      view |> element(~s|[role="option"]|, "hairy") |> render_click()
      assert [%{term_id: id}] = conclusion(ctx, ctx.hairs).values
      assert id == ctx.hairy.id
      assert_push_event(view, "picker:clear", %{id: ^input})
    end

    test "leaving the input drops the query its debounce flushes until it is focused", ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      picker = "#term-picker-conclusion-leaf\\.vestiture"
      input = "term-input-conclusion-leaf.vestiture"

      render_hook(view, "wb:pick_close", %{"picker" => input, "blur" => true})
      view |> form(picker, %{"term" => "hai"}) |> render_change()
      refute has_element?(view, ~s|[role="listbox"]|)

      render_hook(view, "wb:pick_focus", %{"picker" => input})
      view |> form(picker, %{"term" => "hai"}) |> render_change()
      assert has_element?(view, ~s|[role="option"]|, "hairy")

      # Any other picker event is ignored.
      render_hook(view, "wb:pick_nothing", %{})
      assert has_element?(view, ~s|[role="option"]|, "hairy")
    end

    test "an empty term picker lists all the terms not chosen; Enter picks only while open",
         ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      picker = "#term-picker-conclusion-leaf\\.vestiture"
      input = "term-input-conclusion-leaf.vestiture"

      view |> form(picker, %{"term" => ""}) |> render_change()
      assert has_element?(view, ~s|[role="option"][aria-selected="true"]|, "glabrous")
      assert has_element?(view, ~s|[role="option"]|, "hairy")
      refute has_element?(view, ~s|[role="option"]|, "Add")

      # Closed, Enter in the empty field picks nothing unseen.
      render_hook(view, "wb:pick_close", %{"picker" => input})
      view |> form(picker, %{"term" => ""}) |> render_submit()
      assert conclusion(ctx, ctx.hairs) == nil

      view |> form(picker, %{"term" => ""}) |> render_change()
      render_hook(view, "wb:pick_move", %{"picker" => input, "by" => 1, "query" => ""})
      view |> form(picker, %{"term" => ""}) |> render_submit()
      assert [%{term_id: id}] = conclusion(ctx, ctx.hairs).values
      assert id == ctx.hairy.id

      # A chosen term isn't listed again.
      view |> form(picker, %{"term" => ""}) |> render_change()
      assert has_element?(view, ~s|[role="option"]|, "glabrous")
      refute has_element?(view, ~s|[role="option"]|, "hairy")
    end

    test "an empty tag picker lists nothing", ctx do
      claim = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.hairs.id)
      value = claim_value_fixture(claim_id: claim.id, kind: "term", term_id: ctx.glabrous.id)
      {:ok, _} = Claims.add_tag(Oaks.AccountsFixtures.editor_scope_fixture(), value.id, "shade")
      {:ok, view, _html} = open(ctx, "leaf.vestiture")

      view |> form("#tag-picker-#{value.id}", %{"tag" => ""}) |> render_change()
      refute has_element?(view, ~s|[role="listbox"]|)
    end

    test "a new term is offered, never added by Enter, with the close ones to pick first", ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      picker = "#term-picker-conclusion-leaf\\.vestiture"
      input = "term-input-conclusion-leaf.vestiture"

      view |> form(picker, %{"term" => "glabrouss"}) |> render_change()
      assert has_element?(view, ~s|[role="option"][aria-selected="true"]|, "Add 'glabrouss'")

      view |> form(picker, %{"term" => "glabrouss"}) |> render_submit()
      assert conclusion(ctx, ctx.hairs) == nil
      assert has_element?(view, ~s|[data-picker-input][value="glabrouss"]|)
      assert has_element?(view, "#term-offer", "Add 'glabrouss' anyway to vestiture's terms")

      # A second Enter offers it again.
      view |> form(picker, %{"term" => "glabrouss"}) |> render_submit()
      assert has_element?(view, "#term-offer", "Add 'glabrouss' anyway")
      refute has_element?(view, ~s|[data-field-error="term"]|)

      view
      |> element(~s|#term-offer button[phx-click="w:term_pick"]|, "glabrous")
      |> render_click()

      assert [%{term_id: id}] = conclusion(ctx, ctx.hairs).values
      assert id == ctx.glabrous.id
      assert ["glabrous", "hairy"] == Enum.map(Vocabulary.list_terms(ctx.vestiture.id), & &1.name)
      refute has_element?(view, "#term-offer")

      assert_push_event(view, "picker:clear", %{id: ^input})
      view |> form(picker, %{"term" => "glabrouss"}) |> render_submit()
      view |> element("#term-offer button", "Cancel") |> render_click()
      refute has_element?(view, "#term-offer")
    end

    test "a term the claim has isn't offered, and picking it again changes nothing", ctx do
      claim = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.hairs.id)
      claim_value_fixture(claim_id: claim.id, kind: "term", term_id: ctx.hairy.id)
      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      picker = "#term-picker-conclusion-leaf\\.vestiture"

      view |> form(picker, %{"term" => "hairy"}) |> render_change()
      refute has_element?(view, ~s|[role="option"]|, "hairy")
      refute has_element?(view, ~s|[role="option"]|, "Add 'hairy'")

      view |> form(picker, %{"term" => "hairy"}) |> render_submit()

      render_hook(view, "w:term_pick", %{
        "target" => "claim:#{claim.id}",
        "term_id" => to_string(ctx.hairy.id)
      })

      assert [%{term_id: id}] = conclusion(ctx, ctx.hairs).values
      assert id == ctx.hairy.id
      refute render(view) =~ "not saved"
    end

    test "a write's error is gone once another trait is open", ctx do
      {:ok, view, _html} = open(ctx, "leaf.length")

      view
      |> form(~s|form[phx-change="w:measure"]|, %{"text" => "3–"})
      |> render_change(%{"target" => "character:leaf.length"})

      assert render(view) =~ "not saved"

      render_patch(
        view,
        Workbench.species_path(ctx.species.scientific_name, {:character, "leaf.vestiture"})
      )

      refute render(view) =~ "not saved"
    end

    test "the tag picker picks an existing tag, and offers a new one close to one", ctx do
      claim = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.hairs.id)
      value = claim_value_fixture(claim_id: claim.id, kind: "term", term_id: ctx.glabrous.id)

      other =
        claim_value_fixture(claim_id: ctx.flora_claim.id, kind: "term", term_id: ctx.glabrous.id)

      {:ok, _} =
        Claims.add_tag(Oaks.AccountsFixtures.editor_scope_fixture(), other.id, "zigzaggy")

      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      picker = "#tag-picker-#{value.id}"

      view |> form(picker, %{"tag" => "zig"}) |> render_change()
      assert has_element?(view, ~s|[role="option"][aria-selected="true"]|, "zigzaggy")
      view |> form(picker, %{"tag" => "zig"}) |> render_submit()
      assert has_element?(view, "#trait-editor [data-tag]", "zigzaggy")

      view |> form(picker, %{"tag" => "zigzagy"}) |> render_submit()
      assert has_element?(view, "#tag-offer", "Add the tag 'zigzagy' anyway")
      view |> form(picker, %{"tag" => "zigzagy"}) |> render_submit()
      assert has_element?(view, "#tag-offer", "Add the tag 'zigzagy' anyway")
      view |> element("#tag-offer button", "Add the tag") |> render_click()
      assert has_element?(view, "#trait-editor [data-tag]", "zigzagy")

      view |> form(picker, %{"tag" => "Young  Leaves"}) |> render_submit()
      assert has_element?(view, "#trait-editor [data-tag]", "young leaves")
    end

    test "a hybrid's value relative to its parents, and back to stated after a confirm", ctx do
      [p1, p2] = [species_fixture(), species_fixture()]
      hybrid = hybrid_fixture(parent1_id: p1.id, parent2_id: p2.id)

      {:ok, view, _html} =
        live(
          ctx.conn,
          Workbench.species_path(hybrid.scientific_name, {:character, "leaf.length"})
        )

      view
      |> element("[data-relative-choice] button", "like Q. #{p1.scientific_name}")
      |> render_click()

      assert [%{relation: "like_parent", relative_to_id: id}] =
               Claims.get_conclusion(hybrid.id, ctx.length.id).values

      assert id == p1.id
      refute has_element?(view, ~s|form[phx-change="w:measure"]|)

      view |> element("[data-relative-choice] button", "state it") |> render_click()
      view |> element("#confirm-stated button", "Remove") |> render_click()
      assert Claims.get_conclusion(hybrid.id, ctx.length.id).values == []
      assert has_element?(view, ~s|form[phx-change="w:measure"]|)
    end
  end

  describe "citing" do
    test "a passage selected with c is stored in codepoints, whatever the browser's offset",
         ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      quote = "tufts of hair"
      [before, _] = String.split(@text, quote, parts: 2)
      codepoints = length(String.codepoints(before))

      # The browser counts UTF-16 units: the tree counts twice.
      render_hook(view, "w:cite", %{
        "target" => "character:leaf.vestiture",
        "cited" => "material:#{ctx.material.id}",
        "quote" => quote,
        "hint" => codepoints + 1
      })

      claim = conclusion(ctx, ctx.hairs)

      assert [%{span_start: ^codepoints, quote: ^quote}] =
               Citations.list_for(%{claims: [claim.id], sections: []})[{:claim, claim.id}]

      assert has_element?(view, "#trait-editor [data-citation]", "“tufts of hair”")
    end

    test "the material card's text is exactly the material's text", ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")

      html =
        view |> element(~s|#material-here [data-material-text="#{ctx.material.id}"]|) |> render()

      [_, inner] = Regex.run(~r/^<p[^>]*>(.*)<\/p>$/s, html)
      assert Phoenix.HTML.html_escape(@text) |> Phoenix.HTML.safe_to_string() == inner
    end

    test "from the cite picker: a claim, a material and an observation; a chip removes it", ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      render_hook(view, "wb:cite_picker", %{})
      view |> form("#cite-picker form", %{"q" => "hairy"}) |> render_change()
      view |> element("#cite-picker [data-cite-result]", "hairy") |> render_click()
      refute has_element?(view, "#cite-picker")

      render_hook(view, "wb:cite_picker", %{})

      view
      |> form("#cite-picker form", %{"q" => "https://www.inaturalist.org/observations/987"})
      |> render_change()

      view |> element("#cite-picker [data-cite-result]", "observation 987") |> render_click()

      assert has_element?(view, "#trait-editor [data-citation]", "observation 987")
      assert has_element?(view, "#trait-editor [data-citation]", ctx.flora.name)

      [first | _] =
        Citations.list_for(%{claims: [conclusion(ctx, ctx.hairs).id], sections: []})
        |> Map.values()
        |> hd()

      view |> element(~s|button[phx-value-citation="#{first.id}"]|) |> render_click()
      refute has_element?(view, ~s|[data-citation="#{first.id}"]|)
    end

    test "use copies a source claim's values into the conclusion and cites it", ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")

      view
      |> element(~s|button[phx-click="w:use"][phx-value-claim="#{ctx.flora_claim.id}"]|)
      |> render_click()

      assert [%{term_id: id}] = conclusion(ctx, ctx.hairs).values
      assert id == ctx.hairy.id
      assert Citations.cited?({:claim, ctx.flora_claim.id})
      assert has_element?(view, "#trait-editor [data-value]", "hairy")
    end
  end

  describe "deleting" do
    test "asks inline, naming what cites the conclusion; Keep keeps it", ctx do
      claim = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.hairs.id)
      claim_value_fixture(claim_id: claim.id, kind: "term", term_id: ctx.glabrous.id)
      citer = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.domatia.id)
      citation_fixture(claim_id: citer.id, cited_claim_id: claim.id)
      {:ok, view, _html} = open(ctx, "leaf.vestiture")

      view |> element("#trait-editor button", "Delete this conclusion") |> render_click()
      assert has_element?(view, "#confirm-delete", "1 values and")
      assert has_element?(view, "#confirm-delete", "the conclusion on domatia")

      view |> element("#confirm-delete button", "Keep") |> render_click()
      refute has_element?(view, "#confirm-delete")

      view |> element("#trait-editor button", "Delete this conclusion") |> render_click()
      view |> element("#confirm-delete button", "Delete") |> render_click()
      assert conclusion(ctx, ctx.hairs) == nil
      refute Citations.cited?({:claim, claim.id})
    end
  end

  describe "sources' claims" do
    test "are edited in place: words, stated date and values; a bad date says why", ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")

      view
      |> element(~s|button[phx-click="wb:edit_claim"][phx-value-claim="#{ctx.flora_claim.id}"]|)
      |> render_click()

      view
      |> form("#claim-fields-#{ctx.flora_claim.id}", %{
        "claim_form" => %{"value_as_written" => "hairy below", "stated" => "1897-05"}
      })
      |> render_change()

      assert %{value_as_written: "hairy below", stated_precision: :month} =
               Claims.get_claim(ctx.flora_claim.id)

      view
      |> form("#claim-fields-#{ctx.flora_claim.id}", %{"claim_form" => %{"stated" => "May 1897"}})
      |> render_change()

      assert has_element?(view, ~s|[data-field-error="stated"]|)

      view
      |> form("#claim-form-#{ctx.flora_claim.id} form[phx-submit=\"w:term\"]", %{
        "term" => "glabrous"
      })
      |> render_submit()

      assert [_, _] = Claims.get_claim(ctx.flora_claim.id).values
    end

    test "their groups keep their ids through a write, and the browser keeps them open", ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      group = ~s|#context-panel [data-claim-group="hairy"]|
      html = view |> element(group) |> render()
      [_, id] = Regex.run(~r/^<details[^>]* id="([^"]+)"/, html)
      assert html =~ "ignore_attrs"

      view |> form(~s|form[phx-submit="w:term"]|, %{"term" => "glabrous"}) |> render_submit()

      view
      |> element(~s|button[phx-click="wb:edit_claim"][phx-value-claim="#{ctx.flora_claim.id}"]|)
      |> render_click()

      assert has_element?(
               view,
               ~s|[id="#{id}"][data-claim-group="hairy"] #claim-form-#{ctx.flora_claim.id}|
             )
    end

    test "another character's groups and new claim form are its own, so none opens there",
         ctx do
      leaf = Vocabulary.get_character_by_key("leaf.vestiture")

      underside =
        character_fixture(
          key: "leaf.underside",
          label: "underside",
          part_id: leaf.part_id,
          property_id: ctx.vestiture.id
        )

      claim =
        claim_fixture(
          source_id: ctx.flora.id,
          species_id: ctx.species.id,
          character_id: underside.id,
          value_as_written: "hairy"
        )

      claim_value_fixture(claim_id: claim.id, kind: "term", term_id: ctx.hairy.id)

      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      ids = fn -> fold_ids(view) end
      on_vestiture = ids.()

      render_patch(
        view,
        Workbench.species_path(ctx.species.scientific_name, {:character, "leaf.underside"})
      )

      on_underside = ids.()
      assert length(on_vestiture) == length(on_underside)
      assert MapSet.disjoint?(MapSet.new(on_vestiture), MapSet.new(on_underside))
    end

    test "a new one is added for the character; extract makes or extends one", ctx do
      other = source_fixture(name: "Sibley #{System.unique_integer([:positive])}", kind: "book")
      {:ok, view, _html} = open(ctx, "leaf.vestiture")

      view
      |> form("#new-claim-form", %{"source" => other.id, "words" => "pubescent"})
      |> render_submit()

      assert %{value_as_written: "pubescent"} =
               Claims.get_source_claim(other.id, ctx.species.id, ctx.hairs.id)

      render_hook(view, "w:extract", %{
        "source" => ctx.flora.id,
        "character" => "leaf.vestiture",
        "words" => " tufted below "
      })

      assert %{value_as_written: "hairy; tufted below"} = Claims.get_claim(ctx.flora_claim.id)
      assert has_element?(view, "#claim-form-#{ctx.flora_claim.id}")
    end
  end

  describe "checking" do
    setup ctx do
      sibley = source_fixture(name: "Sibley #{System.unique_integer([:positive])}", kind: "book")

      at =
        &extracted_claim_fixture(
          source_id: sibley.id,
          species_id: ctx.species.id,
          character_id: &1
        )

      %{sibley: sibley, extracted: at.(ctx.hairs.id), other: at.(ctx.domatia.id)}
    end

    test "an unchecked claim says so and who made it, as do its group and the heading", ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      claim = ~s|[data-claim="#{ctx.extracted.id}"]|

      assert has_element?(view, claim <> " [data-unchecked]", "unchecked · agent")
      assert has_element?(view, "[data-unchecked-group]", "1 unchecked")
      assert has_element?(view, "[data-unchecked-count]", "1 unchecked")
      assert has_element?(view, ~s|#{claim}[data-check="#{ctx.extracted.id}"]|)
      refute has_element?(view, ~s|[data-claim="#{ctx.flora_claim.id}"] [data-unchecked]|)

      {:ok, view, _html} =
        live(ctx.conn, Workbench.species_path(ctx.species.scientific_name, nil))

      assert has_element?(view, ~s|[data-unchecked-source="#{ctx.sibley.id}"]|, ": 2")
      refute has_element?(view, ~s|[data-unchecked-source="#{ctx.flora.id}"]|)
    end

    test "check and uncheck by the button or v; V checks all the source's on the species", ctx do
      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      button = ~s|button[phx-click="w:check"][phx-value-claim="#{ctx.extracted.id}"]|

      unchecked = ~s|[data-claim="#{ctx.extracted.id}"] [data-unchecked]|

      view |> element(button, "check") |> render_click()
      assert %DateTime{} = Claims.get_claim(ctx.extracted.id).checked_at
      refute has_element?(view, unchecked)
      assert has_element?(view, button, "uncheck")

      render_hook(view, "w:check", %{"claim" => ctx.extracted.id})
      assert Claims.get_claim(ctx.extracted.id).checked_at == nil
      assert has_element?(view, unchecked)

      render_hook(view, "w:check_source", %{"claim" => ctx.extracted.id})

      for claim <- [ctx.extracted, ctx.other],
          do: assert(%DateTime{} = Claims.get_claim(claim.id).checked_at)
    end

    test "Oak Compendium's claims aren't checked here", ctx do
      conclusion = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.domatia.id)
      {:ok, view, _html} = open(ctx, "leaf.domatia")

      render_hook(view, "w:check", %{"claim" => conclusion.id})
      assert has_element?(view, ~s|[data-field-error="check"]|, "only a source's claim")
      assert %DateTime{} = Claims.get_claim(conclusion.id).checked_at
    end

    test "v and V are the keys", _ctx do
      json = Jason.decode!(Keys.json())
      assert %{"v" => "check", "V" => "check_source"} = json["page"]
    end
  end

  describe "removing a value" do
    test "its × takes it off the conclusion", ctx do
      claim = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.hairs.id)
      keep = claim_value_fixture(claim_id: claim.id, kind: "term", term_id: ctx.glabrous.id)
      gone = claim_value_fixture(claim_id: claim.id, kind: "term", term_id: ctx.hairy.id)
      {:ok, view, _html} = open(ctx, "leaf.vestiture")

      view
      |> element(~s|[data-value="#{gone.id}"] button[phx-click="w:value_remove"]|)
      |> render_click()

      refute has_element?(view, "#saved-state", "not saved")
      assert %{values: [%{id: id}]} = Claims.get_claim(claim.id)
      assert id == keep.id
      refute has_element?(view, ~s|[data-value="#{gone.id}"]|)
    end

    # LiveView's client sends a clicked element's own `value` property as
    # the "value" param, over any phx-value-value: a button's is "" and an
    # li's is 0, so a click param named "value" never arrives. LiveViewTest
    # doesn't do this, so the markup is checked instead.
    test "no click sends a param named value", ctx do
      claim = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.hairs.id)
      claim_value_fixture(claim_id: claim.id, kind: "term", term_id: ctx.glabrous.id)
      {:ok, _view, html} = open(ctx, "leaf.vestiture")

      refute html =~ "phx-value-value="
    end
  end

  describe "the target" do
    test "is checked to be this species': another's claim or value isn't written", ctx do
      elsewhere = conclusion_fixture(character_id: ctx.hairs.id)
      value = claim_value_fixture(claim_id: elsewhere.id, kind: "term", term_id: ctx.glabrous.id)
      {:ok, view, _html} = open(ctx, "leaf.vestiture")

      render_hook(view, "w:note", %{"target" => "claim:#{elsewhere.id}", "note" => "not here"})
      render_hook(view, "w:value_remove", %{"id" => value.id})

      assert has_element?(view, "#saved-state", "not saved")
      assert %{note: nil, values: [_]} = Claims.get_claim(elsewhere.id)
    end
  end

  describe "forged picks" do
    test "a term of another property, or a tag picker's option, adds nothing", ctx do
      other = term_fixture(property_id: property_fixture().id, name: "elsewhere", position: 0)
      claim = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.hairs.id)
      value = claim_value_fixture(claim_id: claim.id, kind: "term", term_id: ctx.glabrous.id)
      {:ok, _} = Claims.add_tag(Oaks.AccountsFixtures.editor_scope_fixture(), value.id, "zigzag")
      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      target = "character:leaf.vestiture"

      render_hook(view, "w:term_pick", %{"target" => target, "term_id" => to_string(other.id)})
      assert has_element?(view, ~s|[data-field-error="term"]|, "isn't a term of this property")

      # The tag picker's options are tags: Enter in the term picker sent
      # with its id picks none of them.
      tag_input = "tag-input-#{value.id}"
      view |> form("#tag-picker-#{value.id}", %{"tag" => "zig"}) |> render_change()
      render_hook(view, "w:term", %{"target" => target, "term" => "zig", "picker" => tag_input})
      assert has_element?(view, ~s|[data-field-error="term"]|, "type a term")

      assert [%{term_id: id}] = conclusion(ctx, ctx.hairs).values
      assert id == ctx.glabrous.id
    end
  end

  describe "two tabs" do
    test "an offer writes nothing, so nothing is sent to the other tabs", ctx do
      Phoenix.PubSub.subscribe(
        Oaks.PubSub,
        Writes.topic({:species, ctx.species.id})
      )

      {:ok, view, _html} = open(ctx, "leaf.vestiture")
      view |> form(~s|form[phx-submit="w:term"]|, %{"term" => "sparse"}) |> render_submit()
      assert has_element?(view, "#term-offer")
      refute_received {Writes, _changed}

      view |> form(~s|form[phx-submit="w:term"]|, %{"term" => "hairy"}) |> render_submit()
      assert_received {Writes, :claims}
    end

    test "a write in one reloads the other, keeping its panel", ctx do
      {:ok, one, _html} = open(ctx, "leaf.vestiture")
      {:ok, two, _html} = open(ctx, "leaf.vestiture")

      one |> form(~s|form[phx-submit="w:term"]|, %{"term" => "glabrous"}) |> render_submit()

      assert has_element?(two, "#trait-editor [data-value]", "glabrous")
      assert has_element?(two, "#material-here")
    end
  end
end
