defmodule OaksWeb.Workbench.TaxonLive do
  @moduledoc """
  `/workbench/taxa` (the genus) and `/workbench/taxa/*path`: a higher taxon's
  workspace. Its main column is the writing view
  (`OaksWeb.Workbench.Writing`): Oak Compendium's sections on the taxon
  (`?s=<id>` opens one), with the taxon's record folded above it and the
  site's text (`content`, still what the site shows) folded below as "on the
  site", both edited there (`OaksWeb.Workbench.TaxonEditor`). Higher taxa get
  sections only: no traits and no fact sheet. Beside it, the sections list,
  the pinboard, and the member taxa ("+ New member taxon") and the species
  placed in it, each opening its workspace; below it, Jeff's material linked
  to the taxon itself, with the Shell's filters (`?m=<key>` finds one item),
  each citable into the open section or added to the taxon's one section, its
  overview; above it, Jeff's observations placed at the taxon
  (`OaksWeb.Workbench.ObservationEditor`), with a field to add one by its
  iNat URL (`OaksWeb.Workbench.ObservationAdd`). The genus' page also
  lists the observations placed nowhere yet (`#unplaced`), each with its
  one-key places, for Jeff to place.

  Writing events (`w:`) pass `OaksWeb.Workbench.Writes`, which calls
  `refresh/2` after each write and broadcasts it on the taxon's topic. A
  rename or a move patches the page, and another tab on the taxon, to its
  new path; a delete sends both to the parent's workspace. A tab open on
  one of its descendants keeps the old path until it reloads.
  """

  use OaksWeb, :live_view

  alias Oaks.Workbench
  alias OaksWeb.Workbench, as: Paths

  alias OaksWeb.Workbench.{
    Components,
    ObservationAdd,
    ObservationEditor,
    Shell,
    Style,
    TaxonEditor,
    TraitEditor,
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
       warning: nil,
       content_editing: false,
       new_taxon: nil,
       picker: nil,
       picker_blurred: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    path = params["path"] || []

    socket =
      case socket.assigns.workspace do
        %{path: ^path} -> socket
        _ -> load(socket, path)
      end

    {:noreply,
     socket
     |> assign(
       writing: true,
       section_id: Paths.section_id(params),
       confirm: nil,
       cite_picker: nil,
       save_error: %{}
     )
     |> Writing.derive()
     |> Shell.find_material(params["m"])
     |> ObservationAdd.from_params(params["add"])}
  end

  defp load(socket, path) do
    case Workbench.taxon_workspace(path) do
      nil ->
        raise OaksWeb.NotFoundError, kind: :taxon, query: List.last(path)

      workspace ->
        if connected?(socket),
          do: Phoenix.PubSub.subscribe(Oaks.PubSub, Writes.topic(workspace.subject))

        socket
        |> assign(
          pins_key: "workbench:pins:taxon:#{workspace.taxon.id}",
          material_keys: Components.material_keys(workspace.material)
        )
        |> assign_record(workspace)
    end
  end

  # What follows the taxon record: the title, the palette's scope and what
  # the taxon block offers.
  defp assign_record(socket, workspace) do
    assign(socket,
      workspace: workspace,
      page_title: "#{workspace.taxon.name} · Workbench",
      palette_scope: if(workspace.path == [], do: :all, else: {:taxon, workspace.taxon}),
      record_options: TaxonEditor.options(workspace.taxon)
    )
  end

  @doc """
  Reloads what a write changes (`Oaks.Workbench.reload/2`: the taxon's
  sections, its material, its observations, or its record) and works out
  the writing view again:
  `OaksWeb.Workbench.Writes` calls it after a write, and the page on
  another tab's. A rename or a move patches the page to the new path; a
  delete leaves for the parent's workspace.
  """
  @spec refresh(Phoenix.LiveView.Socket.t(), :sections | :material | :observations | :record) ::
          Phoenix.LiveView.Socket.t()
  def refresh(socket, changed) when changed in [:sections, :material, :observations] do
    socket
    |> assign(:workspace, Workbench.reload(socket.assigns.workspace, changed))
    |> Writing.derive()
  end

  def refresh(socket, :record) do
    old = socket.assigns.workspace

    case Workbench.reload(old, :record) do
      nil ->
        socket
        |> put_flash(:info, "#{old.taxon.level} #{old.taxon.name} was deleted.")
        |> push_navigate(to: Paths.taxon_path(Enum.drop(old.path, -1)))

      workspace ->
        socket = socket |> assign_record(workspace) |> Writing.derive()

        if workspace.path == old.path,
          do: socket,
          else:
            push_patch(socket,
              to: Paths.taxon_path(workspace.path, section: socket.assigns.section_id)
            )
    end
  end

  @impl true
  def handle_info({Writes, changed}, socket), do: {:noreply, refresh(socket, changed)}

  @impl true
  def handle_event("wb:confirm", %{"what" => "taxon_delete"}, socket) do
    {:noreply,
     assign(socket,
       confirm: :taxon_delete,
       warning: TaxonEditor.delete_warning(socket.assigns.workspace)
     )}
  end

  def handle_event("content_edit", _params, socket),
    do: {:noreply, assign(socket, content_editing: true)}

  def handle_event("content_cancel", _params, socket),
    do: {:noreply, assign(socket, content_editing: false, save_error: %{})}

  # The observations' pickers (`TraitEditor.handle_picker/3`).
  def handle_event("wb:pick_" <> _ = event, params, socket),
    do: {:noreply, TraitEditor.handle_picker(event, params, socket)}

  def handle_event("new_taxon", _params, socket),
    do:
      {:noreply,
       assign(socket, :new_taxon, TaxonEditor.new_options(socket.assigns.workspace.taxon))}

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns, :section_path, &Paths.taxon_path(assigns.workspace.path, section: &1))

    ~H"""
    <div class="flex flex-1 flex-col">
      <header class={["border-b border-ink px-4 pt-2 pb-2.5", Style.cover()]}>
        <p class={["text-[12px]", Style.cover_quiet()]}>
          <span :for={{ancestor, index} <- Enum.with_index(@workspace.ancestors)}>
            <.link
              navigate={Paths.taxon_path(Enum.take(@workspace.path, index))}
              class={Style.cover_link()}
            >
              <Components.taxon_name taxon={ancestor} />
            </.link>
            ›
          </span>
        </p>
        <h1 class={[Style.label(), "mt-1.5 text-lg"]}>
          <Components.taxon_name taxon={@workspace.taxon} />
        </h1>
      </header>

      <div class="grid flex-1 md:grid-cols-[17rem_minmax(0,1fr)]">
        <div class={["border-r py-2", Style.kraft(), Style.seam()]}>
          <Writing.sections_list
            sections={@sections}
            addable={@section_addable}
            open={@section_editor && @section_editor.section.id}
            path={@section_path}
          />
          <div class="mt-3 px-3.75"><Writing.pinboard pins={@pins} /></div>

          <Components.heading title="Member taxa" class="pr-3 pl-3.75">
            <:note>
              {length(@workspace.children)}
              <button
                :if={TaxonEditor.members?(@workspace.taxon) && !@new_taxon}
                type="button"
                phx-click="new_taxon"
                class={Style.button("ml-1")}
              >
                + New member taxon
              </button>
            </:note>
          </Components.heading>
          <TaxonEditor.new_form :if={@new_taxon} options={@new_taxon} save_error={@save_error} />
          <p :if={@workspace.children == []} class="px-3.75 text-ink-3">None.</p>
          <ul>
            <li :for={child <- @workspace.children}>
              <.link
                navigate={Paths.taxon_path(child.path)}
                class={Style.row("flex justify-between gap-2 py-px pr-3 pl-3")}
              >
                <Components.taxon_name taxon={child.taxon} />
                <span class="text-ink-2 tabular-nums">{child.taxon.species_count}</span>
              </.link>
            </li>
          </ul>

          <Components.heading title="Species placed here" class="pr-3 pl-3.75">
            <:note>{length(@workspace.species)}</:note>
          </Components.heading>
          <p :if={@workspace.species == []} class="px-3.75 text-ink-3">None.</p>
          <ul>
            <li :for={species <- @workspace.species}>
              <.link
                navigate={Paths.species_path(species.scientific_name, nil)}
                class={Style.row("block py-px pr-3 pl-3")}
              >
                <Components.sci name={species.scientific_name} />
              </.link>
            </li>
          </ul>
        </div>

        <div class="min-w-0 max-w-4xl px-4 py-3">
          <TaxonEditor.record
            workspace={@workspace}
            options={@record_options}
            save_error={@save_error}
            confirm={@confirm}
            warning={@warning}
          />
          <Writing.section_editor
            :if={@section_editor}
            editor={@section_editor}
            save_error={@save_error}
            confirm={@confirm}
            generation={@section_generation}
          />
          <p :if={!@section_editor} class="text-ink-3">
            No overview yet: <button
              type="button"
              phx-click="w:section_add"
              phx-value-kind="overview"
              class={Style.action()}
            >add it</button>, or add a material item's text to it below ("add to section").
          </p>

          <TaxonEditor.on_the_site
            taxon={@workspace.taxon}
            editing={@content_editing}
            save_error={@save_error}
          />

          <Components.heading title="Observations">
            <:note>{length(@workspace.observations)}</:note>
          </Components.heading>
          <ObservationAdd.add_field obs_add={@obs_add} save_error={@save_error} picker={@picker} />
          <ObservationEditor.observation_list
            id="observations"
            items={@workspace.observations}
            open={@observation_open}
            outline={@workspace.outline}
            picker={@picker}
            save_error={@save_error}
            home={{:taxon, @workspace.path}}
            keys={@material_keys}
            cite={@section_editor != nil}
            empty="No observation is placed at this taxon."
          />
          <%= if @workspace.path == [] do %>
            <Components.heading title="Not placed yet" class="mt-4">
              <:note>{length(@workspace.unplaced)}</:note>
            </Components.heading>
            <ObservationEditor.observation_list
              id="unplaced"
              items={@workspace.unplaced}
              open={@observation_open}
              outline={@workspace.outline}
              picker={@picker}
              save_error={@save_error}
              home={{:taxon, @workspace.path}}
              keys={@material_keys}
              empty="Every observation is placed."
            />
          <% end %>

          <Components.heading title="Material">
            <:note>{length(@workspace.material)}</:note>
          </Components.heading>
          <Components.material_filters filter={@material_filter} />
          <Components.material_list
            id="material-all"
            items={@workspace.material}
            filter={@material_filter}
            set_aside
            limit={@material_limit}
            home={{:taxon, @workspace.path}}
            keys={@material_keys}
            empty="No material is linked to this taxon."
            cite={@section_editor != nil}
            pin
            add_to={:taxon}
          />
        </div>
      </div>
      <Components.cite_picker :if={@cite_picker} picker={@cite_picker} target={@cite_picker.target} />
    </div>
    """
  end
end
