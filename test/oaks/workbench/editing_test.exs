defmodule Oaks.Workbench.EditingTest do
  use Oaks.DataCase

  import Oaks.AccountsFixtures
  import Oaks.CitationsFixtures
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SectionsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Citations
  alias Oaks.Citations.Citation
  alias Oaks.Claims
  alias Oaks.Claims.Claim
  alias Oaks.Sections
  alias Oaks.Workbench.Editing

  defp scope, do: editor_scope_fixture()

  setup do
    oak_compendium_fixture()
    :ok
  end

  describe "cite/3" do
    test "into a character makes its conclusion, then cites" do
      species = species_fixture()
      character = character_fixture()
      material = material_fixture(text: "Lobes 5 to 7.")

      assert {:ok, %Citation{claim_id: claim_id, span_start: 0, span_length: 5}} =
               Editing.cite(
                 scope(),
                 {:character, species.id, character.id},
                 {:passage, material.id, "Lobes", 0}
               )

      assert %Claim{id: ^claim_id} = Claims.get_conclusion(species.id, character.id)

      assert {:ok, %Citation{claim_id: ^claim_id, inat_observation_id: 42}} =
               Editing.cite(scope(), {:claim, claim_id}, {:observation, 42})

      section = section_fixture()

      assert {:ok, %Citation{section_id: id, cited_claim_id: ^claim_id}} =
               Editing.cite(scope(), {:section, section.id}, {:claim, claim_id})

      assert id == section.id
    end

    test "a failed citation leaves no new conclusion behind" do
      species = species_fixture()
      character = character_fixture()

      assert {:error, _} =
               Editing.cite(scope(), {:character, species.id, character.id}, {:material, -1})

      assert Claims.get_conclusion(species.id, character.id) == nil
    end
  end

  describe "save_section_text/5" do
    setup do
      species = species_fixture()
      section = section_fixture(species_id: species.id, text: "Leaves.")
      shape = conclusion_fixture(species_id: species.id, character_id: character_fixture().id)
      lobes = conclusion_fixture(species_id: species.id, character_id: character_fixture().id)
      %{section: section, shape: shape, lobes: lobes}
    end

    defp cited_claims(section) do
      %{claims: [], sections: [section.id]}
      |> Citations.list_for()
      |> Map.get({:section, section.id}, [])
      |> Enum.map(& &1.cited_claim_id)
      |> Enum.sort()
    end

    test "cites what the saved text holds, once, and returns it", ctx do
      inserted = [
        %{claim_id: ctx.shape.id, text: "shape obovate", draft: false},
        %{claim_id: ctx.lobes.id, text: "lobes 5", draft: false}
      ]

      assert {:ok, {saved, [held]}} =
               Editing.save_section_text(
                 scope(),
                 ctx.section.id,
                 "Leaves.\r\nshape obovate",
                 ctx.section.lock_version,
                 inserted
               )

      assert held.claim_id == ctx.shape.id
      assert %{text: "Leaves.\nshape obovate", agent_text: false} = saved
      assert cited_claims(ctx.section) == [ctx.shape.id]

      # Saved again, the claim already cited isn't cited twice.
      assert {:ok, {saved, [_]}} =
               Editing.save_section_text(
                 scope(),
                 ctx.section.id,
                 "shape obovate.",
                 saved.lock_version,
                 inserted
               )

      assert cited_claims(ctx.section) == [ctx.shape.id]
      assert saved.text == "shape obovate."
    end

    test "a draft's lines held flag the section agent text; none held, nothing", ctx do
      drafted = [
        %{claim_id: ctx.shape.id, text: "Shape obovate.", draft: true},
        %{claim_id: ctx.lobes.id, text: "Lobes 5.", draft: true}
      ]

      assert {:ok, {saved, []}} =
               Editing.save_section_text(scope(), ctx.section.id, "Rewritten.", 1, drafted)

      assert cited_claims(ctx.section) == []
      refute saved.agent_text

      assert {:ok, {saved, [_]}} =
               Editing.save_section_text(
                 scope(),
                 ctx.section.id,
                 "Lobes 5.",
                 saved.lock_version,
                 drafted
               )

      assert saved.agent_text
      assert cited_claims(ctx.section) == [ctx.lobes.id]
    end

    test "a stale save, or one refused, cites nothing", ctx do
      inserted = [%{claim_id: ctx.shape.id, text: "shape obovate", draft: true}]

      {:ok, _saved} = Sections.update_text(scope(), ctx.section.id, "From another tab.", 1)

      assert {:error, :stale} =
               Editing.save_section_text(scope(), ctx.section.id, "shape obovate", 1, inserted)

      assert {:error, :unauthorized} =
               Editing.save_section_text(nil, ctx.section.id, "shape obovate", 2, inserted)

      assert {:error, %Ecto.Changeset{}} =
               Editing.save_section_text(
                 scope(),
                 ctx.section.id,
                 "shape obovate " <> String.duplicate("x", 20_000),
                 2,
                 inserted
               )

      assert cited_claims(ctx.section) == []

      assert %{text: "From another tab.", agent_text: false} =
               Sections.get_section(ctx.section.id)
    end
  end

  describe "use_claim/4" do
    setup do
      character = character_fixture()
      species = species_fixture()
      term = fn -> term_fixture(property_id: character.property_id) end
      %{character: character, species: species, term: term}
    end

    test "copies a source claim's terms and their tags, adding only new ones, and cites it",
         ctx do
      [a, b] = [ctx.term.(), ctx.term.()]
      source = claim_fixture(species_id: ctx.species.id, character_id: ctx.character.id)

      Claims.replace_values(scope(), source.id, [
        %{kind: "term", term_id: a.id, tags: ["young leaves"]},
        %{kind: "term", term_id: b.id}
      ])

      conclusion = conclusion_fixture(species_id: ctx.species.id, character_id: ctx.character.id)
      claim_value_fixture(claim_id: conclusion.id, kind: "term", term_id: a.id)

      assert {:ok, %Claim{values: [%{term_id: first, tags: []}, %{term_id: second}]} = used} =
               Editing.use_claim(scope(), ctx.species.id, ctx.character.id, source.id)

      assert {first, second} == {a.id, b.id}
      assert Citations.cited?({:claim, source.id})
      assert used.id == conclusion.id

      # Using it again changes nothing and cites it once.
      assert {:ok, %Claim{values: [_, _]}} =
               Editing.use_claim(scope(), ctx.species.id, ctx.character.id, source.id)

      assert [_] = Citations.citing({:claim, source.id})
    end

    test "a measure replaces the conclusion's values", ctx do
      character = character_fixture(property_id: property_fixture(kind: "measure", unit: "cm").id)
      source = claim_fixture(species_id: ctx.species.id, character_id: character.id)
      claim_value_fixture(claim_id: source.id, kind: "measure", min: 3, max: 4, unit: "cm")
      conclusion = conclusion_fixture(species_id: ctx.species.id, character_id: character.id)
      claim_value_fixture(claim_id: conclusion.id, kind: "measure", min: 1, unit: "cm")

      assert {:ok, %Claim{values: [%{min: 3.0, max: 4.0}]}} =
               Editing.use_claim(scope(), ctx.species.id, character.id, source.id)
    end

    test "a relative value is copied only on a hybrid naming its parents", ctx do
      [p1, p2] = [species_fixture(), species_fixture()]
      hybrid = hybrid_fixture(parent1_id: p1.id, parent2_id: p2.id)
      source = claim_fixture(species_id: hybrid.id, character_id: ctx.character.id)

      claim_value_fixture(
        %{claim_id: source.id, kind: "relative", relation: "like_parent", relative_to_id: p1.id},
        Editing.value_opts(hybrid.id)
      )

      assert {:ok, %Claim{values: [%{relation: "like_parent"}]}} =
               Editing.use_claim(scope(), hybrid.id, ctx.character.id, source.id)

      assert Editing.value_opts(p1.id) == [parents: []]
    end

    test "a claim with no values can only be cited; another species' claim isn't used", ctx do
      source = claim_fixture(species_id: ctx.species.id, character_id: ctx.character.id)

      assert {:error, :no_values} =
               Editing.use_claim(scope(), ctx.species.id, ctx.character.id, source.id)

      assert {:error, :not_found} =
               Editing.use_claim(scope(), species_fixture().id, ctx.character.id, source.id)

      assert Claims.get_conclusion(ctx.species.id, ctx.character.id) == nil
    end
  end

  describe "delete_claim/2" do
    test "removes the citations to a cited claim, then the claim, and nothing else" do
      cited = conclusion_fixture()
      citer = conclusion_fixture()
      section = section_fixture()
      citation_fixture(claim_id: citer.id, cited_claim_id: cited.id)
      citation_fixture(section_id: section.id, cited_claim_id: cited.id)
      own = citation_fixture(claim_id: cited.id)
      kept = citation_fixture(claim_id: citer.id)
      count = Citations.count()

      assert {:ok, _} = Editing.delete_claim(scope(), cited.id)
      assert Claims.get_claim(cited.id) == nil
      # Two cited it, and it cited one; the conclusion citing it stays.
      assert Citations.count() == count - 3
      refute Citations.cited?({:material, own.material_id})
      assert Citations.cited?({:material, kept.material_id})
      assert Claims.get_claim(citer.id)
      assert Sections.get_section(section.id)
    end

    test "deletes a source's claim too" do
      claim = claim_fixture()
      citation_fixture(cited_claim_id: claim.id)
      assert {:ok, _} = Editing.delete_claim(scope(), claim.id)
      refute Citations.cited?({:claim, claim.id})
    end
  end

  describe "section_from_material/4" do
    test "makes the kind's section with the material's text, citing it whole" do
      species = species_fixture()
      material = material_fixture(text: "A manuscript paragraph.\r\nTwo lines.")

      assert {:ok, section} =
               Editing.section_from_material(scope(), {:species, species.id}, material.id, "bark")

      assert %{
               kind: "bark",
               text: "A manuscript paragraph.\nTwo lines.",
               provenance: "from_material"
             } = section

      key = {:section, section.id}

      assert %{^key => [%Citation{material_id: id, span_start: nil}]} =
               Citations.list_for(%{claims: [], sections: [section.id]})

      assert id == material.id
    end

    test "adds to the end of the kind's section when there is one, citing each item once" do
      species = species_fixture()
      section = section_fixture(species_id: species.id, kind: "leaves", text: "Lobed.\n")
      material = material_fixture(text: "Sinuses deep.")

      for _ <- 1..2 do
        assert {:ok, _} =
                 Editing.section_from_material(
                   scope(),
                   {:species, species.id},
                   material.id,
                   "leaves"
                 )
      end

      assert [%{id: id, provenance: "typed", text: text, lock_version: 3}] =
               Sections.list_for({:species, species.id})

      assert id == section.id
      assert text == "Lobed.\n\nSinuses deep.\n\nSinuses deep."

      assert %{{:section, ^id} => [%Citation{material_id: material_id}]} =
               Citations.list_for(%{claims: [], sections: [id]})

      assert material_id == material.id
    end

    test "refuses a kind the subject can't have, keeping nothing" do
      species = species_fixture()
      material = material_fixture()
      count = Citations.count()

      assert {:error, changeset} =
               Editing.section_from_material(
                 scope(),
                 {:species, species.id},
                 material.id,
                 "overview"
               )

      assert %{kind: [_]} = errors_on(changeset)
      assert Sections.list_for({:species, species.id}) == []
      assert Citations.count() == count
    end
  end
end
