defmodule Oaks.VocabularyFixtures do
  @moduledoc """
  Parts, properties, characters and terms for tests (`Oaks.Vocabulary`),
  each with a unique key or name.
  """

  alias Oaks.Vocabulary
  alias Oaks.Vocabulary.{Character, Part, Property, Term}

  @doc "Creates a root part, or a child with `parent_id`. Defaults: a unique key and name, position 0."
  @spec part_fixture(map() | keyword()) :: Part.t()
  def part_fixture(attrs \\ %{}) do
    n = System.unique_integer([:positive])
    defaults = %{key: "part-#{n}", name: "part #{n}", position: 0}
    {:ok, part} = defaults |> Map.merge(Map.new(attrs)) |> Vocabulary.create_part()
    part
  end

  @doc "Creates a property. Defaults: a unique name, categorical."
  @spec property_fixture(map() | keyword()) :: Property.t()
  def property_fixture(attrs \\ %{}) do
    defaults = %{name: "property #{System.unique_integer([:positive])}", kind: "categorical"}
    {:ok, property} = defaults |> Map.merge(Map.new(attrs)) |> Vocabulary.create_property()
    property
  end

  @doc """
  Creates a character. Defaults: a unique key and label, position 0, and a
  new part and property unless `part_id` and `property_id` are given.
  """
  @spec character_fixture(map() | keyword()) :: Character.t()
  def character_fixture(attrs \\ %{}) do
    attrs = Map.new(attrs)
    n = System.unique_integer([:positive])

    defaults = %{
      key: "character-#{n}",
      label: "character #{n}",
      position: 0,
      part_id: Map.get_lazy(attrs, :part_id, fn -> part_fixture().id end),
      property_id: Map.get_lazy(attrs, :property_id, fn -> property_fixture().id end)
    }

    {:ok, character} = defaults |> Map.merge(attrs) |> Vocabulary.create_character()
    character
  end

  @doc """
  Creates a term. Defaults: a unique name, position 0, and a new property
  unless `property_id` is given.
  """
  @spec term_fixture(map() | keyword()) :: Term.t()
  def term_fixture(attrs \\ %{}) do
    attrs = Map.new(attrs)

    defaults = %{
      name: "term #{System.unique_integer([:positive])}",
      position: 0,
      property_id: Map.get_lazy(attrs, :property_id, fn -> property_fixture().id end)
    }

    {:ok, term} = defaults |> Map.merge(attrs) |> Vocabulary.create_term()
    term
  end
end
