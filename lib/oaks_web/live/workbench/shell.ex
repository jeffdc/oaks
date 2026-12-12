defmodule OaksWeb.Workbench.Shell do
  @moduledoc """
  What every workbench page shares, as an `on_mount` hook: the palette,
  the `?` key list and Esc, driven by the `WorkbenchKeys` hook's events.

    * `"wb:palette"` opens the palette, `"wb:keys"` toggles the key list.
    * `"wb:escape"` closes the palette, the key list, the cite picker, a
      material dialog, an inline confirm (keeping what it asked about) or a
      peek, in that order; with none open, it goes to the page's
      `:escape_path` (a species page's path without its selection), if it
      has one. `"wb:keep"` keeps what an inline confirm asked about.
    * The palette's choice arrives as `{OaksWeb.Workbench.Palette, action,
      item}`: `:go` navigates to the item's address (`to`); `:peek` shows it in the
      page's context panel. A page that handles either itself defines
      `handle_palette/3` (`{:noreply, socket}` or `:default`).

  Pages set `:palette_scope` (`Oaks.Workbench.lookup/2`'s scope).

  The material panels' state is here too, since species and taxon pages
  share it: `:material_filter` (`Oaks.Workbench.material_filter/0`, set by
  `"wb:material_filter"`, and by a page's `?m=` through `find_material/2`)
  and `:material_limit`, how many items a list shows (100 at a time, more
  with `"wb:material_more"`). A material the palette chooses that has no
  page to open (aimed only at an article), or that a page without a
  context panel peeks at, shows in `:material_dialog`.
  """

  import Phoenix.Component, only: [assign: 2, assign: 3, update: 3]
  import Phoenix.LiveView

  alias Oaks.Workbench
  alias OaksWeb.Workbench.Palette

  @material_page 100

  def on_mount(:default, _params, _session, socket) do
    {:cont,
     socket
     |> assign(
       palette_open: false,
       keys_open: false,
       peek: nil,
       palette_scope: :all,
       escape_path: nil,
       material_filter: Workbench.material_filter(),
       material_limit: @material_page,
       material_dialog: nil,
       top_page: if(socket.view == OaksWeb.Workbench.SourcesLive, do: :sources, else: :workbench)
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
      socket.assigns[:cite_picker] -> {:halt, assign(socket, :cite_picker, nil)}
      socket.assigns.material_dialog -> {:halt, assign(socket, :material_dialog, nil)}
      socket.assigns[:confirm] -> {:halt, assign(socket, confirm: nil, warning: nil)}
      peek -> {:halt, assign(socket, :peek, nil)}
      path -> {:halt, push_patch(socket, to: path)}
      true -> {:halt, socket}
    end
  end

  defp handle_event("wb:keep", _params, socket),
    do: {:halt, assign(socket, confirm: nil, warning: nil)}

  defp handle_event("wb:material_filter", params, socket) do
    filter = %{
      role: pick(params["role"], ~w(all about mentions)),
      show: pick(params["show"], ~w(all unreviewed set_aside)),
      keyword: params["keyword"] || ""
    }

    {:halt, assign(socket, material_filter: filter, material_limit: @material_page)}
  end

  defp handle_event("wb:material_more", _params, socket),
    do: {:halt, update(socket, :material_limit, &(&1 + @material_page))}

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  defp handle_info({Palette, action, item}, socket) do
    socket = assign(socket, :palette_open, false)

    with true <- function_exported?(socket.view, :handle_palette, 3),
         {:noreply, socket} <- socket.view.handle_palette(action, item, socket) do
      {:halt, socket}
    else
      _ -> {:halt, palette_default(action, item, socket)}
    end
  end

  defp handle_info(_message, socket), do: {:cont, socket}

  defp palette_default(action, %{type: :material} = item, socket)
       when action == :peek or is_nil(item.to),
       do: assign(socket, :material_dialog, item.material)

  defp palette_default(_action, item, socket), do: push_navigate(socket, to: item.to)

  defp pick(value, allowed), do: if(value in allowed, do: value, else: hd(allowed))

  @doc """
  Sets the material filter to find one material by its key (a page's
  `?m=`), or leaves it as it is when there is none.
  """
  @spec find_material(Phoenix.LiveView.Socket.t(), String.t() | nil) ::
          Phoenix.LiveView.Socket.t()
  def find_material(socket, key) when is_binary(key) and key != "" do
    assign(socket,
      material_filter: %{Workbench.material_filter() | keyword: key},
      material_limit: @material_page
    )
  end

  def find_material(socket, _key), do: socket
end
