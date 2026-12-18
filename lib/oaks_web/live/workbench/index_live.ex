defmodule OaksWeb.Workbench.IndexLive do
  @moduledoc """
  `/workbench`, the landing page: the species Jeff has opened lately, then
  the species he has worked on (Oak Compendium has text for them, his own
  sources make claims about them, or his material is about them), sorted by
  what each has or by each count (claims, Oak Compendium's sections,
  material), with a toggle for all of them and a filter by name; below,
  the higher taxa with their section and material counts, and, when any
  observation is placed nowhere yet, a link to them on the genus' page. Each row opens its workspace; the palette (`S`) is the main
  way to jump. A fuller design for this page is still to come (Jeff,
  2026-12-08).

  The recently opened list is kept per browser by the `WorkbenchKeys`
  hook, which sends it here as `"wb:recent"`; no table holds it.

  `?add=` opens the add observation dialog
  (`OaksWeb.Workbench.ObservationAdd.add_param/2`) and `?material=<id>` a
  material's dialog (`OaksWeb.Workbench.Shell.material_param/2`), where
  the palette over a public page sends them.

  "+ New species" (or `?new=1`, where the Editor menu's Add species links)
  opens the new species form (`OaksWeb.Workbench.SpeciesEditor.new_form/1`),
  and "+ New taxon", by the higher taxa, the new taxon form
  (`OaksWeb.Workbench.TaxonEditor.new_form/1`). Their writing events pass
  `OaksWeb.Workbench.Writes`; a new species opens on its Names & status, a
  new taxon on its workspace.
  """

  use OaksWeb, :live_view

  alias Oaks.Like
  alias Oaks.Workbench
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Components, ObservationAdd, Shell, SpeciesEditor, Style, TaxonEditor}

  on_mount OaksWeb.Workbench.Shell
  on_mount OaksWeb.Workbench.Writes
  on_mount OaksWeb.Workbench.ObservationAdd

  @recent_max 10

  @impl true
  def mount(_params, _session, socket) do
    index = Workbench.index()

    {:ok,
     assign(socket,
       page_title: "Workbench",
       species: index.species,
       taxa: index.taxa,
       unplaced: index.unplaced,
       filter: "",
       show: :mine,
       sort: :has,
       recent: [],
       wants_recent: true,
       new_species: nil,
       new_taxon: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    new_species = if params["new"], do: SpeciesEditor.options()

    {:noreply,
     socket
     |> assign(:new_species, new_species)
     |> ObservationAdd.add_param(params["add"])
     |> Shell.material_param(params["material"])}
  end

  @impl true
  def handle_event("filter", %{"filter" => filter}, socket),
    do: {:noreply, assign(socket, :filter, filter)}

  def handle_event("sort", %{"by" => by}, socket)
      when by in ~w(name has claims sections material new set_aside),
      do: {:noreply, assign(socket, :sort, String.to_existing_atom(by))}

  def handle_event("show", %{"which" => which}, socket) when which in ~w(mine all),
    do: {:noreply, assign(socket, :show, String.to_existing_atom(which))}

  def handle_event("new_species", _params, socket),
    do: {:noreply, assign(socket, :new_species, SpeciesEditor.options())}

  def handle_event("new_taxon", _params, socket),
    do: {:noreply, assign(socket, :new_taxon, TaxonEditor.new_options())}

  # The browser's recently opened names, most recent first: only those
  # that name a species are kept.
  def handle_event("wb:recent", %{"names" => names}, socket) when is_list(names) do
    known = Map.new(socket.assigns.species, &{&1.name, &1})
    recent = for name <- Enum.take(names, @recent_max), row = known[name], do: row
    {:noreply, assign(socket, :recent, recent)}
  end

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns,
        rows: rows(assigns.species, assigns.filter, assigns.show, assigns.sort),
        mine_count: Enum.count(assigns.species, & &1.mine)
      )

    ~H"""
    <div class="mx-auto w-full max-w-3xl px-3 py-3">
      <SpeciesEditor.new_form :if={@new_species} options={@new_species} save_error={@save_error} />
      <p :if={!@new_species} class="mb-2">
        <button type="button" phx-click="new_species" class={Style.button()}>+ New species</button>
      </p>
      <p :if={@unplaced > 0} id="unplaced-observations" class="mb-2">
        <.link navigate={Paths.taxon_path([]) <> "#unplaced"}>
          {@unplaced} {if @unplaced == 1, do: "observation", else: "observations"} not placed yet
        </.link>
      </p>

      <section :if={@recent != []} id="recent" class="mb-4">
        <Components.heading title="Recently opened" />
        <p class="flex flex-wrap gap-x-4 gap-y-0.5">
          <.link :for={row <- @recent} navigate={Paths.species_path(row.name, nil)}>
            <Components.sci name={row.name} />
          </.link>
        </p>
      </section>

      <form
        id="species-filter"
        phx-change="filter"
        phx-submit="filter"
        class="mb-2 flex flex-wrap items-center gap-x-3 gap-y-1"
      >
        <input
          name="filter"
          value={@filter}
          type="search"
          autocomplete="off"
          placeholder="Filter species by name"
          phx-debounce="100"
          class={Style.field("w-64 px-2 py-0.5")}
        />
        <span>
          <Components.switch
            event="show"
            name="which"
            choices={[mine: "Worked on (#{@mine_count})", all: "All (#{length(@species)})"]}
            on={@show}
            separator=" · "
          />
        </span>
        <span class="text-ink-3">{length(@rows)} shown</span>
      </form>

      <table class="w-full border-collapse">
        <thead>
          <tr class={[Style.heading(), "border-b border-rule text-left"]}>
            <th class="py-1 font-semibold">
              <button
                type="button"
                phx-click="sort"
                phx-value-by="name"
                aria-pressed={to_string(@sort == :name)}
              >
                Species{if @sort == :name, do: " ↓"}
              </button>
            </th>
            <th class="py-1 text-right font-semibold">
              <button
                type="button"
                phx-click="sort"
                phx-value-by="has"
                aria-pressed={to_string(@sort == :has)}
              >
                Oak Compendium · sources{if @sort == :has, do: " ↓"}
              </button>
            </th>
            <th
              :for={
                {by, label} <- [
                  claims: "claims",
                  sections: "sections",
                  material: "material",
                  new: "new",
                  set_aside: "set aside"
                ]
              }
              class="py-1 pl-3 text-right font-semibold"
            >
              <button
                type="button"
                phx-click="sort"
                phx-value-by={by}
                aria-pressed={to_string(@sort == by)}
              >
                {label}{if @sort == by, do: " ↓"}
              </button>
            </th>
          </tr>
        </thead>
        <tbody>
          <tr :for={row <- @rows} class="border-b border-paper-2 hover:bg-paper-2">
            <td class="py-0.5">
              <.link navigate={Paths.species_path(row.name, nil)} class="block text-ink no-underline">
                <Components.sci name={row.name} />
              </.link>
            </td>
            <td class="py-0.5 text-right tabular-nums text-ink-2">
              {if row.mine, do: "✓", else: "–"} · {row.descriptions}
            </td>
            <td class="py-0.5 pl-3 text-right tabular-nums text-ink-2">{row.claims}</td>
            <td class="py-0.5 pl-3 text-right tabular-nums text-ink-2">{row.sections}</td>
            <td class="py-0.5 pl-3 text-right tabular-nums text-ink-2">{row.material.about}</td>
            <td class="py-0.5 pl-3 text-right tabular-nums text-ink-2">{row.material.new}</td>
            <td class="py-0.5 pl-3 text-right tabular-nums text-ink-2">{row.material.set_aside}</td>
          </tr>
        </tbody>
      </table>
      <p :if={@rows == []} class="py-2 text-ink-3">No species match.</p>

      <h2 class={[Style.heading(), "mt-6 mb-1 flex justify-between border-b border-rule pb-1"]}>
        Higher taxa
        <button
          :if={!@new_taxon}
          type="button"
          phx-click="new_taxon"
          class={Style.button()}
        >
          + New taxon
        </button>
      </h2>
      <TaxonEditor.new_form :if={@new_taxon} options={@new_taxon} save_error={@save_error} />
      <ul>
        <li
          :for={row <- @taxa}
          class={["flex justify-between py-0.5 pr-3", Components.indent(row.depth)]}
        >
          <.link navigate={Paths.taxon_path(row.path)}><Components.taxon_name taxon={row.taxon} /></.link>
          <span class="tabular-nums text-ink-3">
            {row.species_count} species <span :if={row.sections > 0}>· {row.sections} sections</span>
            <span :if={row.material.about > 0}>
              · {row.material.about} material{if row.material.new > 0,
                do: " · #{row.material.new} new"}{if row.material.set_aside > 0,
                do: " · #{row.material.set_aside} set aside"}
            </span>
          </span>
        </li>
      </ul>
    </div>
    """
  end

  defp rows(species, filter, show, sort) do
    words = String.split(filter)

    species
    |> Enum.filter(&((show == :all or &1.mine) and Like.contains_all?(&1.name, words)))
    |> sort(sort)
  end

  # By what each has: Jeff's first, then by how many sources describe it,
  # then by how many claims and how much material are about it; or by one
  # count.
  defp sort(rows, :name), do: rows

  defp sort(rows, :has),
    do:
      Enum.sort_by(
        rows,
        &{not &1.mine, -&1.descriptions, -&1.claims, -&1.material.about, &1.name}
      )

  defp sort(rows, by) when by in [:claims, :sections],
    do: Enum.sort_by(rows, &{-Map.fetch!(&1, by), &1.name})

  defp sort(rows, count),
    do: Enum.sort_by(rows, &{-Map.fetch!(&1.material, count(count)), &1.name})

  defp count(:material), do: :about
  defp count(count), do: count
end
