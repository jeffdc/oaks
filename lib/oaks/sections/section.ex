defmodule Oaks.Sections.Section do
  @moduledoc """
  A section of Oak Compendium's prose about one species or higher taxon,
  Markdown, of one kind (`Oaks.Sections.Kinds`), which labels it and
  orders it among its subject's: a species' sections are of the species
  kinds, a taxon's only `overview`, and a subject has at most one of each
  (the unique indexes on `(species_id, kind)` and `(taxon_id, kind)`).
  The kind never changes once stored.

  `text` is stored as typed: not trimmed, since that would fight the
  workbench's debounced saves, only `\\r\\n` made `\\n`, and at most
  #{20_000} codepoints. An empty text is allowed: a new section is empty
  until written. `lock_version` is Ecto's optimistic lock on the text
  (`Oaks.Sections.update_text/4`), so a save from a second tab returns
  `{:error, :stale}` instead of overwriting. Any other change to a stored
  section's text (an import's update) moves the version on too, so a tab
  that loaded the old text can't save over the new.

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

  alias Oaks.Sections.Kinds

  @provenances ~w(typed from_material imported site_text_2026_11 agent_assembled)
  @max_text 20_000

  @type t :: %__MODULE__{
          id: integer() | nil,
          source_id: integer() | nil,
          species_id: integer() | nil,
          taxon_id: integer() | nil,
          kind: String.t() | nil,
          text: String.t(),
          provenance: String.t() | nil,
          agent_text: boolean(),
          external_key: String.t() | nil,
          lock_version: integer(),
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "sections" do
    field :kind, :string
    field :text, :string, default: ""
    field :provenance, :string
    field :agent_text, :boolean, default: false
    field :external_key, :string
    field :lock_version, :integer, default: 1
    # Foreign keys into other contexts' tables, as plain ids (S1).
    field :source_id, :integer
    field :species_id, :integer
    field :taxon_id, :integer

    timestamps(type: :utc_datetime)
  end

  @doc "How a section can come in."
  @spec provenances() :: [String.t()]
  def provenances, do: @provenances

  @fields ~w(source_id species_id taxon_id kind provenance agent_text external_key)a

  @doc """
  The changeset for a whole section, as the import and `Oaks.Sections`'
  create use it. The subject, source, kind, provenance and key never change
  once stored.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(section, attrs) do
    section
    |> cast(attrs, @fields)
    |> cast_text(attrs)
    |> validate_required([:source_id, :kind, :provenance])
    |> validate_inclusion(:provenance, @provenances)
    |> validate_subject()
    |> validate_kind()
    |> refuse_changes([:source_id, :species_id, :taxon_id, :kind, :provenance, :external_key])
    |> next_version()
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

  # One of the subject's kinds: a species' any but overview, a taxon's only
  # overview.
  defp validate_kind(changeset) do
    subject = if get_field(changeset, :taxon_id), do: :taxon, else: :species
    validate_inclusion(changeset, :kind, Kinds.keys(subject), message: "isn't a #{subject} kind")
  end

  # A stored section's new text is a new version of it.
  defp next_version(%Ecto.Changeset{data: %{id: id, lock_version: version}} = changeset)
       when not is_nil(id) do
    if changed?(changeset, :text),
      do: put_change(changeset, :lock_version, version + 1),
      else: changeset
  end

  defp next_version(changeset), do: changeset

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
    # SQLite names a column index's failure by its columns, whatever the
    # index's name (`idx_sections_species_kind`, `idx_sections_taxon_kind`).
    |> unique_constraint([:species_id, :kind],
      error_key: :kind,
      message: "is already a section of this species"
    )
    |> unique_constraint([:taxon_id, :kind],
      error_key: :kind,
      message: "is already a section of this taxon"
    )
  end
end
