defmodule OaksWeb.Workbench.TaxonLive do
  @moduledoc """
  `/workbench/taxa` (the genus) and `/workbench/taxa/*path`: a higher
  taxon's workspace (wireframe frame D, read-only): its path, its prose
  (`content`, the site's text), its member taxa and the species placed in
  it, each opening its workspace. Its material, the material aimed at the
  taxon, comes with step 1's third PR.
  """

  use OaksWeb, :live_view

  alias Oaks.Markdown
  alias Oaks.Workbench
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.Components

  on_mount OaksWeb.Workbench.Shell

  @impl true
  def handle_params(params, _uri, socket) do
    path = params["path"] || []

    case Workbench.taxon_workspace(path) do
      nil ->
        raise OaksWeb.NotFoundError, kind: :taxon, query: List.last(path)

      workspace ->
        {:noreply,
         assign(socket,
           workspace: workspace,
           page_title: "#{workspace.taxon.name} · Workbench",
           palette_scope: if(path == [], do: :all, else: {:taxon, workspace.taxon})
         )}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="mx-auto w-full max-w-4xl px-3 py-3">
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
          <Components.heading title="Site text">
            <:note :if={@workspace.taxon.content_updated_at}>
              updated {@workspace.taxon.content_updated_at}
            </:note>
          </Components.heading>
          <div :if={@workspace.taxon.content} class="oc-prose max-w-none font-sans text-[13px]">
            {raw(Markdown.render_html(@workspace.taxon.content))}
          </div>
          <p :if={!@workspace.taxon.content} class="text-ink-3">None.</p>

          <Components.heading title="Material" />
          <Components.none_yet>None yet.</Components.none_yet>
        </div>
      </div>
    </div>
    """
  end
end
