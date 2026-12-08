defmodule OaksWeb.Analytics.TrackPageView do
  @moduledoc """
  `on_mount` hook that records LiveView page views.

  Pairs with `OaksWeb.Plugs.Analytics`, which handles non-LiveView
  traffic (controller routes, 404s on unrouted paths). The hook owns
  ALL LiveView mounts — including the initial connected mount and any
  later `live_patch` / `live_redirect` — that render. A LiveView that
  raises instead (an `OaksWeb.NotFoundError` for an unknown species, say)
  is recorded by the plug, with the error page's status: on a first visit
  the page sent is the error page, which never connects; on a
  `live_redirect` the failed mount never renders, so nothing is recorded
  here, and LiveView falls back to a page request, which the plug sees.
  This hook only ever records a 200.

  Why the hook owns LV mounts (and the plug does not): a
  `<.link navigate>` reuses the existing WebSocket and mounts the
  destination LiveView without producing an HTTP request, so the plug
  cannot see it. To avoid the double-tracking that an earlier
  `skip_initial` flag was meant to prevent, the plug now SKIPS LV
  routes entirely (it checks `conn.private[:phoenix_live_view]` in
  `register_before_send/2`).

  How it works:

    * `connected?(socket)` gates the hook: dead-render mounts do
      nothing. The hook attaches only on the connected mount.
    * `attach_hook/4` on `:handle_params` fires once on the connected
      mount and again on every `live_patch` / `push_patch` /
      `live_redirect`.
    * On each firing, the hook compares the new path to the last
      tracked path on the socket. If the path differs (or it is the
      first firing on this socket, where `last_path` is nil), the path
      is marked pending. Same-path patches — for example the analytics
      dashboard's range buttons updating `?range=30` — are in-page
      state, not page views, so the hook skips them.
    * A second hook on `:after_render` inserts the pending row via
      `Oaks.TaskSupervisor`. The `:handle_params` hook runs before the
      LiveView's own `handle_params/3`, which may redirect (a synonym
      URL `push_navigate`s to the canonical species page). A redirect
      skips the render, so the redirecting URL is never recorded and
      the visit counts once, on the page it leads to — the same rule
      `OaksWeb.Plugs.Analytics` applies to redirect responses.

  Visitor hash: computed from `get_connect_info/2` (peer IP and
  user-agent). Stable within the WS session and rotates daily because
  the date is part of the hash input.
  """

  import Phoenix.LiveView

  alias Oaks.Analytics

  # The plug's skip rules (OaksWeb.Plugs.Analytics), /users included.
  @skip_prefixes ["/api", "/assets", "/users", "/workbench"]
  @skip_exact ["/favicon.ico", "/health"]

  @doc false
  def on_mount(:default, _params, _session, socket) do
    if connected?(socket) and not Analytics.bot?(connect_ua(socket)) do
      visitor_hash = compute_visitor_hash(socket)

      socket =
        socket
        |> Phoenix.Component.assign(:__analytics_visitor_hash__, visitor_hash)
        |> Phoenix.Component.assign(:__analytics_last_path__, nil)
        |> Phoenix.Component.assign(:__analytics_pending_path__, nil)
        |> attach_hook(:track_page_view, :handle_params, &track_navigation/3)
        |> attach_hook(:track_page_view_rendered, :after_render, &track_pending/1)

      {:cont, socket}
    else
      {:cont, socket}
    end
  end

  @doc false
  # Public so the path-change logic can be exercised by unit tests
  # without driving a full cross-LiveView navigation through the
  # test harness. Called by `attach_hook/4` internally.
  def track_navigation(_params, uri, socket) do
    path = uri |> URI.parse() |> Map.get(:path) || "/"
    last_path = socket.assigns[:__analytics_last_path__]

    socket =
      if path != last_path and should_track?(path) do
        Phoenix.Component.assign(socket, :__analytics_pending_path__, path)
      else
        socket
      end

    {:cont, Phoenix.Component.assign(socket, :__analytics_last_path__, path)}
  end

  @doc false
  # The `:after_render` hook: records the path `track_navigation/3`
  # marked pending. Public for the same reason as `track_navigation/3`.
  def track_pending(socket) do
    case socket.assigns[:__analytics_pending_path__] do
      nil ->
        socket

      path ->
        spawn_track(path, socket.assigns[:__analytics_visitor_hash__])
        Phoenix.Component.assign(socket, :__analytics_pending_path__, nil)
    end
  end

  defp spawn_track(path, visitor_hash) do
    attrs = %{
      path: path,
      status: 200,
      referrer_host: nil,
      visitor_hash: visitor_hash,
      inserted_at: DateTime.utc_now()
    }

    Analytics.track_async(attrs)
  end

  defp compute_visitor_hash(socket) do
    Analytics.visitor_hash(connect_ip(socket), connect_ua(socket))
  end

  # Socket connect_info only exposes headers starting with "x-", so Fly's
  # fly-client-ip isn't available here; use the first X-Forwarded-For hop
  # (the client, as set by Fly's proxy), then the socket peer.
  defp connect_ip(socket) do
    headers = get_connect_info(socket, :x_headers) || []
    forwarded_ip(headers) || peer_ip(get_connect_info(socket, :peer_data))
  rescue
    _ -> ""
  end

  defp forwarded_ip(headers) do
    case List.keyfind(headers, "x-forwarded-for", 0) do
      {_, value} when value != "" -> value |> String.split(",") |> List.first() |> String.trim()
      _ -> nil
    end
  end

  defp peer_ip(%{address: address}) when not is_nil(address),
    do: address |> :inet.ntoa() |> to_string()

  defp peer_ip(_peer_data), do: ""

  defp connect_ua(socket) do
    case get_connect_info(socket, :user_agent) do
      ua when is_binary(ua) -> ua
      _ -> ""
    end
  rescue
    _ -> ""
  end

  # Mirror the plug's path-based skip rules so plug + hook agree.
  defp should_track?(path) do
    cond do
      path in @skip_exact -> false
      Enum.any?(@skip_prefixes, &String.starts_with?(path, &1 <> "/")) -> false
      Enum.any?(@skip_prefixes, &(path == &1)) -> false
      true -> true
    end
  end
end
