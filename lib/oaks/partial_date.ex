defmodule Oaks.PartialDate do
  @moduledoc """
  Ported from gallformers' `Gallformers.Sources.PartialDate`
  (lib/gallformers/sources/partial_date.ex, taxogall branch, commit
  6bcf96b2), with `precisions/0` and `first_day?/2` added for the changesets
  that store one.

  A date known to a year, a month or a day, as sources give them (`"1897"`,
  `"1897-05"`, `"1897-05-14"`): a source's authored date, and later a claim's
  stated date.

  It is stored as the first day of the period it names plus its precision,
  so `"1897"` is `{~D[1897-01-01], :year}`.
  """

  @type precision :: :year | :month | :day

  @doc "The precisions, coarsest first."
  @spec precisions() :: [precision()]
  def precisions, do: [:year, :month, :day]

  @doc """
  Parses `YYYY`, `YYYY-MM` or `YYYY-MM-DD` into its first day and precision.
  """
  @spec parse(String.t()) :: {:ok, {Date.t(), precision()}} | :error
  def parse(<<y::binary-size(4)>>), do: build([y, "01", "01"], :year)
  def parse(<<y::binary-size(4), ?-, m::binary-size(2)>>), do: build([y, m, "01"], :month)

  def parse(<<y::binary-size(4), ?-, m::binary-size(2), ?-, d::binary-size(2)>>),
    do: build([y, m, d], :day)

  def parse(_), do: :error

  @doc "Formats a stored date at its precision, the inverse of `parse/1`."
  @spec format(Date.t(), precision()) :: String.t()
  def format(%Date{} = date, :year), do: pad(date.year, 4)
  def format(%Date{} = date, :month), do: "#{pad(date.year, 4)}-#{pad(date.month, 2)}"
  def format(%Date{} = date, :day), do: Date.to_iso8601(date)

  @doc """
  Whether `date` is the first day of the period `precision` names, as a
  stored partial date must be: 1 January for a year, the 1st for a month.
  """
  @spec first_day?(Date.t(), precision()) :: boolean()
  def first_day?(%Date{month: 1, day: 1}, :year), do: true
  def first_day?(%Date{}, :year), do: false
  def first_day?(%Date{day: day}, :month), do: day == 1
  def first_day?(%Date{}, :day), do: true

  defp build(parts, precision) do
    with [year, month, day] when is_integer(year) and is_integer(month) and is_integer(day) <-
           Enum.map(parts, &digits/1),
         {:ok, date} <- Date.new(year, month, day) do
      {:ok, {date, precision}}
    else
      _ -> :error
    end
  end

  defp digits(string) do
    if string =~ ~r/\A[0-9]+\z/, do: String.to_integer(string)
  end

  defp pad(number, width), do: number |> Integer.to_string() |> String.pad_leading(width, "0")
end
