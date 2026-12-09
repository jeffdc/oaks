defmodule OaksWeb.Workbench.Writing do
  @moduledoc """
  The writing view (wireframe frame F; docs/facts-expansion/
  workbench-v1-step2.md, section 4): a mode of a species' workspace
  (`?v=write`) and the main column of a taxon's, for Oak Compendium's
  sections. Its components, the handlers of the sections' writing events,
  which `OaksWeb.Workbench.Writes` calls after its scope check, and, as an
  `on_mount` hook, the view's own events (`wb:`), which write nothing:

    * the cite picker (`"wb:cite_picker"`, `"wb:cite_query"`), into the
      open section or the trait editor's conclusion, whichever is open;
    * the fact sheet's rows opened in place (`"wb:sheet_toggle"`), its
      filter (`"wb:sheet_filter"`) and mine or all sources
      (`"wb:sheet_which"`);
    * the pinboard: the `WorkbenchKeys` hook keeps the pins in the
      browser's `localStorage` and sends them as `"wb:pins"`; they are
      resolved only against the loaded workspace
      (`Oaks.Workbench.Writing.resolve_pins/2`);
    * a section's delete confirm (`"wb:confirm"` with `delete_section`),
      and loading a section's saved text again after a save from another
      tab was refused (`"wb:section_reload"`).

  A section's text saves on change, debounced like the trait editor's
  fields, under an optimistic lock (`Oaks.Sections.update_text/4`). The
  version a save sends is the one this tab loaded or last saved
  (`:section_locks`), never the one a broadcast from another tab brought,
  so a second tab's save is refused rather than silently overwritten; the
  editor then keeps the typed text and offers to load the saved one.
  """

  use OaksWeb, :html

  import Phoenix.LiveView

  alias Oaks.Citations
  alias Oaks.Sections
  alias Oaks.Workbench
  alias Oaks.Workbench.Editing
  alias Oaks.Workbench.Writing, as: View
  alias OaksWeb.Params
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Components, TraitEditor, Writes}

  # -- The view's state --

  def on_mount(:default, _params, _session, socket) do
    {:cont,
     socket
     |> Phoenix.Component.assign(
       writing: false,
       section_id: nil,
       sections: [],
       section_editor: nil,
       section_locks: %{},
       section_generation: 0,
       section_tags: [],
       sheet: nil,
       sheet_open: MapSet.new(),
       sheet_filter: "",
       sheet_which: :all,
       pin_refs: [],
       pins: [],
       cite_picker: nil,
       confirm: nil
     )
     |> attach_hook(:workbench_writing, :handle_event, &handle_event/3)}
  end

  @doc """
  Works out the writing view from the loaded workspace (the page's
  `:workspace`, `:writing` and `:section_id`): the sections list, the open
  section's editor (the first section when none is asked for), a species'
  fact sheet and the pins. Pages call it after a selection and after a
  write.
  """
  @spec derive(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def derive(%{assigns: %{writing: false}} = socket),
    do: Phoenix.Component.assign(socket, section_editor: nil, sheet: nil, pins: [])

  def derive(socket) do
    %{workspace: workspace} = socket.assigns
    open = socket.assigns.section_id || first_section_id(workspace)
    editor = View.section_editor(workspace, open)

    socket
    |> Phoenix.Component.assign(
      sections: View.sections(workspace),
      section_editor: editor,
      sheet: Map.has_key?(workspace, :claims) && View.fact_sheet(workspace),
      pins: View.resolve_pins(workspace, socket.assigns.pin_refs)
    )
    |> remember_lock(editor)
  end

  defp first_section_id(%{sections: [section | _]}), do: section.id
  defp first_section_id(_workspace), do: nil

  # The version this tab saves against: the one it first loaded, until its
  # own save or a reload.
  defp remember_lock(socket, nil), do: socket

  defp remember_lock(socket, %{section: section}) do
    Phoenix.Component.update(
      socket,
      :section_locks,
      &Map.put_new(&1, section.id, section.lock_version)
    )
  end

  @doc "Oak Compendium's section tags, for the tag input's suggestions."
  @spec section_tags() :: [String.t()]
  def section_tags, do: Sections.list_tags()

  @doc """
  Where the cite picker and the `c` key cite into: the open section in the
  writing view, else the trait editor's conclusion, else nowhere.
  """
  @spec cite_target(Phoenix.LiveView.Socket.t()) :: String.t() | nil
  def cite_target(socket) do
    case socket.assigns do
      %{writing: true, section_editor: %{target: target}} -> target
      %{writing: false, editor: %{target: target}} -> target
      _ -> nil
    end
  end

  defp handle_event("wb:cite_picker", _params, socket) do
    case cite_target(socket) do
      nil ->
        {:halt, socket}

      target ->
        {:halt, Phoenix.Component.assign(socket, :cite_picker, picker(socket, target, ""))}
    end
  end

  defp handle_event("wb:cite_query", %{"q" => query}, socket) do
    case {socket.assigns.cite_picker, cite_target(socket)} do
      {%{}, target} when is_binary(target) ->
        {:halt, Phoenix.Component.assign(socket, :cite_picker, picker(socket, target, query))}

      _ ->
        {:halt, Phoenix.Component.assign(socket, :cite_picker, nil)}
    end
  end

  defp handle_event("wb:sheet_toggle", %{"key" => key}, socket) do
    {:halt,
     Phoenix.Component.update(socket, :sheet_open, fn open ->
       if MapSet.member?(open, key), do: MapSet.delete(open, key), else: MapSet.put(open, key)
     end)}
  end

  defp handle_event("wb:sheet_filter", %{"filter" => filter}, socket),
    do: {:halt, Phoenix.Component.assign(socket, :sheet_filter, filter)}

  defp handle_event("wb:sheet_which", %{"which" => which}, socket) when which in ~w(mine all),
    do: {:halt, Phoenix.Component.assign(socket, :sheet_which, String.to_existing_atom(which))}

  defp handle_event("wb:sheet_which", _params, socket), do: {:halt, socket}

  defp handle_event("wb:pins", %{"refs" => refs}, socket) when is_list(refs) do
    socket = Phoenix.Component.assign(socket, :pin_refs, Enum.filter(refs, &is_binary/1))
    {:halt, Phoenix.Component.assign(socket, :pins, resolved_pins(socket))}
  end

  defp handle_event("wb:confirm", %{"what" => "delete_section", "section" => id}, socket),
    do: {:halt, Phoenix.Component.assign(socket, :confirm, {:delete_section, Params.int(id)})}

  defp handle_event("wb:section_reload", %{"section" => id}, socket) do
    case section_here(socket, id) do
      {:ok, section} ->
        {:halt,
         socket
         |> Phoenix.Component.update(
           :section_locks,
           &Map.put(&1, section.id, section.lock_version)
         )
         |> Phoenix.Component.update(:section_generation, &(&1 + 1))
         |> Phoenix.Component.assign(:save_error, %{})}

      _ ->
        {:halt, socket}
    end
  end

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  defp picker(socket, target, query) do
    workspace = socket.assigns.workspace
    into = if String.starts_with?(target, "section:"), do: :section, else: :conclusion

    %{
      query: query,
      target: target,
      result: Workbench.cite_lookup(workspace, query, into),
      titles:
        Map.new(Map.get(workspace, :outline, []), &{{&1.type, &1.key}, Workbench.row_title(&1)})
    }
  end

  defp resolved_pins(%{assigns: %{writing: true}} = socket),
    do: View.resolve_pins(socket.assigns.workspace, socket.assigns.pin_refs)

  defp resolved_pins(_socket), do: []

  # -- Writing --

  @doc """
  Handles one of the sections' writing events, or a citation into or out
  of a section, for the species or taxon page in `socket`, whose scope the
  gate has checked. Every event names its section (or tag, citation or
  material), checked to be this page's.
  """
  @spec handle_write(String.t(), map(), Phoenix.LiveView.Socket.t()) :: TraitEditor.result()
  def handle_write("w:section_add", _params, socket) do
    case Sections.create_section(scope(socket), subject(socket)) do
      {:ok, section} -> {:ok, open(socket, section.id)}
      error -> Writes.errors(error)
    end
  end

  def handle_write("w:section_text", %{"section" => id, "text" => text}, socket) do
    with {:ok, section} <- section_here(socket, id) do
      lock = Map.get(socket.assigns.section_locks, section.id, section.lock_version)

      case Sections.update_text(scope(socket), section.id, text, lock) do
        {:ok, saved} ->
          {:ok,
           Phoenix.Component.update(
             socket,
             :section_locks,
             &Map.put(&1, saved.id, saved.lock_version)
           )}

        {:error, :stale} ->
          {:error, :stale,
           "saved from another tab since this one loaded it: your text is kept in the field"}

        error ->
          Writes.errors(error)
      end
    end
  end

  def handle_write("w:section_tag_add", %{"section" => id, "value" => tag}, socket) do
    with {:ok, section} <- section_here(socket, id),
         do: done(socket, Sections.add_tag(scope(socket), section.id, tag))
  end

  def handle_write("w:section_tag_remove", %{"tag" => id}, socket) do
    socket.assigns.workspace.sections
    |> Enum.flat_map(& &1.tags)
    |> Enum.find(&(to_string(&1.id) == to_string(id)))
    |> case do
      nil -> {:error, :tag, "isn't a tag of a section here"}
      tag -> done(socket, Sections.remove_tag(scope(socket), tag.id))
    end
  end

  def handle_write("w:section_agent", %{"section" => id, "agent_text" => flag}, socket) do
    with {:ok, section} <- section_here(socket, id),
         do: done(socket, Sections.set_agent_text(scope(socket), section.id, flag == "true"))
  end

  def handle_write("w:section_move", %{"section" => id, "direction" => direction}, socket)
      when direction in ~w(up down) do
    with {:ok, section} <- section_here(socket, id),
         do:
           done(
             socket,
             Sections.move(scope(socket), section.id, String.to_existing_atom(direction))
           )
  end

  def handle_write("w:section_delete", %{"section" => id}, socket) do
    with {:ok, section} <- section_here(socket, id),
         {:ok, _deleted} <-
           socket |> scope() |> Sections.delete_section(section.id) |> Writes.errors() do
      {:ok, socket |> Phoenix.Component.assign(:confirm, nil) |> open(nil)}
    end
  end

  def handle_write("w:section_from_material", %{"material" => id}, socket) do
    with {:ok, {:material, material_id}} <- Writes.cited(socket, %{"cited" => "material:#{id}"}),
         {:ok, section} <-
           socket
           |> scope()
           |> Editing.section_from_material(subject(socket), material_id)
           |> Writes.errors() do
      {:ok, open(socket, section.id)}
    end
  end

  def handle_write("w:cite", %{"target" => "section:" <> id} = params, socket) do
    with {:ok, section} <- section_here(socket, id),
         {:ok, cited} <- Writes.cited(socket, params) do
      socket = Phoenix.Component.assign(socket, :cite_picker, nil)
      done(socket, Editing.cite(scope(socket), {:section, section.id}, cited))
    end
  end

  def handle_write("w:uncite", %{"target" => "section:" <> id, "citation" => citation}, socket) do
    with {:ok, section} <- section_here(socket, id) do
      socket.assigns.workspace.section_citations
      |> Map.get(section.id, [])
      |> Enum.find(&(to_string(&1.id) == to_string(citation)))
      |> case do
        nil -> {:error, :cite, "isn't a citation of this section"}
        found -> done(socket, Citations.delete_citation(scope(socket), found.id))
      end
    end
  end

  def handle_write(_event, _params, _socket), do: {:error, :event, "the event is missing a field"}

  defp section_here(socket, id) do
    case Enum.find(socket.assigns.workspace.sections, &(to_string(&1.id) == to_string(id))) do
      nil -> {:error, :section, "isn't a section here"}
      section -> {:ok, section}
    end
  end

  defp done(socket, {:ok, _}), do: {:ok, socket}
  defp done(_socket, error), do: Writes.errors(error)

  defp scope(socket), do: socket.assigns.current_scope
  defp subject(socket), do: socket.assigns.workspace.subject

  # Opens a section (nil: the first) in the page's writing view.
  defp open(socket, section_id), do: push_patch(socket, to: section_path(socket, section_id))

  @doc "The writing view's path on this page with `section_id` open (nil: the first)."
  @spec section_path(Phoenix.LiveView.Socket.t() | map(), integer() | nil) :: String.t()
  def section_path(%Phoenix.LiveView.Socket{assigns: assigns}, id), do: section_path(assigns, id)

  def section_path(%{workspace: %{subject: {:species, _}, species: species}} = assigns, id),
    do: Paths.species_path(species.scientific_name, assigns[:selection], write: true, section: id)

  def section_path(%{workspace: %{path: path}}, id), do: Paths.taxon_path(path, section: id)

  # -- Components --

  @doc """
  The sections list (frame F, 1): each section's label (its first tag),
  first line, the agent-text flag and its citation count, with move up and
  down and "+ add". The open one is marked.
  """
  attr :sections, :list, required: true
  attr :open, :any, required: true, doc: "the open section's id"
  attr :path, :any, required: true, doc: "a section's path, given its id"

  def sections_list(assigns) do
    ~H"""
    <Components.heading title="Sections">
      <:note>
        <button type="button" phx-click="w:section_add" class="text-pencil">+ add</button>
      </:note>
    </Components.heading>
    <p :if={@sections == []} class="text-ink-3">None yet.</p>
    <ol id="sections-list">
      <li
        :for={{item, i} <- Enum.with_index(@sections)}
        class="group flex items-start gap-1"
        data-section={item.section.id}
      >
        <.link
          patch={@path.(item.section.id)}
          aria-current={if item.section.id == @open, do: "true"}
          tabindex="0"
          data-pin={"section:#{item.section.id}"}
          class="min-w-0 flex-1 py-0.5 text-ink no-underline hover:bg-paper-2 focus:bg-pencil/15 focus:outline-none aria-[current]:bg-pencil/20"
        >
          <span class="flex justify-between gap-2">
            <span class="font-semibold">{item.label}</span>
            <span class="whitespace-nowrap text-ink-3">
              <span :if={item.section.agent_text} title="Agent text Jeff hasn't reworked">
                agent ⚠
              </span>
              <span :if={item.citations > 0} title="Citations">· {item.citations}</span>
            </span>
          </span>
          <span class="block truncate text-ink-3">{item.first_line}</span>
        </.link>
        <span class="flex flex-col text-xs text-ink-3">
          <button
            :if={i > 0}
            type="button"
            phx-click="w:section_move"
            phx-value-section={item.section.id}
            phx-value-direction="up"
            aria-label={"Move #{item.label} up"}
          >
            ↑
          </button>
          <button
            :if={i < length(@sections) - 1}
            type="button"
            phx-click="w:section_move"
            phx-value-section={item.section.id}
            phx-value-direction="down"
            aria-label={"Move #{item.label} down"}
          >
            ↓
          </button>
        </span>
      </li>
    </ol>
    """
  end

  @doc """
  The open section's editor (frame F, 2): its tags, provenance, the agent
  flag with "reworked" and "mark as agent text", a plain textarea (`@`
  opens the cite picker), the saved state, its references as chips, and
  Delete with an inline confirm; the preview of the saved text beside it on
  wide screens, below on narrow ones. Its root carries `data-cite-target`.
  """
  attr :editor, :map, required: true
  attr :save_error, :map, required: true
  attr :confirm, :any, default: nil
  attr :generation, :integer, default: 0, doc: "bumped to load the saved text into the field"

  def section_editor(assigns) do
    assigns = assign(assigns, :section, assigns.editor.section)

    ~H"""
    <section
      id="section-editor"
      data-cite-target={@editor.target}
      aria-label="Section editor"
      class="min-w-0"
    >
      <h2 class="text-base font-semibold">{@editor.label}</h2>
      <p class="text-ink-3">
        provenance: {@editor.provenance} · cites: {length(@editor.chips)}
        <span :if={@section.agent_text} class="text-ink">
          · agent text ⚠
          <button
            type="button"
            phx-click="w:section_agent"
            phx-value-section={@section.id}
            phx-value-agent_text="false"
            class="ml-1 text-pencil underline"
          >
            reworked
          </button>
        </span>
        <button
          :if={!@section.agent_text}
          type="button"
          phx-click="w:section_agent"
          phx-value-section={@section.id}
          phx-value-agent_text="true"
          class="ml-1 text-ink-3 underline"
        >
          mark as agent text
        </button>
      </p>
      <p class="mt-1">
        <span class="text-ink-3">tags:</span>
        <span
          :for={tag <- @section.tags}
          class="mr-1 border border-rule px-1 text-xs"
          data-tag={tag.id}
        >
          {tag.tag}<button
            type="button"
            phx-click="w:section_tag_remove"
            phx-value-tag={tag.id}
            class="ml-0.5 text-ink-3"
            aria-label={"Remove the tag #{tag.tag}"}
          >×</button>
        </span>
        <input
          type="text"
          id={"section-tag-input-#{@section.id}"}
          phx-hook="TagInput"
          data-add-event="w:section_tag_add"
          data-params={Jason.encode!(%{section: @section.id})}
          data-tag-input
          list="section-tags"
          placeholder="+ tag"
          class="w-28 border border-ink-3/40 bg-white px-1 text-xs"
        />
      </p>
      <.field_error save_error={@save_error} field={:tag} />

      <div class="mt-2 grid gap-3 2xl:grid-cols-2">
        <form id="section-text-form" phx-change="w:section_text" phx-submit="w:section_text">
          <input type="hidden" name="section" value={@section.id} />
          <textarea
            id={"section-text-#{@section.id}-#{@generation}"}
            name="text"
            rows="18"
            phx-debounce={TraitEditor.debounce()}
            data-at-cites
            data-editor-first
            aria-label="The section's text, in Markdown"
            class="w-full border border-ink-3/50 bg-white px-2 py-1.5 font-mono text-[13px] leading-relaxed"
          >{Phoenix.HTML.Form.normalize_value("textarea", @section.text)}</textarea>
          <.saved_state section={@section} save_error={@save_error} />
          <p class="text-xs text-ink-3">
            Markdown.
            <OaksWeb.Workbench.Layouts.kbd>@</OaksWeb.Workbench.Layouts.kbd>
            cites a trait, source or material item into the section (not into the text);
            <OaksWeb.Workbench.Layouts.kbd>Esc</OaksWeb.Workbench.Layouts.kbd>
            leaves the text. Nothing here is on the site until step 5: site-text sections still show their 2026-11 text there.
          </p>
        </form>
        <div>
          <p class="text-[11px] uppercase tracking-wider text-ink-3">Preview</p>
          <div
            id="section-preview"
            class="oc-prose max-w-none border border-rule bg-white px-3 py-2 font-sans text-[13px]"
          >
            {raw(Oaks.Markdown.render_html(@section.text))}
          </div>
        </div>
      </div>

      <Components.heading title="References">
        <:note>
          <button type="button" phx-click="wb:cite_picker" class="text-pencil">
            <OaksWeb.Workbench.Layouts.kbd>@</OaksWeb.Workbench.Layouts.kbd>
            cite…
          </button>
        </:note>
      </Components.heading>
      <Components.citation_chips chips={@editor.chips} target={@editor.target} />
      <.field_error save_error={@save_error} field={:cite} />

      <div class="mt-4 border-t border-rule pt-2">
        <p :if={@confirm == {:delete_section, @section.id}} id="confirm-delete-section" role="alert">
          Delete this section, its {length(@section.tags)} tags and {length(@editor.chips)} citations?
          <button
            type="button"
            phx-click="w:section_delete"
            phx-value-section={@section.id}
            class="ml-1 font-semibold underline"
          >
            Delete
          </button>
          <button type="button" phx-click="wb:keep" class="ml-1 underline">Keep</button>
        </p>
        <button
          :if={@confirm != {:delete_section, @section.id}}
          type="button"
          phx-click="wb:confirm"
          phx-value-what="delete_section"
          phx-value-section={@section.id}
          class="text-ink-2 underline"
        >
          Delete this section
        </button>
      </div>
    </section>
    """
  end

  attr :section, :map, required: true
  attr :save_error, :map, required: true

  # "saving…" while a change is in flight, then "saved hh:mm:ss" from the
  # section's updated_at, or why it wasn't saved; a save refused because
  # another tab saved first offers the saved text.
  defp saved_state(assigns) do
    ~H"""
    <p id="section-saved-state" class="text-xs text-ink-3" aria-live="polite">
      <span class="hidden phx-change-loading:inline">saving… </span>
      <%= cond do %>
        <% @save_error[:stale] -> %>
          <span class="text-ink">not saved: {@save_error[:stale]}.</span>
          <button
            type="button"
            phx-click="wb:section_reload"
            phx-value-section={@section.id}
            class="text-pencil underline"
          >
            Load the saved text
          </button>
          (copy yours first)
        <% @save_error != %{} -> %>
          <span class="text-ink">not saved: {@save_error |> Map.values() |> hd()}</span>
        <% true -> %>
          saved {Calendar.strftime(@section.updated_at, "%H:%M:%S")}
      <% end %>
    </p>
    """
  end

  attr :save_error, :map, required: true
  attr :field, :atom, required: true

  defp field_error(assigns) do
    ~H"""
    <p :if={@save_error[@field]} class="text-xs text-ink" data-field-error={@field}>
      not saved: {@save_error[@field]}
    </p>
    """
  end

  @doc """
  The fact sheet (frame F, 4; `Oaks.Workbench.Writing.fact_sheet/1`): a
  row per character with any claim, Oak Compendium's conclusion first and
  the sources' values where it has none, filtered, each opening in place to
  its certainty, note, citations, sources' claims and words, and material,
  with cite, open in the trait editor and pin.
  """
  attr :sheet, :map, required: true
  attr :open, :any, required: true, doc: "the keys of the rows opened in place"
  attr :filter, :string, required: true
  attr :which, :atom, required: true
  attr :pinned, :any, required: true
  attr :workspace, :map, required: true

  def fact_sheet(assigns) do
    assigns =
      assign(assigns, :rows, View.filter_sheet(assigns.sheet.rows, assigns.filter, assigns.which))

    ~H"""
    <section id="fact-sheet" aria-label="Fact sheet">
      <h4 class="mb-1 flex flex-wrap justify-between gap-2 text-[11px] uppercase tracking-wider text-ink-3">
        <span>Traits · <Components.sci name={@workspace.species.scientific_name} /></span>
        <span class="normal-case tracking-normal">
          <%= for {which, label} <- [mine: "mine", all: "all sources"] do %>
            <button
              type="button"
              phx-click="wb:sheet_which"
              phx-value-which={which}
              aria-pressed={to_string(@which == which)}
              class="aria-pressed:font-semibold aria-pressed:text-ink"
            >
              {label}
            </button><span :if={which == :mine}> / </span>
          <% end %>
        </span>
      </h4>
      <form id="fact-sheet-filter" phx-change="wb:sheet_filter" phx-submit="wb:sheet_filter">
        <input
          name="filter"
          value={@filter}
          type="search"
          autocomplete="off"
          placeholder="filter…"
          phx-debounce="150"
          class="mb-1 w-full border border-ink-3/50 bg-white px-1.5"
        />
      </form>
      <p :if={@rows == []} class="text-ink-3">
        {if @sheet.rows == [], do: "No character has a claim yet.", else: "None match."}
      </p>
      <table class="w-full border-collapse">
        <%= for {row, open} <- Enum.map(@rows, &{&1, MapSet.member?(@open, &1.key)}) do %>
          <tr
            class={["border-b border-paper-2 align-top", open && "bg-pencil/10"]}
            data-sheet-row={row.key}
          >
            <td class="w-40 py-0.5 pr-2 text-ink-2">{row.title}</td>
            <td
              class="py-0.5 focus:bg-pencil/15 focus:outline-none"
              tabindex="0"
              data-cite={cite_ref(row)}
              data-pin={cite_ref(row)}
            >
              <%= if row.conclusion do %>
                <span class="whitespace-pre-line">{row.conclusion.shown}</span>
                <span :if={row.conclusion.claim.certainty} class="text-ink-3">
                  · {Oaks.Claims.Claim.certainty_label(row.conclusion.claim.certainty)}
                </span>
                <span :if={row.chips == []} class="text-ink">· no cite</span>
              <% else %>
                <span class="line-clamp-2 text-ink-3">sources only: {sources_only(row.groups)}</span>
              <% end %>
            </td>
            <td class="w-6 py-0.5 text-right">
              <button
                type="button"
                phx-click="wb:sheet_toggle"
                phx-value-key={row.key}
                aria-expanded={to_string(open)}
                aria-label={"Details of #{row.title}"}
                class="text-ink-3"
              >
                {if open, do: "▾", else: "▸"}
              </button>
            </td>
          </tr>
          <tr :if={open} class="bg-pencil/10" data-sheet-details={row.key}>
            <td colspan="3" class="px-2 pb-2">
              <.sheet_details row={row} pinned={@pinned} workspace={@workspace} />
            </td>
          </tr>
        <% end %>
      </table>
      <p :if={@sheet.empty > 0} class="mt-1 text-ink-3">
        {@sheet.empty} characters have nothing yet.
      </p>
    </section>
    """
  end

  # A row with no conclusion: its sources' first few values.
  defp sources_only(groups) do
    shown = groups |> Enum.take(3) |> Enum.map_join("; ", & &1.value)
    if length(groups) > 3, do: shown <> "…", else: shown
  end

  # What a row cites and pins: its conclusion, else its first source claim.
  defp cite_ref(%{conclusion: %{claim: claim}}), do: "claim:#{claim.id}"
  defp cite_ref(%{groups: [group | _]}), do: "claim:#{hd(group.claims).claim.id}"
  defp cite_ref(_row), do: nil

  attr :row, :map, required: true
  attr :pinned, :any, required: true
  attr :workspace, :map, required: true

  defp sheet_details(assigns) do
    ~H"""
    <%= if @row.conclusion do %>
      <p class="text-ink-2">
        How sure: {(@row.conclusion.claim.certainty &&
                      Oaks.Claims.Claim.certainty_label(@row.conclusion.claim.certainty)) ||
          "not said"}
        <span :if={@row.chips != []}>
          · cites {Enum.map_join(@row.chips, ", ", & &1.label)}
        </span>
      </p>
      <p :if={@row.conclusion.claim.note} class="whitespace-pre-line text-ink-2">
        Note: {@row.conclusion.claim.note}
      </p>
    <% end %>
    <p class="mt-1 text-xs">
      <TraitEditor.cite_button :if={@row.conclusion} cited={"claim:#{@row.conclusion.claim.id}"} />
      <.link
        patch={Paths.species_path(@workspace.species.scientific_name, {:character, @row.key})}
        class="ml-1 text-pencil"
      >
        open in the trait editor
      </.link>
      <Components.pin_button
        :if={@row.conclusion}
        ref={"claim:#{@row.conclusion.claim.id}"}
        pinned={MapSet.member?(@pinned, "claim:#{@row.conclusion.claim.id}")}
      />
    </p>
    <p :if={@row.sources != []} class="mt-1 text-[11px] uppercase tracking-wider text-ink-3">
      Sources
    </p>
    <Components.claim :for={item <- @row.sources} item={item}>
      <:actions>
        <p class="text-xs">
          <TraitEditor.cite_button cited={"claim:#{item.claim.id}"} />
          <Components.pin_button
            ref={"claim:#{item.claim.id}"}
            pinned={MapSet.member?(@pinned, "claim:#{item.claim.id}")}
          />
        </p>
      </:actions>
    </Components.claim>
    <p :if={@row.material != []} class="mt-1 text-[11px] uppercase tracking-wider text-ink-3">
      Jeff's material · {length(@row.material)}
    </p>
    <Components.material_item
      :for={item <- @row.material}
      item={item}
      cite
      pin
      new_section
    />
    """
  end

  @doc """
  The pinboard (frame F, 6): what this browser has pinned for this species
  or taxon, each with cite (a claim or material) and unpin.
  """
  attr :pins, :list, required: true

  def pinboard(assigns) do
    ~H"""
    <section id="pinboard" aria-label="Pinned">
      <Components.heading title="Pinned">
        <:note>
          <OaksWeb.Workbench.Layouts.kbd>p</OaksWeb.Workbench.Layouts.kbd>
          pins the focused item
        </:note>
      </Components.heading>
      <p :if={@pins == []} class="text-ink-3">
        Anything pinned while writing (a trait, a source's claim or text, a material item, a section) stays here, in this browser.
      </p>
      <div
        :for={pin <- @pins}
        class="mb-1 border border-rule bg-white px-2 py-1"
        data-pinned={pin.ref}
      >
        <.pinned pin={pin} />
      </div>
    </section>
    """
  end

  attr :pin, :map, required: true

  defp pinned(%{pin: %{kind: :claim}} = assigns) do
    ~H"""
    <Components.claim item={@pin.item} label={@pin.title}>
      <:actions>
        <p class="text-xs">
          <TraitEditor.cite_button cited={@pin.ref} />
          <.unpin ref={@pin.ref} />
        </p>
      </:actions>
    </Components.claim>
    """
  end

  defp pinned(%{pin: %{kind: :material}} = assigns) do
    ~H"""
    <Components.material_item item={@pin.item} cite />
    <p class="text-xs"><.unpin ref={@pin.ref} /></p>
    """
  end

  defp pinned(%{pin: %{kind: :description}} = assigns) do
    ~H"""
    <Components.descriptions descriptions={[@pin.item]} />
    <p class="text-xs"><.unpin ref={@pin.ref} /></p>
    """
  end

  defp pinned(%{pin: %{kind: :section}} = assigns) do
    ~H"""
    <p>
      <span class="text-ink-3">section</span> <b>{@pin.item.label}</b>
      <span class="text-ink-3">{@pin.item.first_line}</span>
    </p>
    <p class="text-xs"><.unpin ref={@pin.ref} /></p>
    """
  end

  attr :ref, :string, required: true

  defp unpin(assigns) do
    ~H"""
    <button type="button" data-pin-button data-pin-ref={@ref} class="ml-1 text-ink-3">unpin</button>
    """
  end
end
