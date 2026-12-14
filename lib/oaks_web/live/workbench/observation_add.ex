defmodule OaksWeb.Workbench.ObservationAdd do
  @moduledoc """
  Adding an observation by its iNat URL or number, at the top of a species'
  or taxon's observations, as an `on_mount` hook on those pages, or from
  the palette, whose choice opens the page with `?add=` (`from_params/2`).

  Enter in the field (`"wb:obs_fetch"`) fetches it from iNat once, in the
  background ("fetching…"), unless it is already stored: then it isn't
  fetched, and the field says so and opens it, or says where it is. The
  preview shows what iNat gave and Jeff's comments on it, and the taxon
  to place it at: iNat's, matched to ours, is focused, so Enter (or `1`)
  adds it there; Jeff's ID, when it differs and matches, is `2`; any other
  is picked (focused when iNat's doesn't match), and "add unplaced" adds
  it placed nowhere. Esc cancels (the Shell's escape). Adding is a write,
  `"w:obs_add"`, through `OaksWeb.Workbench.Writes`, which stores the
  observation already fetched (`Oaks.Observations.add_from_inat/3`); an
  observation added to this page opens for classifying.

  The state is `:obs_add`: nil, or a map whose `state` is `:fetching`,
  `:fetched`, `:failed`, `:stored` or `:added`, with what was typed
  (`query`).
  """

  use OaksWeb, :html

  import Phoenix.LiveView, only: [attach_hook: 4, push_event: 3, start_async: 3]

  alias Oaks.INaturalist
  alias Oaks.Observations
  alias Oaks.Workbench
  alias Oaks.Workbench.ObservationItems
  alias OaksWeb.SpeciesPhotos.AddPhotos
  alias OaksWeb.Workbench.{ObservationEditor, Style, TraitEditor, Writes}

  # Where the field's errors show (`:save_error`'s key).
  @key "observation-add"

  def on_mount(:default, _params, _session, socket) do
    {:cont,
     socket
     |> assign(:obs_add, nil)
     |> attach_hook(:observation_add, :handle_event, &handle_event/3)
     |> attach_hook(:observation_fetch, :handle_async, &handle_async/3)}
  end

  defp handle_event("wb:obs_fetch", %{"url" => input}, socket) when is_binary(input) do
    input = String.trim(input)
    {:halt, fetch(socket, input, Workbench.observation_id(input))}
  end

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  @doc """
  Starts on the observation a page's `?add=` names (the palette's), as
  Enter in the field does: an iNat URL or number; `""` goes to the field.
  Only once connected, so it fetches once.
  """
  @spec from_params(Phoenix.LiveView.Socket.t(), String.t() | nil) :: Phoenix.LiveView.Socket.t()
  def from_params(socket, add) when is_binary(add) do
    cond do
      not Phoenix.LiveView.connected?(socket) -> socket
      String.trim(add) == "" -> push_event(socket, "wb:focus", %{id: "observation-add-input"})
      true -> fetch(socket, String.trim(add), Workbench.observation_id(add))
    end
  end

  def from_params(socket, _add), do: socket

  defp fetch(socket, input, nil), do: failed(socket, input, :invalid_input)

  defp fetch(socket, input, inat_id) do
    case Observations.get_by_inat_id(inat_id) do
      nil ->
        socket
        |> assign(obs_add: %{state: :fetching, query: input}, save_error: %{})
        |> start_async(:observation_fetch, fn -> INaturalist.fetch_observation(input) end)

      stored ->
        stored(socket, input, stored)
    end
  end

  # One already stored opens, if it is on this page; else the field says
  # where it is.
  defp stored(socket, input, stored) do
    here =
      Enum.any?(
        ObservationEditor.on_page(socket.assigns.workspace),
        &(&1.observation.id == stored.id)
      )

    ref = ObservationItems.refs()[ObservationItems.placed_at(stored)]

    socket =
      assign(socket,
        obs_add: %{state: :stored, query: input, here: here, ref: ref},
        save_error: %{}
      )

    if here,
      do:
        socket
        |> assign(:observation_open, stored.id)
        |> push_event("wb:focus", %{id: "observation-#{stored.id}"}),
      else: socket
  end

  defp handle_async(:observation_fetch, result, socket), do: {:halt, fetched(socket, result)}
  defp handle_async(_name, _result, socket), do: {:cont, socket}

  # The fetch's result, unless Esc cancelled it meanwhile.
  defp fetched(%{assigns: %{obs_add: %{state: :fetching, query: query}}} = socket, result) do
    case result do
      {:ok, {:ok, observation}} -> assign(socket, :obs_add, preview(observation, query))
      {:ok, {:error, reason}} -> failed(socket, query, reason)
      {:exit, _reason} -> failed(socket, query, :exit)
    end
  end

  defp fetched(socket, _result), do: socket

  defp failed(socket, input, reason),
    do:
      assign(socket,
        obs_add: %{state: :failed, query: input},
        save_error: %{@key => AddPhotos.fetch_error(reason)}
      )

  # What the preview shows of a fetched observation, and the taxa it
  # offers: iNat's, and Jeff's ID where it differs.
  defp preview(observation, query) do
    refs = ObservationItems.refs()
    choices = Observations.placement_choices(observation)
    jeff = Observations.jeff_identification(observation)

    %{
      state: :fetched,
      query: query,
      observation: observation,
      choices: %{
        inat: refs[choices.inat],
        jeff: if(choices.jeff != choices.inat, do: refs[choices.jeff])
      },
      head: %{
        inat_id: observation.id,
        observed_on: observation.observed_on,
        place_guess: observation.place_guess,
        quality_grade: observation.quality_grade,
        inat_taxon_name: observation.taxon_name,
        jeff_taxon_name: jeff && jeff.taxon_name,
        observer_login: observation.observer_login
      },
      annotations: observation.annotations,
      description: observation.description,
      photos: for(p <- observation.photos, p.square_url, do: {p.square_url, p.attribution}),
      remarks: Observations.jeff_remarks(observation)
    }
  end

  # -- Writing --

  @doc """
  Adds the fetched observation (`"w:obs_add"`): at iNat's taxon or Jeff's
  ID (`choice`), placed nowhere (`choice` `"none"`), or at the taxon
  picked.
  """
  @spec handle_write(String.t(), map(), Phoenix.LiveView.Socket.t()) :: TraitEditor.result()
  def handle_write("w:obs_add", params, socket) do
    case socket.assigns[:obs_add] do
      %{state: :fetched} = add ->
        with {:ok, placement} <- placement(socket, add, params),
             {:ok, id} <-
               socket.assigns.current_scope
               |> Observations.add_from_inat(add.observation, placement)
               |> add_errors() do
          {:ok, added(socket, id, placement, params["picker"])}
        end

      _nothing ->
        {:error, @key, "fetch an observation first"}
    end
  end

  def handle_write(_event, _params, _socket), do: {:error, @key, "the event is missing a field"}

  defp placement(_socket, add, %{"choice" => choice}) when choice in ["inat", "jeff"],
    do: ObservationEditor.choice(add.choices, choice, @key)

  defp placement(_socket, _add, %{"choice" => "none"}), do: {:ok, nil}

  defp placement(socket, _add, params),
    do: ObservationEditor.picked(socket, params, "subject", @key)

  defp add_errors({:ok, _id} = ok), do: ok
  defp add_errors({:error, :not_found}), do: {:error, @key, AddPhotos.fetch_error(:not_found)}

  defp add_errors({:error, :unknown_placement}),
    do: {:error, @key, "that taxon isn't one of ours"}

  defp add_errors(error), do: error |> Writes.errors() |> Writes.keyed(@key)

  # Added to this page, it opens for classifying, its first field focused;
  # added elsewhere, the field says where.
  defp added(socket, id, placement, picker) do
    workspace = socket.assigns.workspace
    socket = if picker, do: TraitEditor.clear_picker(socket, picker), else: socket

    if placement == workspace.subject or (is_nil(placement) and workspace[:path] == []),
      do:
        socket
        |> assign(obs_add: nil, observation_open: id)
        |> push_event("wb:focus", %{id: "observation-#{id}-trait-input"}),
      else:
        assign(socket, :obs_add, %{
          state: :added,
          query: "",
          ref: ObservationItems.refs()[placement]
        })
  end

  # -- The field --

  @doc """
  The "Add observation" field and, once it has fetched one, the preview
  with the taxa to add it at.
  """
  attr :obs_add, :map, default: nil
  attr :save_error, :map, required: true
  attr :picker, :map, default: nil

  def add_field(assigns) do
    assigns = assign(assigns, :state, assigns.obs_add && assigns.obs_add.state)

    ~H"""
    <div id="observation-add" class="mb-2">
      <form
        id="observation-add-form"
        phx-submit="wb:obs_fetch"
        class="flex flex-wrap items-center gap-2"
      >
        <input
          id="observation-add-input"
          name="url"
          value={@obs_add && @obs_add.query}
          autocomplete="off"
          spellcheck="false"
          placeholder="Add observation: its iNat URL or number, then Enter"
          class={Style.field("w-96 max-w-full px-1.5")}
        />
        <span :if={@state == :fetching} class="text-ink-3" data-fetching>fetching…</span>
      </form>
      <TraitEditor.field_error save_error={@save_error} field="observation-add" />
      <p :if={@state == :stored} class="mt-0.5 text-[12.5px]" data-add-note>
        Already have it:
        <%= cond do %>
          <% @obs_add.here -> %>
            opened below.
          <% @obs_add.ref -> %>
            placed at <ObservationEditor.subject ref={@obs_add.ref} />.
          <% true -> %>
            not placed yet, <.link navigate={OaksWeb.Workbench.taxon_path([]) <> "#unplaced"}>with the others</.link>.
        <% end %>
      </p>
      <p :if={@state == :added} class="mt-0.5 text-[12.5px]" data-add-note>
        Added,
        <%= if @obs_add.ref do %>
          placed at <ObservationEditor.subject ref={@obs_add.ref} />.
        <% else %>
          not placed, <.link navigate={OaksWeb.Workbench.taxon_path([]) <> "#unplaced"}>with the others</.link>.
        <% end %>
      </p>
      <div :if={@state == :fetched} id="observation-add-preview" class={Style.slip("mt-1")}>
        <ObservationEditor.head observation={@obs_add.head} />
        <ObservationEditor.about
          annotations={@obs_add.annotations}
          description={@obs_add.description}
        />
        <ObservationEditor.photos inat_id={@obs_add.head.inat_id} photos={@obs_add.photos} />
        <div :if={@obs_add.remarks != []} class="mt-1">
          <p class={Style.slip_head()}>Jeff's comments · {length(@obs_add.remarks)}</p>
          <p :for={remark <- @obs_add.remarks} class="mt-0.5 whitespace-pre-wrap">{remark.body}</p>
        </div>
        <p class="mt-1 text-[12px]">
          <ObservationEditor.choice_button
            :if={@obs_add.choices.inat}
            key="1"
            ref={@obs_add.choices.inat}
            values={%{"choice" => "inat"}}
            event="w:obs_add"
            phx-mounted={JS.focus()}
            label="Add at iNat's"
          />
          <span :if={!@obs_add.choices.inat} class="text-ink-2">
            iNat's taxon isn't one of ours: pick one.
          </span>
          <ObservationEditor.choice_button
            :if={@obs_add.choices.jeff}
            key="2"
            ref={@obs_add.choices.jeff}
            values={%{"choice" => "jeff"}}
            event="w:obs_add"
            label="Add at Jeff's ID"
          />
          <button
            type="button"
            phx-click="w:obs_add"
            phx-value-choice="none"
            class={["ml-1", Style.action()]}
          >
            add unplaced
          </button>
        </p>
        <ObservationEditor.picker_form
          id="observation-add-subject"
          kind="subject"
          event="w:obs_add"
          noun="taxon"
          placeholder="or add at: a species or taxon"
          picker={@picker}
          first={!@obs_add.choices.inat}
        />
        <p class="mt-0.5 text-xs text-ink-3">
          {if @obs_add.choices.inat, do: "Enter or 1 adds at iNat's · ", else: ""}{if @obs_add.choices.jeff,
            do: "2 at Jeff's ID · ",
            else: ""}Esc cancels
        </p>
      </div>
    </div>
    """
  end
end
