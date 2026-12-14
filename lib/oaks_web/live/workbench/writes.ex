defmodule OaksWeb.Workbench.Writes do
  @moduledoc """
  The one gate every writing event in the workbench passes, as an `on_mount`
  hook beside `OaksWeb.Workbench.Shell` on the pages that write.

  Every writing event is named `w:<name>`, and `events/0` is the one list
  of them. The gate re-checks `socket.assigns[:current_scope]` (W1) and
  halts with a flash when it isn't an editor's, halts on a `w:` event not
  in the list, and dispatches the rest: the sections' events, and a
  citation into or out of a section (its `target` is `section:<id>`), to
  `OaksWeb.Workbench.Writing`, on a species or taxon page only; the species record's to
  `OaksWeb.Workbench.SpeciesEditor` and its sources' text to
  `OaksWeb.Workbench.SourceTextEditor`, on a species page only, as are the
  trait editor's, to `OaksWeb.Workbench.TraitEditor`; a taxon's record and
  site text, and a passage of it added to its overview section, to
  `OaksWeb.Workbench.TaxonEditor`, on a taxon page only; material set
  aside or back to `OaksWeb.Workbench.MaterialEditor`, and an
  observation set aside or back, placed, or given or rid of a trait, a
  look-alike or a tag to `OaksWeb.Workbench.ObservationEditor`, on a
  species or taxon page; one added from iNat to
  `OaksWeb.Workbench.ObservationAdd`, on any page; a part's or
  character's name, a new character and their deletes to
  `OaksWeb.Workbench.VocabularyEditor`, on a species page only; and a new species,
  from the index, to `SpeciesEditor`, and a new taxon, from the index or a
  taxon page, to `TaxonEditor`; a source's fields, a new source and a
  delete to `OaksWeb.Workbench.SourceEditor`, on the sources page only.
  Each handler calls the context with the scope, so the check happens
  twice, as W1 and the contexts each require.

  After a write the page reloads what changed (its `refresh/2`, with
  `:claims`, `:sections`, `:record`, `:material` or `:observations`) and
  the gate broadcasts it on the
  species', taxon's or sources page's topic (`topic/1`), so another tab on
  the same page reloads too; a vocabulary write (`:vocabulary`) is every species page's,
  so it goes on the vocabulary's topic, which they all subscribe to. A new species or taxon has no page yet: its handler
  navigates to it. A write that saves nothing keeps the reason, by field,
  in `:save_error` for the editor to show under the field.

  The handlers share `cited/2` (what a citation cites, checked to be this
  page's), `errors/1` (why nothing was saved) and `keyed/2` (that reason
  under the field the editor shows it at).
  """

  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView

  require Logger

  alias Oaks.Accounts.Scope
  alias OaksWeb.Params

  alias OaksWeb.Workbench.{
    MaterialEditor,
    ObservationAdd,
    ObservationEditor,
    SourceEditor,
    SourceTextEditor,
    SpeciesEditor,
    TaxonEditor,
    TraitEditor,
    VocabularyEditor,
    Writing
  }

  @trait_events ~w(w:term w:term_pick w:term_add w:term_set w:measure w:relative w:stated w:value_remove
                   w:tag_add w:tag_remove w:note w:certainty w:cite w:uncite w:use w:delete_claim
                   w:claim_update w:claim_create w:extract w:check w:check_source)

  @section_events ~w(w:section_add w:section_text w:section_agent w:section_delete
                     w:section_from_material w:section_insert w:section_draft)

  # The species record and its sources' text; a new species is made from
  # the index.
  @record_events ~w(w:species_name w:species_field w:synonyms w:links w:species_delete)
  @text_events ~w(w:text w:common_names w:text_add w:text_delete w:switch)

  # A taxon's record and site text; a passage of the text added to the
  # overview changes the sections.
  @taxon_events ~w(w:taxon_place w:taxon_field w:taxon_links w:taxon_content w:taxon_delete)
  @taxon_section_events ~w(w:section_from_content)

  # Material and observations, on a species or taxon page.
  @material_events ~w(w:set_aside)
  @observation_events ~w(w:obs_aside w:obs_place w:obs_lookalike w:obs_trait w:obs_tag
                         w:obs_remove)
  @observation_add_events ~w(w:obs_add)

  # Each material or observation event's handler and what its write
  # changes.
  @evidence_routes Map.new(
                     Enum.map(@material_events, &{&1, {MaterialEditor, :material}}) ++
                       Enum.map(@observation_events, &{&1, {ObservationEditor, :observations}})
                   )

  # Parts and characters, from a species page's part or character view.
  @vocabulary_events ~w(w:part_name w:part_add w:part_delete w:character_add w:character_label
                        w:character_delete)

  # The sources: a new source is the sources page's own, which shows it.
  @source_events ~w(w:source_field w:source_create w:source_delete)

  # New species and taxa, which have no page yet.
  @create_events %{"w:species_create" => SpeciesEditor, "w:taxon_create" => TaxonEditor}

  @events @trait_events ++
            @section_events ++
            @record_events ++
            @text_events ++
            @taxon_events ++
            @taxon_section_events ++
            @material_events ++
            @observation_events ++
            @observation_add_events ++
            @vocabulary_events ++ @source_events ++ Map.keys(@create_events)

  @doc "Every writing event's name: the only `w:` events handled."
  @spec events() :: [String.t()]
  def events, do: @events

  @doc "The PubSub topic of a species' or taxon's writes, the sources', or the vocabulary's."
  @spec topic({:species | :taxon, integer()} | {:sources, :all} | :vocabulary) :: String.t()
  def topic(:vocabulary), do: "workbench:vocabulary"
  def topic({:sources, :all}), do: "workbench:sources"
  def topic({:species, id}), do: "workbench:species:#{id}"
  def topic({:taxon, id}), do: "workbench:taxon:#{id}"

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
    case dispatch(event, params, socket) do
      {:ok, socket, nil} ->
        assign(socket, :save_error, %{})

      {:ok, socket, changed} ->
        Phoenix.PubSub.broadcast_from(
          Oaks.PubSub,
          self(),
          topic(
            if changed == :vocabulary, do: :vocabulary, else: socket.assigns.workspace.subject
          ),
          {__MODULE__, changed}
        )

        socket
        |> assign(:save_error, %{})
        |> socket.view.refresh(changed)

      {:error, field, message} ->
        assign(socket, :save_error, %{field => message})
    end
  end

  # The sections' events, and a citation whose target is a section, are the
  # writing view's; the record's, the source text's and the trait editor's
  # are a species page's, the taxon's a taxon page's, the sources' the
  # sources page's; a new species or taxon is its form's.
  defp dispatch(event, params, socket) do
    case route(event, params, socket) do
      {handler, changed} ->
        case handler.handle_write(event, params, socket) do
          {:ok, socket} -> {:ok, socket, changed}
          # It wrote nothing (an offer to add a new term or tag, or text sent
          # to a section's field, cited once saved): nothing to reload.
          {:noop, socket} -> {:ok, socket, nil}
          error -> error
        end

      nil ->
        {:error, :event, "isn't a writing event of this page"}
    end
  end

  # The handler of an event, and what its write changes (nil: nothing on
  # this page).
  defp route(event, params, socket) do
    page =
      case socket.assigns[:workspace] do
        %{subject: {kind, _id}} -> kind
        _none -> nil
      end

    cond do
      Map.has_key?(@create_events, event) -> {@create_events[event], nil}
      event in @section_events or section_target?(params) -> section_route(page)
      Map.has_key?(@evidence_routes, event) -> evidence_route(page, @evidence_routes[event])
      event in @observation_add_events -> {ObservationAdd, evidence_changed(page)}
      true -> page_route(page, event)
    end
  end

  # Only a species page and a taxon page have sections.
  defp section_route(page) when page in [:species, :taxon], do: {Writing, :sections}
  defp section_route(_page), do: nil

  # Only a species page and a taxon page show material and observations.
  defp evidence_route(page, route) when page in [:species, :taxon], do: route
  defp evidence_route(_page, _route), do: nil

  # Adding an observation is every page's: a species or taxon page then
  # reloads its observations, for the new one may be its own.
  defp evidence_changed(page) when page in [:species, :taxon], do: :observations
  defp evidence_changed(_page), do: nil

  defp page_route(:taxon, event), do: taxon_route(event)
  defp page_route(:species, event), do: species_route(event)
  defp page_route(:sources, event), do: if(event in @source_events, do: {SourceEditor, :record})
  defp page_route(_page, _event), do: nil

  defp species_route(event) do
    cond do
      event in @record_events -> {SpeciesEditor, :record}
      event in @text_events -> {SourceTextEditor, :record}
      event in @trait_events -> {TraitEditor, :claims}
      event in @vocabulary_events -> {VocabularyEditor, :vocabulary}
      true -> nil
    end
  end

  defp taxon_route(event) do
    cond do
      event in @taxon_events -> {TaxonEditor, :record}
      event in @taxon_section_events -> {TaxonEditor, :sections}
      true -> nil
    end
  end

  defp section_target?(%{"target" => "section:" <> _}), do: true
  defp section_target?(_params), do: false

  # -- What the handlers share --

  @doc """
  What a citation cites, from its params, checked to be on this page: a
  claim of this species, a material on it (whole, or a passage given by
  its quote and where the browser thought it starts) or an observation.
  """
  @spec cited(Phoenix.LiveView.Socket.t(), map()) ::
          {:ok, Oaks.Workbench.Editing.cited()} | {:error, atom(), String.t()}
  def cited(socket, %{"cited" => "claim:" <> id}) do
    socket.assigns.workspace
    |> Map.get(:claims, [])
    |> Enum.find(&(to_string(&1.claim.id) == id))
    |> case do
      nil -> {:error, :cite, "isn't a claim on this species"}
      item -> {:ok, {:claim, item.claim.id}}
    end
  end

  def cited(socket, %{"cited" => "material:" <> id} = params) do
    socket.assigns.workspace.material
    |> Enum.flat_map(&[&1.material | &1.duplicates])
    |> Enum.find(&(to_string(&1.id) == id))
    |> case do
      nil ->
        {:error, :cite, "isn't material on this page"}

      material ->
        case params do
          %{"quote" => quote} when is_binary(quote) and quote != "" ->
            {:ok, {:passage, material.id, quote, Params.int(params["hint"]) || 0}}

          _ ->
            {:ok, {:material, material.id}}
        end
    end
  end

  def cited(_socket, %{"cited" => "observation:" <> n}) do
    case Oaks.Workbench.observation_id(n) do
      nil -> {:error, :cite, "isn't an iNat observation"}
      id -> {:ok, {:observation, id}}
    end
  end

  def cited(_socket, _params), do: {:error, :cite, "names nothing to cite"}

  @doc "Why nothing was saved, as a field and a message for under it."
  @spec errors(term()) :: {:ok, term()} | {:error, atom(), String.t()}
  def errors({:ok, _} = ok), do: ok
  def errors({:error, field, message}) when is_atom(field), do: {:error, field, message}

  def errors({:error, %Ecto.Changeset{} = changeset}) do
    case changeset.errors do
      [{field, error} | _] ->
        {:error, field, "#{field} #{OaksWeb.CoreComponents.translate_error(error)}"}

      [] ->
        {:error, :save, "couldn't be saved"}
    end
  end

  def errors({:error, :not_oak_compendium}),
    do: {:error, :cite, "only Oak Compendium's conclusions and sections cite"}

  def errors({:error, :no_values}), do: {:error, :use, "the claim has no parsed values: cite it"}
  def errors({:error, :unauthorized}), do: {:error, :save, "log in to edit"}
  def errors({:error, reason}), do: {:error, :save, "couldn't be saved (#{inspect(reason)})"}

  @doc "Why nothing was saved (`errors/1`), moved under `key`: the field the editor shows it at."
  @spec keyed({:error, atom(), String.t()}, term()) :: {:error, term(), String.t()}
  def keyed({:error, _field, message}, key), do: {:error, key, message}
end
