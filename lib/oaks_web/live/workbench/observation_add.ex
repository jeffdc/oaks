defmodule OaksWeb.Workbench.ObservationAdd do
  @moduledoc """
  Adding an observation by its iNat URL or number, from any workbench
  page, in a dialog over it (`dialog/1`, in the layout), as an `on_mount`
  hook on every workbench LiveView. The palette opens it, on an iNat URL
  or number not yet stored ("Add iNat N", `start/2`) or on words of "add
  observation" (its field), and so does "+ Add observation" above an
  observation list (`"wb:obs_add_open"`).

  Enter in the field (`"wb:obs_fetch"`) fetches it from iNat once, in the
  background ("fetching…"), unless it is already stored: then it isn't
  fetched, and the dialog says where it is, with a link there, focused;
  one on this page just opens. The preview shows what iNat gave and
  Jeff's comments on it, and the taxon to place it at: iNat's, matched to
  ours, is focused, so Enter (or `1`) adds it there; Jeff's ID, when it
  differs and matches, is `2`; any other is picked (focused when iNat's
  doesn't match), and "add unplaced" adds it placed nowhere. Esc cancels
  (the Shell's escape). Adding is a write, `"w:obs_add"`, through
  `OaksWeb.Workbench.Writes` on every page, which stores the observation
  already fetched (`Oaks.Observations.add_from_inat/3`), then goes to
  where it landed (`OaksWeb.Workbench.observations_path/2`), or, when that
  is this page, opens it here; either way it is open for classifying.

  The state is `:obs_add`: nil (closed), or a map whose `state` is
  `:field`, `:fetching`, `:fetched`, `:failed` or `:stored`, with what was
  typed (`query`).
  """

  use OaksWeb, :html

  import Phoenix.LiveView,
    only: [attach_hook: 4, connected?: 1, push_event: 3, push_navigate: 2, start_async: 3]

  alias Oaks.INaturalist
  alias Oaks.Observations
  alias Oaks.Workbench
  alias Oaks.Workbench.ObservationItems
  alias OaksWeb.SpeciesPhotos.AddPhotos
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{ObservationEditor, Style, TraitEditor, Writes}

  # Where the dialog's errors show (`:save_error`'s key).
  @key "observation-add"

  def on_mount(:default, _params, _session, socket) do
    {:cont,
     socket
     |> assign(:obs_add, nil)
     |> attach_hook(:observation_add, :handle_event, &handle_event/3)
     |> attach_hook(:observation_fetch, :handle_async, &handle_async/3)}
  end

  defp handle_event("wb:obs_add_open", _params, socket), do: {:halt, start(socket, nil)}

  defp handle_event("wb:obs_fetch", %{"url" => input}, socket) when is_binary(input) do
    input = String.trim(input)
    {:halt, fetch(socket, input, Workbench.observation_id(input))}
  end

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  @doc """
  Opens the dialog on its field (nil), or on the observation with this
  iNat number, fetching it, as Enter in its field does.
  """
  @spec start(Phoenix.LiveView.Socket.t(), pos_integer() | nil) :: Phoenix.LiveView.Socket.t()
  def start(socket, nil),
    do: assign(socket, obs_add: %{state: :field, query: ""}, save_error: %{})

  def start(socket, inat_id), do: fetch(socket, to_string(inat_id), inat_id)

  @doc """
  Opens the observation a page's `?open=` names by its iNat number, when
  it is on the page, for classifying, its first field focused: where the
  palette's "Go to iNat N", or an add, lands. Only once connected.
  """
  @spec open_param(Phoenix.LiveView.Socket.t(), String.t() | nil) :: Phoenix.LiveView.Socket.t()
  def open_param(socket, inat_id) when is_binary(inat_id) do
    with true <- connected?(socket),
         %{} = item <- on_page(socket, OaksWeb.Params.int(inat_id)) do
      open_here(socket, item.observation)
    else
      _ -> socket
    end
  end

  def open_param(socket, _inat_id), do: socket

  @doc """
  Opens the dialog a page's `?add=` asks for (`OaksWeb.Workbench.add_observation_path/1`):
  on the observation with that iNat number, fetching it, or on its field
  when the value is empty or no number. Only once connected, so it fetches
  once.
  """
  @spec add_param(Phoenix.LiveView.Socket.t(), String.t() | nil) :: Phoenix.LiveView.Socket.t()
  def add_param(socket, value) when is_binary(value) do
    inat_id =
      case OaksWeb.Params.int(value) do
        n when is_integer(n) and n > 0 -> n
        _ -> nil
      end

    if connected?(socket), do: start(socket, inat_id), else: socket
  end

  def add_param(socket, _value), do: socket

  # The observation with iNat number `inat_id` among this page's, if any.
  defp on_page(socket, inat_id) do
    case socket.assigns[:workspace] do
      %{observations: _} = workspace ->
        Enum.find(ObservationEditor.on_page(workspace), &(&1.observation.inat_id == inat_id))

      _other ->
        nil
    end
  end

  # Opens an observation on this page for classifying, its first field
  # focused (the trait field once it is placed), out of a folded group.
  defp open_here(socket, observation) do
    field = if ObservationItems.placed_at(observation), do: "trait", else: "place"

    socket
    |> assign(obs_add: nil, observation_open: observation.id)
    |> push_event("wb:focus", %{id: "observation-#{observation.id}-#{field}-input"})
  end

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

  # One already stored opens, if it is on this page; else the dialog says
  # where it is.
  defp stored(socket, input, stored) do
    if on_page(socket, stored.inat_id) do
      open_here(socket, stored)
    else
      ref = ObservationItems.refs()[ObservationItems.placed_at(stored)]

      socket
      |> assign(
        obs_add: %{
          state: :stored,
          query: input,
          ref: ref,
          to: Paths.observations_path(ref, stored.inat_id)
        },
        save_error: %{}
      )
      |> push_event("wb:focus", %{id: "observation-add-go"})
    end
  end

  defp handle_async(:observation_fetch, result, socket), do: {:halt, fetched(socket, result)}
  defp handle_async(_name, _result, socket), do: {:cont, socket}

  # The fetch's result, unless Esc cancelled it meanwhile.
  defp fetched(%{assigns: %{obs_add: %{state: :fetching, query: query}}} = socket, result) do
    case result do
      {:ok, {:ok, observation}} ->
        preview = preview(observation, query)

        socket
        |> assign(:obs_add, preview)
        |> push_event("wb:focus", %{
          id:
            if(preview.choices.inat, do: "observation-add-inat", else: "observation-add-subject")
        })

      {:ok, {:error, reason}} ->
        failed(socket, query, reason)

      {:exit, _reason} ->
        failed(socket, query, :exit)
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

  # Added to this page, it opens here; else the page goes where it landed,
  # which opens it.
  defp added(socket, id, placement, picker) do
    socket = if picker, do: TraitEditor.clear_picker(socket, picker), else: socket
    observation = Observations.get_observation(id)

    if lands_here?(socket.assigns[:workspace], placement),
      do: open_here(socket, observation),
      else:
        socket
        |> assign(:obs_add, nil)
        |> push_navigate(
          to: Paths.observations_path(ObservationItems.refs()[placement], observation.inat_id)
        )
  end

  defp lands_here?(%{subject: subject, observations: _} = workspace, placement),
    do: placement == subject or (is_nil(placement) and workspace[:path] == [])

  defp lands_here?(_workspace, _placement), do: false

  # -- The dialog --

  @doc "Opens the add dialog on its field: above an observation list."
  def add_button(assigns) do
    ~H"""
    <p class="mb-1.5">
      <button type="button" phx-click="wb:obs_add_open" data-add-observation class={Style.button()}>
        + Add observation
      </button>
    </p>
    """
  end

  @doc """
  The add dialog: its field, and, once it has fetched one, the preview
  with the taxa to add it at; or where a stored one is.
  """
  attr :obs_add, :map, required: true
  attr :save_error, :map, default: %{}
  attr :picker, :map, default: nil

  def dialog(assigns) do
    assigns = assign(assigns, :state, assigns.obs_add.state)

    ~H"""
    <div
      id="observation-add-dialog"
      class={["fixed inset-0 z-40 flex items-start justify-center px-4 pt-[8vh]", Style.wash()]}
    >
      <div
        id="observation-add"
        class={Style.dialog("max-h-[84vh] w-full max-w-2xl overflow-y-auto p-3")}
        role="dialog"
        aria-label="Add an observation"
        phx-click-away={JS.push("wb:escape")}
      >
        <h3 class={[Style.title(), "mb-1"]}>Add an observation</h3>
        <form
          id="observation-add-form"
          phx-submit="wb:obs_fetch"
          class="flex flex-wrap items-center gap-2"
        >
          <input
            id="observation-add-input"
            name="url"
            value={@obs_add.query}
            autocomplete="off"
            spellcheck="false"
            placeholder="its iNat URL or number, then Enter"
            class={Style.field("w-96 max-w-full px-1.5")}
            phx-mounted={@state in [:field, :failed] && JS.focus()}
          />
          <span :if={@state == :fetching} class="text-ink-3" data-fetching>fetching…</span>
        </form>
        <TraitEditor.field_error save_error={@save_error} field="observation-add" />
        <p :if={@state == :stored} class="mt-1 text-[12.5px]" data-add-note>
          Already have it,
          <%= if @obs_add.ref do %>
            placed at <ObservationEditor.subject_name ref={@obs_add.ref} />:
          <% else %>
            not placed yet:
          <% end %>
          <.link id="observation-add-go" navigate={@obs_add.to} data-go-stored>go to it</.link>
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
              id="observation-add-inat"
              key="1"
              ref={@obs_add.choices.inat}
              values={%{"choice" => "inat"}}
              event="w:obs_add"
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
        </div>
        <p class="mt-1 text-xs text-ink-3">
          {if @state == :fetched and @obs_add.choices.inat,
            do: "Enter or 1 adds at iNat's · ",
            else: ""}{if @state == :fetched and @obs_add.choices.jeff,
            do: "2 at Jeff's ID · ",
            else: ""}Esc closes
        </p>
      </div>
    </div>
    """
  end
end
