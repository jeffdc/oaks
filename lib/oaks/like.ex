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
end
