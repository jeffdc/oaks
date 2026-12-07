defmodule Oaks.LikeTest do
  use ExUnit.Case, async: true

  alias Oaks.Like

  doctest Oaks.Like

  test "escapes the backslash, % and _" do
    assert Like.escape(~S|100% a_b \x|) == ~S|100\% a\_b \\x|
  end

  test "contains/1 lowercases and wraps the escaped term" do
    assert Like.contains("Q_Alba%") == ~S|%q\_alba\%%|
  end
end
