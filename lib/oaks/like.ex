defmodule Oaks.Like do
  @moduledoc """
  LIKE patterns for SQLite, escaped so `%`, `_` and `\\` in a query match
  themselves (rule D1). Use them with `ESCAPE '\\'`:

      where: fragment("lower(?) LIKE ? ESCAPE '\\\\'", s.name, ^Like.contains(query))
  """

  @doc "Escapes `\\`, `%` and `_` in `text` for a LIKE with `ESCAPE '\\'`."
  @spec escape(String.t()) :: String.t()
  def escape(text), do: String.replace(text, ~r/[\\%_]/, fn char -> "\\" <> char end)

  @doc "A pattern matching any text that contains `term`, lowercased: `%term%`."
  @spec contains(String.t()) :: String.t()
  def contains(term), do: "%" <> escape(String.downcase(term)) <> "%"

  @doc """
  The same test in memory, for text already loaded: whether `text`
  contains every one of `words`, case-insensitively. No words match
  anything.

      iex> Oaks.Like.contains_all?("Cup saucer-shaped, 50%", ["SAUCER", "50%"])
      true

      iex> Oaks.Like.contains_all?("Cup saucer-shaped", ["saucer", "deep"])
      false
  """
  @spec contains_all?(String.t(), [String.t()]) :: boolean()
  def contains_all?(text, words) do
    text = String.downcase(text)
    Enum.all?(words, &String.contains?(text, String.downcase(&1)))
  end
end
