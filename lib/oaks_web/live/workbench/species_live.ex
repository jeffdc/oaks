defmodule OaksWeb.Workbench.SpeciesLive do
  @moduledoc """
  `/workbench/:species`: one species' workspace (wireframe frame A): the
  header with its taxon path, the source its public page shows and the
  external references; the navigator (entries, the traits outline with
  markers, hybrids, material, photos); the trait editor, when a character
  is selected (`OaksWeb.Workbench.TraitEditor`); and the context panel,
  which follows the selection in the URL (`?c=`, `?p=`, `?e=`).

  The workspace loads once on mount; a selection is filtered from it in
  memory. A character shows its sources' claims grouped by value (Jeff's
  own sources first, each group's sources named on expand), each with
  "use", "cite" and "edit", then its part's other characters' claims,
  folded, then descriptions (with "extract"). Jeff's material shows below,
  citable whole or by a selected passage: a character's, then its parts',
  then the rest one click away (the material entry), with the Shell's
  filters; `?m=<key>` on the material entry finds one item.

  Writing events (`w:`) pass `OaksWeb.Workbench.Writes`, which calls
  `refresh/1` after each write and broadcasts it; another tab on the same
  species refreshes on the broadcast. `derive/1` is the one place the
  context and the editor are worked out, for a selection and after a
  write, so a write keeps the open palette peek and the "show more" limit.
  The problems list (step 5) says "none yet" where it will be.
  """

  use OaksWeb, :live_view

  alias Oaks.Claims
  alias Oaks.Sources
  alias Oaks.Workbench
  alias Oaks.Workbench.Traits
  alias OaksWeb.Params
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Components, Shell, TraitEditor, Writes}

  on_mount OaksWeb.Workbench.Shell
  on_mount OaksWeb.Workbench.Writes

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       workspace: nil,
       nav_filter: :data,
       editor: nil,
       claim_editor: nil,
       editing_claim: nil,
       term_offer: nil,
       confirm: nil,
       warning: nil,
       cite_picker: nil,
       value_tags: Claims.list_value_tags()
     )}
  end

  @impl true
  def handle_params(%{"species" => name} = params, _uri, socket) do
    socket =
      case socket.assigns.workspace do
        %{species: %{scientific_name: ^name}} -> socket
        _ -> load(socket, name)
      end

    selection = Paths.selection(params)

    {:noreply,
     socket
     |> assign(
       selection: selection,
       escape_path: selection && Paths.species_path(name, nil),
       peek: nil,
       material_limit: 100,
       term_offer: nil,
       confirm: nil,
       editing_claim: nil,
       cite_picker: nil
     )
     |> derive()
     |> Shell.find_material(params["m"])}
  end

  # The context panel and the trait editor for the selection, and the open
  # source claim's form: worked out here alone, after a selection and after
  # a write.
  defp derive(socket) do
    %{workspace: workspace, selection: selection} = socket.assigns
    context = Workbench.context(workspace, selection)

    editor =
      case context do
        %{row: %{type: :character} = row} -> Traits.editor(workspace, row)
        _ -> nil
      end

    assign(socket,
      context: context,
      editor: editor,
      claim_editor:
        socket.assigns.editing_claim &&
          Traits.claim_editor(workspace, socket.assigns.editing_claim),
      warning:
        case socket.assigns.confirm do
          {:delete, id} -> Traits.delete_warning(workspace, id)
          _ -> nil
        end
    )
  end

  @doc """
  Reloads what a write changes (`Oaks.Workbench.reload/2`) and works out
  the panel and editor again, keeping the peek and the material limit:
  `OaksWeb.Workbench.Writes` calls it after a write, and the page on
  another tab's.
  """
  @spec refresh(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def refresh(socket) do
    socket
    |> assign(:workspace, Workbench.reload(socket.assigns.workspace, :claims))
    |> assign(:value_tags, Claims.list_value_tags())
    |> derive()
  end

  @impl true
  def handle_info({Writes, :claims}, socket), do: {:noreply, refresh(socket)}

  defp load(socket, name) do
    case Workbench.species_workspace(name) do
      nil ->
        raise OaksWeb.NotFoundError, kind: :species, query: name

      workspace ->
        if connected?(socket),
          do: Phoenix.PubSub.subscribe(Oaks.PubSub, Writes.topic(workspace.species.id))

        assign(socket,
          workspace: workspace,
          page_title: "#{name} · Workbench",
          opened: name,
          palette_scope: {:species, workspace.species},
          references: Paths.references(workspace.species, workspace.sources),
          material_keys: Components.material_keys(workspace.material)
        )
    end
  end

  @impl true
  def handle_event("nav_filter", %{"show" => show}, socket) when show in ~w(data all empty),
    do: {:noreply, assign(socket, :nav_filter, String.to_existing_atom(show))}

  # The `f` key (OaksWeb.Workbench.Keys): the next traits filter.
  def handle_event("wb:filter", _params, socket) do
    next = %{data: :all, all: :empty, empty: :data}
    {:noreply, update(socket, :nav_filter, &Map.fetch!(next, &1))}
  end

  # The inline confirms: delete a claim (naming what goes with it), and
  # switching a hybrid's values between stated and relative. Keep (or Esc)
  # drops it.
  def handle_event("wb:confirm", %{"what" => "delete", "claim" => id}, socket) do
    case Params.int(id) do
      nil -> {:noreply, socket}
      id -> {:noreply, socket |> assign(:confirm, {:delete, id}) |> derive()}
    end
  end

  def handle_event("wb:confirm", %{"what" => "relative"} = params, socket),
    do: {:noreply, assign(socket, :confirm, {:relative, params["relation"], params["parent"]})}

  def handle_event("wb:confirm", %{"what" => "stated"}, socket),
    do: {:noreply, assign(socket, :confirm, :stated)}

  def handle_event("wb:keep", _params, socket),
    do: {:noreply, assign(socket, confirm: nil, warning: nil)}

  # A source's claim's edit form: open one, or close it.
  def handle_event("wb:edit_claim", params, socket) do
    id = Params.int(params["claim"])
    id = if id == socket.assigns.editing_claim, do: nil, else: id

    {:noreply, socket |> assign(editing_claim: id, confirm: nil) |> derive()}
  end

  def handle_event("wb:term_offer_cancel", _params, socket),
    do: {:noreply, assign(socket, :term_offer, nil)}

  # The `@` key: the cite picker, into the open editor.
  def handle_event("wb:cite_picker", _params, %{assigns: %{editor: nil}} = socket),
    do: {:noreply, socket}

  def handle_event("wb:cite_picker", _params, socket),
    do: {:noreply, assign(socket, :cite_picker, cite_picker(socket, ""))}

  def handle_event("wb:cite_query", %{"q" => query}, socket),
    do: {:noreply, assign(socket, :cite_picker, cite_picker(socket, query))}

  defp cite_picker(socket, query),
    do: %{query: query, result: Workbench.cite_lookup(socket.assigns.workspace, query)}

  @doc """
  The palette's choice (`OaksWeb.Workbench.Shell`): an item on this
  species is patched in rather than remounted; a peek shows a description,
  a material, or one of this species' parts or characters, in the context
  panel without changing the selection. Anything else is the default (go).
  """
  def handle_palette(action, item, socket) do
    name = socket.assigns.workspace.species.scientific_name

    case {action, item} do
      {:peek, %{type: :description}} ->
        {:noreply, assign(socket, :peek, %{kind: :description, item: item})}

      {:peek, %{type: :claim}} ->
        {:noreply, assign(socket, :peek, %{kind: :claim, item: item})}

      {:peek, %{type: :material}} ->
        {:noreply, assign(socket, :peek, %{kind: :material, item: item})}

      {:go, %{type: :material, home: {:species, ^name}}} ->
        {:noreply, push_patch(socket, to: item.to)}

      {:peek, %{type: type, species: ^name, key: key}} when type in [:part, :character] ->
        context = Workbench.context(socket.assigns.workspace, {type, key})
        {:noreply, assign(socket, :peek, %{kind: :context, context: context})}

      {_action, %{species: ^name}} ->
        {:noreply, push_patch(socket, to: item.to)}

      _ ->
        :default
    end
  end

  # -- Render --

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex flex-1 flex-col">
      <.species_header workspace={@workspace} references={@references} />
      <div class={[
        "grid flex-1 md:grid-cols-[17rem_minmax(0,1fr)]",
        @editor && "lg:grid-cols-[17rem_minmax(0,1fr)_minmax(0,1fr)]"
      ]}>
        <.navigator workspace={@workspace} selection={@selection} filter={@nav_filter} />
        <TraitEditor.editor
          :if={@editor}
          editor={@editor}
          save_error={@save_error}
          term_offer={@term_offer}
          confirm={@confirm}
          warning={@warning}
        />
        <section
          id="context-panel"
          class="order-first min-w-0 bg-white px-4 py-3 md:order-none"
          aria-live="polite"
        >
          <.peek :if={@peek} peek={@peek} species={@workspace.species.scientific_name} />
          <.panel
            :if={!@peek}
            context={@context}
            workspace={@workspace}
            material_filter={@material_filter}
            material_limit={@material_limit}
            material_keys={@material_keys}
            writing={
              %{
                editor: @editor,
                claim_editor: @claim_editor,
                save_error: @save_error,
                term_offer: @term_offer,
                confirm: @confirm,
                warning: @warning
              }
            }
          />
        </section>
      </div>
      <datalist id="value-tags">
        <option :for={tag <- @value_tags} value={tag} />
      </datalist>
      <.cite_picker :if={@cite_picker && @editor} picker={@cite_picker} target={@editor.target} />
      <footer class="border-t border-rule bg-paper-2 px-3 py-1.5">
        <b>Problems</b> <span class="text-ink-3">none yet (step 5)</span>
      </footer>
    </div>
    """
  end

  attr :workspace, :map, required: true
  attr :references, :list, required: true

  defp species_header(assigns) do
    assigns =
      assign(assigns,
        main: Enum.filter(assigns.references, &(&1.group == :main)),
        regional: Enum.filter(assigns.references, &(&1.group == :regional)),
        path: header_path(assigns.workspace.placement)
      )

    ~H"""
    <header class="border-b border-rule px-3 py-2">
      <p class="text-ink-3">
        <.link navigate={Paths.taxon_path([])}>Quercus</.link>
        <span :for={step <- @path}>
          › <.link navigate={step.path}>{step.label}</.link>
        </span>
      </p>
      <h1 class="text-lg">
        <b><i>Quercus {@workspace.species.scientific_name}</i></b>
        <span :if={@workspace.species.author} class="text-ink-2">{@workspace.species.author}</span>
        <span :if={@workspace.common_name} class="text-ink-2">· {@workspace.common_name}</span>
      </h1>
      <p class="text-ink-2">
        On the site: <b :if={@workspace.shown_source}>{@workspace.shown_source.source.name}</b>
        <span :if={!@workspace.shown_source}>no source yet</span>
        <.link href={~p"/species/#{@workspace.species.scientific_name}"} class="ml-2 text-pencil">
          public page
        </.link>
      </p>
      <p class="mt-1 flex flex-wrap gap-x-3 gap-y-0.5" id="references">
        <a
          :for={ref <- @main}
          href={ref.url}
          target="_blank"
          rel="noopener noreferrer"
          class="text-pencil"
        >
          {ref.name}
        </a>
        <span :if={@regional != []} class="text-ink-3">
          Regional:
          <a
            :for={ref <- @regional}
            href={ref.url}
            target="_blank"
            rel="noopener noreferrer"
            class="ml-2 text-pencil"
          >
            {ref.name}
          </a>
        </span>
      </p>
    </header>
    """
  end

  # The placement's steps below the genus, each with its workbench page:
  # a rank's taxon page, a variety's species' workspace.
  defp header_path(placement) do
    {steps, _names} =
      Enum.map_reduce(placement, [], fn
        %{level: "species", name: name}, names ->
          {%{label: "Q. #{name}", path: Paths.species_path(name, nil)}, names}

        %{level: level, name: name}, names ->
          names = names ++ [name]
          {%{label: "#{level} #{name}", path: Paths.taxon_path(names)}, names}
      end)

    steps
  end

  attr :workspace, :map, required: true
  attr :selection, :any, required: true
  attr :filter, :atom, required: true

  defp navigator(assigns) do
    ws = assigns.workspace
    entry_marker = &marker_for(ws.descriptions, {:entry, &1})

    assigns =
      assign(assigns,
        name: ws.species.scientific_name,
        rows: visible_rows(ws, assigns.filter, assigns.selection),
        range: entry_marker.("range"),
        notes: entry_marker.("notes")
      )

    ~H"""
    <nav
      id="navigator"
      class="border-r border-rule bg-paper py-2 md:sticky md:top-0 md:max-h-screen md:overflow-y-auto"
      aria-label="Navigator"
    >
      <Components.heading title="Entry" class="px-3" />
      <.nav_row name={@name} selection={@selection} to={{:entry, "names"}}>
        Names &amp; status
      </.nav_row>
      <.nav_row name={@name} selection={@selection} to={{:entry, "range"}} marker={@range}>
        Range
      </.nav_row>
      <.nav_row name={@name} selection={@selection} to={{:entry, "notes"}} marker={@notes}>
        Notes
      </.nav_row>

      <h4 class="mt-3 mb-1 flex justify-between px-3 text-[11px] uppercase tracking-wider text-ink-3">
        <span>Traits</span>
        <span class="normal-case tracking-normal">
          <%= for {show, label} <- [data: "has data", all: "all", empty: "empty"] do %>
            <button
              type="button"
              phx-click="nav_filter"
              phx-value-show={show}
              aria-pressed={to_string(@filter == show)}
              class="aria-pressed:font-semibold aria-pressed:text-ink"
            >
              {label}
            </button><span :if={show != :empty}> · </span>
          <% end %>
          <OaksWeb.Workbench.Layouts.kbd>f</OaksWeb.Workbench.Layouts.kbd>
        </span>
      </h4>
      <.nav_row
        :for={row <- @rows}
        name={@name}
        selection={@selection}
        to={{row.type, row.key}}
        marker={@workspace.markers[row.key]}
        depth={row.depth}
        part={row.type == :part}
      >
        {row.label}
        <span :if={advanced?(row)} class="text-ink-3" title="An advanced property">(advanced)</span>
      </.nav_row>
      <p :if={@rows == []} class="px-3 text-ink-3">
        Nothing here has data yet: show <button
          type="button"
          phx-click="nav_filter"
          phx-value-show="all"
          class="underline"
        >all</button>.
      </p>

      <Components.heading title="Also" class="px-3" />
      <.nav_row
        name={@name}
        selection={@selection}
        to={{:entry, "hybrids"}}
        count={length(@workspace.hybrids)}
      >
        Hybrids
      </.nav_row>
      <.nav_row
        name={@name}
        selection={@selection}
        to={{:entry, "material"}}
        count={material_count(@workspace.material)}
      >
        Material
      </.nav_row>
      <.link
        href={~p"/species/#{@name}"}
        target="_blank"
        class="flex justify-between gap-2 px-3 py-px text-ink no-underline hover:bg-paper-2 focus:bg-pencil/15 focus:outline-none"
      >
        <span>Photos ↗</span><span class="text-ink-3">{@workspace.photo_count}</span>
      </.link>
    </nav>
    """
  end

  # The traits outline: what has data (a claim, a description or
  # material), all of it, or what has nothing. Has data keeps the parts above
  # what it shows, as headings, the selected row, and every row in the
  # parts the selection is in; empty keeps every part.
  defp visible_rows(workspace, :all, _selection), do: workspace.outline

  defp visible_rows(workspace, :empty, _selection),
    do: Enum.filter(workspace.outline, &(&1.type == :part or not has_data?(workspace, &1)))

  defp visible_rows(workspace, :data, selection) do
    open = open_parts(workspace.outline, selection)

    shown =
      for row <- workspace.outline,
          has_data?(workspace, row) or {row.type, row.key} == selection or
            Enum.any?(row.chain, &(&1.key in open)),
          into: MapSet.new(),
          do: row

    above = for row <- shown, part <- row.chain, into: MapSet.new(), do: part.key

    Enum.filter(
      workspace.outline,
      &(MapSet.member?(shown, &1) or (&1.type == :part and MapSet.member?(above, &1.key)))
    )
  end

  # The parts the selection is in, whose rows "has data" opens: select leaf,
  # or anything under it, and all of leaf's parts and characters show.
  defp open_parts(outline, {type, key}) when type in [:part, :character] do
    case Enum.find(outline, &(&1.type == type and &1.key == key)) do
      nil -> []
      row -> Enum.map(row.chain, & &1.key)
    end
  end

  defp open_parts(_outline, _selection), do: []

  defp has_data?(workspace, row) do
    workspace.markers[row.key] != :none or
      MapSet.member?(workspace.material_places, {row.type, row.key})
  end

  # The navigator's material count: how many, and how many are new.
  defp material_count([]), do: "0"

  defp material_count(items) do
    new = Enum.count(items, &(&1.material.triage_state == "new"))
    if new > 0, do: "#{length(items)} · #{new} new", else: "#{length(items)}"
  end

  defp advanced?(%{type: :character, item: %{property: %{advanced: true}}}), do: true
  defp advanced?(_row), do: false

  defp marker_for(descriptions, place),
    do: if(Enum.any?(descriptions, &(&1.place == place)), do: :description, else: :none)

  attr :name, :string, required: true
  attr :selection, :any, required: true
  attr :to, :any, required: true
  attr :marker, :atom, default: nil
  attr :count, :any, default: nil
  attr :depth, :integer, default: 0
  attr :part, :boolean, default: false
  slot :inner_block, required: true

  defp nav_row(assigns) do
    ~H"""
    <.link
      patch={Paths.species_path(@name, @to)}
      data-nav-row
      aria-current={if @selection == @to, do: "true"}
      class={[
        "flex justify-between gap-2 py-px pr-3 text-ink no-underline hover:bg-paper-2",
        "focus:bg-pencil/15 focus:outline-none",
        "aria-[current]:bg-pencil/20 aria-[current]:font-semibold",
        Components.indent(@depth),
        @part && @depth == 0 && "mt-1 font-semibold"
      ]}
    >
      <span>{render_slot(@inner_block)}</span>
      <Components.marker :if={@marker} marker={@marker} />
      <span :if={@count} class="text-ink-3">{@count}</span>
    </.link>
    """
  end

  # -- The context panel --

  attr :context, :map, required: true
  attr :workspace, :map, required: true
  attr :material_filter, :map, required: true
  attr :material_limit, :integer, required: true
  attr :material_keys, :any, required: true
  attr :writing, :map, default: %{editor: nil}

  defp panel(%{context: %{selection: {type, _key}, row: row}} = assigns)
       when type in [:part, :character] do
    assigns =
      assign(assigns, row: row, title: trait_title(row), cite: assigns.writing.editor != nil)

    ~H"""
    <h2 class="text-base font-semibold">{@title}</h2>
    <p :if={@row.type == :character} class="mb-2 text-ink-3">
      {@row.item.property.kind}{unit(@row.item)}{definition(@row.item.property)}
    </p>
    <p :if={@row.type == :part} class="mb-2 text-ink-3">part</p>
    <.claims
      claims={@context.claims}
      row={@row}
      species={@workspace.species.scientific_name}
      writing={@writing}
    />
    <Components.heading title="Descriptions">
      <:note>{length(@context.descriptions)}</:note>
    </Components.heading>
    <Components.descriptions descriptions={@context.descriptions} extract={@cite} />
    <Components.heading title="Material">
      <:note>{length(@context.material.here)}</:note>
    </Components.heading>
    <Components.material_filters filter={@material_filter} />
    <Components.material_list
      id="material-here"
      items={@context.material.here}
      filter={@material_filter}
      limit={@material_limit}
      home={{:species, @workspace.species.scientific_name}}
      keys={@material_keys}
      empty={"None linked to this #{@row.type}."}
      cite={@cite}
    />
    <%= if @context.material.above != [] do %>
      <Components.heading title={"On #{parts_above(@row)}"}>
        <:note>{length(@context.material.above)}</:note>
      </Components.heading>
      <Components.material_list
        id="material-above"
        items={@context.material.above}
        filter={@material_filter}
        limit={@material_limit}
        home={{:species, @workspace.species.scientific_name}}
        keys={@material_keys}
        cite={@cite}
      />
    <% end %>
    <.more_material workspace={@workspace} rest={@context.material.rest} />
    """
  end

  defp panel(%{context: %{selection: {:entry, "names"}}} = assigns) do
    ~H"""
    <h2 class="mb-2 text-base font-semibold">Names &amp; status</h2>
    <dl class="grid grid-cols-[9rem_minmax(0,1fr)] gap-x-3 gap-y-1">
      <dt class="text-ink-3">Name</dt>
      <dd><i>Quercus {@workspace.species.scientific_name}</i> {@workspace.species.author}</dd>
      <dt :if={@workspace.species.is_hybrid} class="text-ink-3">Parents</dt>
      <dd :if={@workspace.species.is_hybrid}>
        <.parent species={@workspace.species.parent1} /> ×
        <.parent species={@workspace.species.parent2} />
      </dd>
      <dt class="text-ink-3">Status</dt>
      <dd>{@workspace.species.conservation_status || "none recorded"}</dd>
      <dt class="text-ink-3">Synonyms</dt>
      <dd>{if @workspace.synonyms == [], do: "none", else: Enum.join(@workspace.synonyms, "; ")}</dd>
      <%= for row <- @workspace.sources, names = Map.get(@workspace.common_names, row.source_id, []), names != [] do %>
        <dt class="text-ink-3">Common names · {Components.source_label(row.source)}</dt>
        <dd>{Enum.join(names, ", ")}</dd>
      <% end %>
    </dl>
    """
  end

  defp panel(%{context: %{selection: {:entry, entry}}} = assigns) when entry in ~w(range notes) do
    assigns = assign(assigns, title: if(entry == "range", do: "Range", else: "Notes"))

    ~H"""
    <h2 class="mb-2 text-base font-semibold">{@title}</h2>
    <Components.descriptions descriptions={@context.descriptions} />
    <Components.heading title="Material" />
    <p class="text-ink-3">Jeff's material isn't sorted by range or notes.</p>
    <.more_material workspace={@workspace} rest={@context.material.rest} />
    """
  end

  defp panel(%{context: %{selection: {:entry, "hybrids"}}} = assigns) do
    ~H"""
    <h2 class="mb-2 text-base font-semibold">Hybrids</h2>
    <p :if={@workspace.hybrids == []} class="text-ink-3">None recorded.</p>
    <ul>
      <li :for={hybrid <- @workspace.hybrids}>
        <.link navigate={Paths.species_path(hybrid.name, nil)}><Components.sci name={hybrid.name} /></.link>
        <span :if={hybrid.other} class="text-ink-3">with <i>{hybrid.other}</i></span>
      </li>
    </ul>
    """
  end

  defp panel(%{context: %{selection: {:entry, "material"}}} = assigns) do
    ~H"""
    <h2 class="mb-2 text-base font-semibold">
      Material <span class="font-normal text-ink-3">{length(@context.material.here)}</span>
    </h2>
    <Components.material_filters filter={@material_filter} />
    <Components.material_list
      id="material-all"
      items={@context.material.here}
      filter={@material_filter}
      limit={@material_limit}
      home={{:species, @workspace.species.scientific_name}}
      keys={@material_keys}
      empty="No material is linked to this species."
    />
    """
  end

  defp panel(assigns) do
    ~H"""
    <p class="mb-3 text-ink-3">
      Select an entry, part or character in the navigator (↑↓ or j k, then Enter), or press <b>S</b>.
    </p>
    <Components.heading title="Sources">
      <:note>{length(@workspace.sources)}</:note>
    </Components.heading>
    <ul>
      <li :for={row <- @workspace.sources} class="py-0.5">
        <span class="text-ink-2">{Components.source_label(row.source)}:</span>
        <%= for d <- Enum.filter(@workspace.descriptions, &(&1.row.id == row.id)) do %>
          <.link
            patch={Paths.species_path(@workspace.species.scientific_name, d.place)}
            class="mr-2 text-pencil"
          >
            {Oaks.Workbench.Fields.label(d.field)}
          </.link>
        <% end %>
      </li>
    </ul>
    """
  end

  attr :claims, :map, required: true
  attr :row, :map, required: true
  attr :species, :string, required: true
  attr :writing, :map, default: %{editor: nil}

  # A character's claims: Oak Compendium's (in the trait editor when it is
  # open), the other sources' grouped by value, each with use, cite and
  # edit, then its part's other characters' claims, folded. A part's:
  # every character's at or under it, each under its label.
  defp claims(%{row: %{type: :character}} = assigns) do
    others = assigns.claims.others

    assigns =
      assign(assigns,
        own: hd(assigns.claims.here),
        others_count:
          Components.claim_count(others, :sources) +
            Components.claim_count(others, :oak_compendium)
      )

    ~H"""
    <%= if !@writing.editor do %>
      <Components.heading title="Oak Compendium" />
      <Components.claim_groups groups={@own.oak_compendium} empty="None yet." />
    <% end %>
    <Components.heading title="Sources' claims">
      <:note>{Components.claim_count(@claims.here, :sources)}</:note>
    </Components.heading>
    <Components.claim_groups groups={@own.sources} empty="No source's claims.">
      <:actions :let={item}>
        <.claim_actions :if={@writing.editor} item={item} writing={@writing} />
      </:actions>
    </Components.claim_groups>
    <TraitEditor.new_claim_form
      :if={@writing.editor}
      character={@row.key}
      sources={writable_sources()}
      save_error={@writing.save_error}
    />
    <details :if={@claims.others != []} id="part-claims" class="mt-1.5">
      <summary class="cursor-pointer text-ink-2">
        {List.last(@row.chain).name}'s other characters ({claims_label(@others_count)})
      </summary>
      <Components.character_claims
        entries={@claims.others}
        which={:oak_compendium}
        species={@species}
      />
      <Components.character_claims entries={@claims.others} which={:sources} species={@species} />
    </details>
    """
  end

  defp claims(assigns) do
    ~H"""
    <Components.heading title="Oak Compendium">
      <:note>select a character to edit</:note>
    </Components.heading>
    <Components.none_yet :if={Components.claim_count(@claims.here, :oak_compendium) == 0}>
      None yet.
    </Components.none_yet>
    <Components.character_claims entries={@claims.here} which={:oak_compendium} species={@species} />
    <Components.heading title="Sources' claims">
      <:note>{Components.claim_count(@claims.here, :sources)}</:note>
    </Components.heading>
    <Components.none_yet :if={Components.claim_count(@claims.here, :sources) == 0}>
      No source's claims.
    </Components.none_yet>
    <Components.character_claims entries={@claims.here} which={:sources} species={@species} />
    """
  end

  attr :item, :map, required: true
  attr :writing, :map, required: true

  # Under a source's claim, while an editor is open: use (when it has
  # parsed values), cite and edit, and its edit form when open.
  defp claim_actions(assigns) do
    assigns =
      assign(assigns,
        editing:
          assigns.writing.claim_editor &&
            assigns.writing.claim_editor.item.claim.id == assigns.item.claim.id
      )

    ~H"""
    <p class="text-xs">
      <button
        :if={@item.claim.values != []}
        type="button"
        phx-click="w:use"
        phx-value-claim={@item.claim.id}
        class="text-pencil"
      >
        use
      </button>
      <TraitEditor.cite_button cited={"claim:#{@item.claim.id}"} />
      <button
        type="button"
        phx-click="wb:edit_claim"
        phx-value-claim={@item.claim.id}
        class="ml-1 text-pencil"
      >
        {if @editing, do: "close", else: "edit"}
      </button>
    </p>
    <TraitEditor.claim_form
      :if={@editing}
      claim_editor={@writing.claim_editor}
      save_error={@writing.save_error}
      term_offer={@writing.term_offer}
      confirm={@writing.confirm}
      warning={@writing.warning}
    />
    """
  end

  # The sources whose claims are entered here: every one but Oak
  # Compendium, whose claims are conclusions.
  defp writable_sources,
    do: Enum.reject(Sources.list_sources(), &(&1.kind == "oak_compendium"))

  attr :picker, :map, required: true
  attr :target, :string, required: true

  # The cite picker (the `@` key): an observation, sources' claims and
  # Jeff's material, each a button that cites it into the open editor.
  defp cite_picker(assigns) do
    ~H"""
    <div
      id="cite-picker"
      class="fixed inset-0 z-40 flex items-start justify-center bg-black/20 px-4 pt-[8vh]"
      phx-click-away={JS.push("wb:escape")}
    >
      <div class="w-full max-w-2xl border border-ink-3 bg-white p-3" role="dialog" aria-label="Cite">
        <form id="cite-picker-form" phx-change="wb:cite_query" phx-submit="wb:cite_query">
          <input
            name="q"
            value={@picker.query}
            type="search"
            autocomplete="off"
            phx-debounce="150"
            phx-mounted={JS.focus()}
            data-cite-picker-input
            placeholder="Cite: words of a claim or material, or an observation's number or URL"
            class="w-full border border-ink-3/50 px-1.5 py-1"
          />
        </form>
        <ul class="mt-2">
          <li :if={@picker.result.observation}>
            <.cite_result target={@target} cited={"observation:#{@picker.result.observation}"}>
              iNat observation {@picker.result.observation}
            </.cite_result>
          </li>
          <li :for={item <- @picker.result.claims}>
            <.cite_result target={@target} cited={"claim:#{item.claim.id}"}>
              <span class="text-ink-2">{item.source.name}:</span> {item.shown}
            </.cite_result>
          </li>
          <li :for={item <- @picker.result.material}>
            <.cite_result target={@target} cited={"material:#{item.material.id}"}>
              <span class="font-mono text-ink-3">
                {item.material.external_key || "##{item.material.id}"}
              </span>
              {String.slice(item.material.text, 0, 120)}
            </.cite_result>
          </li>
        </ul>
        <p class="mt-1 text-ink-3">Enter cites the first · Esc closes</p>
      </div>
    </div>
    """
  end

  attr :target, :string, required: true
  attr :cited, :string, required: true
  slot :inner_block, required: true

  defp cite_result(assigns) do
    ~H"""
    <button
      type="button"
      phx-click="w:cite"
      phx-value-target={@target}
      phx-value-cited={@cited}
      data-cite-result
      class="w-full py-0.5 text-left hover:bg-paper-2 focus:bg-pencil/15 focus:outline-none"
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  defp claims_label(1), do: "1 claim"
  defp claims_label(n), do: "#{n} claims"

  attr :workspace, :map, required: true
  attr :rest, :integer, required: true

  defp more_material(assigns) do
    ~H"""
    <p :if={@rest > 0} class="mt-1">
      <.link
        patch={Paths.species_path(@workspace.species.scientific_name, {:entry, "material"})}
        class="text-pencil"
      >
        {@rest} more on <Components.sci name={@workspace.species.scientific_name} />
      </.link>
    </p>
    """
  end

  # The parts above a row, as the heading of the material linked to them.
  defp parts_above(%{type: :part, chain: chain}),
    do: chain |> Enum.drop(-1) |> Enum.map_join(", ", & &1.name)

  defp parts_above(%{chain: chain}), do: Enum.map_join(chain, ", ", & &1.name)

  attr :species, :any, required: true

  defp parent(%{species: nil} = assigns) do
    ~H"""
    <span class="text-ink-3">not recorded</span>
    """
  end

  defp parent(assigns) do
    ~H"""
    <.link navigate={Paths.species_path(@species.scientific_name, nil)}>
      <Components.sci name={@species.scientific_name} />
    </.link>
    """
  end

  attr :peek, :map, required: true
  attr :species, :string, required: true

  defp peek(assigns) do
    ~H"""
    <p class="mb-2 border-b border-rule pb-1 text-ink-3">Shown from the palette · Esc goes back</p>
    <Components.descriptions
      :if={@peek.kind == :description}
      descriptions={[peek_description(@peek.item)]}
      species={@peek.item.species}
    />
    <article :if={@peek.kind == :claim} class="mb-1.5 border border-rule bg-white px-2 py-1.5">
      <p class="text-xs text-ink-3"><Components.sci name={@peek.item.species} /></p>
      <Components.claim
        item={
          %{
            claim: @peek.item.claim,
            source: @peek.item.source,
            shown: @peek.item.text,
            as_written: nil
          }
        }
        label={@peek.item.label}
      />
    </article>
    <Components.material_item
      :if={@peek.kind == :material}
      item={%{material: @peek.item.material, role: nil, places: [], duplicates: []}}
    />
    <div :if={@peek.kind == :context}>
      <h2 class="text-base font-semibold">{trait_title(@peek.context.row)}</h2>
      <.claims
        claims={@peek.context.claims}
        row={@peek.context.row}
        species={@species}
      />
      <Components.heading title="Descriptions" />
      <Components.descriptions descriptions={@peek.context.descriptions} />
    </div>
    """
  end

  # A palette hit as a description: its row's URL isn't carried, so its
  # source name isn't linked.
  defp peek_description(item),
    do: %{row: %{url: nil}, source: item.source, field: item.field, text: item.text}

  # A part's path; a character's label (which names its part) after the
  # parts above its own.
  defp trait_title(%{type: :part, chain: chain}), do: Enum.map_join(chain, " › ", & &1.name)

  defp trait_title(%{type: :character, chain: chain, label: label}),
    do: chain |> Enum.drop(-1) |> Enum.map(& &1.name) |> Enum.concat([label]) |> Enum.join(" › ")

  defp unit(character) do
    case Oaks.Vocabulary.unit(character) do
      nil -> ""
      unit -> " · " <> unit
    end
  end

  defp definition(%{definition: nil}), do: ""
  defp definition(%{definition: text}), do: " · " <> text
end
