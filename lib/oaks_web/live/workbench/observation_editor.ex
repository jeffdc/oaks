defmodule OaksWeb.Workbench.ObservationEditor do
  @moduledoc """
  Jeff's observations on a species or taxon page: the list
  (`observation_list/1`), each observation with its photos, iNat's data,
  what it is of, shows, looks like and is tagged, and his comments on it
  as material items; and the writes to them, which
  `OaksWeb.Workbench.Writes` routes here: setting one aside or back
  (`"w:obs_aside"`), placing it (`"w:obs_place"`), and adding a trait,
  a look-alike or a tag (`"w:obs_trait"`, `"w:obs_lookalike"`,
  `"w:obs_tag"`) or removing one (`"w:obs_remove"`).

  One observation is open for classifying at a time (the Shell's
  `:observation_open`). Its taxon, look-alikes, traits and tags are
  entered with the trait editor's pickers (`TraitEditor.picker_field/1`),
  whose options are `picker_names/2`'s: every species and higher taxon,
  every part and character, and the tags already in use. A tag is on the
  whole observation or on any part or character. Why a write saved
  nothing shows under its field (`:save_error`, keyed by the observation
  and the field).
  """

  use OaksWeb, :html

  alias Oaks.Observations
  alias Oaks.Workbench
  alias OaksWeb.Params
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Components, Style, TraitEditor, Writes}

  # -- Writing --

  @doc "Handles one of the observations' writing events, for the page in `socket`."
  @spec handle_write(String.t(), map(), Phoenix.LiveView.Socket.t()) :: TraitEditor.result()
  def handle_write("w:obs_aside", %{"observation" => id, "aside" => aside}, socket)
      when aside in ["true", "false"] do
    with {:ok, item} <- here(socket, id) do
      socket
      |> scope()
      |> Observations.set_aside(item.observation.id, aside == "true")
      |> done(socket, item, :set_aside, nil)
    end
  end

  def handle_write("w:obs_place", %{"observation" => id, "clear" => "true"}, socket) do
    with {:ok, item} <- here(socket, id),
         do:
           socket
           |> scope()
           |> Observations.place(item.observation.id, nil)
           |> done(socket, item, :place, nil)
  end

  def handle_write("w:obs_place", %{"observation" => id} = params, socket) do
    with {:ok, item} <- here(socket, id),
         {:ok, subject} <- picked(socket, params, "subject", item, :place) do
      socket
      |> scope()
      |> Observations.place(item.observation.id, subject)
      |> done(socket, item, :place, params["picker"])
    end
  end

  def handle_write("w:obs_lookalike", %{"observation" => id} = params, socket) do
    with {:ok, item} <- here(socket, id),
         {:ok, subject} <- picked(socket, params, "subject", item, :lookalike) do
      socket
      |> scope()
      |> Observations.add_lookalike(item.observation.id, subject)
      |> done(socket, item, :lookalike, params["picker"])
    end
  end

  def handle_write("w:obs_trait", %{"observation" => id} = params, socket) do
    with {:ok, item} <- here(socket, id),
         {:ok, trait} <- picked(socket, params, "trait", item, :trait) do
      socket
      |> scope()
      |> Observations.add_trait(item.observation.id, trait)
      |> done(socket, item, :trait, params["picker"])
    end
  end

  def handle_write("w:obs_tag", %{"observation" => id} = params, socket) do
    with {:ok, item} <- here(socket, id),
         {:ok, on} <- tag_on(params["on"], item),
         {:ok, tag} <- picked(socket, params, "observation_tag", item, :tag) do
      socket
      |> scope()
      |> Observations.add_tag(item.observation.id, tag, on)
      |> done(socket, item, :tag, params["picker"])
    end
  end

  def handle_write("w:obs_remove", %{"observation" => id} = params, socket) do
    with {:ok, item} <- here(socket, id),
         {:ok, field, remove} <- removal(item, params),
         do: socket |> scope() |> remove.() |> done(socket, item, field, nil)
  end

  def handle_write(_event, _params, _socket),
    do: {:error, :observation, "the event is missing a field"}

  # The observation on this page with `id`.
  defp here(socket, id) do
    case Enum.find(socket.assigns.workspace.observations, &(to_string(&1.observation.id) == id)) do
      nil -> {:error, :observation, "isn't an observation on this page"}
      item -> {:ok, item}
    end
  end

  # What the picker in `params` picked among its kind's options, as what
  # the write takes. Nothing picked writes nothing; a tag may be new.
  defp picked(socket, params, kind, item, field) do
    options = options(socket, kind)
    text = params[field_name(kind)] || ""

    case TraitEditor.pick(socket, params, Enum.map(options, &elem(&1, 0)), text) do
      nil ->
        {:noop, socket}

      {:new, tag} when kind == "observation_tag" ->
        {:ok, tag}

      label when is_binary(label) ->
        case List.keyfind(options, label, 0) do
          {_label, value} -> {:ok, value}
          nil -> {:error, key(item, field), "#{label} isn't #{noun(kind)}"}
        end

      {:new, text} ->
        {:error, key(item, field), "#{text} isn't #{noun(kind)}"}
    end
  end

  defp field_name("subject"), do: "subject"
  defp field_name("trait"), do: "trait"
  defp field_name("observation_tag"), do: "tag"

  defp noun("subject"), do: "a species or taxon"
  defp noun("trait"), do: "a part or character"
  defp noun("observation_tag"), do: "a tag"

  # What a tag is on: the whole observation, or a part or character by id.
  defp tag_on(on, _item) when on in [nil, ""], do: {:ok, :observation}

  defp tag_on(on, item) do
    case String.split(on, ":") do
      ["character", id] -> trait_id(:character, id, item)
      ["part", id] -> trait_id(:part, id, item)
      _other -> {:error, key(item, :tag), "is on nothing this page knows"}
    end
  end

  defp trait_id(kind, id, item) do
    case Params.int(id) do
      nil -> {:error, key(item, :tag), "is on nothing this page knows"}
      n -> {:ok, {kind, n}}
    end
  end

  # A trait, look-alike or tag of the observation, and its remove.
  defp removal(item, %{"trait" => id}),
    do: among(item, item.shows, id, :trait, &Observations.remove_trait/2)

  defp removal(item, %{"lookalike" => id}),
    do: among(item, item.looks_like, id, :lookalike, &Observations.remove_lookalike/2)

  defp removal(item, %{"tag" => id}),
    do: among(item, item.tags, id, :tag, &Observations.remove_tag/2)

  defp removal(item, _params), do: {:error, key(item, :tag), "names nothing to remove"}

  defp among(item, rows, id, field, remove) do
    case Enum.find(rows, &(to_string(&1.id) == id)) do
      nil -> {:error, key(item, field), "isn't on this observation"}
      row -> {:ok, field, &remove.(&1, row.id)}
    end
  end

  defp done({:ok, _}, socket, _item, _field, nil), do: {:ok, socket}

  defp done({:ok, _}, socket, _item, _field, picker),
    do: {:ok, TraitEditor.clear_picker(socket, picker)}

  defp done(error, _socket, item, field, _picker),
    do: error |> Writes.errors() |> Writes.keyed(key(item, field))

  defp scope(socket), do: socket.assigns.current_scope

  @doc "Where a write's error about one of an observation's fields shows (`:save_error`'s key)."
  @spec key(map(), atom()) :: String.t()
  def key(item, field), do: "observation-#{item.observation.id}-#{field}"

  # -- The pickers' options --

  @doc """
  The options of an observation's picker of `kind`, as the picker lists
  them: `"subject"`, every species (`Q. alba`) then every higher taxon
  (`sect. Lobatae`); `"trait"`, every part and character by its title in
  the navigator; `"observation_tag"`, the tags in use.
  """
  @spec picker_names(Phoenix.LiveView.Socket.t(), String.t()) :: [String.t()]
  def picker_names(socket, kind), do: socket |> options(kind) |> Enum.map(&elem(&1, 0))

  defp options(_socket, "subject"), do: Enum.map(Workbench.subjects(), &{label(&1), &1.subject})

  defp options(socket, "trait") do
    for row <- socket.assigns.workspace.outline,
        do: {Workbench.row_title(row), {row.type, row.item.id}}
  end

  defp options(_socket, "observation_tag"), do: Enum.map(Observations.list_tags(), &{&1, &1})

  # A species or taxon as the taxon picker lists it.
  defp label(%{level: "species", name: name}), do: "Q. " <> name
  defp label(%{level: level, name: name}), do: Components.rank(level) <> " " <> name

  # -- Components --

  @doc """
  A list of observations (`Oaks.Workbench.ObservationItems.item/0`s), the
  set-aside ones apart below, folded, as set-aside material is; a
  set-aside one with new comments is flagged, on it and on the fold.
  """
  attr :id, :string, required: true
  attr :items, :list, required: true
  attr :open, :any, default: nil, doc: "the id of the observation open for classifying"
  attr :outline, :list, required: true, doc: "the vocabulary's rows, for what a tag is on"
  attr :picker, :map, default: nil
  attr :save_error, :map, required: true
  attr :home, :any, required: true, doc: "where the list is, for its comments' references"
  attr :keys, :any, required: true, doc: "the keys of every material on this page"
  attr :cite, :boolean, default: false, doc: "offer to cite each observation and comment"
  attr :empty, :string, default: "None."

  def observation_list(assigns) do
    {live, apart} = Enum.split_with(assigns.items, &(not &1.observation.set_aside))

    assigns =
      assign(assigns,
        live: live,
        apart: apart,
        flagged: Enum.count(apart, &(&1.new_comments > 0))
      )

    ~H"""
    <div id={@id} data-observations>
      <p :if={@items == []} class="text-ink-3">{@empty}</p>
      <.observation
        :for={item <- @live}
        item={item}
        open={item.observation.id == @open}
        outline={@outline}
        picker={@picker}
        save_error={@save_error}
        home={@home}
        keys={@keys}
        cite={@cite}
      />
      <details
        :if={@apart != []}
        id={"#{@id}-set-aside"}
        class="mt-2"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <summary class={Style.disclosure(Style.heading())}>
          Set aside <span class="font-normal text-ink-2">({length(@apart)})</span>
          <span :if={@flagged > 0} class="font-semibold text-ink" data-flag="new-comments">
            · {@flagged} with new comments
          </span>
        </summary>
        <.observation
          :for={item <- @apart}
          item={item}
          open={item.observation.id == @open}
          outline={@outline}
          picker={@picker}
          save_error={@save_error}
          home={@home}
          keys={@keys}
          cite={@cite}
        />
      </details>
    </div>
    """
  end

  attr :item, :map, required: true
  attr :open, :boolean, required: true
  attr :outline, :list, required: true
  attr :picker, :map, default: nil
  attr :save_error, :map, required: true
  attr :home, :any, required: true
  attr :keys, :any, required: true
  attr :cite, :boolean, default: false

  # One observation: what iNat says, its photos, how Jeff classified it
  # (the pickers while it is open) and his comments on it.
  defp observation(assigns) do
    o = assigns.item.observation

    assigns =
      assign(assigns,
        o: o,
        url: "https://www.inaturalist.org/observations/#{o.inat_id}"
      )

    ~H"""
    <article
      id={"observation-#{@o.id}"}
      data-observation={@o.id}
      tabindex="0"
      data-cite={@cite && "observation:#{@o.inat_id}"}
      class={
        Style.slip(["mb-1 focus:outline-pencil", @o.set_aside && "border-dashed bg-transparent"])
      }
    >
      <p class={Style.slip_head()}>
        <a href={@url} target="_blank" rel="noopener noreferrer" class="tabular-nums">
          iNat {@o.inat_id} ↗
        </a>
        <span :if={@o.observed_on}>· {@o.observed_on}</span>
        <span :if={@o.place_guess}>· {@o.place_guess}</span>
        <span :if={@o.quality_grade}>· {grade(@o.quality_grade)}</span>
        <span :if={@o.inat_taxon_name}>· iNat <i>{@o.inat_taxon_name}</i></span>
        <span :if={@o.jeff_taxon_name}>· Jeff's ID <i>{@o.jeff_taxon_name}</i></span>
        <span :if={@o.observer_login}>· by {@o.observer_login}</span>
        <span :if={@o.set_aside} class="text-ink-2">· set aside</span>
        <span
          :if={@o.set_aside and @item.new_comments > 0}
          class="font-semibold text-ink"
          data-flag="new-comments"
        >
          · new comments ({@item.new_comments})
        </span>
      </p>
      <p class="text-[12px]">
        <button
          type="button"
          phx-click="wb:observation_open"
          phx-value-observation={@o.id}
          data-observation-open
          class={Style.action()}
        >
          {if @open, do: "close", else: "classify"}
        </button>
        <button
          type="button"
          phx-click="w:obs_aside"
          phx-value-observation={@o.id}
          phx-value-aside={to_string(not @o.set_aside)}
          data-set-aside
          class={["ml-1", Style.action()]}
        >
          {if @o.set_aside, do: "restore", else: "set aside"}
        </button>
        <TraitEditor.cite_button :if={@cite} cited={"observation:#{@o.inat_id}"} label="cite" />
      </p>
      <TraitEditor.field_error save_error={@save_error} field={key(@item, :set_aside)} />
      <p :if={@o.photos != []} class="mt-1 flex flex-wrap gap-1">
        <a
          :for={{photo, i} <- Enum.with_index(@o.photos, 1)}
          href={@url}
          target="_blank"
          rel="noopener noreferrer"
        >
          <img
            src={photo.url}
            alt={"Photo #{i} of iNat #{@o.inat_id}"}
            title={photo.attribution}
            loading="lazy"
            class={["size-16 border object-cover", Style.seam()]}
          />
        </a>
      </p>
      <dl class="mt-1 grid grid-cols-[6.5rem_minmax(0,1fr)] gap-x-2 text-[12.5px]">
        <dt class="text-ink-3">Of</dt>
        <dd>
          <.subject :if={@item.of} ref={@item.of} />
          <span :if={!@item.of} class="text-ink-3">not placed</span>
          <button
            :if={@open and @item.of}
            type="button"
            phx-click="w:obs_place"
            phx-value-observation={@o.id}
            phx-value-clear="true"
            class={["ml-1", Style.action()]}
          >
            clear
          </button>
          <.picker_form
            :if={@open}
            item={@item}
            kind="subject"
            field={:place}
            event="w:obs_place"
            noun="taxon"
            placeholder="place at: a species or taxon"
            picker={@picker}
            first
          />
          <TraitEditor.field_error save_error={@save_error} field={key(@item, :place)} />
        </dd>
        <dt class="text-ink-3">Shows</dt>
        <dd>
          <.chip
            :for={trait <- @item.shows}
            open={@open}
            observation={@o.id}
            remove="trait"
            id={trait.id}
          >
            {trait.title}
          </.chip>
          <span :if={@item.shows == [] and !@open} class="text-ink-3">nothing yet</span>
          <.picker_form
            :if={@open}
            item={@item}
            kind="trait"
            field={:trait}
            event="w:obs_trait"
            noun="part or character"
            placeholder="a part or character: type, or ↓ for all"
            picker={@picker}
          />
          <TraitEditor.field_error save_error={@save_error} field={key(@item, :trait)} />
        </dd>
        <dt class="text-ink-3">Looks like</dt>
        <dd>
          <.chip
            :for={lookalike <- @item.looks_like}
            open={@open}
            observation={@o.id}
            remove="lookalike"
            id={lookalike.id}
          >
            <.subject ref={lookalike.of} />
          </.chip>
          <span :if={@item.looks_like == [] and !@open} class="text-ink-3">nothing yet</span>
          <.picker_form
            :if={@open}
            item={@item}
            kind="subject"
            field={:lookalike}
            event="w:obs_lookalike"
            noun="taxon"
            placeholder="looks like: a species or taxon"
            picker={@picker}
          />
          <TraitEditor.field_error save_error={@save_error} field={key(@item, :lookalike)} />
        </dd>
        <dt class="text-ink-3">Tags</dt>
        <dd>
          <.chip
            :for={tag <- @item.tags}
            open={@open}
            observation={@o.id}
            remove="tag"
            id={tag.id}
          >
            {tag.tag}<span :if={tag.title} class="text-ink-3"> on {tag.title}</span>
          </.chip>
          <span :if={@item.tags == [] and !@open} class="text-ink-3">none</span>
          <.picker_form
            :if={@open}
            item={@item}
            kind="observation_tag"
            field={:tag}
            event="w:obs_tag"
            noun="tag"
            placeholder="# tag"
            picker={@picker}
          >
            <label class="ml-1 text-ink-3">
              on
              <select name="on" class={Style.field("max-w-56")} aria-label="What the tag is on">
                <option value="">the whole observation</option>
                <optgroup :if={@item.shows != []} label="What it shows">
                  <option :for={trait <- @item.shows} value={on_value(trait.place, @outline)}>
                    {trait.title}
                  </option>
                </optgroup>
                <optgroup label="Any part or character">
                  <option :for={row <- @outline} value={"#{row.type}:#{row.item.id}"}>
                    {Workbench.row_title(row)}
                  </option>
                </optgroup>
              </select>
            </label>
          </.picker_form>
          <TraitEditor.field_error save_error={@save_error} field={key(@item, :tag)} />
        </dd>
      </dl>
      <div :if={@item.comments != []} class="mt-1">
        <p class={Style.slip_head()}>Jeff's comments · {length(@item.comments)}</p>
        <Components.material_item
          :for={comment <- @item.comments}
          id={"observation-#{@o.id}-#{comment.material.id}"}
          item={comment}
          home={@home}
          keys={@keys}
          cite={@cite}
          set_aside
        />
      </div>
    </article>
    """
  end

  attr :item, :map, required: true
  attr :kind, :string, required: true
  attr :field, :atom, required: true
  attr :event, :string, required: true
  attr :noun, :string, required: true
  attr :placeholder, :string, required: true
  attr :picker, :map, default: nil
  attr :first, :boolean, default: false, doc: "the open observation's first field (the e key)"
  slot :inner_block

  # One of the open observation's pickers, in its own form: Enter picks.
  defp picker_form(assigns) do
    assigns = assign(assigns, :id, key(assigns.item, assigns.field) <> "-input")

    ~H"""
    <form
      id={"#{@id}-form"}
      phx-change="wb:pick_query"
      phx-submit={@event}
      class="mt-0.5"
    >
      <input type="hidden" name="kind" value={@kind} />
      <input type="hidden" name="picker" value={@id} />
      <input type="hidden" name="observation" value={@item.observation.id} />
      <TraitEditor.picker_field
        id={@id}
        name={field_name(@kind)}
        picker={@picker}
        values={%{"observation" => @item.observation.id}}
        noun={@noun}
        event={@event}
        placeholder={@placeholder}
        class={Style.field("w-64 px-1.5")}
        data-observation-first={@first}
        data-tag-input={@kind == "observation_tag"}
        phx-mounted={@first && JS.focus()}
      />
      {render_slot(@inner_block)}
    </form>
    """
  end

  attr :open, :boolean, required: true
  attr :observation, :integer, required: true
  attr :remove, :string, required: true
  attr :id, :integer, required: true
  slot :inner_block, required: true

  # A trait, look-alike or tag, with its remove while the observation is open.
  defp chip(assigns) do
    ~H"""
    <span
      class="mr-1 inline-block border border-rule px-1 text-xs"
      data-observation-row={"#{@remove}:#{@id}"}
    >
      {render_slot(@inner_block)}<button
        :if={@open}
        type="button"
        phx-click="w:obs_remove"
        phx-value-observation={@observation}
        {[{"phx-value-#{@remove}", @id}]}
        class="ml-0.5 text-ink-3"
        aria-label={"Remove this #{@remove}"}
      >×</button>
    </span>
    """
  end

  attr :ref, :map, required: true

  # A species or taxon, linked to its workbench page.
  defp subject(%{ref: %{level: "species"}} = assigns) do
    ~H"""
    <.link navigate={Paths.species_path(@ref.name, nil)}><Components.sci name={@ref.name} /></.link>
    """
  end

  defp subject(assigns) do
    ~H"""
    <.link navigate={Paths.taxon_path(@ref.path)}>
      <Components.taxon_name taxon={%{level: @ref.level, name: @ref.name}} />
    </.link>
    """
  end

  # A tag's "on" value for a trait the observation shows.
  defp on_value({type, key}, outline) do
    case Enum.find(outline, &(&1.type == type and &1.key == key)) do
      nil -> ""
      row -> "#{type}:#{row.item.id}"
    end
  end

  defp grade("research"), do: "research grade"
  defp grade("needs_id"), do: "needs ID"
  defp grade(grade), do: grade
end
