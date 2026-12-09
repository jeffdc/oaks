defmodule OaksWeb.WorkbenchWrites do
  @moduledoc """
  Forged writing events for workbench pages (W1;
  docs/facts-expansion/workbench-v1-step2.md, sections 1 and 7).

  A workbench page can't be mounted logged out, so a forged event can't be
  sent through a view: `forge/3` calls the writing gate
  (`OaksWeb.Workbench.Writes`) directly, with a socket whose scope is the
  one given (nil by default), as a forged event from a page whose session
  had ended would arrive. Every writing handler's tests use it.
  """

  alias OaksWeb.Workbench.Writes

  @doc """
  Sends `event` with `params` through the writing gate, on a socket with
  `assigns` (`current_scope: nil` unless given). Returns the gate's
  `{:halt, socket}` or `{:cont, socket}`.
  """
  @spec forge(String.t(), map(), map()) :: {:halt | :cont, Phoenix.LiveView.Socket.t()}
  def forge(event, params, assigns \\ %{}) do
    socket = %Phoenix.LiveView.Socket{
      assigns: Map.merge(%{__changed__: %{}, flash: %{}, current_scope: nil}, assigns)
    }

    Writes.handle_event(event, params, socket)
  end
end
