defmodule OaksWeb.Workbench.SourceEditor do
  @moduledoc """
  A source in the workbench (docs/facts-expansion/workbench-editing-step3.md):
  the selected source's fields on the sources page
  (`OaksWeb.Workbench.SourcesLive`), the new source form, and the handlers
  of their writing events, which `OaksWeb.Workbench.Writes` calls after its
  scope check.

  Each field saves on its own, text as it changes and a select at once,
  so two tabs on different fields don't overwrite each other; the same
  field is last write wins. The year is the authored date's: there is no
  year field. Oak Compendium and Jeff's research, the site's own
  (`Oaks.Sources.Source.own?/1`), show their kind as text and have no
  Delete; another source's kind select leaves out a one-of kind that is
  taken. Deleting asks inline first and, while anything uses the source,
  names it with no Delete. Every write goes through `Oaks.Sources` with
  the scope.
  """

  use OaksWeb, :html

  alias Oaks.Sources
  alias Oaks.Sources.Source
  alias OaksWeb.Params
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Components, TraitEditor, Writes}

  @types ["Book", "Website", "Journal Article", "Personal Observation", "Database", "Other"]

  # The fields a source's editor saves one at a time, as `w:source_field`
  # names them.
  @fields Map.new(
            ~w(name kind source_type author publisher authored isbn doi license license_url url description notes),
            &{&1, String.to_atom(&1)}
          )

  # The new source form's fields, as its errors are keyed.
  @new_fields %{name: :new_name, kind: :new_kind, source_type: :new_source_type}

  # -- Writing --

  @doc """
  Handles one of the sources' writing events for the sources page in
  `socket`, whose scope the gate has checked. Every event names its source
  (`source`), found in the page's list before writing.
  """
  @spec handle_write(String.t(), map(), Phoenix.LiveView.Socket.t()) :: TraitEditor.result()
  def handle_write("w:source_field", %{"source" => id, "field" => field} = params, socket)
      when is_map_key(@fields, field) do
    key = Map.fetch!(@fields, field)

    with {:ok, source} <- source_here(socket, id, key) do
      socket.assigns.current_scope
      |> Sources.update_source(source, %{key => params["value"] || ""})
      |> case do
        {:ok, _source} -> {:ok, socket}
        error -> error |> Writes.errors() |> Writes.keyed(key)
      end
    end
  end

  def handle_write("w:source_create", %{"source" => params}, socket) when is_map(params) do
    attrs = Map.take(params, ~w(name kind source_type))

    case Sources.create_source(socket.assigns.current_scope, attrs) do
      {:ok, source} ->
        {:ok, Phoenix.LiveView.push_patch(socket, to: Paths.sources_path(source.id))}

      error ->
        # Under the new form's fields, not the selected source's.
        {:error, field, message} = Writes.errors(error)
        {:error, Map.get(@new_fields, field, :new_source), message}
    end
  end

  def handle_write("w:source_delete", %{"source" => id}, socket) do
    with {:ok, source} <- source_here(socket, id, :delete) do
      case Sources.delete_source(socket.assigns.current_scope, source) do
        {:ok, _source} ->
          {:ok, Phoenix.Component.assign(socket, confirm: nil, warning: nil)}

        {:error, %Ecto.Changeset{errors: [{:id, {reason, _}} | _]}} ->
          {:error, :delete, "can't be deleted: it #{reason}"}

        error ->
          error |> Writes.errors() |> Writes.keyed(:delete)
      end
    end
  end

  def handle_write(_event, _params, _socket), do: {:error, :event, "the event is missing a field"}

  defp source_here(socket, id, key) do
    id = Params.int(id)

    case Enum.find(socket.assigns.workspace.sources, &(&1.source.id == id)) do
      nil -> {:error, key, "isn't a source"}
      row -> {:ok, row.source}
    end
  end

  # -- Read models --

  @doc """
  What uses a source, for its list row and heading: "514 species · 54
  claims", or nil when nothing does.
  """
  @spec usage(Oaks.Workbench.source_row()) :: String.t() | nil
  def usage(row) do
    case usage_items(row) do
      [] -> nil
      items -> Enum.join(items, " · ")
    end
  end

  defp usage_items(row) do
    Enum.reject(
      [
        Components.count_phrase(row.species, "species", "species"),
        Components.count_phrase(row.claims, "claim", "claims"),
        Components.count_phrase(row.sections, "section", "sections")
      ],
      &is_nil/1
    )
  end

  @doc """
  What the delete confirm says about a used source: "Oaks of the World
  can't be deleted: 514 species have its data, and it makes 54 claims.
  Delete those first." Nil when nothing uses it.
  """
  @spec delete_warning(Oaks.Workbench.source_row()) :: String.t() | nil
  def delete_warning(row) do
    uses =
      Enum.reject(
        [
          row.species > 0 &&
            "#{row.species} species #{if row.species == 1, do: "has", else: "have"} its data",
          row.claims > 0 && "it makes #{Components.count_phrase(row.claims, "claim", "claims")}",
          row.sections > 0 &&
            "it has #{Components.count_phrase(row.sections, "section", "sections")}"
        ],
        &(&1 == false)
      )

    if uses != [],
      do: "#{row.source.name} can't be deleted: #{and_list(uses)}. Delete those first."
  end

  defp and_list([one]), do: one
  defp and_list(items), do: Enum.join(Enum.drop(items, -1), ", ") <> ", and " <> List.last(items)

  @doc """
  The kinds a source can take, labelled: every kind but a one-of kind
  (the site's own two) another source holds. `sources` are the page's rows, `source` the one
  being edited (nil for a new source).
  """
  @spec kind_options([Oaks.Workbench.source_row()], Source.t() | nil) :: [
          {String.t(), String.t()}
        ]
  def kind_options(sources, source) do
    taken =
      for %{source: other} <- sources,
          Source.own?(other),
          is_nil(source) or other.id != source.id,
          do: other.kind

    for kind <- Source.kinds(), kind not in taken, do: {Source.kind_label(kind), kind}
  end

  # The six types, keeping a stored value that isn't one selectable.
  defp type_options(current) when is_binary(current) and current != "" do
    if current in @types, do: @types, else: [current | @types]
  end

  defp type_options(_current), do: @types

  # -- Components --

  @doc """
  The selected source: its name, kind and what uses it, with "on the
  site"; then its fields, each saved on its own; then Delete, or why it
  can't be deleted.
  """
  attr :row, :map, required: true
  attr :sources, :list, required: true
  attr :save_error, :map, required: true
  attr :confirm, :any, default: nil
  attr :warning, :string, default: nil

  def record(assigns) do
    source = assigns.row.source

    assigns =
      assign(assigns,
        source: source,
        own: Source.own?(source),
        usage: usage(assigns.row)
      )

    ~H"""
    <section id="source-record" data-source={@source.id}>
      <h2 class="text-base font-semibold">{@source.name}</h2>
      <p class="mb-2 text-ink-3">
        {Source.kind_label(@source.kind)}<span :if={@own}> · the site's own</span><span :if={@usage}> · {@usage}</span>
        · <.link href={~p"/sources/#{@source.id}"} class="text-pencil">on the site</.link>
      </p>

      <div class="grid grid-cols-[9rem_minmax(0,1fr)] items-start gap-x-3 gap-y-1">
        <.text_field source={@source} field={:name} label="Name" save_error={@save_error} />

        <span class="pt-0.5 text-ink-3">Kind</span>
        <%= if @own do %>
          <p id="source-kind-text">
            {Source.kind_label(@source.kind)}: the site's own source, found by its kind
          </p>
        <% else %>
          <.select_field
            source={@source}
            field={:kind}
            options={kind_options(@sources, @source)}
            save_error={@save_error}
          />
        <% end %>

        <span class="pt-0.5 text-ink-3">Type</span>
        <.select_field
          source={@source}
          field={:source_type}
          options={type_options(@source.source_type)}
          save_error={@save_error}
        />

        <.text_field source={@source} field={:author} label="Author" save_error={@save_error} />
        <.text_field
          source={@source}
          field={:publisher}
          label="Publisher"
          save_error={@save_error}
        />
        <.text_field
          source={@source}
          field={:authored}
          label="Authored"
          placeholder="1897, 1897-05 or 1897-05-14"
          save_error={@save_error}
        />
        <.text_field source={@source} field={:isbn} label="ISBN" save_error={@save_error} />
        <.text_field source={@source} field={:doi} label="DOI" save_error={@save_error} />
        <.text_field source={@source} field={:license} label="Licence" save_error={@save_error} />
        <.text_field
          source={@source}
          field={:license_url}
          label="Licence URL"
          save_error={@save_error}
        />
        <.text_field source={@source} field={:url} label="Website URL" save_error={@save_error} />
        <.text_field
          source={@source}
          field={:description}
          label="Description"
          rows="5"
          save_error={@save_error}
        />
        <.text_field
          source={@source}
          field={:notes}
          label="Notes (shown on the public page)"
          rows="3"
          save_error={@save_error}
        />
      </div>

      <div class="mt-4 border-t border-rule pt-2">
        <p :if={@own} id="source-own-note" class="text-ink-3">
          The site's own source: it can't be deleted.
        </p>
        <p :if={!@own && @confirm == :source_delete} id="confirm-source-delete" role="alert">
          <%= if @warning do %>
            {@warning}
            <button type="button" phx-click="wb:keep" class="ml-1 underline">OK</button>
          <% else %>
            Delete {@source.name}? Nothing uses it.
            <button
              type="button"
              phx-click="w:source_delete"
              phx-value-source={@source.id}
              class="ml-1 font-semibold underline"
            >
              Delete
            </button>
            <button type="button" phx-click="wb:keep" class="ml-1 underline">Keep</button>
          <% end %>
        </p>
        <button
          :if={!@own && @confirm != :source_delete}
          type="button"
          phx-click="wb:confirm"
          phx-value-what="source_delete"
          class="text-pencil"
        >
          Delete this source
        </button>
        <TraitEditor.field_error save_error={@save_error} field={:delete} />
      </div>
    </section>
    """
  end

  attr :source, :map, required: true
  attr :field, :atom, required: true
  attr :label, :string, required: true
  attr :placeholder, :string, default: nil
  attr :rows, :string, default: nil, doc: "a textarea's rows; an input without"
  attr :save_error, :map, required: true

  defp text_field(assigns) do
    ~H"""
    <label for={"source-#{@field}"} class="pt-0.5 text-ink-3">{@label}</label>
    <form
      id={"source-#{@field}-form"}
      phx-change="w:source_field"
      phx-submit="w:source_field"
      class="min-w-0"
    >
      <input type="hidden" name="source" value={@source.id} />
      <input type="hidden" name="field" value={@field} />
      <textarea
        :if={@rows}
        id={"source-#{@field}"}
        name="value"
        rows={@rows}
        phx-debounce={TraitEditor.debounce()}
        class="w-full border border-ink-3/50 bg-white px-2 py-1"
      >{Phoenix.HTML.Form.normalize_value("textarea", Map.get(@source, @field))}</textarea>
      <input
        :if={!@rows}
        id={"source-#{@field}"}
        name="value"
        value={Map.get(@source, @field)}
        placeholder={@placeholder}
        phx-debounce={TraitEditor.debounce()}
        class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
      />
      <TraitEditor.field_error save_error={@save_error} field={@field} />
    </form>
    """
  end

  attr :source, :map, required: true
  attr :field, :atom, required: true
  attr :options, :list, required: true
  attr :save_error, :map, required: true

  defp select_field(assigns) do
    ~H"""
    <form id={"source-#{@field}-form"} phx-change="w:source_field" class="min-w-0">
      <input type="hidden" name="source" value={@source.id} />
      <input type="hidden" name="field" value={@field} />
      <select
        id={"source-#{@field}"}
        name="value"
        aria-label={@field}
        class="max-w-full border border-ink-3/50 bg-white"
      >
        {Phoenix.HTML.Form.options_for_select(@options, Map.get(@source, @field))}
      </select>
      <TraitEditor.field_error save_error={@save_error} field={@field} />
    </form>
    """
  end

  @doc """
  The new source form: the three required fields, name, kind (no default)
  and type, and Create. The rest is filled in once it is made.
  """
  attr :sources, :list, required: true
  attr :save_error, :map, required: true

  def new_form(assigns) do
    assigns = assign(assigns, kinds: kind_options(assigns.sources, nil), types: @types)

    ~H"""
    <section id="new-source" class="mb-4 border border-rule bg-white px-3 py-2">
      <Components.heading title="New source" />
      <form id="new-source-form" phx-submit="w:source_create">
        <div class="grid grid-cols-[9rem_minmax(0,1fr)] items-baseline gap-x-3 gap-y-1">
          <label for="new-source-name" class="text-ink-3">Name</label>
          <div>
            <input
              id="new-source-name"
              name="source[name]"
              placeholder="e.g. The Sibley Guide to Trees"
              class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
            />
            <TraitEditor.field_error save_error={@save_error} field={:new_name} />
          </div>
          <label for="new-source-kind" class="text-ink-3">Kind</label>
          <div>
            <select id="new-source-kind" name="source[kind]" class="border border-ink-3/50 bg-white">
              <option value="">Choose a kind…</option>
              {Phoenix.HTML.Form.options_for_select(@kinds, nil)}
            </select>
            <TraitEditor.field_error save_error={@save_error} field={:new_kind} />
          </div>
          <label for="new-source-type" class="text-ink-3">Type</label>
          <div>
            <select
              id="new-source-type"
              name="source[source_type]"
              class="border border-ink-3/50 bg-white"
            >
              <option value="">Choose a type…</option>
              {Phoenix.HTML.Form.options_for_select(@types, nil)}
            </select>
            <TraitEditor.field_error save_error={@save_error} field={:new_source_type} />
          </div>
        </div>
        <button type="submit" class="mt-1 text-pencil">Create</button>
        <TraitEditor.field_error save_error={@save_error} field={:new_source} />
      </form>
    </section>
    """
  end
end
