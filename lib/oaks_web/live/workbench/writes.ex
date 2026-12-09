defmodule OaksWeb.Workbench.Writes do
  @moduledoc """
  The one gate every writing event in the workbench passes
  (docs/facts-expansion/workbench-v1-step2.md, section 2), as an
  `on_mount` hook beside `OaksWeb.Workbench.Shell` on the pages that write.

  Every writing event is named `w:<name>`, and `events/0` is the one list
  of them. The gate re-checks `socket.assigns[:current_scope]` (W1) and
  halts with a flash when it isn't an editor's, halts on a `w:` event not
  in the list, and dispatches the rest: the sections' events, and a
  citation into or out of a section (its `target` is `section:<id>`), to
  `OaksWeb.Workbench.Writing`; the trait editor's to
  `OaksWeb.Workbench.TraitEditor`, on a species page only. Each handler
  calls the context with the scope, so the check happens twice, as W1 and
  the contexts each require.

  After a write the page reloads what changed (its `refresh/2`, with
  `:claims` or `:sections`) and the gate broadcasts it on the species' or
  taxon's topic (`topic/1`), so another tab on the same page reloads too. A
  write that saves nothing keeps the reason, by field, in `:save_error`
  for the editor to show under the field.

  The handlers share `cited/2` (what a citation cites, checked to be this
  page's) and `errors/1` (why nothing was saved).
  """

  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView

  require Logger

  alias Oaks.Accounts.Scope
  alias OaksWeb.Params
  alias OaksWeb.Workbench.{TraitEditor, Writing}

  @trait_events ~w(w:term w:term_add w:term_set w:measure w:relative w:stated w:value_remove
                   w:tag_add w:tag_remove w:note w:certainty w:cite w:uncite w:use w:delete_claim
                   w:claim_update w:claim_create w:extract w:check w:check_source)

  @section_events ~w(w:section_add w:section_text w:section_tag_add w:section_tag_remove
                     w:section_agent w:section_move w:section_delete w:section_from_material)

  @events @trait_events ++ @section_events

  @doc "Every writing event's name: the only `w:` events handled."
  @spec events() :: [String.t()]
  def events, do: @events

  @doc "The PubSub topic of a species' or taxon's writes."
  @spec topic({:species | :taxon, integer()}) :: String.t()
  def topic({:species, id}), do: "workbench:species:#{id}"
  def topic({:taxon, id}), do: "workbench:taxon:#{id}"

  def on_mount(:default, _params, _session, socket) do
    {:cont,
     socket
     |> assign(:save_error, %{})
     |> attach_hook(:workbench_writes, :handle_event, &handle_event/3)}
  end

  @doc """
  The gate: `{:halt, socket}` for every `w:` event, written or refused;
  `{:cont, socket}` for anything else.
  """
  def handle_event("w:" <> _ = event, params, socket) do
    cond do
      event not in @events ->
        Logger.warning("workbench: no such writing event #{inspect(event)}")
        {:halt, socket}

      not Scope.editor?(socket.assigns[:current_scope]) ->
        {:halt, put_flash(socket, :error, "Log in to edit: nothing was saved.")}

      true ->
        {:halt, write(event, params, socket)}
    end
  end

  def handle_event(_event, _params, socket), do: {:cont, socket}

  defp write(event, params, socket) do
    case dispatch(event, params, socket) do
      {:ok, socket, changed} ->
        Phoenix.PubSub.broadcast_from(
          Oaks.PubSub,
          self(),
          topic(socket.assigns.workspace.subject),
          {__MODULE__, changed}
        )

        socket
        |> assign(:save_error, %{})
        |> socket.view.refresh(changed)

      {:error, field, message} ->
        assign(socket, :save_error, %{field => message})
    end
  end

  # The sections' events, and a citation whose target is a section, are the
  # writing view's; the rest are the trait editor's, on a species page.
  defp dispatch(event, params, socket) do
    cond do
      event in @section_events or section_target?(params) ->
        with {:ok, socket} <- Writing.handle_write(event, params, socket),
             do: {:ok, socket, :sections}

      match?({:species, _}, socket.assigns.workspace.subject) ->
        with {:ok, socket} <- TraitEditor.handle_write(event, params, socket),
             do: {:ok, socket, :claims}

      true ->
        {:error, :event, "isn't a writing event of this page"}
    end
  end

  defp section_target?(%{"target" => "section:" <> _}), do: true
  defp section_target?(_params), do: false

  # -- What the handlers share --

  @doc """
  What a citation cites, from its params, checked to be on this page: a
  claim of this species, a material on it (whole, or a passage given by
  its quote and where the browser thought it starts) or an observation.
  """
  @spec cited(Phoenix.LiveView.Socket.t(), map()) ::
          {:ok, Oaks.Workbench.Editing.cited()} | {:error, atom(), String.t()}
  def cited(socket, %{"cited" => "claim:" <> id}) do
    socket.assigns.workspace
    |> Map.get(:claims, [])
    |> Enum.find(&(to_string(&1.claim.id) == id))
    |> case do
      nil -> {:error, :cite, "isn't a claim on this species"}
      item -> {:ok, {:claim, item.claim.id}}
    end
  end

  def cited(socket, %{"cited" => "material:" <> id} = params) do
    socket.assigns.workspace.material
    |> Enum.flat_map(&[&1.material | &1.duplicates])
    |> Enum.find(&(to_string(&1.id) == id))
    |> case do
      nil ->
        {:error, :cite, "isn't material on this page"}

      material ->
        case params do
          %{"quote" => quote} when is_binary(quote) and quote != "" ->
            {:ok, {:passage, material.id, quote, Params.int(params["hint"]) || 0}}

          _ ->
            {:ok, {:material, material.id}}
        end
    end
  end

  def cited(_socket, %{"cited" => "observation:" <> n}) do
    case Oaks.Workbench.observation_id(n) do
      nil -> {:error, :cite, "isn't an iNat observation"}
      id -> {:ok, {:observation, id}}
    end
  end

  def cited(_socket, _params), do: {:error, :cite, "names nothing to cite"}

  @doc "Why nothing was saved, as a field and a message for under it."
  @spec errors(term()) :: {:ok, term()} | {:error, atom(), String.t()}
  def errors({:ok, _} = ok), do: ok
  def errors({:error, field, message}) when is_atom(field), do: {:error, field, message}

  def errors({:error, %Ecto.Changeset{} = changeset}) do
    case changeset.errors do
      [{field, error} | _] ->
        {:error, field, "#{field} #{OaksWeb.CoreComponents.translate_error(error)}"}

      [] ->
        {:error, :save, "couldn't be saved"}
    end
  end

  def errors({:error, :not_oak_compendium}),
    do: {:error, :cite, "only Oak Compendium's conclusions and sections cite"}

  def errors({:error, :no_values}), do: {:error, :use, "the claim has no parsed values: cite it"}
  def errors({:error, :unauthorized}), do: {:error, :save, "log in to edit"}
  def errors({:error, reason}), do: {:error, :save, "couldn't be saved (#{inspect(reason)})"}
end
