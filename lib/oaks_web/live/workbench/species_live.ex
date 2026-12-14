defmodule OaksWeb.Workbench.SpeciesLive do
  @moduledoc """
  `/workbench/:species`: one species' workspace: the header with its taxon
  path, the source its public page shows and the external references; the
  navigator (entries, the traits outline with markers, hybrids, material,
  photos); the trait editor, when a character is selected
  (`OaksWeb.Workbench.TraitEditor`); and the context panel, which follows the
  selection in the URL (`?c=`, `?p=`, `?e=`).

  The workspace loads once on mount; a selection is filtered from it in
  memory. A character shows its sources' claims grouped by value (Jeff's
  own sources first, each group's sources named on expand), each with
  "use", "cite", "edit" and "check" (an unchecked claim says so, and so
  does its folded group), then its part's other characters' claims,
  folded, then descriptions (with "extract"). Jeff's material shows below,
  citable whole or by a selected passage: a character's, then its parts',
  then the rest one click away (the material entry), with the Shell's
  filters; `?m=<key>` on the material entry finds one item. Jeff's
  observations of the species (`OaksWeb.Workbench.ObservationEditor`) are
  the observations entry, which adds one by its iNat URL
  (`OaksWeb.Workbench.ObservationAdd`), and a part's or character's view shows those
  that show it or are tagged on it, beside its material.

  The writing view (`?v=write`, `OaksWeb.Workbench.Writing`) is a mode of
  the same page: the sections list in the navigator's place, the open
  section's editor and preview, and the fact sheet and pinboard in the
  context panel's; `w` toggles it, keeping the selection.

  Writing events (`w:`) pass `OaksWeb.Workbench.Writes`, which calls
  `refresh/2` after each write and broadcasts it; another tab on the same
  species refreshes on the broadcast. `derive/1` is the one place the context,
  the editor and the writing view are worked out, for a selection and after a
  write, so a write keeps the open palette peek and the "show more" limit. The
  problems list, not built yet, says "none yet" where it will be.

  A part's or character's view opens with its vocabulary block
  (`OaksWeb.Workbench.VocabularyEditor`): rename, add a character or
  sub-part, delete; on a part's view it is open, and the material folded
  below it. The navigator names a part by its path, so a sub-part never
  reads as a character.
  The vocabulary is every species page's, so after its writes, here or in
  another tab, the workspace loads anew.
  """

  use OaksWeb, :live_view

  alias Oaks.Claims
  alias Oaks.Sources
  alias Oaks.Workbench
  alias Oaks.Workbench.Traits
  alias OaksWeb.Params
  alias OaksWeb.Workbench, as: Paths

  alias OaksWeb.Workbench.{
    Components,
    ObservationAdd,
    ObservationEditor,
    Shell,
    SourceTextEditor,
    SpeciesEditor,
    Style,
    TraitEditor,
    VocabularyEditor,
    Writes,
    Writing
  }

  on_mount OaksWeb.Workbench.Shell
  on_mount OaksWeb.Workbench.Writes
  on_mount OaksWeb.Workbench.Writing
  on_mount OaksWeb.Workbench.ObservationAdd

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       workspace: nil,
       nav_filter: :data,
       editor: nil,
       claim_editor: nil,
       editing_claim: nil,
       picker: nil,
       picker_blurred: nil,
       warning: nil,
       record_options: nil,
       properties: nil,
       character_draft: nil,
       text_available: [],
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
    writing = Paths.writing?(params)

    {:noreply,
     socket
     |> assign(
       selection: selection,
       writing: writing,
       # Kept while the traits show, so `w` reopens the same section.
       section_id: Paths.section_id(params) || if(!writing, do: socket.assigns.section_id),
       escape_path: !writing && selection && Paths.species_path(name, nil),
       peek: nil,
       material_limit: 100,
       picker: nil,
       confirm: nil,
       editing_claim: nil,
       cite_picker: nil,
       character_draft: nil,
       # A write's error is about what was on screen when it failed.
       save_error: %{},
       text_source: Params.int(params["src"])
     )
     |> derive()
     |> Shell.find_material(params["m"])
     |> ObservationAdd.from_params(params["add"])}
  end

  # The context panel and the trait editor for the selection, the open
  # source claim's form, and the writing view: worked out here alone, after
  # a selection and after a write.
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
      warning: delete_warning(socket.assigns.confirm, workspace, context.row),
      properties: if(part_block?(context.row), do: Oaks.Vocabulary.list_properties()),
      record_options: selection == {:entry, "names"} && SpeciesEditor.options(),
      text_available:
        if(selection == {:entry, "text"},
          do: Sources.available_sources_for_species(workspace.species.id),
          else: []
        )
    )
    |> Writing.derive()
  end

  # What still uses what an open delete confirm would delete.
  defp delete_warning({:delete, id}, workspace, _row), do: Traits.delete_warning(workspace, id)

  defp delete_warning(:species_delete, workspace, _row),
    do: SpeciesEditor.delete_warning(workspace)

  defp delete_warning(confirm, _workspace, row), do: VocabularyEditor.delete_warning(confirm, row)

  @doc """
  Reloads what a write changes (`Oaks.Workbench.reload/2`: `:claims`,
  `:sections`, `:record`, `:material` or `:observations`) and works out
  the panel, editor and writing view again,
  keeping the peek and the material limit: `OaksWeb.Workbench.Writes`
  calls it after a write, and the page on another tab's.
  """
  @spec refresh(
          Phoenix.LiveView.Socket.t(),
          :claims | :sections | :record | :vocabulary | :material | :observations
        ) :: Phoenix.LiveView.Socket.t()
  def refresh(socket, changed) when changed in [:material, :observations] do
    socket
    |> assign(:workspace, Workbench.reload(socket.assigns.workspace, changed))
    |> derive()
  end

  def refresh(socket, :claims) do
    socket
    |> assign(:workspace, Workbench.reload(socket.assigns.workspace, :claims))
    |> assign(:value_tags, Claims.list_value_tags())
    |> derive()
  end

  # The record: a rename moves the page to the new name's path, and a
  # delete, here or in another tab, leaves for the index.
  def refresh(socket, :record) do
    old = socket.assigns.workspace

    case Workbench.reload(old, :record) do
      nil ->
        socket
        |> put_flash(:info, "#{old.species.scientific_name} was deleted.")
        |> push_navigate(to: ~p"/workbench")

      %{species: %{scientific_name: name} = species} = workspace ->
        socket =
          socket
          |> assign(
            workspace: workspace,
            page_title: "#{name} · Workbench",
            opened: name,
            references: Paths.references(species, workspace.sources)
          )
          |> derive()

        if name == old.species.scientific_name,
          do: socket,
          else: push_patch(socket, to: Paths.species_path(name, socket.assigns.selection))
    end
  end

  # A part or character changed: the workspace loads anew. A selection that
  # is gone (deleted, here or in another tab) moves to the nearest part
  # above it that is still there, or to the species.
  def refresh(socket, :vocabulary) do
    old_row = socket.assigns.context.row

    case Workbench.reload(socket.assigns.workspace, :vocabulary) do
      nil ->
        refresh(socket, :record)

      workspace ->
        socket =
          socket
          |> assign(
            workspace: workspace,
            material_keys: Components.material_keys(workspace.material)
          )
          |> derive()

        if old_row && !socket.assigns.context.row,
          do:
            push_patch(socket,
              to: Paths.species_path(socket.assigns.opened, nearest(workspace, old_row))
            ),
          else: socket
    end
  end

  def refresh(socket, :sections) do
    socket
    |> assign(:workspace, Workbench.reload(socket.assigns.workspace, :sections))
    |> derive()
  end

  defp nearest(workspace, row) do
    row.chain
    |> Enum.reverse()
    |> Enum.find_value(fn part ->
      if Enum.any?(workspace.outline, &(&1.type == :part and &1.key == part.key)),
        do: {:part, part.key}
    end)
  end

  # Whether a selected outline row shows its part's block: a part's, and a
  # character's that stands for its part.
  defp part_block?(%{type: :part}), do: true
  defp part_block?(%{merged: merged}), do: merged
  defp part_block?(_row), do: false

  @impl true
  def handle_info({Writes, changed}, socket), do: {:noreply, refresh(socket, changed)}

  defp load(socket, name) do
    case Workbench.species_workspace(name) do
      nil ->
        raise OaksWeb.NotFoundError, kind: :species, query: name

      workspace ->
        if connected?(socket) do
          Phoenix.PubSub.subscribe(Oaks.PubSub, Writes.topic(workspace.subject))
          Phoenix.PubSub.subscribe(Oaks.PubSub, Writes.topic(:vocabulary))
        end

        assign(socket,
          workspace: workspace,
          page_title: "#{name} · Workbench",
          opened: name,
          pins_key: "workbench:pins:species:#{workspace.species.id}",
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

  # Deleting the species, or a source's data on it (by its source).
  def handle_event("wb:confirm", %{"what" => "species_delete"}, socket),
    do: {:noreply, socket |> assign(:confirm, :species_delete) |> derive()}

  # Deleting the selected part or character.
  def handle_event("wb:confirm", %{"what" => what}, socket)
      when what in ~w(part_delete character_delete),
      do: {:noreply, socket |> assign(:confirm, String.to_existing_atom(what)) |> derive()}

  # Switching the species to Oak Compendium, or back to a source.
  def handle_event("wb:confirm", %{"what" => "switch", "to" => to}, socket),
    do:
      {:noreply,
       assign(socket, :confirm, SourceTextEditor.switch_confirm(socket.assigns.workspace, to))}

  def handle_event("wb:confirm", %{"what" => "text_delete", "source" => source}, socket) do
    case Params.int(source) do
      nil -> {:noreply, socket}
      id -> {:noreply, assign(socket, :confirm, {:text_delete, id})}
    end
  end

  # The new character form: the label gives the key until it is edited.
  def handle_event("wb:character_draft", %{"new_character" => params}, socket) do
    case socket.assigns.context.row do
      %{chain: chain} = row when is_map(params) ->
        if part_block?(row) do
          draft = VocabularyEditor.draft(socket.assigns.character_draft, List.last(chain), params)
          {:noreply, assign(socket, :character_draft, draft)}
        else
          {:noreply, socket}
        end

      _ ->
        {:noreply, socket}
    end
  end

  # A source's claim's edit form: open one, or close it.
  def handle_event("wb:edit_claim", params, socket) do
    id = Params.int(params["claim"])
    id = if id == socket.assigns.editing_claim, do: nil, else: id

    {:noreply, socket |> assign(editing_claim: id, confirm: nil) |> derive()}
  end

  # The term and tag pickers' own events (`TraitEditor.handle_picker/3`).
  def handle_event("wb:pick_" <> _ = event, params, socket),
    do: {:noreply, TraitEditor.handle_picker(event, params, socket)}

  # The `w` key: the writing view, or back to the traits, keeping the
  # selection and the open section.
  def handle_event("wb:write", _params, socket) do
    %{workspace: workspace, selection: selection, writing: writing} = socket.assigns
    name = workspace.species.scientific_name

    path =
      if writing,
        do: Paths.species_path(name, selection),
        else: Paths.species_path(name, selection, write: true, section: socket.assigns.section_id)

    {:noreply, push_patch(socket, to: path)}
  end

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
    section_path =
      &Writing.section_path(%{workspace: assigns.workspace, selection: assigns.selection}, &1)

    assigns = assign(assigns, :section_path, section_path)

    ~H"""
    <div class="flex flex-1 flex-col">
      <.species_header
        workspace={@workspace}
        references={@references}
        writing={@writing}
        confirm={@confirm}
        save_error={@save_error}
      />
      <div
        :if={!@writing}
        class={[
          "grid flex-1 md:grid-cols-[17rem_minmax(0,1fr)]",
          @editor && "lg:grid-cols-[17rem_minmax(0,1fr)_minmax(0,1fr)]"
        ]}
      >
        <.navigator workspace={@workspace} selection={@selection} filter={@nav_filter} />
        <TraitEditor.editor
          :if={@editor}
          editor={@editor}
          save_error={@save_error}
          picker={@picker}
          confirm={@confirm}
          warning={@warning}
        />
        <section
          id="context-panel"
          class={["order-first min-w-0 px-4 py-3 md:order-none", Style.stock()]}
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
            observation_open={@observation_open}
            obs_add={@obs_add}
            writing={
              %{
                editor: @editor,
                claim_editor: @claim_editor,
                save_error: @save_error,
                picker: @picker,
                confirm: @confirm,
                warning: @warning,
                record_options: @record_options,
                text_available: @text_available,
                text_source: @text_source,
                properties: @properties,
                character_draft: @character_draft
              }
            }
          />
        </section>
      </div>
      <div
        :if={@writing}
        id="writing-view"
        class="grid flex-1 md:grid-cols-[17rem_minmax(0,1fr)] xl:grid-cols-[17rem_minmax(0,1fr)_32rem]"
      >
        <nav
          id="sections-nav"
          class={[
            "border-r py-2 md:sticky md:top-0 md:row-span-2 md:max-h-screen md:overflow-y-auto xl:row-span-1",
            Style.kraft(),
            Style.seam()
          ]}
          aria-label="Sections"
        >
          <Writing.sections_list
            sections={@sections}
            addable={@section_addable}
            open={@section_editor && @section_editor.section.id}
            path={@section_path}
          />
          <Components.heading title="Back to" class="pr-3 pl-3.75" />
          <.link
            patch={Paths.species_path(@workspace.species.scientific_name, @selection)}
            class={Style.row("flex justify-between px-3 py-px")}
          >
            <span>the traits</span>
            <OaksWeb.Workbench.Layouts.kbd>w</OaksWeb.Workbench.Layouts.kbd>
          </.link>
        </nav>
        <div class="min-w-0 bg-paper px-4 py-3">
          <Writing.section_editor
            :if={@section_editor}
            editor={@section_editor}
            save_error={@save_error}
            confirm={@confirm}
            generation={@section_generation}
          />
          <p :if={!@section_editor} class="text-ink-3">
            No sections yet: add one of a kind under Sections, or add a material item's text to one ("add to section").
          </p>
        </div>
        <aside
          class={[
            "min-w-0 border-l px-4 py-3 md:col-start-2 xl:sticky xl:top-0 xl:col-start-auto xl:max-h-screen xl:overflow-y-auto",
            Style.stock(),
            Style.seam()
          ]}
          aria-label="Traits and pins"
        >
          <Writing.fact_sheet
            sheet={@sheet}
            open={@sheet_open}
            folded={@sheet_folded}
            section_kind={@section_editor && @section_editor.section.kind}
            into={@section_editor && @section_editor.section.id}
            filter={@sheet_filter}
            which={@sheet_which}
            pinned={MapSet.new(@pins, & &1.ref)}
            workspace={@workspace}
          />
          <Writing.pinboard pins={@pins} />
        </aside>
      </div>
      <Components.cite_picker :if={@cite_picker} picker={@cite_picker} target={@cite_picker.target} />
    </div>
    """
  end

  attr :workspace, :map, required: true
  attr :references, :list, required: true
  attr :writing, :boolean, default: false
  attr :confirm, :any, default: nil
  attr :save_error, :map, required: true

  defp species_header(assigns) do
    assigns =
      assign(assigns,
        main: Enum.filter(assigns.references, &(&1.group == :main)),
        regional: Enum.filter(assigns.references, &(&1.group == :regional)),
        path: header_path(assigns.workspace.placement)
      )

    ~H"""
    <header class={["border-b border-ink px-4 pt-2 pb-2.5", Style.cover()]}>
      <p class={["text-[12px]", Style.cover_quiet()]}>
        <.link navigate={Paths.taxon_path([])} class={Style.cover_link()}>Quercus</.link>
        <span :for={step <- @path}>
          › <.link navigate={step.path} class={Style.cover_link()}>{step.label}</.link>
        </span>
        <span :if={@writing}>› <b class="text-paper">writing</b></span>
      </p>
      <h1 class={[Style.label(), "my-1.5 text-lg"]}>
        <i class="font-serif text-xl font-semibold">Quercus {@workspace.species.scientific_name}</i>
        <span :if={@workspace.species.author} class="text-ink-2">{@workspace.species.author}</span>
        <span :if={@workspace.common_name}>· {@workspace.common_name}</span>
      </h1>
      <SourceTextEditor.on_site workspace={@workspace} confirm={@confirm} save_error={@save_error} />
      <p class="mt-1 flex flex-wrap gap-x-3 gap-y-0.5 text-[12.5px]" id="references">
        <a
          :for={ref <- @main}
          href={ref.url}
          target="_blank"
          rel="noopener noreferrer"
          class={Style.cover_link()}
        >
          {ref.name}
        </a>
        <span :if={@regional != []} class={Style.cover_quiet()}>
          · Regional:
          <a
            :for={ref <- @regional}
            href={ref.url}
            target="_blank"
            rel="noopener noreferrer"
            class={["ml-2", Style.cover_link()]}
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
      class={[
        "border-r py-2 md:sticky md:top-0 md:max-h-screen md:overflow-y-auto",
        Style.kraft(),
        Style.seam()
      ]}
      aria-label="Navigator"
    >
      <Components.heading title="Entry" class="pr-3 pl-3.75" />
      <.nav_row name={@name} selection={@selection} to={{:entry, "names"}}>
        Names &amp; status
      </.nav_row>
      <.nav_row
        name={@name}
        selection={@selection}
        to={{:entry, "text"}}
        count={length(@workspace.sources)}
      >
        Source text
      </.nav_row>
      <.nav_row name={@name} selection={@selection} to={{:entry, "range"}} marker={@range}>
        Range
      </.nav_row>
      <.nav_row name={@name} selection={@selection} to={{:entry, "notes"}} marker={@notes}>
        Notes
      </.nav_row>
      <.nav_row
        name={@name}
        selection={@selection}
        to={:sections}
        path={Paths.species_path(@name, @selection, write: true)}
        count={length(@workspace.sections)}
      >
        Sections
        <OaksWeb.Workbench.Layouts.kbd>w</OaksWeb.Workbench.Layouts.kbd>
      </.nav_row>

      <h4 class={[Style.heading(), "mt-3 mb-0.5 flex items-center justify-between pr-3 pl-3.75"]}>
        <span>Traits</span>
        <span class="text-[12px] font-normal text-ink-2">
          <Components.switch
            event="nav_filter"
            name="show"
            choices={[data: "has data", all: "all", empty: "empty"]}
            on={@filter}
            separator=" · "
          />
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
        {if row.type == :part, do: Workbench.row_title(row), else: row.label}
        <span :if={advanced?(row)} class="text-ink-3" title="An advanced property">(advanced)</span>
      </.nav_row>
      <p :if={@rows == []} class="px-3 text-ink-3">
        Nothing here has data yet: show <button
          type="button"
          phx-click="nav_filter"
          phx-value-show="all"
          class={Style.action()}
        >all</button>.
      </p>

      <Components.heading title="Also" class="pr-3 pl-3.75" />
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
      <.nav_row
        name={@name}
        selection={@selection}
        to={{:entry, "observations"}}
        count={length(@workspace.observations)}
      >
        Observations
      </.nav_row>
      <.link
        href={~p"/species/#{@name}"}
        target="_blank"
        class={Style.row("flex justify-between gap-2 py-px pr-3 pl-3")}
      >
        <span>Photos ↗</span><span class="text-ink-2">{@workspace.photo_count}</span>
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
    do: if(Enum.any?(descriptions, &(place in &1.places)), do: :description, else: :none)

  attr :name, :string, required: true
  attr :selection, :any, required: true
  attr :to, :any, required: true
  attr :marker, :atom, default: nil
  attr :count, :any, default: nil
  attr :depth, :integer, default: 0
  attr :part, :boolean, default: false
  attr :path, :string, default: nil, doc: "where it goes, when not to its selection"
  slot :inner_block, required: true

  defp nav_row(assigns) do
    ~H"""
    <.link
      patch={@path || Paths.species_path(@name, @to)}
      data-nav-row
      aria-current={if @selection == @to, do: "true"}
      class={
        Style.row([
          "flex justify-between gap-2 py-px pr-3",
          Components.indent(@depth),
          @part && "mt-1 font-bold"
        ])
      }
    >
      <span>{render_slot(@inner_block)}</span>
      <Components.marker :if={@marker} marker={@marker} />
      <span :if={@count} class="text-ink-2 tabular-nums">{@count}</span>
    </.link>
    """
  end

  # -- The context panel --

  attr :when, :boolean, required: true
  attr :id, :string, required: true
  attr :count, :integer, required: true
  slot :inner_block, required: true

  # A part's material, folded: its view is for the part's characters and
  # sub-parts, and nothing is done to material there.
  defp folded(%{when: true} = assigns) do
    ~H"""
    <details id={@id} class="mt-4" phx-mounted={JS.ignore_attributes(["open"])}>
      <summary class={Style.disclosure(Style.heading())}>
        Material <span class="font-normal text-ink-2">· {@count}</span>
      </summary>
      {render_slot(@inner_block)}
    </details>
    """
  end

  defp folded(assigns), do: ~H"{render_slot(@inner_block)}"

  attr :context, :map, required: true
  attr :workspace, :map, required: true
  attr :material_filter, :map, required: true
  attr :material_limit, :integer, required: true
  attr :material_keys, :any, required: true
  attr :observation_open, :any, default: nil
  attr :obs_add, :map, default: nil
  attr :writing, :map, default: %{editor: nil}

  defp panel(%{context: %{selection: {type, _key}, row: row}} = assigns)
       when type in [:part, :character] do
    assigns =
      assign(assigns,
        row: row,
        title: Workbench.row_title(row),
        cite: assigns.writing.editor != nil
      )

    ~H"""
    <h2 class={Style.title()}>{@title}</h2>
    <p :if={@row.type == :character} class="mb-2 text-ink-3">
      {@row.item.property.kind}{unit(@row.item)}{definition(@row.item.property)}
    </p>
    <p :if={@row.type == :part} class="mb-2 text-ink-3">
      part: it holds characters and sub-parts, not values; open a character to record one
    </p>
    <VocabularyEditor.character_block
      :if={@row.type == :character}
      character={@row.item}
      save_error={@writing.save_error}
      confirm={@writing.confirm}
      warning={@writing.warning}
    />
    <VocabularyEditor.part_block
      :if={@writing.properties}
      open={@row.type == :part}
      part={List.last(@row.chain)}
      draft={@writing.character_draft}
      properties={@writing.properties}
      save_error={@writing.save_error}
      confirm={@writing.confirm}
      warning={@writing.warning}
    />
    <.claims
      claims={@context.claims}
      row={@row}
      species={@workspace.species.scientific_name}
      writing={@writing}
    />
    <Components.heading title="Descriptions">
      <:note>{length(@context.descriptions)}</:note>
    </Components.heading>
    <Components.descriptions
      descriptions={@context.descriptions}
      extract={@cite}
      edit={@workspace.species.scientific_name}
    />
    <.folded
      when={@row.type == :part}
      id="part-material"
      count={length(@context.material.here) + length(@context.material.above)}
    >
      <Components.heading title="Material">
        <:note>{length(@context.material.here)}</:note>
      </Components.heading>
      <Components.material_filters filter={@material_filter} />
      <Components.material_list
        id="material-here"
        items={@context.material.here}
        filter={@material_filter}
        set_aside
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
          set_aside
          limit={@material_limit}
          home={{:species, @workspace.species.scientific_name}}
          keys={@material_keys}
          cite={@cite}
        />
      <% end %>
    </.folded>
    <.more_material workspace={@workspace} rest={@context.material.rest} />
    <Components.heading title="Observations">
      <:note>{length(@context.observations)}</:note>
    </Components.heading>
    <.observations
      items={@context.observations}
      workspace={@workspace}
      open={@observation_open}
      writing={@writing}
      material_keys={@material_keys}
      cite={@cite}
      empty={"None show this #{@row.type} or are tagged on it."}
    />
    """
  end

  defp panel(%{context: %{selection: {:entry, "names"}}} = assigns) do
    ~H"""
    <SpeciesEditor.record
      workspace={@workspace}
      options={@writing.record_options}
      save_error={@writing.save_error}
      confirm={@writing.confirm}
      warning={@writing.warning}
    />
    """
  end

  defp panel(%{context: %{selection: {:entry, "text"}}} = assigns) do
    ~H"""
    <SourceTextEditor.panel
      workspace={@workspace}
      available={@writing.text_available}
      focus={@writing.text_source}
      save_error={@writing.save_error}
      confirm={@writing.confirm}
    />
    """
  end

  defp panel(%{context: %{selection: {:entry, entry}}} = assigns) when entry in ~w(range notes) do
    assigns = assign(assigns, title: if(entry == "range", do: "Range", else: "Notes"))

    ~H"""
    <h2 class={[Style.title(), "mb-2"]}>{@title}</h2>
    <Components.descriptions
      descriptions={@context.descriptions}
      edit={@workspace.species.scientific_name}
    />
    <Components.heading title="Material" />
    <p class="text-ink-3">Jeff's material isn't sorted by range or notes.</p>
    <.more_material workspace={@workspace} rest={@context.material.rest} />
    """
  end

  defp panel(%{context: %{selection: {:entry, "hybrids"}}} = assigns) do
    ~H"""
    <h2 class={[Style.title(), "mb-2"]}>Hybrids</h2>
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
    <h2 class={[Style.title(), "mb-2"]}>
      Material <span class="font-normal text-ink-3">{length(@context.material.here)}</span>
    </h2>
    <Components.material_filters filter={@material_filter} />
    <Components.material_list
      id="material-all"
      items={@context.material.here}
      filter={@material_filter}
      set_aside
      limit={@material_limit}
      home={{:species, @workspace.species.scientific_name}}
      keys={@material_keys}
      empty="No material is linked to this species."
    />
    """
  end

  defp panel(%{context: %{selection: {:entry, "observations"}}} = assigns) do
    ~H"""
    <h2 class={[Style.title(), "mb-2"]}>
      Observations <span class="font-normal text-ink-3">{length(@context.observations)}</span>
    </h2>
    <ObservationAdd.add_field
      obs_add={@obs_add}
      save_error={@writing.save_error}
      picker={@writing.picker}
    />
    <.observations
      items={@context.observations}
      workspace={@workspace}
      open={@observation_open}
      writing={@writing}
      material_keys={@material_keys}
      empty="No observation is placed at this species."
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
        <.link
          patch={Paths.text_path(@workspace.species.scientific_name, row.source_id)}
          class="text-ink-2"
        >
          {Components.source_label(row.source)}:
        </.link>
        <%= for d <- Enum.filter(@workspace.descriptions, &(&1.row.id == row.id)) do %>
          <.link
            patch={
              Paths.species_path(
                @workspace.species.scientific_name,
                Workbench.home(d.places, @workspace.outline)
              )
            }
            class="mr-2"
          >
            {Oaks.Workbench.Fields.label(d.field)}
          </.link>
        <% end %>
      </li>
    </ul>
    <.unchecked workspace={@workspace} />
    """
  end

  attr :workspace, :map, required: true

  # The species' unchecked claims, by source: what V checks, a source at a
  # time. A source can have claims and no description (the spreadsheet's
  # works), so the sources come from the claims.
  defp unchecked(assigns) do
    %{claims: claims, unchecked: unchecked} = assigns.workspace

    sources =
      claims
      |> Enum.map(& &1.source)
      |> Enum.uniq_by(& &1.id)
      |> Enum.filter(&Map.has_key?(unchecked, &1.id))
      |> Enum.sort_by(&String.downcase(&1.name))

    assigns = assign(assigns, :sources, sources)

    ~H"""
    <%= if @sources != [] do %>
      <Components.heading title="Unchecked claims">
        <:note>{@workspace.unchecked |> Map.values() |> Enum.sum()}</:note>
      </Components.heading>
      <ul>
        <li :for={source <- @sources} class="py-0.5" data-unchecked-source={source.id}>
          {Components.source_label(source)}: {@workspace.unchecked[source.id]}
        </li>
      </ul>
    <% end %>
    """
  end

  attr :claims, :map, required: true
  attr :row, :map, required: true
  attr :species, :string, required: true
  attr :writing, :map, default: %{editor: nil}

  # A character's claims: Oak Compendium's (in the trait editor when it is
  # open), the other sources' grouped by value, each with use, cite, edit
  # and check, then its part's other characters' claims, folded. A part's:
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
      <Components.claim_groups
        id={"oc-claims-#{@row.key}"}
        groups={@own.oak_compendium}
        empty="None yet."
      />
    <% end %>
    <Components.sources_heading entries={@claims.here} />
    <.check_error writing={@writing} />
    <Components.claim_groups
      id={"source-claims-#{@row.key}"}
      groups={@own.sources}
      empty="No source's claims."
    >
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
    <details
      :if={@claims.others != []}
      id="part-claims"
      class="mt-1.5"
      phx-mounted={JS.ignore_attributes(["open"])}
    >
      <summary class={Style.disclosure("text-ink-2")}>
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
    <Components.sources_heading entries={@claims.here} />
    <.check_error writing={@writing} />
    <Components.none_yet :if={Components.claim_count(@claims.here, :sources) == 0}>
      No source's claims.
    </Components.none_yet>
    <Components.character_claims entries={@claims.here} which={:sources} species={@species} />
    """
  end

  attr :item, :map, required: true
  attr :writing, :map, required: true

  # Under a source's claim, while an editor is open: use (when it has
  # parsed values), cite, edit and check or uncheck, and its edit form when
  # open.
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
        class={Style.action()}
      >
        use
      </button>
      <TraitEditor.cite_button cited={"claim:#{@item.claim.id}"} />
      <button
        type="button"
        phx-click="wb:edit_claim"
        phx-value-claim={@item.claim.id}
        class={["ml-1", Style.action()]}
      >
        {if @editing, do: "close", else: "edit"}
      </button>
      <button
        type="button"
        phx-click="w:check"
        phx-value-claim={@item.claim.id}
        class={["ml-1", Style.action()]}
        title="v; V checks all of this source's claims on the species"
      >
        {if @item.claim.checked_at, do: "uncheck", else: "check"}
      </button>
    </p>
    <TraitEditor.claim_form
      :if={@editing}
      claim_editor={@writing.claim_editor}
      save_error={@writing.save_error}
      picker={@writing.picker}
      confirm={@writing.confirm}
      warning={@writing.warning}
    />
    """
  end

  attr :writing, :map, required: true

  # Why a check (the `v` or `V` key, or the button) saved nothing.
  defp check_error(assigns) do
    ~H"""
    <p
      :if={@writing[:save_error][:check]}
      class="text-xs text-ink"
      data-field-error="check"
    >
      not saved: {@writing[:save_error][:check]}
    </p>
    """
  end

  # The sources whose claims are entered here: every one but Oak
  # Compendium, whose claims are conclusions.
  defp writable_sources,
    do: Enum.reject(Sources.list_sources(), &(&1.kind == "oak_compendium"))

  defp claims_label(1), do: "1 claim"
  defp claims_label(n), do: "#{n} claims"

  attr :items, :list, required: true
  attr :workspace, :map, required: true
  attr :open, :any, required: true
  attr :writing, :map, required: true
  attr :material_keys, :any, required: true
  attr :cite, :boolean, default: false
  attr :empty, :string, required: true

  # Observations of this species, in the context panel.
  defp observations(assigns) do
    ~H"""
    <ObservationEditor.observation_list
      id="observations"
      items={@items}
      open={@open}
      outline={@workspace.outline}
      picker={@writing[:picker]}
      save_error={@writing[:save_error] || %{}}
      home={{:species, @workspace.species.scientific_name}}
      keys={@material_keys}
      cite={@cite}
      empty={@empty}
    />
    """
  end

  attr :workspace, :map, required: true
  attr :rest, :integer, required: true

  defp more_material(assigns) do
    ~H"""
    <p :if={@rest > 0} class="mt-1">
      <.link patch={Paths.species_path(@workspace.species.scientific_name, {:entry, "material"})}>
        {@rest} more on <Components.sci name={@workspace.species.scientific_name} />
      </.link>
    </p>
    """
  end

  # The parts above a row, as the heading of the material linked to them.
  defp parts_above(%{type: :part, chain: chain}),
    do: chain |> Enum.drop(-1) |> Enum.map_join(", ", & &1.name)

  defp parts_above(%{chain: chain}), do: Enum.map_join(chain, ", ", & &1.name)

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
    <article :if={@peek.kind == :claim} class={Style.slip("mb-1.5")}>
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
      item={
        %{
          material: @peek.item.material,
          role: nil,
          places: [],
          duplicates: [],
          observation_aside: false
        }
      }
    />
    <div :if={@peek.kind == :context}>
      <h2 class={Style.title()}>{Workbench.row_title(@peek.context.row)}</h2>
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

  defp unit(character) do
    case Oaks.Vocabulary.unit(character) do
      nil -> ""
      unit -> " · " <> unit
    end
  end

  defp definition(%{definition: nil}), do: ""
  defp definition(%{definition: text}), do: " · " <> text
end
