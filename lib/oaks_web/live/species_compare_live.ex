defmodule OaksWeb.SpeciesCompareLive do
  @moduledoc """
  LiveView for comparing data from multiple sources for a single species.

  Displays a side-by-side grid of source data with toggleable source selection,
  matching the V1 SourceComparison component behavior. A synonym's address
  redirects to its species' comparison; an unknown name raises
  `OaksWeb.NotFoundError`, a real 404.

  It offers the sources the species page shows, in its order
  (`Oaks.Entries.for_species/2`; docs/facts-expansion/
  workbench-v1-step5-show.md, section 7): Oak Compendium only on a
  switched species, its column filled from its sections tagged with each
  field's name (`Oaks.Entries.oak_compendium_fields/1`).
  """

  use OaksWeb, :live_view

  alias Oaks.Entries
  alias Oaks.Markdown
  alias Oaks.Species
  alias OaksWeb.Params
  alias OaksWeb.SpeciesName
  alias OaksWeb.TaxonPath

  @max_sources 4

  @fields [
    %{key: :common_names, label: "Common Names", type: :array},
    %{key: :range, label: "Geographic Range", type: :markdown},
    %{key: :growth_habit, label: "Growth Habit", type: :markdown},
    %{key: :leaves, label: "Leaves", type: :markdown},
    %{key: :fruits, label: "Fruits (Acorns)", type: :markdown},
    %{key: :flowers, label: "Flowers", type: :markdown},
    %{key: :bark, label: "Bark", type: :markdown},
    %{key: :twigs, label: "Twigs", type: :markdown},
    %{key: :buds, label: "Buds", type: :markdown},
    %{key: :hardiness_habitat, label: "Hardiness & Habitat", type: :markdown},
    %{key: :miscellaneous, label: "Additional Information", type: :markdown}
  ]

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Compare Sources",
       species: nil,
       band_ranks: [],
       all_sources: [],
       selected_ids: [],
       fields: @fields
     )}
  end

  @impl true
  def handle_params(%{"name" => name}, _uri, socket) do
    case Species.get_species_full(name) do
      nil ->
        case Species.find_synonym(name) do
          nil ->
            raise OaksWeb.NotFoundError, kind: :species, query: name

          canonical ->
            {:noreply,
             push_navigate(socket, to: ~p"/species/#{canonical.scientific_name}/compare")}
        end

      species ->
        sources = shown_sources(species)
        # Default: select up to 3 sources
        default_ids = sources |> Enum.take(3) |> Enum.map(& &1.source.id)

        {:noreply,
         assign(socket,
           species: species,
           band_ranks: species |> Species.placement() |> TaxonPath.ranks(),
           all_sources: sources,
           selected_ids: default_ids,
           page_title:
             "Compare Sources — #{SpeciesName.full_name(species.scientific_name, species.is_hybrid)}"
         )}
    end
  end

  @impl true
  def handle_event("toggle_source", %{"id" => id_str}, socket) do
    source_id = Params.int(id_str)
    selected = socket.assigns.selected_ids

    new_selected =
      if source_id in selected do
        # Don't deselect if only one remaining
        if length(selected) > 1,
          do: List.delete(selected, source_id),
          else: selected
      else
        # Limit to max sources
        if length(selected) < @max_sources,
          do: selected ++ [source_id],
          else: selected
      end

    {:noreply, assign(socket, selected_ids: new_selected)}
  end

  def handle_event("toggle_source", _params, socket), do: {:noreply, socket}

  # -- Render --

  @impl true
  def render(assigns) do
    selected_sources =
      Enum.filter(assigns.all_sources, &(&1.source.id in assigns.selected_ids))

    assigns = assign(assigns, :selected_sources, selected_sources)

    ~H"""
    <.page width="frame">
      <:bleed :if={@species}>
        <.taxonomy_band ranks={@band_ranks} current={TaxonPath.current(@species)} />
      </:bleed>
      <:head :if={@species}><.comparison_header species={@species} /></:head>

      <div :if={@species} class="source-comparison-card">
        <div class="source-comparison">
          <.source_picker
            :if={@all_sources != []}
            sources={@all_sources}
            selected_ids={@selected_ids}
          />

          <.comparison_grid
            :if={@selected_sources != []}
            sources={@selected_sources}
            fields={@fields}
          />

          <p :if={@all_sources == []} class="source-comparison-empty">
            No source data available for this species.
          </p>
        </div>
      </div>
    </.page>
    """
  end

  # -- Components --

  attr :species, :any, required: true

  defp comparison_header(assigns) do
    ~H"""
    <.back navigate={~p"/species/#{@species.scientific_name}"}>Back to species</.back>
    <.header id="comparison-title">
      Compare sources for
      <.sci_name name={@species.scientific_name} hybrid={@species.is_hybrid} size="display" />
    </.header>
    """
  end

  attr :sources, :list, required: true
  attr :selected_ids, :list, required: true

  defp source_picker(assigns) do
    ~H"""
    <div class="source-picker">
      <span class="source-picker-label">Select sources to compare:</span>
      <div class="source-picker-chips">
        <button
          :for={ss <- @sources}
          type="button"
          phx-click="toggle_source"
          phx-value-id={ss.source.id}
          class={["source-chip", ss.source.id in @selected_ids && "selected"]}
          aria-pressed={to_string(ss.source.id in @selected_ids)}
        >
          {ss.source.name}
          <span :if={ss.is_preferred} class="source-chip-note">preferred</span>
        </button>
      </div>
      <span :if={length(@sources) > 4} class="source-picker-hint">
        Up to 4 at once
      </span>
    </div>
    """
  end

  attr :sources, :list, required: true
  attr :fields, :list, required: true

  defp comparison_grid(assigns) do
    column_count = length(assigns.sources)
    assigns = assign(assigns, :column_count, column_count)

    ~H"""
    <div class="comparison-grid" style={"--column-count: #{@column_count}"}>
      <%!-- Column headers --%>
      <div class="comparison-grid-header">
        <div class="comparison-field-label comparison-header-cell">Field</div>
        <div :for={ss <- @sources} class="comparison-source-header comparison-header-cell">
          <.link navigate={~p"/sources/#{ss.source.id}"} class="comparison-source-name">
            {ss.source.name}
          </.link>
          <span :if={ss.is_preferred} class="comparison-preferred-badge">Preferred source</span>
        </div>
      </div>

      <%!-- Field rows --%>
      <%= for field <- @fields do %>
        <.comparison_row :if={field_has_data?(@sources, field)} field={field} sources={@sources} />
      <% end %>
    </div>
    """
  end

  attr :field, :map, required: true
  attr :sources, :list, required: true

  defp comparison_row(assigns) do
    ~H"""
    <div class="comparison-row">
      <div class="comparison-field-label">{@field.label}</div>
      <div :for={ss <- @sources} class="comparison-value-cell" data-source={ss.source.name}>
        <.render_cell source={ss} field={@field} />
      </div>
    </div>
    """
  end

  attr :source, :any, required: true
  attr :field, :map, required: true

  defp render_cell(assigns) do
    value = get_source_value(assigns.source, assigns.field)
    assigns = assign(assigns, :value, value)

    ~H"""
    <%= case @value do %>
      <% nil -> %>
        <.no_statement />
      <% {:text, text} -> %>
        <div class="comparison-text-content">{text}</div>
      <% {:html, html} -> %>
        <div class="oc-prose">{raw(html)}</div>
    <% end %>
    """
  end

  # -- Data helpers --

  # The species page's tabs' rows, in its order; Oak Compendium's, on a
  # switched species, with its sections in place of its frozen text.
  defp shown_sources(species) do
    entries = Entries.for_species(species)
    rows = Map.new(species.species_sources, &{&1.source_id, &1})

    for %{source: source, content: content} <- entries.tabs do
      case content do
        {:text, ss} -> ss
        {:entry, _entry} -> with_sections(rows[source.id], species)
      end
    end
  end

  defp with_sections(row, species) do
    blank = Map.new(Oaks.Sources.description_fields(), &{&1, nil})
    struct(row, Map.merge(blank, Entries.oak_compendium_fields(species)))
  end

  defp get_source_value(species_source, %{key: :common_names, type: :array}) do
    case Species.common_names(species_source) do
      [] -> nil
      names -> {:text, Enum.join(names, ", ")}
    end
  end

  defp get_source_value(species_source, %{type: :markdown} = field) do
    value = Map.get(species_source, field.key)

    if value && String.trim(value) != "" do
      {:html, Markdown.render_html(value)}
    else
      nil
    end
  end

  defp field_has_data?(sources, field) do
    Enum.any?(sources, fn ss ->
      get_source_value(ss, field) != nil
    end)
  end
end
