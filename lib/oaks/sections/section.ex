defmodule Oaks.Sections.Section do
  @moduledoc """
  A section of Oak Compendium's prose about one species or higher taxon,
  Markdown, labelled by its tags (`Oaks.Sections.SectionTag`), in order by
  `position` then id (positions needn't be unique).

  `text` is stored as typed: not trimmed, since that would fight the
  workbench's debounced saves, only `\\r\\n` made `\\n`, and at most
  #{20_000} codepoints. An empty text is allowed: a new section is empty
  until written. `lock_version` is Ecto's optimistic lock on the text
  (`Oaks.Sections.update_text/4`), so a save from a second tab returns
  `{:error, :stale}` instead of overwriting.

  `provenance` is how the section came in, and never changes:

    * `typed`: made empty in the workbench;
    * `from_material`: made from a material item's text, which it cites;
    * `imported`: by an import;
    * `site_text_2026_11`: the site's Oak Compendium text as it was in
      2026-11 (the `workbench-sections-1` load);
    * `agent_assembled`: put together by an agent.

  `agent_text` flags text that still holds agent-written words Jeff hasn't
  reworked; only he clears it, and editing the text never does.
  `external_key` is the import's natural key; the workbench never sets it.

  The source, species and taxon are other contexts' rows, held as plain
  ids (S1). They are RESTRICT, so one with sections can't be deleted.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Oaks.Sections.SectionTag

  @provenances ~w(typed from_material imported site_text_2026_11 agent_assembled)
  @max_text 20_000

  @type t :: %__MODULE__{
          id: integer() | nil,
          source_id: integer() | nil,
          species_id: integer() | nil,
          taxon_id: integer() | nil,
          text: String.t(),
          position: integer() | nil,
          provenance: String.t() | nil,
          agent_text: boolean(),
          external_key: String.t() | nil,
          lock_version: integer(),
          tags: [SectionTag.t()] | Ecto.Association.NotLoaded.t(),
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "sections" do
    field :text, :string, default: ""
    field :position, :integer
    field :provenance, :string
    field :agent_text, :boolean, default: false
    field :external_key, :string
    field :lock_version, :integer, default: 1
    # Foreign keys into other contexts' tables, as plain ids (S1).
    field :source_id, :integer
    field :species_id, :integer
    field :taxon_id, :integer

    # In the order they were added: the first is the section's label.
    has_many :tags, SectionTag, preload_order: [asc: :id]

    timestamps(type: :utc_datetime)
  end

  @doc "How a section can come in."
  @spec provenances() :: [String.t()]
  def provenances, do: @provenances

  @fields ~w(source_id species_id taxon_id position provenance agent_text external_key)a

  @doc """
  The changeset for a whole section, as the import and `Oaks.Sections`'
  create use it. The subject, source, provenance and key never change once
  stored.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(section, attrs) do
    section
    |> cast(attrs, @fields)
    |> cast_text(attrs)
    |> validate_required([:source_id, :position, :provenance])
    |> validate_number(:position, greater_than_or_equal_to: 0)
    |> validate_inclusion(:provenance, @provenances)
    |> validate_subject()
    |> refuse_changes([:source_id, :species_id, :taxon_id, :provenance, :external_key])
    |> declare_constraints()
  end

  @doc "The changeset for a new text: only the text, as typed."
  @spec text_changeset(t(), map()) :: Ecto.Changeset.t()
  def text_changeset(section, attrs) do
    section
    |> cast_text(attrs)
    |> declare_constraints()
  end

  # As typed: an empty text is a text, not a missing one, and nothing is
  # trimmed. Only line endings are normalized.
  defp cast_text(changeset, attrs) do
    changeset
    |> cast(attrs, [:text], empty_values: [nil])
    |> then(fn cs -> if get_field(cs, :text), do: cs, else: put_change(cs, :text, "") end)
    |> update_change(:text, &String.replace(&1, "\r\n", "\n"))
    |> validate_change(:text, fn :text, text ->
      if text |> String.codepoints() |> length() > @max_text,
        do: [text: "is longer than #{@max_text} characters"],
        else: []
    end)
  end

  # Exactly one of a species and a taxon.
  defp validate_subject(changeset) do
    case {get_field(changeset, :species_id), get_field(changeset, :taxon_id)} do
      {nil, nil} -> add_error(changeset, :species_id, "needs a species or a taxon")
      {_species, nil} -> changeset
      {nil, _taxon} -> changeset
      _both -> add_error(changeset, :species_id, "can't be set with a taxon")
    end
  end

  defp refuse_changes(%Ecto.Changeset{data: %{id: id}} = changeset, fields)
       when not is_nil(id) do
    Enum.reduce(fields, changeset, fn field, cs ->
      if changed?(cs, field), do: add_error(cs, field, "can't be changed once stored"), else: cs
    end)
  end

  defp refuse_changes(changeset, _fields), do: changeset

  defp declare_constraints(changeset) do
    changeset
    |> check_constraint(:species_id, name: :sections_subject)
    |> check_constraint(:provenance, name: :sections_provenance)
    |> foreign_key_constraint(:source_id)
    |> foreign_key_constraint(:species_id)
    |> foreign_key_constraint(:taxon_id)
    |> unique_constraint(:external_key)
  end
end
