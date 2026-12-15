defmodule OaksWeb.Workbench.ObservationEditorTest do
  @moduledoc """
  Jeff's observations in the workbench: listed on a species' and a taxon's
  page, set aside and back with their comments, and classified (placed,
  traits, look-alikes and tags) with the pickers, each change sent as the
  page sends it.
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.MaterialsFixtures
  import Oaks.ObservationsFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Materials
  alias Oaks.Observations
  alias OaksWeb.Workbench

  setup :register_and_log_in_user

  setup do
    n = System.unique_integer([:positive])
    species = species_fixture()
    other = species_fixture()
    taxon = taxon_fixture(level: "section")
    part = part_fixture(key: "twig-#{n}", name: "twig #{n}")

    character =
      character_fixture(part_id: part.id, key: "twig-#{n}.hairs", label: "twig hairs #{n}")

    observation =
      observation_fixture(
        species_id: species.id,
        observed_on: ~D[2025-06-01],
        place_guess: "Monroe Lake, IN",
        inat_taxon_name: "Quercus imbricaria",
        jeff_taxon_name: "Quercus × leana",
        annotations: [%{attribute: "Leaves", value: "Green Leaves"}],
        description: "Two trees by the dam.",
        photos: [
          %{
            inat_id: 7,
            url: "https://inaturalist-open-data.s3.amazonaws.com/photos/7/square.jpg",
            attribution: "(c) Jeff"
          }
        ]
      )

    older = observation_fixture(species_id: species.id, observed_on: ~D[2024-06-01])

    comment =
      material_fixture(
        text: "Hairy twigs, a hybrid #{n}.",
        inat_observation_id: observation.inat_id,
        url: "https://www.inaturalist.org/observations/#{observation.inat_id}"
      )

    material_link_fixture(material_id: comment.id, species_id: species.id)

    %{
      n: n,
      species: species,
      other: other,
      taxon: taxon,
      part: part,
      character: character,
      observation: observation,
      older: older,
      comment: comment
    }
  end

  defp open(conn, species, selection),
    do: live(conn, Workbench.species_path(species.scientific_name, selection))

  defp observations(conn, species), do: open(conn, species, {:entry, "observations"})

  defp obs(o), do: "#observation-#{o.id}"

  # Opens an observation for classifying, as its "classify" button does.
  defp classify(view, o) do
    view |> element(obs(o) <> " [data-observation-open]") |> render_click()
    view
  end

  # Sends a picker's Enter with `text` typed, as its form does.
  defp pick(view, o, field, input, text) do
    view
    |> form("#observation-#{o.id}-#{field}-input-form", %{input => text})
    |> render_submit()
  end

  describe "a species page" do
    test "lists its observations, newest observed first, with what iNat says and Jeff's comments",
         %{conn: conn} = ctx do
      {:ok, view, html} = observations(conn, ctx.species)

      assert has_element?(view, ~s|#navigator a[href$="e=observations"]|, "2")
      assert has_element?(view, obs(ctx.observation), "Monroe Lake, IN")
      assert has_element?(view, obs(ctx.observation), "research grade")

      assert has_element?(
               view,
               obs(ctx.observation) <> " [data-annotations]",
               "Leaves: Green Leaves"
             )

      assert has_element?(
               view,
               obs(ctx.observation) <> " [data-description]",
               "Two trees by the dam."
             )

      assert has_element?(view, obs(ctx.observation), "Quercus imbricaria")
      assert has_element?(view, obs(ctx.observation), "Quercus × leana")

      assert has_element?(
               view,
               obs(ctx.observation) <>
                 ~s| a[href="https://www.inaturalist.org/observations/#{ctx.observation.inat_id}"]|
             )

      assert has_element?(
               view,
               obs(ctx.observation) <> ~s| img[src$="photos/7/square.jpg"]|
             )

      assert has_element?(
               view,
               obs(ctx.observation) <> ~s| [data-material="#{ctx.comment.external_key}"]|,
               "Hairy twigs"
             )

      [newest, oldest] =
        for o <- [ctx.observation, ctx.older], do: :binary.match(html, "observation-#{o.id}\"")

      assert newest < oldest
    end

    test "sets an observation aside, folded apart, and its comments with it, then back as they were",
         %{conn: conn} = ctx do
      own_aside =
        material_fixture(
          inat_observation_id: ctx.observation.inat_id,
          set_aside: true,
          set_aside_by: "jeff"
        )

      material_link_fixture(material_id: own_aside.id, species_id: ctx.species.id)

      {:ok, view, _html} = observations(conn, ctx.species)

      view
      |> element(obs(ctx.observation) <> " button[phx-click='w:obs_aside']")
      |> render_click()

      assert Observations.get_observation(ctx.observation.id).set_aside
      assert has_element?(view, "#observations-set-aside " <> obs(ctx.observation), "restore")

      {:ok, view, _html} = open(conn, ctx.species, {:entry, "material"})
      comment = ~s|[data-material="#{ctx.comment.external_key}"]|

      assert has_element?(
               view,
               "#material-all-set-aside " <> comment,
               "its observation is set aside"
             )

      refute Materials.get_material(ctx.comment.id).set_aside

      {:ok, view, _html} = observations(conn, ctx.species)

      view
      |> element(obs(ctx.observation) <> " button[phx-click='w:obs_aside']")
      |> render_click()

      {:ok, view, _html} = open(conn, ctx.species, {:entry, "material"})
      refute has_element?(view, "#material-all-set-aside " <> comment)

      assert has_element?(
               view,
               ~s|#material-all-set-aside [data-material="#{own_aside.external_key}"]|
             )

      assert Materials.get_material(own_aside.id).set_aside_by == "jeff"
    end

    test "flags a set-aside observation with new comments", %{conn: conn} = ctx do
      aside = observation_fixture(species_id: ctx.species.id, set_aside: true)
      material_fixture(inat_observation_id: aside.inat_id, triage_state: "new")
      quiet = observation_fixture(species_id: ctx.species.id, set_aside: true)

      {:ok, view, _html} = observations(conn, ctx.species)

      assert has_element?(
               view,
               "#observations-set-aside summary [data-flag]",
               "1 with new comments"
             )

      assert has_element?(view, obs(aside) <> " [data-flag=new-comments]", "new comments (1)")
      refute has_element?(view, obs(quiet) <> " [data-flag]")
    end

    test "places an observation at a taxon with the taxon picker, or clears it",
         %{conn: conn} = ctx do
      {:ok, view, _html} = observations(conn, ctx.species)
      classify(view, ctx.older)
      pick(view, ctx.older, "place", "subject", "sect. #{ctx.taxon.name}")

      assert %{taxon_id: taxon_id, species_id: nil} = Observations.get_observation(ctx.older.id)
      assert taxon_id == ctx.taxon.id
      refute has_element?(view, obs(ctx.older))

      {:ok, view, _html} = live(conn, Workbench.taxon_path([ctx.taxon.name]))
      assert has_element?(view, "#observations " <> obs(ctx.older))
      classify(view, ctx.older)
      view |> element(obs(ctx.older) <> " button", "clear") |> render_click()

      assert %{taxon_id: nil, species_id: nil} = Observations.get_observation(ctx.older.id)
    end

    test "the taxon picker lists species and taxa as typed", %{conn: conn} = ctx do
      {:ok, view, _html} = observations(conn, ctx.species)
      classify(view, ctx.observation)

      view
      |> form("#observation-#{ctx.observation.id}-lookalike-input-form", %{
        "subject" => ctx.other.scientific_name
      })
      |> render_change()

      assert has_element?(view, "[role=option]", "Q. #{ctx.other.scientific_name}")
      refute has_element?(view, "[role=option]", "as a new")
    end

    test "adds a trait it shows and removes it", %{conn: conn} = ctx do
      {:ok, view, _html} = observations(conn, ctx.species)
      classify(view, ctx.observation)
      pick(view, ctx.observation, "trait", "trait", ctx.character.label)

      assert [%{character_id: character_id}] =
               Observations.get_observation(ctx.observation.id).traits

      assert character_id == ctx.character.id

      assert has_element?(
               view,
               obs(ctx.observation) <> " [data-observation-row]",
               ctx.character.label
             )

      view
      |> element(obs(ctx.observation) <> " [data-observation-row] button")
      |> render_click()

      assert Observations.get_observation(ctx.observation.id).traits == []
    end

    test "adds a look-alike, and refuses its own taxon under the field", %{conn: conn} = ctx do
      {:ok, view, _html} = observations(conn, ctx.species)
      classify(view, ctx.observation)
      pick(view, ctx.observation, "lookalike", "subject", "Q. #{ctx.other.scientific_name}")

      assert [%{species_id: other_id}] =
               Observations.get_observation(ctx.observation.id).lookalikes

      assert other_id == ctx.other.id

      pick(view, ctx.observation, "lookalike", "subject", "Q. #{ctx.species.scientific_name}")

      assert has_element?(
               view,
               ~s|[data-field-error="observation-#{ctx.observation.id}-lookalike"]|,
               "own taxon"
             )

      assert length(Observations.get_observation(ctx.observation.id).lookalikes) == 1
    end

    test "tags the whole observation or any part or character, suggested from the tags in use",
         %{conn: conn} = ctx do
      used = "gall#{ctx.n}"
      observation_tag_fixture(ctx.older, used)

      {:ok, view, _html} = observations(conn, ctx.species)
      classify(view, ctx.observation)

      view
      |> form("#observation-#{ctx.observation.id}-tag-input-form", %{"tag" => "gall#{ctx.n}"})
      |> render_change()

      assert has_element?(view, "[role=option]", used)

      view
      |> form("#observation-#{ctx.observation.id}-tag-input-form", %{
        "tag" => "Exemplar",
        "on" => "character:#{ctx.character.id}"
      })
      |> render_submit()

      pick(view, ctx.observation, "tag", "tag", used)

      tags = Observations.get_observation(ctx.observation.id).tags
      assert Enum.any?(tags, &(&1.tag == "exemplar" and &1.character_id == ctx.character.id))
      assert Enum.any?(tags, &(&1.tag == used and is_nil(&1.character_id)))

      assert has_element?(
               view,
               obs(ctx.observation) <> " [data-observation-row]",
               "exemplar on #{ctx.character.label}"
             )
    end

    test "Esc closes the observation being classified", %{conn: conn} = ctx do
      {:ok, view, _html} = observations(conn, ctx.species)
      classify(view, ctx.observation)
      assert has_element?(view, "#observation-#{ctx.observation.id}-place-input")

      render_hook(view, "wb:escape", %{})
      refute has_element?(view, "#observation-#{ctx.observation.id}-place-input")
    end

    test "a character's view shows the observations that show it or are tagged on it",
         %{conn: conn} = ctx do
      observation_trait_fixture({:character, ctx.character.id}, ctx.observation)
      tagged = observation_fixture(species_id: ctx.species.id)
      observation_tag_fixture(tagged, "exemplar", {:character, ctx.character.id})

      {:ok, view, _html} = open(conn, ctx.species, {:character, ctx.character.key})

      assert has_element?(view, "#context-panel " <> obs(ctx.observation))
      assert has_element?(view, "#context-panel " <> obs(tagged))
      refute has_element?(view, "#context-panel " <> obs(ctx.older))

      {:ok, view, _html} = open(conn, ctx.species, {:part, ctx.part.key})
      assert has_element?(view, "#context-panel " <> obs(tagged))
    end
  end

  describe "a taxon page" do
    test "lists the observations placed at it and sets one aside", %{conn: conn} = ctx do
      on_taxon = observation_fixture(taxon_id: ctx.taxon.id)

      {:ok, view, _html} = live(conn, Workbench.taxon_path([ctx.taxon.name]))
      assert has_element?(view, "#observations " <> obs(on_taxon))

      view |> element(obs(on_taxon) <> " button[phx-click='w:obs_aside']") |> render_click()

      assert has_element?(view, "#observations-set-aside " <> obs(on_taxon), "restore")
      assert Observations.get_observation(on_taxon.id).set_aside
    end
  end
end
