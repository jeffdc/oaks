defmodule Oaks.Sections.Kinds do
  @moduledoc """
  The one list of section kinds, in order: what a section is about, which
  labels it and orders it among its subject's, one section per kind. A new
  kind, or a change to a kind's traits, is a code change.

  Each kind has a key (stored in `sections.kind`), a label, a subject
  (`:species` or `:taxon`) and its traits: root part keys (`"leaf"`), whose
  every character belongs to the kind, and single character keys
  (`"plant.hardiness"`), since the plant part is a grab bag. `notes` has every
  trait; `range` and `overview` have none. Traits are vocabulary keys, so a
  new character under a mapped part joins its kind with no change here.
  """

  @type key :: String.t()
  @type subject :: :species | :taxon

  @type t :: %{
          key: key(),
          label: String.t(),
          subject: subject(),
          traits: :all | %{parts: [String.t()], characters: [String.t()]}
        }

  @none %{parts: [], characters: []}

  @kinds [
    %{key: "range", label: "Geographic range", subject: :species, traits: @none},
    %{
      key: "growth_habit",
      label: "Growth habit",
      subject: :species,
      traits: %{
        parts: ["trunk"],
        characters: ~w(plant.growth-form plant.height plant.relative-size plant.crown-shape
                        plant.crown-density plant.growth-rate)
      }
    },
    %{
      key: "leaves",
      label: "Leaves",
      subject: :species,
      traits: %{parts: ["leaf"], characters: ["plant.fall-color"]}
    },
    %{
      key: "flowers",
      label: "Flowers",
      subject: :species,
      traits: %{parts: ["flower"], characters: []}
    },
    %{
      key: "fruits",
      label: "Fruits (acorns)",
      subject: :species,
      traits: %{parts: ["acorn"], characters: []}
    },
    %{key: "bark", label: "Bark", subject: :species, traits: %{parts: ["bark"], characters: []}},
    %{
      key: "twigs",
      label: "Twigs and branches",
      subject: :species,
      traits: %{parts: ["twig", "branch"], characters: []}
    },
    %{key: "buds", label: "Buds", subject: :species, traits: %{parts: ["bud"], characters: []}},
    %{
      key: "hardiness_habitat",
      label: "Hardiness and habitat",
      subject: :species,
      traits: %{
        parts: [],
        characters: ~w(plant.habitat-landform plant.habitat-moisture plant.habitat-soil
                       plant.habitat-community plant.hardiness)
      }
    },
    %{
      key: "phenology",
      label: "Phenology",
      subject: :species,
      traits: %{parts: [], characters: ~w(plant.leaf-out-time plant.flowering-time)}
    },
    %{key: "notes", label: "Notes", subject: :species, traits: :all},
    %{key: "overview", label: "Overview", subject: :taxon, traits: @none}
  ]

  @by_key Map.new(@kinds, &{&1.key, &1})
  @order @kinds |> Enum.with_index() |> Map.new(fn {kind, i} -> {kind.key, i} end)

  # The old site fields (`Oaks.Workbench.Fields`) by the kind each became:
  # the same names, but for miscellaneous.
  @renamed_fields %{miscellaneous: "notes"}

  @doc "Every kind, in order."
  @spec all() :: [t()]
  def all, do: @kinds

  @doc """
  The kinds for a species' sections or a taxon's, in order.

      iex> Oaks.Sections.Kinds.for_subject(:taxon) |> Enum.map(& &1.key)
      ["overview"]
  """
  @spec for_subject(subject()) :: [t()]
  def for_subject(subject), do: Enum.filter(@kinds, &(&1.subject == subject))

  @doc """
  Every kind's key, in order, or a subject's.

      iex> Oaks.Sections.Kinds.keys() |> Enum.take(3)
      ["range", "growth_habit", "leaves"]

      iex> Oaks.Sections.Kinds.keys(:taxon)
      ["overview"]
  """
  @spec keys() :: [key()]
  def keys, do: Enum.map(@kinds, & &1.key)

  @spec keys(subject()) :: [key()]
  def keys(subject), do: subject |> for_subject() |> Enum.map(& &1.key)

  @doc """
  The kind with `key`, or nil.

      iex> Oaks.Sections.Kinds.get("bark").label
      "Bark"

      iex> Oaks.Sections.Kinds.get("miscellaneous")
      nil
  """
  @spec get(key() | nil) :: t() | nil
  def get(key), do: Map.get(@by_key, key)

  @doc """
  A kind's label, or the key as given for one that isn't a kind.

      iex> Oaks.Sections.Kinds.label("fruits")
      "Fruits (acorns)"
  """
  @spec label(key()) :: String.t()
  def label(key) do
    case get(key) do
      %{label: label} -> label
      nil -> key
    end
  end

  @doc """
  A kind's place in the list, from 0, for sorting; any other key sorts
  last.

      iex> Oaks.Sections.Kinds.order("range")
      0

      iex> Oaks.Sections.Kinds.order("notes") < Oaks.Sections.Kinds.order("overview")
      true
  """
  @spec order(key() | nil) :: non_neg_integer()
  def order(key), do: Map.get(@order, key, length(@kinds))

  @doc """
  Whether a trait belongs to a kind: `key` is a character's key or a
  part's, whose root part (before the first `.`) is one of the kind's parts,
  or it is one of the kind's characters. Every trait belongs to `notes`.

      iex> Oaks.Sections.Kinds.traits?("leaves", "leaf.margin.shape")
      true

      iex> Oaks.Sections.Kinds.traits?("leaves", "plant.fall-color")
      true

      iex> Oaks.Sections.Kinds.traits?("growth_habit", "plant.habitat-soil")
      false
  """
  @spec traits?(key(), String.t()) :: boolean()
  def traits?(kind, key) do
    case get(kind) do
      %{traits: :all} -> true
      %{traits: traits} -> root_part(key) in traits.parts or key in traits.characters
      nil -> false
    end
  end

  @doc """
  The species kind that a trait belongs to, other than `notes`, or nil: a
  material placed there is offered to that kind's section first.

      iex> Oaks.Sections.Kinds.for_trait("acorn.cup")
      "fruits"

      iex> Oaks.Sections.Kinds.for_trait("plant.flowering-time")
      "phenology"

      iex> Oaks.Sections.Kinds.for_trait("plant.ploidy")
      nil
  """
  @spec for_trait(String.t()) :: key() | nil
  def for_trait(key) do
    @kinds
    |> Enum.find(&(&1.subject == :species and &1.traits != :all and traits?(&1.key, key)))
    |> then(&(&1 && &1.key))
  end

  @doc """
  The kind an old site field (`Oaks.Workbench.Fields`) became, or nil for
  one that has none (`url`).

      iex> Oaks.Sections.Kinds.for_field(:hardiness_habitat)
      "hardiness_habitat"

      iex> Oaks.Sections.Kinds.for_field(:miscellaneous)
      "notes"

      iex> Oaks.Sections.Kinds.for_field(:url)
      nil
  """
  @spec for_field(atom()) :: key() | nil
  def for_field(field) do
    key = Map.get_lazy(@renamed_fields, field, fn -> Atom.to_string(field) end)

    case get(key) do
      %{subject: :species} -> key
      _ -> nil
    end
  end

  defp root_part(key), do: key |> String.split(".", parts: 2) |> hd()
end
