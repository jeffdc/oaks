defmodule Oaks.Claims.Claim do
  @moduledoc """
  What one source says about one species: a `trait` (a character's value),
  a `range` or a `status` (step 1 loads only traits). A trait names its
  character, and only a trait does.

  A source's claim (`changeset/2`) carries the source's words,
  `value_as_written`, required; its parsed values are
  `Oaks.Claims.ClaimValue` rows, only when the words parse ("(2)3–4(5)" is
  a measure, "very short" has none). Oak Compendium's claims are Jeff's
  conclusions (`conclusion_changeset/2`): values and no wording. There is
  one claim per source, species and character (a unique index), so a
  source's several statements on a character are several values of one
  claim. The stated date
  is a partial date (`Oaks.PartialDate`), its date and precision set
  together. Every claim says who made it (`made_by`: Jeff, the extraction
  tool's code or an agent) and when Jeff checked it (`checked_at`, nil
  while unchecked). A note and a certainty (1 to 4, `certainty_label/1`) are
  allowed on any claim; only Oak Compendium sets certainty.

  The source, species and character are other contexts' rows, held as
  plain ids (S1); the workbench composes them. They are RESTRICT, so a
  species or source with claims can't be deleted. The character never
  changes once stored, since the values were checked against it.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [trim_strings: 1, validate_url: 2]

  alias Oaks.Claims.ClaimValue
  alias Oaks.PartialDate

  @kinds ~w(trait range status)

  # Who made a claim: Jeff (typed in the workbench, or transcribed by him),
  # the extraction tool's code, or an agent mapping what code couldn't
  # (docs/facts-expansion/source-extraction-plan.md).
  @makers ~w(jeff code agent)

  # How sure Jeff is, in his words (species-model.md, open question 2,
  # settled 2026-12-08). An integer, so "tentative or unconfirmed" is
  # `certainty <= 2`.
  @certainties %{4 => "sure", 3 => "probable", 2 => "tentative", 1 => "unconfirmed"}

  @type t :: %__MODULE__{
          id: integer() | nil,
          source_id: integer() | nil,
          species_id: integer() | nil,
          kind: String.t() | nil,
          character_id: integer() | nil,
          value_as_written: String.t() | nil,
          quote: String.t() | nil,
          page: String.t() | nil,
          url: String.t() | nil,
          stated_date: Date.t() | nil,
          stated_precision: PartialDate.precision() | nil,
          note: String.t() | nil,
          certainty: integer() | nil,
          made_by: String.t() | nil,
          checked_at: DateTime.t() | nil,
          values: [ClaimValue.t()] | Ecto.Association.NotLoaded.t(),
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "claims" do
    field :kind, :string
    field :value_as_written, :string
    field :quote, :string
    field :page, :string
    field :url, :string
    field :stated_date, :date
    field :stated_precision, Ecto.Enum, values: PartialDate.precisions()
    field :note, :string
    field :certainty, :integer
    field :made_by, :string
    field :checked_at, :utc_datetime
    # Foreign keys into other contexts' tables, as plain ids: no
    # associations across contexts (S1). The workbench composes them.
    field :source_id, :integer
    field :species_id, :integer
    field :character_id, :integer

    has_many :values, ClaimValue, preload_order: [asc: :position]

    timestamps(type: :utc_datetime)
  end

  @doc "The kinds of claim."
  @spec kinds() :: [String.t()]
  def kinds, do: @kinds

  @doc "How sure a certainty says Jeff is, or nil for none."
  @spec certainty_label(integer() | nil) :: String.t() | nil
  def certainty_label(certainty), do: Map.get(@certainties, certainty)

  @fields ~w(source_id species_id kind character_id value_as_written quote page url
             stated_date stated_precision note certainty made_by checked_at)a

  @doc """
  The changeset for a source's claim, its words and who made it required.
  `checked_at` is when Jeff checked it, nil while unchecked.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(claim, attrs) do
    claim
    |> cast(attrs, @fields)
    |> trim_strings()
    |> validate_required([:source_id, :species_id, :kind, :value_as_written, :made_by])
    |> validate_inclusion(:made_by, @makers)
    |> validate_claim()
    |> PartialDate.validate(:stated_date, :stated_precision, "the stated date")
    |> validate_url(:url)
  end

  @doc """
  The changeset for an Oak Compendium conclusion, which has values and no
  wording: its source, species, kind and character when it is made, then
  only its note and how sure Jeff is. Who made it and when it was checked
  aren't taken from attrs: `Oaks.Claims` sets them.
  """
  @spec conclusion_changeset(t(), map()) :: Ecto.Changeset.t()
  def conclusion_changeset(%__MODULE__{id: nil} = claim, attrs) do
    claim
    |> cast(attrs, [:source_id, :species_id, :kind, :character_id])
    |> validate_required([:source_id, :species_id, :kind])
    |> validate_claim()
  end

  def conclusion_changeset(claim, attrs) do
    claim
    |> cast(attrs, [:note, :certainty])
    |> trim_strings()
    |> validate_claim()
  end

  defp validate_claim(changeset) do
    changeset
    |> validate_inclusion(:kind, @kinds)
    |> validate_character()
    |> refuse_character_change()
    |> validate_number(:certainty, greater_than_or_equal_to: 1, less_than_or_equal_to: 4)
    |> check_constraint(:kind, name: :claims_kind)
    |> check_constraint(:character_id, name: :claims_trait_character)
    |> check_constraint(:stated_precision, name: :claims_stated_precision)
    |> check_constraint(:stated_precision, name: :claims_stated)
    |> check_constraint(:certainty, name: :claims_certainty)
    |> check_constraint(:made_by, name: :claims_made_by)
    |> foreign_key_constraint(:source_id)
    |> foreign_key_constraint(:species_id)
    |> foreign_key_constraint(:character_id)
    |> unique_constraint([:source_id, :species_id, :character_id],
      error_key: :character_id,
      message: "already has a claim of this source for this species"
    )
  end

  # A stored claim keeps its character: its values were checked against
  # that character's property (`Oaks.Claims.validate_value/1`), and moving
  # them would skip the check. A claim on the wrong character is made again
  # on the right one.
  defp refuse_character_change(%Ecto.Changeset{data: %{id: id}} = changeset)
       when not is_nil(id) do
    if changed?(changeset, :character_id),
      do: add_error(changeset, :character_id, "can't be changed once stored"),
      else: changeset
  end

  defp refuse_character_change(changeset), do: changeset

  # A trait names its character, and only a trait does.
  defp validate_character(changeset) do
    case {get_field(changeset, :kind), get_field(changeset, :character_id)} do
      {"trait", nil} -> add_error(changeset, :character_id, "is required for a trait")
      {"trait", _id} -> changeset
      {_kind, nil} -> changeset
      _ -> add_error(changeset, :character_id, "is only for a trait")
    end
  end
end
