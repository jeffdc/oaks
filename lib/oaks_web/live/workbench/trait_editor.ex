defmodule OaksWeb.Workbench.TraitEditor do
  @moduledoc """
  The trait editor (wireframe frame A; docs/facts-expansion/
  workbench-v1-step2.md, sections 0 and 3): its components, and the
  handlers of the writing events it and the context panel send, which
  `OaksWeb.Workbench.Writes` calls after its scope check.

  Every event names its target in its params (`target`: `claim:<id>` or
  `character:<key>`; or a claim, value, tag or citation id), and each
  handler checks the target is this page's species' before writing: a
  debounced save flushed on blur may arrive after the selection changed,
  so nothing writes to "whatever is selected now". A write to a character
  with no conclusion makes it, in the write's transaction
  (`Oaks.Workbench.Editing.on_claim/3`).

  Values follow the character's property: terms for a categorical
  character (picked, or added to the property's terms there and then),
  one term for a presence character, a measure in the notation
  `Oaks.Claims.parse_measure/2` reads, and on a hybrid with both parents a
  value relative to them. Sources' claims are edited here too (their
  words, quote, page, URL, stated date and values), and "extract" makes
  or extends a source's claim from words selected in its description.
  """

  use OaksWeb, :html

  alias Oaks.Citations
  alias Oaks.Claims
  alias Oaks.PartialDate
  alias Oaks.Vocabulary
  alias Oaks.Workbench.Editing
  alias Oaks.Workbench.Traits
  alias OaksWeb.Params
  alias OaksWeb.Workbench.Components

  @typedoc "What a handler returns: the socket, or the field and why nothing was saved."
  @type result :: {:ok, Phoenix.LiveView.Socket.t()} | {:error, atom(), String.t()}

  # -- Writing --

  @doc """
  Handles one writing event (`OaksWeb.Workbench.Writes.events/0`) for the
  species page in `socket`, whose scope the gate has checked.
  """
  @spec handle_write(String.t(), map(), Phoenix.LiveView.Socket.t()) :: result()
  def handle_write("w:term", %{"target" => target, "term" => name}, socket) do
    with {:ok, row} <- target_row(socket, target) do
      name = String.trim(name)
      terms = Vocabulary.list_terms(row.item.property_id)

      case Enum.find(terms, &(String.downcase(&1.name) == String.downcase(name))) do
        nil when name == "" ->
          {:error, :term, "type a term"}

        nil ->
          {:ok, assign(socket, :term_offer, %{target: target, name: name})}

        term ->
          on_claim(
            socket,
            target,
            &Claims.add_value(scope(socket), &1.id, term_value(term), opts(socket))
          )
      end
    end
  end

  def handle_write("w:term_add", %{"target" => target, "name" => name}, socket) do
    with {:ok, row} <- target_row(socket, target),
         {:ok, term} <- Vocabulary.add_term(scope(socket), row.item.property_id, name) do
      socket = assign(socket, :term_offer, nil)

      on_claim(
        socket,
        target,
        &Claims.add_value(scope(socket), &1.id, term_value(term), opts(socket))
      )
    end
    |> errors()
  end

  def handle_write("w:term_set", %{"target" => target, "term_id" => id}, socket) do
    with {:ok, row} <- target_row(socket, target),
         %{} = term <-
           Enum.find(Vocabulary.list_terms(row.item.property_id), &(to_string(&1.id) == id)) do
      on_claim(
        socket,
        target,
        &Claims.replace_values(scope(socket), &1.id, [term_value(term)], opts(socket))
      )
    else
      nil -> {:error, :term, "isn't a term of this property"}
      error -> error
    end
  end

  def handle_write("w:measure", %{"target" => target, "text" => text}, socket) do
    with {:ok, row} <- target_row(socket, target),
         {:ok, values} <- measure_values(row, String.trim(text)) do
      on_claim(socket, target, &Claims.replace_values(scope(socket), &1.id, values, opts(socket)))
    end
  end

  def handle_write("w:relative", %{"target" => target, "relation" => relation} = params, socket) do
    value = %{kind: "relative", relation: relation, relative_to_id: blank(params["parent"])}

    with {:ok, _row} <- target_row(socket, target),
         do:
           on_claim(
             socket,
             target,
             &Claims.replace_values(scope(socket), &1.id, [value], opts(socket))
           )
  end

  def handle_write("w:stated", %{"target" => target}, socket) do
    with {:ok, _row} <- target_row(socket, target) do
      socket = assign(socket, :confirm, nil)
      on_claim(socket, target, &Claims.replace_values(scope(socket), &1.id, [], opts(socket)))
    end
  end

  def handle_write("w:value_remove", %{"value" => id}, socket) do
    with {:ok, value} <- value_here(socket, id),
         do: done(socket, Claims.remove_value(scope(socket), value.id))
  end

  def handle_write("w:tag_add", %{"value_id" => id, "value" => tag}, socket) do
    with {:ok, value} <- value_here(socket, id),
         do: done(socket, Claims.add_tag(scope(socket), value.id, tag))
  end

  def handle_write("w:tag_remove", %{"tag" => id}, socket) do
    with {:ok, tag} <- tag_here(socket, id),
         do: done(socket, Claims.remove_tag(scope(socket), tag.id))
  end

  def handle_write("w:note", %{"target" => target, "note" => note}, socket) do
    with {:ok, _row} <- target_row(socket, target),
         do: on_claim(socket, target, &Claims.update_claim(scope(socket), &1.id, %{note: note}))
  end

  def handle_write("w:certainty", %{"target" => target, "certainty" => certainty}, socket) do
    with {:ok, _row} <- target_row(socket, target),
         do:
           on_claim(
             socket,
             target,
             &Claims.update_claim(scope(socket), &1.id, %{certainty: certainty})
           )
  end

  def handle_write("w:cite", %{"target" => target} = params, socket) do
    with {:ok, _row} <- target_row(socket, target),
         {:ok, cited} <- cited(socket, params) do
      socket = assign(socket, :cite_picker, nil)
      done(socket, Editing.cite(scope(socket), editing_target(socket, target), cited))
    end
  end

  def handle_write("w:uncite", %{"citation" => id}, socket) do
    with {:ok, citation} <- citation_here(socket, id),
         do: done(socket, Citations.delete_citation(scope(socket), citation.id))
  end

  def handle_write("w:use", %{"claim" => id}, socket) do
    with {:ok, item} <- claim_here(socket, id),
         %{place: {:character, key}} <- item,
         {:ok, row} <- row_here(socket, key) do
      species = socket.assigns.workspace.species
      done(socket, Editing.use_claim(scope(socket), species.id, row.item.id, item.claim.id))
    else
      %{} -> {:error, :use, "only a trait's claim can be used"}
      error -> error
    end
  end

  def handle_write("w:delete_claim", %{"claim" => id}, socket) do
    with {:ok, item} <- claim_here(socket, id) do
      socket = assign(socket, confirm: nil, editing_claim: nil)
      done(socket, Editing.delete_claim(scope(socket), item.claim.id))
    end
  end

  def handle_write("w:claim_update", %{"claim" => id, "claim_form" => form}, socket) do
    with {:ok, item} <- claim_here(socket, id),
         {:ok, attrs} <- claim_attrs(form) do
      done(socket, Claims.update_claim(scope(socket), item.claim.id, attrs))
    end
  end

  def handle_write(
        "w:claim_create",
        %{"character" => key, "source" => source, "words" => words},
        socket
      ) do
    with {:ok, row} <- row_here(socket, key) do
      result =
        Claims.create_claim(scope(socket), %{
          source_id: source,
          species_id: socket.assigns.workspace.species.id,
          kind: "trait",
          character_id: row.item.id,
          value_as_written: words
        })

      with {:ok, claim} <- result, do: {:ok, assign(socket, :editing_claim, claim.id)}
    end
    |> errors()
  end

  def handle_write(
        "w:extract",
        %{"character" => key, "source" => source, "words" => words},
        socket
      ) do
    with {:ok, row} <- row_here(socket, key),
         source_id when is_integer(source_id) <- Params.int(source),
         species_id = socket.assigns.workspace.species.id,
         {:ok, claim} <- Editing.extract(scope(socket), species_id, source_id, row.item.id, words) do
      {:ok, assign(socket, :editing_claim, claim.id)}
    else
      nil -> {:error, :extract, "isn't a source"}
      error -> errors(error)
    end
  end

  def handle_write(_event, _params, _socket), do: {:error, :event, "the event is missing a field"}

  # -- Targets: each checked to be this page's species' --

  defp target_row(socket, "claim:" <> id) do
    with {:ok, item} <- claim_here(socket, id),
         %{place: {:character, key}} <- item do
      row_here(socket, key)
    else
      %{} -> {:error, :target, "isn't a trait's claim"}
      error -> error
    end
  end

  defp target_row(socket, "character:" <> key), do: row_here(socket, key)
  defp target_row(_socket, _target), do: {:error, :target, "isn't a claim or a character"}

  defp row_here(socket, key) do
    case Enum.find(socket.assigns.workspace.outline, &(&1.type == :character and &1.key == key)) do
      nil -> {:error, :target, "isn't a character"}
      row -> {:ok, row}
    end
  end

  defp claim_here(socket, id) do
    case Enum.find(socket.assigns.workspace.claims, &(to_string(&1.claim.id) == to_string(id))) do
      nil -> {:error, :target, "isn't a claim on this species"}
      item -> {:ok, item}
    end
  end

  defp value_here(socket, id) do
    socket.assigns.workspace.claims
    |> Enum.flat_map(& &1.claim.values)
    |> Enum.find(&(to_string(&1.id) == to_string(id)))
    |> found(:value)
  end

  defp tag_here(socket, id) do
    socket.assigns.workspace.claims
    |> Enum.flat_map(& &1.claim.values)
    |> Enum.flat_map(& &1.tags)
    |> Enum.find(&(to_string(&1.id) == to_string(id)))
    |> found(:tag)
  end

  defp citation_here(socket, id) do
    socket.assigns.workspace.citations
    |> Map.values()
    |> List.flatten()
    |> Enum.find(&(to_string(&1.id) == to_string(id)))
    |> found(:citation)
  end

  defp found(nil, field), do: {:error, field, "isn't on this species"}
  defp found(row, _field), do: {:ok, row}

  # What a citation cites: a claim of this species, a material on it (whole,
  # or a passage given by its quote and where the browser thought it
  # starts) or an observation.
  defp cited(socket, %{"cited" => "claim:" <> id}) do
    with {:ok, item} <- claim_here(socket, id), do: {:ok, {:claim, item.claim.id}}
  end

  defp cited(socket, %{"cited" => "material:" <> id} = params) do
    with {:ok, material} <- material_here(socket, id) do
      case params do
        %{"quote" => quote} when is_binary(quote) and quote != "" ->
          {:ok, {:passage, material.id, quote, hint(params["hint"])}}

        _ ->
          {:ok, {:material, material.id}}
      end
    end
  end

  defp cited(_socket, %{"cited" => "observation:" <> n}) do
    case Oaks.Workbench.observation_id(n) do
      nil -> {:error, :cite, "isn't an iNat observation"}
      id -> {:ok, {:observation, id}}
    end
  end

  defp cited(_socket, _params), do: {:error, :cite, "names nothing to cite"}

  defp material_here(socket, id) do
    socket.assigns.workspace.material
    |> Enum.flat_map(&[&1.material | &1.duplicates])
    |> Enum.find(&(to_string(&1.id) == to_string(id)))
    |> found(:cite)
  end

  defp hint(n), do: Params.int(n) || 0

  defp editing_target(socket, "character:" <> key) do
    {:ok, row} = row_here(socket, key)
    {:character, socket.assigns.workspace.species.id, row.item.id}
  end

  defp editing_target(_socket, "claim:" <> id), do: {:claim, Params.int(id)}

  defp on_claim(socket, target, fun),
    do: done(socket, Editing.on_claim(scope(socket), editing_target(socket, target), fun))

  defp done(socket, {:ok, _}), do: {:ok, socket}
  defp done(_socket, error), do: errors(error)

  # Why nothing was saved, as a field and a message for under it.
  defp errors({:ok, _} = ok), do: ok
  defp errors({:error, field, message}) when is_atom(field), do: {:error, field, message}

  defp errors({:error, %Ecto.Changeset{} = changeset}) do
    case changeset.errors do
      [{field, error} | _] -> {:error, field, "#{field} #{translate_error(error)}"}
      [] -> {:error, :save, "couldn't be saved"}
    end
  end

  defp errors({:error, :not_oak_compendium}),
    do: {:error, :cite, "only Oak Compendium's conclusions and sections cite"}

  defp errors({:error, :no_values}), do: {:error, :use, "the claim has no parsed values: cite it"}
  defp errors({:error, :unauthorized}), do: {:error, :save, "log in to edit"}
  defp errors({:error, reason}), do: {:error, :save, "couldn't be saved (#{inspect(reason)})"}

  defp term_value(term), do: %{kind: "term", term_id: term.id}

  # A measure field's values: none when it is emptied, else the measure it
  # reads as, or why it doesn't.
  defp measure_values(_row, ""), do: {:ok, []}

  defp measure_values(row, text) do
    case Claims.parse_measure(text, row.item) do
      {:ok, measure} -> {:ok, [measure]}
      {:error, message} -> {:error, :measure, message}
    end
  end

  defp blank(""), do: nil
  defp blank(value), do: value

  # A source's claim's fields from its form; the stated date as typed
  # (`1897`, `1897-05` or `1897-05-14`).
  defp claim_attrs(form) do
    base = Map.take(form, ~w(value_as_written quote page url))

    case String.trim(form["stated"] || "") do
      "" ->
        {:ok, Map.merge(base, %{"stated_date" => nil, "stated_precision" => nil})}

      text ->
        case PartialDate.parse(text) do
          {:ok, {date, precision}} ->
            {:ok, Map.merge(base, %{"stated_date" => date, "stated_precision" => precision})}

          :error ->
            {:error, :stated, "the stated date is a year, year-month or full date"}
        end
    end
  end

  defp scope(socket), do: socket.assigns.current_scope
  defp opts(socket), do: Editing.value_opts(socket.assigns.workspace.species.id)

  @doc "The editor's read model for a character row (`Oaks.Workbench.Traits.editor/2`)."
  defdelegate editor(workspace, row), to: Traits

  # -- Components --

  # How long a text field waits after the last key before it saves;
  # LiveView flushes it on blur.
  @debounce "600"

  @doc "The debounce of the editor's text fields, in milliseconds."
  @spec debounce() :: String.t()
  def debounce, do: @debounce

  @doc """
  The trait editor for the selected character (`Oaks.Workbench.Traits.editor/2`):
  its header with the saved state, the parents' conclusions on a hybrid,
  the values, note, how sure, citations, Jeff's view over time and Delete.
  Its root carries `data-cite-target`, which the `c` key and the cite
  buttons read.
  """
  attr :editor, :map, required: true
  attr :save_error, :map, required: true
  attr :term_offer, :map, default: nil
  attr :confirm, :any, default: nil
  attr :warning, :map, default: nil, doc: "the delete warning, while confirming"

  def editor(assigns) do
    assigns =
      assign(assigns,
        claim: assigns.editor.conclusion && assigns.editor.conclusion.claim,
        first_parent: Enum.at(assigns.editor.parent_conclusions, 0),
        second_parent: Enum.at(assigns.editor.parent_conclusions, 1)
      )

    ~H"""
    <section
      id="trait-editor"
      class="order-first min-w-0 border-r border-rule bg-paper px-4 py-3 md:order-none"
      data-cite-target={@editor.target}
      data-character={@editor.row.key}
      aria-label="Trait editor"
    >
      <p class="text-ink-3">{Enum.map_join(@editor.row.chain, " › ", & &1.name)}</p>
      <h2 class="text-base font-semibold">
        {@editor.row.label} <span class="font-normal text-ink-3">Oak Compendium</span>
      </h2>
      <p class="text-ink-3">
        {@editor.kind}<span :if={@editor.unit}> · {@editor.unit}</span><span :if={
          @editor.character.property.definition
        }> · {@editor.character.property.definition}</span>
      </p>
      <.saved_state claim={@claim} save_error={@save_error} />

      <.parent_conclusion :if={@first_parent} parent={@first_parent} />
      <Components.heading title="Values" />
      <.values_editor
        editor={@editor}
        save_error={@save_error}
        term_offer={@term_offer}
        confirm={@confirm}
        first
      />
      <.parent_conclusion :if={@second_parent} parent={@second_parent} />

      <Components.heading title="Note and how sure" />
      <form id="conclusion-note" phx-change="w:note" phx-submit="w:note">
        <input type="hidden" name="target" value={@editor.target} />
        <textarea
          name="note"
          rows="2"
          phx-debounce={debounce()}
          class="w-full border border-ink-3/50 bg-white px-1.5"
          placeholder="A note"
        >{Phoenix.HTML.Form.normalize_value("textarea", @claim && @claim.note)}</textarea>
        <.saving />
      </form>
      <.field_error save_error={@save_error} field={:note} />
      <form id="conclusion-certainty" phx-change="w:certainty">
        <input type="hidden" name="target" value={@editor.target} />
        <label class="text-ink-2">
          How sure
          <select name="certainty" class="border border-ink-3/50 bg-white">
            {Phoenix.HTML.Form.options_for_select(
              [{"none", ""}, {"sure", 4}, {"probable", 3}, {"tentative", 2}, {"unconfirmed", 1}],
              @claim && @claim.certainty
            )}
          </select>
        </label>
        <.saving />
      </form>

      <Components.heading title="Citations">
        <:note>
          <button type="button" phx-click="wb:cite_picker" class="text-pencil">
            <OaksWeb.Workbench.Layouts.kbd>@</OaksWeb.Workbench.Layouts.kbd>
            cite…
          </button>
        </:note>
      </Components.heading>
      <.chips chips={@editor.citations} />
      <.field_error save_error={@save_error} field={:cite} />
      <.field_error save_error={@save_error} field={:use} />

      <Components.heading title="Jeff's view over time" />
      <.over_time over_time={@editor.over_time} />

      <div :if={@claim} class="mt-4 border-t border-rule pt-2">
        <.delete_confirm
          :if={@confirm == {:delete, @claim.id}}
          warning={@warning}
          claim={@claim}
          noun="conclusion"
        />
        <button
          :if={@confirm != {:delete, @claim.id}}
          type="button"
          phx-click="wb:confirm"
          phx-value-what="delete"
          phx-value-claim={@claim.id}
          class="text-ink-2 underline"
        >
          Delete this conclusion
        </button>
      </div>
    </section>
    """
  end

  attr :parent, :map, required: true

  defp parent_conclusion(assigns) do
    ~H"""
    <p class="mt-2 border-l border-rule pl-2 text-ink-2" data-parent-conclusion={@parent.id}>
      <Components.sci name={@parent.name} />: {@parent.shown || "no conclusion yet"}
    </p>
    """
  end

  @doc """
  The saved state: "saved hh:mm:ss" from the claim's `updated_at`, or why
  the last change wasn't saved. Each form shows "saving…" while its change
  is in flight (`saving/1`).
  """
  attr :claim, :any, required: true
  attr :save_error, :map, required: true

  def saved_state(assigns) do
    ~H"""
    <p id="saved-state" class="text-xs text-ink-3" aria-live="polite">
      <%= cond do %>
        <% @save_error != %{} -> %>
          <span class="text-ink">not saved: {@save_error |> Map.values() |> hd()}</span>
        <% @claim -> %>
          saved {Calendar.strftime(@claim.updated_at, "%H:%M:%S")}
        <% true -> %>
          nothing yet: the first change makes the conclusion
      <% end %>
    </p>
    """
  end

  defp saving(assigns) do
    ~H"""
    <span class="hidden text-xs text-ink-3 phx-change-loading:inline">saving…</span>
    """
  end

  attr :save_error, :map, required: true
  attr :field, :atom, required: true

  defp field_error(assigns) do
    ~H"""
    <p :if={@save_error[@field]} class="text-xs text-ink" data-field-error={@field}>
      not saved: {@save_error[@field]}
    </p>
    """
  end

  @doc """
  A claim's values, entered by its character's property: picked or added
  terms, a presence's terms as buttons, a measure in its notation, and on
  a hybrid with both parents a value relative to them. Used for Oak
  Compendium's conclusion and for a source's claim.
  """
  attr :editor, :map, required: true
  attr :save_error, :map, required: true
  attr :term_offer, :map, default: nil
  attr :confirm, :any, default: nil
  attr :first, :boolean, default: false, doc: "its first field is the editor's (the e key)"

  def values_editor(assigns) do
    assigns =
      assign(assigns,
        relative?: Enum.any?(assigns.editor.values, &(&1.value.kind == "relative")),
        stated?: Enum.any?(assigns.editor.values, &(&1.value.kind != "relative")),
        measure: Enum.find(assigns.editor.values, &(&1.value.kind == "measure"))
      )

    ~H"""
    <div class="values" id={"values-#{@editor.dom_id}"}>
      <.relative_choice
        :if={@editor.parents != []}
        editor={@editor}
        relative?={@relative?}
        stated?={@stated?}
        confirm={@confirm}
      />
      <ul :if={@editor.kind in ~w(categorical presence)}>
        <li :for={v <- @editor.values} class="py-0.5" data-value={v.value.id} tabindex="0">
          <span>{v.text}</span>
          <button
            type="button"
            phx-click="w:value_remove"
            phx-value-value={v.value.id}
            class="ml-1 text-ink-3"
            aria-label={"Remove #{v.text}"}
          >
            ×
          </button>
          <.tags value={v.value} />
        </li>
      </ul>
      <%= if !@relative? do %>
        <.term_picker
          :if={@editor.kind == "categorical"}
          editor={@editor}
          term_offer={@term_offer}
          first={@first}
        />
        <.presence_buttons :if={@editor.kind == "presence"} editor={@editor} first={@first} />
        <.measure_input
          :if={@editor.kind in ~w(measure count)}
          editor={@editor}
          measure={@measure}
          first={@first}
        />
      <% end %>
      <.field_error save_error={@save_error} field={:term} />
      <.field_error save_error={@save_error} field={:measure} />
      <.field_error save_error={@save_error} field={:kind} />
      <.field_error save_error={@save_error} field={:relation} />
    </div>
    """
  end

  attr :value, :map, required: true

  defp tags(assigns) do
    ~H"""
    <span class="ml-2">
      <span :for={tag <- @value.tags} class="mr-1 border border-rule px-1 text-xs" data-tag={tag.id}>
        {tag.tag}<button
          type="button"
          phx-click="w:tag_remove"
          phx-value-tag={tag.id}
          class="ml-0.5 text-ink-3"
          aria-label={"Remove the tag #{tag.tag}"}
        >×</button>
      </span>
      <input
        type="text"
        id={"tag-input-#{@value.id}"}
        phx-hook="TagInput"
        data-add-event="w:tag_add"
        data-params={Jason.encode!(%{value_id: @value.id})}
        data-tag-input
        list="value-tags"
        placeholder="# tag"
        class="w-24 border border-ink-3/40 bg-white px-1 text-xs"
      />
    </span>
    """
  end

  attr :editor, :map, required: true
  attr :term_offer, :map, default: nil
  attr :first, :boolean, default: false

  defp term_picker(assigns) do
    ~H"""
    <form id={"term-picker-#{@editor.dom_id}"} phx-submit="w:term" class="mt-1">
      <input type="hidden" name="target" value={@editor.target} />
      <input
        type="text"
        name="term"
        list={"terms-#{@editor.dom_id}"}
        autocomplete="off"
        placeholder={"a term of #{@editor.character.property.name}, Enter adds it"}
        data-editor-first={@first}
        class="w-64 border border-ink-3/50 bg-white px-1.5"
      />
      <datalist id={"terms-#{@editor.dom_id}"}>
        <option :for={term <- @editor.terms} value={term.name} />
      </datalist>
    </form>
    <p :if={@term_offer && @term_offer.target == @editor.target} class="mt-1" id="term-offer">
      <button
        type="button"
        phx-click="w:term_add"
        phx-value-target={@editor.target}
        phx-value-name={@term_offer.name}
        class="text-pencil underline"
      >
        Add '{@term_offer.name}' to {@editor.character.property.name}'s terms
      </button>
      <span class="text-ink-3">(offered on every character of that property)</span>
      <button type="button" phx-click="wb:term_offer_cancel" class="ml-2 text-ink-3">Cancel</button>
    </p>
    """
  end

  attr :editor, :map, required: true
  attr :first, :boolean, default: false

  defp presence_buttons(assigns) do
    assigns = assign(assigns, :chosen, MapSet.new(assigns.editor.values, & &1.value.term_id))

    ~H"""
    <p class="mt-1 flex flex-wrap gap-2">
      <button
        :for={{term, i} <- Enum.with_index(@editor.terms)}
        type="button"
        phx-click="w:term_set"
        phx-value-target={@editor.target}
        phx-value-term_id={term.id}
        aria-pressed={to_string(MapSet.member?(@chosen, term.id))}
        data-editor-first={@first and i == 0}
        class="border border-ink-3/50 bg-white px-2 aria-pressed:bg-pencil/20 aria-pressed:font-semibold"
      >
        {term.name}
      </button>
    </p>
    """
  end

  attr :editor, :map, required: true
  attr :measure, :map, default: nil
  attr :first, :boolean, default: false

  defp measure_input(assigns) do
    ~H"""
    <form id={"measure-#{@editor.dom_id}"} phx-change="w:measure" phx-submit="w:measure" class="mt-1">
      <input type="hidden" name="target" value={@editor.target} />
      <input
        type="text"
        name="text"
        value={@measure && @measure.text}
        phx-debounce={debounce()}
        autocomplete="off"
        placeholder={if @editor.kind == "count", do: "(2)3–4(5)", else: "(2)3–4(5) #{@editor.unit}"}
        data-editor-first={@first}
        class="w-56 border border-ink-3/50 bg-white px-1.5"
      />
      <span :if={@measure} class="ml-2 text-ink-2" data-measure-parse>{Oaks.Workbench.measure_spelled(
        @measure.value
      )}</span>
      <.saving />
    </form>
    <.tags :if={@measure} value={@measure.value} />
    """
  end

  attr :editor, :map, required: true
  attr :relative?, :boolean, required: true
  attr :stated?, :boolean, required: true
  attr :confirm, :any, default: nil

  # On a hybrid with both parents: intermediate, like one parent, beyond
  # both, or stated. Switching away from values already there asks first.
  defp relative_choice(assigns) do
    [p1, p2] = assigns.editor.parents
    current = Enum.find(assigns.editor.values, &(&1.value.kind == "relative"))

    choices = [
      {"intermediate", nil, "intermediate"},
      {"like_parent", p1.id, "like Q. #{p1.name}"},
      {"like_parent", p2.id, "like Q. #{p2.name}"},
      {"beyond_parents", nil, "beyond both"}
    ]

    assigns = assign(assigns, choices: choices, current: current && current.value)

    ~H"""
    <p class="mt-1 flex flex-wrap items-center gap-2" data-relative-choice>
      <%= for {relation, parent, label} <- @choices do %>
        <button
          type="button"
          phx-click={
            if @stated?,
              do:
                JS.push("wb:confirm", value: %{what: "relative", relation: relation, parent: parent}),
              else:
                JS.push("w:relative",
                  value: %{target: @editor.target, relation: relation, parent: parent}
                )
          }
          aria-pressed={
            to_string(
              @current != nil and @current.relation == relation and
                @current.relative_to_id == parent
            )
          }
          class="border border-ink-3/50 bg-white px-2 aria-pressed:bg-pencil/20 aria-pressed:font-semibold"
        >
          {label}
        </button>
      <% end %>
      <button
        :if={@relative?}
        type="button"
        phx-click={JS.push("wb:confirm", value: %{what: "stated"})}
        class="text-pencil underline"
      >
        state it
      </button>
    </p>
    <p :if={match?({:relative, _, _}, @confirm)} class="mt-1" id="confirm-relative">
      Replace the stated values with a relative one?
      <button
        type="button"
        phx-click={
          JS.push("w:relative",
            value: %{
              target: @editor.target,
              relation: elem(@confirm, 1),
              parent: elem(@confirm, 2)
            }
          )
        }
        class="ml-1 underline"
      >
        Replace
      </button>
      <button type="button" phx-click="wb:keep" class="ml-1 underline">Keep</button>
    </p>
    <p :if={@confirm == :stated} class="mt-1" id="confirm-stated">
      Remove the relative value and state it?
      <button
        type="button"
        phx-click="w:stated"
        phx-value-target={@editor.target}
        class="ml-1 underline"
      >
        Remove
      </button>
      <button type="button" phx-click="wb:keep" class="ml-1 underline">Keep</button>
    </p>
    """
  end

  attr :chips, :list, required: true

  defp chips(assigns) do
    ~H"""
    <p :if={@chips == []} class="text-ink-3" id="no-citation">no citation</p>
    <ul>
      <li :for={chip <- @chips} class="py-0.5" data-citation={chip.id}>
        <a
          :if={chip.url}
          href={chip.url}
          target="_blank"
          rel="noopener noreferrer"
          class="text-pencil"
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
          class="ml-1 text-ink-3"
          aria-label="Remove this citation"
        >
          ×
        </button>
      </li>
    </ul>
    """
  end

  attr :over_time, :map, required: true

  defp over_time(assigns) do
    ~H"""
    <p :if={@over_time.claims == [] and @over_time.material == []} class="text-ink-3">
      Nothing of Jeff's on this character yet.
    </p>
    <div
      :for={item <- @over_time.claims}
      class="py-0.5"
      tabindex="0"
      data-cite={"claim:#{item.claim.id}"}
    >
      <span class="text-ink-3">
        {if item.claim.stated_date,
          do: Oaks.PartialDate.format(item.claim.stated_date, item.claim.stated_precision),
          else: "undated"}
      </span>
      {item.shown}
      <.cite_button cited={"claim:#{item.claim.id}"} />
    </div>
    <div
      :for={item <- @over_time.material}
      class="py-0.5"
      tabindex="0"
      data-cite={"material:#{item.material.id}"}
    >
      <span class="text-ink-3">{item.material.written_on || "undated"}</span>
      <span class="font-mono text-ink-3">{item.material.external_key || "##{item.material.id}"}</span>
      <span class="whitespace-pre-wrap">{item.material.text}</span>
      <.cite_button cited={"material:#{item.material.id}"} />
    </div>
    """
  end

  @doc """
  A cite button: the `WorkbenchKeys` hook sends `w:cite` into the open
  editor's target, with the selected passage when the button's card has
  one selected.
  """
  attr :cited, :string, required: true
  attr :label, :string, default: "cite"

  def cite_button(assigns) do
    ~H"""
    <button type="button" data-cite-button data-cited={@cited} class="ml-1 text-pencil">
      {@label}
    </button>
    """
  end

  attr :claim, :map, required: true
  attr :warning, :map, default: nil
  attr :noun, :string, required: true

  defp delete_confirm(assigns) do
    ~H"""
    <p id="confirm-delete" role="alert">
      Delete this {@noun}, its {@warning.values} values and {@warning.citations} citations?
      <span :if={@warning.cited_by != []}>
        It is cited by {Enum.join(@warning.cited_by, ", ")}, whose citations go too.
      </span>
      <button
        type="button"
        phx-click="w:delete_claim"
        phx-value-claim={@claim.id}
        class="ml-1 font-semibold underline"
      >
        Delete
      </button>
      <button type="button" phx-click="wb:keep" class="ml-1 underline">Keep</button>
    </p>
    """
  end

  @doc """
  A source's claim's edit form, under the claim in the context panel: its
  words, quote, page, URL and stated date, saved on change, its values,
  and Delete with the same warning.
  """
  attr :claim_editor, :map, required: true
  attr :save_error, :map, required: true
  attr :term_offer, :map, default: nil
  attr :confirm, :any, default: nil
  attr :warning, :map, default: nil

  def claim_form(assigns) do
    assigns = assign(assigns, :claim, assigns.claim_editor.item.claim)

    ~H"""
    <div id={"claim-form-#{@claim.id}"} class="mt-1 border-t border-rule pt-1">
      <form id={"claim-fields-#{@claim.id}"} phx-change="w:claim_update" phx-submit="w:claim_update">
        <input type="hidden" name="claim" value={@claim.id} />
        <label class="block text-ink-2">
          Words <textarea
            name="claim_form[value_as_written]"
            rows="2"
            phx-debounce={debounce()}
            class="w-full border border-ink-3/50 bg-white px-1.5"
          >{Phoenix.HTML.Form.normalize_value("textarea", @claim.value_as_written)}</textarea>
        </label>
        <label class="block text-ink-2">
          Quote <textarea
            name="claim_form[quote]"
            rows="1"
            phx-debounce={debounce()}
            class="w-full border border-ink-3/50 bg-white px-1.5"
          >{Phoenix.HTML.Form.normalize_value("textarea", @claim.quote)}</textarea>
        </label>
        <span class="flex flex-wrap gap-2">
          <label class="text-ink-2">
            Page
            <input
              name="claim_form[page]"
              value={@claim.page}
              phx-debounce={debounce()}
              class="w-16 border border-ink-3/50 bg-white px-1"
            />
          </label>
          <label class="text-ink-2">
            Stated
            <input
              name="claim_form[stated]"
              value={
                @claim.stated_date &&
                  Oaks.PartialDate.format(@claim.stated_date, @claim.stated_precision)
              }
              phx-debounce={debounce()}
              placeholder="1897-05"
              class="w-24 border border-ink-3/50 bg-white px-1"
            />
          </label>
          <label class="text-ink-2">
            URL
            <input
              name="claim_form[url]"
              value={@claim.url}
              phx-debounce={debounce()}
              class="w-48 border border-ink-3/50 bg-white px-1"
            />
          </label>
        </span>
        <.saving />
      </form>
      <.field_error
        :for={field <- [:value_as_written, :stated, :url, :page]}
        save_error={@save_error}
        field={field}
      />
      <p class="text-xs text-ink-3">Values</p>
      <.values_editor
        editor={@claim_editor}
        save_error={@save_error}
        term_offer={@term_offer}
        confirm={@confirm}
      />
      <p class="mt-1">
        <.delete_confirm
          :if={@confirm == {:delete, @claim.id}}
          warning={@warning}
          claim={@claim}
          noun="claim"
        />
        <button
          :if={@confirm != {:delete, @claim.id}}
          type="button"
          phx-click="wb:confirm"
          phx-value-what="delete"
          phx-value-claim={@claim.id}
          class="text-ink-2 underline"
        >
          Delete this claim
        </button>
        <button type="button" phx-click="wb:edit_claim" class="ml-2 text-ink-3">Done</button>
      </p>
    </div>
    """
  end

  @doc """
  The form that adds a source's claim on the selected character: a source
  and its words. Its values are chosen once it exists.
  """
  attr :character, :string, required: true
  attr :sources, :list, required: true
  attr :save_error, :map, required: true

  def new_claim_form(assigns) do
    ~H"""
    <details id="new-claim" class="mt-1">
      <summary class="cursor-pointer text-pencil">+ a source's claim</summary>
      <form id="new-claim-form" phx-submit="w:claim_create" class="mt-1">
        <input type="hidden" name="character" value={@character} />
        <select name="source" class="border border-ink-3/50 bg-white">
          <option :for={source <- @sources} value={source.id}>{source.name}</option>
        </select>
        <input
          name="words"
          placeholder="the source's words"
          class="w-64 border border-ink-3/50 bg-white px-1.5"
        />
        <button type="submit" class="text-pencil">Add</button>
      </form>
      <.field_error save_error={@save_error} field={:character_id} />
      <.field_error save_error={@save_error} field={:source_id} />
    </details>
    """
  end
end
