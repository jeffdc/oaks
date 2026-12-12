defmodule OaksWeb.Workbench.SourceTextEditor do
  @moduledoc """
  Each source's site text in the workbench: the Source text entry, its
  species' source rows in the source order, and the handlers of their writing
  events, which `OaksWeb.Workbench.Writes` calls after its scope check.

  A row's ten text fields and its URL save as they change, one field at a
  time, so two tabs on different fields don't overwrite each other; its
  preferred flag saves at once, and setting it clears the species' other
  preferred rows (`Oaks.Sources`). Its common names save with a button, the
  list replaced whole. A source's data is added from the sources the
  species has none from, and deleted after an inline confirm, its common
  names with it. Oak Compendium's text is written as sections: its row's
  text shows read-only, and it is neither added nor deleted here.

  The header's "On the site" line (`on_site/1`) switches a species to Oak
  Compendium and back, after an inline confirm (`switch_confirm/2`):
  `w:switch` with `to`, `"oak_compendium"`
  (`Oaks.Sources.prefer_oak_compendium/2`, which makes the row when there is
  none) or a source's id, whose row it makes preferred.
  """

  use OaksWeb, :html

  alias Oaks.Entries
  alias Oaks.Sources
  alias Oaks.Workbench.Fields
  alias OaksWeb.Params
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Components, Style, TraitEditor, Writes}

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

  def handle_write("w:switch", %{"to" => "oak_compendium"}, socket) do
    socket = Phoenix.Component.assign(socket, :confirm, nil)

    socket
    |> scope()
    |> Sources.prefer_oak_compendium(socket.assigns.workspace.species)
    |> done(socket, :switch)
  end

  def handle_write("w:switch", %{"to" => source}, socket) do
    socket = Phoenix.Component.assign(socket, :confirm, nil)

    with {:ok, row} <- row_here(socket, source) do
      socket
      |> scope()
      |> Sources.update_species_source(row, %{"is_preferred" => "true"})
      |> done(socket, :switch)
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

  defp done({:error, :not_oak_compendium}, _socket, key),
    do: {:error, key, "there is no Oak Compendium source"}

  # The error goes under the field it is about: one key per row and field.
  defp done(error, _socket, key), do: error |> Writes.errors() |> Writes.keyed(key)

  @doc "The key a row's field's error is kept under in `save_error`."
  @spec error_key(Oaks.Sources.SpeciesSource.t(), String.t()) :: String.t()
  def error_key(%{source_id: id}, field), do: "text-#{id}-#{field}"

  defp scope(socket), do: socket.assigns.current_scope

  @doc """
  The inline confirm a switch asks first, as `{:switch, to, message}`:
  to Oak Compendium, what of its entry goes public and whose text it
  replaces as the first tab; back to a source (its id), whose text shows
  first. Nil for a source the species has no row of.
  """
  @spec switch_confirm(map(), String.t()) :: {:switch, String.t(), String.t()} | nil
  def switch_confirm(workspace, "oak_compendium") do
    entry =
      Enum.find_value(Entries.for_species(workspace.species, preview: true).tabs, fn
        %{content: {:entry, entry}} -> entry
        _tab -> nil
      end) || %{sections: [], traits: []}

    counts =
      [
        Components.count_phrase(length(entry.sections), "section", "sections"),
        Components.count_phrase(Enum.sum_by(entry.traits, &length(&1.rows)), "trait", "traits")
      ]
      |> Enum.reject(&is_nil/1)

    what =
      case counts do
        [] -> ", with no sections or traits yet"
        counts -> ": its " <> Enum.join(counts, " and ")
      end

    instead =
      case workspace.on_site.source do
        nil -> ""
        source -> ", in place of #{source.name}'s text as the first tab"
      end

    {:switch, "oak_compendium", "Oak Compendium's entry goes public now#{what}#{instead}."}
  end

  def switch_confirm(workspace, source) do
    id = Params.int(source)

    case Enum.find(workspace.sources, &(&1.source_id == id)) do
      nil ->
        nil

      row ->
        {:switch, to_string(id),
         "Oak Compendium's entry leaves the site; #{row.source.name}'s text shows first."}
    end
  end

  # -- Components --

  @doc """
  The header's "On the site" line: the source the public page shows first,
  a link to the page, and the switch: to Oak Compendium, with a preview
  of the page as it will read (a new tab), on a species not switched; back
  to one of its other sources, in the source order, on one switched.
  """
  attr :workspace, :map, required: true
  attr :confirm, :any, default: nil
  attr :save_error, :map, required: true

  def on_site(assigns) do
    assigns =
      assign(assigns,
        name: assigns.workspace.species.scientific_name,
        others: Enum.reject(assigns.workspace.sources, &(&1.source.kind == "oak_compendium"))
      )

    ~H"""
    <div id="on-site" class="flex flex-wrap items-center gap-x-2 gap-y-1">
      On the site: <b :if={@workspace.on_site.source}>{@workspace.on_site.source.name}</b>
      <span :if={!@workspace.on_site.source}>no source yet</span>
      <.link href={~p"/species/#{@name}"} class={Style.cover_link()}>public page</.link>
      <%= if @workspace.on_site.switched do %>
        <form
          :if={@others != []}
          id="switch-back"
          phx-submit="wb:confirm"
          class="inline-flex items-center gap-1.5"
        >
          <input type="hidden" name="what" value="switch" />
          <label for="switch-back-to">switch back to</label>
          <select id="switch-back-to" name="to" class={Style.field()}>
            <option :for={row <- @others} value={row.source_id}>{row.source.name}</option>
          </select>
          <button type="submit" class={Style.button()}>Switch back</button>
        </form>
      <% else %>
        <.link
          href={~p"/species/#{@name}?preview=1"}
          target="_blank"
          id="preview-link"
          class={Style.cover_link()}
        >
          preview with Oak Compendium
        </.link>
        <button
          type="button"
          id="switch-to-oak-compendium"
          phx-click="wb:confirm"
          phx-value-what="switch"
          phx-value-to="oak_compendium"
          class={Style.button()}
        >
          Switch to Oak Compendium
        </button>
      <% end %>
      <p
        :if={match?({:switch, _, _}, @confirm)}
        id="confirm-switch"
        role="alert"
        class="basis-full bg-paper px-2 py-1 text-xs text-ink"
      >
        {elem(@confirm, 2)}
        <button
          type="button"
          phx-click="w:switch"
          phx-value-to={elem(@confirm, 1)}
          class={Style.danger("ml-1")}
        >
          Confirm
        </button>
        <button type="button" phx-click="wb:keep" class={Style.button("ml-1")}>Keep</button>
      </p>
      <TraitEditor.field_error save_error={@save_error} field={:switch} />
    </div>
    """
  end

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
      <h2 class={[Style.title(), "mb-2"]}>Source text</h2>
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
          <select id="add-source-text-source" name="source" class={Style.field()}>
            <option :for={source <- @available} value={source.id}>{source.name}</option>
          </select>
          <button type="submit" class={Style.button("ml-1")}>Add</button>
        <% end %>
        <.link navigate={Paths.sources_path(:new)} id="new-source-link" class="ml-2">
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
        "mb-3 border bg-paper px-2 py-1.5",
        if(@focused, do: "border-ink", else: "border-[#b9a77c]")
      ]}
      data-source-text={@row.source_id}
      data-focused={@focused && "true"}
    >
      <Components.heading title={Components.source_label(@row.source)}>
        <:note>
          <.link navigate={Paths.sources_path(@row.source_id)}>
            the source
          </.link>
        </:note>
      </Components.heading>
      <p :if={@oak_compendium} class="text-xs text-ink-3">
        Oak Compendium's text is written as sections (<OaksWeb.Workbench.Layouts.kbd>w</OaksWeb.Workbench.Layouts.kbd>):
        this is its text from before them, which the public page no longer shows.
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
          class={Style.field("w-full px-2 py-0.5")}
        />
        <TraitEditor.field_error save_error={@save_error} field={error_key(@row, "url")} />
      </form>

      <form id={"text-#{@row.source_id}-preferred-form"} phx-change="w:text" class="mt-1">
        <input type="hidden" name="source" value={@row.source_id} />
        <input type="hidden" name="field" value="is_preferred" />
        <input type="hidden" name="value" value="false" />
        <label class="text-xs">
          <input
            type="checkbox"
            name="value"
            value="true"
            checked={@row.is_preferred}
            class={Style.check()}
          /> preferred: the public page's first tab (one per species)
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
          class={Style.field("w-full px-2 py-0.5")}
        />
        <button type="submit" class={Style.button()}>Save common names</button>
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
              class={Style.danger("ml-1")}
            >
              Delete
            </button>
            <button type="button" phx-click="wb:keep" class={Style.button("ml-1")}>Keep</button>
          </span>
        <% else %>
          <button
            type="button"
            phx-click="wb:confirm"
            phx-value-what="text_delete"
            phx-value-source={@row.source_id}
            class={Style.button()}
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
        class={Style.field("w-full px-2 py-0.5")}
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
