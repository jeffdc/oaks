defmodule OaksWeb.Workbench.SpeciesEditor do
  @moduledoc """
  The species record in the workbench (docs/facts-expansion/
  workbench-editing-step1.md, section 1): the Names & status entry's
  editor, the new species form on the workbench index, and the handlers of
  their writing events, which `OaksWeb.Workbench.Writes` calls after its
  scope check.

  The fields that change together save with a button: the name with the
  hybrid flag and the parents (a rename keeps the old name as a synonym),
  the synonyms, and the external links, each list replaced whole. The
  author, conservation status and placement save as they change. Every
  write goes through `Oaks.Species` with the scope, and a parent that a
  claim's relative value names can't change (`Species.update_species/3`).
  Deleting asks inline first, naming what goes with the species or why it
  can't go.
  """

  use OaksWeb, :html

  alias Oaks.Images
  alias Oaks.Species
  alias Oaks.Species.Species, as: SpeciesSchema
  alias OaksWeb.TaxonomyOptions
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Components, TraitEditor, Writes}

  @fields ~w(author conservation_status taxon_id)

  @typedoc "What a handler returns: the socket, or the field and why nothing was saved."
  @type result :: {:ok, Phoenix.LiveView.Socket.t()} | {:error, atom(), String.t()}

  # -- Writing --

  @doc """
  Handles one of the record's writing events for the species page in
  `socket` (or, for `w:species_create`, the workbench index), whose scope
  the gate has checked.
  """
  @spec handle_write(String.t(), map(), Phoenix.LiveView.Socket.t()) :: result()
  def handle_write("w:species_name", %{"species" => params}, socket),
    do: update(socket, Map.take(params, ~w(scientific_name is_hybrid parent1_name parent2_name)))

  def handle_write("w:species_field", %{"field" => field} = params, socket)
      when field in @fields,
      do: update(socket, %{field => params["value"] || ""})

  def handle_write("w:synonyms", %{"synonyms" => text}, socket),
    do: update(socket, %{"synonyms" => text})

  def handle_write("w:links", params, socket),
    do: update(socket, %{"external_links" => links(params["links"] || %{})})

  def handle_write("w:species_delete", _params, socket) do
    socket = Phoenix.Component.assign(socket, confirm: nil, warning: nil)

    socket.assigns.current_scope
    |> Species.delete_species(socket.assigns.workspace.species)
    |> case do
      {:ok, _species} -> {:ok, socket}
      {:error, changeset} -> {:error, :delete, delete_reasons(changeset)}
    end
  end

  def handle_write("w:species_create", %{"species" => params}, socket) do
    attrs = Map.take(params, ~w(scientific_name is_hybrid taxon_id parent1_name parent2_name))

    case Species.create_species(socket.assigns.current_scope, attrs) do
      {:ok, species} ->
        path = Paths.species_path(species.scientific_name, {:entry, "names"})
        {:ok, Phoenix.LiveView.push_navigate(socket, to: path)}

      error ->
        Writes.errors(error)
    end
  end

  def handle_write(_event, _params, _socket), do: {:error, :event, "the event is missing a field"}

  defp update(socket, attrs) do
    socket.assigns.current_scope
    |> Species.update_species(socket.assigns.workspace.species, attrs)
    |> case do
      {:ok, _species} -> {:ok, socket}
      {:error, %Ecto.Changeset{} = changeset} -> link_errors(changeset)
      error -> Writes.errors(error)
    end
  end

  # The links form's rows, in order: those marked remove, and empty ones,
  # are left out.
  defp links(rows) when is_map(rows) do
    rows
    |> Enum.sort_by(fn {i, _row} -> OaksWeb.Params.int(i) || 0 end)
    |> Enum.map(fn {_i, row} -> row end)
    |> Enum.reject(&(&1["remove"] == "true" or blank_link?(&1)))
    |> Enum.map(&Map.take(&1, ~w(name url source)))
  end

  defp links(_rows), do: []

  defp blank_link?(row), do: Enum.all?(~w(name url source), &(String.trim(row[&1] || "") == ""))

  # A link's errors are on its row, inside the embed: named by its place in
  # the list (the links it replaces are left out). Any other error is the
  # changeset's own.
  defp link_errors(changeset) do
    rows =
      for row <- Ecto.Changeset.get_change(changeset, :external_links, []),
          row.action != :replace,
          do: row

    case changeset.errors == [] and Enum.find_index(rows, &(not &1.valid?)) do
      i when is_integer(i) ->
        {:error, _field, message} = Writes.errors({:error, Enum.at(rows, i)})
        {:error, :external_links, "link #{i + 1}: #{message}"}

      _ ->
        Writes.errors({:error, changeset})
    end
  end

  defp delete_reasons(changeset) do
    case base_errors(changeset) do
      [] -> "couldn't be deleted"
      reasons -> "it " <> Enum.join(reasons, ", and it ")
    end
  end

  # Why a species can't be deleted (`Species.delete_changeset/1`).
  defp base_errors(changeset), do: for({:base, {message, _}} <- changeset.errors, do: message)

  # -- Read models --

  @doc """
  What the record's editor and the new species form offer: every taxon for
  the placement (the genus by default), and every species name for the
  parents.
  """
  @spec options() :: %{
          placements: [{String.t(), integer()}],
          names: [String.t()],
          genus_id: integer() | nil
        }
  def options do
    %{
      placements: TaxonomyOptions.all(),
      names: Species.scientific_names(),
      genus_id: with(%{id: id} <- Oaks.Taxonomy.get_genus(), do: id)
    }
  end

  @doc """
  What deleting the species takes with it (its photos, source rows and
  synonyms), or why it can't go (`Species.delete_changeset/1`).
  """
  @spec delete_warning(map()) :: map()
  def delete_warning(workspace) do
    species = workspace.species

    %{
      photos: species |> Images.count_by_status() |> Map.values() |> Enum.sum(),
      rows: length(workspace.sources),
      synonyms: length(workspace.synonyms),
      reasons: species |> Species.delete_changeset() |> base_errors()
    }
  end

  # -- Components --

  @doc """
  The Names & status entry's editor: the name and parentage, author,
  status, placement, synonyms, external links, the common names by source
  (written in the source text entry), and Delete.
  """
  attr :workspace, :map, required: true
  attr :options, :map, required: true
  attr :save_error, :map, required: true
  attr :confirm, :any, default: nil
  attr :warning, :map, default: nil

  def record(assigns) do
    species = assigns.workspace.species

    assigns =
      assign(assigns,
        species: species,
        links: Enum.with_index((species.external_links || []) ++ [%Oaks.Links{}])
      )

    ~H"""
    <div id="species-record">
      <h2 class="mb-2 text-base font-semibold">Names &amp; status</h2>

      <Components.heading title="Name and parentage" />
      <.name_form
        id="species-name"
        event="w:species_name"
        species={@species}
        names={@options.names}
        save_error={@save_error}
        button="Save"
      >
        <p class="col-span-2 text-xs text-ink-3">Renaming keeps the old name as a synonym.</p>
      </.name_form>

      <Components.heading title="Status" />
      <div class="grid grid-cols-[9rem_minmax(0,1fr)] items-baseline gap-x-3 gap-y-1">
        <label for="species-author" class="text-ink-3">Author</label>
        <form id="species-author-form" phx-change="w:species_field" phx-submit="w:species_field">
          <input type="hidden" name="field" value="author" />
          <input
            id="species-author"
            name="value"
            value={@species.author}
            phx-debounce={TraitEditor.debounce()}
            class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
          />
          <TraitEditor.field_error save_error={@save_error} field={:author} />
        </form>
        <label for="species-status" class="text-ink-3">Conservation status</label>
        <form id="species-status-form" phx-change="w:species_field">
          <input type="hidden" name="field" value="conservation_status" />
          <select id="species-status" name="value" class="border border-ink-3/50 bg-white">
            <option value="" selected={!@species.conservation_status}>none recorded</option>
            <option
              :for={code <- SpeciesSchema.conservation_statuses()}
              value={code}
              selected={@species.conservation_status == code}
            >
              {iucn_category(code)} ({code})
            </option>
          </select>
          <TraitEditor.field_error save_error={@save_error} field={:conservation_status} />
        </form>
        <label for="species-placement" class="text-ink-3">Placement</label>
        <form id="species-placement-form" phx-change="w:species_field">
          <input type="hidden" name="field" value="taxon_id" />
          <.placement_select
            id="species-placement"
            name="value"
            placements={@options.placements}
            selected={@species.taxon_id}
          />
          <TraitEditor.field_error save_error={@save_error} field={:taxon_id} />
        </form>
      </div>

      <Components.heading title="Synonyms" />
      <form id="species-synonyms" phx-submit="w:synonyms">
        <textarea
          name="synonyms"
          rows="2"
          class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
        >{Species.synonyms_text(@species)}</textarea>
        <p class="text-xs text-ink-3">
          Names separated by commas, or a JSON array, in order.
          <button type="submit" class="ml-1 text-pencil">Save synonyms</button>
        </p>
        <TraitEditor.field_error save_error={@save_error} field={:synonyms} />
      </form>

      <Components.heading title="External links" />
      <form id="species-links" phx-submit="w:links">
        <table class="w-full">
          <thead class="text-left text-xs text-ink-3">
            <tr>
              <th class="font-normal">Name</th>
              <th class="font-normal">URL</th>
              <th class="font-normal">Source</th>
              <th class="font-normal">Remove</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={{link, i} <- @links} data-link={i}>
              <td>
                <input
                  name={"links[#{i}][name]"}
                  value={link.name}
                  class="w-full border border-ink-3/50 bg-white px-1"
                />
              </td>
              <td>
                <input
                  name={"links[#{i}][url]"}
                  value={link.url}
                  class="w-full border border-ink-3/50 bg-white px-1"
                />
              </td>
              <td>
                <input
                  name={"links[#{i}][source]"}
                  value={link.source}
                  class="w-24 border border-ink-3/50 bg-white px-1"
                />
              </td>
              <td class="text-center">
                <input
                  :if={link.url}
                  type="checkbox"
                  name={"links[#{i}][remove]"}
                  value="true"
                  aria-label={"Remove #{link.name}"}
                />
              </td>
            </tr>
          </tbody>
        </table>
        <p class="text-xs text-ink-3">
          The last row adds a link. <button type="submit" class="ml-1 text-pencil">Save links</button>
        </p>
        <TraitEditor.field_error save_error={@save_error} field={:external_links} />
      </form>

      <Components.heading title="Common names" />
      <dl class="grid grid-cols-[9rem_minmax(0,1fr)] gap-x-3 gap-y-1">
        <%= for row <- @workspace.sources do %>
          <dt class="text-ink-3">{Components.source_label(row.source)}</dt>
          <dd>
            {@workspace.common_names |> Map.get(row.source_id, []) |> Enum.join(", ")}
            <.link
              patch={Paths.text_path(@species.scientific_name, row.source_id)}
              class="ml-1 text-pencil"
            >
              edit
            </.link>
          </dd>
        <% end %>
      </dl>
      <p :if={@workspace.sources == []} class="text-ink-3">No source has data on it.</p>

      <div class="mt-4 border-t border-rule pt-2">
        <.delete_confirm :if={@confirm == :species_delete} warning={@warning} species={@species} />
        <button
          :if={@confirm != :species_delete}
          type="button"
          phx-click="wb:confirm"
          phx-value-what="species_delete"
          class="text-pencil"
        >
          Delete this {if @species.is_hybrid, do: "hybrid", else: "species"}
        </button>
        <TraitEditor.field_error save_error={@save_error} field={:delete} />
      </div>
    </div>
    """
  end

  @doc """
  The new species form, on the workbench index: name, hybrid, placement
  and, for a hybrid, its parents. The rest is filled in on its page.
  """
  attr :options, :map, required: true
  attr :save_error, :map, required: true

  def new_form(assigns) do
    ~H"""
    <section id="new-species" class="mb-4 border border-rule bg-white px-3 py-2">
      <Components.heading title="New species" />
      <.name_form
        id="new-species-form"
        event="w:species_create"
        species={%Oaks.Species.Species{taxon_id: @options.genus_id}}
        names={@options.names}
        save_error={@save_error}
        button="Create"
      >
        <label class="text-ink-3" for="new-species-placement">Placement</label>
        <div>
          <.placement_select
            id="new-species-placement"
            name="species[taxon_id]"
            placements={@options.placements}
            selected={@options.genus_id}
          />
          <TraitEditor.field_error save_error={@save_error} field={:taxon_id} />
        </div>
      </.name_form>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :event, :string, required: true
  attr :species, :map, required: true
  attr :names, :list, required: true
  attr :save_error, :map, required: true
  attr :button, :string, required: true
  slot :inner_block

  defp name_form(assigns) do
    ~H"""
    <form id={@id} phx-submit={@event}>
      <div class="grid grid-cols-[9rem_minmax(0,1fr)] items-baseline gap-x-3 gap-y-1">
        <label for={"#{@id}-name"} class="text-ink-3">Scientific name</label>
        <div>
          <input
            id={"#{@id}-name"}
            name="species[scientific_name]"
            value={@species.scientific_name}
            placeholder="e.g. alba"
            class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
          />
          <TraitEditor.field_error save_error={@save_error} field={:scientific_name} />
        </div>
        <label for={"#{@id}-hybrid"} class="text-ink-3">Hybrid</label>
        <div>
          <input type="hidden" name="species[is_hybrid]" value="false" />
          <input
            id={"#{@id}-hybrid"}
            type="checkbox"
            name="species[is_hybrid]"
            value="true"
            checked={@species.is_hybrid}
          />
          <TraitEditor.field_error save_error={@save_error} field={:is_hybrid} />
        </div>
        <%= for {field, label, parent} <- [{:parent1_name, "Parent 1", @species.parent1}, {:parent2_name, "Parent 2", @species.parent2}] do %>
          <label for={"#{@id}-#{field}"} class="text-ink-3">{label}</label>
          <div>
            <input
              id={"#{@id}-#{field}"}
              name={"species[#{field}]"}
              value={parent_name(parent)}
              list={"#{@id}-names"}
              placeholder="a hybrid's parent"
              class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
            />
            <TraitEditor.field_error save_error={@save_error} field={field} />
          </div>
        <% end %>
        {render_slot(@inner_block)}
      </div>
      <datalist id={"#{@id}-names"}>
        <option :for={name <- @names} value={name} />
      </datalist>
      <button type="submit" class="mt-1 text-pencil">{@button}</button>
    </form>
    """
  end

  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :placements, :list, required: true
  attr :selected, :any, default: nil

  defp placement_select(assigns) do
    ~H"""
    <select id={@id} name={@name} class="max-w-full border border-ink-3/50 bg-white">
      <option :for={{label, id} <- @placements} value={id} selected={id == @selected}>
        {label}
      </option>
    </select>
    """
  end

  attr :warning, :map, required: true
  attr :species, :map, required: true

  defp delete_confirm(assigns) do
    ~H"""
    <p id="confirm-species-delete" role="alert">
      <%= if @warning.reasons == [] do %>
        Delete <Components.sci name={@species.scientific_name} />, {goes_with(@warning)}?
        <button
          type="button"
          phx-click="w:species_delete"
          class="ml-1 font-semibold underline"
        >
          Delete
        </button>
        <button type="button" phx-click="wb:keep" class="ml-1 underline">Keep</button>
      <% else %>
        It can't be deleted: it {Enum.join(@warning.reasons, ", and it ")}.
        <button type="button" phx-click="wb:keep" class="ml-1 underline">OK</button>
      <% end %>
    </p>
    """
  end

  defp goes_with(%{photos: photos, rows: rows, synonyms: synonyms}) do
    parts =
      [
        Components.count_phrase(photos, "photo", "photos"),
        Components.count_phrase(rows, "source's data", "sources' data"),
        Components.count_phrase(synonyms, "synonym", "synonyms")
      ]
      |> Enum.reject(&is_nil/1)

    case parts do
      [] -> "which has nothing else on it"
      parts -> "with its " <> Enum.join(parts, ", ")
    end
  end

  defp parent_name(%Oaks.Species.Species{scientific_name: name}), do: name
  defp parent_name(_parent), do: nil
end
