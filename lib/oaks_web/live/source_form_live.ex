defmodule OaksWeb.SourceFormLive do
  @moduledoc """
  LiveView for creating and editing sources.

  Requires authentication — unauthenticated users are redirected
  to the sources list with a flash message.
  """

  use OaksWeb, :live_view

  alias Oaks.Sources
  alias Oaks.Sources.Source

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       source: nil,
       form: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    if socket.assigns[:current_scope] do
      {:noreply, apply_action(socket, socket.assigns.live_action, params)}
    else
      {:noreply,
       socket
       |> put_flash(:error, "You must be authenticated to manage sources.")
       |> push_navigate(to: ~p"/sources")}
    end
  end

  defp apply_action(socket, :new, _params) do
    source = %Source{}
    changeset = Sources.change_source(source)

    socket
    |> assign(
      page_title: "New Source",
      source: source,
      form: to_form(changeset)
    )
  end

  defp apply_action(socket, :edit, %{"id" => id_str}) do
    with {id, ""} <- Integer.parse(id_str),
         %{} = source <- Sources.get_source(id) do
      source = Source.with_authored(source)
      changeset = Sources.change_source(source)

      socket
      |> assign(
        page_title: "Edit #{source.name}",
        source: source,
        form: to_form(changeset)
      )
    else
      nil ->
        socket
        |> put_flash(:error, "Source not found.")
        |> push_navigate(to: ~p"/sources")

      _ ->
        socket
        |> put_flash(:error, "Invalid source ID.")
        |> push_navigate(to: ~p"/sources")
    end
  end

  @impl true
  def handle_event("validate", %{"source" => source_params}, socket) do
    if socket.assigns[:current_scope] do
      changeset =
        socket.assigns.source
        |> Sources.change_source(source_params)
        |> Map.put(:action, :validate)

      {:noreply, assign(socket, form: to_form(changeset))}
    else
      {:noreply, socket}
    end
  end

  def handle_event("save", %{"source" => source_params}, socket) do
    if socket.assigns[:current_scope] do
      save_source(socket, socket.assigns.live_action, source_params)
    else
      {:noreply,
       socket
       |> put_flash(:error, "You must be authenticated to manage sources.")
       |> push_navigate(to: ~p"/sources")}
    end
  end

  defp save_source(socket, :new, source_params) do
    case Sources.create_source(source_params) do
      {:ok, source} ->
        {:noreply,
         socket
         |> put_flash(:info, "Source created.")
         |> push_navigate(to: ~p"/sources/#{source.id}")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp save_source(socket, :edit, source_params) do
    case Sources.update_source(socket.assigns.source, source_params) do
      {:ok, source} ->
        {:noreply,
         socket
         |> put_flash(:info, "Source updated.")
         |> push_navigate(to: ~p"/sources/#{source.id}")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page width="form">
      <div :if={@form == nil} class="py-s7">
        <p class="font-frame text-ink-3">Loading...</p>
      </div>

      <:head :if={@form}>
        <.back navigate={cancel_path(@live_action, @source)}>
          {if @live_action == :new, do: "Back to sources", else: "Back to source"}
        </.back>

        <.header>{@page_title}</.header>
      </:head>

      <div :if={@form}>
        <.form for={@form} id="source-form" phx-change="validate" phx-submit="save">
          <div class="grid grid-cols-1 gap-s7">
            <section>
              <.section_heading>Source Information</.section_heading>
              <div class="grid grid-cols-1 sm:grid-cols-2 gap-x-s4">
                <div class="sm:col-span-2">
                  <.input
                    field={@form[:name]}
                    type="text"
                    label="Name"
                    placeholder="e.g. The Sibley Guide to Trees"
                    phx-debounce="300"
                  />
                </div>
                <div>
                  <.input
                    field={@form[:source_type]}
                    type="select"
                    label="Type"
                    options={source_type_options(@form[:source_type].value)}
                    prompt="Select type..."
                  />
                </div>
                <div>
                  <.input
                    field={@form[:kind]}
                    type="select"
                    label="Kind"
                    options={kind_options()}
                    prompt="Select kind..."
                  />
                </div>
                <div>
                  <.input
                    field={@form[:author]}
                    type="text"
                    label="Author"
                    placeholder="e.g. David Allen Sibley"
                    phx-debounce="300"
                  />
                </div>
                <div>
                  <.input
                    field={@form[:year]}
                    type="number"
                    label="Year"
                    placeholder="e.g. 2009"
                    phx-debounce="300"
                  />
                </div>
                <div>
                  <.input
                    field={@form[:authored]}
                    type="text"
                    label="Authored"
                    placeholder="e.g. 1897, 1897-05 or 1897-05-14"
                    phx-debounce="300"
                  />
                </div>
                <div>
                  <.input
                    field={@form[:isbn]}
                    type="text"
                    label="ISBN"
                    placeholder="e.g. 978-0-375-415197"
                    phx-debounce="300"
                  />
                </div>
                <div>
                  <.input
                    field={@form[:doi]}
                    type="text"
                    label="DOI"
                    phx-debounce="300"
                  />
                </div>
                <div>
                  <.input
                    field={@form[:license]}
                    type="text"
                    label="License"
                    placeholder="e.g. CC BY 4.0"
                    phx-debounce="300"
                  />
                </div>
                <div class="sm:col-span-2">
                  <.input
                    field={@form[:url]}
                    type="text"
                    label="Website URL"
                    placeholder="e.g. https://example.com"
                    phx-debounce="300"
                  />
                </div>
                <div class="sm:col-span-2">
                  <.input
                    field={@form[:license_url]}
                    type="text"
                    label="License URL"
                    phx-debounce="300"
                  />
                </div>
              </div>
            </section>

            <section>
              <.section_heading>Description & Notes</.section_heading>
              <div class="space-y-4">
                <.input
                  field={@form[:description]}
                  type="textarea"
                  label="Description"
                  placeholder="A brief description of this source..."
                  rows="6"
                  phx-debounce="300"
                />
                <.input
                  field={@form[:notes]}
                  type="textarea"
                  label="Notes"
                  placeholder="Internal notes about how this source is used..."
                  rows="3"
                  phx-debounce="300"
                />
              </div>
            </section>

            <div class="flex flex-wrap items-center justify-end gap-s2 pt-s4 border-t border-rule">
              <.button navigate={cancel_path(@live_action, @source)}>Cancel</.button>
              <.button type="submit" variant="primary" phx-disable-with="Saving...">
                {if @live_action == :new, do: "Create source", else: "Save changes"}
              </.button>
            </div>
          </div>
        </.form>
      </div>
    </.page>
    """
  end

  defp cancel_path(:new, _source), do: ~p"/sources"

  defp cancel_path(:edit, source), do: ~p"/sources/#{source.id}"

  @source_types [
    "Book",
    "Website",
    "Journal Article",
    "Personal Observation",
    "Database",
    "Other"
  ]

  # Keeps a stored value selectable when it isn't one of the standard types;
  # otherwise the select falls back to the prompt and saving fails as blank.
  defp source_type_options(current) when is_binary(current) and current != "" do
    if current in @source_types, do: @source_types, else: [current | @source_types]
  end

  defp source_type_options(_current), do: @source_types

  @kind_labels %{
    "book" => "Book",
    "flora" => "Flora",
    "paper" => "Paper",
    "website" => "Website",
    "database" => "Database",
    "inaturalist" => "iNaturalist",
    "dataset" => "Dataset",
    "jeff_research" => "Jeff's research",
    "oak_compendium" => "Oak Compendium",
    "legacy" => "Legacy"
  }

  defp kind_options, do: Enum.map(Source.kinds(), &{Map.fetch!(@kind_labels, &1), &1})
end
