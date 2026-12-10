defmodule Oaks.Claims.ValueTextTest do
  use ExUnit.Case, async: true

  alias Oaks.Claims.{ClaimValue, ValueText}

  doctest ValueText

  test "a relative value is data, for the caller to name the parent" do
    relative = &%ClaimValue{kind: "relative", relation: &1, relative_to_id: &2}

    assert ValueText.label(relative.("like_parent", 7), %{}) == {:like_parent, 7}
    assert ValueText.label(relative.("intermediate", nil), %{}) == :intermediate
    assert ValueText.label(relative.("beyond_parents", nil), %{}) == :beyond_parents
    assert ValueText.relative_text(:intermediate) == "intermediate between the parents"
  end

  test "a term is its name, a measure its notation" do
    term = %ClaimValue{kind: "term", term_id: 3}
    assert ValueText.label(term, %{3 => %{name: "obovate"}}) == "obovate"
    assert ValueText.label(term, %{}) == "term #3"

    measure = &struct(ClaimValue, Map.put(&1, :kind, "measure"))
    assert ValueText.label(measure.(%{min: 2.0, unit: "mm"}), %{}) == "from 2 mm"
    assert ValueText.label(measure.(%{max: 0.5, unit: "cm"}), %{}) == "to 0.5 cm"

    assert ValueText.label(measure.(%{abs_min: 0.0, min: 0.0, max: 0.0, abs_max: 2.0}), %{}) ==
             "0 (2)"
  end
end
