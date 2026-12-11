defmodule Oaks.Workbench.Fields do
  @moduledoc """
  Where the old site fields (`species_sources`' text columns, and the
  fields Jeff's 2026-11 sorting put material under) show in the workbench.
  A field shows whole and verbatim at the traits of the section kind it
  became (`Oaks.Sections.Kinds.for_field/1`), so a field's text and its
  section belong to the same traits:

    * a kind's root parts (`leaves` at the part `leaf`), and so every part
      and character under them;
    * a kind's single characters (`growth_habit` at `plant.height`, among
      others);
    * the navigator entry of a kind with no traits or with every trait
      (`range` at Range, `miscellaneous` at Notes).

  `url` is not a description: it is the link on the source's name.
  Places are vocabulary keys, so labels can change freely.
  """

  alias Oaks.Sections.Kinds

  @type place :: {:part, String.t()} | {:character, String.t()} | {:entry, String.t()}

  # In the source forms' order.
  @fields ~w(range growth_habit leaves flowers fruits bark twigs buds hardiness_habitat
             miscellaneous)a

  @labels %{
    growth_habit: "growth habit",
    hardiness_habitat: "hardiness and habitat",
    miscellaneous: "miscellaneous"
  }

  @doc "Every field with a place, in the source forms' order."
  @spec fields() :: [atom()]
  def fields, do: @fields

  @doc """
  Where `field` shows: its kind's root parts, then its characters, or the
  kind's navigator entry. None for a field with no kind (`url`, which links
  the source's name, or anything unknown).

      iex> Oaks.Workbench.Fields.places(:leaves)
      [{:part, "leaf"}, {:character, "plant.fall-color"}]

      iex> Oaks.Workbench.Fields.places(:miscellaneous)
      [{:entry, "notes"}]

      iex> Oaks.Workbench.Fields.places(:url)
      []
  """
  @spec places(atom()) :: [place()]
  def places(field) do
    kind = if field in @fields, do: Kinds.get(Kinds.for_field(field))

    case kind do
      %{traits: :all} -> [{:entry, kind.key}]
      %{traits: %{parts: [], characters: []}} -> [{:entry, kind.key}]
      %{traits: traits} -> keyed(:part, traits.parts) ++ keyed(:character, traits.characters)
      nil -> []
    end
  end

  defp keyed(type, keys), do: Enum.map(keys, &{type, &1})

  @doc """
  The fields shown at `place`, in order.

      iex> Oaks.Workbench.Fields.fields_at({:entry, "range"})
      [:range]

      iex> Oaks.Workbench.Fields.fields_at({:character, "plant.height"})
      [:growth_habit]
  """
  @spec fields_at(place()) :: [atom()]
  def fields_at(place), do: Enum.filter(@fields, &(place in places(&1)))

  @doc """
  The field's name as the workbench labels it.

      iex> Oaks.Workbench.Fields.label(:growth_habit)
      "growth habit"
  """
  @spec label(atom()) :: String.t()
  def label(field), do: Map.get_lazy(@labels, field, fn -> Atom.to_string(field) end)
end
