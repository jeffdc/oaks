defmodule OaksWeb.Workbench.MaterialEditor do
  @moduledoc """
  The writes to Jeff's material on a species or taxon page, which
  `OaksWeb.Workbench.Writes` routes here: setting an item aside or back
  (`"w:set_aside"`), with the duplicates folded under it, since the page
  shows them as one item: one among the page's material, or among the
  comments on its observations.
  """

  alias Oaks.Materials
  alias OaksWeb.Workbench.{ObservationEditor, Writes}

  @doc "Handles one of the material's writing events, for the page in `socket`."
  @spec handle_write(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:ok, Phoenix.LiveView.Socket.t()} | {:error, atom(), String.t()}
  def handle_write("w:set_aside", %{"material" => id, "aside" => aside}, socket)
      when aside in ["true", "false"] do
    with {:ok, item} <- item_here(socket, id),
         {:ok, _count} <-
           socket.assigns.current_scope
           |> Materials.set_aside(
             Enum.map([item.material | item.duplicates], & &1.id),
             aside == "true"
           )
           |> Writes.errors() do
      {:ok, socket}
    end
  end

  def handle_write(_event, _params, _socket), do: {:error, :set_aside, "names no material"}

  # The item on this page whose original is the material `id`.
  defp item_here(socket, id) do
    workspace = socket.assigns.workspace
    comments = workspace |> ObservationEditor.on_page() |> Enum.flat_map(& &1.comments)

    case Enum.find(workspace.material ++ comments, &(to_string(&1.material.id) == id)) do
      nil -> {:error, :set_aside, "isn't material on this page"}
      item -> {:ok, item}
    end
  end
end
