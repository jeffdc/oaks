defmodule Oaks.Claims.ValueText do
  @moduledoc """
  A claim value as text, the one formatter the workbench and the public
  species page share (docs/facts-expansion/workbench-v1-step5-show.md,
  section 3): a term's name, a measure as "(2) 3–4 (5) cm", and a hybrid's
  relative value as data, for the caller to set the parent's name its own
  way (`Oaks.Workbench.value_label/3` writes "like Q. alba", the species
  page sets the name as `<.sci_name>`).
  """

  alias Oaks.Claims.ClaimValue

  @typedoc "A relative value as data: like one parent (by id), intermediate, or beyond both."
  @type relative :: {:like_parent, integer()} | :intermediate | :beyond_parents

  @doc """
  A value as text without its tags: a term's name from `terms` (keyed by
  id; "term #<id>" when missing), a measure as `measure_text/1` writes it,
  or a relative value as data.

      iex> ValueText.label(%ClaimValue{kind: "measure", min: 3.0, max: 4.0, unit: "cm"}, %{})
      "3–4 cm"

      iex> ValueText.label(%ClaimValue{kind: "relative", relation: "like_parent", relative_to_id: 7}, %{})
      {:like_parent, 7}

      iex> ValueText.label(%ClaimValue{kind: "relative", relation: "intermediate"}, %{})
      :intermediate
  """
  @spec label(ClaimValue.t(), %{integer() => %{name: String.t()}}) :: String.t() | relative()
  def label(%{kind: "term", term_id: id}, terms) do
    case terms[id] do
      nil -> "term ##{id}"
      term -> term.name
    end
  end

  def label(%{kind: "measure"} = value, _terms), do: measure_text(value)

  def label(%{kind: "relative", relation: "like_parent", relative_to_id: id}, _terms),
    do: {:like_parent, id}

  def label(%{kind: "relative", relation: "intermediate"}, _terms), do: :intermediate
  def label(%{kind: "relative"}, _terms), do: :beyond_parents

  @doc """
  The words for a relative value that names no parent.

      iex> ValueText.relative_text(:beyond_parents)
      "beyond the parents"
  """
  @spec relative_text(:intermediate | :beyond_parents) :: String.t()
  def relative_text(:intermediate), do: "intermediate between the parents"
  def relative_text(:beyond_parents), do: "beyond the parents"

  @doc """
  A measure as "(2) 3–4 (5) cm": an abs min or max shown only where it
  differs from the range, then the unit, if any. It is the notation
  `Oaks.Claims.parse_measure/2` reads back.

      iex> ValueText.measure_text(%ClaimValue{kind: "measure", abs_min: 2.0, min: 3.0, max: 4.0, abs_max: 5.0, unit: "cm"})
      "(2) 3–4 (5) cm"
  """
  @spec measure_text(ClaimValue.t()) :: String.t()
  def measure_text(value) do
    parts = measure_parts(value)

    [
      parts.abs_min && "(#{parts.abs_min})",
      parts.core,
      parts.abs_max && "(#{parts.abs_max})",
      value.unit
    ]
    |> Enum.filter(& &1)
    |> Enum.join(" ")
  end

  @doc """
  A measure's numbers as text: its range (`3–4`, `9`, `to 5`, `from 2`),
  and its absolute extremes where they differ from it (else nil).

      iex> ValueText.measure_parts(%ClaimValue{min: 9.0, max: 9.0, abs_max: 12.0})
      %{core: "9", abs_min: nil, abs_max: "12"}
  """
  @spec measure_parts(ClaimValue.t()) :: %{
          core: String.t(),
          abs_min: String.t() | nil,
          abs_max: String.t() | nil
        }
  def measure_parts(value) do
    core =
      case {value.min, value.max} do
        {min, max} when min == max -> number(min)
        {nil, max} -> "to " <> number(max)
        {min, nil} -> "from " <> number(min)
        {min, max} -> number(min) <> "–" <> number(max)
      end

    %{
      core: core,
      abs_min: extreme(value.abs_min, value.min),
      abs_max: extreme(value.abs_max, value.max)
    }
  end

  defp extreme(nil, _bound), do: nil
  defp extreme(n, bound) when n == bound, do: nil
  defp extreme(n, _bound), do: number(n)

  defp number(n) when n == trunc(n), do: Integer.to_string(trunc(n))
  defp number(n), do: Float.to_string(n)
end
