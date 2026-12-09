defmodule Oaks.Materials.Material do
  @moduledoc """
  A text of Jeff's, as written: an iNat comment or identification remark,
  a manuscript paragraph, a review note, or (from step 2) a workbench note.
  Material is private: only the workbench shows it.

  `text` is stored exactly as sent, untrimmed, and never changes once
  stored, since step 2's citations quote spans of it by offset. Everything
  else about where it came from is as written too: `jeff_id_as_written`
  and `community_id_as_written` are the iNat taxa at the time, not links.

  A set-aside item says who set it aside (`set_aside_by`: `jeff`, or a
  `rule` such as the 2026-11 keyword filter), set exactly when `set_aside`
  is. `triage_state` is `new` (the inbox's, step 4), `unreviewed` (Jeff
  never looked at it: shown in a species' material, never in the inbox) or
  `triaged`. A duplicate points at its group's original
  (`duplicate_of_id`), never at another duplicate: that is
  `Oaks.Materials.validate_duplicate_of/1`, since it reads another row.
  `external_key` is its id where it came from (`c…`, `i…`, `s…`, `call:…`),
  unique where set.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [trim_strings: 1, validate_url: 2]

  alias Oaks.Materials.Link

  @kinds ~w(inat_comment id_remark manuscript review_note workbench_note)
  @authorships ~w(jeff cited not_jeff)
  @set_aside_bys ~w(jeff rule)
  @triage_states ~w(new unreviewed triaged)

  @type t :: %__MODULE__{
          id: integer() | nil,
          kind: String.t() | nil,
          text: String.t() | nil,
          written_on: Date.t() | nil,
          url: String.t() | nil,
          inat_observation_id: integer() | nil,
          location: String.t() | nil,
          jeff_id_as_written: String.t() | nil,
          community_id_as_written: String.t() | nil,
          authorship: String.t() | nil,
          set_aside: boolean(),
          set_aside_by: String.t() | nil,
          duplicate_of_id: integer() | nil,
          triage_state: String.t(),
          external_key: String.t() | nil,
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "materials" do
    field :kind, :string
    # Private, so `inspect` never shows them: a crash report or log line
    # that holds a material shows `**redacted**` instead.
    field :text, :string, redact: true
    field :written_on, :date
    field :url, :string, redact: true
    field :inat_observation_id, :integer
    field :location, :string, redact: true
    field :jeff_id_as_written, :string, redact: true
    field :community_id_as_written, :string, redact: true
    field :authorship, :string
    field :set_aside, :boolean, default: false
    field :set_aside_by, :string
    field :triage_state, :string, default: "new"
    field :external_key, :string

    belongs_to :duplicate_of, __MODULE__
    has_many :links, Link

    timestamps(type: :utc_datetime)
  end

  @doc "The kinds of material."
  @spec kinds() :: [String.t()]
  def kinds, do: @kinds

  @fields ~w(kind written_on url inat_observation_id location jeff_id_as_written
             community_id_as_written authorship set_aside set_aside_by duplicate_of_id
             triage_state external_key)a

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(material, attrs) do
    material
    |> cast(attrs, @fields)
    |> trim_strings()
    # The text after trimming the rest: it is kept exactly as sent, and a
    # text of spaces is still a text, not an empty value.
    |> cast(attrs, [:text], empty_values: [nil, ""])
    |> validate_required([:kind, :text, :authorship, :set_aside, :triage_state])
    |> refuse_text_change()
    |> validate_inclusion(:kind, @kinds)
    |> validate_inclusion(:authorship, @authorships)
    |> validate_inclusion(:set_aside_by, @set_aside_bys)
    |> validate_inclusion(:triage_state, @triage_states)
    |> validate_set_aside()
    |> validate_url(:url)
    |> check_constraint(:kind, name: :materials_kind)
    |> check_constraint(:authorship, name: :materials_authorship)
    |> check_constraint(:set_aside_by, name: :materials_set_aside_by)
    |> check_constraint(:set_aside_by, name: :materials_set_aside)
    |> check_constraint(:triage_state, name: :materials_triage_state)
    |> foreign_key_constraint(:duplicate_of_id)
    |> unique_constraint(:external_key)
  end

  defp refuse_text_change(%Ecto.Changeset{data: %{text: stored}} = changeset)
       when is_binary(stored) do
    if changed?(changeset, :text),
      do: add_error(changeset, :text, "can't be changed once stored"),
      else: changeset
  end

  defp refuse_text_change(changeset), do: changeset

  # Who set it aside is given exactly when it is set aside.
  defp validate_set_aside(changeset) do
    case {get_field(changeset, :set_aside), get_field(changeset, :set_aside_by)} do
      {true, nil} ->
        add_error(changeset, :set_aside_by, "is required when set aside")

      {false, by} when not is_nil(by) ->
        add_error(changeset, :set_aside_by, "is only for set-aside material")

      _ ->
        changeset
    end
  end
end
