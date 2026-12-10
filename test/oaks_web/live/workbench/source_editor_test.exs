defmodule OaksWeb.Workbench.SourceEditorTest do
  @moduledoc """
  The sources page in the workbench (docs/facts-expansion/
  workbench-editing-step3.md, section 9): each change sent as the page
  sends it, then a fresh mount shows it saved.
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.ClaimsFixtures
  import Oaks.SectionsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures

  alias Oaks.Sources
  alias OaksWeb.Workbench

  setup :register_and_log_in_user

  setup do
    %{source: source_fixture(name: "Flora #{System.unique_integer([:positive])}", kind: "flora")}
  end

  defp open(conn, selected), do: live(conn, Workbench.sources_path(selected))

  defp save(view, field, value) do
    view |> form("#source-#{field}-form", %{"value" => value}) |> render_change()
  end

  defp fresh(source), do: Sources.get_source(source.id)

  describe "the list" do
    test "shows every source with its kind and what uses it; a row opens it",
         %{conn: conn, source: source} do
      ootw = source_fixture(name: "Oaks of the World #{System.unique_integer([:positive])}")
      species_source_fixture(species_fixture(), ootw)
      claim_fixture(source_id: ootw.id)
      claim_fixture(source_id: ootw.id)
      oak_compendium = oak_compendium_fixture()

      {:ok, view, _html} = open(conn, nil)

      assert has_element?(view, "#source-row-#{source.id}", "Flora")
      assert has_element?(view, "#source-row-#{ootw.id}", "1 species · 2 claims")
      assert has_element?(view, "#source-row-#{oak_compendium.id}", "the site's own")
      assert has_element?(view, "#source-row-#{source.id}[data-nav-row]")
      assert render(view) =~ "Pick a source, or"

      view |> element("#source-row-#{source.id}") |> render_click()
      assert_patch(view, Workbench.sources_path(source.id))
      assert has_element?(view, "#source-row-#{source.id}[aria-current]")
      assert has_element?(view, "#source-record h2", source.name)
      assert has_element?(view, ~s|#source-record a[href="/sources/#{source.id}"]|, "on the site")
    end

    test "Esc goes back to the list", %{conn: conn, source: source} do
      {:ok, view, _html} = open(conn, source.id)
      render_hook(view, "wb:escape", %{})
      assert_patch(view, Workbench.sources_path())
    end
  end

  describe "the fields" do
    test "each saves on its own and shows saved on a fresh mount",
         %{conn: conn, source: source} do
      text = %{
        name: "Renamed #{source.id}",
        author: "C. H. Muller",
        publisher: "University of Chicago Press",
        authored: "1942-05",
        isbn: "978-0-375-41519-7",
        doi: "10.1086/327000",
        license: "CC BY 4.0",
        license_url: "https://creativecommons.org/licenses/by/4.0/",
        url: "https://example.com/flora",
        description: "A flora of the region.",
        notes: "Read in the library."
      }

      {:ok, view, _html} = open(conn, source.id)

      for {field, value} <- text, do: save(view, field, value)
      save(view, :kind, "paper")
      save(view, :source_type, "Journal Article")

      saved = fresh(source)

      for {field, value} <- Map.delete(text, :authored),
          do: assert(Map.get(saved, field) == value)

      assert %{kind: "paper", source_type: "Journal Article"} = saved
      assert {saved.authored_date, saved.authored_precision} == {~D[1942-05-01], :month}

      {:ok, view, _html} = open(conn, source.id)

      for {field, value} <- Map.drop(text, [:description, :notes]) do
        assert has_element?(view, ~s|#source-#{field}[value="#{value}"]|), "#{field}"
      end

      assert has_element?(view, "#source-description", "A flora of the region.")
      assert has_element?(view, "#source-notes", "Read in the library.")
      assert has_element?(view, ~s|#source-kind option[value="paper"][selected]|)
      assert has_element?(view, ~s|#source-source_type option[value="Journal Article"][selected]|)
    end

    test "one field's save leaves the others as they were", %{conn: conn} do
      source = source_fixture(author: "Sibley", url: "https://example.com/sibley")
      {:ok, view, _html} = open(conn, source.id)

      save(view, :isbn, "978-0-375-41519-7")

      assert %{author: "Sibley", url: "https://example.com/sibley", isbn: "978-0-375-41519-7"} =
               fresh(source)
    end

    test "an authored date set and then cleared leaves both columns nil, and the public pages show its year",
         %{conn: conn, source: source} do
      {:ok, view, _html} = open(conn, source.id)
      save(view, :authored, "1897")

      {:ok, _list, html} = live(conn, ~p"/sources")
      assert html =~ "(1897)"
      {:ok, _page, html} = live(conn, ~p"/sources/#{source.id}")
      assert html =~ "1897"

      {:ok, view, _html} = open(conn, source.id)
      assert has_element?(view, ~s|#source-authored[value="1897"]|)
      save(view, :authored, "")

      assert %{authored_date: nil, authored_precision: nil} = fresh(source)
    end

    test "an invalid value is refused under its field and saves nothing",
         %{conn: conn, source: source} do
      {:ok, view, _html} = open(conn, source.id)

      for {field, value} <- [name: "", authored: "May 1897", url: "not a url"] do
        save(view, field, value)
        assert has_element?(view, ~s|[data-field-error="#{field}"]|, "not saved"), "#{field}"
      end

      assert fresh(source) == source
    end
  end

  describe "the site's own" do
    test "show their kind as text and no Delete", %{conn: conn} do
      for source <- [oak_compendium_fixture(), jeff_research_fixture()] do
        {:ok, view, _html} = open(conn, source.id)

        assert has_element?(view, "#source-kind-text", "the site's own source, found by its kind")
        refute has_element?(view, "#source-kind")
        refute has_element?(view, ~s|[phx-value-what="source_delete"]|)
        assert has_element?(view, "#source-own-note", "can't be deleted")

        save(view, :author, "Jeff Clark")
        assert fresh(source).author == "Jeff Clark"
      end
    end

    test "another source's kind select leaves out a one-of kind that is taken",
         %{conn: conn, source: source} do
      oak_compendium_fixture()
      {:ok, view, _html} = open(conn, source.id)

      refute has_element?(view, ~s|#source-kind option[value="oak_compendium"]|)
      assert has_element?(view, ~s|#source-kind option[value="book"]|)

      {:ok, view, _html} = open(conn, :new)
      refute has_element?(view, ~s|#new-source-kind option[value="oak_compendium"]|)
    end
  end

  describe "new source" do
    test "from + New source, opening on its page; then offered by a species",
         %{conn: conn} do
      species = species_fixture()
      {:ok, view, _html} = open(conn, nil)

      view |> element("#new-source-button") |> render_click()
      assert_patch(view, Workbench.sources_path(:new))
      name = "Sibley #{System.unique_integer([:positive])}"

      view
      |> form("#new-source-form", %{
        "source" => %{"name" => name, "kind" => "book", "source_type" => "Book"}
      })
      |> render_submit()

      source = Enum.find(Sources.list_sources(), &(&1.name == name))
      assert %{kind: "book", source_type: "Book"} = source
      assert_patch(view, Workbench.sources_path(source.id))
      assert has_element?(view, "#source-record h2", name)
      assert has_element?(view, "#source-row-#{source.id}")

      {:ok, view, _html} =
        live(conn, Workbench.species_path(species.scientific_name, {:entry, "text"}))

      assert has_element?(view, ~s|#add-source-text-source option[value="#{source.id}"]|)
    end

    test "?new=1 opens the form; a missing field is refused under it", %{conn: conn} do
      before = Sources.count()
      {:ok, view, _html} = open(conn, :new)

      view
      |> form("#new-source-form", %{"source" => %{"name" => "", "source_type" => "Book"}})
      |> render_submit()

      assert has_element?(view, ~s|[data-field-error="new_name"]|, "can't be blank")
      assert Sources.count() == before
    end
  end

  describe "delete" do
    test "an unused source asks, goes, and the page returns to the list",
         %{conn: conn, source: source} do
      {:ok, view, _html} = open(conn, source.id)

      view |> element(~s|[phx-value-what="source_delete"]|) |> render_click()
      assert has_element?(view, "#confirm-source-delete", "Nothing uses it.")

      view |> element("#confirm-source-delete button", "Delete") |> render_click()

      refute fresh(source)
      assert_patch(view, Workbench.sources_path())
      assert render(view) =~ "#{source.name} was deleted."
      refute has_element?(view, "#source-row-#{source.id}")
    end

    test "a used source names each count and offers no Delete", %{conn: conn} do
      used = source_fixture(name: "Used #{System.unique_integer([:positive])}")
      species_source_fixture(species_fixture(), used)
      species_source_fixture(species_fixture(), used)
      claim_fixture(source_id: used.id)

      {:ok, view, _html} = open(conn, used.id)
      view |> element(~s|[phx-value-what="source_delete"]|) |> render_click()

      assert has_element?(
               view,
               "#confirm-source-delete",
               "#{used.name} can't be deleted: 2 species have its data, and it makes 1 claim. Delete those first."
             )

      refute has_element?(view, "#confirm-source-delete button", "Delete")
      assert fresh(used)
    end

    test "a source with sections names them", %{conn: conn, source: source} do
      section_fixture() |> Ecto.Changeset.change(source_id: source.id) |> Oaks.Repo.update!()

      {:ok, view, _html} = open(conn, source.id)
      view |> element(~s|[phx-value-what="source_delete"]|) |> render_click()

      assert has_element?(view, "#confirm-source-delete", "it has 1 section")
    end

    test "a source that gains a claim after the confirm opened is still refused",
         %{conn: conn, source: source} do
      {:ok, view, _html} = open(conn, source.id)
      view |> element(~s|[phx-value-what="source_delete"]|) |> render_click()
      claim_fixture(source_id: source.id)

      view |> element("#confirm-source-delete button", "Delete") |> render_click()

      assert has_element?(view, ~s|[data-field-error="delete"]|, "it has claims")
      assert fresh(source)
    end
  end

  describe "ways in" do
    test "the top bar links to the sources page", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/workbench")
      assert has_element?(view, ~s|#top-bar-sources[href="/workbench/sources"]|)
    end

    test "the palette finds a source by name and opens it", %{conn: conn, source: source} do
      {:ok, view, _html} = live(conn, ~p"/workbench")
      render_hook(view, "wb:palette", %{})

      html = view |> element("#palette form") |> render_change(%{q: source.name})
      assert html =~ "source ·"

      view |> with_target("#palette") |> render_hook("choose", %{"peek" => false})
      assert_redirect(view, Workbench.sources_path(source.id))
    end

    test "the palette offers the sources page for \"sources\"", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/workbench")
      render_hook(view, "wb:palette", %{})

      html = view |> element("#palette form") |> render_change(%{q: "sources"})
      assert html =~ "every source"
    end

    test "a species' Source text links to its source and to a new one",
         %{conn: conn, source: source} do
      species = species_fixture()
      species_source_fixture(species, source, leaves: "Leaves.")

      {:ok, view, _html} =
        live(conn, Workbench.species_path(species.scientific_name, {:entry, "text"}))

      assert has_element?(
               view,
               ~s|#text-#{source.id} a[href="#{Workbench.sources_path(source.id)}"]|,
               "the source"
             )

      assert has_element?(
               view,
               ~s|#new-source-link[href="#{Workbench.sources_path(:new)}"]|,
               "Not listed? New source"
             )
    end
  end

  describe "two tabs" do
    test "a write in one refreshes the other's list", %{conn: conn, source: source} do
      {:ok, view, _html} = open(conn, source.id)
      {:ok, other, _html} = open(conn, nil)

      save(view, :name, "Renamed #{source.id}")

      assert has_element?(other, "#source-row-#{source.id}", "Renamed #{source.id}")
    end

    test "a delete in one moves the other off the gone source", %{conn: conn, source: source} do
      {:ok, view, _html} = open(conn, source.id)
      {:ok, other, _html} = open(conn, source.id)

      view |> element(~s|[phx-value-what="source_delete"]|) |> render_click()
      view |> element("#confirm-source-delete button", "Delete") |> render_click()

      assert_patch(other, Workbench.sources_path())
      assert render(other) =~ "#{source.name} was deleted."
    end
  end
end
