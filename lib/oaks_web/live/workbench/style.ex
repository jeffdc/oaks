defmodule OaksWeb.Workbench.Style do
  @moduledoc """
  The workbench's look, in one place: each function returns the Tailwind
  classes for one kind of thing (a field, a button, a slip, a pane's
  ground), so every page draws them alike. The workbench keeps the public
  site's ink, paper, ochre and pencil and its Archivo, and adds a herbarium
  folder's materials: the species head is the folder cover in slate, the
  navigator kraft, the side pane a darker stock, and each source's claim a
  slip on it. Colour marks the frame and where you are; states stay drawn
  marks. Corners are square everywhere.

  The extra colours live here only, as arbitrary values, since the
  workbench is outside the design system and `app.css` may not grow.
  """

  @doc "The species head: the folder cover."
  def cover, do: "bg-[#2f4f6b] text-paper"

  @doc "A link on the cover."
  def cover_link, do: "text-[#d2e0ee]"

  @doc "Quiet text on the cover."
  def cover_quiet, do: "text-[#b7c7d6]"

  @doc "The species name's typed label on the cover."
  def label, do: "inline-block border border-ink bg-paper px-2.5 py-0.5 text-ink"

  @doc "The navigator's ground."
  def kraft, do: "bg-[#e6dcc3]"

  @doc "The side pane's ground, darker stock than the work pane's paper."
  def stock, do: "bg-[#efeadb]"

  @doc "The seam between panes and around slips: a border colour."
  def seam, do: "border-[#b9a77c]"

  @doc "A slip: one source's claim, text or item, pinned to the sheet."
  def slip(extra \\ nil), do: ["border border-[#b9a77c] bg-paper px-2 py-1", extra]

  @doc "A slip's head line: whose it is and what it is."
  def slip_head, do: "text-[11px] leading-[14px] font-medium text-ink-3"

  @doc """
  A text field, select or textarea. One-line fields and selects share one
  height, so they line up wherever they sit side by side.
  """
  def field(extra \\ nil) do
    [
      "border border-[#b9a77c] bg-paper text-ink placeholder:text-ink-3",
      "focus:border-ink disabled:bg-paper-2 disabled:text-ink-3",
      "[&:is(input,select)]:h-6 [&:is(input,select)]:py-0",
      extra
    ]
  end

  @doc "A checkbox, drawn in ink: an open square, filled when checked."
  def check(extra \\ nil) do
    [
      "size-3.5 cursor-pointer appearance-none border border-ink-3 bg-paper align-[-2px]",
      "checked:border-ink checked:bg-ink checked:shadow-[inset_0_0_0_2px_var(--color-paper)]",
      extra
    ]
  end

  @doc """
  A `<summary>` with the workbench's one disclosure mark: a ▸ that turns
  down when its `<details>` is open, in place of the browser's own.
  """
  def disclosure(extra \\ nil) do
    [
      "cursor-pointer list-none [&::-webkit-details-marker]:hidden",
      "before:inline-block before:w-2.5 before:text-[11px] before:text-ink before:content-['▸']",
      "[[open]>&]:before:rotate-90",
      extra
    ]
  end

  @doc """
  The form grid: labels in a 9rem column, fields held to a sheet's width
  rather than stretched across the pane.
  """
  def form_grid(extra \\ nil),
    do: ["grid grid-cols-[9rem_minmax(0,36rem)] gap-x-3 gap-y-1", extra]

  @doc "The one button: square, outlined, inverting on hover."
  def button(extra \\ nil) do
    [
      "cursor-pointer border border-ink-3 bg-paper px-2 text-[12px] leading-[18px] font-semibold text-ink",
      "hover:border-ink hover:bg-ink hover:text-paper",
      "disabled:cursor-default disabled:border-ink-3/40 disabled:bg-paper disabled:text-ink-3",
      extra
    ]
  end

  @doc "An action that deletes: the ink plate (weight and words carry it, not colour)."
  def danger(extra \\ nil) do
    [
      "cursor-pointer border border-ink bg-ink px-2 text-[12px] leading-[18px] font-semibold text-paper",
      "hover:bg-ink-2",
      extra
    ]
  end

  @doc "A text-only action inline with text: pencil, underlined on hover."
  def action, do: "cursor-pointer text-pencil hover:underline"

  @doc "A pane's title."
  def title, do: "text-base leading-snug font-bold text-ink"

  @doc "A heading inside a pane."
  def heading, do: "text-[13px] font-bold text-ink"

  @doc "A row in a list you move through (the navigator, the sources list)."
  def row(extra \\ nil) do
    [
      "border-l-3 border-transparent text-ink no-underline hover:bg-paper/60 hover:no-underline",
      "focus:bg-paper focus:outline-none",
      "aria-[current]:border-ochre aria-[current]:bg-paper aria-[current]:font-bold",
      extra
    ]
  end

  @doc "A panel standing over the page (the palette, the key list, a peek)."
  def dialog(extra \\ nil), do: ["border-2 border-ink bg-paper", extra]

  @doc "The wash behind a dialog."
  def wash, do: "bg-ink/40"

  @doc "The workbench's type and links, at its root: the layout's, and the palette's over a public page."
  def type,
    do: "font-frame text-[13px] leading-snug text-ink [&_a]:no-underline [&_a:hover]:underline"

  @doc "A pressed toggle among choices (aria-pressed)."
  def toggle(extra \\ nil) do
    [
      "cursor-pointer border border-[#b9a77c] bg-paper px-2 text-ink",
      "aria-pressed:border-ink aria-pressed:bg-ink aria-pressed:text-paper",
      extra
    ]
  end
end
