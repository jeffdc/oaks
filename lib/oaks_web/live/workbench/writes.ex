defmodule OaksWeb.Workbench.Writes do
  @moduledoc """
  The one gate every writing event in the workbench passes
  (docs/facts-expansion/workbench-v1-step2.md, section 2), as an
  `on_mount` hook beside `OaksWeb.Workbench.Shell` on the pages that write.

  Every writing event is named `w:<name>`, and `events/0` is the one list
  of them. The gate re-checks `socket.assigns[:current_scope]` (W1) and
  halts with a flash when it isn't an editor's, halts on a `w:` event not
  in the list, and dispatches the rest to `OaksWeb.Workbench.TraitEditor`.
  Each handler calls the context with the scope, so the check happens
  twice, as W1 and the contexts each require.

  After a write the page reloads what changed (its `refresh/1`) and the
  gate broadcasts on the species' topic (`topic/1`), so another tab on the
  same species reloads too. A write that saves nothing keeps the reason,
  by field, in `:save_error` for the editor to show under the field.
  """

  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView

  require Logger

  alias Oaks.Accounts.Scope
  alias OaksWeb.Workbench.TraitEditor

  @events ~w(w:term w:term_add w:term_set w:measure w:relative w:stated w:value_remove
             w:tag_add w:tag_remove w:note w:certainty w:cite w:uncite w:use w:delete_claim
             w:claim_update w:claim_create w:extract)

  @doc "Every writing event's name: the only `w:` events handled."
  @spec events() :: [String.t()]
  def events, do: @events

  @doc "The PubSub topic of a species' writes."
  @spec topic(integer()) :: String.t()
  def topic(species_id), do: "workbench:species:#{species_id}"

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
    case TraitEditor.handle_write(event, params, socket) do
      {:ok, socket} ->
        species_id = socket.assigns.workspace.species.id

        Phoenix.PubSub.broadcast_from(
          Oaks.PubSub,
          self(),
          topic(species_id),
          {__MODULE__, :claims}
        )

        socket
        |> assign(:save_error, %{})
        |> socket.view.refresh()

      {:error, field, message} ->
        assign(socket, :save_error, %{field => message})
    end
  end
end
