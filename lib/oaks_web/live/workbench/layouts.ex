defmodule OaksWeb.Workbench.Layouts do
  @moduledoc """
  The workbench's plain layout, set by its live session: a thin top bar,
  the page, and on every page the palette and the `?` key list. Its root
  carries the `WorkbenchKeys` hook and the key table it acts on
  (`OaksWeb.Workbench.Keys`). No site masthead or footer: the workbench is
  Jeff's tool, outside the public design system.
  """

  use OaksWeb, :html

  alias OaksWeb.Workbench.{Keys, Palette}

  @doc "The layout every workbench LiveView renders in."
  attr :flash, :map, required: true
  attr :inner_content, :any, required: true
  attr :palette_open, :boolean, default: false
  attr :keys_open, :boolean, default: false
  attr :palette_scope, :any, default: :all
  attr :opened, :string, default: nil, doc: "the species a page has open, for the recent list"
  attr :wants_recent, :boolean, default: false, doc: "the page shows the recent list"
  attr :pins_key, :string, default: nil, doc: "where this browser keeps the page's pins"
  attr :material_dialog, :any, default: nil, doc: "a material the palette shows in a dialog"

  def app(assigns) do
    ~H"""
    <div
      id="workbench"
      phx-hook="WorkbenchKeys"
      data-keys={Keys.json()}
      data-opened={@opened}
      data-wants-recent={@wants_recent}
      data-pins={@pins_key}
      class="flex min-h-screen flex-col bg-paper font-sans text-[13px] leading-snug text-ink"
    >
      <header class="flex flex-wrap items-center gap-x-4 gap-y-1 border-b border-rule bg-paper-2 px-3 py-1.5">
        <.link navigate={~p"/workbench"} class="font-semibold">Workbench</.link>
        <.link navigate={~p"/workbench/sources"} id="top-bar-sources">Sources</.link>
        <button type="button" phx-click="wb:palette" class="text-ink-2">
          <.kbd>S</.kbd>
          Go to or look up…
        </button>
        <span class="flex-1"></span>
        <button type="button" phx-click="wb:keys" class="text-ink-2">
          <.kbd>?</.kbd>
          Keys
        </button>
        <.link href={~p"/"} class="text-ink-2">The site</.link>
      </header>

      <p
        :for={{kind, message} <- @flash}
        :if={kind in ["info", "error"]}
        class="border-b border-rule bg-white px-3 py-1"
        role="status"
      >
        {message}
      </p>

      {@inner_content}

      <.live_component :if={@palette_open} module={Palette} id="palette" scope={@palette_scope} />
      <.key_list :if={@keys_open} />
      <.material_dialog :if={@material_dialog} material={@material_dialog} />
    </div>
    """
  end

  @doc "A key cap."
  slot :inner_block, required: true

  def kbd(assigns) do
    ~H"""
    <kbd class={kbd_class()}>{render_slot(@inner_block)}</kbd>
    """
  end

  defp kbd_class,
    do: "border border-b-2 border-ink-3/40 bg-white px-1 font-mono text-[11px] text-ink-2"

  defp key_list(assigns) do
    assigns = assign(assigns, page: Keys.listed(:page), palette: Keys.listed(:palette))

    ~H"""
    <div
      id="key-list"
      class="fixed inset-0 z-40 flex items-start justify-center bg-black/20 px-4 pt-[8vh]"
      phx-click-away={JS.push("wb:escape")}
    >
      <div class="w-full max-w-md border border-ink-3 bg-white p-3" role="dialog" aria-label="Keys">
        <h3 class="mb-1 font-semibold">Keys</h3>
        <p class="mb-2 text-ink-3">Outside a text field, with no ⌘, Ctrl or Alt held.</p>
        <.key_rows rows={@page} />
        <h3 class="mt-3 mb-1 font-semibold">In the palette</h3>
        <.key_rows rows={@palette} />
      </div>
    </div>
    """
  end

  attr :material, :map, required: true

  defp material_dialog(assigns) do
    ~H"""
    <div
      id="material-dialog"
      class="fixed inset-0 z-40 flex items-start justify-center bg-black/20 px-4 pt-[8vh]"
      phx-click-away={JS.push("wb:escape")}
    >
      <div
        class="w-full max-w-2xl border border-ink-3 bg-white p-3"
        role="dialog"
        aria-label="Material"
      >
        <p class="mb-1 text-ink-3">From the palette · Esc closes</p>
        <OaksWeb.Workbench.Components.material_item item={
          %{material: @material, role: nil, places: [], duplicates: []}
        } />
      </div>
    </div>
    """
  end

  attr :rows, :list, required: true

  defp key_rows(assigns) do
    ~H"""
    <table class="w-full">
      <tr :for={row <- @rows}>
        <td class="w-24 py-0.5 align-top whitespace-nowrap">
          <.kbd :for={key <- row.keys}>{key}</.kbd>
        </td>
        <td class="py-0.5">{row.does}</td>
      </tr>
    </table>
    """
  end
end
