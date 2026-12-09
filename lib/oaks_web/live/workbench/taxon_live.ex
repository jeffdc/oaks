defmodule OaksWeb.Workbench.TaxonLive do
  @moduledoc """
  `/workbench/taxa` (the genus) and `/workbench/taxa/*path`: a higher
  taxon's workspace (wireframe frame D). Its main column is the writing
  view (`OaksWeb.Workbench.Writing`; docs/facts-expansion/
  workbench-v1-step2.md, section 4): Oak Compendium's sections on the taxon
  (`?s=<id>` opens one), with the site's text (`content`, still what the
  site shows) folded below as "on the site". Higher taxa get sections only:
  no traits and no fact sheet. Beside it, the sections list, the pinboard,
  and the member taxa and the species placed in it, each opening its
  workspace; below it, Jeff's material linked to the taxon itself, with the Shell's filters
  (`?m=<key>` finds one item), each citable into the open section or made
  into a new one.

  Writing events (`w:`) pass `OaksWeb.Workbench.Writes`, which calls
  `refresh/2` after each write and broadcasts it on the taxon's topic.
  """

  use OaksWeb, :live_view

  alias Oaks.Markdown
  alias Oaks.Workbench
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Components, Shell, Writes, Writing}

  on_mount OaksWeb.Workbench.Shell
  on_mount OaksWeb.Workbench.Writes
  on_mount OaksWeb.Workbench.Writing

  @impl true
  def mount(_params, _session, socket),
    do: {:ok, assign(socket, workspace: nil, section_tags: Writing.section_tags())}

  @impl true
  def handle_params(params, _uri, socket) do
    path = params["path"] || []

    socket =
      case socket.assigns.workspace do
        %{path: ^path} -> socket
        _ -> load(socket, path)
      end

    {:noreply,
     socket
     |> assign(
       writing: true,
       section_id: Paths.section_id(params),
       confirm: nil,
       cite_picker: nil
     )
     |> Writing.derive()
     |> Shell.find_material(params["m"])}
  end

  defp load(socket, path) do
    case Workbench.taxon_workspace(path) do
      nil ->
        raise OaksWeb.NotFoundError, kind: :taxon, query: List.last(path)

      workspace ->
        if connected?(socket),
          do: Phoenix.PubSub.subscribe(Oaks.PubSub, Writes.topic(workspace.subject))

        assign(socket,
          workspace: workspace,
          page_title: "#{workspace.taxon.name} · Workbench",
          palette_scope: if(path == [], do: :all, else: {:taxon, workspace.taxon}),
          pins_key: "workbench:pins:taxon:#{workspace.taxon.id}",
          material_keys: Components.material_keys(workspace.material)
        )
    end
  end

  @doc """
  Reloads the taxon's sections after a write (`Oaks.Workbench.reload/2`)
  and works out the writing view again: `OaksWeb.Workbench.Writes` calls
  it after a write, and the page on another tab's.
  """
  @spec refresh(Phoenix.LiveView.Socket.t(), :sections) :: Phoenix.LiveView.Socket.t()
  def refresh(socket, :sections) do
    socket
    |> assign(:workspace, Workbench.reload(socket.assigns.workspace, :sections))
    |> assign(:section_tags, Writing.section_tags())
    |> Writing.derive()
  end

  @impl true
  def handle_info({Writes, :sections}, socket), do: {:noreply, refresh(socket, :sections)}

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns, :section_path, &Paths.taxon_path(assigns.workspace.path, section: &1))

    ~H"""
    <div class="mx-auto w-full max-w-6xl px-3 py-3">
      <p class="text-ink-3">
        <span :for={{ancestor, index} <- Enum.with_index(@workspace.ancestors)}>
          <.link navigate={Paths.taxon_path(Enum.take(@workspace.path, index))}>
            <Components.taxon_name taxon={ancestor} />
          </.link>
          ›
        </span>
      </p>
      <h1 class="mb-3 text-lg font-semibold"><Components.taxon_name taxon={@workspace.taxon} /></h1>

      <div class="grid gap-x-6 md:grid-cols-[16rem_minmax(0,1fr)]">
        <div>
          <Writing.sections_list
            sections={@sections}
            open={@section_editor && @section_editor.section.id}
            path={@section_path}
          />
          <div class="mt-3"><Writing.pinboard pins={@pins} /></div>

          <Components.heading title="Member taxa">
            <:note>{length(@workspace.children)}</:note>
          </Components.heading>
          <p :if={@workspace.children == []} class="text-ink-3">None.</p>
          <ul>
            <li :for={child <- @workspace.children} class="flex justify-between gap-2">
              <.link navigate={Paths.taxon_path(child.path)}>
                <Components.taxon_name taxon={child.taxon} />
              </.link>
              <span class="text-ink-3">{child.taxon.species_count}</span>
            </li>
          </ul>

          <Components.heading title="Species placed here">
            <:note>{length(@workspace.species)}</:note>
          </Components.heading>
          <p :if={@workspace.species == []} class="text-ink-3">None.</p>
          <ul>
            <li :for={species <- @workspace.species}>
              <.link navigate={Paths.species_path(species.scientific_name, nil)}>
                <Components.sci name={species.scientific_name} />
              </.link>
            </li>
          </ul>
        </div>

        <div class="min-w-0">
          <Writing.section_editor
            :if={@section_editor}
            editor={@section_editor}
            save_error={@save_error}
            confirm={@confirm}
            generation={@section_generation}
          />
          <p :if={!@section_editor} class="text-ink-3">
            No sections yet: <button
              type="button"
              phx-click="w:section_add"
              class="text-pencil underline"
            >add one</button>, or make one from a material item below ("new section from this").
          </p>

          <details id="on-the-site" class="mt-3">
            <summary class="cursor-pointer text-[11px] uppercase tracking-wider text-ink-3">
              On the site
              <span :if={@workspace.taxon.content_updated_at} class="normal-case tracking-normal">
                · updated {@workspace.taxon.content_updated_at}
              </span>
            </summary>
            <div :if={@workspace.taxon.content} class="oc-prose max-w-none font-sans text-[13px]">
              {raw(Markdown.render_html(@workspace.taxon.content))}
            </div>
            <p :if={!@workspace.taxon.content} class="text-ink-3">None.</p>
          </details>

          <Components.heading title="Material">
            <:note>{length(@workspace.material)}</:note>
          </Components.heading>
          <Components.material_filters filter={@material_filter} />
          <Components.material_list
            id="material-all"
            items={@workspace.material}
            filter={@material_filter}
            limit={@material_limit}
            home={{:taxon, @workspace.path}}
            keys={@material_keys}
            empty="No material is linked to this taxon."
            cite={@section_editor != nil}
            pin
            new_section
          />
        </div>
      </div>
      <datalist id="section-tags">
        <option :for={tag <- @section_tags} value={tag} />
      </datalist>
      <Components.cite_picker :if={@cite_picker} picker={@cite_picker} target={@cite_picker.target} />
    </div>
    """
  end
end
