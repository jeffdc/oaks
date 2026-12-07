defmodule OaksWeb.Workbench.Components do
  @moduledoc """
  The workbench's own few components. The workbench is exempt from the
  component library and the public design system (AGENTS.md, "The
  workbench is the exception"): these are plain, as in the wireframes.
  """

  use OaksWeb, :html

  alias Oaks.Workbench.Fields

  @doc "A species name, italic, with the genus abbreviated (`Q. nigra`)."
  attr :name, :string, required: true

  def sci(assigns) do
    ~H"""
    <i>Q. {@name}</i>
    """
  end

  @doc "A higher taxon's rank, abbreviated, and its name (`sect. Lobatae`)."
  attr :taxon, :map, required: true

  def taxon_name(assigns) do
    ~H"""
    <span>{rank(@taxon.level)} <i>{@taxon.name}</i></span>
    """
  end

  defp rank("genus"), do: "genus"
  defp rank("subgenus"), do: "subg."
  defp rank("section"), do: "sect."
  defp rank("subsection"), do: "subsect."
  defp rank("complex"), do: "cplx."
  defp rank(level), do: level

  @doc """
  A source's name as the workbench labels it: Oak Compendium's site text
  is marked as a draft (docs/facts-expansion/workbench-v1-step1.md,
  section 4).
  """
  @spec source_label(%{kind: String.t() | nil, name: String.t()}) :: String.t()
  def source_label(%{kind: "oak_compendium", name: name}), do: name <> " (site text, draft)"
  def source_label(%{name: name}), do: name

  @doc "A small uppercase section heading, with an optional note on the right."
  attr :title, :string, required: true
  attr :class, :any, default: nil
  slot :note

  def heading(assigns) do
    ~H"""
    <h4 class={[
      "mt-3 mb-1 flex justify-between gap-2 text-[11px] uppercase tracking-wider text-ink-3 first:mt-0",
      @class
    ]}>
      <span>{@title}</span>
      <span :if={@note != []} class="normal-case tracking-normal">{render_slot(@note)}</span>
    </h4>
    """
  end

  @doc "A placeholder for what a later step fills."
  slot :inner_block, required: true

  def none_yet(assigns) do
    ~H"""
    <p class="text-ink-3">{render_slot(@inner_block)}</p>
    """
  end

  @doc """
  Sources' descriptions, each whole and verbatim, labelled with its
  source (linked to the source row's URL when it has one) and field.
  """
  attr :descriptions, :list, required: true
  attr :species, :string, default: nil, doc: "a species name to show with each, for a peek"

  def descriptions(assigns) do
    ~H"""
    <p :if={@descriptions == []} class="text-ink-3">No source describes this.</p>
    <article
      :for={d <- @descriptions}
      class="mb-1.5 border border-rule bg-white px-2 py-1.5"
      data-description={"#{d.source.id}:#{d.field}"}
    >
      <p class="text-xs text-ink-3">
        <span :if={@species}><.sci name={@species} /> ·</span>
        <a
          :if={d.row.url}
          href={d.row.url}
          target="_blank"
          rel="noopener noreferrer"
          class="text-pencil"
        >
          {source_label(d.source)}
        </a>
        <span :if={!d.row.url} class="text-ink-2">{source_label(d.source)}</span>
        · {Fields.label(d.field)}
      </p>
      <p class="mt-0.5 whitespace-pre-line">{d.text}</p>
    </article>
    """
  end

  @doc """
  The left padding for an outline row at `depth` (as a class, so Tailwind
  sees each one).
  """
  @spec indent(non_neg_integer()) :: String.t()
  def indent(0), do: "pl-3"
  def indent(1), do: "pl-6"
  def indent(2), do: "pl-9"
  def indent(3), do: "pl-12"
  def indent(_depth), do: "pl-15"

  @doc "A navigator row's marker: ◐ when a source's description is here, ○ when nothing is."
  attr :marker, :atom, required: true

  def marker(assigns) do
    ~H"""
    <span class="font-mono text-ink-2" title={marker_title(@marker)}>{marker_glyph(@marker)}</span>
    """
  end

  defp marker_glyph(:description), do: "◐"
  defp marker_glyph(_none), do: "○"

  defp marker_title(:description), do: "Only other sources"
  defp marker_title(_none), do: "Nothing yet"
end
