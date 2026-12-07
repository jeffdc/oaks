defmodule OaksWeb.SourceFormLiveTest do
  @moduledoc """
  Tests for SourceFormLive (create/edit sources).
  """
  use OaksWeb.ConnCase

  import Phoenix.LiveViewTest
  import Oaks.AccountsFixtures
  import Oaks.SourcesFixtures

  alias Oaks.Sources

  setup do
    %{source: source_fixture()}
  end

  defp authenticated_conn(conn) do
    log_in_user(conn, user_fixture())
  end

  describe "unauthenticated" do
    test "new redirects immediately", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/sources"}}} = live(conn, ~p"/sources/new")
    end

    test "edit redirects immediately", %{conn: conn, source: source} do
      assert {:error, {:live_redirect, %{to: "/sources"}}} =
               live(conn, ~p"/sources/#{source.id}/edit")
    end

    test "the static render redirects with a flash", %{conn: conn} do
      conn = get(conn, ~p"/sources/new")

      assert redirected_to(conn) == ~p"/sources"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "must be authenticated"
    end
  end

  describe "new (authenticated)" do
    test "creates a source", %{conn: conn} do
      {:ok, view, _html} = conn |> authenticated_conn() |> live(~p"/sources/new")

      {:error, {:live_redirect, %{to: "/sources/" <> id}}} =
        view
        |> form("#source-form", source: %{name: "Field Notes", source_type: "Book", kind: "book"})
        |> render_submit()

      assert Sources.get_source(String.to_integer(id)).name == "Field Notes"
    end

    test "saves the kind and the authored date", %{conn: conn} do
      {:ok, view, _html} = conn |> authenticated_conn() |> live(~p"/sources/new")

      {:error, {:live_redirect, %{to: "/sources/" <> id}}} =
        view
        |> form("#source-form",
          source: %{name: "Flora Notes", source_type: "Book", kind: "flora", authored: "1950-06"}
        )
        |> render_submit()

      source = Sources.get_source(String.to_integer(id))

      assert {source.kind, source.authored_date, source.authored_precision} ==
               {"flora", ~D[1950-06-01], :month}
    end

    test "shows an authored date it can't read", %{conn: conn} do
      {:ok, view, _html} = conn |> authenticated_conn() |> live(~p"/sources/new")

      html =
        view
        |> form("#source-form",
          source: %{name: "x", source_type: "Book", kind: "book", authored: "June 1950"}
        )
        |> render_change()

      assert html =~ "must be YYYY, YYYY-MM or YYYY-MM-DD"
    end

    test "shows validation errors for a missing name", %{conn: conn} do
      {:ok, view, _html} = conn |> authenticated_conn() |> live(~p"/sources/new")

      html =
        view
        |> form("#source-form", source: %{name: "", source_type: "Book", kind: "book"})
        |> render_submit()

      assert html =~ "can&#39;t be blank"
    end
  end

  describe "edit (authenticated)" do
    test "updates the source", %{conn: conn, source: source} do
      {:ok, view, _html} =
        conn |> authenticated_conn() |> live(~p"/sources/#{source.id}/edit")

      path = "/sources/#{source.id}"

      assert {:error, {:live_redirect, %{to: ^path}}} =
               view
               |> form("#source-form", source: %{author: "Updated Author"})
               |> render_submit()

      assert Sources.get_source(source.id).author == "Updated Author"
    end

    test "shows the authored date and keeps it when another field changes", %{conn: conn} do
      source = source_fixture(authored: "1897-05")

      {:ok, view, html} = conn |> authenticated_conn() |> live(~p"/sources/#{source.id}/edit")
      assert html =~ ~s(value="1897-05")

      view |> form("#source-form", source: %{author: "Someone"}) |> render_submit()

      updated = Sources.get_source(source.id)

      assert {updated.author, updated.authored_date, updated.authored_precision} ==
               {"Someone", ~D[1897-05-01], :month}
    end

    test "redirects for unknown or invalid ids", %{conn: conn} do
      for path <- [~p"/sources/0/edit", "/sources/abc/edit"] do
        assert {:error, {:live_redirect, %{to: "/sources"}}} =
                 conn |> authenticated_conn() |> live(path)
      end
    end
  end
end
