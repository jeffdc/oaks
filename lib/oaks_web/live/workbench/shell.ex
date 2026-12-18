defmodule OaksWeb.Workbench.Shell do
  @moduledoc """
  What every workbench page shares, as an `on_mount` hook: the palette,
  the `?` key list and Esc, driven by the `WorkbenchKeys` hook's events.

    * `"wb:palette"` opens the palette, `"wb:keys"` toggles the key list.
    * `"wb:escape"` closes the palette, the key list, the cite picker, a
      material dialog, an inline confirm (keeping what it asked about), an
      observation being added, an open observation or a peek, in that
      order; with none open, it goes to the page's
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
  context panel peeks at, shows in `:material_dialog`. So is the
  observation open for classifying (`:observation_open`, its id), one at a
  time: `"wb:observation_open"` opens one, or shuts it again. An
  observation the palette adds opens the add dialog over the page
  (`OaksWeb.Workbench.ObservationAdd.start/2`). The index opens a material
  in its dialog from `?material=<id>` (`material_param/2`), where the
  palette over a public page sends one with no page of its own. The pickers' own events
  (`"wb:pick_*"`, with `:picker`) are handled here, for every page.
  """

  import Phoenix.Component, only: [assign: 2, assign: 3, update: 3]
  import Phoenix.LiveView

  alias Oaks.Materials
  alias Oaks.Workbench
  alias OaksWeb.Workbench.{ObservationAdd, Palette, TraitEditor}

  @material_page 100

  # What Esc closes, the first of them open, and what each is once closed:
  # an inline confirm keeps what it asked about.
  @escapes [
    palette_open: false,
    keys_open: false,
    cite_picker: nil,
    material_dialog: nil,
    confirm: nil,
    obs_add: nil,
    observation_open: nil,
    peek: nil
  ]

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
       observation_open: nil,
       picker: nil,
       picker_blurred: nil,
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
    case Enum.find(@escapes, fn {open, _closed} -> socket.assigns[open] end) do
      {:confirm, nil} -> {:halt, assign(socket, confirm: nil, warning: nil)}
      {open, closed} -> {:halt, assign(socket, open, closed)}
      nil -> {:halt, escape_to(socket, socket.assigns.escape_path)}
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

  defp handle_event("wb:observation_open", %{"observation" => id}, socket) do
    id = OaksWeb.Params.int(id)
    open = if id == socket.assigns.observation_open, do: nil, else: id
    {:halt, assign(socket, observation_open: open, save_error: %{})}
  end

  # The pickers' own events (`TraitEditor.handle_picker/3`): the trait
  # editor's, the observations' and the add dialog's, which every page has.
  defp handle_event("wb:pick_" <> _ = event, params, socket),
    do: {:halt, TraitEditor.handle_picker(event, params, socket)}

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  defp escape_to(socket, nil), do: socket
  defp escape_to(socket, path), do: push_patch(socket, to: path)

  # Adding an observation opens the add dialog over this page, whatever it is.
  defp handle_info({Palette, _action, %{type: :observation, action: :add} = item}, socket),
    do: {:halt, socket |> assign(:palette_open, false) |> ObservationAdd.start(item.inat_id)}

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

  @doc """
  Opens the material a page's `?material=<id>` names in the material
  dialog (`OaksWeb.Workbench.material_dialog_path/1`), or leaves the page
  as it is when there is none.
  """
  @spec material_param(Phoenix.LiveView.Socket.t(), String.t() | nil) ::
          Phoenix.LiveView.Socket.t()
  def material_param(socket, id) do
    case Materials.get_material(OaksWeb.Params.int(id)) do
      nil -> socket
      material -> assign(socket, :material_dialog, material)
    end
  end
end
