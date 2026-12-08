defmodule OaksWeb.Workbench.Shell do
  @moduledoc """
  What every workbench page shares, as an `on_mount` hook: the palette,
  the `?` key list and Esc, driven by the `WorkbenchKeys` hook's events.

    * `"wb:palette"` opens the palette, `"wb:keys"` toggles the key list.
    * `"wb:escape"` closes the palette, the key list or a peek, in that
      order; with none open, it goes to the page's `:escape_path` (a species
      page's path without its selection), if it has one.
    * The palette's choice arrives as `{OaksWeb.Workbench.Palette, action,
      item}`: `:go` navigates to the item's address (`to`); `:peek` shows it in the
      page's context panel. A page that handles either itself defines
      `handle_palette/3` (`{:noreply, socket}` or `:default`).

  Pages set `:palette_scope` (`Oaks.Workbench.lookup/2`'s scope).
  """

  import Phoenix.Component, only: [assign: 2, assign: 3]
  import Phoenix.LiveView

  alias OaksWeb.Workbench.Palette

  def on_mount(:default, _params, _session, socket) do
    {:cont,
     socket
     |> assign(
       palette_open: false,
       keys_open: false,
       peek: nil,
       palette_scope: :all,
       escape_path: nil
     )
     |> attach_hook(:workbench_keys, :handle_event, &handle_event/3)
     |> attach_hook(:workbench_palette, :handle_info, &handle_info/2)}
  end

  defp handle_event("wb:palette", _params, socket),
    do: {:halt, assign(socket, palette_open: true, keys_open: false)}

  defp handle_event("wb:keys", _params, socket),
    do: {:halt, assign(socket, keys_open: !socket.assigns.keys_open, palette_open: false)}

  defp handle_event("wb:escape", _params, socket) do
    %{palette_open: palette, keys_open: keys, peek: peek, escape_path: path} = socket.assigns

    cond do
      palette -> {:halt, assign(socket, :palette_open, false)}
      keys -> {:halt, assign(socket, :keys_open, false)}
      peek -> {:halt, assign(socket, :peek, nil)}
      path -> {:halt, push_patch(socket, to: path)}
      true -> {:halt, socket}
    end
  end

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  defp handle_info({Palette, action, item}, socket) do
    socket = assign(socket, :palette_open, false)

    with true <- function_exported?(socket.view, :handle_palette, 3),
         {:noreply, socket} <- socket.view.handle_palette(action, item, socket) do
      {:halt, socket}
    else
      _ -> {:halt, push_navigate(socket, to: item.to)}
    end
  end

  defp handle_info(_message, socket), do: {:cont, socket}
end
