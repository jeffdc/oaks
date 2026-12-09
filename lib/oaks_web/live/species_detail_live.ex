defmodule OaksWeb.SpeciesDetailLive do
  @moduledoc """
  LiveView for a species' page: the species page for today's data
  (docs/species-photos-plan.md, Phase 4 decisions; design/prototype/
  species-today.html).

  The taxonomy band with the siblings menu; the title row with the common
  name the source order picks (`Oaks.Species.common_name/1`) and, for a
  hybrid, its parents; the not-covered notice when the Oak Compendium has no
  text for it; then its photos beside its text by source, in tabs in the
  source order (`Oaks.Species.ordered_sources/1`), opening on the first
  with any text unless the address names one (`?source=<source id>`); then its
  synonyms, subspecies and varieties, hybrids, external links, sources and
  the cite line, each only when it has data.

  A synonym's address redirects to its species; an unknown name raises
  `OaksWeb.NotFoundError`, a real 404 (the not-found page).

  Editors add photos from iNaturalist and manage them in two dialogs
  (`OaksWeb.SpeciesPhotos.AddPhotos` and `OaksWeb.SpeciesPhotos.ManagePhotos`),
  opened from the Edit menu; while a page is open to an editor it follows
  the species' photo changes (`Oaks.Images.subscribe/1`). Everything else
  is edited in the workbench, which the Edit menu opens
  (docs/facts-expansion/workbench-editing-step1.md).
  """

  use OaksWeb, :live_view

  alias Oaks.Images
  alias Oaks.Markdown
  alias Oaks.Species
  alias OaksWeb.Params
  alias OaksWeb.SpeciesName
  alias OaksWeb.SpeciesPhotos
  alias OaksWeb.TaxonPath

  # The siblings menu lists this many, around the species, and links to
  # the rest.
  @siblings_shown 12

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Species",
       species: nil,
       band_ranks: [],
       siblings: nil,
       images: [],
       hybrids: [],
       synonyms: [],
       external_links: [],
       sources: [],
       common_name: nil,
       covered: false,
       selected_source: nil,
       photo_dialog: nil,
       photo_counts: %{},
       subscribed_species_id: nil
     )}
  end

  @impl true
  def handle_params(%{"name" => name} = params, _uri, socket) do
    case socket.assigns.species do
      %{scientific_name: ^name} ->
        {:noreply, select_source(socket, params["source"])}

      _ ->
        case Species.get_species_full(name) do
          nil ->
            handle_not_found(socket, name)

          species ->
            {:noreply, socket |> load_species(species) |> select_source(params["source"])}
        end
    end
  end

  @impl true
  def handle_event("select_source", %{"id" => id}, socket) do
    case find_source(socket.assigns.sources, id) do
      nil -> {:noreply, socket}
      ss -> {:noreply, push_patch(socket, to: source_path(socket.assigns.species, ss))}
    end
  end

  def handle_event("open_photo_dialog", %{"dialog" => dialog}, socket)
      when dialog in ["add", "manage"] do
    if socket.assigns[:current_scope] do
      {:noreply, assign(socket, photo_dialog: String.to_existing_atom(dialog))}
    else
      {:noreply, socket}
    end
  end

  def handle_event("close_photo_dialog", _params, socket) do
    {:noreply, socket |> assign(photo_dialog: nil) |> assign_photo_counts()}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page width="frame">
      <:bleed :if={@species}>
        <.taxonomy_band ranks={@band_ranks} current={TaxonPath.current(@species)}>
          <:siblings :if={@siblings} label={@siblings.label}>
            <li :for={name <- @siblings.shown}>
              <span :if={name == @species.scientific_name} aria-current="page">
                <.sci_name name={name} abbreviate />
              </span>
              <.link :if={name != @species.scientific_name} navigate={~p"/species/#{name}"}>
                <.sci_name name={name} abbreviate />
              </.link>
            </li>
            <li :if={@siblings.all_path}>
              <.link navigate={@siblings.all_path}>
                All {@siblings.total} in
                <.sci_name name={@siblings.group} level={@siblings.level} />{if @siblings.level ==
                                                                                  "complex",
                                                                                do: " complex"}
              </.link>
            </li>
          </:siblings>
        </.taxonomy_band>
      </:bleed>
      <:head :if={@species}>
        <.species_title
          species={@species}
          common_name={@common_name}
          editor={@current_scope != nil}
          failed_photos={Map.get(@photo_counts, "failed", 0)}
        />
      </:head>

      <div :if={@species}>
        <.not_covered_notice :if={!@covered} id="not-covered">
          {if @sources != [],
            do: "Everything on this page comes from the sources listed, shown as they wrote it."}
        </.not_covered_notice>

        <.photo_columns id="species-main">
          <:photos>
            <.species_photos id="species-photos" images={@images} name={@page_title} />
          </:photos>
          <.source_tabs
            :if={@selected_source}
            id="source-tabs"
            selected={@selected_source.source_id}
            on_select="select_source"
          >
            <:tab
              :for={ss <- @sources}
              id={ss.source_id}
              name={ss.source.name}
              original={ss.url}
              about={~p"/sources/#{ss.source.id}"}
            />
            <:action :if={length(@sources) > 1}>
              <.compare_button
                navigate={~p"/species/#{@species.scientific_name}/compare"}
                id="compare-sources-link"
              >
                Compare sources
              </.compare_button>
            </:action>
            <:field
              :for={{label, value} <- source_fields(@selected_source)}
              label={label}
            >
              <%= case value do %>
                <% {:names, names} -> %>
                  {Enum.join(names, ", ")}
                <% text -> %>
                  <div class="oc-prose">{raw(Markdown.render_html(text))}</div>
              <% end %>
            </:field>
          </.source_tabs>
          <section :if={@sources == []} id="source-tabs" aria-label="Source data">
            <.section_heading>Source data</.section_heading>
            <p class="oc-empty">No source data for this oak yet.</p>
          </section>
        </.photo_columns>

        <div class="mt-s8 grid gap-s7">
          <section :if={@synonyms != []} id="species-synonyms">
            <.section_heading>
              Synonyms<:note>{count_label(length(@synonyms), "name")}</:note>
            </.section_heading>
            <.comma_list>
              <:item :for={name <- @synonyms}>
                <.sci_name name={name} abbreviate />
              </:item>
            </.comma_list>
          </section>

          <section :if={@hybrids != []} id="species-hybrids">
            <.section_heading>
              Hybrids<:note>{length(@hybrids)} known</:note>
            </.section_heading>
            <.hybrid_rows hybrids={@hybrids} />
          </section>

          <section id="species-external-links">
            <.section_heading>External links</.section_heading>
            <.ruled_rows>
              <:row :for={link <- @external_links} href={link.url} note={Oaks.Links.host(link.url)}>
                {link.name}
              </:row>
            </.ruled_rows>
          </section>

          <section :if={@sources != []} id="species-sources">
            <.section_heading>Sources</.section_heading>
            <.ruled_rows columns={1}>
              <:row :for={ss <- @sources}>
                <.link navigate={~p"/sources/#{ss.source.id}"}>
                  <.work_title title={ss.source.name} />
                </.link>
                <.source_mark :if={present?(ss.url)} href={ss.url}>original page</.source_mark>
              </:row>
            </.ruled_rows>
          </section>

          <.cite_line id="species-cite">
            Oak Compendium.
            <.sci_name
              name={@species.scientific_name}
              hybrid={@species.is_hybrid}
              author={@species.author}
            />{cite_stop(@species)} {cite_url(@species)} (accessed {Date.utc_today()}).
          </.cite_line>
        </div>
      </div>

      <.live_component
        :if={@species && @current_scope && @photo_dialog == :add}
        module={SpeciesPhotos.AddPhotos}
        id={photo_dialog_id(:add)}
        species={@species}
        current_scope={@current_scope}
      />

      <.live_component
        :if={@species && @current_scope && @photo_dialog == :manage}
        module={SpeciesPhotos.ManagePhotos}
        id={photo_dialog_id(:manage)}
        species={@species}
        current_scope={@current_scope}
      />
    </.page>
    """
  end

  # -- Title row --

  attr :species, :any, required: true
  attr :common_name, :any, default: nil
  attr :editor, :boolean, default: false
  attr :failed_photos, :integer, default: 0

  defp species_title(assigns) do
    assigns =
      assign(assigns,
        parents:
          [assigns.species.parent1, assigns.species.parent2]
          |> Enum.reject(&is_nil/1)
          |> Enum.map(& &1.scientific_name)
      )

    ~H"""
    <.header id="species-title">
      <.sci_name
        name={@species.scientific_name}
        hybrid={@species.is_hybrid}
        author={@species.author}
        size="display"
      />
      <:common_name :if={@common_name}>
        {elem(@common_name, 0)}
        <.source_mark
          patch={source_path(@species, elem(@common_name, 1))}
          title={"Open #{elem(@common_name, 1).source.name}"}
        >
          <.work_title title={elem(@common_name, 1).source.name} />
        </.source_mark>
      </:common_name>
      <:meta>{kind_word(@species)}</:meta>
      <:meta :if={@species.conservation_status}>
        <.iucn_status code={@species.conservation_status} />
      </:meta>
      <:subtitle :if={@species.is_hybrid}>
        <span id="species-parents">
          Hybrid of
          <%= case @parents do %>
            <% [p1, p2] -> %>
              <.parent_link name={p1} /> and <.parent_link name={p2} />
            <% [p] -> %>
              <.parent_link name={p} /> and an unrecorded parent
            <% [] -> %>
              unrecorded parents
          <% end %>
        </span>
      </:subtitle>
      <:actions :if={@editor}>
        <.edit_menu id="species-edit-menu">
          <:item
            href={OaksWeb.Workbench.species_path(@species.scientific_name, nil)}
            id="open-in-workbench-btn"
          >
            Open in workbench
          </:item>
          <:item click="open_photo_dialog" values={%{dialog: "add"}} id="add-photos-btn">
            Add photos from iNaturalist…
          </:item>
          <:item
            click="open_photo_dialog"
            values={%{dialog: "manage"}}
            id="manage-photos-btn"
            note={if @failed_photos > 0, do: "#{@failed_photos} failed"}
          >
            Manage photos…
          </:item>
        </.edit_menu>
      </:actions>
    </.header>
    """
  end

  attr :name, :string, required: true

  defp parent_link(assigns) do
    ~H"""
    <.link navigate={~p"/species/#{@name}"}><.sci_name
      name={@name}
      abbreviate
      weight="regular"
    /></.link>
    """
  end

  defp kind_word(%{is_hybrid: true}), do: "Hybrid"
  defp kind_word(_species), do: "Species"

  # The open source's nonempty fields, in today's order and labels.
  @field_labels [
    range: "Geographic range",
    growth_habit: "Growth habit",
    leaves: "Leaves",
    flowers: "Flowers",
    fruits: "Fruits",
    bark: "Bark",
    twigs: "Twigs",
    buds: "Buds",
    hardiness_habitat: "Hardiness and habitat",
    miscellaneous: "Additional information"
  ]

  defp source_fields(ss) do
    names =
      case Species.common_names(ss) do
        [] -> []
        names -> [{"Common names", {:names, names}}]
      end

    names ++
      for {field, label} <- @field_labels,
          value = Map.get(ss, field),
          present?(value),
          do: {label, value}
  end

  # -- Data loading --

  defp load_species(socket, species) do
    sources = Species.ordered_sources(species.species_sources)
    band_ranks = species |> Species.placement() |> TaxonPath.ranks()

    socket
    |> assign(
      species: species,
      band_ranks: band_ranks,
      siblings: siblings_menu(species, band_ranks),
      images: Images.list_for_species(species),
      hybrids: Species.hybrids_with_other_parent(species),
      synonyms: Species.synonyms(species),
      external_links: external_links(species),
      sources: sources,
      common_name: Species.common_name(sources),
      covered: Species.covered?(sources),
      page_title: SpeciesName.full_name(species.scientific_name, species.is_hybrid)
    )
    |> follow_photos()
  end

  # The tab the address names (?source=<source id>), else the first with
  # any text.
  defp select_source(socket, source_id) do
    sources = socket.assigns.sources

    assign(socket,
      selected_source: find_source(sources, source_id) || Species.default_source(sources)
    )
  end

  defp find_source(_sources, nil), do: nil

  defp find_source(sources, id) do
    id = Params.int(id)
    Enum.find(sources, &(&1.source_id == id))
  end

  defp source_path(species, ss),
    do: ~p"/species/#{species.scientific_name}?source=#{ss.source_id}"

  # The siblings menu: up to @siblings_shown names around the species, and
  # a link to its group's page when there are more.
  defp siblings_menu(species, band_ranks) do
    case Species.siblings(species) do
      nil ->
        nil

      %{level: level, name: group, names: names} ->
        total = length(names)
        shown = window(names, species.scientific_name, @siblings_shown)
        more? = total > length(shown) and level != "species"

        %{
          label: siblings_label(level, group, total),
          shown: shown,
          all_path: more? && List.last(band_ranks).path,
          total: total,
          group: group,
          level: level
        }
    end
  end

  defp siblings_label("complex", group, total),
    do: "#{group} complex · #{count_label(total, "species")}"

  defp siblings_label("species", group, total), do: "#{group} · #{count_label(total, "taxon")}"
  defp siblings_label(_level, group, total), do: "#{group} · #{count_label(total, "species")}"

  # `count` names from `names` that include `current` when it is among them.
  defp window(names, current, count) do
    index = Enum.find_index(names, &(&1 == current)) || 0
    start = index |> Kernel.-(div(count, 2)) |> max(0) |> min(max(length(names) - count, 0))
    Enum.slice(names, start, count)
  end

  @impl true
  def handle_info({:species_images_changed, species_id}, socket) do
    if socket.assigns.species && socket.assigns.species.id == species_id do
      for {dialog, module} <- [add: SpeciesPhotos.AddPhotos, manage: SpeciesPhotos.ManagePhotos],
          socket.assigns.photo_dialog == dialog do
        send_update(module, id: photo_dialog_id(dialog), refresh: true)
      end

      {:noreply,
       socket
       |> assign(images: Images.list_for_species(socket.assigns.species))
       |> assign_photo_counts()}
    else
      {:noreply, socket}
    end
  end

  defp photo_dialog_id(:add), do: "add-photos"
  defp photo_dialog_id(:manage), do: "manage-photos"

  # An editor's page follows the species' photos: it counts the failed
  # imports for the Edit menu, refreshes an open photo dialog and the
  # photos column.
  defp follow_photos(socket) do
    species = socket.assigns.species

    if socket.assigns[:current_scope] && connected?(socket) &&
         socket.assigns.subscribed_species_id != species.id do
      :ok = Images.subscribe(species)
      socket |> assign(subscribed_species_id: species.id) |> assign_photo_counts()
    else
      assign_photo_counts(socket)
    end
  end

  defp assign_photo_counts(%{assigns: %{species: %{} = species}} = socket) do
    if socket.assigns[:current_scope],
      do: assign(socket, photo_counts: Images.count_by_status(species)),
      else: socket
  end

  defp assign_photo_counts(socket), do: socket

  defp handle_not_found(socket, name) do
    case Species.find_synonym(name) do
      nil ->
        raise OaksWeb.NotFoundError, kind: :species, query: name

      canonical ->
        {:noreply, push_navigate(socket, to: ~p"/species/#{canonical.scientific_name}")}
    end
  end

  # -- Helpers --

  # The species' stored links, then iNaturalist and Wikipedia, by name.
  defp external_links(species) do
    stored =
      for %{name: name, url: url} <- species.external_links,
          is_binary(name) and is_binary(url),
          do: %{name: name, url: url}

    auto = [
      %{
        name: "iNaturalist",
        url:
          "https://www.inaturalist.org/search?q=#{URI.encode("Quercus #{species.scientific_name}")}"
      },
      %{
        name: "Wikipedia",
        url:
          "https://en.wikipedia.org/wiki/Quercus_#{String.replace(species.scientific_name, " ", "_")}"
      }
    ]

    Enum.sort_by(stored ++ auto, &String.downcase(&1.name))
  end

  # The page's address as a reader would copy it: only spaces encoded, so
  # a hybrid's sign stays legible (…/species/×%20fontana).
  defp cite_url(species),
    do: url(~p"/species") <> "/" <> String.replace(species.scientific_name, " ", "%20")

  # The full stop after the name, unless its authority already ends in one
  # ("emoryi Torr." is never "Torr..").
  defp cite_stop(species) do
    shown = if present?(species.author), do: species.author, else: species.scientific_name
    if String.ends_with?(String.trim(shown), "."), do: "", else: "."
  end

  defp present?(value), do: is_binary(value) and String.trim(value) != ""

  defp count_label(1, noun), do: "1 #{noun}"
  defp count_label(n, "species"), do: "#{n} species"
  defp count_label(n, "taxon"), do: "#{n} taxa"
  defp count_label(n, noun), do: "#{n} #{noun}s"
end
