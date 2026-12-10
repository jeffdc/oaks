defmodule Oaks.Import.Tables do
  @moduledoc """
  The tables a bulk import (`Oaks.Import`) can write, in the order it
  processes them.

  Each entry names the body key (the table's name), the Ecto schema whose
  `changeset/2` every record goes through, the foreign keys that may point at
  other records in the body (`refs`: field => target table), the fields an
  update may not change (`immutable_on_update`: renames go through the app),
  and an optional `prepare` hook that adjusts a valid changeset before it is
  written. One entry, `term_merges`, isn't a table: its `merge` runs on each
  record's checked ids in place of a write.

  The import is the one writer that bypasses the contexts, on purpose: it
  needs every write in one transaction that keeps going after an error, so
  it calls the schemas' changesets directly. A hook copies whatever a context
  adds on top of its changeset (see the taxa entry).

  Records are processed table by table in this order, then in array order,
  so a record can refer only to records before it. A new model adds its
  tables here.
  """

  alias Oaks.Claims
  alias Oaks.Claims.{Claim, ClaimValue, ValueTag}
  alias Oaks.Materials
  alias Oaks.Materials.{Link, Material}
  alias Oaks.Sections
  alias Oaks.Sections.Section
  alias Oaks.Sources.Source
  alias Oaks.Sources.SpeciesSource
  alias Oaks.Species.Name
  alias Oaks.Species.Species
  alias Oaks.Taxonomy
  alias Oaks.Taxonomy.Taxon
  alias Oaks.Vocabulary
  alias Oaks.Vocabulary.{Character, Part, Property, Term, TermMapping, TermMerge}

  @type action :: :create | :update

  @type t :: %{
          required(:name) => String.t(),
          required(:schema) => module(),
          required(:changeset) => (struct(), map() -> Ecto.Changeset.t()),
          required(:refs) => %{atom() => String.t()},
          required(:immutable_on_update) => [atom()],
          required(:prepare) => (Ecto.Changeset.t(), action() -> Ecto.Changeset.t()) | nil,
          optional(:merge) => (integer(), integer() -> {:ok, map()} | {:error, String.t()})
        }

  @doc "Every importable table, in processing order."
  @spec all() :: [t()]
  def all do
    [
      %{
        name: "sources",
        schema: Source,
        changeset: &Source.changeset/2,
        refs: %{},
        immutable_on_update: [],
        prepare: nil
      },
      %{
        name: "taxa",
        schema: Taxon,
        changeset: &Taxon.changeset/2,
        refs: %{parent_id: "taxa"},
        immutable_on_update: [:name, :level],
        prepare: &prepare_taxon/2
      },
      %{
        name: "species",
        schema: Species,
        changeset: &Species.changeset/2,
        refs: %{taxon_id: "taxa", parent1_id: "species", parent2_id: "species"},
        immutable_on_update: [:scientific_name],
        prepare: nil
      },
      %{
        name: "species_sources",
        schema: SpeciesSource,
        changeset: &SpeciesSource.changeset/2,
        refs: %{species_id: "species", source_id: "sources"},
        immutable_on_update: [],
        prepare: nil
      },
      %{
        name: "names",
        schema: Name,
        changeset: &Name.changeset/2,
        refs: %{species_id: "species", source_id: "sources"},
        immutable_on_update: [],
        prepare: nil
      },
      %{
        name: "parts",
        schema: Part,
        changeset: &Part.changeset/2,
        refs: %{parent_id: "parts"},
        immutable_on_update: [:key],
        prepare: nil
      },
      %{
        name: "properties",
        schema: Property,
        changeset: &Property.changeset/2,
        refs: %{},
        immutable_on_update: [:kind],
        prepare: nil
      },
      %{
        name: "characters",
        schema: Character,
        changeset: &Character.changeset/2,
        refs: %{part_id: "parts", property_id: "properties"},
        immutable_on_update: [:key, :property_id],
        prepare: fn changeset, _action -> Vocabulary.validate_character(changeset) end
      },
      %{
        name: "terms",
        schema: Term,
        changeset: &Term.changeset/2,
        refs: %{property_id: "properties", broader_id: "terms"},
        immutable_on_update: [:property_id],
        prepare: nil
      },
      %{
        name: "term_mappings",
        schema: TermMapping,
        changeset: &TermMapping.changeset/2,
        refs: %{property_id: "properties", term_id: "terms"},
        immutable_on_update: [],
        prepare: fn changeset, _action -> Vocabulary.validate_term_mapping(changeset) end
      },
      %{
        name: "claims",
        schema: Claim,
        changeset: &Claim.changeset/2,
        refs: %{source_id: "sources", species_id: "species", character_id: "characters"},
        immutable_on_update: [],
        prepare: nil
      },
      %{
        name: "claim_values",
        schema: ClaimValue,
        changeset: &ClaimValue.changeset/2,
        refs: %{claim_id: "claims", term_id: "terms", relative_to_id: "species"},
        immutable_on_update: [:claim_id],
        prepare: fn changeset, _action -> Claims.validate_value(changeset) end
      },
      %{
        name: "value_tags",
        schema: ValueTag,
        changeset: &ValueTag.changeset/2,
        refs: %{claim_value_id: "claim_values"},
        immutable_on_update: [],
        prepare: nil
      },
      %{
        name: "materials",
        schema: Material,
        changeset: &Material.changeset/2,
        refs: %{duplicate_of_id: "materials"},
        immutable_on_update: [:external_key, :text],
        prepare: fn changeset, _action -> Materials.validate_duplicate_of(changeset) end
      },
      %{
        name: "material_links",
        schema: Link,
        changeset: &Link.changeset/2,
        refs: %{
          material_id: "materials",
          species_id: "species",
          taxon_id: "taxa",
          character_id: "characters",
          part_id: "parts"
        },
        immutable_on_update: [:material_id],
        prepare: nil
      },
      %{
        name: "sections",
        schema: Section,
        changeset: &Section.changeset/2,
        refs: %{source_id: "sources", species_id: "species", taxon_id: "taxa"},
        immutable_on_update: [
          :external_key,
          :source_id,
          :species_id,
          :taxon_id,
          :kind,
          :provenance
        ],
        prepare: fn changeset, _action -> Sections.validate_source(changeset) end
      },
      # Not a table: each record merges a near-duplicate term into another
      # (`merge`), last, after anything else in the body.
      %{
        name: "term_merges",
        schema: TermMerge,
        changeset: &TermMerge.changeset/2,
        refs: %{from_id: "terms", into_id: "terms"},
        immutable_on_update: [],
        prepare: nil,
        merge: &Vocabulary.merge_term_rows/2
      }
    ]
  end

  @doc "The names of every importable table, in processing order."
  @spec names() :: [String.t()]
  def names, do: Enum.map(all(), & &1.name)

  # Jeff's material is private (docs/facts-expansion/workbench-v1-step1.md,
  # section 6).
  @private ~w(materials material_links)

  @doc """
  The tables whose rows are private: a body that names one needs the
  `materials:read` scope as well as `packages:submit`
  (`OaksWeb.PrivateAPI.ImportController`), and the report never shows
  their stored values (`Oaks.Import`).
  """
  @spec private() :: [String.t()]
  def private, do: @private

  @doc "Whether the table named `name` is private (`private/0`)."
  @spec private?(String.t()) :: boolean()
  def private?(name), do: name in @private

  @doc """
  The fields a record of `table` may set: the schema's fields except `id`,
  the timestamps, which the database's writes set, and a section's
  `lock_version`, which only the workbench's saves move.
  """
  @spec fields(t()) :: [atom()]
  def fields(table),
    do: table.schema.__schema__(:query_fields) -- [:id, :inserted_at, :updated_at, :lock_version]

  # What Oaks.Taxonomy adds on top of the changeset: the rank rule on create
  # and update, and an update that changes the content stamps
  # content_updated_at with today's date.
  defp prepare_taxon(changeset, action) do
    changeset
    |> Taxonomy.validate_parent_rank()
    |> stamp_taxon_content(action)
  end

  defp stamp_taxon_content(changeset, :update) do
    if Ecto.Changeset.changed?(changeset, :content) do
      Ecto.Changeset.put_change(changeset, :content_updated_at, Date.to_iso8601(Date.utc_today()))
    else
      changeset
    end
  end

  defp stamp_taxon_content(changeset, :create), do: changeset
end
