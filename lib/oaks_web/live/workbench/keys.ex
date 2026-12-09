defmodule OaksWeb.Workbench.Keys do
  @moduledoc """
  The workbench's keys: one table that the `WorkbenchKeys` hook
  (assets/js/app.js) acts on and the `?` list shows, so the two never
  disagree.

  Page keys act outside a text field with no ⌘, Ctrl or Alt held (the
  browser keeps ⌘K); palette keys act in the palette's field. Letter keys
  match lowercase only, so their shifted forms stay free for later
  commands; `S` keeps both cases. The server decides whether a key applies:
  with no editor open, the trait editor's keys do nothing. `match`
  holds the `KeyboardEvent.key` values (`Shift+Enter` for Enter with
  Shift) and `action` what the hook does.
  """

  @table [
    %{
      in: :page,
      keys: ["S"],
      match: ["s", "S"],
      action: "palette",
      does: "Go to or look up (the palette)"
    },
    %{in: :page, keys: ["?"], match: ["?"], action: "keys", does: "Show or hide this list"},
    %{
      in: :page,
      keys: ["↓", "j"],
      match: ["ArrowDown", "j"],
      action: "next",
      does: "Select the next row in the navigator"
    },
    %{
      in: :page,
      keys: ["↑", "k"],
      match: ["ArrowUp", "k"],
      action: "prev",
      does: "Select the previous row in the navigator"
    },
    %{
      in: :page,
      keys: ["Enter"],
      match: ["Enter"],
      action: "select",
      does: "Select the focused navigator row"
    },
    %{
      in: :page,
      keys: ["f"],
      match: ["f"],
      action: "filter",
      does: "Show the next traits filter: has data, all, empty"
    },
    %{
      in: :page,
      keys: ["c"],
      match: ["c"],
      action: "cite",
      does:
        "Trait editor: cite the selected passage, else the focused claim or material, into the conclusion"
    },
    %{
      in: :page,
      keys: ["u"],
      match: ["u"],
      action: "use",
      does: "Trait editor: use the focused source claim's values (and cite it)"
    },
    %{
      in: :page,
      keys: ["e"],
      match: ["e"],
      action: "edit",
      does: "Trait editor: go to its first field (the value)"
    },
    %{
      in: :page,
      keys: ["#"],
      match: ["#"],
      action: "tag",
      does: "Trait editor: go to the tag field of the focused value"
    },
    %{
      in: :page,
      keys: ["@"],
      match: ["@"],
      action: "cite_picker",
      does: "Trait editor: open the cite picker"
    },
    %{
      in: :page,
      keys: ["Esc"],
      match: ["Escape"],
      action: "escape",
      does:
        "Leave a field; close the palette, the cite picker or this list; keep on a confirm; or clear the selection"
    },
    %{in: :palette, keys: ["↓"], match: ["ArrowDown"], action: "down", does: "Next result"},
    %{in: :palette, keys: ["↑"], match: ["ArrowUp"], action: "up", does: "Previous result"},
    %{in: :palette, keys: ["Enter"], match: ["Enter"], action: "choose", does: "Go there"},
    %{
      in: :palette,
      keys: ["⇧ Enter"],
      match: ["Shift+Enter"],
      action: "peek",
      does: "Show it in the context panel, staying where you are"
    },
    %{in: :palette, keys: ["Esc"], match: ["Escape"], action: "escape", does: "Close the palette"}
  ]

  @doc "The table: every key, where it acts, what the hook does and what the list says."
  @spec table() :: [map()]
  def table, do: @table

  @doc "The rows the `?` list shows for `where` (`:page` or `:palette`)."
  @spec listed(:page | :palette) :: [map()]
  def listed(where), do: Enum.filter(@table, &(&1.in == where))

  @doc """
  The hook's map, as JSON for its element's `data-keys`: for each of
  `page` and `palette`, each matched key to its action.
  """
  @spec json() :: String.t()
  def json do
    @table
    |> Enum.group_by(& &1.in)
    |> Map.new(fn {where, rows} ->
      {where, Map.new(for row <- rows, key <- row.match, do: {key, row.action})}
    end)
    |> Jason.encode!()
  end
end
