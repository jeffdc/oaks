defmodule OaksWeb.Workbench.TraitEditor do
  @moduledoc """
  The trait editor: its components, and the handlers of the writing events it
  and the context panel send, which `OaksWeb.Workbench.Writes` calls after its
  scope check.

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
  words, quote, page, URL, stated date and values), "extract" makes or
  extends a source's claim from words selected in its description, and a
  source's claim is checked or unchecked, or all of a source's on the
  species checked at once.
  """

  use OaksWeb, :html

  alias Oaks.Citations
  alias Oaks.Claims
  alias Oaks.PartialDate
  alias Oaks.Vocabulary
  alias Oaks.Workbench.Editing
  alias Oaks.Workbench.Traits
  alias OaksWeb.Params
  alias OaksWeb.Workbench.{Components, ObservationEditor, Style, Writes}

  import Phoenix.LiveView, only: [push_event: 3]

  @typedoc """
  What a handler returns: the socket after a write, the socket when nothing
  was written (an offer to add a new term or tag), or the field and why
  nothing was saved.
  """
  @type result ::
          {:ok, Phoenix.LiveView.Socket.t()}
          | {:noop, Phoenix.LiveView.Socket.t()}
          | {:error, atom(), String.t()}

  # -- Writing --

  @doc """
  Handles one writing event (`OaksWeb.Workbench.Writes.events/0`) for the
  species page in `socket`, whose scope the gate has checked.
  """
  @spec handle_write(String.t(), map(), Phoenix.LiveView.Socket.t()) :: result()
  # Enter in a term picker: the highlighted term, or when that is the new
  # one, the offer to add it, never the new term itself; so is a click on
  # the new one (`new`).
  def handle_write("w:term", %{"target" => target, "term" => name} = params, socket) do
    with {:ok, row} <- target_row(socket, target) do
      terms = Vocabulary.list_terms(row.item.property_id)

      case choice(socket, params, terms, name) do
        {:new, name} -> {:noop, offer(socket, params["picker"], name, terms)}
        %Vocabulary.Term{} = term -> add_term(socket, target, term, params["picker"])
        nil -> {:error, :term, "type a term"}
      end
    end
  end

  # A term clicked in a picker's options or its offer.
  def handle_write("w:term_pick", %{"target" => target, "term_id" => id} = params, socket) do
    with {:ok, row} <- target_row(socket, target) do
      case Enum.find(Vocabulary.list_terms(row.item.property_id), &(to_string(&1.id) == id)) do
        nil -> {:error, :term, "isn't a term of this property"}
        term -> add_term(socket, target, term, params["picker"])
      end
    end
  end

  def handle_write("w:term_add", %{"target" => target, "name" => name}, socket) do
    with {:ok, row} <- target_row(socket, target),
         {:ok, term} <- Vocabulary.add_term(scope(socket), row.item.property_id, name) do
      add_term(socket, target, term, nil)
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

  def handle_write("w:value_remove", %{"id" => id}, socket) do
    with {:ok, value} <- value_here(socket, id),
         do: done(socket, Claims.remove_value(scope(socket), value.id))
  end

  # Enter in a tag picker: the highlighted tag, or the new one, offered
  # first when tags close to it exist (so is a click on the new one,
  # `new`); a click on a tag (`pick`) adds what it names.
  def handle_write("w:tag_add", %{"value_id" => id, "tag" => text} = params, socket) do
    with {:ok, value} <- value_here(socket, id) do
      tags = socket.assigns.value_tags
      picker = params["picker"]

      case pick(socket, params, tags, text) do
        nil -> {:noop, socket}
        {:new, text} -> new_tag(socket, value, text, tags, picker)
        tag -> add_tag(socket, value, tag, picker)
      end
    end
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
         {:ok, cited} <- Writes.cited(socket, params) do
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

  def handle_write("w:check", %{"claim" => id}, socket) do
    with {:ok, item} <- source_claim_here(socket, id) do
      if item.claim.checked_at,
        do: done(socket, Claims.uncheck_claim(scope(socket), item.claim.id)),
        else: done(socket, Claims.check_claim(scope(socket), item.claim.id))
    end
  end

  def handle_write("w:check_source", %{"claim" => id}, socket) do
    with {:ok, item} <- source_claim_here(socket, id) do
      species = socket.assigns.workspace.species
      done(socket, Claims.check_source_claims(scope(socket), species.id, item.claim.source_id))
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

  # A source's claim on this species, to check: Oak Compendium's are Jeff's.
  defp source_claim_here(socket, id) do
    case claim_here(socket, id) do
      {:ok, %{source: %{kind: "oak_compendium"}}} ->
        {:error, :check, "only a source's claim is checked"}

      {:ok, item} ->
        {:ok, item}

      {:error, _field, message} ->
        {:error, :check, message}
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

  defp editing_target(socket, "character:" <> key) do
    {:ok, row} = row_here(socket, key)
    {:character, socket.assigns.workspace.species.id, row.item.id}
  end

  defp editing_target(_socket, "claim:" <> id), do: {:claim, Params.int(id)}

  defp on_claim(socket, target, fun),
    do: done(socket, Editing.on_claim(scope(socket), editing_target(socket, target), fun))

  defp done(socket, {:ok, _}), do: {:ok, socket}
  defp done(_socket, error), do: errors(error)

  defp errors(result), do: Writes.errors(result)

  defp term_value(term), do: %{kind: "term", term_id: term.id}

  # A term the claim already has is left as it is.
  defp add_term(socket, target, term, picker) do
    if chosen?(socket, target, term) do
      {:ok, clear_picker(socket, picker)}
    else
      with {:ok, socket} <-
             on_claim(
               socket,
               target,
               &Claims.add_value(scope(socket), &1.id, term_value(term), opts(socket))
             ),
           do: {:ok, clear_picker(socket, picker)}
    end
  end

  # Whether a target's claim already has the term, which its picker then
  # leaves out. A character with no claim yet has none.
  defp chosen?(socket, "claim:" <> id, %Vocabulary.Term{id: term_id}) do
    case claim_here(socket, id) do
      {:ok, item} -> Enum.any?(item.claim.values, &(&1.term_id == term_id))
      _error -> false
    end
  end

  defp chosen?(_socket, _target, _option), do: false

  # A new tag is added straight away unless tags close to it exist.
  defp new_tag(socket, value, text, tags, picker) do
    if Vocabulary.similar_names(tags, text) == [],
      do: add_tag(socket, value, text, picker),
      else: {:noop, offer(socket, picker, text, tags)}
  end

  defp add_tag(socket, value, tag, picker) do
    with {:ok, socket} <- done(socket, Claims.add_tag(scope(socket), value.id, tag)),
         do: {:ok, clear_picker(socket, picker)}
  end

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

  # -- Pickers --

  # An observation's pickers (`OaksWeb.Workbench.ObservationEditor`): its taxon
  # or a look-alike, a trait, and a tag.
  @observation_kinds ~w(subject trait observation_tag)

  @typedoc """
  The term or tag picker being typed in (the page's `picker`): its input's
  id, what is typed (trimmed), the options it matches (`Oaks.Vocabulary.match_names/2`:
  terms or tags, then `{:new, text}` unless one equals it; with nothing
  typed, all of a term picker's terms), the highlighted
  one, whether they show, and, once Jeff picks the new one, the offer to
  add it, with the names close to it (`Oaks.Vocabulary.similar_names/3`)
  to pick instead.
  """
  @type picker :: %{
          id: String.t(),
          query: String.t(),
          options: [option()],
          cursor: non_neg_integer(),
          open: boolean(),
          offer: nil | %{name: String.t(), similar: [Vocabulary.Term.t() | String.t()]}
        }
  @type option :: Vocabulary.Term.t() | String.t() | {:new, String.t()}

  @doc """
  Handles a picker's own events, which write nothing: `wb:pick_query` (what
  is typed changed: its options again, the first highlighted),
  `wb:pick_move` (`by` one, the arrow keys, sent with the `query` typed: a
  move made before the picker shows that query is dropped, so it never
  moves among stale options), `wb:pick_close` (Esc or leaving the input,
  `blur`: the options hide, and Enter still picks the highlighted one),
  `wb:pick_focus` (the input is focused again) and `wb:pick_cancel` (the
  offer's Cancel: all of it goes). After leaving the input, a query is
  dropped until it is focused again: leaving it flushes the debounced
  query after the close, which would open the options on an input no one
  is in. Anything else is ignored.
  """
  @spec handle_picker(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          Phoenix.LiveView.Socket.t()
  def handle_picker(
        "wb:pick_query",
        %{"picker" => id},
        %{assigns: %{picker_blurred: id}} = socket
      ),
      do: socket

  def handle_picker("wb:pick_query", %{"picker" => id} = params, socket) do
    text = String.trim(Enum.find_value(~w(term tag subject trait), "", &params[&1]))

    case picker_names(socket, params) do
      {:ok, names} ->
        assign(socket, :picker, %{
          id: id,
          query: text,
          options:
            names
            |> shown(text, params["kind"])
            |> Enum.reject(&chosen?(socket, params["target"], &1)),
          cursor: 0,
          open: true,
          offer: nil
        })

      _error ->
        socket
    end
  end

  def handle_picker("wb:pick_move", %{"picker" => id, "query" => query} = params, socket) do
    query = String.trim(query)

    case socket.assigns.picker do
      %{id: ^id, query: ^query, options: [_ | _] = options, cursor: cursor} = picker ->
        to = cursor + (Params.int(params["by"]) || 0)

        cursor = to |> max(0) |> min(length(options) - 1)
        assign(socket, :picker, %{picker | cursor: cursor, open: true})

      _other ->
        socket
    end
  end

  def handle_picker("wb:pick_close", params, socket) do
    socket =
      if params["blur"], do: assign(socket, :picker_blurred, params["picker"]), else: socket

    case socket.assigns.picker do
      %{} = picker -> assign(socket, :picker, %{picker | open: false})
      nil -> socket
    end
  end

  def handle_picker("wb:pick_focus", _params, socket), do: assign(socket, :picker_blurred, nil)
  def handle_picker("wb:pick_cancel", _params, socket), do: assign(socket, :picker, nil)
  def handle_picker(_event, _params, socket), do: socket

  defp picker_names(socket, %{"kind" => "term", "target" => target}) do
    with {:ok, row} <- target_row(socket, target),
         do: {:ok, Vocabulary.list_terms(row.item.property_id)}
  end

  defp picker_names(socket, %{"kind" => "tag"}), do: {:ok, socket.assigns.value_tags}

  # An observation's taxon or look-alike, trait and tag.
  defp picker_names(socket, %{"kind" => kind}) when kind in @observation_kinds,
    do: {:ok, ObservationEditor.picker_names(socket, kind)}

  defp picker_names(_socket, _params), do: :error

  # What a picker lists: an empty term picker lists all of the property's
  # terms, since no one can guess at a vocabulary they can't see, and so
  # do an observation's trait and tag pickers, the parts and characters
  # and the tags in use; an empty tag picker or taxon picker lists nothing.
  defp shown(names, "", kind) when kind in ~w(term trait observation_tag), do: names
  defp shown(names, text, kind), do: options(names, text, kind)

  defp options(_names, "", _kind), do: []

  # Species, taxa, parts and characters are picked, never made here: no
  # new one is offered.
  defp options(names, text, kind) when kind in ~w(subject trait),
    do: Vocabulary.match_names(names, text)

  defp options(names, text, _kind) do
    matches = Vocabulary.match_names(names, text)

    if Enum.any?(matches, &Vocabulary.same_name?(&1, text)),
      do: matches,
      else: matches ++ [{:new, text}]
  end

  @doc """
  What a picker's Enter or click picks among `names`, from its event's
  `params` and the `text` sent: a click on an option (`pick`) is the text
  it sends; a click on the new one (`new`) is `{:new, text}`; Enter is the
  highlighted option, or the first that matches. Nil when nothing is.
  """
  @spec pick(Phoenix.LiveView.Socket.t(), map(), [option()], String.t()) :: option() | nil
  def pick(_socket, %{"pick" => _}, _names, text), do: text
  def pick(socket, params, names, text), do: choice(socket, params, names, text)

  # What a picker's Enter or click picks: the new one, for a click on it
  # (`new`), else `picked/4`.
  defp choice(_socket, %{"new" => _}, _names, text) do
    case String.trim(text) do
      "" -> nil
      text -> {:new, text}
    end
  end

  defp choice(socket, params, names, text),
    do: picked(socket, params["picker"], names, text, params["kind"])

  # What Enter picks: the new one again while it is offered; the highlighted
  # option when the picker shows what was sent (with nothing typed, only
  # while its list of all the terms is open, so Enter in an empty field
  # never adds one unseen); else the first that matches it (a debounced
  # change not yet in). Only one of `names`, or the new one: the picker is
  # found by the id the event sent, so an option of another kind of picker
  # is nothing.
  defp picked(socket, id, names, text, kind) do
    text = String.trim(text)

    option =
      case socket.assigns.picker do
        %{id: ^id, offer: %{name: ^text}} -> {:new, text}
        %{id: ^id, query: "", open: false} when text == "" -> nil
        %{id: ^id, query: ^text, options: options, cursor: cursor} -> Enum.at(options, cursor)
        _other -> List.first(options(names, text, kind))
      end

    if one_of?(option, names), do: option
  end

  defp one_of?({:new, _text}, _names), do: true
  defp one_of?(%Vocabulary.Term{id: id}, names), do: Enum.any?(names, &match?(%{id: ^id}, &1))
  defp one_of?(tag, names) when is_binary(tag), do: tag in names
  defp one_of?(_option, _names), do: false

  defp offer(socket, id, name, names) do
    assign(socket, :picker, %{
      id: id,
      query: name,
      options: [],
      cursor: 0,
      open: false,
      offer: %{name: name, similar: Vocabulary.similar_names(names, name)}
    })
  end

  @doc """
  After a pick: the picker closes and its input empties, which the page
  can't do while the input is focused, so the `Picker` hook does it
  (`picker:clear`): the input `id` the event came from, else the one open.
  """
  @spec clear_picker(Phoenix.LiveView.Socket.t(), String.t() | nil) ::
          Phoenix.LiveView.Socket.t()
  def clear_picker(socket, id) do
    id = id || (socket.assigns.picker && socket.assigns.picker.id)

    socket = if id, do: push_event(socket, "picker:clear", %{id: id}), else: socket
    assign(socket, :picker, nil)
  end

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
  attr :picker, :map, default: nil, doc: "the term or tag picker typed in (`picker/0`)"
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
      class={["order-first min-w-0 border-r bg-paper px-4 py-3 md:order-none", Style.seam()]}
      data-cite-target={@editor.target}
      data-character={@editor.row.key}
      aria-label="Trait editor"
    >
      <p class="text-ink-3">{Enum.map_join(@editor.row.chain, " › ", & &1.name)}</p>
      <h2 class={Style.title()}>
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
        picker={@picker}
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
          class={Style.field("w-full px-1.5")}
          placeholder="A note"
        >{Phoenix.HTML.Form.normalize_value("textarea", @claim && @claim.note)}</textarea>
        <.saving />
      </form>
      <.field_error save_error={@save_error} field={:note} />
      <form id="conclusion-certainty" phx-change="w:certainty">
        <input type="hidden" name="target" value={@editor.target} />
        <label class="text-ink-2">
          How sure
          <select name="certainty" class={Style.field()}>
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
          <button type="button" phx-click="wb:cite_picker" class={Style.action()}>
            <OaksWeb.Workbench.Layouts.kbd>@</OaksWeb.Workbench.Layouts.kbd>
            cite…
          </button>
        </:note>
      </Components.heading>
      <Components.citation_chips chips={@editor.citations} target={@editor.target} />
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
          class={Style.button()}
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

  @doc "Why a field's last change wasn't saved, under the field; nothing when it was."
  attr :save_error, :map, required: true
  attr :field, :any, required: true

  def field_error(assigns) do
    ~H"""
    <p
      :if={@save_error[@field]}
      class="mt-0.5 w-fit bg-ochre px-1 text-xs text-ink"
      data-field-error={@field}
    >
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
  attr :picker, :map, default: nil, doc: "the term or tag picker typed in (`picker/0`)"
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
            phx-value-id={v.value.id}
            class="ml-1 text-ink-3"
            aria-label={"Remove #{v.text}"}
          >
            ×
          </button>
          <.tags value={v.value} picker={@picker} />
        </li>
      </ul>
      <%= if !@relative? do %>
        <.term_picker
          :if={@editor.kind == "categorical"}
          editor={@editor}
          picker={@picker}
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
  attr :picker, :map, default: nil

  defp tags(assigns) do
    assigns = assign(assigns, :id, "tag-input-#{assigns.value.id}")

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
      <form
        id={"tag-picker-#{@value.id}"}
        phx-change="wb:pick_query"
        phx-submit="w:tag_add"
        class="inline-block"
      >
        <input type="hidden" name="kind" value="tag" />
        <input type="hidden" name="picker" value={@id} />
        <input type="hidden" name="value_id" value={@value.id} />
        <.picker_field
          id={@id}
          name="tag"
          picker={@picker}
          values={%{"value_id" => @value.id}}
          noun="tag"
          placeholder="# tag"
          class={Style.field("w-24 px-1 text-xs")}
          data-tag-input
          data-comma-picks
        />
      </form>
      <span
        :if={@picker && @picker.id == @id && @picker.offer}
        id="tag-offer"
        class="mt-1 block text-xs"
      >
        <span :if={@picker.offer.similar != []} class="text-ink-2">
          Close to it:
          <button
            :for={tag <- @picker.offer.similar}
            type="button"
            phx-click="w:tag_add"
            phx-value-value_id={@value.id}
            phx-value-tag={tag}
            phx-value-pick="true"
            class={Style.button("ml-1")}
          >
            {tag}
          </button>
        </span>
        <button
          type="button"
          phx-click="w:tag_add"
          phx-value-value_id={@value.id}
          phx-value-tag={@picker.offer.name}
          phx-value-pick="true"
          class={["ml-2", Style.action()]}
        >
          Add the tag '{@picker.offer.name}' anyway
        </button>
        <button type="button" phx-click="wb:pick_cancel" class="ml-2 text-ink-3">Cancel</button>
      </span>
    </span>
    """
  end

  attr :editor, :map, required: true
  attr :picker, :map, default: nil
  attr :first, :boolean, default: false

  defp term_picker(assigns) do
    assigns = assign(assigns, :id, "term-input-#{assigns.editor.dom_id}")

    ~H"""
    <form
      id={"term-picker-#{@editor.dom_id}"}
      phx-change="wb:pick_query"
      phx-submit="w:term"
      class="mt-1"
    >
      <input type="hidden" name="kind" value="term" />
      <input type="hidden" name="picker" value={@id} />
      <input type="hidden" name="target" value={@editor.target} />
      <.picker_field
        id={@id}
        name="term"
        picker={@picker}
        values={%{"target" => @editor.target}}
        noun="term"
        placeholder={"a term of #{@editor.character.property.name}: type, or ↓ for all"}
        class={Style.field("w-64 px-1.5")}
        data-editor-first={@first}
      />
    </form>
    <div :if={@picker && @picker.id == @id && @picker.offer} class="mt-1" id="term-offer">
      <p :if={@picker.offer.similar != []} class="text-ink-2">
        Close to it:
        <button
          :for={term <- @picker.offer.similar}
          type="button"
          phx-click="w:term_pick"
          phx-value-target={@editor.target}
          phx-value-term_id={term.id}
          class={Style.button("ml-1")}
        >
          {term.name}
        </button>
      </p>
      <p>
        <button
          type="button"
          phx-click="w:term_add"
          phx-value-target={@editor.target}
          phx-value-name={@picker.offer.name}
          class={Style.action()}
        >
          Add '{@picker.offer.name}'{if @picker.offer.similar != [], do: " anyway"} to {@editor.character.property.name}'s terms
        </button>
        <span class="text-ink-3">(offered on every character of that property)</span>
        <button type="button" phx-click="wb:pick_cancel" class="ml-2 text-ink-3">Cancel</button>
      </p>
    </div>
    """
  end

  @doc """
  A picker's input and, while it is the one typed in, the options it
  matches (the `Picker` hook: arrows move, Enter or a click picks, Esc
  closes), inside a form whose `phx-change` is `wb:pick_query` with the
  picker's `kind` and id (`picker`), and whose submit is the pick. A click
  on an option sends `event` (by default the term or tag picker's) with
  the option under `name`. Picking a new term or tag offers it rather than
  adding it.
  """
  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :picker, :map, default: nil
  attr :values, :map, required: true, doc: "what an option's click sends besides the option"
  attr :noun, :string, required: true

  attr :event, :string,
    default: nil,
    doc: "what a click on an option sends, if not w:term or w:tag_add"

  attr :placeholder, :string, required: true
  attr :class, :string, required: true
  attr :rest, :global

  def picker_field(assigns) do
    assigns =
      assign(
        assigns,
        :open,
        match?(%{open: true, options: [_ | _]}, assigns.picker) and
          assigns.picker.id == assigns.id
      )

    ~H"""
    <span id={"#{@id}-box"} phx-hook="Picker" class="relative inline-block">
      <input
        type="text"
        id={@id}
        name={@name}
        value={@picker && @picker.id == @id && @picker.query}
        autocomplete="off"
        spellcheck="false"
        role="combobox"
        aria-expanded={to_string(@open)}
        aria-controls={"#{@id}-options"}
        aria-activedescendant={@open && "#{@id}-option-#{@picker.cursor}"}
        phx-debounce="120"
        placeholder={@placeholder}
        data-picker-input
        class={@class}
        {@rest}
      />
      <ul
        :if={@open}
        id={"#{@id}-options"}
        role="listbox"
        class="absolute top-full left-0 z-20 mt-px max-h-64 min-w-full overflow-y-auto border border-ink bg-paper"
      >
        <li
          :for={{option, i} <- Enum.with_index(@picker.options)}
          id={"#{@id}-option-#{i}"}
          role="option"
          aria-selected={to_string(i == @picker.cursor)}
          {option_click({@event, @name}, @noun, option, @id, @values)}
          class="cursor-pointer whitespace-nowrap px-1.5 py-0.5 hover:bg-paper-2 aria-selected:bg-ochre/30"
        >
          <%= case option do %>
            <% {:new, text} -> %>
              <span class="text-pencil">Add '{text}' as a new {@noun}…</span>
            <% %{name: name} -> %>
              {name}
            <% tag -> %>
              {tag}
          <% end %>
        </li>
      </ul>
    </span>
    """
  end

  # What a click on an option sends: the option itself, so it never waits
  # on the debounced query or picks among options that query has replaced.
  defp option_click({event, name}, noun, option, id, values) do
    event =
      case {event, noun, option} do
        {nil, "term", {:new, text}} -> [{"phx-click", "w:term"}, {"term", text}, {"new", "true"}]
        {nil, "term", term} -> [{"phx-click", "w:term_pick"}, {"term_id", term.id}]
        {nil, "tag", {:new, text}} -> [{"phx-click", "w:tag_add"}, {"tag", text}, {"new", "true"}]
        {nil, "tag", tag} -> [{"phx-click", "w:tag_add"}, {"tag", tag}, {"pick", "true"}]
        {event, _noun, {:new, text}} -> [{"phx-click", event}, {name, text}, {"new", "true"}]
        {event, _noun, text} -> [{"phx-click", event}, {name, text}, {"pick", "true"}]
      end

    Enum.map(event ++ [{"picker", id} | Enum.to_list(values)], fn
      {"phx-click", _} = click -> click
      {name, value} -> {"phx-value-#{name}", value}
    end)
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
        class={Style.toggle()}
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
        class={Style.field("w-56 px-1.5")}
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
          class={Style.toggle()}
        >
          {label}
        </button>
      <% end %>
      <button
        :if={@relative?}
        type="button"
        phx-click={JS.push("wb:confirm", value: %{what: "stated"})}
        class={Style.action()}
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
        class={Style.button("ml-1")}
      >
        Replace
      </button>
      <button type="button" phx-click="wb:keep" class={Style.button("ml-1")}>Keep</button>
    </p>
    <p :if={@confirm == :stated} class="mt-1" id="confirm-stated">
      Remove the relative value and state it?
      <button
        type="button"
        phx-click="w:stated"
        phx-value-target={@editor.target}
        class={Style.danger("ml-1")}
      >
        Remove
      </button>
      <button type="button" phx-click="wb:keep" class={Style.button("ml-1")}>Keep</button>
    </p>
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
      <span class="text-ink-3 tabular-nums">{item.material.external_key || "##{item.material.id}"}</span>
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
    <button type="button" data-cite-button data-cited={@cited} class={["ml-1", Style.action()]}>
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
        class={Style.danger("ml-1")}
      >
        Delete
      </button>
      <button type="button" phx-click="wb:keep" class={Style.button("ml-1")}>Keep</button>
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
  attr :picker, :map, default: nil, doc: "the term or tag picker typed in (`picker/0`)"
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
            class={Style.field("w-full px-1.5")}
          >{Phoenix.HTML.Form.normalize_value("textarea", @claim.value_as_written)}</textarea>
        </label>
        <label class="block text-ink-2">
          Quote <textarea
            name="claim_form[quote]"
            rows="1"
            phx-debounce={debounce()}
            class={Style.field("w-full px-1.5")}
          >{Phoenix.HTML.Form.normalize_value("textarea", @claim.quote)}</textarea>
        </label>
        <span class="flex flex-wrap gap-2">
          <label class="text-ink-2">
            Page
            <input
              name="claim_form[page]"
              value={@claim.page}
              phx-debounce={debounce()}
              class={Style.field("w-16 px-1")}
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
              class={Style.field("w-24 px-1")}
            />
          </label>
          <label class="text-ink-2">
            URL
            <input
              name="claim_form[url]"
              value={@claim.url}
              phx-debounce={debounce()}
              class={Style.field("w-48 px-1")}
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
        picker={@picker}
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
          class={Style.button()}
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
    <details
      id={"new-claim-#{@character}"}
      class="mt-1"
      phx-mounted={JS.ignore_attributes(["open"])}
    >
      <summary class={["list-none [&::-webkit-details-marker]:hidden", Style.action()]}>
        + a source's claim
      </summary>
      <form id="new-claim-form" phx-submit="w:claim_create" class="mt-1">
        <input type="hidden" name="character" value={@character} />
        <select name="source" class={Style.field()}>
          <option :for={source <- @sources} value={source.id}>{source.name}</option>
        </select>
        <input
          name="words"
          placeholder="the source's words"
          class={Style.field("w-64 px-1.5")}
        />
        <button type="submit" class={Style.button()}>Add</button>
      </form>
      <.field_error save_error={@save_error} field={:character_id} />
      <.field_error save_error={@save_error} field={:source_id} />
    </details>
    """
  end
end
