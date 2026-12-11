defmodule Oaks.Workbench.TraitsTest do
  use Oaks.DataCase

  import Oaks.CitationsFixtures
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Workbench
  alias Oaks.Workbench.Traits

  setup do
    oak_compendium_fixture()
    leaf = part_fixture(key: "leaf", name: "leaf")
    character = character_fixture(key: "leaf.lobes", label: "lobes", part_id: leaf.id)
    species = species_fixture()
    %{character: character, species: species}
  end

  defp row(ws, key), do: Enum.find(ws.outline, &(&1.key == key))

  test "the view over time: Field Research claims by stated date, his material by date, oldest first, undated last",
       ctx do
    research = source_fixture(name: "Field Research", kind: "jeff_research")
    book = source_fixture(name: "A book", kind: "book")

    for {date, precision} <- [{nil, nil}, {~D[2024-01-01], :year}] do
      claim_fixture(
        source_id: research.id,
        species_id: ctx.species.id,
        character_id: character_fixture().id,
        stated_date: date,
        stated_precision: precision
      )
    end

    on_lobes =
      claim_fixture(
        source_id: research.id,
        species_id: ctx.species.id,
        character_id: ctx.character.id,
        stated_date: ~D[2021-01-01],
        stated_precision: :year
      )

    claim_fixture(source_id: book.id, species_id: ctx.species.id, character_id: ctx.character.id)

    [late, undated, early] =
      for date <- [~D[2025-06-01], nil, ~D[2019-03-02]] do
        m = material_fixture(written_on: date)

        material_link_fixture(
          material_id: m.id,
          species_id: ctx.species.id,
          character_id: ctx.character.id
        )

        m
      end

    ws = Workbench.species_workspace(ctx.species.scientific_name)
    over = Traits.view_over_time(ws, row(ws, "leaf.lobes"))

    assert [on_lobes.id] == Enum.map(over.claims, & &1.claim.id)
    assert [early.id, late.id, undated.id] == Enum.map(over.material, & &1.material.id)
  end

  test "the editor's chips, alphabetical by label, name what each citation cites; the delete warning counts and names",
       ctx do
    conclusion = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.character.id)
    book = claim_fixture(species_id: ctx.species.id, character_id: character_fixture().id)
    material = material_fixture(text: "Lobes 5 to 7.", external_key: "c99")
    material_link_fixture(material_id: material.id, species_id: ctx.species.id)
    citation_fixture(claim_id: conclusion.id, cited_claim_id: book.id)
    citation_fixture(claim_id: conclusion.id, material_id: material.id, quote: "Lobes", hint: 0)
    citation_fixture(claim_id: conclusion.id, inat_observation_id: 77)

    ws = Workbench.species_workspace(ctx.species.scientific_name)
    editor = Traits.editor(ws, row(ws, "leaf.lobes"))

    assert editor.target == "claim:#{conclusion.id}"

    # The claim's chip is labelled by its source, "Source …".
    assert [
             %{kind: :material, label: "c99", text: "Lobes"},
             %{kind: :observation, url: "https://www.inaturalist.org/observations/77"},
             %{kind: :claim, text: "value" <> _}
           ] = editor.citations

    assert %{values: 0, citations: 3, cited_by: []} = Traits.delete_warning(ws, conclusion.id)
    assert %{cited_by: ["the conclusion on lobes"]} = Traits.delete_warning(ws, book.id)
  end

  test "cite_lookup finds sources' claims, material and an observation by URL", ctx do
    claim_fixture(
      species_id: ctx.species.id,
      character_id: ctx.character.id,
      value_as_written: "lobes 5–7"
    )

    material = material_fixture(text: "Deep sinuses, lobes 7.")
    material_link_fixture(material_id: material.id, species_id: ctx.species.id)
    ws = Workbench.species_workspace(ctx.species.scientific_name)

    assert %{observation: nil, claims: [_], material: [_]} = Workbench.cite_lookup(ws, "Lobes")

    assert %{observation: 31, claims: [], material: []} =
             Workbench.cite_lookup(ws, "https://www.inaturalist.org/observations/31")
  end

  test "cite_lookup lists claims by trait in the navigator's order, then by source", ctx do
    apex = character_fixture(key: "leaf.apex", label: "apex", part_id: ctx.character.part_id)
    zed = source_fixture(name: "Zed flora")
    abe = source_fixture(name: "Abe flora")

    # Made in the opposite order to the one they list in.
    for {character, source} <- [{ctx.character, zed}, {ctx.character, abe}, {apex, zed}] do
      claim_fixture(
        species_id: ctx.species.id,
        character_id: character.id,
        source_id: source.id,
        value_as_written: "pointed"
      )
    end

    ws = Workbench.species_workspace(ctx.species.scientific_name)

    assert [{"leaf.apex", "Zed flora"}, {"leaf.lobes", "Abe flora"}, {"leaf.lobes", "Zed flora"}] ==
             Enum.map(
               Workbench.cite_lookup(ws, "pointed").claims,
               &{elem(&1.place, 1), &1.source.name}
             )
  end
end
