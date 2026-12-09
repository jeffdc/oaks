defmodule Oaks.Claims.ClaimValue do
  @moduledoc """
  One of a claim's parsed values, ordered by `position` from 0:

    * `term`: a term of the character's property (`term_id`, nothing else);
    * `measure`: (abs min) min–max (abs max), `min` or `max` at least, in
      `unit`; "(2)3–4(5)" is abs min 2, min 3, max 4, abs max 5, "9" is
      min = max = 9, "to 5" is max 5 alone. A count is a measure without a
      unit, in whole numbers;
    * `relative`: a hybrid's value relative to its parents (`relation`:
      intermediate, like one parent, beyond them), naming the parent
      (`relative_to_id`) exactly when it is like one.

  A claim holds several terms ("glabrous or puberulent"), or one measure,
  or one relative value. Which kind a claim may hold follows its
  character's property: the table can't check that, since it is on other
  rows, so `Oaks.Claims.validate_value/1` does. A measure on a measure
  character needs a unit, one of mm, cm, m, in, ft and fraction; it may
  differ from the character's own unit (a source that gives a leaf in mm
  where the character is in cm keeps its unit). The term and the parent
  species are other contexts' rows, held as plain ids (S1).
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [trim_strings: 1]

  alias Oaks.Claims.{Claim, ValueTag}

  @kinds ~w(term measure relative)
  @relations ~w(intermediate like_parent beyond_parents)
  @numbers [:abs_min, :min, :max, :abs_max]

  @type t :: %__MODULE__{
          id: integer() | nil,
          claim_id: integer() | nil,
          position: integer() | nil,
          kind: String.t() | nil,
          term_id: integer() | nil,
          abs_min: float() | nil,
          min: float() | nil,
          max: float() | nil,
          abs_max: float() | nil,
          unit: String.t() | nil,
          relation: String.t() | nil,
          relative_to_id: integer() | nil,
          tags: [ValueTag.t()] | Ecto.Association.NotLoaded.t()
        }

  schema "claim_values" do
    field :position, :integer
    field :kind, :string
    field :abs_min, :float
    field :min, :float
    field :max, :float
    field :abs_max, :float
    field :unit, :string
    field :relation, :string
    # Foreign keys into other contexts' tables, as plain ids (S1).
    field :term_id, :integer
    field :relative_to_id, :integer

    belongs_to :claim, Claim
    has_many :tags, ValueTag, preload_order: [asc: :tag]
  end

  @doc "The kinds of value."
  @spec kinds() :: [String.t()]
  def kinds, do: @kinds

  @doc "The numbers of a measure, in their order."
  @spec numbers() :: [atom()]
  def numbers, do: @numbers

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(value, attrs) do
    value
    |> cast(attrs, [
      :claim_id,
      :position,
      :kind,
      :term_id,
      :unit,
      :relation,
      :relative_to_id | @numbers
    ])
    |> trim_strings()
    |> validate_required([:claim_id, :position, :kind])
    |> validate_number(:position, greater_than_or_equal_to: 0)
    |> validate_inclusion(:kind, @kinds)
    |> validate_inclusion(:relation, @relations)
    |> validate_columns()
    |> validate_order()
    |> check_constraint(:kind, name: :claim_values_kind)
    |> check_constraint(:relation, name: :claim_values_relation)
    |> check_constraint(:term_id, name: :claim_values_term)
    |> check_constraint(:min, name: :claim_values_measure)
    |> check_constraint(:relation, name: :claim_values_relative)
    |> check_constraint(:min, name: :claim_values_order)
    |> foreign_key_constraint(:claim_id)
    |> foreign_key_constraint(:term_id)
    |> foreign_key_constraint(:relative_to_id)
    |> unique_constraint([:claim_id, :position],
      error_key: :position,
      message: "is already a value of this claim"
    )
  end

  # Each kind sets only its own columns.
  defp validate_columns(changeset) do
    set =
      for f <- [:term_id, :unit, :relation, :relative_to_id | @numbers],
          get_field(changeset, f),
          do: f

    case get_field(changeset, :kind) do
      "term" ->
        changeset
        |> require_one([:term_id], "a term value needs its term")
        |> refuse(set -- [:term_id], "is not for a term value")

      "measure" ->
        changeset
        |> require_one([:min, :max], "a measure needs a min or a max")
        |> refuse(set -- [:unit | @numbers], "is not for a measure")

      "relative" ->
        changeset
        |> require_one([:relation], "a relative value needs its relation")
        |> refuse(set -- [:relation, :relative_to_id], "is not for a relative value")
        |> validate_parent()

      _ ->
        changeset
    end
  end

  defp require_one(changeset, [field | _] = fields, message) do
    if Enum.any?(fields, &get_field(changeset, &1)),
      do: changeset,
      else: add_error(changeset, field, message)
  end

  defp refuse(changeset, fields, message),
    do: Enum.reduce(fields, changeset, &add_error(&2, &1, message))

  # A relative value names the parent exactly when it is like one.
  defp validate_parent(changeset) do
    case {get_field(changeset, :relation), get_field(changeset, :relative_to_id)} do
      {"like_parent", nil} ->
        add_error(changeset, :relative_to_id, "is required when like one parent")

      {relation, id} when relation != "like_parent" and not is_nil(id) ->
        add_error(changeset, :relative_to_id, "is only for a value like one parent")

      _ ->
        changeset
    end
  end

  # abs min <= min <= max <= abs max, wherever both sides are set.
  defp validate_order(changeset) do
    numbers = for f <- @numbers, n = get_field(changeset, f), do: n

    if numbers == Enum.sort(numbers),
      do: changeset,
      else: add_error(changeset, :min, "must be in order: abs min, min, max, abs max")
  end
end
