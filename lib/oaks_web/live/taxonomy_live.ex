defmodule OaksWeb.TaxonomyLive do
  @moduledoc """
  LiveView for the taxonomy browser.

  Supports hierarchical drill-down through the Quercus taxonomy
  (genus > subgenus > section > subsection > complex) with the
  taxonomy band, species counts, and species lists at each level. A path
  that names no taxon raises `OaksWeb.NotFoundError`, a real 404.

  Taxa are edited in the workbench: an editor's Edit menu here has only
  Open in workbench.

  A taxon's About section shows its Oak Compendium sections
  (`Oaks.Entries.for_taxon/1`), each after the first headed by its label,
  and when the newest was saved; a taxon with none has no About section.
  `taxa.content` shows
  nowhere public: it is the workbench's.
  """

  use OaksWeb, :live_view

  alias Oaks.Entries
  alias Oaks.Markdown
  alias Oaks.Species
  alias Oaks.Taxonomy
  alias OaksWeb.SpeciesName
  alias OaksWeb.TaxonPath
  alias OaksWeb.Workbench.SitePalette

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, page_title: "Taxonomy")}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    path = params["path"] || []
    depth = length(path)

    cond do
      depth > 4 ->
        raise OaksWeb.NotFoundError, kind: :taxon, query: List.last(path)

      depth == 0 ->
        {:noreply, load_genus_level(socket)}

      true ->
        {:noreply, load_taxon_level(socket, path)}
    end
  end

  # -- Data loading --

  defp load_genus_level(socket) do
    genus = Taxonomy.get_genus()
    child_taxa = if genus, do: Taxonomy.get_children(genus), else: []
    species = Taxonomy.get_species_in_taxon([])
    total = Species.count()

    socket
    |> SitePalette.scope(:all)
    |> assign(
      taxonomy_path: [],
      current_level: "genus",
      current_taxon: nil,
      about: nil,
      child_taxa: child_taxa,
      species: species,
      species_count: total,
      band_ranks: [],
      band_current: %{level: "genus", name: genus.name, hybrid: false},
      is_genus_level: true,
      page_title: "Taxonomy"
    )
  end

  defp load_taxon_level(socket, path) do
    case Taxonomy.resolve_path(path) do
      :error ->
        raise OaksWeb.NotFoundError, kind: :taxon, query: List.last(path)

      {:ok, taxa} ->
        current_taxon = List.last(taxa)
        taxon_name = SpeciesName.taxon_label(current_taxon.level, current_taxon.name)
        child_taxa = Taxonomy.get_children(current_taxon)
        species = Taxonomy.get_species_in_taxon(path)

        steps =
          taxa
          |> Enum.map(&%{level: &1.level, name: &1.name, hybrid: false})
          |> TaxonPath.ranks()

        socket
        |> SitePalette.scope({:taxon, current_taxon})
        |> assign(
          taxonomy_path: path,
          current_level: current_taxon.level,
          current_taxon: current_taxon,
          about: Entries.for_taxon(current_taxon),
          child_taxa: child_taxa,
          species: species,
          # Everything in the taxon, matching the count on its card one level up.
          species_count: Taxonomy.taxon_usage(current_taxon).species,
          band_ranks: Enum.drop(steps, -1),
          band_current: steps |> List.last() |> Map.delete(:path),
          is_genus_level: false,
          page_title: "#{taxon_name} — Taxonomy"
        )
    end
  end

  # -- Render --

  @impl true
  def render(assigns) do
    ~H"""
    <.page>
      <:bleed><.taxonomy_band ranks={@band_ranks} current={@band_current} /></:bleed>
      <:head>
        <.header id="taxon-title">
          <.sci_name name={current_name(@current_taxon)} level={@current_level} size="display" />
          <:meta>{level_label(@current_level)}</:meta>
          <:meta>{@species_count} species</:meta>
          <:actions :if={@current_scope}>
            <.edit_menu id="taxon-edit-menu">
              <:item href={OaksWeb.Workbench.taxon_path(@taxonomy_path)} id="open-in-workbench-btn">
                Open in workbench
              </:item>
            </.edit_menu>
          </:actions>
        </.header>
      </:head>

      <div>
        <%!-- The taxon's sections --%>
        <section :if={@about && @about.sections != []} id="taxon-about" class="taxon-section">
          <.section_heading>
            About this {@current_level}
            <:note>Updated {DateTime.to_date(@about.updated_at)}</:note>
          </.section_heading>
          <%= for {section, index} <- Enum.with_index(@about.sections) do %>
            <.section_heading :if={index > 0} level="h3" class="mt-s7">
              {section.label}
            </.section_heading>
            <div class="oc-prose">{raw(Markdown.render_html(section.text))}</div>
          <% end %>
        </section>

        <%!-- Child taxa --%>
        <section :if={@child_taxa != []} class="taxon-section">
          <.section_heading>{children_heading(@child_taxa)}</.section_heading>
          <ul class="taxon-index">
            <.taxon_card :for={taxon <- @child_taxa} taxon={taxon} path={@taxonomy_path} />
          </ul>
        </section>

        <%!-- Species --%>
        <section :if={@species != []} class="taxon-section">
          <.section_heading>
            {species_section_title(@is_genus_level, length(@species))}
          </.section_heading>
          <ul class="species-index">
            <li :for={species <- @species}><.species_card species={species} /></li>
          </ul>
        </section>

        <%!-- Empty state --%>
        <p :if={@child_taxa == [] and @species == []} class="taxon-empty">
          No taxa or species at this level.
        </p>
      </div>
    </.page>
    """
  end

  # -- Components --

  attr :taxon, :any, required: true
  attr :path, :list, required: true

  defp taxon_card(assigns) do
    url = TaxonPath.taxonomy_path(assigns.path ++ [assigns.taxon.name])
    assigns = assign(assigns, :url, url)

    ~H"""
    <li>
      <.link navigate={@url} class="taxon-card">
        <.sci_name name={@taxon.name} level={@taxon.level} size="title" />
        <span class="taxon-card-count">{@taxon.species_count} species</span>
      </.link>
    </li>
    """
  end

  attr :species, :any, required: true

  defp species_card(assigns) do
    ~H"""
    <.link navigate={~p"/species/#{@species.scientific_name}"} class="species-card">
      <.sci_name
        name={@species.scientific_name}
        hybrid={@species.is_hybrid}
        author={@species.author}
        size="title"
      />
    </.link>
    """
  end

  # -- Helpers --

  defp level_label(nil), do: nil
  defp level_label(level), do: String.capitalize(level)

  defp current_name(nil), do: "Quercus"
  defp current_name(taxon), do: taxon.name

  defp level_plural("subgenus"), do: "Subgenera"
  defp level_plural("section"), do: "Sections"
  defp level_plural("subsection"), do: "Subsections"
  defp level_plural("complex"), do: "Complexes"
  defp level_plural(_), do: "Taxa"

  defp children_heading(child_taxa) do
    child_taxa
    |> Enum.map(& &1.level)
    |> Enum.uniq()
    |> Enum.map_join(" & ", &level_plural/1)
  end

  defp species_section_title(true, count), do: "Species without subgenus assignment (#{count})"
  defp species_section_title(false, _count), do: "Species"
end
