defmodule Oaks.Citations.Citation do
  @moduledoc """
  One citation: an Oak Compendium claim or section (the citer, exactly one
  of `claim_id` and `section_id`) citing a claim of any source, a material
  item or an iNat observation (exactly one of `cited_claim_id`,
  `material_id` and `inat_observation_id`).

  A material is cited whole, or by a passage: `span_start` and
  `span_length` in codepoints of the material's text, from 0, and the
  `quote`, the passage exactly as sliced, all three set together and only
  with a material. Codepoints are what SQLite's `length()` and `substr()`
  count, so the table checks `length(quote)` against the span; Elixir's
  `String.length/1` counts graphemes and is never used for spans.
  `Oaks.Citations.locate/3` finds a passage in the text.

  The quote is material text, so it is private like material, and never
  shown by `inspect`. The rows it points at are other contexts', held as
  plain ids (S1), except the citing and cited claims, which are claims all
  the same.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{
          id: integer() | nil,
          claim_id: integer() | nil,
          section_id: integer() | nil,
          cited_claim_id: integer() | nil,
          material_id: integer() | nil,
          span_start: integer() | nil,
          span_length: integer() | nil,
          quote: String.t() | nil,
          inat_observation_id: integer() | nil,
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "citations" do
    field :span_start, :integer
    field :span_length, :integer
    # Material text: private, so a crash report or log line shows
    # `**redacted**` instead.
    field :quote, :string, redact: true
    field :inat_observation_id, :integer
    # Foreign keys into other contexts' tables, as plain ids (S1).
    field :claim_id, :integer
    field :section_id, :integer
    field :cited_claim_id, :integer
    field :material_id, :integer

    timestamps(type: :utc_datetime)
  end

  @fields ~w(claim_id section_id cited_claim_id material_id span_start span_length
             inat_observation_id)a

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(citation, attrs) do
    citation
    |> cast(attrs, @fields)
    # The quote exactly as sliced: a passage of spaces is still a passage.
    |> cast(attrs, [:quote], empty_values: [nil])
    |> exactly_one([:claim_id, :section_id], "needs one citer: a claim or a section")
    |> exactly_one(
      [:cited_claim_id, :material_id, :inat_observation_id],
      "cites one thing: a claim, a material or an observation"
    )
    |> validate_span()
    |> validate_number(:inat_observation_id, greater_than: 0)
    |> validate_not_self()
    |> check_constraint(:claim_id, name: :citations_citing)
    |> check_constraint(:cited_claim_id, name: :citations_cited)
    |> check_constraint(:span_start, name: :citations_span)
    |> check_constraint(:inat_observation_id, name: :citations_observation)
    |> check_constraint(:cited_claim_id, name: :citations_not_self)
    |> foreign_key_constraint(:claim_id)
    |> foreign_key_constraint(:section_id)
    |> foreign_key_constraint(:cited_claim_id)
    |> foreign_key_constraint(:material_id)
    |> unique_constraint(:claim_id, name: :idx_citations_unique, message: "already cites this")
  end

  defp exactly_one(changeset, [first | _] = fields, message) do
    if Enum.count(fields, &get_field(changeset, &1)) == 1,
      do: changeset,
      else: add_error(changeset, first, message)
  end

  # Span, length and quote together, only for a material, the quote's
  # codepoints as many as the span's.
  defp validate_span(changeset) do
    case for(f <- [:span_start, :span_length, :quote], do: get_field(changeset, f)) do
      [nil, nil, nil] ->
        changeset

      [start, length, quote] when is_integer(start) and is_integer(length) and is_binary(quote) ->
        changeset
        |> validate_number(:span_start, greater_than_or_equal_to: 0)
        |> validate_number(:span_length, greater_than: 0)
        |> validate_span_material()
        |> validate_quote_length(quote, length)

      _partial ->
        add_error(changeset, :span_start, "needs its start, length and quote together")
    end
  end

  defp validate_span_material(changeset) do
    if get_field(changeset, :material_id),
      do: changeset,
      else: add_error(changeset, :span_start, "is only for a material")
  end

  defp validate_quote_length(changeset, quote, length) do
    if codepoints(quote) == length,
      do: changeset,
      else: add_error(changeset, :quote, "must be as long as the span")
  end

  defp validate_not_self(changeset) do
    claim_id = get_field(changeset, :claim_id)

    if claim_id && claim_id == get_field(changeset, :cited_claim_id),
      do: add_error(changeset, :cited_claim_id, "can't be the citing claim itself"),
      else: changeset
  end

  defp codepoints(text), do: text |> String.codepoints() |> length()
end
