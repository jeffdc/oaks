defmodule OaksWeb.Workbench.SourcesLive do
  @moduledoc """
  `/workbench/sources`: every source, edited here. The list on the left shows
  each source's kind and what uses it, the site's own two marked; ↓/↑ and j/k
  move through it. `?src=<id>` opens a source in the main column
  (`OaksWeb.Workbench.SourceEditor.record/1`), `?new=1` the new source form;
  Esc goes back to the list.

  Writing events (`w:`) pass `OaksWeb.Workbench.Writes`, which calls
  `refresh/2` after each write and broadcasts it on the sources' topic, so
  another tab on this page reloads too; a page whose source was deleted
  goes back to the list with a flash. A species page already open keeps a
  renamed source's old name until it reloads.
  """

  use OaksWeb, :live_view

  alias Oaks.Workbench
  alias OaksWeb.Params
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{SourceEditor, Style, Writes}

  on_mount OaksWeb.Workbench.Shell
  on_mount OaksWeb.Workbench.Writes
  on_mount OaksWeb.Workbench.ObservationAdd

  @impl true
  def mount(_params, _session, socket) do
    workspace = Workbench.sources()

    if connected?(socket),
      do: Phoenix.PubSub.subscribe(Oaks.PubSub, Writes.topic(workspace.subject))

    {:ok, assign(socket, page_title: "Sources · Workbench", workspace: workspace, warning: nil)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    selected = find(socket.assigns.workspace, Params.int(params["src"]))
    new = params["new"] != nil and is_nil(selected)

    {:noreply,
     assign(socket,
       selected: selected,
       new: new,
       confirm: nil,
       warning: nil,
       save_error: %{},
       escape_path: if(selected || new, do: Paths.sources_path())
     )}
  end

  defp find(_workspace, nil), do: nil
  defp find(workspace, id), do: Enum.find(workspace.sources, &(&1.source.id == id))

  @doc """
  Reloads the sources and their counts after a write
  (`Oaks.Workbench.reload/2`'s `:record`): `OaksWeb.Workbench.Writes`
  calls it after a write, and the page on another tab's. When the selected
  source is gone, the page goes back to the list with a flash.
  """
  @spec refresh(Phoenix.LiveView.Socket.t(), :record) :: Phoenix.LiveView.Socket.t()
  def refresh(socket, :record) do
    workspace = Workbench.reload(socket.assigns.workspace, :record)
    socket = assign(socket, :workspace, workspace)

    case socket.assigns.selected do
      nil ->
        socket

      %{source: old} ->
        case find(workspace, old.id) do
          nil ->
            socket
            |> assign(selected: nil, confirm: nil, warning: nil)
            |> put_flash(:info, "#{old.name} was deleted.")
            |> push_patch(to: Paths.sources_path())

          row ->
            assign(socket, :selected, row)
        end
    end
  end

  @impl true
  def handle_info({Writes, changed}, socket), do: {:noreply, refresh(socket, changed)}

  @impl true
  def handle_event("wb:confirm", %{"what" => "source_delete"}, socket) do
    case socket.assigns.selected do
      nil ->
        {:noreply, socket}

      row ->
        {:noreply,
         assign(socket, confirm: :source_delete, warning: SourceEditor.delete_warning(row))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="grid flex-1 md:grid-cols-[17rem_minmax(0,1fr)]">
      <div class={["border-r py-2", Style.kraft(), Style.seam()]}>
        <div class="mb-1.5 flex items-center justify-between pr-3 pl-3.75">
          <h1 class={Style.title()}>Sources</h1>
          <.link
            patch={Paths.sources_path(:new)}
            id="new-source-button"
            class={Style.button("hover:no-underline")}
          >
            + New source
          </.link>
        </div>
        <nav id="source-list" aria-label="Sources">
          <.link
            :for={row <- @workspace.sources}
            patch={Paths.sources_path(row.source.id)}
            id={"source-row-#{row.source.id}"}
            data-nav-row
            aria-current={if @selected && @selected.source.id == row.source.id, do: "true"}
            class={Style.row("block py-0.5 pr-3 pl-3")}
          >
            {row.source.name}
            <span class="block text-xs font-normal text-ink-2">
              {Oaks.Sources.Source.kind_label(row.source.kind)}<span :if={
                Oaks.Sources.Source.own?(row.source)
              }> · the site's own</span><span :if={SourceEditor.usage(row)}> · {SourceEditor.usage(
                row
              )}</span>
            </span>
          </.link>
        </nav>
      </div>

      <div class="min-w-0 max-w-4xl px-4 py-3">
        <SourceEditor.new_form :if={@new} sources={@workspace.sources} save_error={@save_error} />
        <SourceEditor.record
          :if={@selected}
          row={@selected}
          sources={@workspace.sources}
          save_error={@save_error}
          confirm={@confirm}
          warning={@warning}
        />
        <p :if={!@new && !@selected} class="text-ink-3">
          Pick a source, or <.link patch={Paths.sources_path(:new)}>+ New source</.link>.
        </p>
      </div>
    </div>
    """
  end
end
