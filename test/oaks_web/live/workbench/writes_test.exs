defmodule OaksWeb.Workbench.WritesTest do
  @moduledoc """
  W1 for the workbench's writing gate: every writing event, forged with no
  editor's scope, is refused and changes nothing; no `w:` event is handled
  outside `Writes.events/0`; and the keys' list names the editors' and the
  writing view's keys.
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import OaksWeb.WorkbenchWrites
  import Oaks.ClaimsFixtures
  import Oaks.ObservationsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Accounts.Scope
  alias Oaks.Citations.Citation
  alias Oaks.Claims.{Claim, ClaimValue, ValueTag}
  alias Oaks.Observations.{Lookalike, Observation, Tag, Trait}
  alias Oaks.Repo
  alias Oaks.Sections.Section
  alias Oaks.Sources.{Source, SpeciesSource}
  alias Oaks.Species.{Name, Species}
  alias Oaks.Taxonomy.Taxon
  alias Oaks.Vocabulary.{Character, Part, Term}
  alias OaksWeb.Workbench.{Keys, Writes}

  @params %{
    "target" => "character:leaf.anything",
    "term" => "hairy",
    "name" => "hairy",
    "term_id" => "1",
    "text" => "3–4",
    "relation" => "intermediate",
    "value" => "1",
    "value_id" => "1",
    "tag" => "1",
    "note" => "a note",
    "certainty" => "3",
    "cited" => "observation:5",
    "citation" => "1",
    "claim" => "1",
    "claim_form" => %{"value_as_written" => "x"},
    "character" => "leaf.anything",
    "source" => "1",
    "words" => "some words",
    "section" => "1",
    "kind" => "notes",
    "agent_text" => "false",
    "material" => "1",
    "aside" => "true",
    "observation" => "1",
    "subject" => "Q. alba",
    "trait" => "1",
    "lookalike" => "1",
    "on" => "",
    "choice" => "inat",
    "species" => %{"scientific_name" => "renamed", "is_hybrid" => "false"},
    "field" => "author",
    "synonyms" => "a, b",
    "links" => %{"0" => %{"name" => "x", "url" => "https://example.com"}},
    "names" => "an oak",
    "taxon" => %{"name" => "Renamed", "parent_id" => "1", "level" => "complex"},
    "content" => "changed",
    "passage" => "Leaves",
    "part" => "leaf",
    "label" => "renamed",
    "new_character" => %{"property_id" => "1", "label" => "x", "key" => "leaf.x"},
    "to" => "oak_compendium"
  }

  # The sources page's events name their source (`source`), set below.
  @source_params %{
    "field" => "name",
    "value" => "renamed",
    "source" => %{"name" => "new source", "kind" => "book", "source_type" => "Book"}
  }

  setup do
    oak_compendium_fixture()
    species = species_fixture()
    character = character_fixture()
    conclusion_fixture(species_id: species.id, character_id: character.id)
    claim_fixture(species_id: species.id, character_id: character.id)
    species_source_fixture(species, source_fixture(), leaves: "Leaves.", local_names: ["an oak"])
    taxon = taxon_fixture(level: "section", content: "Leaves lobed.")
    unused = source_fixture()

    %{
      taxon: taxon,
      workspace: Oaks.Workbench.taxon_workspace([taxon.name]),
      unused: unused,
      sources: Oaks.Workbench.sources()
    }
  end

  test "every writing event is refused without an editor's scope, and changes nothing", ctx do
    before = counts()

    # Forged on no page, on a taxon page and on the sources page, whose
    # events are their own.
    for scope <- [nil, %Scope{user: nil}],
        page <- [%{}, %{workspace: ctx.workspace}],
        event <- Writes.events() do
      assert {:halt, socket} = forge(event, @params, Map.put(page, :current_scope, scope)), event
      assert socket.assigns.flash["error"] =~ "Log in to edit", event
    end

    # Each of the sources page's events, with the source named both ways
    # its handlers read it: a source's id, and the new source's form.
    for scope <- [nil, %Scope{user: nil}],
        event <- ~w(w:source_field w:source_create w:source_delete),
        params <- [
          Map.put(@source_params, "source", to_string(ctx.unused.id)),
          @source_params
        ] do
      page = %{workspace: ctx.sources, current_scope: scope}
      assert {:halt, socket} = forge(event, params, page), event
      assert socket.assigns.flash["error"] =~ "Log in to edit", event
    end

    assert counts() == before
    assert %{name: name, content: "Leaves lobed."} = Oaks.Taxonomy.get_taxon_by_id(ctx.taxon.id)
    assert name == ctx.taxon.name
    assert Oaks.Sources.get_source(ctx.unused.id) == ctx.unused
  end

  test "a switch on a species page, forged with no editor's scope, changes nothing" do
    species = species_fixture()
    row = species_source_fixture(species, source_fixture(), leaves: "L.", is_preferred: true)
    page = %{workspace: Oaks.Workbench.species_workspace(species.scientific_name)}
    before = counts()

    for scope <- [nil, %Scope{user: nil}], to <- ["oak_compendium", to_string(row.source_id)] do
      assert {:halt, socket} =
               forge("w:switch", %{"to" => to}, Map.put(page, :current_scope, scope))

      assert socket.assigns.flash["error"] =~ "Log in to edit"
    end

    assert counts() == before
    assert Repo.get!(SpeciesSource, row.id).is_preferred
  end

  test "an event not in the list is halted unhandled; anything else passes on" do
    scope = %Scope{user: %Oaks.Accounts.User{id: 1, email: "editor@example.com"}}
    before = counts()

    ExUnit.CaptureLog.capture_log(fn ->
      assert {:halt, socket} = forge("w:drop_everything", @params, %{current_scope: scope})
      refute socket.assigns.flash["error"]
    end)

    assert {:cont, _socket} = forge("wb:escape", %{}, %{current_scope: nil})
    assert counts() == before
  end

  test "a section's event on a page with no sections is refused, not crashed on", ctx do
    scope = Oaks.AccountsFixtures.editor_scope_fixture()
    before = counts()

    for page <- [%{}, %{workspace: ctx.sources}],
        {event, params} <- [
          {"w:section_add", %{"kind" => "notes"}},
          {"w:section_insert", %{"section" => "1", "claim" => "1"}},
          {"w:section_draft", %{"section" => "1"}},
          {"w:cite", %{"target" => "section:1", "cited" => "observation:5"}}
        ] do
      assert {:halt, socket} = forge(event, params, Map.put(page, :current_scope, scope)), event
      assert %{event: "isn't a writing event of this page"} = socket.assigns.save_error, event
    end

    assert counts() == before
  end

  test "adding an observation is every page's, even one with no workspace", ctx do
    scope = Oaks.AccountsFixtures.editor_scope_fixture()

    for page <- [%{}, %{workspace: ctx.sources}, %{workspace: ctx.workspace}] do
      assert {:halt, socket} =
               forge("w:obs_add", %{"choice" => "inat"}, Map.put(page, :current_scope, scope))

      assert %{"observation-add" => "fetch an observation first"} = socket.assigns.save_error
    end
  end

  test "no w: event is sent or handled outside the gate's list" do
    sent =
      for path <-
            Path.wildcard("lib/oaks_web/**/*.ex") ++ ["assets/js/app.js"],
          [_, name] <- Regex.scan(~r/"(w:[a-z_]+)"/, File.read!(path)),
          uniq: true,
          do: name

    assert sent != []
    assert sent -- Writes.events() == []

    handlers =
      for path <- Path.wildcard("lib/oaks_web/**/*.ex"),
          path != "lib/oaks_web/live/workbench/writes.ex",
          File.read!(path) =~ ~r/handle_event\("w:/,
          do: path

    assert handlers == []
  end

  test "an observation's writes on its page, forged with no editor's scope, change nothing" do
    species = species_fixture()
    other = species_fixture()
    character = character_fixture()
    observation = observation_fixture(species_id: species.id)
    trait = observation_trait_fixture({:character, character.id}, observation)
    lookalike = observation_lookalike_fixture({:species, other.id}, observation)
    tag = observation_tag_fixture(observation, "exemplar")
    page = %{workspace: Oaks.Workbench.species_workspace(species.scientific_name)}
    id = to_string(observation.id)
    before = counts()

    for scope <- [nil, %Scope{user: nil}],
        {event, params} <- [
          {"w:obs_aside", %{"aside" => "true"}},
          {"w:obs_place", %{"subject" => "Q. #{other.scientific_name}", "pick" => "true"}},
          {"w:obs_place", %{"clear" => "true"}},
          {"w:obs_lookalike", %{"subject" => "Q. #{species.scientific_name}", "pick" => "true"}},
          {"w:obs_trait", %{"trait" => character.label, "pick" => "true"}},
          {"w:obs_tag", %{"tag" => "new", "new" => "true"}},
          {"w:obs_remove", %{"trait" => to_string(trait.id)}},
          {"w:obs_remove", %{"lookalike" => to_string(lookalike.id)}},
          {"w:obs_remove", %{"tag" => to_string(tag.id)}},
          {"w:obs_place", %{"choice" => "inat"}},
          {"w:obs_add", %{"choice" => "none"}}
        ] do
      params = Map.put(params, "observation", id)
      assert {:halt, socket} = forge(event, params, Map.put(page, :current_scope, scope)), event
      assert socket.assigns.flash["error"] =~ "Log in to edit", event
    end

    assert counts() == before

    assert %{set_aside: false, species_id: species_id} =
             Oaks.Observations.get_observation(observation.id)

    assert species_id == species.id
  end

  describe "the keys" do
    setup :register_and_log_in_user

    test "the ? list shows the editors' and the writing view's keys", %{conn: conn} do
      for key <- ~w(c u e # @ w p x 1 2),
          do: assert(Enum.any?(Keys.listed(:page), &(key in &1.keys)), key)

      {:ok, view, _html} = live(conn, ~p"/workbench")
      render_hook(view, "wb:keys", %{})

      for does <- [
            "Cite the selected passage",
            "use the focused source claim",
            "Open the cite picker",
            "the writing view",
            "pin or unpin the focused item",
            "Set the focused material (with its duplicates) or observation aside",
            "classify the focused observation",
            "tag field of the focused value or open observation",
            "place it at iNat's taxon (1) or Jeff's ID (2)"
          ] do
        assert has_element?(view, "#key-list", does)
      end
    end
  end

  defp counts do
    for schema <- [
          Claim,
          ClaimValue,
          ValueTag,
          Term,
          Citation,
          Section,
          Species,
          SpeciesSource,
          Name,
          Taxon,
          Part,
          Character,
          Source,
          Observation,
          Trait,
          Lookalike,
          Tag
        ],
        into: %{},
        do: {schema, Repo.aggregate(schema, :count)}
  end
end
