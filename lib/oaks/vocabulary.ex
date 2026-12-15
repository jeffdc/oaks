defmodule Oaks.Vocabulary do
  @moduledoc """
  The vocabulary trait claims are written in: parts (a tree of places on
  the plant), properties (kinds of observation), characters (a part ×
  property, the slot a claim fills), terms (a property's values) and term
  mappings (a source's wording onto a term). It owns `parts`, `properties`,
  `characters`, `terms` and `term_mappings`.

  The vocabulary is seeded by import and grows from the workbench as Jeff
  uses it: the trait editor adds terms (`add_term/3`), and a species page
  renames and deletes parts and characters and adds a character to a part.
  Parts and properties still come by import, and their create functions
  serve the fixtures. A key never changes: a rename changes a part's name
  or a character's label alone. A near-duplicate term is merged into
  another (`merge_terms/3`), and a term no claim value or narrower term
  uses (with its term mappings), a character or a property nothing uses is
  deleted (`delete_term/2`, `delete_character/2`, `delete_property/2`), by
  import.
  """

  import Ecto.Query

  alias Oaks.Accounts.Scope
  alias Oaks.Claims
  alias Oaks.Like
  alias Oaks.Materials
  alias Oaks.Observations
  alias Oaks.Repo
  alias Oaks.Vocabulary.{Character, Part, Property, Term, TermMapping}
  alias Oaks.Workbench.Fields

  @typedoc """
  A part in the tree: the part, its characters in order (each with its
  property) and its child parts in order.
  """
  @type tree_node :: %{part: Part.t(), characters: [Character.t()], children: [tree_node()]}

  # -- Reading --

  @doc """
  The parts tree, the workbench navigator's skeleton: root parts in their
  stored order (a reading order, plant to acorn), each with its characters
  (properties preloaded) by `character_sort_key/2` and its child parts by
  name, and so on down.
  """
  @spec tree() :: [tree_node()]
  def tree do
    parts = Repo.all(from(p in Part, order_by: [asc: p.position, asc: p.id]))

    characters =
      from(c in Character, preload: :property)
      |> Repo.all()
      |> Enum.group_by(& &1.part_id)

    children = Enum.group_by(parts, & &1.parent_id)

    build_nodes(Map.get(children, nil, []), children, characters)
  end

  defp build_nodes(parts, children, characters) do
    Enum.map(parts, fn part ->
      %{
        part: part,
        characters:
          characters
          |> Map.get(part.id, [])
          |> Enum.sort_by(&{character_sort_key(&1.label, part.name), &1.id}),
        children:
          children
          |> Map.get(part.id, [])
          |> Enum.sort_by(&{String.downcase(&1.name), &1.id})
          |> build_nodes(children, characters)
      }
    end)
  end

  @doc """
  What a character sorts by among its part's: its label, lowercased, with
  the part's name dropped from its front along with the colons and spaces
  after it, so labels that repeat the part's name and labels that don't
  sort together. A label that is only the name sorts first, and one that
  doesn't start with the name as a word keeps it.

      iex> Oaks.Vocabulary.character_sort_key("leaf apex", "leaf")
      "apex"

      iex> Oaks.Vocabulary.character_sort_key("awns per leaf", "leaf")
      "awns per leaf"

      iex> Oaks.Vocabulary.character_sort_key("Lower surface: color", "lower surface")
      "color"

      iex> Oaks.Vocabulary.character_sort_key("lower surface hair color", "lower surface")
      "hair color"

      iex> Oaks.Vocabulary.character_sort_key("leafy bracts", "leaf")
      "leafy bracts"

      iex> Oaks.Vocabulary.character_sort_key("margin", "margin")
      ""
  """
  @spec character_sort_key(String.t(), String.t()) :: String.t()
  def character_sort_key(label, part_name) do
    label = String.downcase(label)

    prefix =
      Regex.compile!("^" <> Regex.escape(String.downcase(part_name)) <> "(?:[:\\s]+|$)", "u")

    String.replace(label, prefix, "")
  end

  @doc "The part with `key`, or nil."
  @spec get_part_by_key(String.t()) :: Part.t() | nil
  def get_part_by_key(key), do: Repo.get_by(Part, key: key)

  @doc "Every property, by name: what a new character can take."
  @spec list_properties() :: [Property.t()]
  def list_properties, do: Repo.all(from(p in Property, order_by: [asc: p.name]))

  @doc "The character with `key`, its part and property preloaded, or nil."
  @spec get_character_by_key(String.t()) :: Character.t() | nil
  def get_character_by_key(key) do
    Character
    |> Repo.get_by(key: key)
    |> Repo.preload([:part, :property])
  end

  @doc "The character with `id`, its part and property preloaded, or nil."
  @spec get_character(integer()) :: Character.t() | nil
  def get_character(id), do: Character |> Repo.get(id) |> Repo.preload([:part, :property])

  @doc "The term with `id`, or nil."
  @spec get_term(integer() | nil) :: Term.t() | nil
  def get_term(nil), do: nil
  def get_term(id), do: Repo.get(Term, id)

  @doc """
  A property's terms, alphabetically (ignoring case): a fixed rule, so a
  term is where Jeff looks for it whatever order the terms were added in.
  """
  @spec list_terms(integer()) :: [Term.t()]
  def list_terms(property_id) do
    from(t in Term,
      where: t.property_id == ^property_id,
      order_by: [asc: fragment("lower(?)", t.name), asc: t.id]
    )
    |> Repo.all()
  end

  @doc "The terms with these ids, keyed by id."
  @spec get_terms([integer()]) :: %{integer() => Term.t()}
  def get_terms([]), do: %{}

  def get_terms(ids),
    do: from(t in Term, where: t.id in ^ids) |> Repo.all() |> Map.new(&{&1.id, &1})

  @doc """
  The characters whose label or key contains every word of `query`,
  case-insensitively, ordered by key, with part and property preloaded. The
  key carries the part's path (`leaf.lower-surface.vestiture`), so "lower
  vestiture" finds it. A blank query finds nothing.
  """
  @spec search_characters(String.t()) :: [Character.t()]
  def search_characters(query) do
    case String.split(query) do
      [] ->
        []

      words ->
        words
        |> Enum.reduce(from(c in Character), fn word, q ->
          pattern = Like.contains(word)

          where(
            q,
            [c],
            fragment("lower(?) LIKE ? ESCAPE '\\'", c.label, ^pattern) or
              fragment("? LIKE ? ESCAPE '\\'", c.key, ^pattern)
          )
        end)
        |> order_by([c], asc: c.key)
        |> preload([:part, :property])
        |> Repo.all()
    end
  end

  # -- Creating --

  @doc "Creates a part."
  @spec create_part(map()) :: {:ok, Part.t()} | {:error, Ecto.Changeset.t()}
  def create_part(attrs), do: %Part{} |> Part.changeset(attrs) |> Repo.insert()

  @doc "Creates a property."
  @spec create_property(map()) :: {:ok, Property.t()} | {:error, Ecto.Changeset.t()}
  def create_property(attrs), do: %Property{} |> Property.changeset(attrs) |> Repo.insert()

  @doc "Creates a character; a unit only on a measure's."
  @spec create_character(map()) :: {:ok, Character.t()} | {:error, Ecto.Changeset.t()}
  def create_character(attrs) do
    %Character{}
    |> Character.changeset(attrs)
    |> validate_character()
    |> Repo.insert()
  end

  @doc """
  Checks that a character has a unit only if its property is a measure: what
  the table can't, since it reads the property's row. The import applies it
  as its prepare hook.
  """
  @spec validate_character(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def validate_character(changeset) do
    unit = Ecto.Changeset.get_field(changeset, :unit)
    property_id = Ecto.Changeset.get_field(changeset, :property_id)

    with true <- changeset.valid? and not is_nil(unit),
         %Property{kind: kind} when kind != "measure" <- Repo.get(Property, property_id) do
      Ecto.Changeset.add_error(changeset, :unit, "is only for a measure")
    else
      _ -> changeset
    end
  end

  @doc """
  The unit a character's measures are in: its own, else its property's (nil
  for anything but a measure). The property must be preloaded.
  """
  @spec unit(Character.t()) :: String.t() | nil
  def unit(%Character{unit: unit, property: %Property{unit: property_unit}}),
    do: unit || property_unit

  @doc "Creates a term."
  @spec create_term(map()) :: {:ok, Term.t()} | {:error, Ecto.Changeset.t()}
  def create_term(attrs), do: %Term{} |> Term.changeset(attrs) |> Repo.insert()

  @doc """
  Adds a term to a property, after its others, from the workbench: it is
  then offered on every character of that property. A name the same as an
  existing term's (`same_name?/2`) returns that term instead of a
  near-duplicate.
  """
  @spec add_term(Scope.t() | nil, integer(), String.t()) ::
          {:ok, Term.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def add_term(scope, property_id, name) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> find_or_add_term(property_id, name) end)
  end

  defp find_or_add_term(property_id, name) do
    terms = list_terms(property_id)

    case Enum.find(terms, &same_name?(&1, name)) do
      nil ->
        position = terms |> Enum.map(& &1.position) |> Enum.max(fn -> -1 end)
        create_term(%{property_id: property_id, name: name, position: position + 1})

      term ->
        {:ok, term}
    end
  end

  @typedoc """
  What a term merge did: the term merged and deleted, the one kept, how
  many claim values moved to it and how many were folded into one their
  claim already had, how many wordings and narrower terms now point at it,
  whether the merged term's name became a wording of it, and whether it
  took the merged term's definition.
  """
  @type merge :: %{
          old: Term.t(),
          kept: Term.t(),
          values_moved: non_neg_integer(),
          values_merged: non_neg_integer(),
          mappings: non_neg_integer(),
          narrower: non_neg_integer(),
          wording_added: boolean(),
          definition_taken: boolean()
        }

  @doc """
  Merges a near-duplicate term into another of the same property, in one
  transaction: its claim values move to the kept term
  (`Oaks.Claims.retarget_term/2`), as do the wordings mapped to it and the
  terms narrower than it, its name becomes a wording of the kept term
  (unless the property already maps that wording), the kept term takes its
  definition if it has none, and then it is deleted. A kept term narrower
  than the merged one, at any depth, takes the merged one's place under
  its broader term, so no term ends up narrower than itself. There is no button for
  it: the workbench's term picker keeps near-duplicates from being added,
  and the import (`term_merges`) cleans up the ones made
  before it.
  """
  @spec merge_terms(Scope.t() | nil, integer(), integer()) ::
          {:ok, merge()} | {:error, :unauthorized | String.t()}
  def merge_terms(scope, old_id, kept_id) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> merge_term_rows(old_id, kept_id) end)
  end

  # `merge_terms/3`'s merge, in the caller's transaction, with no scope:
  # only for the import, which runs it in its own transaction (going on past
  # an error to report every record's) behind its agent token (W1).
  @doc false
  @spec merge_term_rows(integer(), integer()) :: {:ok, merge()} | {:error, String.t()}
  def merge_term_rows(old_id, kept_id) do
    old = get_term(old_id)
    kept = get_term(kept_id)

    cond do
      is_nil(old) ->
        {:error, "no term has id #{old_id}"}

      is_nil(kept) ->
        {:error, "no term has id #{kept_id}"}

      old.id == kept.id ->
        {:error, "a term can't be merged into itself"}

      old.property_id != kept.property_id ->
        {:error, "#{old.name} and #{kept.name} are terms of different properties"}

      true ->
        {:ok, move_term(old, kept)}
    end
  end

  defp move_term(old, kept) do
    values = Claims.retarget_term(old.id, kept.id)

    {mappings, _} =
      Repo.update_all(from(m in TermMapping, where: m.term_id == ^old.id),
        set: [term_id: kept.id]
      )

    # The kept term may itself be narrower than the old one, at any depth:
    # it then takes the old one's place, before the old one's narrower
    # terms move under it.
    kept_changes =
      [
        if(narrower_than?(kept, old.id), do: {:broader_id, old.broader_id}),
        if(blank?(kept.definition) and not blank?(old.definition),
          do: {:definition, old.definition}
        )
      ]
      |> Enum.reject(&is_nil/1)

    kept = kept |> Ecto.Changeset.change(kept_changes) |> Repo.update!()

    {narrower, _} =
      Repo.update_all(from(t in Term, where: t.broader_id == ^old.id), set: [broader_id: kept.id])

    Repo.delete!(old)

    %{
      old: old,
      kept: kept,
      values_moved: values.moved,
      values_merged: values.merged,
      mappings: mappings,
      narrower: narrower,
      wording_added: add_wording(kept, old.name),
      definition_taken: Keyword.has_key?(kept_changes, :definition)
    }
  end

  # Whether a term is narrower than another, through its broader terms.
  defp narrower_than?(term, ancestor_id, seen \\ [])
  defp narrower_than?(nil, _ancestor_id, _seen), do: false
  defp narrower_than?(%Term{broader_id: nil}, _ancestor_id, _seen), do: false
  defp narrower_than?(%Term{broader_id: id}, id, _seen), do: true

  defp narrower_than?(%Term{broader_id: id}, ancestor_id, seen) do
    if id in seen,
      do: false,
      else: narrower_than?(get_term(id), ancestor_id, [id | seen])
  end

  defp blank?(text), do: is_nil(text) or String.trim(text) == ""

  # A merged term's name, as a wording of the term it was merged into, so a
  # source that uses it still maps; unless the property maps it already.
  defp add_wording(kept, wording) do
    taken =
      Repo.exists?(
        from(m in TermMapping,
          where:
            m.property_id == ^kept.property_id and
              fragment("lower(?)", m.wording) == ^String.downcase(wording)
        )
      )

    unless taken do
      %TermMapping{}
      |> TermMapping.changeset(%{
        property_id: kept.property_id,
        wording: wording,
        term_id: kept.id
      })
      |> Repo.insert!()
    end

    not taken
  end

  @doc """
  The terms (or plain names, such as value tags) that match what is typed,
  best first, for a picker that filters as Jeff types: those holding
  every word typed, anywhere in the name, ignoring case and hyphens. One
  equal to it comes first, then those starting with it, then those with a
  word starting with it, then the rest, each in the list's order. Nothing
  typed matches nothing.
  """
  @spec match_names([Term.t() | String.t()], String.t()) :: [Term.t() | String.t()]
  def match_names(names, typed) do
    wanted = normalize_name(typed)

    case String.split(wanted) do
      [] ->
        []

      words ->
        names
        |> Enum.map(&{&1, normalize_name(name(&1))})
        |> Enum.with_index()
        |> Enum.filter(fn {{_, name}, _} -> Enum.all?(words, &String.contains?(name, &1)) end)
        |> Enum.sort_by(fn {{_, name}, i} -> {match_rank(name, wanted), i} end)
        |> Enum.map(fn {{item, _}, _} -> item end)
    end
  end

  defp match_rank(name, name), do: 0

  defp match_rank(name, wanted) do
    cond do
      String.starts_with?(name, wanted) -> 1
      String.contains?(" " <> name, " " <> wanted) -> 2
      true -> 3
    end
  end

  @doc """
  The terms (or plain names) close to a new one about to be added, most
  alike first, at most `limit`: so Jeff picks "dry soil" rather than add
  "dry soils". Close is one name holding the other, a word of three
  letters or more that starts a word of the other ("soil", "soils"), or a
  spelling very like it. One equal to it, ignoring
  case and hyphens, isn't new and is left out.
  """
  @spec similar_names([Term.t() | String.t()], String.t(), pos_integer()) ::
          [Term.t() | String.t()]
  def similar_names(names, typed, limit \\ 8) do
    wanted = normalize_name(typed)
    words = wanted |> String.split() |> Enum.filter(&(String.length(&1) >= 3))

    names
    |> Enum.map(&{&1, normalize_name(name(&1))})
    |> Enum.filter(fn {_, name} -> name != wanted and close?(name, wanted, words) end)
    |> Enum.sort_by(fn {_, name} -> -String.jaro_distance(name, wanted) end)
    |> Enum.take(limit)
    |> Enum.map(&elem(&1, 0))
  end

  @doc "Whether two terms or names are the same, ignoring case, spacing and hyphens."
  @spec same_name?(Term.t() | String.t(), Term.t() | String.t()) :: boolean()
  def same_name?(a, b), do: normalize_name(name(a)) == normalize_name(name(b))

  defp close?(_name, "", _words), do: false

  defp close?(name, wanted, words) do
    String.contains?(name, wanted) or String.contains?(wanted, name) or
      Enum.any?(String.split(name), &shares_word?(&1, words)) or
      String.jaro_distance(name, wanted) >= 0.85
  end

  defp shares_word?(word, words),
    do:
      Enum.any?(words, fn other ->
        String.starts_with?(word, other) or
          (String.length(word) >= 3 and String.starts_with?(other, word))
      end)

  defp name(%Term{name: name}), do: name
  defp name(name) when is_binary(name), do: name

  defp normalize_name(text) do
    text
    |> to_string()
    |> String.downcase()
    |> String.replace(~r/[-–]/u, " ")
    |> String.split()
    |> Enum.join(" ")
  end

  # -- Editing parts and characters --

  @doc """
  The key a new character of a part is offered: the part's key, then the
  label as a slug (lowercase ASCII letters and digits, accents dropped,
  anything else a hyphen between words). Nil when the label has no letter
  or digit.

      iex> Oaks.Vocabulary.derive_key("bark.inner", "Inner bark colour")
      "bark.inner.inner-bark-colour"

      iex> Oaks.Vocabulary.derive_key("acorn.cup", "Écaille shape (relative)")
      "acorn.cup.ecaille-shape-relative"

      iex> Oaks.Vocabulary.derive_key("leaf", " – ")
      nil
  """
  @spec derive_key(String.t(), String.t()) :: String.t() | nil
  def derive_key(part_key, label) do
    slug =
      label
      |> :unicode.characters_to_nfd_binary()
      |> String.replace(~r/\p{Mn}/u, "")
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/, "-")
      |> String.trim("-")

    if slug == "", do: nil, else: "#{part_key}.#{slug}"
  end

  @doc "Renames a part, for an editor's `scope`: its name alone, never its key."
  @spec rename_part(Scope.t() | nil, Part.t(), String.t()) ::
          {:ok, Part.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def rename_part(scope, %Part{} = part, name) do
    with :ok <- Scope.require_editor(scope),
         do: part |> Part.changeset(%{name: name}) |> Repo.update()
  end

  @doc "Renames a character, for an editor's `scope`: its label alone, never its key."
  @spec rename_character(Scope.t() | nil, Character.t(), String.t()) ::
          {:ok, Character.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def rename_character(scope, %Character{} = character, label) do
    with :ok <- Scope.require_editor(scope),
         do: character |> Character.changeset(%{label: label}) |> Repo.update()
  end

  @doc """
  Adds a character to a part, for an editor's `scope`: `attrs` gives its
  property (`property_id`), `label`, `key` (blank takes `derive_key/2`'s)
  and `unit` (only for a measure's, as `create_character/1` checks).
  """
  @spec add_character(Scope.t() | nil, Part.t(), map()) ::
          {:ok, Character.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def add_character(scope, %Part{} = part, attrs) do
    with :ok <- Scope.require_editor(scope) do
      attrs = Map.new(attrs, fn {name, value} -> {to_string(name), value} end)
      key = attrs["key"]

      key =
        if is_binary(key) and String.trim(key) != "",
          do: key,
          else: derive_key(part.key, to_string(attrs["label"]))

      attrs
      |> Map.take(~w(property_id label unit))
      |> Map.merge(%{"part_id" => part.id, "key" => key})
      |> create_character()
    end
  end

  @doc """
  Adds a sub-part under `parent`, for an editor's `scope`: named `name`,
  keyed by `derive_key/2` from the parent's key and the name, as a
  character of it would be. Sub-parts are listed by name, but a part needs
  a position, so it takes the next after its siblings'.
  """
  @spec add_part(Scope.t() | nil, Part.t(), String.t()) ::
          {:ok, Part.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def add_part(scope, %Part{} = parent, name) when is_binary(name) do
    with :ok <- Scope.require_editor(scope) do
      Repo.transact(fn ->
        create_part(%{
          "name" => name,
          "key" => derive_key(parent.key, name),
          "parent_id" => parent.id,
          "position" => next_position(parent)
        })
      end)
    end
  end

  defp next_position(%Part{} = parent) do
    from(p in Part, where: p.parent_id == ^parent.id, select: max(p.position))
    |> Repo.one()
    |> case do
      nil -> 0
      last -> last + 1
    end
  end

  @doc """
  What uses a part: its child parts and characters, the material links
  placing material at it, the observations showing it or tagged on it,
  and the source text fields the workbench shows at it (`Oaks.Workbench.Fields`), whose
  places are keys in code.
  """
  @spec part_usage(Part.t()) :: %{
          children: non_neg_integer(),
          characters: non_neg_integer(),
          material: non_neg_integer(),
          observations: non_neg_integer(),
          fields: [atom()]
        }
  def part_usage(%Part{} = part) do
    %{
      children: Repo.aggregate(from(p in Part, where: p.parent_id == ^part.id), :count),
      characters: Repo.aggregate(from(c in Character, where: c.part_id == ^part.id), :count),
      material: Materials.count_placed({:part, part.id}),
      observations: Observations.count_using({:part, part.id}),
      fields: Fields.fields_at({:part, part.key})
    }
  end

  @doc """
  What uses a character: the claims filling it (any source's, so the
  citations of and to them too), the material links placing material at
  it, the observations showing it or tagged on it, and the source text
  fields the workbench shows at it.
  """
  @spec character_usage(Character.t()) :: %{
          claims: non_neg_integer(),
          material: non_neg_integer(),
          observations: non_neg_integer(),
          fields: [atom()]
        }
  def character_usage(%Character{} = character) do
    %{
      claims: Claims.count_for_character(character.id),
      material: Materials.count_placed({:character, character.id}),
      observations: Observations.count_using({:character, character.id}),
      fields: Fields.fields_at({:character, character.key})
    }
  end

  @doc """
  What uses a term: the claim values holding it, the term mappings
  pointing at it (a source's wording of it) and its narrower terms. Only
  the claim values and narrower terms keep it from being deleted
  (`delete_term/2`): its term mappings go with it.
  """
  @spec term_usage(Term.t()) :: %{
          claim_values: non_neg_integer(),
          term_mappings: non_neg_integer(),
          narrower: non_neg_integer()
        }
  def term_usage(%Term{} = term) do
    %{
      claim_values: Claims.count_values_for_term(term.id),
      term_mappings: Repo.aggregate(from(m in TermMapping, where: m.term_id == ^term.id), :count),
      narrower: Repo.aggregate(from(t in Term, where: t.broader_id == ^term.id), :count)
    }
  end

  @doc "What uses a property: the characters and terms on it."
  @spec property_usage(Property.t()) :: %{
          characters: non_neg_integer(),
          terms: non_neg_integer()
        }
  def property_usage(%Property{} = property) do
    %{
      characters:
        Repo.aggregate(from(c in Character, where: c.property_id == ^property.id), :count),
      terms: Repo.aggregate(from(t in Term, where: t.property_id == ^property.id), :count)
    }
  end

  # What each usage count counts, in the order a phrase names them.
  @usage_nouns [
    {:children, "child part", "child parts"},
    {:characters, "character", "characters"},
    {:terms, "term", "terms"},
    {:claims, "claim", "claims"},
    {:claim_values, "claim value", "claim values"},
    {:term_mappings, "term mapping", "term mappings"},
    {:narrower, "narrower term", "narrower terms"},
    {:material, "material link", "material links"},
    {:observations, "observation", "observations"}
  ]

  @doc """
  What a usage map (`part_usage/1`, `character_usage/1`, `term_usage/1`,
  `property_usage/1`) counts, as a phrase, or nil when nothing uses the
  row.

      iex> Oaks.Vocabulary.usage_phrase(%{claims: 1, material: 3, fields: [:bark]})
      "1 claim, 3 material links and the sources' bark text"

      iex> Oaks.Vocabulary.usage_phrase(%{characters: 0, terms: 0})
      nil
  """
  @spec usage_phrase(map()) :: String.t() | nil
  def usage_phrase(usage) do
    items =
      Enum.flat_map(@usage_nouns, fn {key, one, many} ->
        case Map.get(usage, key, 0) do
          0 -> []
          1 -> ["1 #{one}"]
          n -> ["#{n} #{many}"]
        end
      end) ++ fields_phrase(Map.get(usage, :fields, []))

    case items do
      [] -> nil
      [one] -> one
      _many -> Enum.join(Enum.drop(items, -1), ", ") <> " and " <> List.last(items)
    end
  end

  defp fields_phrase([]), do: []

  defp fields_phrase(fields),
    do: ["the sources' #{Enum.map_join(fields, " and ", &Fields.label/1)} text"]

  @doc """
  Deletes a part, for an editor's `scope`, refusing while anything uses it
  (`part_usage/1`), with what does.
  """
  @spec delete_part(Scope.t() | nil, Part.t()) ::
          {:ok, Part.t()} | {:error, :unauthorized | {:in_use, map()} | Ecto.Changeset.t()}
  def delete_part(scope, %Part{} = part), do: delete_unused(scope, part, &part_usage/1)

  @doc """
  Deletes a character, for an editor's `scope`, refusing while anything
  uses it (`character_usage/1`), with what does.
  """
  @spec delete_character(Scope.t() | nil, Character.t()) ::
          {:ok, Character.t()} | {:error, :unauthorized | {:in_use, map()} | Ecto.Changeset.t()}
  def delete_character(scope, %Character{} = character),
    do: delete_unused(scope, character, &character_usage/1)

  @doc """
  Deletes a term, for an editor's `scope`, with the term mappings pointing
  at it: a mapping is only a source's wording of the term, and attaches to
  no species. Refuses while claim values hold the term or terms are
  narrower than it (`term_usage/1`), with those counts.
  """
  @spec delete_term(Scope.t() | nil, Term.t()) ::
          {:ok, Term.t()} | {:error, :unauthorized | {:in_use, map()} | Ecto.Changeset.t()}
  def delete_term(scope, %Term{} = term) do
    with :ok <- Scope.require_editor(scope),
         {:ok, %{term: term}} <- Repo.transact(fn -> delete_term_and_mappings(term) end),
         do: {:ok, term}
  end

  @doc """
  Deletes a property, for an editor's `scope`, refusing while anything
  uses it (`property_usage/1`), with what does.
  """
  @spec delete_property(Scope.t() | nil, Property.t()) ::
          {:ok, Property.t()} | {:error, :unauthorized | {:in_use, map()} | Ecto.Changeset.t()}
  def delete_property(scope, %Property{} = property),
    do: delete_unused(scope, property, &property_usage/1)

  # The deletes above, by id, in the caller's transaction, with no scope and
  # what uses the row as a message: only for the import (`term_deletes`,
  # `character_deletes`, `property_deletes`), which runs them in its own
  # transaction (going on past an error to report every record's) behind
  # its agent token (W1), as it does `merge_term_rows/2`. A term's property
  # comes preloaded, and the wordings of the term mappings deleted with it
  # are returned, for the import's report.
  @doc false
  @spec delete_term_row(integer()) ::
          {:ok, %{term: Term.t(), wordings: [String.t()]}}
          | {:error, String.t() | Ecto.Changeset.t()}
  def delete_term_row(id), do: delete_row(Term, id, &delete_term_and_mappings/1, :property)

  @doc false
  @spec delete_character_row(integer()) ::
          {:ok, Character.t()} | {:error, String.t() | Ecto.Changeset.t()}
  def delete_character_row(id),
    do: delete_row(Character, id, &delete_if_unused(&1, character_usage(&1)))

  @doc false
  @spec delete_property_row(integer()) ::
          {:ok, Property.t()} | {:error, String.t() | Ecto.Changeset.t()}
  def delete_property_row(id),
    do: delete_row(Property, id, &delete_if_unused(&1, property_usage(&1)))

  defp delete_row(schema, id, delete, preload \\ []) do
    case schema |> Repo.get(id) |> Repo.preload(preload) do
      nil ->
        {:error, "no #{schema.__schema__(:source)} record has id #{id}"}

      row ->
        case delete.(row) do
          {:error, {:in_use, usage}} ->
            {:error, "#{row_name(row)} is still used by #{usage_phrase(usage)}"}

          deleted ->
            deleted
        end
    end
  end

  # A term's mappings don't keep it: they are deleted first (the foreign
  # key would cascade, but the import reports their wordings).
  defp delete_term_and_mappings(%Term{} = term) do
    usage = Map.take(term_usage(term), [:claim_values, :narrower])

    if unused?(usage) do
      mappings = from(m in TermMapping, where: m.term_id == ^term.id)

      wordings =
        mappings
        |> order_by([m], asc: fragment("lower(?)", m.wording), asc: m.id)
        |> select([m], m.wording)
        |> Repo.all()

      Repo.delete_all(mappings)
      with {:ok, term} <- Repo.delete(term), do: {:ok, %{term: term, wordings: wordings}}
    else
      {:error, {:in_use, usage}}
    end
  end

  defp row_name(%Character{key: key}), do: key
  defp row_name(%{name: name}), do: name

  defp delete_unused(scope, row, usage_of) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> delete_if_unused(row, usage_of.(row)) end)
  end

  defp delete_if_unused(row, usage) do
    if unused?(usage),
      do: Repo.delete(row),
      else: {:error, {:in_use, usage}}
  end

  defp unused?(usage), do: Enum.all?(Map.values(usage), &(&1 in [0, []]))

  @doc "Creates a term mapping, whose term must belong to its property."
  @spec create_term_mapping(map()) :: {:ok, TermMapping.t()} | {:error, Ecto.Changeset.t()}
  def create_term_mapping(attrs) do
    %TermMapping{}
    |> TermMapping.changeset(attrs)
    |> validate_term_mapping()
    |> Repo.insert()
  end

  @doc """
  Checks that a term mapping's term belongs to its property: what the table
  can't, since it reads the term's row. The import applies it as its
  prepare hook.
  """
  @spec validate_term_mapping(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def validate_term_mapping(changeset) do
    property_id = Ecto.Changeset.get_field(changeset, :property_id)
    term_id = Ecto.Changeset.get_field(changeset, :term_id)

    with true <- changeset.valid?,
         %Term{property_id: term_property} when term_property != property_id <-
           Repo.get(Term, term_id) do
      Ecto.Changeset.add_error(changeset, :term_id, "is a term of another property")
    else
      _ -> changeset
    end
  end
end
