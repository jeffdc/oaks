defmodule OaksWeb.Workbench.SourceTextEditor do
  @moduledoc """
  Each source's site text in the workbench (docs/facts-expansion/
  workbench-editing-step1.md, section 1): the Source text entry, its
  species' source rows in the source order, and the handlers of their
  writing events, which `OaksWeb.Workbench.Writes` calls after its scope
  check.

  A row's ten text fields and its URL save as they change, one field at a
  time, so two tabs on different fields don't overwrite each other; its
  preferred flag saves at once, and setting it clears the species' other
  preferred rows (`Oaks.Sources`). Its common names save with a button, the
  list replaced whole. A source's data is added from the sources the
  species has none from, and deleted after an inline confirm, its common
  names with it. Oak Compendium's text is written as sections: its row's
  text shows read-only, and it is neither added nor deleted here.
  """

  use OaksWeb, :html

  alias Oaks.Sources
  alias Oaks.Workbench.Fields
  alias OaksWeb.Params
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Components, TraitEditor, Writes}

  @text_fields Enum.map(Fields.fields(), &Atom.to_string/1)
  @row_fields @text_fields ++ ~w(url is_preferred)

  # -- Writing --

  @doc """
  Handles one of the source text's writing events for the species page in
  `socket`, whose scope the gate has checked. Every event names its row by
  its source (`source`), checked to be this species'.
  """
  @spec handle_write(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:ok, Phoenix.LiveView.Socket.t()} | {:error, term(), String.t()}
  def handle_write("w:text", %{"source" => source, "field" => field} = params, socket)
      when field in @row_fields do
    with {:ok, row} <- row_here(socket, source) do
      socket
      |> scope()
      |> Sources.update_species_source(row, %{field => params["value"] || ""})
      |> done(socket, error_key(row, field))
    end
  end

  def handle_write("w:common_names", %{"source" => source, "names" => text}, socket) do
    with {:ok, row} <- row_here(socket, source) do
      socket
      |> scope()
      |> Sources.update_species_source(row, %{"local_names" => text})
      |> done(socket, error_key(row, "local_names"))
    end
  end

  def handle_write("w:text_add", %{"source" => source}, socket) do
    species = socket.assigns.workspace.species

    with id when is_integer(id) <- Params.int(source),
         {:ok, _row} <-
           Sources.create_species_source(scope(socket), %{species_id: species.id, source_id: id}) do
      {:ok, Phoenix.LiveView.push_patch(socket, to: Paths.text_path(species.scientific_name, id))}
    else
      nil -> {:error, :text_add, "isn't a source"}
      error -> error |> Writes.errors() |> Writes.keyed(:text_add)
    end
  end

  def handle_write("w:text_delete", %{"source" => source}, socket) do
    socket = Phoenix.Component.assign(socket, :confirm, nil)

    with {:ok, row} <- row_here(socket, source) do
      socket
      |> scope()
      |> Sources.delete_species_source(row)
      |> done(socket, error_key(row, "delete"))
    end
  end

  def handle_write(_event, _params, _socket), do: {:error, :event, "the event is missing a field"}

  defp row_here(socket, source) do
    id = Params.int(source)

    case Enum.find(socket.assigns.workspace.sources, &(&1.source_id == id)) do
      nil -> {:error, :text, "isn't a source with data on this species"}
      row -> {:ok, row}
    end
  end

  defp done({:ok, _row}, socket, _key), do: {:ok, socket}
  # The error goes under the field it is about: one key per row and field.
  defp done(error, _socket, key), do: error |> Writes.errors() |> Writes.keyed(key)

  @doc "The key a row's field's error is kept under in `save_error`."
  @spec error_key(Oaks.Sources.SpeciesSource.t(), String.t()) :: String.t()
  def error_key(%{source_id: id}, field), do: "text-#{id}-#{field}"

  defp scope(socket), do: socket.assigns.current_scope

  # -- Components --

  @doc """
  The Source text entry: every source row of the species, `focus` (a
  source id) scrolled to, then the sources it has no data from
  (`available`), to add one, and a link to make a new source on the
  sources page.
  """
  attr :workspace, :map, required: true
  attr :available, :list, required: true
  attr :focus, :integer, default: nil, doc: "the source whose row the page opened on"
  attr :save_error, :map, required: true
  attr :confirm, :any, default: nil

  def panel(assigns) do
    ~H"""
    <div id="source-text">
      <h2 class="mb-2 text-base font-semibold">Source text</h2>
      <p :if={@workspace.sources == []} class="text-ink-3">No source has data on it yet.</p>
      <.row
        :for={row <- @workspace.sources}
        row={row}
        species={@workspace.species}
        names={Map.get(@workspace.common_names, row.source_id, [])}
        focused={row.source_id == @focus}
        save_error={@save_error}
        confirm={@confirm}
      />

      <form id="add-source-text" phx-submit="w:text_add" class="mt-3">
        <%= if @available != [] do %>
          <label for="add-source-text-source" class="text-ink-3">Add a source's data:</label>
          <select id="add-source-text-source" name="source" class="border border-ink-3/50 bg-white">
            <option :for={source <- @available} value={source.id}>{source.name}</option>
          </select>
          <button type="submit" class="ml-1 text-pencil">Add</button>
        <% end %>
        <.link navigate={Paths.sources_path(:new)} id="new-source-link" class="ml-2 text-pencil">
          Not listed? New source
        </.link>
        <TraitEditor.field_error save_error={@save_error} field={:text_add} />
      </form>
    </div>
    """
  end

  attr :row, :map, required: true
  attr :species, :map, required: true
  attr :names, :list, required: true
  attr :focused, :boolean, default: false
  attr :save_error, :map, required: true
  attr :confirm, :any, default: nil

  defp row(assigns) do
    assigns = assign(assigns, oak_compendium: assigns.row.source.kind == "oak_compendium")

    ~H"""
    <section
      id={"text-#{@row.source_id}"}
      class={[
        "mb-3 border bg-white px-2 py-1.5",
        if(@focused, do: "border-pencil", else: "border-rule")
      ]}
      data-source-text={@row.source_id}
    >
      <Components.heading title={Components.source_label(@row.source)}>
        <:note>
          <.link navigate={Paths.sources_path(@row.source_id)} class="text-pencil">
            the source
          </.link>
        </:note>
      </Components.heading>
      <p :if={@oak_compendium} class="text-xs text-ink-3">
        Oak Compendium's text is written as sections (<OaksWeb.Workbench.Layouts.kbd>w</OaksWeb.Workbench.Layouts.kbd>):
        it shows here as the public page has it.
      </p>

      <%= for field <- Fields.fields() do %>
        <.text_field
          row={@row}
          field={field}
          read_only={@oak_compendium}
          save_error={@save_error}
        />
      <% end %>

      <form
        id={"text-#{@row.source_id}-url-form"}
        phx-change="w:text"
        phx-submit="w:text"
        class="mt-1"
      >
        <input type="hidden" name="source" value={@row.source_id} />
        <input type="hidden" name="field" value="url" />
        <label for={"text-#{@row.source_id}-url"} class="text-xs text-ink-3">URL</label>
        <input
          id={"text-#{@row.source_id}-url"}
          name="value"
          value={@row.url}
          phx-debounce={TraitEditor.debounce()}
          class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
        />
        <TraitEditor.field_error save_error={@save_error} field={error_key(@row, "url")} />
      </form>

      <form id={"text-#{@row.source_id}-preferred-form"} phx-change="w:text" class="mt-1">
        <input type="hidden" name="source" value={@row.source_id} />
        <input type="hidden" name="field" value="is_preferred" />
        <input type="hidden" name="value" value="false" />
        <label class="text-xs">
          <input type="checkbox" name="value" value="true" checked={@row.is_preferred} />
          preferred: the public page's first tab (one per species)
        </label>
        <TraitEditor.field_error save_error={@save_error} field={error_key(@row, "is_preferred")} />
      </form>

      <form id={"text-#{@row.source_id}-names"} phx-submit="w:common_names" class="mt-1">
        <input type="hidden" name="source" value={@row.source_id} />
        <label for={"text-#{@row.source_id}-names-input"} class="text-xs text-ink-3">
          Common names, separated by commas or as a JSON array, in order (the first is the page's title)
        </label>
        <input
          id={"text-#{@row.source_id}-names-input"}
          name="names"
          value={Oaks.Species.Name.format_text(@names)}
          class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
        />
        <button type="submit" class="text-xs text-pencil">Save common names</button>
        <TraitEditor.field_error save_error={@save_error} field={error_key(@row, "local_names")} />
      </form>

      <p :if={!@oak_compendium} class="mt-2 text-xs">
        <%= if @confirm == {:text_delete, @row.source_id} do %>
          <span id={"confirm-text-delete-#{@row.source_id}"} role="alert">
            Delete {@row.source.name}'s data on this species{delete_note(@row, @names)}?
            Its claims stay.
            <button
              type="button"
              phx-click="w:text_delete"
              phx-value-source={@row.source_id}
              class="ml-1 font-semibold underline"
            >
              Delete
            </button>
            <button type="button" phx-click="wb:keep" class="ml-1 underline">Keep</button>
          </span>
        <% else %>
          <button
            type="button"
            phx-click="wb:confirm"
            phx-value-what="text_delete"
            phx-value-source={@row.source_id}
            class="text-pencil"
          >
            Delete {@row.source.name} data
          </button>
        <% end %>
        <TraitEditor.field_error save_error={@save_error} field={error_key(@row, "delete")} />
      </p>
    </section>
    """
  end

  attr :row, :map, required: true
  attr :field, :atom, required: true
  attr :read_only, :boolean, required: true
  attr :save_error, :map, required: true

  defp text_field(%{read_only: true} = assigns) do
    ~H"""
    <div :if={present?(Map.get(@row, @field))} id={"text-#{@row.source_id}-#{@field}"} class="mt-1">
      <p class="text-xs text-ink-3">{Fields.label(@field)}</p>
      <p class="whitespace-pre-line">{Map.get(@row, @field)}</p>
    </div>
    <TraitEditor.field_error
      save_error={@save_error}
      field={error_key(@row, Atom.to_string(@field))}
    />
    """
  end

  defp text_field(assigns) do
    ~H"""
    <form
      id={"text-#{@row.source_id}-#{@field}-form"}
      phx-change="w:text"
      phx-submit="w:text"
      class="mt-1"
    >
      <input type="hidden" name="source" value={@row.source_id} />
      <input type="hidden" name="field" value={@field} />
      <label for={"text-#{@row.source_id}-#{@field}"} class="text-xs text-ink-3">
        {Fields.label(@field)}
      </label>
      <textarea
        id={"text-#{@row.source_id}-#{@field}"}
        name="value"
        rows="3"
        phx-debounce={TraitEditor.debounce()}
        class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
      >{Map.get(@row, @field)}</textarea>
      <TraitEditor.field_error
        save_error={@save_error}
        field={error_key(@row, Atom.to_string(@field))}
      />
    </form>
    """
  end

  defp delete_note(row, names) do
    fields = Enum.count(Fields.fields(), &present?(Map.get(row, &1)))

    [
      Components.count_phrase(fields, "field of text", "fields of text"),
      Components.count_phrase(length(names), "common name", "common names")
    ]
    |> Enum.reject(&is_nil/1)
    |> case do
      [] -> ""
      parts -> ", with its " <> Enum.join(parts, " and ")
    end
  end

  defp present?(value), do: is_binary(value) and String.trim(value) != ""
end
