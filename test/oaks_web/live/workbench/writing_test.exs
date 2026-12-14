defmodule OaksWeb.Workbench.WritingTest do
  @moduledoc """
  The writing view: each change sent as the page sends it, then a fresh
  mount shows it saved; the preview is sanitized; a second tab's save is refused; the
  fact sheet, the pinboard and the keys; a taxon's sections.
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SectionsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Citations
  alias Oaks.Sections
  alias Oaks.Sections.Kinds
  alias OaksWeb.Workbench

  setup :register_and_log_in_user

  setup do
    oak_compendium_fixture()
    leaf = part_fixture(key: "leaf", name: "leaf", position: 0)
    vestiture = property_fixture(name: "vestiture")
    hairy = term_fixture(property_id: vestiture.id, name: "hairy", position: 0)

    hairs =
      character_fixture(
        key: "leaf.vestiture",
        label: "vestiture",
        part_id: leaf.id,
        property_id: vestiture.id
      )

    shape =
      character_fixture(
        key: "leaf.shape",
        label: "shape",
        part_id: leaf.id,
        property_id: property_fixture(name: "shape").id
      )

    species = species_fixture()
    flora = source_fixture(name: "Flora #{System.unique_integer([:positive])}", kind: "flora")

    conclusion = conclusion_fixture(species_id: species.id, character_id: hairs.id)
    claim_value_fixture(claim_id: conclusion.id, kind: "term", term_id: hairy.id)

    flora_claim =
      claim_fixture(
        source_id: flora.id,
        species_id: species.id,
        character_id: shape.id,
        value_as_written: "obovate"
      )

    material = material_fixture(text: "Leaves obovate, hairy below.", inat_observation_id: 4343)

    material_link_fixture(
      material_id: material.id,
      species_id: species.id,
      character_id: shape.id
    )

    section = section_fixture(species_id: species.id, kind: "leaves", text: "Leaves *obovate*.")

    %{
      species: species,
      conclusion: conclusion,
      flora: flora,
      flora_claim: flora_claim,
      material: material,
      section: section
    }
  end

  defp write(ctx, opts \\ []),
    do:
      live(
        ctx.conn,
        Workbench.species_path(ctx.species.scientific_name, opts[:selection],
          write: true,
          section: opts[:section]
        )
      )

  defp shape_id(ctx), do: ctx.flora_claim.character_id

  defp text_form(view, section, text) do
    view
    |> form("#section-text-form", %{"text" => text})
    |> render_change(%{"section" => section.id})
  end

  describe "the sections" do
    test "the first section opens, under its kind's label, with provenance and preview", ctx do
      {:ok, view, _html} = write(ctx)

      assert has_element?(view, ~s|#section-editor[data-cite-target="section:#{ctx.section.id}"]|)
      assert has_element?(view, "#section-editor h2", "Leaves")
      assert has_element?(view, "#section-editor", "provenance: typed")
      assert has_element?(view, "#section-preview em", "obovate")
      assert has_element?(view, "#sections-list [aria-current]", "Leaves")
    end

    test "the sections are navigator rows, so j and k move through them", ctx do
      {:ok, view, _html} = write(ctx)

      assert has_element?(view, "#sections-list a[data-nav-row][aria-current]", "Leaves")
    end

    test "the text saves as typed, and a fresh mount shows it", ctx do
      {:ok, view, _html} = write(ctx)
      text_form(view, ctx.section, "\nLeaves **obovate**, hairy below.\r\n")

      assert %{text: "\nLeaves **obovate**, hairy below.\n"} =
               Sections.get_section(ctx.section.id)

      assert has_element?(view, "#section-saved-state", "saved")
      assert has_element?(view, "#section-preview strong", "obovate")

      {:ok, fresh, _html} = write(ctx)
      assert render(fresh) =~ "\nLeaves **obovate**, hairy below."
    end

    test "a save from a second tab is refused, keeps the text, and can load the saved", ctx do
      {:ok, first, _html} = write(ctx)
      {:ok, second, _html} = write(ctx)

      text_form(first, ctx.section, "From the first tab.")
      text_form(second, ctx.section, "From the second tab.")

      assert %{text: "From the first tab."} = Sections.get_section(ctx.section.id)
      assert has_element?(second, "#section-saved-state", "another tab")

      second |> element("#section-saved-state button", "Load the saved text") |> render_click()
      text_form(second, ctx.section, "From the second tab, after loading.")

      assert %{text: "From the second tab, after loading."} = Sections.get_section(ctx.section.id)
    end

    test "while a save is refused as stale, nothing is added to the section", ctx do
      {:ok, first, _html} = write(ctx)
      {:ok, second, _html} = write(ctx)
      text_form(first, ctx.section, "From the first tab.")
      text_form(second, ctx.section, "From the second tab.")
      assert has_element?(second, "#section-saved-state", "another tab")

      add = ~s|#fact-sheet [data-material="#{ctx.material.external_key}"] [data-add-to-section]|
      second |> form(add) |> render_submit()

      render_click(second, "w:section_insert", %{
        "section" => ctx.section.id,
        "claim" => ctx.conclusion.id
      })

      render_click(second, "w:section_draft", %{"section" => ctx.section.id})

      refute_push_event(second, "section:insert", %{})
      assert has_element?(second, "#section-saved-state", "load the saved text before adding")
      assert has_element?(second, "#section-saved-state button", "Load the saved text")

      assert %{text: "From the first tab.", agent_text: false} =
               Sections.get_section(ctx.section.id)

      assert Citations.list_for(%{claims: [], sections: [ctx.section.id]}) == %{}

      # Once the saved text is loaded, an insert goes in.
      second |> element("#section-saved-state button", "Load the saved text") |> render_click()

      render_click(second, "w:section_insert", %{
        "section" => ctx.section.id,
        "claim" => ctx.conclusion.id
      })

      assert_push_event(second, "section:insert", %{text: "hairy"})
    end

    test "opening another section ends a refused save's hold", ctx do
      bark = section_fixture(species_id: ctx.species.id, kind: "bark")
      {:ok, first, _html} = write(ctx)
      {:ok, second, _html} = write(ctx)
      text_form(first, ctx.section, "From the first tab.")
      text_form(second, ctx.section, "From the second tab.")

      render_patch(
        second,
        Workbench.species_path(ctx.species.scientific_name, nil, write: true, section: bark.id)
      )

      refute has_element?(second, "#section-saved-state", "another tab")

      render_click(second, "w:section_insert", %{
        "section" => bark.id,
        "claim" => ctx.conclusion.id
      })

      assert_push_event(second, "section:insert", %{section: id})
      assert id == bark.id
    end

    test "an insert or a draft, then the save it sends, isn't stale", ctx do
      {:ok, view, _html} = write(ctx)

      render_click(view, "w:section_insert", %{
        "section" => ctx.section.id,
        "claim" => ctx.conclusion.id
      })

      assert_push_event(view, "section:insert", %{text: inserted})
      text_form(view, ctx.section, "Leaves *obovate*. " <> inserted)
      assert %{text: "Leaves *obovate*. hairy"} = Sections.get_section(ctx.section.id)

      render_click(view, "w:section_draft", %{"section" => ctx.section.id})
      assert_push_event(view, "section:insert", %{text: drafted})
      text_form(view, ctx.section, drafted)
      assert Sections.get_section(ctx.section.id).text == drafted
      refute has_element?(view, "#section-saved-state", "not saved")
    end

    test "the own tab's saves follow each other without a stale lock", ctx do
      {:ok, view, _html} = write(ctx)

      for text <- ["one", "one two", "one two three"], do: text_form(view, ctx.section, text)

      assert %{text: "one two three"} = Sections.get_section(ctx.section.id)
      refute has_element?(view, "#section-saved-state", "not saved")
    end

    test "the agent flag clears with reworked and comes back", ctx do
      {:ok, view, _html} = write(ctx)
      view |> element("#section-editor button", "mark as agent text") |> render_click()
      assert Sections.get_section(ctx.section.id).agent_text
      assert has_element?(view, "#sections-list", "agent ⚠")

      view |> element("#section-editor button", "reworked") |> render_click()
      refute Sections.get_section(ctx.section.id).agent_text
    end

    test "add offers the kinds the species has none of, makes one empty, in order, and opens it",
         ctx do
      {:ok, view, _html} = write(ctx)

      assert has_element?(view, ~s|#section-add option[value="range"]|, "Geographic range")
      refute has_element?(view, ~s|#section-add option[value="leaves"]|)
      refute has_element?(view, ~s|#section-add option[value="overview"]|)
      refute has_element?(view, "#sections-list button")

      view |> form("#section-add", %{"kind" => "range"}) |> render_submit()

      [added, leaves] = Sections.list_for({:species, ctx.species.id})
      assert leaves.id == ctx.section.id
      assert %{kind: "range", text: ""} = added

      assert_patch(
        view,
        Workbench.species_path(ctx.species.scientific_name, nil, write: true, section: added.id)
      )

      assert has_element?(view, "#sections-list li:first-child", "Geographic range")
      refute has_element?(view, ~s|#section-add option[value="range"]|)

      # A kind it has already, or not a species', is refused.
      for kind <- ["leaves", "overview"],
          do: render_hook(view, "w:section_add", %{"kind" => kind})

      assert [_, _] = Sections.list_for({:species, ctx.species.id})

      view |> element("#section-editor button", "Delete this section") |> render_click()
      assert has_element?(view, "#confirm-delete-section", "0 citations")
      view |> element("#confirm-delete-section button", "Keep") |> render_click()
      refute has_element?(view, "#confirm-delete-section")
    end

    test "with a section of every kind, there's nothing to add", ctx do
      for kind <- Kinds.keys(:species) -- ["leaves"],
          do: section_fixture(species_id: ctx.species.id, kind: kind)

      {:ok, view, _html} = write(ctx)
      assert has_element?(view, "#sections-list", "Phenology")
      refute has_element?(view, "#section-add")
    end

    test "deleting a section asks inline, then goes", ctx do
      {:ok, view, _html} = write(ctx)
      view |> element("#section-editor button", "Delete this section") |> render_click()
      view |> element("#confirm-delete-section button", "Delete") |> render_click()

      assert Sections.get_section(ctx.section.id) == nil
    end

    test "a material item's text added to the section of its trait's kind, citing it", ctx do
      # Narrowed to Leaves, the fact sheet's rows show open.
      {:ok, view, _html} = write(ctx)
      add = ~s|#fact-sheet [data-material="#{ctx.material.external_key}"] [data-add-to-section]|

      # Placed at leaf.shape, it is offered to Leaves first.
      assert has_element?(view, "#{add} option[selected][value=leaves]")

      view |> form(add) |> render_submit()

      assert [%{id: id, text: text}] = Sections.list_for({:species, ctx.species.id})
      assert id == ctx.section.id
      assert text == "Leaves *obovate*.\n\n" <> ctx.material.text

      assert [%{material_id: material_id}] =
               Citations.list_for(%{claims: [], sections: [id]})[{:section, id}]

      assert material_id == ctx.material.id

      # The field shows the text as added, and this tab's next save isn't stale.
      assert has_element?(view, "#section-editor textarea", ctx.material.text)
      text_form(view, ctx.section, "Rewritten.")
      assert %{text: "Rewritten."} = Sections.get_section(id)

      # To another kind: that section is made, from material.
      view |> form(add, %{"kind" => "bark"}) |> render_submit()

      assert %{kind: "bark", provenance: "from_material"} =
               Sections.list_for({:species, ctx.species.id}) |> List.last()
    end

    test "the preview is sanitized", ctx do
      {:ok, view, _html} = write(ctx)

      text_form(
        view,
        ctx.section,
        ~s|<script>alert(1)</script>\n\nA <img src="x" onerror="alert(2)"> and [a link](javascript:alert(3)).|
      )

      preview = view |> element("#section-preview") |> render()
      refute preview =~ "<script"
      refute preview =~ "onerror"
      refute preview =~ "javascript:"
    end

    test "another species' section or a missing one is refused", ctx do
      other = section_fixture(text: "Elsewhere.")
      {:ok, view, _html} = write(ctx)

      render_hook(view, "w:section_text", %{"section" => other.id, "text" => "hijacked"})
      render_hook(view, "w:section_delete", %{"section" => other.id})

      for event <- ~w(w:section_insert w:section_draft) do
        render_hook(view, event, %{"section" => other.id, "claim" => ctx.conclusion.id})
        assert has_element?(view, "#section-saved-state", "isn't a section here"), event
      end

      refute_push_event(view, "section:insert", %{})
      assert %{text: "Elsewhere.", agent_text: false} = Sections.get_section(other.id)
      assert Citations.list_for(%{claims: [], sections: [other.id]}) == %{}
    end

    test "ids sent as maps or lists are none of the page's, and nothing breaks", ctx do
      {:ok, view, _html} = write(ctx)

      for bad <- [%{"id" => ctx.section.id}, [ctx.section.id]] do
        render_hook(view, "w:section_insert", %{"section" => ctx.section.id, "claim" => bad})
        render_hook(view, "w:section_draft", %{"section" => bad})
        render_hook(view, "w:section_from_material", %{"material" => bad, "kind" => "leaves"})

        render_hook(view, "w:uncite", %{
          "target" => "section:#{ctx.section.id}",
          "citation" => bad
        })
      end

      refute_push_event(view, "section:insert", %{})
      assert %{text: "Leaves *obovate*."} = Sections.get_section(ctx.section.id)
      assert Citations.list_for(%{claims: [], sections: [ctx.section.id]}) == %{}
    end

    test "material not on the page, a kind the species has, or a taxon's kind, adds nothing",
         ctx do
      elsewhere = material_fixture(text: "Somewhere else.")
      {:ok, view, _html} = write(ctx)

      render_hook(view, "w:section_from_material", %{"material" => elsewhere.id, "kind" => "bark"})

      assert has_element?(view, "[data-field-error=cite]", "isn't material on this page")

      render_hook(view, "w:section_from_material", %{
        "material" => ctx.material.id,
        "kind" => "overview"
      })

      render_hook(view, "w:section_add", %{"kind" => "overview"})
      render_hook(view, "w:section_add", %{"kind" => "leaves"})

      assert [%{id: id, text: "Leaves *obovate*."}] =
               Sections.list_for({:species, ctx.species.id})

      assert id == ctx.section.id
      assert Citations.list_for(%{claims: [], sections: [id]}) == %{}
    end
  end

  describe "citing into a section" do
    test "from the picker: a trait, a source's claim, material and an observation", ctx do
      {:ok, view, _html} = write(ctx)

      for {query, pick} <- [
            {"vestiture", "Oak Compendium"},
            {"obovate", ctx.flora.name},
            {"https://www.inaturalist.org/observations/77", "observation 77"}
          ] do
        render_hook(view, "wb:cite_picker", %{})
        view |> form("#cite-picker form", %{"q" => query}) |> render_change()
        view |> element("#cite-picker [data-cite-result]", pick) |> render_click()
        refute has_element?(view, "#cite-picker")
      end

      {:ok, fresh, _html} = write(ctx)
      assert has_element?(fresh, "#section-editor [data-citation]", "observation 77")
      assert has_element?(fresh, "#section-editor [data-citation]", ctx.flora.name)
      assert has_element?(fresh, "#section-editor [data-citation]", "Oak Compendium")
    end

    test "c on a focused item (as the page sends it), and a chip removes it", ctx do
      {:ok, view, _html} = write(ctx)

      render_hook(view, "w:cite", %{
        "target" => "section:#{ctx.section.id}",
        "cited" => "material:#{ctx.material.id}",
        "quote" => "hairy below",
        "hint" => 16
      })

      [citation] =
        Citations.list_for(%{claims: [], sections: [ctx.section.id]})[{:section, ctx.section.id}]

      assert %{quote: "hairy below", span_start: 16} = citation
      assert has_element?(view, "#sections-list", "· 1")

      view
      |> element(~s|#section-editor [data-citation="#{citation.id}"] button|)
      |> render_click()

      assert Citations.list_for(%{claims: [], sections: [ctx.section.id]}) == %{}
    end
  end

  describe "the fact sheet" do
    test "rows in the navigator's order, the conclusion first, sources where it has none", ctx do
      {:ok, view, _html} = write(ctx)

      assert has_element?(view, ~s|#fact-sheet [data-sheet-row="leaf.vestiture"]|, "hairy")
      assert has_element?(view, ~s|#fact-sheet [data-sheet-row="leaf.vestiture"]|, "no cite")

      assert has_element?(
               view,
               ~s|#fact-sheet [data-sheet-row="leaf.shape"]|,
               "sources only: obovate"
             )

      render_click(view, "wb:sheet_which", %{"which" => "mine"})
      refute has_element?(view, ~s|#fact-sheet [data-sheet-row="leaf.shape"]|)

      render_click(view, "wb:sheet_which", %{"which" => "all"})
      view |> form("#fact-sheet-filter", %{"filter" => "shape"}) |> render_change()
      refute has_element?(view, ~s|#fact-sheet [data-sheet-row="leaf.vestiture"]|)
    end

    test "narrowed to a kind, a row shows open: its sources, material and actions", ctx do
      {:ok, view, _html} = write(ctx)

      details = ~s|#fact-sheet [data-sheet-details="leaf.shape"]|
      assert has_element?(view, details, ctx.flora.name)
      assert has_element?(view, details <> " [data-material-text]", ctx.material.text)

      assert has_element?(
               view,
               details <> ~s| a[href="/workbench/#{ctx.species.scientific_name}?c=leaf.shape"]|,
               "open in the trait editor"
             )
    end
  end

  describe "the fact sheet, narrowed to the open section's kind" do
    setup ctx do
      leaf = Oaks.Vocabulary.get_part_by_key("leaf")
      character_fixture(key: "leaf.lobes", label: "lobes", part_id: leaf.id)
      bark = part_fixture(key: "bark", name: "bark", position: 1)
      color = character_fixture(key: "bark.color", label: "color", part_id: bark.id)

      claim_fixture(
        source_id: ctx.flora.id,
        species_id: ctx.species.id,
        character_id: color.id,
        value_as_written: "gray"
      )

      :ok
    end

    defp sheet_row(view, key), do: has_element?(view, ~s|#fact-sheet [data-sheet-row="#{key}"]|)

    defp details?(view, key),
      do: has_element?(view, ~s|#fact-sheet [data-sheet-details="#{key}"]|)

    test "shows the kind's traits, those with nothing too; all traits and back", ctx do
      {:ok, view, _html} = write(ctx)

      assert has_element?(view, "#fact-sheet-title", "Leaves traits")
      assert has_element?(view, ~s|#fact-sheet-view [aria-pressed="true"]|, "Leaves traits")
      assert sheet_row(view, "leaf.vestiture") and sheet_row(view, "leaf.shape")
      refute sheet_row(view, "bark.color")

      assert has_element?(
               view,
               ~s|[data-sheet-row="leaf.lobes"] a[href="/workbench/#{ctx.species.scientific_name}?c=leaf.lobes"]|,
               "nothing yet"
             )

      refute details?(view, "leaf.lobes")
      assert has_element?(view, "#fact-sheet", "1 characters have nothing yet.")

      view |> element("#fact-sheet-view button", "all traits") |> render_click()
      assert has_element?(view, "#fact-sheet-title", "All traits")
      assert sheet_row(view, "bark.color")
      refute sheet_row(view, "leaf.lobes")
      refute details?(view, "leaf.shape")

      view |> element("#fact-sheet-view button", "Leaves traits") |> render_click()
      assert has_element?(view, "#fact-sheet-title", "Leaves traits")
      refute sheet_row(view, "bark.color")
    end

    test "opening another section narrows it to that one's kind again", ctx do
      bark = section_fixture(species_id: ctx.species.id, kind: "bark")
      {:ok, view, _html} = write(ctx)

      view |> element("#fact-sheet-view button", "all traits") |> render_click()

      render_patch(
        view,
        Workbench.species_path(ctx.species.scientific_name, nil, write: true, section: bark.id)
      )

      assert has_element?(view, "#fact-sheet-title", "Bark traits")
      assert sheet_row(view, "bark.color")
      refute sheet_row(view, "leaf.shape")
    end

    test "a folded row stays folded through a write; the others stay open", ctx do
      {:ok, view, _html} = write(ctx)

      view |> element(~s|[data-sheet-row="leaf.shape"] button[aria-expanded]|) |> render_click()
      refute details?(view, "leaf.shape")

      text_form(view, ctx.section, "Leaves obovate.")
      assert %{text: "Leaves obovate."} = Sections.get_section(ctx.section.id)
      refute details?(view, "leaf.shape")
      assert details?(view, "leaf.vestiture")

      view |> element(~s|[data-sheet-row="leaf.shape"] button[aria-expanded]|) |> render_click()
      assert details?(view, "leaf.shape")
    end

    test "the filter and mine work within the kind", ctx do
      {:ok, view, _html} = write(ctx)

      render_click(view, "wb:sheet_which", %{"which" => "mine"})
      assert sheet_row(view, "leaf.vestiture")
      refute sheet_row(view, "leaf.lobes") or sheet_row(view, "leaf.shape")

      render_click(view, "wb:sheet_which", %{"which" => "all"})
      view |> form("#fact-sheet-filter", %{"filter" => "lobes"}) |> render_change()
      assert sheet_row(view, "leaf.lobes")
      refute sheet_row(view, "leaf.shape")

      view |> form("#fact-sheet-filter", %{"filter" => "gray"}) |> render_change()
      assert has_element?(view, "#fact-sheet", "None match.")
    end

    test "notes shows every trait, with no switch; range none, with the switch", ctx do
      notes = section_fixture(species_id: ctx.species.id, kind: "notes")
      range = section_fixture(species_id: ctx.species.id, kind: "range")

      {:ok, view, _html} = write(ctx, section: notes.id)
      assert has_element?(view, "#fact-sheet-title", "Traits")
      refute has_element?(view, "#fact-sheet-view")
      assert sheet_row(view, "bark.color") and sheet_row(view, "leaf.shape")
      refute sheet_row(view, "leaf.lobes")

      {:ok, view, _html} = write(ctx, section: range.id)
      assert has_element?(view, "#fact-sheet", "Geographic range has no traits.")
      view |> element("#fact-sheet-view button", "all traits") |> render_click()
      assert sheet_row(view, "bark.color")
    end
  end

  describe "inserting a value into the open section" do
    defp section_cites(section),
      do:
        Citations.list_for(%{claims: [], sections: [section.id]})
        |> Map.get({:section, section.id}, [])

    test "sends the value alone to the text's caret; once saved, the section cites it once",
         ctx do
      {:ok, view, _html} = write(ctx)
      insert = ~s|[data-sheet-details="leaf.shape"] [data-insert="#{ctx.flora_claim.id}"]|

      view |> element(insert) |> render_click()
      assert_push_event(view, "section:insert", %{section: id, text: "obovate"})
      assert id == ctx.section.id

      # Nothing is cited until the text is saved.
      assert section_cites(ctx.section) == []
      assert has_element?(view, "#section-editor", "cites: 0")

      text_form(view, ctx.section, "Leaves *obovate*.\nobovate")
      assert [%{cited_claim_id: cited}] = section_cites(ctx.section)
      assert cited == ctx.flora_claim.id
      assert has_element?(view, "#section-editor", "cites: 1")

      view |> element(insert) |> render_click()
      assert_push_event(view, "section:insert", %{text: "obovate"})
      text_form(view, ctx.section, "Leaves *obovate*.\nobovate\nobovate")
      assert [_] = section_cites(ctx.section)

      # Oak Compendium's conclusion too; the text's hook is there to take it.
      view
      |> element(~s|[data-sheet-details="leaf.vestiture"] [data-insert="#{ctx.conclusion.id}"]|)
      |> render_click()

      assert_push_event(view, "section:insert", %{text: "hairy"})
      assert [_] = section_cites(ctx.section)
      text_form(view, ctx.section, "Leaves *obovate*, hairy.\nobovate")
      assert [_, _] = section_cites(ctx.section)
      assert has_element?(view, ~s|#section-editor textarea[phx-hook="SectionText"]|)
    end

    test "a save without the inserted text cites nothing, and a later one with it does", ctx do
      {:ok, view, _html} = write(ctx)

      render_click(view, "w:section_insert", %{
        "section" => ctx.section.id,
        "claim" => ctx.conclusion.id
      })

      assert_push_event(view, "section:insert", %{text: "hairy"})

      # A save on its way before the text went in, or the text deleted first.
      text_form(view, ctx.section, "Leaves *obovate*, still typing.")
      assert section_cites(ctx.section) == []

      # Still pending: the next save holding it cites it.
      text_form(view, ctx.section, "Leaves *obovate*, hairy.")
      assert [%{cited_claim_id: cited}] = section_cites(ctx.section)
      assert cited == ctx.conclusion.id
    end

    test "a save refused as stale cites nothing, and loading the saved text ends the insert",
         ctx do
      {:ok, first, _html} = write(ctx)
      {:ok, second, _html} = write(ctx)

      render_click(second, "w:section_insert", %{
        "section" => ctx.section.id,
        "claim" => ctx.conclusion.id
      })

      assert_push_event(second, "section:insert", %{text: "hairy"})

      text_form(first, ctx.section, "From the first tab.")
      text_form(second, ctx.section, "From the second tab: hairy.")
      assert has_element?(second, "#section-saved-state", "another tab")
      assert section_cites(ctx.section) == []

      second |> element("#section-saved-state button", "Load the saved text") |> render_click()
      text_form(second, ctx.section, "From the second tab, after loading: hairy.")

      assert %{text: "From the second tab, after loading: hairy."} =
               Sections.get_section(ctx.section.id)

      assert section_cites(ctx.section) == []
    end

    test "opening another section ends what was inserted into the last one", ctx do
      bark = section_fixture(species_id: ctx.species.id, kind: "bark")
      {:ok, view, _html} = write(ctx)

      render_click(view, "w:section_insert", %{
        "section" => ctx.section.id,
        "claim" => ctx.conclusion.id
      })

      assert_push_event(view, "section:insert", %{text: "hairy"})

      render_patch(
        view,
        Workbench.species_path(ctx.species.scientific_name, nil, write: true, section: bark.id)
      )

      # A save of the last section's text still on its way, holding the insert.
      render_hook(view, "w:section_text", %{
        "section" => ctx.section.id,
        "text" => "Leaves, hairy."
      })

      assert %{text: "Leaves, hairy."} = Sections.get_section(ctx.section.id)
      assert section_cites(ctx.section) == []
    end

    test "a row's own line inserts its conclusion, or unfolds its sources to pick one", ctx do
      {:ok, view, _html} = write(ctx)

      view |> element(~s|button[data-row-insert="leaf.vestiture"]|) |> render_click()
      assert_push_event(view, "section:insert", %{text: "hairy"})
      text_form(view, ctx.section, "hairy")
      assert [_] = section_cites(ctx.section)

      # Only sources' claims: open, its details offer each; folded, the
      # row's insert unfolds it.
      refute has_element?(view, ~s|button[data-row-insert="leaf.shape"]|)
      view |> element(~s|[data-sheet-row="leaf.shape"] button[aria-expanded]|) |> render_click()
      refute has_element?(view, ~s|[data-sheet-details="leaf.shape"]|)

      view |> element(~s|button[data-row-insert="leaf.shape"]|) |> render_click()
      assert has_element?(view, ~s|[data-sheet-details="leaf.shape"] [data-insert]|)
    end

    test "another species' claim, or one with nothing to say, isn't inserted or cited", ctx do
      {:ok, view, _html} = write(ctx)
      empty = conclusion_fixture(species_id: ctx.species.id, character_id: shape_id(ctx))

      for claim <- [claim_fixture(), empty] do
        render_click(view, "w:section_insert", %{"section" => ctx.section.id, "claim" => claim.id})

        assert has_element?(view, "[data-field-error=cite]")
      end

      refute_push_event(view, "section:insert", %{})
      assert section_cites(ctx.section) == []
      refute has_element?(view, ~s|[data-insert="#{empty.id}"]|)
    end

    test "with no section open there is nothing to insert into", ctx do
      species = species_fixture()

      claim_fixture(
        source_id: ctx.flora.id,
        species_id: species.id,
        character_id: shape_id(ctx),
        value_as_written: "elliptic"
      )

      {:ok, view, _html} = write(%{ctx | species: species})
      view |> element(~s|[data-sheet-row="leaf.shape"] button[aria-expanded]|) |> render_click()
      assert has_element?(view, ~s|[data-sheet-details="leaf.shape"]|, "elliptic")
      refute has_element?(view, "[data-insert]")
    end
  end

  describe "a draft from traits" do
    defp cited(section) do
      Citations.list_for(%{claims: [], sections: [section.id]})
      |> Map.get({:section, section.id}, [])
      |> Enum.map(& &1.cited_claim_id)
      |> Enum.sort()
    end

    test "puts the kind's conclusions at the caret; once saved, cites each once, flags agent text",
         ctx do
      shape = Oaks.Vocabulary.get_character_by_key("leaf.shape")
      conclusion = conclusion_fixture(species_id: ctx.species.id, character_id: shape.id)
      obovate = term_fixture(property_id: shape.property_id, name: "obovate")
      claim_value_fixture(claim_id: conclusion.id, kind: "term", term_id: obovate.id)

      {:ok, view, _html} = write(ctx)
      assert has_element?(view, "#section-draft", "2 of Oak Compendium's conclusions")

      view |> element("#section-draft button", "draft from traits") |> render_click()
      assert_push_event(view, "section:insert", %{section: id, text: text})
      assert id == ctx.section.id

      # The navigator's order is the read model's to test; here, the lines.
      assert text |> String.split("\n") |> Enum.sort() == ["Shape obovate.", "Vestiture hairy."]

      # Nothing is cited or flagged until the text is saved.
      assert cited(ctx.section) == []
      refute Sections.get_section(ctx.section.id).agent_text

      text_form(view, ctx.section, "Leaves *obovate*.\n" <> text)
      assert cited(ctx.section) == Enum.sort([conclusion.id, ctx.conclusion.id])
      assert Sections.get_section(ctx.section.id).agent_text
      assert has_element?(view, "#sections-list", "agent ⚠")

      view |> element("#section-draft button") |> render_click()
      assert_push_event(view, "section:insert", %{text: ^text})
      text_form(view, ctx.section, "Leaves *obovate*.\n" <> text <> "\n" <> text)
      assert cited(ctx.section) == Enum.sort([conclusion.id, ctx.conclusion.id])
    end

    test "a draft deleted before its save cites nothing and flags nothing; a line kept is cited",
         ctx do
      shape = Oaks.Vocabulary.get_character_by_key("leaf.shape")
      conclusion = conclusion_fixture(species_id: ctx.species.id, character_id: shape.id)
      obovate = term_fixture(property_id: shape.property_id, name: "obovate")
      claim_value_fixture(claim_id: conclusion.id, kind: "term", term_id: obovate.id)

      {:ok, view, _html} = write(ctx)
      view |> element("#section-draft button", "draft from traits") |> render_click()
      assert_push_event(view, "section:insert", %{})

      text_form(view, ctx.section, "Leaves *obovate*, rewritten by hand.")
      assert cited(ctx.section) == []
      refute Sections.get_section(ctx.section.id).agent_text

      # One line kept: its conclusion is cited, and the section is agent text.
      text_form(view, ctx.section, "Leaves *obovate*.\nVestiture hairy.")
      assert cited(ctx.section) == [ctx.conclusion.id]
      assert Sections.get_section(ctx.section.id).agent_text
    end

    test "with no conclusions on the kind's traits, there is nothing to draft", ctx do
      bark = section_fixture(species_id: ctx.species.id, kind: "bark")
      {:ok, view, _html} = write(ctx, section: bark.id)

      assert has_element?(view, "#section-draft", "no conclusions to draft from yet")
      refute has_element?(view, "#section-draft button")

      render_click(view, "w:section_draft", %{"section" => bark.id})
      assert has_element?(view, "[data-field-error=draft]", "no conclusions to draft from yet")
      refute_push_event(view, "section:insert", %{})
      refute Sections.get_section(bark.id).agent_text
    end

    test "notes and range have no draft from traits", ctx do
      for kind <- ~w(notes range) do
        section = section_fixture(species_id: ctx.species.id, kind: kind)
        {:ok, view, _html} = write(ctx, section: section.id)
        assert has_element?(view, "#section-editor h2", Kinds.label(kind))
        refute has_element?(view, "#section-draft")
      end
    end
  end

  describe "the pinboard" do
    test "resolves this species' pins and drops the rest", ctx do
      other = claim_fixture(value_as_written: "elsewhere")
      {:ok, view, _html} = write(ctx)

      render_hook(view, "wb:pins", %{
        "refs" => [
          "claim:#{ctx.flora_claim.id}",
          "material:#{ctx.material.id}",
          "section:#{ctx.section.id}",
          "claim:#{other.id}",
          "nonsense"
        ]
      })

      assert has_element?(view, ~s|#pinboard [data-pinned="claim:#{ctx.flora_claim.id}"]|)
      assert has_element?(view, ~s|#pinboard [data-pinned="material:#{ctx.material.id}"]|)
      assert has_element?(view, ~s|#pinboard [data-pinned="section:#{ctx.section.id}"]|)
      refute has_element?(view, ~s|#pinboard [data-pinned="claim:#{other.id}"]|)
      refute has_element?(view, ~s|#pinboard [data-pinned="nonsense"]|)
    end
  end

  describe "the keys and the traits" do
    test "w toggles the writing view, keeping the selection and the section", ctx do
      path = Workbench.species_path(ctx.species.scientific_name, {:character, "leaf.shape"})
      {:ok, view, _html} = live(ctx.conn, path)
      assert has_element?(view, "#navigator", "Sections")

      render_hook(view, "wb:write", %{})

      assert_patch(
        view,
        Workbench.species_path(ctx.species.scientific_name, {:character, "leaf.shape"},
          write: true
        )
      )

      assert has_element?(view, "#section-editor")

      render_hook(view, "wb:write", %{})
      assert_patch(view, path)
      assert has_element?(view, "#trait-editor")
    end

    test "@ opens the picker into the open section; nothing open, nothing happens", ctx do
      {:ok, view, _html} = write(ctx)
      render_hook(view, "wb:cite_picker", %{})
      assert has_element?(view, "#cite-picker")
      render_hook(view, "wb:escape", %{})
      refute has_element?(view, "#cite-picker")

      {:ok, bare, _html} =
        live(ctx.conn, Workbench.species_path(ctx.species.scientific_name, nil))

      render_hook(bare, "wb:cite_picker", %{})
      refute has_element?(bare, "#cite-picker")
    end
  end

  describe "a taxon's sections" do
    setup ctx do
      tree = taxon_tree_fixture()
      section = section_fixture(taxon_id: tree.section.id, text: "An overview.")

      Map.merge(ctx, %{
        tree: tree,
        taxon_section: section,
        taxon_path: [tree.subgenus.name, tree.section.name]
      })
    end

    test "the main column writes them; no fact sheet", ctx do
      {:ok, view, _html} = live(ctx.conn, Workbench.taxon_path(ctx.taxon_path))

      assert has_element?(view, "#section-editor", "An overview.")
      refute has_element?(view, "#fact-sheet")
      assert has_element?(view, "#on-the-site")

      view
      |> form("#section-text-form", %{"text" => "A better overview."})
      |> render_change(%{"section" => ctx.taxon_section.id})

      assert %{text: "A better overview."} = Sections.get_section(ctx.taxon_section.id)

      # Its one kind, overview, it has: nothing to add.
      refute has_element?(view, "#section-add")
      render_hook(view, "w:section_add", %{"kind" => "overview"})
      assert [_] = Sections.list_for({:taxon, ctx.tree.section.id})
    end

    test "a taxon with no overview offers to add it, and a material item's text to it", ctx do
      tree = taxon_tree_fixture()
      path = [tree.subgenus.name, tree.section.name]
      material = material_fixture(text: "Acorns biennial.")
      material_link_fixture(material_id: material.id, taxon_id: tree.section.id)

      {:ok, view, _html} = live(ctx.conn, Workbench.taxon_path(path))
      assert has_element?(view, ~s|#section-add option[value="overview"]|)
      assert has_element?(view, "[data-add-to-section] option[selected][value=overview]")

      view
      |> form(~s|[data-material="#{material.external_key}"] [data-add-to-section]|)
      |> render_submit()

      assert [%{kind: "overview", text: "Acorns biennial.", provenance: "from_material"}] =
               Sections.list_for({:taxon, tree.section.id})

      refute has_element?(view, "#section-add")
    end

    test "a species' section isn't the taxon page's to write", ctx do
      {:ok, view, _html} = live(ctx.conn, Workbench.taxon_path(ctx.taxon_path))
      render_hook(view, "w:section_text", %{"section" => ctx.section.id, "text" => "no"})
      render_hook(view, "w:note", %{"target" => "claim:#{ctx.conclusion.id}", "note" => "no"})

      # Nor is a claim inserted or a draft made: a taxon has neither.
      for section <- [ctx.section, ctx.taxon_section] do
        render_hook(view, "w:section_insert", %{
          "section" => section.id,
          "claim" => ctx.conclusion.id
        })

        render_hook(view, "w:section_draft", %{"section" => section.id})
      end

      refute_push_event(view, "section:insert", %{})

      for section <- [ctx.section, ctx.taxon_section] do
        assert Citations.list_for(%{claims: [], sections: [section.id]}) == %{}
        refute Sections.get_section(section.id).agent_text
      end

      assert %{text: "Leaves *obovate*."} = Sections.get_section(ctx.section.id)
      assert Oaks.Claims.get_claim(ctx.conclusion.id).note == nil
    end
  end
end
