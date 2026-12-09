defmodule Oaks.Vocabulary do
  @moduledoc """
  The vocabulary trait claims are written in: parts (a tree of places on
  the plant), properties (kinds of observation), characters (a part ×
  property, the slot a claim fills), terms (a property's values) and term
  mappings (a source's wording onto a term). It owns `parts`, `properties`,
  `characters`, `terms` and `term_mappings`.

  The vocabulary is seeded by import and grows from the workbench as Jeff
  uses it (docs/facts-expansion/vocabulary-seed.md): the trait editor adds
  terms (`add_term/3`); parts, properties and characters still come by
  import, and their create functions serve the fixtures.
  """

  import Ecto.Query

  alias Oaks.Accounts.Scope
  alias Oaks.Like
  alias Oaks.Repo
  alias Oaks.Vocabulary.{Character, Part, Property, Term, TermMapping}

  @typedoc """
  A part in the tree: the part, its characters in order (each with its
  property) and its child parts in order.
  """
  @type tree_node :: %{part: Part.t(), characters: [Character.t()], children: [tree_node()]}

  # -- Reading --

  @doc """
  The parts tree, the workbench navigator's skeleton: root parts in order,
  each with its characters (properties preloaded) and children, in order.
  """
  @spec tree() :: [tree_node()]
  def tree do
    parts = Repo.all(from(p in Part, order_by: [asc: p.position, asc: p.id]))

    characters =
      from(c in Character, order_by: [asc: c.position, asc: c.id], preload: :property)
      |> Repo.all()
      |> Enum.group_by(& &1.part_id)

    children = Enum.group_by(parts, & &1.parent_id)

    build_nodes(Map.get(children, nil, []), children, characters)
  end

  defp build_nodes(parts, children, characters) do
    Enum.map(parts, fn part ->
      %{
        part: part,
        characters: Map.get(characters, part.id, []),
        children: build_nodes(Map.get(children, part.id, []), children, characters)
      }
    end)
  end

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

  @doc "A property's terms, in order."
  @spec list_terms(integer()) :: [Term.t()]
  def list_terms(property_id) do
    from(t in Term, where: t.property_id == ^property_id, order_by: [asc: t.position, asc: t.id])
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
  then offered on every character of that property. A name equal to an
  existing term's, ignoring case and surrounding spaces, returns that term
  instead of a near-duplicate.
  """
  @spec add_term(Scope.t() | nil, integer(), String.t()) ::
          {:ok, Term.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def add_term(scope, property_id, name) do
    with :ok <- Scope.require_editor(scope),
         do: Repo.transact(fn -> find_or_add_term(property_id, name) end)
  end

  defp find_or_add_term(property_id, name) do
    terms = list_terms(property_id)
    wanted = name |> to_string() |> String.trim() |> String.downcase()

    case Enum.find(terms, &(String.downcase(&1.name) == wanted)) do
      nil ->
        position = terms |> Enum.map(& &1.position) |> Enum.max(fn -> -1 end)
        create_term(%{property_id: property_id, name: name, position: position + 1})

      term ->
        {:ok, term}
    end
  end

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
