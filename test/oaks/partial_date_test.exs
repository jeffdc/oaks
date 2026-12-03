defmodule Oaks.PartialDateTest do
  use ExUnit.Case, async: true

  alias Oaks.PartialDate

  # Ported from gallformers' source_test.exs ("PartialDate").
  test "parses each precision and formats it back" do
    assert PartialDate.parse("1897") == {:ok, {~D[1897-01-01], :year}}
    assert PartialDate.parse("1897-05") == {:ok, {~D[1897-05-01], :month}}
    assert PartialDate.parse("1897-05-14") == {:ok, {~D[1897-05-14], :day}}

    assert PartialDate.format(~D[1897-01-01], :year) == "1897"
    assert PartialDate.format(~D[1897-05-01], :month) == "1897-05"
    assert PartialDate.format(~D[1897-05-14], :day) == "1897-05-14"
  end

  test "rejects anything else" do
    for bad <- ["", "97", "1897-5", "1897-00", "1897-02-30", "1897/05"] do
      assert PartialDate.parse(bad) == :error
    end
  end

  test "a stored date is the first day of its period" do
    assert PartialDate.first_day?(~D[1897-01-01], :year)
    refute PartialDate.first_day?(~D[1897-05-01], :year)
    assert PartialDate.first_day?(~D[1897-05-01], :month)
    refute PartialDate.first_day?(~D[1897-05-14], :month)
    assert PartialDate.first_day?(~D[1897-05-14], :day)
  end
end
