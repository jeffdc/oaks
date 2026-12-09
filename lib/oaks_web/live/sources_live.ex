defmodule OaksWeb.SourcesLive do
  @moduledoc """
  LiveView for browsing all data sources.

  Displays sources in a card list with name, type, description,
  and species count. Each source links to its detail page. Sources are
  edited in the workbench (docs/facts-expansion/workbench-editing-step3.md):
  an editor's Edit menu has only Open in workbench.
  """

  use OaksWeb, :live_view

  alias Oaks.Sources
  alias Oaks.Sources.Source

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Data sources",
       sources: Sources.list_sources_with_species_count()
     )}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page>
      <:head>
        <.header>
          Data sources
          <:subtitle>
            The Oak Compendium draws from multiple sources to provide comprehensive
            information about oak species.
          </:subtitle>
          <:actions :if={@current_scope}>
            <.edit_menu id="sources-edit-menu">
              <:item href={OaksWeb.Workbench.sources_path()} id="open-in-workbench-btn">
                Open in workbench
              </:item>
            </.edit_menu>
          </:actions>
        </.header>
      </:head>

      <p :if={@sources == []} class="py-s7 font-serif italic text-ink-3">No sources found.</p>

      <div :if={@sources != []} class="sources-grid">
        <.source_card :for={source <- @sources} source={source} />
      </div>
    </.page>
    """
  end

  # -- Components --

  attr :source, :map, required: true

  defp source_card(assigns) do
    assigns = assign(assigns, :year, Source.authored_year(assigns.source))

    ~H"""
    <div class="source-card">
      <.link
        navigate={~p"/sources/#{@source.id}"}
        class="source-card-link"
        aria-label={@source.name}
      ></.link>
      <div class="source-card-body">
        <div class="source-card-header">
          <h2 class="source-card-name">{@source.name}</h2>
          <div class="source-card-header-right">
            <span class="source-card-arrow" aria-hidden="true"></span>
          </div>
        </div>
        <p :if={@source.description} class="source-card-desc">
          {@source.description}
        </p>
        <div class="source-card-footer">
          <div class="source-card-meta">
            <.status_tag :if={@source.source_type} class="capitalize">
              {@source.source_type}
            </.status_tag>
            <span :if={@source.author || @year} class="source-card-author">
              {@source.author}
              <span :if={@year}>({@year})</span>
            </span>
          </div>
          <span :if={@source.species_count > 0} class="source-card-count">
            {@source.species_count} species
          </span>
        </div>
      </div>
    </div>
    """
  end
end
