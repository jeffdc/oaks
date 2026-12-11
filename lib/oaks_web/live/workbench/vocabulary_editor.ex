defmodule OaksWeb.Workbench.VocabularyEditor do
  @moduledoc """
  Parts and characters in the workbench: the "The part" block, open at the
  top of a species page's part view, and the folded "The character" block
  at the top of its character view, and the handlers of their writing
  events, which `OaksWeb.Workbench.Writes` calls after its scope check.

  A part's name and a character's label save with a button; their keys
  never change. A new character takes a property, a label, a key (which
  follows the label, `Oaks.Vocabulary.derive_key/2`, until edited: the
  page keeps the draft, `draft/3`) and, for a measure, a unit; it goes
  after the part's others. A new sub-part takes a name, which gives its
  key, and the page opens it. Deleting asks inline first and, while anything
  uses the row, names what does instead. Every write goes through
  `Oaks.Vocabulary` with the scope; the page then loads its workspace
  anew, as every species page does on the broadcast.
  """

  use OaksWeb, :html

  alias Oaks.Sections.Kinds
  alias Oaks.Vocabulary
  alias Oaks.Vocabulary.{Character, Part}
  alias Oaks.Workbench.Fields
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Components, TraitEditor, Writes}

  @typedoc "The new character form's state: its fields, and the key the label last gave."
  @type draft :: %{
          property_id: String.t(),
          label: String.t(),
          key: String.t(),
          unit: String.t(),
          derived: String.t()
        }

  # The new character form's fields, as its errors are keyed.
  @new_fields %{
    property_id: :new_character_property,
    label: :new_character_label,
    key: :new_character_key,
    unit: :new_character_unit
  }

  # -- Writing --

  @doc """
  Handles one of the vocabulary's writing events for the species page in
  `socket`, whose scope the gate has checked. Each names its part or
  character by key (`part`, `character`).
  """
  @spec handle_write(String.t(), map(), Phoenix.LiveView.Socket.t()) :: TraitEditor.result()
  def handle_write("w:part_name", %{"part" => key, "name" => name}, socket)
      when is_binary(name) do
    with {:ok, part} <- find(:part, key) do
      socket.assigns.current_scope
      |> Vocabulary.rename_part(part, name)
      |> saved(socket, :part_name)
    end
  end

  def handle_write("w:character_label", %{"character" => key, "label" => label}, socket)
      when is_binary(label) do
    with {:ok, character} <- find(:character, key) do
      socket.assigns.current_scope
      |> Vocabulary.rename_character(character, label)
      |> saved(socket, :character_label)
    end
  end

  def handle_write("w:character_add", %{"part" => key, "new_character" => params}, socket)
      when is_map(params) do
    with {:ok, part} <- find(:part, key) do
      attrs = Map.take(params, ~w(property_id label key unit))

      case Vocabulary.add_character(socket.assigns.current_scope, part, attrs) do
        {:ok, _character} ->
          {:ok, assign(socket, :character_draft, nil)}

        error ->
          # Under the new form's fields, not the blocks' of the same name.
          {:error, field, message} = Writes.errors(error)
          {:error, Map.get(@new_fields, field, :new_character), message}
      end
    end
  end

  def handle_write("w:part_add", %{"part" => key, "name" => name}, socket)
      when is_binary(name) do
    with {:ok, part} <- find(:part, key) do
      case Vocabulary.add_part(socket.assigns.current_scope, part, name) do
        {:ok, new} ->
          species = socket.assigns.workspace.species.scientific_name

          {:ok,
           Phoenix.LiveView.push_patch(socket, to: Paths.species_path(species, {:part, new.key}))}

        error ->
          saved(error, socket, :new_part)
      end
    end
  end

  def handle_write("w:part_delete", %{"part" => key}, socket) do
    with {:ok, part} <- find(:part, key),
         do: delete(&Vocabulary.delete_part/2, part, socket, :part_delete)
  end

  def handle_write("w:character_delete", %{"character" => key}, socket) do
    with {:ok, character} <- find(:character, key),
         do: delete(&Vocabulary.delete_character/2, character, socket, :character_delete)
  end

  def handle_write(_event, _params, _socket), do: {:error, :event, "the event is missing a field"}

  defp find(:part, key) when is_binary(key) do
    case Vocabulary.get_part_by_key(key) do
      nil -> {:error, :part_name, "no part has the key #{key}"}
      part -> {:ok, part}
    end
  end

  defp find(:character, key) when is_binary(key) do
    case Vocabulary.get_character_by_key(key) do
      nil -> {:error, :character_label, "no character has the key #{key}"}
      character -> {:ok, character}
    end
  end

  defp find(type, _key), do: {:error, :event, "names no #{type}"}

  defp saved({:ok, _row}, socket, _field), do: {:ok, socket}

  defp saved(error, _socket, field) do
    {:error, _field, message} = Writes.errors(error)
    {:error, field, message}
  end

  defp delete(delete, row, socket, field) do
    socket = assign(socket, confirm: nil, warning: nil)

    case delete.(socket.assigns.current_scope, row) do
      {:ok, _row} -> {:ok, socket}
      {:error, {:in_use, usage}} -> {:error, field, usage_text(usage)}
      error -> saved(error, socket, field)
    end
  end

  # -- Read models --

  @doc """
  The new character form's state after a change: the label gives the key
  (`Oaks.Vocabulary.derive_key/2`) until the key is edited, and again once
  it is cleared or matches the label's.
  """
  @spec draft(draft() | nil, Part.t(), map()) :: draft()
  def draft(previous, %Part{} = part, params) do
    previous_derived = if previous, do: previous.derived, else: ""
    label = params["label"] || ""
    derived = Vocabulary.derive_key(part.key, label) || ""
    key = params["key"] || ""

    %{
      property_id: params["property_id"] || "",
      label: label,
      key: if(key in ["", previous_derived], do: derived, else: key),
      unit: params["unit"] || "",
      derived: derived
    }
  end

  @doc """
  What still uses the part or character a delete confirm is for, from the
  selected outline row: `nil` when nothing does, or no confirm is open.
  """
  @spec delete_warning(term(), map() | nil) :: String.t() | nil
  def delete_warning(:part_delete, %{chain: chain}),
    do: warning(Vocabulary.part_usage(List.last(chain)))

  def delete_warning(:character_delete, %{type: :character, item: character}),
    do: warning(Vocabulary.character_usage(character))

  def delete_warning(_confirm, _row), do: nil

  defp warning(usage) do
    case usage_items(usage) do
      [] -> nil
      _items -> usage_text(usage)
    end
  end

  # "Still used by 3 characters, 122 material links and the sources' bark
  # text".
  defp usage_text(usage) do
    items = usage_items(usage)

    text =
      case items do
        [one] -> one
        _many -> Enum.join(Enum.drop(items, -1), ", ") <> " and " <> List.last(items)
      end

    "Still used by " <> text
  end

  defp usage_items(usage) do
    Enum.reject(
      [
        Components.count_phrase(Map.get(usage, :children, 0), "child part", "child parts"),
        Components.count_phrase(Map.get(usage, :characters, 0), "character", "characters"),
        Components.count_phrase(Map.get(usage, :claims, 0), "claim", "claims"),
        Components.count_phrase(usage.material, "material link", "material links"),
        fields_text(usage.fields)
      ],
      &is_nil/1
    )
  end

  defp fields_text([]), do: nil

  defp fields_text(fields),
    do: "the sources' #{Enum.map_join(fields, " and ", &Fields.label/1)} text"

  # -- Components --

  @doc """
  The part block: its name and key, a new character, a new sub-part, and
  Delete. Shown open on a part's view, where it is all there is to do;
  folded at the top of a character row that stands for its part.
  """
  attr :part, Part, required: true
  attr :open, :boolean, default: false
  attr :draft, :map, default: nil
  attr :properties, :list, required: true
  attr :save_error, :map, required: true
  attr :confirm, :any, default: nil
  attr :warning, :string, default: nil

  def part_block(%{open: true} = assigns) do
    ~H"""
    <section id="part-block" class="mb-3">
      <.part_fields {assigns} />
    </section>
    """
  end

  def part_block(assigns) do
    ~H"""
    <details id="part-block" class="mb-3" phx-mounted={JS.ignore_attributes(["open"])}>
      <summary class="cursor-pointer text-[11px] uppercase tracking-wider text-ink-3">
        The part
        <span class="normal-case tracking-normal">
          · name, add a character or sub-part, delete
        </span>
      </summary>
      <.part_fields {assigns} />
    </details>
    """
  end

  defp part_fields(assigns) do
    draft = assigns.draft || draft(nil, assigns.part, %{})
    property = Enum.find(assigns.properties, &(to_string(&1.id) == draft.property_id))
    assigns = assign(assigns, draft: draft, measure: property && property.kind == "measure")

    ~H"""
    <Components.heading title="Name" />
    <form id="part-name-form" phx-submit="w:part_name">
      <input type="hidden" name="part" value={@part.key} />
      <input
        id="part-name"
        name="name"
        value={@part.name}
        aria-label="Part name"
        class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
      />
      <TraitEditor.field_error save_error={@save_error} field={:part_name} />
      <p class="text-xs text-ink-3">
        Key <code>{@part.key}</code>
        (it never changes). <button type="submit" class="ml-1 text-pencil">Save</button>
      </p>
    </form>

    <Components.heading title="Add a character" />
    <form id="new-character-form" phx-change="wb:character_draft" phx-submit="w:character_add">
      <input type="hidden" name="part" value={@part.key} />
      <div class="grid grid-cols-[6rem_minmax(0,1fr)] items-baseline gap-x-3 gap-y-1">
        <label for="new-character-property" class="text-ink-3">Property</label>
        <div>
          <select
            id="new-character-property"
            name="new_character[property_id]"
            class="max-w-full border border-ink-3/50 bg-white"
          >
            <option value="">choose a property</option>
            <option
              :for={property <- @properties}
              value={property.id}
              selected={to_string(property.id) == @draft.property_id}
            >
              {property.name} ({property_kind(property)})
            </option>
          </select>
          <TraitEditor.field_error save_error={@save_error} field={:new_character_property} />
        </div>
        <label for="new-character-label" class="text-ink-3">Label</label>
        <div>
          <input
            id="new-character-label"
            name="new_character[label]"
            value={@draft.label}
            phx-debounce="150"
            placeholder={"e.g. #{@part.name} colour"}
            class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
          />
          <TraitEditor.field_error save_error={@save_error} field={:new_character_label} />
        </div>
        <label for="new-character-key" class="text-ink-3">Key</label>
        <div>
          <input
            id="new-character-key"
            name="new_character[key]"
            value={@draft.key}
            phx-debounce="150"
            class="w-full border border-ink-3/50 bg-white px-2 py-0.5 font-mono text-[13px]"
          />
          <TraitEditor.field_error save_error={@save_error} field={:new_character_key} />
        </div>
        <%= if @measure do %>
          <label for="new-character-unit" class="text-ink-3">Unit</label>
          <div>
            <input
              id="new-character-unit"
              name="new_character[unit]"
              value={@draft.unit}
              placeholder="the property's, if blank"
              class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
            />
            <TraitEditor.field_error save_error={@save_error} field={:new_character_unit} />
          </div>
        <% end %>
      </div>
      <p class="text-xs text-ink-3">
        The key follows the label until you edit it, and never changes once added. It goes after the part's other characters.
        <button type="submit" class="ml-1 text-pencil">Add</button>
      </p>
      <TraitEditor.field_error save_error={@save_error} field={:new_character} />
    </form>

    <Components.heading title="Add a sub-part" />
    <form id={"new-part-form-#{@part.key}"} phx-submit="w:part_add">
      <input type="hidden" name="part" value={@part.key} />
      <input
        id="new-part-name"
        name="name"
        aria-label="Sub-part name"
        placeholder="e.g. upper surface"
        class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
      />
      <TraitEditor.field_error save_error={@save_error} field={:new_part} />
      <p class="text-xs text-ink-3">
        Its key is this part's and the name's, <code>{@part.key}.…</code>, and never changes. It goes after this part's other sub-parts, and opens once added.
        <button type="submit" class="ml-1 text-pencil">Add</button>
      </p>
    </form>

    <.delete_row
      what={:part_delete}
      label={"Delete the part #{@part.name}"}
      confirm={@confirm}
      warning={@warning}
      save_error={@save_error}
    >
      <:ask>Delete the part {@part.name} ({@part.key})?</:ask>
      <:button>
        <button
          type="button"
          phx-click="w:part_delete"
          phx-value-part={@part.key}
          class="ml-1 font-semibold underline"
        >
          Delete
        </button>
      </:button>
    </.delete_row>
    """
  end

  @doc """
  The character block, folded at the top of a character's view: its label,
  key and property, and Delete. A character in no section kind but Notes
  (`Oaks.Sections.Kinds.for_trait/1`), a new plant character, is marked on
  its fold, so it gets mapped in `Kinds`.
  """
  attr :character, Character, required: true
  attr :save_error, :map, required: true
  attr :confirm, :any, default: nil
  attr :warning, :string, default: nil

  def character_block(assigns) do
    ~H"""
    <details id="character-block" class="mb-3" phx-mounted={JS.ignore_attributes(["open"])}>
      <summary class="cursor-pointer text-[11px] uppercase tracking-wider text-ink-3">
        The character <span class="normal-case tracking-normal">· label, delete</span>
        <span
          :if={!Kinds.for_trait(@character.key)}
          id="character-unmapped"
          class="normal-case tracking-normal text-ink"
        >
          · in no section kind; only Notes
        </span>
      </summary>

      <Components.heading title="Label" />
      <form id="character-label-form" phx-submit="w:character_label">
        <input type="hidden" name="character" value={@character.key} />
        <input
          id="character-label"
          name="label"
          value={@character.label}
          aria-label="Character label"
          class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
        />
        <TraitEditor.field_error save_error={@save_error} field={:character_label} />
        <p class="text-xs text-ink-3">
          Key <code>{@character.key}</code>
          (it never changes); property {@character.property.name}.
          <button type="submit" class="ml-1 text-pencil">Save</button>
        </p>
      </form>

      <.delete_row
        what={:character_delete}
        label={"Delete the character #{@character.label}"}
        confirm={@confirm}
        warning={@warning}
        save_error={@save_error}
      >
        <:ask>Delete the character {@character.label} ({@character.key})?</:ask>
        <:button>
          <button
            type="button"
            phx-click="w:character_delete"
            phx-value-character={@character.key}
            class="ml-1 font-semibold underline"
          >
            Delete
          </button>
        </:button>
      </.delete_row>
    </details>
    """
  end

  attr :what, :atom, required: true
  attr :label, :string, required: true
  attr :confirm, :any, required: true
  attr :warning, :string, required: true
  attr :save_error, :map, required: true
  slot :ask, required: true
  slot :button, required: true

  # Delete, asking inline first; while anything uses the row, its warning
  # instead, with no Delete.
  defp delete_row(assigns) do
    assigns = assign(assigns, :open, assigns.confirm == assigns.what)

    ~H"""
    <div class="mt-4 border-t border-rule pt-2">
      <p :if={@open} id={"confirm-#{@what}"} role="alert">
        <%= if @warning do %>
          {@warning}: it can't be deleted.
          <button type="button" phx-click="wb:keep" class="ml-1 underline">OK</button>
        <% else %>
          {render_slot(@ask)} {render_slot(@button)}
          <button type="button" phx-click="wb:keep" class="ml-1 underline">Keep</button>
        <% end %>
      </p>
      <button
        :if={!@open}
        type="button"
        phx-click="wb:confirm"
        phx-value-what={@what}
        class="text-pencil"
      >
        {@label}
      </button>
      <TraitEditor.field_error save_error={@save_error} field={@what} />
    </div>
    """
  end

  defp property_kind(%{kind: "measure", unit: unit}) when is_binary(unit), do: "measure, #{unit}"
  defp property_kind(%{kind: kind}), do: kind
end
