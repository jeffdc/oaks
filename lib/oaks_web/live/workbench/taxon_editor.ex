defmodule OaksWeb.Workbench.TaxonEditor do
  @moduledoc """
  A higher taxon's record in the workbench (docs/facts-expansion/
  workbench-editing-step2.md, section 1): the taxon block at the top of its
  page, its site text (`content`) under "On the site", the new taxon form
  on the workbench index and on a taxon page, and the handlers of their
  writing events, which `OaksWeb.Workbench.Writes` calls after its scope
  check.

  The name and parent save together with a button, since both change the
  taxon's path; the rank shows but can't change, and the parent is one of
  the taxa ranked above it (`Oaks.Taxonomy`'s rank rule). The author saves
  as it changes, the links with a button (the list replaced whole), and
  the site text with a button in its own editor, from which "add the
  selection to the overview" adds a passage to the taxon's Oak Compendium
  section (`Oaks.Workbench.Editing.section_from_content/4`). The genus has only an
  author, links and site text: its name doesn't change, it has no parent
  and it can't be deleted. Deleting asks inline first, naming what still
  uses the taxon, with no Delete while anything does. Every write goes
  through `Oaks.Taxonomy` with the scope.
  """

  use OaksWeb, :html

  alias Oaks.Markdown
  alias Oaks.Taxonomy
  alias Oaks.Workbench
  alias Oaks.Workbench.Editing
  alias OaksWeb.TaxonomyOptions
  alias OaksWeb.Workbench, as: Paths
  alias OaksWeb.Workbench.{Components, TraitEditor, Writes, Writing}

  @ranks ~w(subgenus section subsection complex)

  # The new taxon form's fields, as its errors are keyed.
  @new_fields %{level: :new_level, parent_id: :new_parent_id, name: :new_name}

  # -- Writing --

  @doc """
  Handles one of the taxon's writing events for the taxon page in `socket`
  (or, for `w:taxon_create`, the workbench index or a taxon page), whose
  scope the gate has checked. Every event's target is the page's taxon;
  a new taxon's parent is checked by the rank rule.
  """
  @spec handle_write(String.t(), map(), Phoenix.LiveView.Socket.t()) :: TraitEditor.result()
  def handle_write("w:taxon_place", %{"taxon" => params}, socket) do
    if genus?(taxon(socket)),
      do: {:error, :name, "the genus' name doesn't change, and it has no parent"},
      else: update(socket, Map.take(params, ~w(name parent_id)))
  end

  def handle_write("w:taxon_field", %{"field" => "author"} = params, socket),
    do: update(socket, %{"author" => params["value"] || ""})

  def handle_write("w:taxon_links", params, socket),
    do: update(socket, %{"links" => Components.links_params(params["links"])})

  def handle_write("w:taxon_content", %{"content" => text}, socket) when is_binary(text) do
    with {:ok, socket} <- update(socket, %{"content" => text}),
         do: {:ok, assign(socket, :content_editing, false)}
  end

  def handle_write("w:section_from_content", %{"passage" => passage} = params, socket)
      when is_binary(passage) do
    content = params["content"]
    opts = if is_binary(content), do: [content: content], else: []

    with :ok <- Writing.kept_text_saved(socket),
         do: section_from_content(socket, passage, opts)
  end

  def handle_write("w:taxon_delete", _params, socket) do
    taxon = taxon(socket)
    socket = assign(socket, confirm: nil, warning: nil)

    if genus?(taxon) do
      {:error, :delete, "the genus can't be deleted"}
    else
      case Taxonomy.delete_taxon(socket.assigns.current_scope, taxon) do
        {:ok, _taxon} -> {:ok, socket}
        {:error, {:in_use, usage}} -> {:error, :delete, usage_text(usage)}
        error -> Writes.errors(error)
      end
    end
  end

  def handle_write("w:taxon_create", %{"taxon" => params}, socket) do
    attrs = Map.take(params, ~w(level parent_id name author))

    case Taxonomy.create_taxon(socket.assigns.current_scope, attrs) do
      {:ok, taxon} ->
        path = taxon |> Workbench.path_of() |> Paths.taxon_path()
        {:ok, Phoenix.LiveView.push_navigate(socket, to: path)}

      error ->
        # Under the new form's fields, not the taxon block's of the same name.
        {:error, field, message} = Writes.errors(error)
        {:error, Map.get(@new_fields, field, :new_taxon), message}
    end
  end

  def handle_write(_event, _params, _socket), do: {:error, :event, "the event is missing a field"}

  defp section_from_content(socket, passage, opts) do
    socket.assigns.current_scope
    |> Editing.section_from_content(taxon(socket).id, passage, opts)
    |> case do
      {:ok, section} ->
        # The text may have been saved first: this page shows it saved.
        socket =
          if opts == [],
            do: socket,
            else: assign(socket, :workspace, Workbench.reload(socket.assigns.workspace, :record))

        {:ok, Writing.open_saved(socket, section)}

      {:error, :not_in_content} ->
        {:error, :content, "select a passage of the text first"}

      error ->
        Writes.errors(error)
    end
  end

  defp update(socket, attrs) do
    socket.assigns.current_scope
    |> Taxonomy.update_taxon(taxon(socket), attrs)
    |> case do
      {:ok, _taxon} -> {:ok, socket}
      {:error, %Ecto.Changeset{} = changeset} -> Components.link_errors(changeset, :links)
      error -> Writes.errors(error)
    end
  end

  defp taxon(socket), do: socket.assigns.workspace.taxon

  defp genus?(taxon), do: taxon.level == "genus"

  # -- Read models --

  @doc """
  What the taxon block offers: the taxa ranked above this one, for its
  parent (none for the genus).
  """
  @spec options(Oaks.Taxonomy.Taxon.t()) :: %{parents: [{String.t(), integer()}]}
  def options(taxon) do
    %{parents: if(genus?(taxon), do: [], else: TaxonomyOptions.above(taxon.level))}
  end

  @doc """
  What the new taxon form offers: the ranks below the genus, every taxon
  as its parent, and what it starts with: `parent` (a taxon page's taxon,
  else the genus) and the rank below it.
  """
  @spec new_options(Oaks.Taxonomy.Taxon.t() | nil) :: %{
          ranks: [String.t()],
          parents: [{String.t(), integer()}],
          parent_id: integer() | nil,
          level: String.t()
        }
  def new_options(parent \\ nil) do
    parent = parent || Taxonomy.get_genus()

    %{
      ranks: @ranks,
      parents: TaxonomyOptions.all(),
      parent_id: parent && parent.id,
      level: rank_below(parent)
    }
  end

  @doc "Whether a taxon can have member taxa: a rank lies below it."
  @spec members?(Oaks.Taxonomy.Taxon.t()) :: boolean()
  def members?(taxon), do: taxon.level != List.last(@ranks)

  defp rank_below(nil), do: hd(@ranks)

  defp rank_below(taxon) do
    levels = Taxonomy.levels()
    Enum.at(levels, Taxonomy.level_rank(taxon.level) + 1) || List.last(levels)
  end

  @doc """
  What still uses a taxon (`Taxonomy.taxon_usage/1`), for its delete
  confirm: `nil` when nothing does.
  """
  @spec delete_warning(map()) :: String.t() | nil
  def delete_warning(workspace) do
    usage = Taxonomy.taxon_usage(workspace.taxon)
    if usage_items(usage) == [], do: nil, else: usage_text(usage)
  end

  # "3 species and 1 child taxon still use it", "Material in the workbench
  # still uses it", "Material and sections in the workbench still use it".
  defp usage_text(usage) do
    text = usage |> usage_items() |> Enum.join(" and ")
    String.upcase(String.first(text)) <> String.slice(text, 1..-1//1) <> " " <> still_use(usage)
  end

  defp usage_items(%{species: species, children: children} = usage) do
    Enum.reject(
      [
        species > 0 && "#{species} species",
        Components.count_phrase(children, "child taxon", "child taxa"),
        workbench_usage(usage)
      ],
      &(&1 in [nil, false])
    )
  end

  defp workbench_usage(%{material: true, sections: true}),
    do: "material and sections in the workbench"

  defp workbench_usage(%{material: true}), do: "material in the workbench"
  defp workbench_usage(%{sections: true}), do: "sections in the workbench"
  defp workbench_usage(_usage), do: false

  defp still_use(%{species: species, children: children, sections: sections} = usage) do
    case usage_items(usage) do
      [_one] when species + children <= 1 and not sections -> "still uses it"
      _items -> "still use it"
    end
  end

  # -- Components --

  @doc """
  The taxon block, folded at the top of the page: name and parent (not
  the genus'), author, links, and Delete (not the genus').
  """
  attr :workspace, :map, required: true
  attr :options, :map, required: true
  attr :save_error, :map, required: true
  attr :confirm, :any, default: nil
  attr :warning, :string, default: nil

  def record(assigns) do
    taxon = assigns.workspace.taxon
    assigns = assign(assigns, taxon: taxon, genus: genus?(taxon))

    ~H"""
    <details id="taxon-record" class="mb-3" phx-mounted={JS.ignore_attributes(["open"])}>
      <summary class="cursor-pointer text-[11px] uppercase tracking-wider text-ink-3">
        The taxon
        <span class="normal-case tracking-normal">
          · {if @genus, do: "author and links", else: "name, parent, author, links, delete"}
        </span>
      </summary>

      <%= if !@genus do %>
        <Components.heading title="Name and parent" />
        <form id="taxon-place" phx-submit="w:taxon_place">
          <div class="grid grid-cols-[9rem_minmax(0,1fr)] items-baseline gap-x-3 gap-y-1">
            <span class="text-ink-3">Rank</span>
            <span>{@taxon.level} <span class="text-ink-3">(the rank can't change)</span></span>
            <label for="taxon-place-name" class="text-ink-3">Name</label>
            <div>
              <input
                id="taxon-place-name"
                name="taxon[name]"
                value={@taxon.name}
                class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
              />
              <TraitEditor.field_error save_error={@save_error} field={:name} />
            </div>
            <label for="taxon-place-parent" class="text-ink-3">Parent</label>
            <div>
              <select
                id="taxon-place-parent"
                name="taxon[parent_id]"
                class="max-w-full border border-ink-3/50 bg-white"
              >
                <option
                  :for={{label, id} <- @options.parents}
                  value={id}
                  selected={id == @taxon.parent_id}
                >
                  {label}
                </option>
              </select>
              <TraitEditor.field_error save_error={@save_error} field={:parent_id} />
            </div>
          </div>
          <p class="text-xs text-ink-3">
            A rename or a move changes its path, and its member taxa's.
            <button type="submit" class="ml-1 text-pencil">Save</button>
          </p>
        </form>
      <% end %>

      <Components.heading title="Author" />
      <form id="taxon-author-form" phx-change="w:taxon_field" phx-submit="w:taxon_field">
        <input type="hidden" name="field" value="author" />
        <input
          id="taxon-author"
          name="value"
          value={@taxon.author}
          phx-debounce={TraitEditor.debounce()}
          aria-label="Author"
          placeholder="e.g. (L.) Oerst."
          class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
        />
        <TraitEditor.field_error save_error={@save_error} field={:author} />
      </form>

      <Components.heading title="Links" />
      <Components.links_form
        id="taxon-links"
        event="w:taxon_links"
        links={@taxon.links}
        field={:links}
        save_error={@save_error}
      />

      <div :if={!@genus} class="mt-4 border-t border-rule pt-2">
        <p :if={@confirm == :taxon_delete} id="confirm-taxon-delete" role="alert">
          <%= if @warning do %>
            {@warning}: it can't be deleted.
            <button type="button" phx-click="wb:keep" class="ml-1 underline">OK</button>
          <% else %>
            Delete <Components.taxon_name taxon={@taxon} />?
            <button type="button" phx-click="w:taxon_delete" class="ml-1 font-semibold underline">
              Delete
            </button>
            <button type="button" phx-click="wb:keep" class="ml-1 underline">Keep</button>
          <% end %>
        </p>
        <button
          :if={@confirm != :taxon_delete}
          type="button"
          phx-click="wb:confirm"
          phx-value-what="taxon_delete"
          class="text-pencil"
        >
          Delete this {@taxon.level}
        </button>
        <TraitEditor.field_error save_error={@save_error} field={:delete} />
      </div>
    </details>
    """
  end

  @doc """
  The taxon's site text (`content`), folded below the sections: rendered,
  with "edit" opening its Markdown in a textarea, saved with a button
  (not shown on the site: the taxon's sections are; docs/facts-expansion/
  workbench-v1-step5-show.md, section 6). From the textarea, "add the
  selection to the overview" adds the selected passage to the taxon's
  overview section, made if missing: the
  `WorkbenchKeys` hook sends it with the text, which is saved first.
  """
  attr :taxon, :map, required: true
  attr :editing, :boolean, required: true
  attr :save_error, :map, required: true

  def on_the_site(assigns) do
    ~H"""
    <details id="on-the-site" class="mt-3" phx-mounted={JS.ignore_attributes(["open"])}>
      <summary class="cursor-pointer text-[11px] uppercase tracking-wider text-ink-3">
        On the site
        <span :if={@taxon.content_updated_at} class="normal-case tracking-normal">
          · updated {@taxon.content_updated_at}
        </span>
      </summary>
      <%= if @editing do %>
        <form id="taxon-content-form" phx-submit="w:taxon_content">
          <textarea
            id="taxon-content-text"
            name="content"
            rows="18"
            phx-update="ignore"
            data-content-text
            aria-label="The site's text, in Markdown"
            class="w-full border border-ink-3/50 bg-white px-2 py-1.5 font-mono text-[13px] leading-relaxed"
          >{Phoenix.HTML.Form.normalize_value("textarea", @taxon.content)}</textarea>
          <TraitEditor.field_error save_error={@save_error} field={:content} />
          <p class="text-xs text-ink-3">
            Markdown, not shown on the site: the taxon's sections are; empty text clears it.
            <button type="submit" class="ml-1 text-pencil">Save</button>
            <button type="button" phx-click="content_cancel" class="ml-1 text-pencil">
              Cancel
            </button>
            <button type="button" data-content-section-button class="ml-1 text-pencil">
              add the selection to the overview
            </button>
          </p>
        </form>
      <% else %>
        <p>
          <button type="button" phx-click="content_edit" class="text-pencil">edit</button>
        </p>
        <div :if={@taxon.content} class="oc-prose max-w-none font-sans text-[13px]">
          {raw(Markdown.render_html(@taxon.content))}
        </div>
        <p :if={!@taxon.content} class="text-ink-3">None.</p>
      <% end %>
    </details>
    """
  end

  @doc """
  The new taxon form, on the workbench index and a taxon page: rank,
  parent, name and author. The rest is filled in on its page.
  """
  attr :options, :map, required: true
  attr :save_error, :map, required: true

  def new_form(assigns) do
    ~H"""
    <section id="new-taxon" class="mb-4 border border-rule bg-white px-3 py-2">
      <Components.heading title="New taxon" />
      <form id="new-taxon-form" phx-submit="w:taxon_create">
        <div class="grid grid-cols-[9rem_minmax(0,1fr)] items-baseline gap-x-3 gap-y-1">
          <label for="new-taxon-level" class="text-ink-3">Rank</label>
          <div>
            <select id="new-taxon-level" name="taxon[level]" class="border border-ink-3/50 bg-white">
              <option :for={rank <- @options.ranks} value={rank} selected={rank == @options.level}>
                {rank}
              </option>
            </select>
            <TraitEditor.field_error save_error={@save_error} field={:new_level} />
          </div>
          <label for="new-taxon-parent" class="text-ink-3">Parent</label>
          <div>
            <select
              id="new-taxon-parent"
              name="taxon[parent_id]"
              class="max-w-full border border-ink-3/50 bg-white"
            >
              <option
                :for={{label, id} <- @options.parents}
                value={id}
                selected={id == @options.parent_id}
              >
                {label}
              </option>
            </select>
            <TraitEditor.field_error save_error={@save_error} field={:new_parent_id} />
          </div>
          <label for="new-taxon-name" class="text-ink-3">Name</label>
          <div>
            <input
              id="new-taxon-name"
              name="taxon[name]"
              placeholder="e.g. Albae"
              class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
            />
            <TraitEditor.field_error save_error={@save_error} field={:new_name} />
          </div>
          <label for="new-taxon-author" class="text-ink-3">Author</label>
          <input
            id="new-taxon-author"
            name="taxon[author]"
            class="w-full border border-ink-3/50 bg-white px-2 py-0.5"
          />
        </div>
        <button type="submit" class="mt-1 text-pencil">Create</button>
        <TraitEditor.field_error save_error={@save_error} field={:new_taxon} />
      </form>
    </section>
    """
  end
end
