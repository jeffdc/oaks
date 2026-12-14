defmodule OaksWeb.Workbench.Palette do
  @moduledoc """
  The palette: one query across an iNat observation (its URL or number:
  go to it when stored, else add it on this species' or taxon's page, or
  the genus page's; "add observation" goes to the add field), go to (taxa,
  species, the scoped species' parts and characters, and sources, each
  opening on the sources page), Oak
  Compendium's sections (each opens in its writing view), sources say (claims'
  values as written and description fields), Jeff's material and commands (the
  scoped species' external references), each group showing its first 8 and its
  total. A material goes to where it lives, found by its key; one linked to
  nothing shows in a dialog. `Oaks.Workbench.lookup/2` does the query; this
  adds each item's address (`to`) and the commands.

  The `WorkbenchKeys` hook drives it from its field: ↓ and ↑ move
  (`"down"`, `"up"`), Enter goes (`"choose"`), Shift+Enter peeks
  (`"choose"` with `peek`). A command is a link the hook clicks, so its
  new tab opens from the key press. The choice goes to the page as
  `{OaksWeb.Workbench.Palette, :go | :peek, item}` (`OaksWeb.Workbench.Shell`).
  """

  use OaksWeb, :live_component

  alias Oaks.Like
  alias Oaks.Observations
  alias Oaks.Sources
  alias Oaks.Workbench
  alias Oaks.Workbench.ObservationItems
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Components, ObservationEditor, Style}

  @impl true
  def mount(socket),
    do:
      {:ok,
       assign(socket, query: "", words: [], groups: [], items: [], cursor: 0, result_scope: :all)}

  @impl true
  def update(%{scope: scope} = assigns, socket) do
    socket = assign(socket, id: assigns.id, scope: scope)
    {:ok, if(socket.assigns[:searched], do: socket, else: search(socket, ""))}
  end

  @impl true
  def handle_event("search", %{"q" => query}, socket), do: {:noreply, search(socket, query)}

  def handle_event("down", _params, socket), do: {:noreply, move(socket, 1)}
  def handle_event("up", _params, socket), do: {:noreply, move(socket, -1)}

  def handle_event("choose", params, socket) do
    choose(socket, Enum.at(socket.assigns.items, socket.assigns.cursor), params["peek"] == true)
  end

  def handle_event("pick", %{"index" => index}, socket) do
    case Integer.parse(to_string(index)) do
      {i, ""} when i >= 0 -> choose(socket, Enum.at(socket.assigns.items, i), false)
      _ -> {:noreply, socket}
    end
  end

  defp choose(socket, nil, _peek), do: {:noreply, socket}
  defp choose(socket, %{type: :command}, _peek), do: {:noreply, socket}

  defp choose(socket, item, peek) do
    send(self(), {__MODULE__, if(peek, do: :peek, else: :go), item})
    {:noreply, socket}
  end

  defp move(%{assigns: %{items: []}} = socket, _by), do: socket

  defp move(socket, by) do
    %{items: items, cursor: cursor} = socket.assigns
    assign(socket, :cursor, Integer.mod(cursor + by, length(items)))
  end

  defp search(socket, query) do
    result = Workbench.lookup(query, socket.assigns.scope)
    commands = commands(result.scope, result.words)
    observation = observation(query, socket.assigns.scope)

    groups =
      [
        {"Observation", observation, length(observation)},
        {"Go to", Enum.map(result.go_to.items, &with_to/1), result.go_to.total},
        {"Sections", Enum.map(result.sections.items, &with_to/1), result.sections.total},
        {"Sources say", Enum.map(result.sources_say.items, &with_to/1), result.sources_say.total},
        {"Jeff's material", Enum.map(result.material.items, &with_to/1), result.material.total},
        {"Commands", Enum.take(commands, Workbench.max_shown()), length(commands)}
      ]
      |> Enum.reject(fn {_name, items, _total} -> items == [] end)

    {groups, items} = number(groups)

    assign(socket,
      query: query,
      searched: true,
      result_scope: result.scope,
      words: result.words,
      groups: groups,
      items: items,
      cursor: 0
    )
  end

  # Numbers the shown items across the groups, in order: the cursor's
  # positions.
  defp number(groups) do
    {groups, {items, _n}} =
      Enum.map_reduce(groups, {[], 0}, fn {name, items, total}, {all, n} ->
        numbered = Enum.with_index(items, n)
        {{name, numbered, total}, {all ++ items, n + length(items)}}
      end)

    {groups, items}
  end

  defp with_to(%{type: :taxon} = item), do: Map.put(item, :to, Paths.taxon_path(item.path))

  defp with_to(%{type: :species} = item),
    do: Map.put(item, :to, Paths.species_path(item.species, nil))

  defp with_to(%{type: type} = item) when type in [:part, :character],
    do: Map.put(item, :to, Paths.species_path(item.species, {type, item.key}))

  defp with_to(%{type: :sources} = item), do: Map.put(item, :to, Paths.sources_path())

  defp with_to(%{type: :source} = item),
    do: Map.put(item, :to, Paths.sources_path(item.source.id))

  defp with_to(%{type: :claim} = item),
    do: Map.put(item, :to, Paths.species_path(item.species, item.place))

  defp with_to(%{type: :description} = item),
    do: Map.put(item, :to, Paths.species_path(item.species, item.place))

  defp with_to(%{type: :section, species: name} = item) when is_binary(name),
    do: Map.put(item, :to, Paths.species_path(name, nil, write: true, section: item.section.id))

  defp with_to(%{type: :section} = item),
    do: Map.put(item, :to, Paths.taxon_path(item.path, section: item.section.id))

  defp with_to(%{type: :material, home: nil} = item), do: Map.put(item, :to, nil)

  defp with_to(%{type: :material} = item),
    do: Map.put(item, :to, Paths.material_path(item.home, item.material.external_key || ""))

  # An iNat observation's URL or number: go to it when stored, else add it
  # here (on a species or taxon page) or on the genus page; or, for words
  # of "add observation", go to the add field.
  defp observation(query, scope) do
    query = String.trim(query)

    case Workbench.observation_id(query) do
      nil ->
        if add_words?(query), do: [observation_item(:field, nil, here(scope))], else: []

      n ->
        case Observations.get_by_inat_id(n) do
          nil ->
            [observation_item(:add, n, here(scope))]

          stored ->
            [
              observation_item(
                :go,
                n,
                ObservationItems.refs()[ObservationItems.placed_at(stored)]
              )
            ]
        end
    end
  end

  defp observation_item(action, n, ref),
    do: %{
      type: :observation,
      action: action,
      inat_id: n,
      ref: ref,
      to: Paths.observations_path(ref, n || "")
    }

  defp here({kind, %{id: id}}) when kind in [:species, :taxon],
    do: ObservationItems.refs()[{kind, id}]

  defp here(_scope), do: nil

  # Every word begins "add" or "observation", and one begins the latter.
  defp add_words?(query) do
    words = query |> String.downcase() |> String.split()

    words != [] and Enum.any?(words, &String.starts_with?("observations", &1)) and
      Enum.all?(
        words,
        &(String.starts_with?("add", &1) or String.starts_with?("observations", &1))
      )
  end

  defp commands({:species, species}, words) do
    for reference <- Paths.references(species, Sources.list_species_sources(species.id)),
        Like.contains_all?(reference.name, words) do
      %{
        type: :command,
        name: reference.name,
        url: reference.url,
        species: species.scientific_name
      }
    end
  end

  defp commands(_scope, _words), do: []

  @impl true
  def render(assigns) do
    ~H"""
    <div
      id={@id}
      class={["fixed inset-0 z-40 flex items-start justify-center px-4 pt-[8vh]", Style.wash()]}
      phx-click-away={JS.push("wb:escape")}
    >
      <div
        class={Style.dialog("w-full max-w-2xl p-2")}
        role="dialog"
        aria-label="Palette"
      >
        <form id={"#{@id}-form"} phx-change="search" phx-submit="search" phx-target={@myself}>
          <input
            id={"#{@id}-input"}
            name="q"
            value={@query}
            type="text"
            autocomplete="off"
            spellcheck="false"
            placeholder="Go to or look up… (a species or taxon name scopes the rest)"
            role="combobox"
            aria-expanded="true"
            aria-controls={"#{@id}-results"}
            data-palette-input
            phx-debounce="120"
            phx-mounted={JS.focus()}
            class="w-full border border-ink-3 px-2 py-1 text-base outline-none"
          />
        </form>
        <p class="mt-1 text-xs text-ink-3">
          {scope_note(@result_scope)} · ↑↓ move · Enter go · ⇧Enter show in the panel · Esc close
        </p>
        <div id={"#{@id}-results"} role="listbox" class="mt-1 max-h-[60vh] overflow-y-auto">
          <p :if={@groups == [] and @query != ""} class="px-1.5 py-1 text-ink-3">Nothing found.</p>
          <section :for={{name, items, total} <- @groups}>
            <h5 class={[Style.heading(), "mt-2 mb-0.5 flex justify-between"]}>
              <span>{name}</span>
              <span>{if total > length(items), do: "#{length(items)} of #{total}", else: total}</span>
            </h5>
            <.result
              :for={{item, index} <- items}
              item={item}
              index={index}
              cursor={@cursor}
              words={@words}
              target={@myself}
            />
          </section>
        </div>
      </div>
    </div>
    """
  end

  attr :item, :map, required: true
  attr :index, :integer, required: true
  attr :cursor, :integer, required: true
  attr :words, :list, required: true
  attr :target, :any, required: true

  defp result(%{item: %{type: :command}} = assigns) do
    ~H"""
    <a
      href={@item.url}
      target="_blank"
      rel="noopener noreferrer"
      role="option"
      aria-selected={to_string(@index == @cursor)}
      data-palette-item
      data-external
      class="block px-1.5 py-0.5 text-ink hover:bg-paper-2 hover:no-underline aria-selected:bg-ochre/30"
    >
      Open {@item.name} for <Components.sci name={@item.species} />
    </a>
    """
  end

  defp result(assigns) do
    ~H"""
    <button
      type="button"
      role="option"
      aria-selected={to_string(@index == @cursor)}
      data-palette-item
      phx-click="pick"
      phx-value-index={@index}
      phx-target={@target}
      class="block w-full cursor-pointer px-1.5 py-0.5 text-left hover:bg-paper-2 aria-selected:bg-ochre/30"
    >
      <.label item={@item} words={@words} />
    </button>
    """
  end

  attr :item, :map, required: true
  attr :words, :list, required: true

  defp label(%{item: %{type: :observation, action: :go}} = assigns) do
    ~H"""
    Go to iNat {@item.inat_id}
    <span class="text-ink-3">
      ·
      <%= if @item.ref do %>
        placed at <ObservationEditor.subject_name ref={@item.ref} />
      <% else %>
        not placed yet
      <% end %>
    </span>
    """
  end

  defp label(%{item: %{type: :observation}} = assigns) do
    ~H"""
    {if @item.action == :add, do: "Add iNat #{@item.inat_id}", else: "Add observation…"}
    <span class="text-ink-3">
      ·
      <%= if @item.ref do %>
        here, <ObservationEditor.subject_name ref={@item.ref} />
      <% else %>
        on the genus page
      <% end %>
    </span>
    """
  end

  defp label(%{item: %{type: :taxon}} = assigns) do
    ~H"""
    <Components.taxon_name taxon={@item.taxon} />
    <span :if={@item.path != []} class="text-ink-3">· {Enum.join(@item.path, " › ")}</span>
    """
  end

  defp label(%{item: %{type: :species}} = assigns) do
    ~H"""
    <Components.sci name={@item.species} />
    """
  end

  defp label(%{item: %{type: type}} = assigns) when type in [:part, :character] do
    ~H"""
    <Components.sci name={@item.species} /> › {@item.label}
    """
  end

  defp label(%{item: %{type: :sources}} = assigns) do
    ~H"""
    Sources <span class="text-ink-3">· every source</span>
    """
  end

  defp label(%{item: %{type: :source}} = assigns) do
    ~H"""
    <span class="text-ink-2">source ·</span> {@item.source.name}
    """
  end

  defp label(%{item: %{type: :claim}} = assigns) do
    ~H"""
    <Components.sci name={@item.species} /> ·
    <span class="text-ink-2">{Components.source_label(@item.source)} · {@item.label}</span>
    <span class="block truncate text-ink-3">{snippet(@item.text, @words)}</span>
    """
  end

  defp label(%{item: %{type: :section}} = assigns) do
    ~H"""
    <Components.sci :if={@item.species} name={@item.species} />
    <Components.taxon_name :if={@item.taxon} taxon={@item.taxon} /> ·
    <span class="text-ink-2">section · {@item.label}</span>
    <span class="block truncate text-ink-3">{snippet(@item.text, @words)}</span>
    """
  end

  defp label(%{item: %{type: :description}} = assigns) do
    ~H"""
    <Components.sci name={@item.species} /> ·
    <span class="text-ink-2">{Components.source_label(@item.source)} · {Oaks.Workbench.Fields.label(
      @item.field
    )}</span>
    <span class="block truncate text-ink-3">{snippet(@item.text, @words)}</span>
    """
  end

  defp label(%{item: %{type: :material}} = assigns) do
    ~H"""
    <span class="text-ink-2 tabular-nums">{@item.material.external_key}</span>
    <span :if={@item.material.written_on} class="text-ink-3">· {@item.material.written_on}</span>
    <span class="text-ink-3">· {home_label(@item.home)}</span>
    <span class="block truncate text-ink-3">{snippet(@item.material.text, @words)}</span>
    """
  end

  defp home_label({:species, name}), do: "Q. " <> name
  defp home_label({:taxon, []}), do: "Quercus"
  defp home_label({:taxon, path}), do: List.last(path)
  defp home_label(nil), do: "linked to nothing yet"

  defp scope_note({:species, species}), do: "In #{species.scientific_name}"
  defp scope_note({:taxon, taxon}), do: "In #{taxon.level} #{taxon.name}"
  defp scope_note(_scope), do: "Everywhere"

  @doc """
  A line of `text` around the first of `words` it contains, with an
  ellipsis where it is cut.

      iex> OaksWeb.Workbench.Palette.snippet("short text", ["text"])
      "short text"
  """
  @spec snippet(String.t(), [String.t()]) :: String.t()
  def snippet(text, words) do
    text = String.replace(text, ~r/\s+/u, " ")
    down = String.downcase(text)

    start =
      Enum.find_value(words, 0, fn word ->
        case String.split(down, String.downcase(word), parts: 2) do
          [before, _] -> max(String.length(before) - 50, 0)
          _ -> nil
        end
      end)

    line = String.slice(text, start, 140)

    (if(start > 0, do: "…", else: "") <> line) <>
      if(start + 140 < String.length(text), do: "…", else: "")
  end
end
