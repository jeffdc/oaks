defmodule Oaks.Sources.Source do
  @moduledoc """
  Ecto schema for the sources table.

  Represents a data source (website, book, personal observation, etc.)
  that provides information about oak species.

  `kind` says what sort of work it is (`kinds/0`); at most one source is
  Oak Compendium and one is Jeff's research. A source's authored date is a
  partial date (`Oaks.PartialDate`): `authored_date` is the first day of the
  period and `authored_precision` how much of it is known. Forms set both
  through the virtual `authored` (`"1897"`, `"1897-05"`, `"1897-05-14"`); an
  import sends the two columns. `source_type` and `year` stay while the
  public pages read them.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers

  alias Oaks.PartialDate
  alias Oaks.Sources.SpeciesSource

  @required_fields [:source_type, :name, :kind]

  @kinds ~w(book flora paper website database inaturalist dataset jeff_research oak_compendium legacy)

  @type t :: %__MODULE__{}

  schema "sources" do
    field :source_type, :string
    field :name, :string
    field :description, :string
    field :author, :string
    field :year, :integer
    field :url, :string
    field :isbn, :string
    field :doi, :string
    field :notes, :string
    field :license, :string
    field :license_url, :string
    field :kind, :string
    field :authored, :string, virtual: true
    field :authored_date, :date
    field :authored_precision, Ecto.Enum, values: PartialDate.precisions()

    has_many :species_sources, SpeciesSource
  end

  @doc "The kinds a source can be."
  @spec kinds() :: [String.t()]
  def kinds, do: @kinds

  @doc """
  Casts a source. A change to `authored` sets the authored date and
  precision (a blank one clears them); otherwise they are cast as given. The
  date must be the first day of its precision's period.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(source, attrs) do
    source
    |> cast(attrs, [
      :source_type,
      :name,
      :description,
      :author,
      :year,
      :url,
      :isbn,
      :doi,
      :notes,
      :license,
      :license_url,
      :kind,
      :authored,
      :authored_date,
      :authored_precision
    ])
    |> trim_strings()
    |> put_authored()
    |> validate_required(@required_fields)
    |> validate_inclusion(:kind, @kinds)
    |> validate_authored()
    |> validate_url(:url)
    |> validate_url(:license_url)
    |> check_constraint(:kind, name: :sources_kind)
    |> check_constraint(:authored_precision, name: :sources_authored)
    # SQLite names a failed column index by its columns, not its name
    # (idx_sources_one_of_kind).
    |> unique_constraint(:kind, message: "there is already a source of this kind")
  end

  @doc """
  Fills the virtual `authored` from the stored date (`"1897-05"`), as the
  form shows it.
  """
  @spec with_authored(t()) :: t()
  def with_authored(
        %__MODULE__{authored_date: %Date{} = date, authored_precision: precision} = source
      )
      when not is_nil(precision),
      do: %{source | authored: PartialDate.format(date, precision)}

  def with_authored(%__MODULE__{} = source), do: %{source | authored: nil}

  # `authored` sets both columns when it changes; a blank one clears them.
  # The form loads it with `with_authored/1`, so an untouched field is no
  # change.
  defp put_authored(changeset) do
    case fetch_change(changeset, :authored) do
      {:ok, nil} ->
        change(changeset, authored_date: nil, authored_precision: nil)

      {:ok, text} ->
        case PartialDate.parse(String.trim(text)) do
          {:ok, {date, precision}} ->
            change(changeset, authored_date: date, authored_precision: precision)

          :error ->
            add_error(changeset, :authored, "must be YYYY, YYYY-MM or YYYY-MM-DD")
        end

      :error ->
        changeset
    end
  end

  defp validate_authored(changeset) do
    date = get_field(changeset, :authored_date)
    precision = get_field(changeset, :authored_precision)

    cond do
      is_nil(date) and is_nil(precision) ->
        changeset

      Keyword.has_key?(changeset.errors, :authored_precision) ->
        changeset

      is_nil(date) or is_nil(precision) ->
        add_error(changeset, :authored_precision, "must be set together with the authored date")

      PartialDate.first_day?(date, precision) ->
        changeset

      true ->
        add_error(changeset, :authored_date, "must be the first day of its #{precision}")
    end
  end
end
