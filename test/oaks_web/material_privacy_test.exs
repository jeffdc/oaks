defmodule OaksWeb.MaterialPrivacyTest do
  @moduledoc """
  Jeff's material never reaches a public route, the public API or the
  private API.

  The walk builds a world from fixtures with one material whose every
  text column (text, URL, location, Jeff's and the community's IDs, key)
  carries a unique marker, linked about a species, a
  taxon and a character, and a passage of it holding the marker cited by an
  Oak Compendium conclusion and section (a citation's quote is material
  text), then requests every GET route in the router,
  logged out and logged in (and with an agent token on the private API),
  its parameters filled from that world, with a word of the text as `q` on
  search routes. The marker is never in a request, so a page that echoes
  its query can't trip it. Live routes are rendered connected. No response
  outside `/workbench` may contain the marker, and logged out, a forged
  `"wb:palette"` opens no palette there: the workbench's palette opens
  over the public pages only for a logged-in editor
  (`OaksWeb.Workbench.SitePalette`). Every `/workbench` route
  goes to the login page when logged out, and shows the marker when logged
  in (on the page, or in its palette, searching for the word), proof that
  the marker would be seen. A route
  with a parameter the walk can't fill fails, so a new route is never
  skipped silently.

  The world's species is switched to Oak Compendium, so its page renders
  the entry:
  the section and conclusion also cite another source's claim and an
  observation, and its taxon has a section citing the passage too. A
  positive control proves the walk reached the entry, and a second species,
  not switched, holds a draft marker that only an editor's preview shows.

  The import endpoint is a POST, so the walk doesn't reach it: a test of
  its own dry-runs an update to the material, which only a token with
  `materials:read` may send, and whose report never shows stored values.
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.AccountsFixtures
  import Oaks.ArticlesFixtures
  import Oaks.CitationsFixtures
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SectionsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Claims

  setup do
    n = System.unique_integer([:positive])
    word = "zqword#{n}"
    marker = "zqleak#{n}"
    tree = taxon_tree_fixture()
    species = species_fixture(taxon_id: tree.section.id)
    source = source_fixture()
    species_source_fixture(species, source, leaves: "Leaves.")
    article = article_fixture()
    leaf = part_fixture(key: "leaf", name: "leaf", position: 0)
    character = character_fixture(key: "leaf.shape", label: "shape", part_id: leaf.id)

    # The marker is in every text column a material has.
    material =
      material_fixture(
        text: "Jeff's private note #{word} #{marker}.",
        url: "https://example.org/#{marker}",
        location: "Place #{marker}",
        jeff_id_as_written: "Quercus #{marker}",
        community_id_as_written: "Quercus #{marker}x",
        external_key: "c#{marker}"
      )

    material_link_fixture(material_id: material.id, species_id: species.id)
    material_link_fixture(material_id: material.id, taxon_id: tree.section.id)

    material_link_fixture(
      material_id: material.id,
      species_id: species.id,
      character_id: character.id
    )

    # Citations quote material: a passage holding the marker, cited by a
    # conclusion and by a section of the species.
    conclusion = conclusion_fixture(species_id: species.id, character_id: character.id)
    section = section_fixture(species_id: species.id, text: "Our words #{n}.")
    taxon_section = section_fixture(taxon_id: tree.section.id, text: "Taxon words #{n}.")

    for citer <- [
          %{claim_id: conclusion.id},
          %{section_id: section.id},
          %{section_id: taxon_section.id}
        ] do
      citation_fixture(Map.merge(citer, %{material_id: material.id, quote: marker, hint: 0}))
    end

    # The species is switched, so its page shows the entry: the section,
    # the conclusion's value, and what they cite besides the passage.
    species_source_fixture(species, oak_compendium_fixture(), is_preferred: true)
    term = term_fixture(property_id: character.property_id, name: "obovate#{n}")

    {:ok, _} =
      Claims.replace_values(editor_scope_fixture(), conclusion.id, [
        %{kind: "term", term_id: term.id}
      ])

    cited_source = source_fixture(name: "Cited flora #{n}")

    cited =
      claim_fixture(
        species_id: species.id,
        character_id: character.id,
        source_id: cited_source.id
      )

    citation_fixture(claim_id: conclusion.id, cited_claim_id: cited.id)
    citation_fixture(section_id: section.id, inat_observation_id: 4242)

    # A second species, not switched: its section is a draft, citing the
    # passage too.
    draft = "zqdraft#{n}"
    unswitched = species_fixture(taxon_id: tree.section.id)
    species_source_fixture(unswitched, source, leaves: "Their leaves.")
    draft_section = section_fixture(species_id: unswitched.id, text: "Draft #{draft}.")

    citation_fixture(%{
      section_id: draft_section.id,
      material_id: material.id,
      quote: marker,
      hint: 0
    })

    user = user_fixture()
    {token, _} = api_token_fixture(user)

    world = %{
      species: species,
      taxon: tree.section,
      taxon_path: [tree.subgenus.name, tree.section.name],
      source: source,
      article: article
    }

    %{
      word: word,
      marker: marker,
      world: world,
      user: user,
      api_token: token,
      material: material,
      shown: ["Our words #{n}.", term.name, cited_source.name, "iNaturalist observation 4242"],
      taxon_shown: "Taxon words #{n}.",
      draft: draft,
      unswitched: unswitched
    }
  end

  test "a switched species' entry shows, a draft only in an editor's preview, material never",
       %{conn: conn, marker: marker, world: world, user: user} = ctx do
    name = world.species.scientific_name
    {:ok, view, html} = live(conn, ~p"/species/#{name}")

    for text <- ctx.shown, do: assert(render(view) =~ text, "the entry doesn't show #{text}")
    refute html =~ marker
    refute render(view) =~ marker

    {:ok, view, html} =
      live(conn, "/taxonomy/" <> Enum.map_join(world.taxon_path, "/", &URI.encode/1))

    assert html =~ ctx.taxon_shown
    refute html =~ marker
    refute render(view) =~ marker

    draft_name = ctx.unswitched.scientific_name
    logged_in = log_in_user(conn, user)

    for {who, conn} <- [logged_out: conn, logged_in: logged_in],
        path <- [~p"/species/#{draft_name}", ~p"/species/#{draft_name}?preview=1"] do
      {:ok, view, html} = live(conn, path)
      page = html <> render(view)
      refute page =~ marker, "#{path} (#{who}) shows material"
      refute get(conn, path) |> html_response(200) =~ marker

      if who == :logged_in and String.ends_with?(path, "preview=1"),
        do: assert(page =~ ctx.draft, "#{path} (#{who}) doesn't show the draft"),
        else: refute(page =~ ctx.draft, "#{path} (#{who}) shows the draft")
    end
  end

  test "an import can't read material back", %{conn: conn, user: user, marker: marker} = ctx do
    # A dry run that changes every field the marker is in, by id, so the
    # marker is never in the request.
    body =
      Jason.encode!(%{
        "materials" => [
          %{
            "id" => ctx.material.id,
            "url" => "https://example.org/new",
            "location" => "New place",
            "jeff_id_as_written" => "Quercus new",
            "community_id_as_written" => "Quercus newer"
          }
        ]
      })

    {submit_only, _} = api_token_fixture(user, %{"scopes" => ["packages:submit"]})
    {trusted, _} = api_token_fixture(user, %{"scopes" => ["packages:submit", "materials:read"]})

    for {raw, status} <- [{submit_only, 403}, {trusted, 200}] do
      response =
        conn
        |> put_req_header("fly-client-ip", "198.51.100.#{System.unique_integer([:positive])}")
        |> put_req_header("content-type", "application/json")
        |> put_req_header("authorization", "Bearer " <> raw)
        |> post(~p"/api/private/v1/import?dry_run=true", body)

      assert response.status == status
      refute response.resp_body =~ marker
    end
  end

  test "no route outside /workbench shows material; every /workbench route does, logged in",
       %{conn: conn, word: word, marker: marker, world: world, user: user, api_token: token} do
    routes =
      for route <- Phoenix.Router.routes(OaksWeb.Router), route.verb == :get, do: route

    assert Enum.any?(routes, &String.starts_with?(&1.path, "/workbench"))
    logged_in = log_in_user(conn, user)

    for route <- routes do
      path = fill(route.path, world) <> query(route.path, word)

      if workbench?(route.path) do
        assert_workbench(route, path, conn, logged_in, word, marker)
      else
        for {who, conn} <- [logged_out: conn, logged_in: logged_in] do
          conn = if private_api?(route.path), do: bearer(conn, token), else: conn
          refute_marker(route, path, conn, marker, who)
        end
      end
    end

    # The palette's check reached the public pages.
    assert Enum.count(routes, &(live?(&1) and site_palette?(&1))) > 10

    # The walk reached the world: the pages and API reads about it answered.
    for path <- [
          "/species/:name",
          "/taxonomy/*path",
          "/search",
          "/api/v1/species/:name/full",
          "/api/v1/taxa/:level/:name",
          "/api/v1/search",
          "/api/private/v1/token"
        ] do
      assert_received {:walked, ^path, :logged_out, 200}
    end
  end

  # -- Requests --

  defp refute_marker(route, path, conn, marker, who) do
    response = get(conn, path)
    refute response_body(response) =~ marker, "#{path} (#{who}) shows material"
    send(self(), {:walked, route.path, who, response.status})

    if live?(route) do
      case live(conn, path) do
        {:ok, view, html} ->
          refute html =~ marker, "#{path} (#{who}, connected) shows material"
          refute render(view) =~ marker, "#{path} (#{who}, connected) shows material"
          refute_palette(view, route, path, who)

        {:error, {kind, _}} when kind in [:redirect, :live_redirect] ->
          :ok
      end
    end
  end

  # Logged out, a forged event opens no palette on a public page.
  defp refute_palette(view, route, path, :logged_out) do
    if site_palette?(route) do
      render_hook(view, "wb:palette", %{})
      refute has_element?(view, "#palette"), "#{path} opens the palette logged out"
    end
  end

  defp refute_palette(_view, _route, _path, _who), do: :ok

  defp assert_workbench(route, path, conn, logged_in, word, marker) do
    assert redirected_to(get(conn, path)) == ~p"/users/log-in",
           "#{path} doesn't send a logged-out visitor to the login page"

    assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(conn, path)

    assert live?(route)
    {:ok, view, html} = live(logged_in, path)

    unless html =~ marker do
      # A page that doesn't list material shows it through its palette.
      render_hook(view, "wb:palette", %{})
      found = view |> element("#palette form") |> render_change(%{q: word})
      assert found =~ marker, "#{path} can't show material when logged in"
    end
  end

  defp response_body(%Plug.Conn{state: state} = conn) when state in [:sent, :chunked],
    do: conn.resp_body || ""

  defp response_body(_conn), do: ""

  defp bearer(conn, token), do: put_req_header(conn, "authorization", "Bearer " <> token)

  defp live?(route), do: route.plug == Phoenix.LiveView.Plug

  # A route in the public live session, which mounts the palette's hook
  # (the dev pages are in none).
  defp site_palette?(route) do
    {_view, _action, _opts, session} = route.metadata.phoenix_live_view

    Enum.any?(
      session.extra[:on_mount] || [],
      &match?(%{id: {OaksWeb.Workbench.SitePalette, _}}, &1)
    )
  end

  defp workbench?(path), do: path == "/workbench" or String.starts_with?(path, "/workbench/")
  defp private_api?(path), do: String.starts_with?(path, "/api/private/")

  defp query(path, word) do
    if String.contains?(path, "search"), do: "?" <> URI.encode_query(q: word), else: ""
  end

  # -- Filling a route's parameters from the world --

  defp fill(path, world) do
    path
    |> String.split("/")
    |> Enum.map_join("/", &fill_segment(&1, path, world))
  end

  defp fill_segment(":" <> param, path, world), do: param_value(param, path, world)

  defp fill_segment("*" <> _glob, _path, world),
    do: Enum.map_join(world.taxon_path, "/", &URI.encode/1)

  defp fill_segment(segment, _path, _world), do: segment

  defp param_value("name", "/api/v1/taxa/" <> _, world), do: URI.encode(world.taxon.name)
  defp param_value("name", _path, world), do: URI.encode(world.species.scientific_name)
  defp param_value("species", _path, world), do: URI.encode(world.species.scientific_name)
  defp param_value("level", _path, world), do: world.taxon.level
  defp param_value("slug", _path, world), do: world.article.slug
  defp param_value("source_id", _path, world), do: to_string(world.source.id)
  defp param_value("id", "/taxonomy/" <> _, world), do: to_string(world.taxon.id)
  defp param_value("id", "/sources/" <> _, world), do: to_string(world.source.id)
  defp param_value("id", "/api/v1/sources/" <> _, world), do: to_string(world.source.id)
  defp param_value("token", "/users/setup/" <> _, _world), do: "not-a-setup-token"

  defp param_value(param, path, _world),
    do: flunk("the walk can't fill :#{param} in #{path}; teach it, so no route is skipped")
end
