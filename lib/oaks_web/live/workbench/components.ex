defmodule OaksWeb.Workbench.Components do
  @moduledoc """
  The workbench's own few components. The workbench is exempt from the
  component library and the public design system, since it is Jeff's own
  tool; its look comes from `OaksWeb.Workbench.Style`.
  """

  use OaksWeb, :html

  alias Oaks.Sections.Kinds
  alias Oaks.Workbench
  alias Oaks.Workbench.Fields
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Style, TraitEditor, Writes}

  @doc "A species name, italic, with the genus abbreviated (`Q. nigra`)."
  attr :name, :string, required: true

  def sci(assigns) do
    ~H"""
    <i class="font-serif">Q. {@name}</i>
    """
  end

  @doc "A higher taxon's rank, abbreviated, and its name (`sect. Lobatae`)."
  attr :taxon, :map, required: true

  def taxon_name(assigns) do
    ~H"""
    <span>{rank(@taxon.level)} <i class="font-serif">{@taxon.name}</i></span>
    """
  end

  @doc "A rank as the workbench abbreviates it before a taxon's name (`sect.`)."
  @spec rank(String.t()) :: String.t()
  def rank("genus"), do: "genus"
  def rank("subgenus"), do: "subg."
  def rank("section"), do: "sect."
  def rank("subsection"), do: "subsect."
  def rank("complex"), do: "cplx."
  def rank(level), do: level

  @doc """
  A source's name as the workbench labels it: Oak Compendium's site text
  is marked as a draft, since its sections replace it.
  """
  @spec source_label(%{kind: String.t() | nil, name: String.t()}) :: String.t()
  def source_label(%{kind: "oak_compendium", name: name}), do: name <> " (site text, draft)"
  def source_label(%{name: name}), do: name

  @doc "A heading inside a pane, with an optional note on the right."
  attr :title, :string, required: true
  attr :class, :any, default: nil
  slot :note

  def heading(assigns) do
    ~H"""
    <h4 class={[
      Style.heading(),
      "mt-3.5 mb-1 flex items-baseline justify-between gap-2 first:mt-0",
      @class
    ]}>
      <span>{@title}</span>
      <span :if={@note != []} class="text-[12px] font-normal text-ink-2 tabular-nums">
        {render_slot(@note)}
      </span>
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

  attr :extract, :boolean,
    default: false,
    doc: "offer to extract selected words into the source's claim on the selected character"

  attr :edit, :string,
    default: nil,
    doc: "the species whose source text each description links to, to edit it"

  def descriptions(assigns) do
    ~H"""
    <p :if={@descriptions == []} class="text-ink-3">No source describes this.</p>
    <article
      :for={d <- @descriptions}
      class={Style.slip("mb-0.5")}
      data-description={"#{d.source.id}:#{d.field}"}
    >
      <p class={Style.slip_head()}>
        <span :if={@species}><.sci name={@species} /> ·</span>
        <a
          :if={d.row.url}
          href={d.row.url}
          target="_blank"
          rel="noopener noreferrer"
        >
          {source_label(d.source)}
        </a>
        <span :if={!d.row.url} class="text-ink-2">{source_label(d.source)}</span>
        · {Fields.label(d.field)}
        <button
          :if={@extract and d.source.kind != "oak_compendium"}
          type="button"
          data-extract-button
          data-source={d.source.id}
          class={["ml-1", Style.action()]}
          title="Select words in the text first"
        >
          extract selection
        </button>
        <.link
          :if={@edit && d.source.kind != "oak_compendium"}
          patch={OaksWeb.Workbench.text_path(@edit, d.source.id, d.field)}
          class="ml-1"
          data-edit-text
        >
          edit
        </.link>
      </p>
      <p class="mt-0.5 whitespace-pre-line" data-description-text>{d.text}</p>
    </article>
    """
  end

  # -- Claims --

  @doc """
  Claims grouped by value (`Oaks.Workbench.group_claims/1`): one row per
  distinct value shown, with the first source and how many more say the
  same, folded, and how many of its claims are unchecked, so a folded
  group doesn't hide one; each claim in full on expand. A group stays open
  or shut through a write: its id follows its value, under `id`, and the
  browser owns `open`.
  """
  attr :id, :string, required: true, doc: "unique on the page: each group's id starts with it"
  attr :groups, :list, required: true
  attr :empty, :string, default: nil
  slot :actions, doc: "under each claim, given the claim item (the trait editor's buttons)"

  def claim_groups(assigns) do
    ~H"""
    <p :if={@groups == [] and @empty} class="text-ink-3">{@empty}</p>
    <details
      :for={group <- @groups}
      id={"#{@id}-#{group.key}"}
      class={Style.slip("group mb-0.5 open:pb-1.5")}
      data-claim-group={group.value}
      phx-mounted={JS.ignore_attributes(["open"])}
    >
      <summary
        class="cursor-pointer list-none [&::-webkit-details-marker]:hidden"
        data-cite={"claim:#{hd(group.claims).claim.id}"}
        data-check={check_id(hd(group.claims))}
      >
        <span class={[Style.slip_head(), "flex"]}>
          <span class="w-2.5 shrink-0 text-ink group-open:rotate-90" aria-hidden="true">▸</span>
          <span>
            det. {source_label(hd(group.claims).source)}
            <span :if={length(group.claims) > 1}>
              and {length(group.claims) - 1} more say the same
            </span><span
              :if={unchecked(group.claims) > 0}
              class="font-semibold text-ink"
              data-unchecked-group
            > · {unchecked(group.claims)} unchecked</span>
          </span>
        </span>
        <span class="block pl-2.5 whitespace-pre-line">{group.value}</span>
      </summary>
      <.claim :for={item <- group.claims} item={item}>
        <:actions :if={@actions != []}>{render_slot(@actions, item)}</:actions>
      </.claim>
    </details>
    """
  end

  @doc """
  Two or more choices, one on, as "a / b": each a button sending `event`
  with its value under `name`, the one on pressed.
  """
  attr :event, :string, required: true
  attr :name, :string, required: true, doc: "the event's value's name"
  attr :choices, :list, required: true, doc: "`{value, label}`s"
  attr :on, :atom, required: true, doc: "the value that is on"
  attr :separator, :string, default: " / "

  def switch(assigns) do
    ~H"""
    <%= for {{value, label}, i} <- Enum.with_index(@choices) do %>
      <span :if={i > 0}>{@separator}</span><button
        type="button"
        phx-click={@event}
        {%{"phx-value-#{@name}" => value}}
        aria-pressed={to_string(@on == value)}
        class="cursor-pointer hover:underline aria-pressed:font-semibold aria-pressed:text-ink"
      >{label}</button>
    <% end %>
    """
  end

  @doc """
  One claim in full: its source (linked to its URL when it has one),
  whether it is unchecked and who made it (code or an agent), its value,
  the source's words when they say more than the value, page, quote,
  stated date, note and how sure.
  """
  attr :item, :map, required: true
  attr :label, :string, default: nil, doc: "the character, for a claim shown on its own"
  slot :actions, doc: "below the claim (the trait editor's buttons)"

  def claim(assigns) do
    ~H"""
    <div
      class={[
        "mt-1.5 border-t pt-1 pl-2.5 focus:bg-ochre/15 focus:outline-none",
        Style.seam()
      ]}
      data-claim={@item.claim.id}
      tabindex="0"
      data-cite={"claim:#{@item.claim.id}"}
      data-use={
        @item.claim.values != [] && @item.source.kind != "oak_compendium" && "#{@item.claim.id}"
      }
      data-check={check_id(@item)}
    >
      <p class={Style.slip_head()}>
        <a
          :if={@item.claim.url}
          href={@item.claim.url}
          target="_blank"
          rel="noopener noreferrer"
        >
          {source_label(@item.source)}
        </a>
        <span :if={!@item.claim.url} class="text-ink-2">{source_label(@item.source)}</span>
        <span :if={@label}>· {@label}</span>
        <span :if={!@item.claim.checked_at} class="font-semibold text-ink" data-unchecked>
          · unchecked{if @item.claim.made_by != "jeff", do: " · #{@item.claim.made_by}"}
        </span>
        <span :if={@item.claim.page}>· p. {@item.claim.page}</span>
        <span :if={@item.claim.stated_date}>
          · stated {Oaks.PartialDate.format(@item.claim.stated_date, @item.claim.stated_precision)}
        </span>
        <span :if={@item.claim.certainty}>
          · {Oaks.Claims.Claim.certainty_label(@item.claim.certainty)}
        </span>
      </p>
      <p class="whitespace-pre-line">{@item.shown}</p>
      <p :if={@item.as_written} class="whitespace-pre-line text-ink-2">
        as written: {@item.as_written}
      </p>
      <blockquote :if={@item.claim.quote} class="whitespace-pre-line text-ink-2">
        “{@item.claim.quote}”
      </blockquote>
      <p :if={@item.claim.note} class="whitespace-pre-line text-ink-2">
        Note: {@item.claim.note}
      </p>
      {render_slot(@actions)}
    </div>
    """
  end

  @doc """
  Several characters' claims (`Oaks.Workbench.character_claims/0`), each
  under its label, linked to it: Oak Compendium's (`which` `:oak_compendium`)
  or the other sources' (`:sources`).
  """
  attr :entries, :list, required: true
  attr :which, :atom, required: true
  attr :species, :string, required: true

  def character_claims(assigns) do
    ~H"""
    <%= for entry <- @entries, groups = Map.fetch!(entry, @which), groups != [] do %>
      <p class="mt-2 mb-0.5 font-semibold">
        <.link patch={Paths.species_path(@species, {:character, entry.row.key})}>
          {entry.row.label}
        </.link>
      </p>
      <.claim_groups id={"#{@which}-#{entry.row.key}"} groups={groups} />
    <% end %>
    """
  end

  # A source's claim is checked by Jeff in the workbench (the `v` and `V`
  # keys); Oak Compendium's are his own.
  defp check_id(%{source: %{kind: "oak_compendium"}}), do: nil
  defp check_id(item), do: "#{item.claim.id}"

  defp unchecked(items), do: Enum.count(items, &is_nil(&1.claim.checked_at))

  @doc """
  The "Sources' claims" heading over several characters' claims: how many,
  and how many are unchecked when any are.
  """
  attr :entries, :list, required: true

  def sources_heading(assigns) do
    assigns =
      assign(assigns,
        count: claim_count(assigns.entries, :sources),
        unchecked:
          assigns.entries
          |> Enum.flat_map(fn entry -> Enum.flat_map(entry.sources, & &1.claims) end)
          |> unchecked()
      )

    ~H"""
    <.heading title="Sources' claims">
      <:note>
        {@count}<span :if={@unchecked > 0} data-unchecked-count> · {@unchecked} unchecked</span>
      </:note>
    </.heading>
    """
  end

  @doc """
  A count with its noun, singular or plural ("1 photo", "2 photos"), or
  nil for none: for the lists of what a delete takes with it.
  """
  @spec count_phrase(non_neg_integer(), String.t(), String.t()) :: String.t() | nil
  def count_phrase(0, _one, _many), do: nil
  def count_phrase(1, one, _many), do: "1 #{one}"
  def count_phrase(n, _one, many), do: "#{n} #{many}"

  @doc "How many claims, as a count for a heading."
  @spec claim_count([Workbench.character_claims()], :oak_compendium | :sources) ::
          non_neg_integer()
  def claim_count(entries, which) do
    for entry <- entries, group <- Map.fetch!(entry, which), reduce: 0 do
      n -> n + length(group.claims)
    end
  end

  # -- Citations --

  @doc """
  Citations as chips (`Oaks.Workbench.Traits.citation_chips/2`): a claim's
  source and value, a material's key, date and quote, an observation's
  number linked to iNat, each with a remove button that names the citer
  (`target`); with none, "no citation".
  """
  attr :chips, :list, required: true
  attr :target, :string, required: true, doc: "the citer: `claim:<id>` or `section:<id>`"

  def citation_chips(assigns) do
    ~H"""
    <p :if={@chips == []} class="text-ink-3" id="no-citation">no citation</p>
    <ul>
      <li :for={chip <- @chips} class="py-0.5" data-citation={chip.id}>
        <a
          :if={chip.url}
          href={chip.url}
          target="_blank"
          rel="noopener noreferrer"
        >
          {chip.label}
        </a>
        <span :if={!chip.url} class="text-ink-2">{chip.label}</span>
        <span :if={chip.text} class="whitespace-pre-line">
          {if chip.kind == :material, do: "“#{chip.text}”", else: chip.text}
        </span>
        <span :if={chip.kind == :material and !chip.text} class="text-ink-3">(whole)</span>
        <button
          type="button"
          phx-click="w:uncite"
          phx-value-citation={chip.id}
          phx-value-target={@target}
          class="ml-1 cursor-pointer px-1 text-ink-3 hover:bg-ink hover:text-paper"
          aria-label="Remove this citation"
        >
          ×
        </button>
      </li>
    </ul>
    """
  end

  @doc """
  The cite picker (the `@` key; `Oaks.Workbench.cite_lookup/3`'s result):
  an observation, Oak Compendium's traits (into a section), sources'
  claims and Jeff's material, each a `w:cite` button that cites it whole
  into the open editor's `target`. Enter clicks the first; `@` typed into
  its empty field closes it and types `@` in the section's text.
  """
  attr :picker, :map, required: true
  attr :target, :string, required: true

  def cite_picker(assigns) do
    ~H"""
    <div
      id="cite-picker"
      class={["fixed inset-0 z-40 flex items-start justify-center px-4 pt-[8vh]", Style.wash()]}
      phx-click-away={JS.push("wb:escape")}
    >
      <div class={Style.dialog("w-full max-w-2xl p-3")} role="dialog" aria-label="Cite">
        <form id="cite-picker-form" phx-change="wb:cite_query" phx-submit="wb:cite_query">
          <input
            name="q"
            value={@picker.query}
            type="search"
            autocomplete="off"
            phx-debounce="150"
            phx-mounted={JS.focus()}
            data-cite-picker-input
            placeholder="Cite: words of a trait, claim or material, or an observation's number or URL"
            class={Style.field("w-full px-1.5 py-1")}
          />
        </form>
        <ul class="mt-2">
          <li :if={@picker.result.observation}>
            <.cite_result target={@target} cited={"observation:#{@picker.result.observation}"}>
              iNat observation {@picker.result.observation}
            </.cite_result>
          </li>
          <li :for={item <- @picker.result.traits}>
            <.cite_result target={@target} cited={"claim:#{item.claim.id}"}>
              <span class="text-ink-2">Oak Compendium · {@picker.titles[item.place]}:</span>
              {item.shown}
            </.cite_result>
          </li>
          <li :for={item <- @picker.result.claims}>
            <.cite_result target={@target} cited={"claim:#{item.claim.id}"}>
              <span class="text-ink-2">{item.source.name}:</span> {item.shown}
            </.cite_result>
          </li>
          <li :for={item <- @picker.result.material}>
            <.cite_result target={@target} cited={"material:#{item.material.id}"}>
              <span class="text-ink-3 tabular-nums">
                {item.material.external_key || "##{item.material.id}"}
              </span>
              {String.slice(item.material.text, 0, 120)}
            </.cite_result>
          </li>
        </ul>
        <p class="mt-1 text-ink-3">Enter cites the first · Esc closes</p>
      </div>
    </div>
    """
  end

  attr :target, :string, required: true
  attr :cited, :string, required: true
  slot :inner_block, required: true

  defp cite_result(assigns) do
    ~H"""
    <button
      type="button"
      phx-click="w:cite"
      phx-value-target={@target}
      phx-value-cited={@cited}
      data-cite-result
      class="w-full cursor-pointer px-1 py-0.5 text-left hover:bg-paper-2 focus:bg-ochre/25 focus:outline-none"
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  # -- Material --

  @doc """
  The material panels' filters (`Oaks.Workbench.filter_material/2`): role,
  what to show and keywords. Their state is the Shell's
  (`"wb:material_filter"`), so it holds across selections.
  """
  attr :filter, :map, required: true

  def material_filters(assigns) do
    ~H"""
    <form
      id="material-filters"
      phx-change="wb:material_filter"
      phx-submit="wb:material_filter"
      class="mb-1.5 flex flex-wrap items-center gap-x-3 gap-y-1 text-ink-2"
    >
      <label>
        Role
        <select name="role" class={Style.field()}>
          {Phoenix.HTML.Form.options_for_select(
            [{"any", "all"}, {"about", "about"}, {"mentions", "mentions"}],
            @filter.role
          )}
        </select>
      </label>
      <label>
        Show
        <select name="show" class={Style.field()}>
          {Phoenix.HTML.Form.options_for_select(
            [{"all", "all"}, {"never reviewed", "unreviewed"}, {"set aside", "set_aside"}],
            @filter.show
          )}
        </select>
      </label>
      <input
        name="keyword"
        value={@filter.keyword}
        type="search"
        autocomplete="off"
        placeholder="Keywords or a key"
        phx-debounce="150"
        class={Style.field("w-48 px-1.5")}
      />
    </form>
    """
  end

  @doc """
  A list of material items, filtered (`Oaks.Workbench.filter_material/2`):
  the first `limit` shown, with a button for more, and, when showing all,
  the set-aside items apart below, folded. `home` is where the list is (a
  species or taxon, as `OaksWeb.Workbench.material_path/2` takes it), so a
  review note's references to items here link to them.
  """
  attr :id, :string, required: true
  attr :items, :list, required: true
  attr :filter, :map, required: true
  attr :limit, :integer, required: true
  attr :home, :any, required: true
  attr :keys, :any, required: true, doc: "the keys of every material on this page"
  attr :empty, :string, default: "None."
  attr :cite, :boolean, default: false, doc: "offer to cite each item (an editor is open)"

  attr :add_to, :atom,
    default: nil,
    doc: "offer to add each item's text to a section of a `:species` or `:taxon`"

  attr :pin, :boolean, default: false, doc: "offer to pin each item (the writing view)"
  attr :set_aside, :boolean, default: false, doc: "offer to set each item aside or back"

  def material_list(assigns) do
    filtered = Workbench.filter_material(assigns.items, assigns.filter)

    {live, apart} =
      if assigns.filter.show == "all",
        do: Enum.split_with(filtered, &(not Workbench.set_aside?(&1))),
        else: {filtered, []}

    assigns = assign(assigns, live: live, apart: apart, shown: Enum.take(live, assigns.limit))

    ~H"""
    <div id={@id}>
      <p :if={@live == [] and @apart == []} class="text-ink-3">
        {if @items == [], do: @empty, else: "None match the filters."}
      </p>
      <.material_item
        :for={item <- @shown}
        id={"#{@id}-#{item.material.id}"}
        item={item}
        home={@home}
        keys={@keys}
        cite={@cite}
        add_to={@add_to}
        pin={@pin}
        set_aside={@set_aside}
      />
      <button
        :if={length(@live) > @limit}
        type="button"
        phx-click="wb:material_more"
        class={Style.button("mt-1")}
      >
        Show more ({length(@live) - @limit} left)
      </button>
      <details
        :if={@apart != []}
        id={"#{@id}-set-aside"}
        class="mt-2"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <summary class={Style.disclosure(Style.heading())}>
          Set aside <span class="font-normal text-ink-2">({length(@apart)})</span>
        </summary>
        <.material_item
          :for={item <- Enum.take(@apart, @limit)}
          id={"#{@id}-#{item.material.id}"}
          item={item}
          home={@home}
          keys={@keys}
          cite={@cite}
          add_to={@add_to}
          pin={@pin}
          set_aside={@set_aside}
        />
        <button
          :if={length(@apart) > @limit}
          type="button"
          phx-click="wb:material_more"
          class={Style.button("mt-1")}
        >
          Show more ({length(@apart) - @limit} left)
        </button>
      </details>
    </div>
    """
  end

  @doc """
  One material item: its key, kind, date, observation link, location and
  Jeff's ID, then its text as written, then its duplicates, folded. A
  review note's references to material on this page link to it. Setting it
  aside or back (the button, or `x` on the focused item) takes its
  duplicates with it, and goes by its own marks: an item whose observation
  is set aside shows with the set-aside material and says so, but is set
  aside or back as itself.
  """
  attr :item, :map, required: true
  attr :id, :string, default: nil, doc: "unique on the page: keeps its duplicates open or shut"
  attr :home, :any, default: nil
  attr :keys, :any, default: nil
  attr :cite, :boolean, default: false, doc: "offer to cite it, whole or by a selected passage"

  attr :add_to, :atom,
    default: nil,
    doc: "offer to add its text to a section of a `:species` or `:taxon`"

  attr :pin, :boolean, default: false, doc: "offer to pin it (the writing view)"
  attr :set_aside, :boolean, default: false, doc: "offer to set it aside or back"

  def material_item(assigns) do
    assigns = assign(assigns, :aside, Workbench.own_set_aside?(assigns.item))

    ~H"""
    <article
      class={
        Style.slip([
          "mb-0.5 focus:outline-pencil",
          Workbench.set_aside?(@item) && "border-dashed bg-transparent"
        ])
      }
      data-material={@item.material.external_key || @item.material.id}
      tabindex={(@cite or @pin or @set_aside) && "0"}
      data-cite={@cite && "material:#{@item.material.id}"}
      data-pin={@pin && "material:#{@item.material.id}"}
    >
      <.material_head
        material={@item.material}
        role={@item.role}
        places={@item.places}
        observation_aside={@item.observation_aside}
      />
      <p :if={@cite or @add_to != nil or @pin or @set_aside} class="text-[12px]">
        <OaksWeb.Workbench.TraitEditor.cite_button
          :if={@cite}
          cited={"material:#{@item.material.id}"}
          label="cite (or the selected passage)"
        />
        <OaksWeb.Workbench.TraitEditor.cite_button
          :if={@cite and @item.material.inat_observation_id}
          cited={"observation:#{@item.material.inat_observation_id}"}
          label="cite observation"
        />
        <.pin_button :if={@pin} ref={"material:#{@item.material.id}"} />
        <button
          :if={@set_aside}
          type="button"
          phx-click="w:set_aside"
          phx-value-material={@item.material.id}
          phx-value-aside={to_string(not @aside)}
          data-set-aside
          class={Style.action()}
        >
          {if @aside, do: "restore", else: "set aside"}
        </button>
        <.add_to_section :if={@add_to} item={@item} subject={@add_to} />
      </p>
      <.material_text material={@item.material} home={@home} keys={@keys} />
      <details
        :if={@item.duplicates != []}
        id={@id && "#{@id}-duplicates"}
        class="mt-1"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <summary class={Style.disclosure(Style.slip_head())}>
          {length(@item.duplicates)} {if length(@item.duplicates) == 1,
            do: "duplicate",
            else: "duplicates"}
        </summary>
        <div :for={dup <- @item.duplicates} class={["mt-1 border-t pt-1", Style.seam()]}>
          <.material_head material={dup} />
          <.material_text material={dup} home={nil} keys={nil} />
        </div>
      </details>
    </article>
    """
  end

  attr :item, :map, required: true
  attr :subject, :atom, required: true, doc: "`:species` or `:taxon`: whose kinds to offer"

  # "add to section ▸ <kind>": the subject's kinds, the one its places
  # suggest first chosen (`Workbench.Writing.material_kind/1`).
  defp add_to_section(assigns) do
    kinds = Kinds.for_subject(assigns.subject)
    suggested = Workbench.Writing.material_kind(assigns.item)

    selected =
      if Enum.any?(kinds, &(&1.key == suggested)), do: suggested, else: hd(kinds).key

    assigns = assign(assigns, kinds: kinds, selected: selected)

    ~H"""
    <form phx-submit="w:section_from_material" class="ml-1 inline" data-add-to-section>
      <input type="hidden" name="material" value={@item.material.id} />
      <button type="submit" class={Style.action()}>add to section</button>
      ▸
      <select
        name="kind"
        aria-label="The section to add it to"
        class={Style.field()}
      >
        <option :for={kind <- @kinds} value={kind.key} selected={kind.key == @selected}>
          {kind.label}
        </option>
      </select>
    </form>
    """
  end

  attr :material, :map, required: true
  attr :role, :string, default: nil
  attr :places, :list, default: []
  attr :observation_aside, :boolean, default: false

  defp material_head(assigns) do
    ~H"""
    <p class={Style.slip_head()}>
      <span class="tabular-nums">{@material.external_key || "##{@material.id}"}</span>
      · {kind_label(@material.kind)}
      <span :if={@material.written_on}>· {@material.written_on}</span>
      <span :if={@material.url}>
        ·
        <a href={@material.url} target="_blank" rel="noopener noreferrer">
          {if @material.inat_observation_id, do: "observation", else: "link"}
        </a>
      </span>
      <span :if={@material.location}>· {@material.location}</span>
      <span :if={@material.jeff_id_as_written}>· Jeff's ID <i>{@material.jeff_id_as_written}</i></span>
      <span :if={@material.community_id_as_written}>
        · community <i>{@material.community_id_as_written}</i>
      </span>
      <span :if={@material.authorship != "jeff"}>· {authorship_label(@material.authorship)}</span>
      <span :if={@role && @role != "about"} class="text-ink-2">· {@role}</span>
      <span :if={@places != []} class="text-ink-2">
        · {Enum.map_join(@places, ", ", fn {_type, key} -> key end)}
      </span>
      <span :if={@material.set_aside} class="text-ink-2">
        · set aside{if @material.set_aside_by == "rule", do: " by the keyword filter"}
      </span>
      <span :if={@observation_aside} class="text-ink-2">· its observation is set aside</span>
      <span :if={@material.triage_state == "unreviewed"} class="text-ink-2">· never reviewed</span>
      <span :if={@material.triage_state == "new"} class="font-semibold text-ink-2">· new</span>
    </p>
    """
  end

  attr :material, :map, required: true
  attr :home, :any, required: true
  attr :keys, :any, required: true

  # The text as written, its whitespace kept (so nothing between the tags
  # but the text). A review note's references to material on this page are
  # links.
  defp material_text(%{material: %{kind: "review_note"}, home: home, keys: %MapSet{}} = assigns)
       when not is_nil(home) do
    parts = Regex.split(~r/[\w:.-]+/u, assigns.material.text, include_captures: true, trim: true)
    assigns = assign(assigns, :parts, Enum.map(parts, &{&1, MapSet.member?(assigns.keys, &1)}))

    ~H"""
    <p phx-no-format class="mt-0.5 whitespace-pre-wrap" data-material-text={@material.id}><%= for {part, linked} <- @parts do %><.link :if={linked} patch={Paths.material_path(@home, part)}>{part}</.link><%= if !linked, do: part %><% end %></p>
    """
  end

  defp material_text(assigns) do
    ~H"""
    <p phx-no-format class="mt-0.5 whitespace-pre-wrap" data-material-text={@material.id}>{@material.text}</p>
    """
  end

  defp kind_label("inat_comment"), do: "iNat comment"
  defp kind_label("id_remark"), do: "ID remark"
  defp kind_label("manuscript"), do: "manuscript"
  defp kind_label("review_note"), do: "review note"
  defp kind_label("workbench_note"), do: "note"
  defp kind_label(kind), do: kind

  defp authorship_label("cited"), do: "cited"
  defp authorship_label("not_jeff"), do: "not Jeff's"
  defp authorship_label(other), do: other

  @doc """
  A pin button: the `WorkbenchKeys` hook pins or unpins `ref` in this
  browser's pinboard (as the `p` key does for the focused item).
  """
  attr :ref, :string, required: true
  attr :pinned, :boolean, default: false

  def pin_button(assigns) do
    ~H"""
    <button type="button" data-pin-button data-pin-ref={@ref} class={["ml-1", Style.action()]}>
      {if @pinned, do: "unpin", else: "pin"}
    </button>
    """
  end

  @doc "The keys of every material in `items` and their duplicates: what a review note can link to."
  @spec material_keys([Workbench.material_item()]) :: MapSet.t()
  def material_keys(items) do
    for item <- items,
        m <- [item.material | item.duplicates],
        m.external_key,
        into: MapSet.new() do
      m.external_key
    end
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

  @doc """
  A navigator row's marker: ● when Oak Compendium has a claim here, ◐ when
  only other sources' claims or descriptions are, ○ when nothing is.
  """
  attr :marker, :atom, required: true

  def marker(assigns) do
    ~H"""
    <span class="font-mono text-[15px] leading-[18px] text-ink" title={marker_title(@marker)}>{marker_glyph(
      @marker
    )}</span>
    """
  end

  defp marker_glyph(:oak_compendium), do: "●"
  defp marker_glyph(:others), do: "◐"
  defp marker_glyph(_none), do: "○"

  defp marker_title(:oak_compendium), do: "Oak Compendium has a claim"
  defp marker_title(:others), do: "Only other sources"
  defp marker_title(_none), do: "Nothing yet"

  # -- External links --

  @doc """
  A list of external links (`Oaks.Links`) as a form, saved with one
  button: one row per link (name, URL, source) with a remove checkbox, and
  an empty row to add one. A species' external links and a taxon's links
  both use it; `links_params/1` reads what it sends and `link_errors/2`
  names the row a bad link is on.
  """
  attr :id, :string, required: true
  attr :event, :string, required: true
  attr :links, :list, required: true, doc: "the saved `Oaks.Links`"
  attr :field, :atom, required: true, doc: "the list's field, for its errors"
  attr :save_error, :map, required: true

  def links_form(assigns) do
    assigns = assign(assigns, :rows, Enum.with_index((assigns.links || []) ++ [%Oaks.Links{}]))

    ~H"""
    <form id={@id} phx-submit={@event}>
      <table class="w-full">
        <thead class="text-left text-xs text-ink-3">
          <tr>
            <th class="font-normal">Name</th>
            <th class="font-normal">URL</th>
            <th class="font-normal">Source</th>
            <th class="font-normal">Remove</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={{link, i} <- @rows} data-link={i}>
            <td>
              <input
                name={"links[#{i}][name]"}
                value={link.name}
                class={Style.field("w-full px-1")}
              />
            </td>
            <td>
              <input
                name={"links[#{i}][url]"}
                value={link.url}
                class={Style.field("w-full px-1")}
              />
            </td>
            <td>
              <input
                name={"links[#{i}][source]"}
                value={link.source}
                class={Style.field("w-24 px-1")}
              />
            </td>
            <td class="text-center">
              <input
                :if={link.url}
                type="checkbox"
                class={Style.check()}
                name={"links[#{i}][remove]"}
                value="true"
                aria-label={"Remove #{link.name}"}
              />
            </td>
          </tr>
        </tbody>
      </table>
      <p class="text-xs text-ink-3">
        The last row adds a link.
        <button type="submit" class={Style.button("ml-1")}>Save links</button>
      </p>
      <TraitEditor.field_error save_error={@save_error} field={@field} />
    </form>
    """
  end

  @doc """
  The links `links_form/1` sent, in order, as attrs for the list's
  `cast_embed`, which replaces it whole: rows marked remove, and empty
  ones, are left out.
  """
  @spec links_params(map() | nil) :: [map()]
  def links_params(rows) when is_map(rows) do
    rows
    |> Enum.sort_by(fn {i, _row} -> OaksWeb.Params.int(i) || 0 end)
    |> Enum.map(fn {_i, row} -> row end)
    |> Enum.reject(&(&1["remove"] == "true" or blank_link?(&1)))
    |> Enum.map(&Map.take(&1, ~w(name url source)))
  end

  def links_params(_rows), do: []

  defp blank_link?(row), do: Enum.all?(~w(name url source), &(String.trim(row[&1] || "") == ""))

  @doc """
  Why a changeset that replaced a list of links wasn't saved, under the
  list's `field`: a link's error is inside its embed, so it is named by its
  place in the list ("link 2: url is invalid"; the links it replaces are
  left out). Any other error is the changeset's own.
  """
  @spec link_errors(Ecto.Changeset.t(), atom()) :: {:error, atom(), String.t()}
  def link_errors(changeset, field) do
    rows =
      for row <- Ecto.Changeset.get_change(changeset, field, []),
          row.action != :replace,
          do: row

    case changeset.errors == [] and Enum.find_index(rows, &(not &1.valid?)) do
      i when is_integer(i) ->
        {:error, _field, message} = Writes.errors({:error, Enum.at(rows, i)})
        {:error, field, "link #{i + 1}: #{message}"}

      _ ->
        Writes.errors({:error, changeset})
    end
  end
end
