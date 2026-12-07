defmodule Oaks.Workbench.Fields do
  @moduledoc """
  The one map from the old site fields (`species_sources`' text columns,
  and the fields Jeff's 2026-11 sorting put material under) to where they
  show in the workbench (docs/facts-expansion/workbench-v1-step1.md,
  section 4). A field shows whole and verbatim at its place:

    * a part (`leaves` at the part `leaf`), and at every part and character
      under it;
    * a character (`growth_habit` at `plant.growth-form`);
    * a navigator entry (`range` at Range, `miscellaneous` at Notes).

  `url` is not a description: it is the link on the source's name.
  Places are vocabulary keys, so labels can change freely.
  """

  @type place :: {:part, String.t()} | {:character, String.t()} | {:entry, String.t()}

  @places [
    range: {:entry, "range"},
    growth_habit: {:character, "plant.growth-form"},
    leaves: {:part, "leaf"},
    flowers: {:part, "flower"},
    fruits: {:part, "acorn"},
    bark: {:part, "bark"},
    twigs: {:part, "twig"},
    buds: {:part, "bud"},
    hardiness_habitat: {:character, "plant.habitat"},
    miscellaneous: {:entry, "notes"}
  ]

  @labels %{
    growth_habit: "growth habit",
    hardiness_habitat: "hardiness and habitat",
    miscellaneous: "miscellaneous"
  }

  @doc "Every field with a place, in the source forms' order."
  @spec fields() :: [atom()]
  def fields, do: Keyword.keys(@places)

  @doc """
  Where `field` shows, or nil for a field with no place (`url`, which links
  the source's name, or anything unknown).

      iex> Oaks.Workbench.Fields.place(:leaves)
      {:part, "leaf"}

      iex> Oaks.Workbench.Fields.place(:url)
      nil
  """
  @spec place(atom()) :: place() | nil
  def place(field), do: Keyword.get(@places, field)

  @doc """
  The fields placed exactly at `place`, in order.

      iex> Oaks.Workbench.Fields.fields_at({:entry, "range"})
      [:range]
  """
  @spec fields_at(place()) :: [atom()]
  def fields_at(place), do: for({field, ^place} <- @places, do: field)

  @doc """
  The field's name as the workbench labels it.

      iex> Oaks.Workbench.Fields.label(:growth_habit)
      "growth habit"
  """
  @spec label(atom()) :: String.t()
  def label(field), do: Map.get_lazy(@labels, field, fn -> Atom.to_string(field) end)
end
