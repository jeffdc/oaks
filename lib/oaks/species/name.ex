defmodule Oaks.Species.Name do
  @moduledoc """
  A species' synonym or common name, one row each.

  `kind` is `"synonym"` or `"common_name"`. A synonym has no `source_id`; a
  common name carries the source that gives it and points at the species'
  data from that source through `(species_id, source_id)`. `position` is the
  name's place in the list an editor sees, from 0.

  The editing forms keep their text: a comma-separated list or a JSON array.
  `parse_text/1` turns either into names, and `format_text/1` writes them
  back as a JSON array, as the forms showed them before the rows existed.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Ecto.Query
  import Oaks.ChangesetHelpers, only: [trim_strings: 1]

  alias Oaks.Repo
  alias Oaks.Sources.{Source, SpeciesSource}
  alias Oaks.Species.Species

  @kinds ~w(synonym common_name)

  @type t :: %__MODULE__{
          id: integer() | nil,
          species_id: integer() | nil,
          kind: String.t() | nil,
          name: String.t() | nil,
          source_id: integer() | nil,
          position: integer() | nil
        }

  schema "names" do
    field :kind, :string
    field :name, :string
    field :position, :integer

    belongs_to :species, Species
    belongs_to :source, Source
  end

  @doc """
  Casts one name row.

  A common name needs a source and a synonym must not have one. The
  constraints are declared too, so the import reports a broken name on its
  record.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(name, attrs) do
    name
    |> cast(attrs, [:species_id, :kind, :name, :source_id, :position])
    |> trim_strings()
    |> validate_required([:species_id, :kind, :name, :position])
    |> validate_inclusion(:kind, @kinds)
    |> validate_source()
    |> validate_species_source()
    |> foreign_key_constraint(:species_id)
    |> foreign_key_constraint(:source_id)
    |> unique_constraint([:species_id, :name],
      error_key: :name,
      message: "is already a name of this species"
    )
    |> unique_constraint([:species_id, :source_id, :name],
      error_key: :name,
      message: "is already a name of this species from this source"
    )
  end

  defp validate_source(changeset) do
    kind = get_field(changeset, :kind)
    source_id = get_field(changeset, :source_id)

    cond do
      kind == "common_name" and is_nil(source_id) ->
        add_error(changeset, :source_id, "must be given for a common name")

      kind == "synonym" and not is_nil(source_id) ->
        add_error(changeset, :source_id, "must be empty for a synonym")

      true ->
        changeset
    end
  end

  # A common name belongs to a species' data from a source; SQLite can't
  # name the composite key it is checked by, so the changeset says it
  # plainly (the import reports it on the record instead of crashing).
  defp validate_species_source(changeset) do
    species_id = get_field(changeset, :species_id)
    source_id = get_field(changeset, :source_id)

    if changeset.valid? and get_field(changeset, :kind) == "common_name" and
         is_integer(species_id) and is_integer(source_id) do
      exists? =
        Repo.exists?(
          from ss in SpeciesSource,
            where: ss.species_id == ^species_id and ss.source_id == ^source_id
        )

      if exists?,
        do: changeset,
        else: add_error(changeset, :source_id, "has no data for this species")
    else
      changeset
    end
  end

  # -- Names as text --

  @doc """
  Normalizes a name for comparison: case, surrounding and repeated
  whitespace, and the spacing after the hybrid sign.

      iex> Oaks.Species.Name.key(" ×  Numidica ")
      "×numidica"
  """
  @spec key(String.t()) :: String.t()
  def key(name) do
    name
    |> String.split()
    |> Enum.join(" ")
    |> String.replace(~r/^×\s*/u, "×")
    |> String.downcase()
  end

  @doc """
  Parses the editor's list: a comma-separated list or a JSON array of names.
  Blank entries are dropped; anything else that isn't a name is an error.

      iex> Oaks.Species.Name.parse_text(" alba, rubra ,, ")
      {:ok, ["alba", "rubra"]}

      iex> Oaks.Species.Name.parse_text(~s(["alba"]))
      {:ok, ["alba"]}

      iex> Oaks.Species.Name.parse_text("")
      {:ok, []}
  """
  @spec parse_text(String.t() | [String.t()] | nil) ::
          {:ok, [String.t()]} | {:error, String.t()}
  def parse_text(nil), do: {:ok, []}
  def parse_text(value) when is_list(value), do: normalize_entries(value)

  def parse_text(value) when is_binary(value) do
    trimmed = String.trim(value)

    cond do
      trimmed in ["", "null", "[]"] ->
        {:ok, []}

      String.starts_with?(trimmed, "[") ->
        case Jason.decode(trimmed) do
          {:ok, list} when is_list(list) -> normalize_entries(list)
          _ -> {:error, "must be a JSON array or a comma-separated list"}
        end

      true ->
        trimmed |> String.split(",") |> normalize_entries()
    end
  end

  defp normalize_entries(entries) do
    if Enum.all?(entries, &is_binary/1) do
      names =
        entries
        |> Enum.map(&(&1 |> String.split() |> Enum.join(" ")))
        |> Enum.reject(&(&1 == ""))
        |> Enum.uniq()

      {:ok, names}
    else
      {:error, "must contain only names"}
    end
  end

  @doc """
  Writes names as the form's text: a JSON array, or nil for none.
  """
  @spec format_text([String.t()] | nil) :: String.t() | nil
  def format_text([]), do: nil
  def format_text(nil), do: nil
  def format_text(names), do: Jason.encode!(names)

  @doc """
  Replaces a changed text field on `changeset` with its canonical text, or
  adds the form's visible error. Leaves the changeset alone when the
  attributes don't carry the field. The attributes may use atom or string
  keys.
  """
  @spec cast_text(Ecto.Changeset.t(), atom(), map()) :: Ecto.Changeset.t()
  def cast_text(changeset, field, attrs) do
    case Map.fetch(attrs, field) do
      {:ok, value} ->
        put_parsed(changeset, field, value)

      :error ->
        case Map.fetch(attrs, Atom.to_string(field)) do
          {:ok, value} -> put_parsed(changeset, field, value)
          :error -> changeset
        end
    end
  end

  defp put_parsed(changeset, field, value) do
    case parse_text(value) do
      {:ok, names} -> put_change(changeset, field, format_text(names))
      {:error, message} -> add_error(changeset, field, message)
    end
  end

  @doc """
  The names a changed text field parsed to, or nil when the field didn't
  change.
  """
  @spec changed_list(Ecto.Changeset.t(), atom()) :: [String.t()] | nil
  def changed_list(changeset, field) do
    case Ecto.Changeset.fetch_change(changeset, field) do
      {:ok, text} ->
        case parse_text(text) do
          {:ok, names} -> names
          {:error, _message} -> []
        end

      :error ->
        nil
    end
  end
end
