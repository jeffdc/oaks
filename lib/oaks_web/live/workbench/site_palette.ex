defmodule OaksWeb.Workbench.SitePalette do
  @moduledoc """
  The workbench's palette over the public site's pages, for a logged-in
  editor only, as an `on_mount` hook in the public live session: `S` opens
  it from any page (the `SitePaletteKeys` hook, in the site layout with
  the palette), and so does the masthead's Editor menu.

  Logged out, nothing is assigned that shows it, and its events are
  swallowed, so a forged `"wb:palette"` neither opens it nor crashes the
  page: the palette shows Jeff's material, which no public page may show.

  A choice always leaves for the workbench, since a public page has no
  context panel to peek into: an item goes to its address, an observation
  to add opens the workbench with its add dialog
  (`OaksWeb.Workbench.add_observation_path/1`), and a material with no page
  of its own (linked to nothing) opens the workbench with its dialog
  (`OaksWeb.Workbench.material_dialog_path/1`), whose set-aside button
  only the workbench handles.

  A page with a species or taxon of its own scopes the palette to it with
  `scope/2`, as the workbench's species and taxon pages do.
  """

  use OaksWeb, :html

  import Phoenix.LiveView, only: [attach_hook: 4, push_navigate: 2]

  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Keys, Palette, Style}

  def on_mount(:default, _params, _session, socket) do
    socket =
      if socket.assigns[:current_scope],
        do: assign(socket, site_palette: true, palette_open: false, palette_scope: :all),
        else: assign(socket, :site_palette, false)

    {:cont,
     socket
     |> attach_hook(:site_palette, :handle_event, &handle_event/3)
     |> attach_hook(:site_palette_choice, :handle_info, &handle_info/2)}
  end

  @doc """
  Scopes the palette to a page's species (`{:species, species}`) or taxon
  (`{:taxon, taxon}`), or everywhere (`:all`); logged out, it does nothing.
  """
  @spec scope(Phoenix.LiveView.Socket.t(), {:species, map()} | {:taxon, map()} | :all) ::
          Phoenix.LiveView.Socket.t()
  def scope(%{assigns: %{site_palette: true}} = socket, scope),
    do: assign(socket, :palette_scope, scope)

  def scope(socket, _scope), do: socket

  # The palette's own events go to its component; of the Shell's, only
  # "wb:palette" opens it, and any other (Esc, a click away) closes it.
  defp handle_event("wb:" <> _ = event, _params, socket) do
    if allowed?(socket),
      do: {:halt, assign(socket, :palette_open, event == "wb:palette")},
      else: {:halt, socket}
  end

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  defp allowed?(socket),
    do: socket.assigns[:site_palette] == true and socket.assigns[:current_scope] != nil

  defp handle_info({Palette, _action, item}, socket) do
    if allowed?(socket),
      do: {:halt, socket |> assign(:palette_open, false) |> push_navigate(to: to(item))},
      else: {:halt, socket}
  end

  defp handle_info(_message, socket), do: {:cont, socket}

  defp to(%{type: :observation, action: :add} = item),
    do: Paths.add_observation_path(item.inat_id)

  defp to(%{type: :material, to: nil} = item), do: Paths.material_dialog_path(item.material.id)
  defp to(item), do: item.to

  @doc """
  What the site layout adds for a logged-in editor: the `SitePaletteKeys`
  hook, which acts on the workbench's key table (`OaksWeb.Workbench.Keys`),
  and the palette while it is open, without its peek, since a public page
  has no context panel.
  """
  attr :open, :boolean, required: true
  attr :scope, :any, required: true

  def overlay(assigns) do
    ~H"""
    <div id="site-palette-keys" phx-hook="SitePaletteKeys" data-keys={Keys.json()} hidden></div>
    <div :if={@open} class={Style.type()}>
      <.live_component module={Palette} id="palette" scope={@scope} peek={false} />
    </div>
    """
  end
end
