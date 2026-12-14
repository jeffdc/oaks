defmodule OaksWeb.Workbench.Layouts do
  @moduledoc """
  The workbench's layout, set by its live session: the ink top bar,
  the page, and on every page the palette, the `?` key list and the add
  observation dialog. Its root
  carries the `WorkbenchKeys` hook and the key table it acts on
  (`OaksWeb.Workbench.Keys`). No site masthead or footer: the workbench is
  Jeff's tool, outside the public design system.
  """

  use OaksWeb, :html

  alias OaksWeb.Workbench.{Keys, Palette, Style}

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
  attr :obs_add, :map, default: nil, doc: "the add observation dialog's state, while it is open"
  attr :save_error, :map, default: %{}
  attr :picker, :map, default: nil
  attr :top_page, :atom, default: :workbench, doc: "the top bar item the page is under"

  def app(assigns) do
    ~H"""
    <div
      id="workbench"
      phx-hook="WorkbenchKeys"
      data-keys={Keys.json()}
      data-opened={@opened}
      data-wants-recent={@wants_recent}
      data-pins={@pins_key}
      class={[
        "flex min-h-screen flex-col bg-paper font-frame text-[13px] leading-snug text-ink",
        "[&_a]:no-underline [&_a:hover]:underline"
      ]}
    >
      <header class="flex flex-wrap items-stretch gap-x-5 bg-ink px-4 text-paper">
        <.top_link navigate={~p"/workbench"} current={@top_page == :workbench}>Workbench</.top_link>
        <.top_link
          navigate={~p"/workbench/sources"}
          id="top-bar-sources"
          current={@top_page == :sources}
        >
          Sources
        </.top_link>
        <button
          type="button"
          phx-click="wb:palette"
          class="cursor-pointer py-1.5 text-paper/80 hover:text-paper"
        >
          <.kbd dark>S</.kbd>
          Go to or look up…
        </button>
        <span class="flex-1"></span>
        <button
          type="button"
          phx-click="wb:keys"
          class="cursor-pointer py-1.5 text-paper/80 hover:text-paper"
        >
          <.kbd dark>?</.kbd>
          Keys
        </button>
        <.top_link href={~p"/"}>The site</.top_link>
      </header>

      <p
        :for={{kind, message} <- @flash}
        :if={kind in ["info", "error"]}
        class={[
          "border-b px-4 py-1",
          kind == "error" && "border-ink bg-ochre text-ink",
          kind == "info" && [Style.seam(), Style.stock()]
        ]}
        role="status"
      >
        {message}
      </p>

      {@inner_content}

      <.live_component :if={@palette_open} module={Palette} id="palette" scope={@palette_scope} />
      <.key_list :if={@keys_open} />
      <.material_dialog :if={@material_dialog} material={@material_dialog} />
      <OaksWeb.Workbench.ObservationAdd.dialog
        :if={@obs_add}
        obs_add={@obs_add}
        save_error={@save_error}
        picker={@picker}
      />
    </div>
    """
  end

  @doc "A key cap: on paper, or reversed on the ink bar."
  attr :dark, :boolean, default: false
  slot :inner_block, required: true

  def kbd(assigns) do
    ~H"""
    <kbd class={[
      "inline-block border px-1 font-frame text-[11px] leading-[14px] font-medium",
      if(@dark,
        do: "border-paper/50 bg-ink text-paper",
        else: "border-ink-3 bg-paper text-ink"
      )
    ]}>{render_slot(@inner_block)}</kbd>
    """
  end

  # A top bar link; the page you're on stands on the ochre underline, as
  # in the site's masthead.
  attr :current, :boolean, default: false
  attr :rest, :global, include: ~w(navigate href)
  slot :inner_block, required: true

  defp top_link(assigns) do
    ~H"""
    <.link
      class={[
        "flex items-center border-y-3 border-transparent py-1 text-paper hover:border-b-paper/40 hover:no-underline",
        @current && "border-b-ochre font-semibold hover:border-b-ochre"
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </.link>
    """
  end

  defp key_list(assigns) do
    assigns = assign(assigns, page: Keys.listed(:page), palette: Keys.listed(:palette))

    ~H"""
    <div
      id="key-list"
      class={["fixed inset-0 z-40 flex items-start justify-center px-4 pt-[8vh]", Style.wash()]}
      phx-click-away={JS.push("wb:escape")}
    >
      <div class={Style.dialog("w-full max-w-md p-3")} role="dialog" aria-label="Keys">
        <h3 class={[Style.title(), "mb-1"]}>Keys</h3>
        <p class="mb-2 text-ink-3">Outside a text field, with no ⌘, Ctrl or Alt held.</p>
        <.key_rows rows={@page} />
        <h3 class={[Style.heading(), "mt-3 mb-1"]}>In the palette</h3>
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
      class={["fixed inset-0 z-40 flex items-start justify-center px-4 pt-[8vh]", Style.wash()]}
      phx-click-away={JS.push("wb:escape")}
    >
      <div
        class={Style.dialog("w-full max-w-2xl p-3")}
        role="dialog"
        aria-label="Material"
      >
        <p class="mb-1 text-ink-3">From the palette · Esc closes</p>
        <OaksWeb.Workbench.Components.material_item item={
          %{material: @material, role: nil, places: [], duplicates: [], observation_aside: false}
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
