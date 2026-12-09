defmodule Oaks.Sources.SourceTest do
  use Oaks.DataCase

  import Oaks.AccountsFixtures, only: [editor_scope_fixture: 0]
  import Oaks.SourcesFixtures

  alias Oaks.Repo
  alias Oaks.Sources
  alias Oaks.Sources.Source

  doctest Oaks.Sources.Source

  defp scope, do: editor_scope_fixture()

  defp attrs(extra) do
    Map.merge(
      %{name: "Source #{System.unique_integer([:positive])}", source_type: "Book", kind: "book"},
      Map.new(extra)
    )
  end

  describe "kind" do
    test "is required and must be in the list" do
      assert {:error, changeset} = Sources.create_source(scope(), attrs(kind: nil))
      assert %{kind: ["can't be blank"]} = errors_on(changeset)

      assert {:error, changeset} = Sources.create_source(scope(), attrs(kind: "novel"))
      assert %{kind: ["is invalid"]} = errors_on(changeset)

      for kind <- Source.kinds() -- ["oak_compendium", "jeff_research"] do
        assert {:ok, %Source{kind: ^kind}} = Sources.create_source(scope(), attrs(kind: kind))
      end
    end

    test "at most one source is Jeff's research, and one Oak Compendium" do
      assert {:ok, _} = Sources.create_source(scope(), attrs(kind: "jeff_research"))
      assert {:error, changeset} = Sources.create_source(scope(), attrs(kind: "jeff_research"))
      assert %{kind: ["there is already a source of this kind"]} = errors_on(changeset)

      # Whether or not one exists already, two can't both be made.
      results = for _ <- 1..2, do: Sources.create_source(scope(), attrs(kind: "oak_compendium"))
      assert Enum.count(results, &match?({:ok, _}, &1)) <= 1

      assert {:ok, _} = Sources.create_source(scope(), attrs(kind: "book"))
      assert {:ok, _} = Sources.create_source(scope(), attrs(kind: "book"))
    end

    test "the table's CHECK comes back as a changeset error" do
      changeset =
        %Source{} |> Source.changeset(attrs([])) |> Ecto.Changeset.force_change(:kind, "novel")

      assert {:error, changeset} = Repo.insert(changeset)
      assert %{kind: ["is invalid"]} = errors_on(changeset)
    end
  end

  describe "authored" do
    test "a partial date sets the date and its precision" do
      for {text, date, precision} <- [
            {"1897", ~D[1897-01-01], :year},
            {"1897-05", ~D[1897-05-01], :month},
            {"1897-05-14", ~D[1897-05-14], :day}
          ] do
        {:ok, source} = Sources.create_source(scope(), attrs(authored: " #{text} "))

        assert {source.authored_date, source.authored_precision} == {date, precision}
        assert Source.with_authored(Repo.reload!(source)).authored == text
      end
    end

    test "an unparseable one is an error" do
      assert {:error, changeset} = Sources.create_source(scope(), attrs(authored: "May 1897"))
      assert %{authored: ["must be YYYY, YYYY-MM or YYYY-MM-DD"]} = errors_on(changeset)
    end

    test "clearing it clears both columns; leaving it alone keeps them" do
      source = source_fixture(authored: "1897-05") |> Source.with_authored()

      {:ok, kept} =
        Sources.update_source(scope(), source, %{
          name: "Renamed #{source.id}",
          authored: "1897-05"
        })

      assert {kept.authored_date, kept.authored_precision} == {~D[1897-05-01], :month}

      {:ok, cleared} = Sources.update_source(scope(), Source.with_authored(kept), %{authored: ""})
      assert {cleared.authored_date, cleared.authored_precision} == {nil, nil}
    end

    test "the columns, as an import sends them, are set together on a period's first day" do
      assert {:ok, source} =
               Sources.create_source(
                 scope(),
                 attrs(authored_date: "1897-05-01", authored_precision: "month")
               )

      assert source.authored_precision == :month

      assert {:error, changeset} =
               Sources.create_source(scope(), attrs(authored_date: "1897-05-01"))

      assert %{authored_precision: ["must be set together with the authored date"]} =
               errors_on(changeset)

      assert {:error, changeset} =
               Sources.create_source(
                 scope(),
                 attrs(authored_date: "1897-05-14", authored_precision: "month")
               )

      assert %{authored_date: ["must be the first day of its month"]} = errors_on(changeset)

      assert {:error, changeset} =
               Sources.create_source(
                 scope(),
                 attrs(authored_date: "1897-01-01", authored_precision: "decade")
               )

      assert %{authored_precision: ["is invalid"]} = errors_on(changeset)
    end

    test "the table's CHECK comes back as a changeset error" do
      changeset =
        %Source{}
        |> Source.changeset(attrs([]))
        |> Ecto.Changeset.force_change(:authored_date, ~D[1897-01-01])

      assert {:error, changeset} = Repo.insert(changeset)
      assert %{authored_precision: ["is invalid"]} = errors_on(changeset)
    end
  end
end
