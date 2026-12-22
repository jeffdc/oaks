defmodule Oaks.EditorScopeTest do
  @moduledoc """
  Every context write editors make takes the scope first and
  refuses without an editor's (`Oaks.Accounts.Scope.editor?/1`), changing
  nothing: W1's context half. The LiveView gate's half is
  `OaksWeb.Workbench.WritesTest`.
  """
  use Oaks.DataCase

  import Oaks.ArticlesFixtures
  import Oaks.CitationsFixtures
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.ObservationsFixtures
  import Oaks.SectionsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Accounts.Scope
  alias Oaks.Articles
  alias Oaks.Articles.Article
  alias Oaks.Citations
  alias Oaks.Citations.Citation
  alias Oaks.Claims
  alias Oaks.Claims.{Claim, ClaimValue, ValueTag}
  alias Oaks.Materials
  alias Oaks.Observations
  alias Oaks.Observations.{Lookalike, Observation, Tag, Trait}
  alias Oaks.Repo
  alias Oaks.Sections
  alias Oaks.Sections.Section
  alias Oaks.Sources
  alias Oaks.Sources.SpeciesSource
  alias Oaks.Species
  alias Oaks.Species.Name
  alias Oaks.Species.Species, as: SpeciesSchema
  alias Oaks.Taxonomy
  alias Oaks.Taxonomy.Taxon
  alias Oaks.Vocabulary
  alias Oaks.Vocabulary.{Character, Part, Property, Term}
  alias Oaks.Workbench.Editing

  setup do
    oak_compendium_fixture()
    species = species_fixture()
    character = character_fixture()
    term = term_fixture(property_id: character.property_id)
    source_claim = claim_fixture(species_id: species.id, character_id: character.id)
    value = claim_value_fixture(claim_id: source_claim.id, kind: "term", term_id: term.id)
    {:ok, tag} = Claims.add_tag(Oaks.AccountsFixtures.editor_scope_fixture(), value.id, "shade")
    conclusion = conclusion_fixture(species_id: species.id, character_id: character.id)
    section = section_fixture(species_id: species.id)
    material = material_fixture()
    citation = citation_fixture(claim_id: conclusion.id, material_id: material.id)
    source = source_fixture()
    species_source = species_source_fixture(species, source, leaves: "Leaves.")
    taxon = taxon_fixture(content: "Leaves lobed. Acorns biennial.")
    observation = observation_fixture()
    shown = part_fixture()
    observation_trait = observation_trait_fixture({:part, shown.id}, observation)
    lookalike = observation_lookalike_fixture({:taxon, taxon.id}, observation)
    observation_tag = observation_tag_fixture(observation, "exemplar", {:part, shown.id})

    %{
      article: article_fixture(),
      species: species,
      character: character,
      term: term,
      source_claim: source_claim,
      value: value,
      tag: tag,
      conclusion: conclusion,
      section: section,
      material: material,
      citation: citation,
      source: source,
      species_source: species_source,
      taxon: taxon,
      observation: observation,
      observation_trait: observation_trait,
      lookalike: lookalike,
      observation_tag: observation_tag,
      kept_term: term_fixture(property_id: character.property_id),
      part: part_fixture(),
      unused_character: character_fixture(),
      unused_property: property_fixture(),
      unused_source: source_fixture()
    }
  end

  test "every write refuses a nil scope, or one without a user, and changes nothing", ctx do
    writes = [
      &Claims.ensure_conclusion(&1, ctx.species.id, character_fixture().id),
      &Claims.create_claim(&1, %{
        source_id: source_fixture().id,
        species_id: ctx.species.id,
        kind: "trait",
        character_id: ctx.character.id,
        value_as_written: "x"
      }),
      &Claims.update_claim(&1, ctx.source_claim.id, %{page: "12"}),
      &Claims.delete_claim(&1, ctx.source_claim.id),
      &Claims.add_value(&1, ctx.source_claim.id, %{kind: "term", term_id: ctx.term.id}),
      &Claims.update_value(&1, ctx.value.id, %{term_id: ctx.term.id}),
      &Claims.remove_value(&1, ctx.value.id),
      &Claims.replace_values(&1, ctx.source_claim.id, []),
      &Claims.add_tag(&1, ctx.value.id, "sun"),
      &Claims.remove_tag(&1, ctx.tag.id),
      &Claims.check_claim(&1, ctx.source_claim.id),
      &Claims.uncheck_claim(&1, ctx.source_claim.id),
      &Claims.check_source_claims(&1, ctx.species.id, ctx.source_claim.source_id),
      &Vocabulary.add_term(&1, ctx.character.property_id, "new term"),
      &Vocabulary.merge_terms(&1, ctx.term.id, ctx.kept_term.id),
      &Vocabulary.rename_part(&1, ctx.part, "renamed"),
      &Vocabulary.delete_part(&1, ctx.part),
      &Vocabulary.add_character(&1, ctx.part, %{
        property_id: ctx.character.property_id,
        label: "x"
      }),
      &Vocabulary.rename_character(&1, ctx.character, "renamed"),
      &Vocabulary.delete_character(&1, ctx.unused_character),
      &Vocabulary.delete_term(&1, ctx.kept_term),
      &Vocabulary.delete_property(&1, ctx.unused_property),
      &Sections.create_section(&1, {:species, ctx.species.id}, %{kind: "bark"}),
      &Sections.update_text(&1, ctx.section.id, "changed", 1),
      &Sections.append_text(&1, ctx.section.id, "more"),
      &Sections.set_agent_text(&1, ctx.section.id, true),
      &Sections.delete_section(&1, ctx.section.id),
      &Citations.create_citation(&1, %{claim_id: ctx.conclusion.id, inat_observation_id: 9}),
      &Citations.delete_citation(&1, ctx.citation.id),
      &Citations.delete_citations_of(&1, {:claim, ctx.source_claim.id}),
      &Editing.cite(&1, {:claim, ctx.conclusion.id}, {:observation, 9}),
      &Editing.use_claim(&1, ctx.species.id, ctx.character.id, ctx.source_claim.id),
      &Editing.delete_claim(&1, ctx.source_claim.id),
      &Editing.section_from_material(&1, {:species, ctx.species.id}, ctx.material.id, "bark"),
      &Materials.set_aside(&1, [ctx.material.id], true),
      &Materials.delete_material(&1, ctx.material.id),
      &Editing.save_section_text(&1, ctx.section.id, "Shape lobed.", 1, [
        %{claim_id: ctx.conclusion.id, text: "Shape lobed.", draft: true}
      ]),
      &Species.create_species(&1, %{scientific_name: "new#{System.unique_integer([:positive])}"}),
      &Species.update_species(&1, ctx.species, %{author: "changed"}),
      &Species.delete_species(&1, ctx.species),
      &Species.replace_synonyms(&1, ctx.species, ["a synonym"]),
      &Species.replace_source_common_names(&1, ctx.species.id, ctx.source.id, ["an oak"]),
      &Sources.create_species_source(&1, %{
        species_id: ctx.species.id,
        source_id: source_fixture().id
      }),
      &Sources.update_species_source(&1, ctx.species_source, %{leaves: "changed"}),
      &Sources.delete_species_source(&1, ctx.species_source),
      &Sources.prefer_oak_compendium(&1, ctx.species),
      &Sources.create_source(&1, %{name: "new source", kind: "book", source_type: "Book"}),
      &Sources.update_source(&1, ctx.source, %{name: "renamed", author: "changed"}),
      &Sources.delete_source(&1, ctx.unused_source),
      &Taxonomy.create_taxon(&1, %{
        name: unique_taxon_name(),
        level: "subgenus",
        parent_id: genus_id()
      }),
      &Taxonomy.update_taxon(&1, ctx.taxon, %{author: "changed", content: "changed"}),
      &Taxonomy.delete_taxon(&1, ctx.taxon),
      &Editing.section_from_content(&1, ctx.taxon.id, "Leaves lobed.", content: "changed"),
      &Observations.place(&1, ctx.observation.id, {:species, ctx.species.id}),
      &Observations.set_aside(&1, ctx.observation.id, true),
      &Observations.add_trait(&1, ctx.observation.id, {:character, ctx.character.id}),
      &Observations.remove_trait(&1, ctx.observation_trait.id),
      &Observations.add_lookalike(&1, ctx.observation.id, {:species, ctx.species.id}),
      &Observations.remove_lookalike(&1, ctx.lookalike.id),
      &Observations.add_tag(&1, ctx.observation.id, "another"),
      &Observations.remove_tag(&1, ctx.observation_tag.id),
      &Observations.add_from_inat(&1, 900_004, {:species, ctx.species.id}),
      &Articles.create_article(&1, %{title: "new article", author: "Jeff"}),
      &Articles.update_article(&1, ctx.article, %{title: "renamed"}),
      &Articles.delete_article(&1, ctx.article)
    ]

    before = counts()

    for scope <- [nil, %Scope{user: nil}], write <- writes do
      assert {:error, :unauthorized} = write.(scope), inspect(write)
    end

    assert counts() == before
    assert %{text: text, agent_text: false} = Sections.get_section(ctx.section.id)
    assert text == ctx.section.text
    assert Repo.get!(ClaimValue, ctx.value.id).term_id == ctx.term.id
    assert Claims.get_claim(ctx.source_claim.id).checked_at == ctx.source_claim.checked_at

    assert %{leaves: "Leaves.", is_preferred: false} =
             Oaks.Repo.get!(SpeciesSource, ctx.species_source.id)

    assert Species.get_species(ctx.species.id).author == ctx.species.author
    refute Materials.get_material(ctx.material.id).set_aside
    assert Repo.get!(Part, ctx.part.id).name == ctx.part.name
    assert Repo.get!(Character, ctx.character.id).label == ctx.character.label
    assert Repo.get(Character, ctx.unused_character.id)
    assert Repo.get(Property, ctx.unused_property.id)
    assert Sources.get_source(ctx.source.id) == ctx.source
    assert Sources.get_source(ctx.unused_source.id)
    refute Enum.any?(Sources.list_sources(), &(&1.name == "new source"))

    assert %{author: nil, content: "Leaves lobed. Acorns biennial."} =
             Taxonomy.get_taxon_by_id(ctx.taxon.id)

    assert %{species_id: nil, set_aside: false} = Observations.get_observation(ctx.observation.id)
    assert Repo.get!(Article, ctx.article.id).title == ctx.article.title
  end

  defp counts do
    for schema <- [
          Article,
          Claim,
          ClaimValue,
          ValueTag,
          Term,
          Citation,
          Section,
          SpeciesSchema,
          SpeciesSource,
          Name,
          Taxon,
          Observation,
          Trait,
          Lookalike,
          Tag
        ],
        into: %{},
        do: {schema, Repo.aggregate(schema, :count)}
  end
end
