defmodule Oaks.CitationsTest do
  use Oaks.DataCase

  import Oaks.AccountsFixtures
  import Oaks.CitationsFixtures
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.SectionsFixtures

  alias Oaks.Citations
  alias Oaks.Citations.Citation
  alias Oaks.Claims
  alias Oaks.Claims.Claim
  alias Oaks.Materials.Material
  alias Oaks.Repo

  defp scope, do: editor_scope_fixture()

  # Before the passage: an astral character (one codepoint, two UTF-16
  # units) and an e with a combining acute accent (two codepoints, one
  # grapheme), so codepoints, graphemes and UTF-16 units all differ.
  @text "Leaf 🌳 vs. café: lobes 5–7, sinuses deep; lobes 5–7 again."

  describe "the table's rules" do
    setup do
      %{conclusion: conclusion_fixture(), material: material_fixture(text: @text)}
    end

    test "each comes back as a changeset error, from the changeset", ctx do
      %{conclusion: c, material: m} = ctx
      claim = claim_fixture()

      for {attrs, field} <- [
            {%{material_id: m.id}, :claim_id},
            {%{claim_id: c.id, section_id: section_fixture().id, material_id: m.id}, :claim_id},
            {%{claim_id: c.id}, :cited_claim_id},
            {%{claim_id: c.id, material_id: m.id, inat_observation_id: 5}, :cited_claim_id},
            {%{
               claim_id: c.id,
               cited_claim_id: claim.id,
               span_start: 0,
               span_length: 4,
               quote: "Leaf"
             }, :span_start},
            {%{claim_id: c.id, material_id: m.id, span_start: 0, span_length: 4}, :span_start},
            {%{claim_id: c.id, material_id: m.id, span_start: 0, span_length: 5, quote: "Leaf"},
             :quote},
            {%{claim_id: c.id, inat_observation_id: 0}, :inat_observation_id},
            {%{claim_id: c.id, cited_claim_id: c.id}, :cited_claim_id}
          ] do
        changeset = Citation.changeset(%Citation{}, attrs)
        refute changeset.valid?, inspect(attrs)
        assert Map.has_key?(errors_on(changeset), field), inspect(attrs)
      end
    end

    test "each is a CHECK in the table too, and comes back as an error, not a raise", ctx do
      %{conclusion: c, material: m} = ctx
      valid = Citation.changeset(%Citation{}, %{claim_id: c.id, material_id: m.id})
      section = section_fixture()

      for {changes, field} <- [
            {[claim_id: nil], :claim_id},
            {[section_id: section.id], :claim_id},
            {[material_id: nil], :cited_claim_id},
            {[inat_observation_id: 7], :cited_claim_id},
            {[
               material_id: nil,
               cited_claim_id: claim_fixture().id,
               span_start: 0,
               span_length: 4,
               quote: "Leaf"
             ], :span_start},
            {[span_start: 0, span_length: 4], :span_start},
            {[span_start: 0, span_length: 5, quote: "Leaf"], :span_start},
            {[span_start: -1, span_length: 4, quote: "Leaf"], :span_start},
            {[material_id: nil, inat_observation_id: 0], :inat_observation_id},
            {[material_id: nil, cited_claim_id: c.id], :cited_claim_id}
          ] do
        changeset =
          Enum.reduce(changes, valid, fn {f, v}, cs -> Ecto.Changeset.force_change(cs, f, v) end)

        assert {:error, failed} = Repo.insert(changeset), inspect(changes)
        assert Map.has_key?(errors_on(failed), field), inspect(changes)
      end
    end

    test "a duplicate is caught by the unique index, NULL columns included", ctx do
      %{conclusion: c, material: m} = ctx
      citation = citation_fixture(claim_id: c.id, material_id: m.id)

      assert {:error, changeset} =
               %Citation{}
               |> Citation.changeset(%{claim_id: c.id, material_id: m.id})
               |> Repo.insert()

      assert %{claim_id: ["already cites this"]} = errors_on(changeset)

      # Through the context, citing it again returns the one made.
      assert {:ok, %Citation{id: id}} =
               Citations.create_citation(scope(), %{claim_id: c.id, material_id: m.id})

      assert id == citation.id

      # Two passages of one material, and the whole, may all be cited.
      assert {:ok, _} =
               Citations.create_citation(scope(), %{
                 claim_id: c.id,
                 material_id: m.id,
                 quote: "lobes"
               })

      assert {:ok, _} =
               Citations.create_citation(scope(), %{
                 claim_id: c.id,
                 material_id: m.id,
                 quote: "lobes",
                 hint: 40
               })
    end
  end

  describe "passages" do
    setup do
      %{conclusion: conclusion_fixture(), material: material_fixture(text: @text)}
    end

    test "are stored in codepoints, which SQLite slices back to the quote", ctx do
      quote = "sinuses deep"

      assert {:ok, %Citation{span_start: start, span_length: 12, quote: ^quote} = citation} =
               Citations.create_citation(scope(), %{
                 claim_id: ctx.conclusion.id,
                 material_id: ctx.material.id,
                 quote: quote,
                 hint: 0
               })

      # The codepoints before it: graphemes would count one fewer (the
      # accented e), UTF-16 units one more (the tree).
      [before, _] = String.split(@text, quote, parts: 2)
      assert start == length(String.codepoints(before))
      assert start == String.length(before) + 1

      %{rows: [[sliced]]} =
        Repo.query!(
          "SELECT substr(m.text, c.span_start + 1, c.span_length) FROM citations c " <>
            "JOIN materials m ON m.id = c.material_id WHERE c.id = ?",
          [citation.id]
        )

      assert sliced == quote

      assert @text |> String.codepoints() |> Enum.slice(start, 12) |> Enum.join() == quote
    end

    test "the occurrence nearest the hint is stored, so a UTF-16 offset still finds it", ctx do
      quote = "lobes 5–7"
      [first, second] = :binary.matches(@text, quote) |> Enum.map(&codepoint_start/1)
      # The browser counts UTF-16 units: the tree adds one before both.
      assert {:ok, {^second, 9}} = Citations.locate(@text, quote, second + 1)
      assert {:ok, {^first, 9}} = Citations.locate(@text, quote, first + 1)
      assert {:ok, {^first, 9}} = Citations.locate(@text, quote, 0)

      assert {:ok, %Citation{span_start: ^second}} =
               Citations.create_citation(scope(), %{
                 claim_id: ctx.conclusion.id,
                 material_id: ctx.material.id,
                 quote: quote,
                 hint: second + 1
               })
    end

    test "a quote not in the text, or empty, is refused", ctx do
      assert {:error, :not_found} = Citations.locate(@text, "nowhere", 0)
      assert {:error, :not_found} = Citations.locate(@text, "", 0)

      assert {:error, changeset} =
               Citations.create_citation(scope(), %{
                 claim_id: ctx.conclusion.id,
                 material_id: ctx.material.id,
                 quote: "nowhere",
                 hint: 0
               })

      assert %{quote: ["isn't in the material's text"]} = errors_on(changeset)
    end

    test "a material's text can't change in the table either", ctx do
      assert_raise Exqlite.Error, ~r/can't be changed/, fn ->
        Repo.update_all(from(m in Material, where: m.id == ^ctx.material.id), set: [text: "new"])
      end

      # Other columns still change.
      assert {1, _} =
               Repo.update_all(from(m in Material, where: m.id == ^ctx.material.id),
                 set: [location: "here"]
               )
    end
  end

  describe "citing from Oak Compendium only" do
    test "a conclusion or section cites a claim of any source, a material or an observation" do
      conclusion = conclusion_fixture()
      section = section_fixture()
      source_claim = claim_fixture()
      other_conclusion = conclusion_fixture()

      for {citer, cited} <- [
            {%{claim_id: conclusion.id}, %{cited_claim_id: source_claim.id}},
            {%{claim_id: conclusion.id}, %{cited_claim_id: other_conclusion.id}},
            {%{claim_id: conclusion.id}, %{inat_observation_id: 123_456}},
            {%{section_id: section.id}, %{material_id: material_fixture().id}},
            {%{section_id: section.id}, %{cited_claim_id: source_claim.id}}
          ] do
        assert {:ok, %Citation{}} = Citations.create_citation(scope(), Map.merge(citer, cited))
      end

      assert Citations.cited?({:claim, source_claim.id})

      listed = Citations.list_for(%{claims: [conclusion.id], sections: [section.id]})
      assert length(listed[{:claim, conclusion.id}]) == 3
      assert length(listed[{:section, section.id}]) == 2
    end

    test "a source's claim never cites anything" do
      source_claim = claim_fixture()
      count = Citations.count()

      assert {:error, :not_oak_compendium} =
               Citations.create_citation(scope(), %{
                 claim_id: source_claim.id,
                 material_id: material_fixture().id
               })

      assert Citations.count() == count
    end

    test "what it names must exist, checked before the table's unnamed foreign key error" do
      conclusion = conclusion_fixture()

      assert {:error, :not_found} =
               Citations.create_citation(scope(), %{claim_id: conclusion.id, cited_claim_id: -1})

      assert {:error, :not_found} =
               Citations.create_citation(scope(), %{
                 claim_id: -1,
                 material_id: material_fixture().id
               })

      assert {:error, :not_found} =
               Citations.create_citation(scope(), %{claim_id: conclusion.id, material_id: -1})
    end
  end

  describe "removing" do
    test "a citation, touching its citer" do
      conclusion = conclusion_fixture()
      citation = citation_fixture(claim_id: conclusion.id)
      past = ~U[2020-01-01 00:00:00Z]
      Repo.update_all(from(c in Claim, where: c.id == ^conclusion.id), set: [updated_at: past])

      assert {:ok, _} = Citations.delete_citation(scope(), citation.id)
      assert Citations.list_for(%{claims: [conclusion.id], sections: []}) == %{}
      assert DateTime.after?(Claims.get_claim(conclusion.id).updated_at, past)
      assert {:error, :not_found} = Citations.delete_citation(scope(), citation.id)
    end

    test "every citation to a claim, and nothing else" do
      cited = claim_fixture()
      [a, b] = [conclusion_fixture(), section_fixture()]
      citation_fixture(claim_id: a.id, cited_claim_id: cited.id)
      citation_fixture(section_id: b.id, cited_claim_id: cited.id)
      other = citation_fixture(claim_id: a.id)

      assert [_, _] = Citations.citing({:claim, cited.id})
      assert {:ok, 2} = Citations.delete_citations_of(scope(), {:claim, cited.id})
      refute Citations.cited?({:claim, cited.id})
      assert Citations.cited?({:material, other.material_id})
    end
  end

  describe "references/1, the public read" do
    test "gives cited claims and observations once each, and never material" do
      [a, b] = [conclusion_fixture(), conclusion_fixture()]
      section = section_fixture()
      [one, two] = [claim_fixture(), claim_fixture()]
      material = material_fixture(text: @text)

      citation_fixture(claim_id: a.id, cited_claim_id: one.id)
      citation_fixture(section_id: section.id, cited_claim_id: one.id)
      citation_fixture(claim_id: b.id, cited_claim_id: two.id)
      citation_fixture(claim_id: a.id, inat_observation_id: 123_456)
      citation_fixture(section_id: section.id, inat_observation_id: 123_456)
      citation_fixture(claim_id: a.id, material_id: material.id)
      citation_fixture(section_id: section.id, material_id: material.id, quote: "lobes", hint: 0)

      result = Citations.references(%{claims: [a.id], sections: [section.id]})

      assert result == %{claims: [one.id], observations: [123_456]}
      refute inspect(result) =~ "lobes"

      assert Citations.references(%{claims: [b.id], sections: []}) ==
               %{claims: [two.id], observations: []}

      assert Citations.references(%{claims: [], sections: []}) == %{claims: [], observations: []}
    end
  end

  defp codepoint_start({byte, _length}),
    do: @text |> binary_part(0, byte) |> String.codepoints() |> length()
end
