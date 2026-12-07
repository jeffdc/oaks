defmodule OaksWeb.Workbench.IndexLive do
  @moduledoc """
  `/workbench`: every species with what it has (how many sources describe
  it), filterable by name and sortable by each column; below, the higher
  taxa. Each row opens its workspace. Claims and material join the counts
  with step 1's later PRs.
  """

  use OaksWeb, :live_view

  alias Oaks.Like
  alias Oaks.Workbench
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.Components

  on_mount OaksWeb.Workbench.Shell

  @impl true
  def mount(_params, _session, socket) do
    index = Workbench.index()

    {:ok,
     assign(socket,
       page_title: "Workbench",
       species: index.species,
       taxa: index.taxa,
       filter: "",
       sort: :name
     )}
  end

  @impl true
  def handle_event("filter", %{"filter" => filter}, socket),
    do: {:noreply, assign(socket, :filter, filter)}

  def handle_event("sort", %{"by" => by}, socket) when by in ~w(name descriptions),
    do: {:noreply, assign(socket, :sort, String.to_existing_atom(by))}

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :rows, rows(assigns.species, assigns.filter, assigns.sort))

    ~H"""
    <div class="mx-auto w-full max-w-3xl px-3 py-3">
      <form
        id="species-filter"
        phx-change="filter"
        phx-submit="filter"
        class="mb-2 flex items-center gap-2"
      >
        <input
          name="filter"
          value={@filter}
          type="search"
          autocomplete="off"
          placeholder="Filter species by name"
          phx-debounce="100"
          class="w-64 border border-ink-3/50 bg-white px-2 py-0.5"
        />
        <span class="text-ink-3">{length(@rows)} of {length(@species)} species</span>
      </form>

      <table class="w-full border-collapse">
        <thead>
          <tr class="border-b border-rule text-left text-[11px] uppercase tracking-wider text-ink-3">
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
                phx-value-by="descriptions"
                aria-pressed={to_string(@sort == :descriptions)}
              >
                Description sources{if @sort == :descriptions, do: " ↓"}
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
            <td class="py-0.5 text-right tabular-nums text-ink-2">{row.descriptions}</td>
          </tr>
        </tbody>
      </table>

      <h2 class="mt-6 mb-1 border-b border-rule pb-1 text-[11px] uppercase tracking-wider text-ink-3">
        Higher taxa
      </h2>
      <ul>
        <li
          :for={row <- @taxa}
          class={["flex justify-between py-0.5 pr-3", Components.indent(row.depth)]}
        >
          <.link navigate={Paths.taxon_path(row.path)}><Components.taxon_name taxon={row.taxon} /></.link>
          <span class="tabular-nums text-ink-3">{row.species_count} species</span>
        </li>
      </ul>
    </div>
    """
  end

  defp rows(species, filter, sort) do
    words = String.split(filter)

    species
    |> Enum.filter(&Like.contains_all?(&1.name, words))
    |> sort(sort)
  end

  defp sort(rows, :name), do: rows
  defp sort(rows, :descriptions), do: Enum.sort_by(rows, &{-&1.descriptions, &1.name})
end
