defmodule Oaks.ImportTest do
  use Oaks.DataCase

  import Oaks.AccountsFixtures, only: [editor_scope_fixture: 0]

  import Oaks.CitationsFixtures
  import Oaks.ClaimsFixtures
  import Oaks.MaterialsFixtures
  import Oaks.ObservationsFixtures
  import Oaks.SourcesFixtures
  import Oaks.SpeciesFixtures
  import Oaks.TaxonomyFixtures
  import Oaks.VocabularyFixtures

  alias Oaks.Claims
  alias Oaks.Claims.{Claim, ClaimValue, ValueTag}
  alias Oaks.Import
  alias Oaks.Import.AppliedImport
  alias Oaks.Materials
  alias Oaks.Materials.{Link, Material}
  alias Oaks.Observations
  alias Oaks.Repo
  alias Oaks.Sections
  alias Oaks.Sections.Section
  alias Oaks.Sources
  alias Oaks.Sources.Source
  alias Oaks.Sources.SpeciesSource
  alias Oaks.Species.Species
  alias Oaks.Taxonomy
  alias Oaks.Taxonomy.Taxon
  alias Oaks.Vocabulary
  alias Oaks.Vocabulary.{Character, Part, Property, Term, TermMapping}

  # Stands in for the hash of the raw request bytes.
  defp hash(body), do: :crypto.hash(:sha256, :erlang.term_to_binary(body))

  defp dry_run!(body) do
    assert {:ok, report, digest} = Import.dry_run(body, hash(body))
    {report, digest}
  end

  defp apply!(body) do
    {_report, digest} = dry_run!(body)
    assert {:ok, report} = Import.apply(body, hash(body), digest)
    report
  end

  defp errors(body) do
    assert {:error, errors} = Import.dry_run(body, hash(body))
    errors
  end

  defp species!(attrs) do
    {:ok, species} =
      attrs
      |> Map.put_new(:taxon_id, genus_id())
      |> then(&Oaks.Species.create_species(editor_scope_fixture(), &1))

    species
  end

  defp source!(name) do
    {:ok, source} =
      Sources.create_source(editor_scope_fixture(), %{
        source_type: "book",
        kind: "book",
        name: name
      })

    source
  end

  defp cross_table_body do
    %{
      "import_id" => "cross-table",
      "sources" => [
        %{
          "$ref" => "book",
          "source_type" => "book",
          "kind" => "flora",
          "name" => "Import Test Flora",
          "url" => "https://example.org/flora"
        }
      ],
      "taxa" => [
        %{
          "$ref" => "importsection",
          "name" => "Importsection",
          "level" => "section",
          "parent_id" => %{"$find" => %{"level" => "genus", "name" => "Quercus"}}
        }
      ],
      "species" => [
        %{
          "$ref" => "imp",
          "scientific_name" => "importensis",
          "author" => "Tester 2026",
          "taxon_id" => %{"$ref" => "importsection"}
        }
      ],
      "species_sources" => [
        %{
          "species_id" => %{"$ref" => "imp"},
          "source_id" => %{"$ref" => "book"},
          "bark" => "Gray and scaly."
        }
      ],
      "names" => [
        %{
          "species_id" => %{"$ref" => "imp"},
          "kind" => "synonym",
          "name" => "importensis var. test",
          "position" => 0
        }
      ]
    }
  end

  describe "creating records" do
    test "a dry run reports a record in each table, refs included, and writes nothing" do
      {report, digest} = dry_run!(cross_table_body())

      assert byte_size(digest) == 32

      assert report.summary == %{
               "sources" => %{create: 1, update: 0, unchanged: 0},
               "species" => %{create: 1, update: 0, unchanged: 0},
               "taxa" => %{create: 1, update: 0, unchanged: 0},
               "species_sources" => %{create: 1, update: 0, unchanged: 0},
               "names" => %{create: 1, update: 0, unchanged: 0}
             }

      assert [source, taxon, species, species_source, name] = report.records
      assert %{table: "sources", index: 0, ref: "book", action: "create"} = source
      assert source.changes["name"] == "Import Test Flora"
      assert taxon.changes["level"] == "section"
      assert taxon.changes["parent_id"] == Taxonomy.get_genus().id

      assert species.changes == %{
               "scientific_name" => "importensis",
               "author" => "Tester 2026",
               "taxon_id" => %{"$ref" => "importsection"}
             }

      assert species_source.changes["species_id"] == %{"$ref" => "imp"}
      assert species_source.changes["source_id"] == %{"$ref" => "book"}
      assert name.changes["species_id"] == %{"$ref" => "imp"}
      assert name.changes["kind"] == "synonym"
      assert name.changes["name"] == "importensis var. test"
      refute Enum.any?(report.records, &Map.has_key?(&1, :id))

      refute Repo.get_by(Species, scientific_name: "importensis")
      refute Repo.get_by(Source, name: "Import Test Flora")
      refute Repo.get_by(Taxon, name: "Importsection")
      refute Repo.get_by(AppliedImport, import_id: "cross-table")
    end

    test "a species' links report as plain maps that encode to JSON" do
      body = %{
        "species" => [
          %{
            "scientific_name" => "linkimport",
            "taxon_id" => genus_id(),
            "external_links" => [%{"name" => "Example", "url" => "https://example.org"}]
          }
        ]
      }

      {report, _digest} = dry_run!(body)
      [record] = report.records

      assert record.changes["external_links"] == [
               %{"name" => "Example", "url" => "https://example.org", "source" => nil}
             ]

      assert {:ok, _json} = Jason.encode(report)
    end

    test "refuses a link with another scheme and names the entry" do
      body = %{
        "species" => [
          %{
            "scientific_name" => "badlinkimport",
            "taxon_id" => genus_id(),
            "external_links" => [
              %{"name" => "Good", "url" => "https://good.org"},
              %{"name" => "Bad", "url" => "ftp://bad.org"}
            ]
          }
        ]
      }

      assert [error] = errors(body)
      assert error.field == "external_links[1].url"
      assert error.message =~ "must be a valid URL"
    end

    test "an apply writes every record, links refs and records the import" do
      report = apply!(cross_table_body())

      species = Repo.get_by!(Species, scientific_name: "importensis")
      source = Repo.get_by!(Source, name: "Import Test Flora")

      assert Repo.get_by!(Taxon, name: "Importsection", level: "section").parent_id ==
               Taxonomy.get_genus().id

      species_source = Repo.get_by!(SpeciesSource, species_id: species.id, source_id: source.id)
      assert species_source.bark == "Gray and scaly."

      assert [
               %{id: source_id},
               %{id: taxon_id},
               %{id: species_id},
               %{id: species_source_id},
               %{id: name_id}
             ] = report.records

      assert taxon_id == Repo.get_by!(Taxon, name: "Importsection").id

      assert {source_id, species_id, species_source_id} ==
               {source.id, species.id, species_source.id}

      assert Repo.get!(Oaks.Species.Name, name_id).name == "importensis var. test"

      assert %AppliedImport{body_sha256: sha} =
               Repo.get_by(AppliedImport, import_id: "cross-table")

      assert sha == hash(cross_table_body())
    end

    test "a foreign key can be an existing id or a $find" do
      species!(%{scientific_name: "findfk"})
      source = source!("Import FK Source")

      body = %{
        "species_sources" => [
          %{
            "species_id" => %{"$find" => %{"scientific_name" => "findfk"}},
            "source_id" => source.id,
            "leaves" => "Lobed."
          }
        ]
      }

      [record] = apply!(body).records
      species = Repo.get_by!(Species, scientific_name: "findfk")
      assert record.changes["species_id"] == species.id
      assert record.changes["source_id"] == source.id
      assert Repo.get!(SpeciesSource, record.id).leaves == "Lobed."
    end

    test "a foreign key to a missing row is an error" do
      body = %{"species_sources" => [%{"species_id" => 999_999_999, "source_id" => 1}]}

      assert [%{table: "species_sources", index: 0, field: "species_id", message: message}] =
               errors(body)

      assert message == "no species record has id 999999999"
    end
  end

  describe "updating records" do
    test "by id or $find, casting only the given fields; no change is unchanged" do
      section = taxon_fixture(level: "section", parent_id: Taxonomy.get_genus().id)
      by_id = species!(%{scientific_name: "updateone", author: "Old", taxon_id: section.id})
      species!(%{scientific_name: "updatetwo", author: "Same"})

      body = %{
        "species" => [
          %{"id" => by_id.id, "author" => "New"},
          %{"$find" => %{"scientific_name" => "updatetwo"}, "author" => "Same"}
        ]
      }

      report = apply!(body)

      assert report.summary == %{"species" => %{create: 0, update: 1, unchanged: 1}}

      assert [
               %{
                 action: "update",
                 id: id,
                 changes: %{"author" => %{"from" => "Old", "to" => "New"}}
               },
               %{action: "unchanged", changes: changes}
             ] = report.records

      assert id == by_id.id
      assert changes == %{}

      updated = Repo.get!(Species, by_id.id)
      assert updated.author == "New"
      assert updated.taxon_id == section.id
    end

    test "a species_sources row found through its species and source" do
      species = species!(%{scientific_name: "nestedfind"})
      source = source!("Import Nested Source")

      {:ok, row} =
        Sources.create_species_source(editor_scope_fixture(), %{
          species_id: species.id,
          source_id: source.id,
          bark: "Old"
        })

      body = %{
        "species_sources" => [
          %{
            "$find" => %{
              "species_id" => %{"$find" => %{"scientific_name" => "nestedfind"}},
              "source_id" => source.id
            },
            "bark" => "Furrowed."
          }
        ]
      }

      assert [%{action: "update", id: id}] = apply!(body).records
      assert id == row.id
      assert Repo.get!(SpeciesSource, row.id).bark == "Furrowed."
    end

    test "a $find must match exactly one row" do
      species!(%{scientific_name: "dupone", author: "Twin"})
      species!(%{scientific_name: "duptwo", author: "Twin"})

      body = %{
        "species" => [
          %{"$find" => %{"scientific_name" => "nobodyhere"}, "author" => "X"},
          %{"$find" => %{"author" => "Twin"}, "author" => "Y"}
        ]
      }

      assert [
               %{index: 0, field: "$find", message: "matches no species record"},
               %{index: 1, field: "$find", message: "matches more than one species record" <> _}
             ] = errors(body)
    end

    test "an id with no row is an error" do
      body = %{"species" => [%{"id" => 999_999_999, "author" => "X"}]}

      assert [%{field: "id", message: "no species record has id 999999999"}] = errors(body)
    end

    test "renames are refused" do
      species = species!(%{scientific_name: "norename"})

      {:ok, taxon} =
        Taxonomy.create_taxon(editor_scope_fixture(), %{
          name: "Norenamesection",
          level: "section",
          parent_id: Taxonomy.get_genus().id
        })

      body = %{
        "species" => [%{"id" => species.id, "scientific_name" => "renamed"}],
        "taxa" => [%{"id" => taxon.id, "name" => "Renamedsection", "level" => "subsection"}]
      }

      assert [
               %{table: "taxa", field: "level"},
               %{table: "taxa", field: "name"},
               %{table: "species", field: "scientific_name", message: message}
             ] = errors(body)

      assert message =~ "rename it in the app"
    end

    test "changing a taxon's content stamps content_updated_at, as the app does" do
      {:ok, taxon} =
        Taxonomy.create_taxon(editor_scope_fixture(), %{
          name: "Stampsection",
          level: "section",
          parent_id: Taxonomy.get_genus().id,
          content: "Old text."
        })

      body = %{
        "taxa" => [
          %{
            "$find" => %{"name" => "Stampsection", "level" => "section"},
            "content" => "New text."
          }
        ]
      }

      today = Date.to_iso8601(Date.utc_today())
      [record] = apply!(body).records
      assert record.changes["content_updated_at"] == %{"from" => nil, "to" => today}
      assert Repo.get!(Taxon, taxon.id).content_updated_at == today
    end
  end

  describe "the body's shape" do
    test "unknown tables, fields and $ keys are errors, and so is dry_run" do
      body = %{
        "dry_run" => true,
        "articles" => [],
        "species" => [%{"scientific_name" => "shapeone", "colour" => "green", "$upsert" => true}]
      }

      assert [
               %{table: nil, index: nil, field: nil, message: "\"articles\" is not a table" <> _},
               %{table: nil, message: "dry_run doesn't go in the body" <> _},
               %{table: "species", index: 0, field: "$upsert"},
               %{
                 table: "species",
                 index: 0,
                 field: "colour",
                 message: "is not a field of species"
               }
             ] = errors(body)
    end

    test "a table must be a list of objects, and a body must name a table" do
      assert [%{table: "species", index: nil, message: "must be a list of records"}] =
               errors(%{"species" => %{"scientific_name" => "x"}})

      assert [%{table: "species", index: 1, message: "must be an object"}] =
               errors(%{"species" => [%{"scientific_name" => "shapetwo"}, "shapethree"]})

      assert [%{message: "the body names no tables" <> _}] = errors(%{"import_id" => "x"})

      assert [%{message: "the body must be a JSON object" <> _}] = errors(%{"_json" => [1]})
    end

    test "import_id must be a short string" do
      assert [%{field: "import_id"}] =
               errors(%{"import_id" => 7, "species" => [%{"scientific_name" => "shapefour"}]})
    end

    test "synonyms and common names are rows, not list fields on species or source data" do
      assert [%{field: "synonyms", message: message}] =
               errors(%{
                 "species" => [%{"scientific_name" => "listone", "synonyms" => "×a, ×b"}]
               })

      assert message =~ "not a field of species"

      assert [%{field: "local_names", message: message}] =
               errors(%{
                 "species_sources" => [
                   %{
                     "species_id" => 1,
                     "source_id" => 1,
                     "local_names" => "white oak"
                   }
                 ]
               })

      assert message =~ "not a field of species_sources"
    end
  end

  describe "names" do
    test "imports a synonym and a common name" do
      species = species!(%{scientific_name: "importnames"})
      source = source!("Import Names Source")

      {:ok, _species_source} =
        Sources.create_species_source(editor_scope_fixture(), %{
          species_id: species.id,
          source_id: source.id
        })

      body = %{
        "names" => [
          %{
            "species_id" => species.id,
            "kind" => "synonym",
            "name" => "importnames var. old",
            "position" => 0
          },
          %{
            "species_id" => species.id,
            "source_id" => source.id,
            "kind" => "common_name",
            "name" => "import oak",
            "position" => 0
          }
        ]
      }

      report = apply!(body)

      assert report.summary["names"].create == 2

      assert Oaks.Species.get_species_by_name(species.scientific_name)
             |> Oaks.Species.synonyms() == ["importnames var. old"]

      assert [%{name: "import oak"}] =
               Oaks.Species.source_common_names(species.id, source.id)
    end

    test "refuses a common name for a species and source with no data" do
      species = species!(%{scientific_name: "nocommon"})
      source = source!("No Data Source")

      body = %{
        "names" => [
          %{
            "species_id" => species.id,
            "source_id" => source.id,
            "kind" => "common_name",
            "name" => "orphan oak",
            "position" => 0
          }
        ]
      }

      assert [error] = errors(body)
      assert error.field == "source_id"
      assert error.message == "has no data for this species"
      refute Repo.get_by(Oaks.Species.Name, name: "orphan oak")
    end
  end

  describe "keys" do
    test "sets a species' taxon and parents by $find" do
      section = taxon_fixture(level: "section", parent_id: Taxonomy.get_genus().id)
      parent1 = species!(%{scientific_name: "keyparentone"})
      parent2 = species!(%{scientific_name: "keyparenttwo"})

      body = %{
        "species" => [
          %{
            "scientific_name" => "× importkey",
            "is_hybrid" => true,
            "taxon_id" => %{"$find" => %{"level" => "section", "name" => section.name}},
            "parent1_id" => %{"$find" => %{"scientific_name" => parent1.scientific_name}},
            "parent2_id" => %{"$find" => %{"scientific_name" => parent2.scientific_name}}
          }
        ]
      }

      apply!(body)

      hybrid = Repo.get_by!(Species, scientific_name: "× importkey")
      assert hybrid.taxon_id == section.id
      assert hybrid.parent1_id == parent1.id
      assert hybrid.parent2_id == parent2.id
    end

    test "a taxon's parent must rank above it" do
      subgenus = taxon_fixture(level: "subgenus")

      body = %{
        "taxa" => [
          %{"name" => "Badparent", "level" => "subgenus", "parent_id" => subgenus.id}
        ]
      }

      assert [%{table: "taxa", index: 0, field: "parent_id", message: message}] =
               errors(body)

      assert message =~ "must rank above subgenus"
    end
  end

  describe "refs" do
    test "a $ref names one record" do
      body = %{
        "species" => [
          %{"$ref" => "same", "scientific_name" => "refone"},
          %{"$ref" => "same", "scientific_name" => "reftwo"}
        ]
      }

      assert [%{index: 1, field: "$ref", message: "same is already the $ref of species record 0"}] =
               errors(body)
    end

    test "a $ref must name a record of the key's table, earlier in the body" do
      source = source!("Import Ref Source")

      body = %{
        "sources" => [
          %{
            "$ref" => "src",
            "source_type" => "book",
            "kind" => "book",
            "name" => "Import Ref Two"
          }
        ],
        "species_sources" => [
          %{"species_id" => %{"$ref" => "src"}, "source_id" => source.id},
          %{"species_id" => %{"$ref" => "later"}, "source_id" => source.id},
          %{"$ref" => "later", "species_id" => %{"$ref" => "nobody"}, "source_id" => source.id}
        ]
      }

      assert [wrong_table, forward, unknown] = errors(body)
      assert %{index: 0, field: "species_id"} = wrong_table

      assert wrong_table.message ==
               "refers to src, which is sources record 0, not a species record"

      assert %{index: 1, field: "species_id", message: "refers to later, which comes later" <> _} =
               forward

      assert %{index: 2, message: "refers to nobody, which no record in the body defines"} =
               unknown
    end

    test "records that refer to a failed record say so" do
      source = source!("Import Failed Ref Source")

      body = %{
        "species" => [
          %{
            "$ref" => "bad",
            "scientific_name" => "failedref",
            "conservation_status" => "XX",
            "taxon_id" => genus_id()
          }
        ],
        "species_sources" => [%{"species_id" => %{"$ref" => "bad"}, "source_id" => source.id}]
      }

      assert [
               %{table: "species", index: 0, ref: "bad", field: "conservation_status"},
               %{table: "species_sources", field: "species_id", message: message}
             ] = errors(body)

      assert message == "refers to bad, which has errors"
    end
  end

  describe "errors" do
    test "every record's errors are collected and nothing is written" do
      body = %{
        "sources" => [%{"source_type" => "book", "kind" => "book"}],
        "species" => [
          %{"scientific_name" => "collectone", "taxon_id" => genus_id()},
          %{"scientific_name" => "x", "conservation_status" => "XX", "taxon_id" => genus_id()},
          %{"scientific_name" => "collecttwo", "taxon_id" => genus_id()}
        ]
      }

      assert {:error, errors} = Import.apply(body, hash(body), :crypto.hash(:sha256, "any"))

      assert [
               %{table: "sources", index: 0, field: "name", message: "can't be blank"},
               %{table: "species", index: 1, field: "conservation_status"},
               %{table: "species", index: 1, field: "scientific_name"}
             ] = errors

      refute Repo.get_by(Species, scientific_name: "collectone")
      refute Repo.get_by(Species, scientific_name: "collecttwo")
    end

    test "a unique collision inside one body is the later record's error" do
      body = %{
        "species" => [
          %{"scientific_name" => "twiceover", "taxon_id" => genus_id()},
          %{"scientific_name" => "twiceover", "taxon_id" => genus_id()}
        ]
      }

      assert [%{index: 1, field: "scientific_name", message: "has already been taken"}] =
               errors(body)
    end

    test "a second species_sources row for the same pair is an error" do
      species = species!(%{scientific_name: "pairone"})
      source = source!("Import Pair Source")

      row = %{"species_id" => species.id, "source_id" => source.id}
      body = %{"species_sources" => [row, row]}

      assert [%{index: 1, field: "source_id", message: "already has data for this species"}] =
               errors(body)
    end
  end

  describe "the plan" do
    test "an apply whose result would differ from its dry run is refused" do
      species = species!(%{scientific_name: "planchange", author: "First"})
      body = %{"species" => [%{"id" => species.id, "author" => "Mine"}]}

      {_report, digest} = dry_run!(body)

      {:ok, _} =
        Oaks.Species.update_species(editor_scope_fixture(), species, %{author: "Someone else"})

      assert Import.apply(body, hash(body), digest) == {:error, :plan_changed}
      assert Repo.get!(Species, species.id).author == "Someone else"
      refute Repo.get_by(AppliedImport, body_sha256: hash(body))
    end

    test "a dry run's digest doesn't depend on the ids new rows get" do
      body = %{"species" => [%{"scientific_name" => "digestone", "taxon_id" => genus_id()}]}
      {_report, digest} = dry_run!(body)
      species!(%{scientific_name: "takes-an-id"})
      assert {_report, ^digest} = dry_run!(body)
    end
  end

  describe "the ledger" do
    test "re-sending an applied body changes nothing" do
      body = %{"species" => [%{"scientific_name" => "ledgerone", "taxon_id" => genus_id()}]}
      {_report, digest} = dry_run!(body)
      assert {:ok, _} = Import.apply(body, hash(body), digest)

      assert {:already_applied, %AppliedImport{import_id: nil}} = Import.dry_run(body, hash(body))
      assert {:already_applied, %AppliedImport{}} = Import.apply(body, hash(body), digest)

      assert Repo.aggregate(from(s in Species, where: s.scientific_name == "ledgerone"), :count) ==
               1
    end

    test "an applied import_id with another body is a conflict" do
      apply!(%{
        "import_id" => "batch-1",
        "species" => [%{"scientific_name" => "ledgertwo", "taxon_id" => genus_id()}]
      })

      other = %{"import_id" => "batch-1", "species" => [%{"scientific_name" => "ledgerthree"}]}
      assert Import.dry_run(other, hash(other)) == {:error, :import_id_conflict}
      assert Import.apply(other, hash(other), <<0::256>>) == {:error, :import_id_conflict}
      refute Repo.get_by(Species, scientific_name: "ledgerthree")
    end
  end

  describe "sources' kind and authored date" do
    test "a source sends its kind and its authored date and precision, never authored" do
      body = %{
        "sources" => [
          %{
            "name" => "Import Dated Flora",
            "source_type" => "Book",
            "kind" => "flora",
            "authored_date" => "1950-06-01",
            "authored_precision" => "month"
          }
        ]
      }

      apply!(body)
      source = Repo.get_by!(Source, name: "Import Dated Flora")

      assert {source.kind, source.authored_date, source.authored_precision} ==
               {"flora", ~D[1950-06-01], :month}

      body = %{
        "sources" => [
          %{
            "name" => "Import Undated",
            "source_type" => "Book",
            "kind" => "book",
            "authored" => "1950"
          }
        ]
      }

      assert [%{field: "authored"}] = errors(body)

      body = %{"sources" => [%{"name" => "Import Kindless", "source_type" => "Book"}]}
      assert [%{table: "sources", field: "kind", message: "can't be blank"}] = errors(body)
    end
  end

  describe "the vocabulary" do
    defp vocabulary_body(n) do
      %{
        "import_id" => "vocabulary-#{n}",
        "parts" => [
          %{"$ref" => "leaf", "key" => "leaf#{n}", "name" => "leaf #{n}", "position" => 0},
          %{
            "$ref" => "lower",
            "key" => "leaf#{n}.lower-surface",
            "name" => "lower surface",
            "parent_id" => %{"$ref" => "leaf"},
            "position" => 0
          }
        ],
        "properties" => [
          %{"$ref" => "presence", "name" => "presence #{n}", "kind" => "presence"},
          %{
            "$ref" => "length",
            "name" => "length #{n}",
            "kind" => "measure",
            "unit" => "cm",
            "advanced" => false
          }
        ],
        "characters" => [
          %{
            "key" => "leaf#{n}.lower-surface.domatia",
            "part_id" => %{"$ref" => "lower"},
            "property_id" => %{"$ref" => "presence"},
            "label" => "lower surface: domatia"
          },
          %{
            "key" => "leaf#{n}.length",
            "part_id" => %{"$ref" => "leaf"},
            "property_id" => %{"$ref" => "length"},
            "label" => "leaf length"
          }
        ],
        "terms" => [
          %{
            "$ref" => "present",
            "property_id" => %{"$ref" => "presence"},
            "name" => "present",
            "position" => 0
          },
          %{
            "$ref" => "absent",
            "property_id" => %{"$ref" => "presence"},
            "name" => "absent",
            "position" => 1
          },
          %{
            "property_id" => %{"$ref" => "presence"},
            "name" => "sparse",
            "broader_id" => %{"$ref" => "present"},
            "position" => 2
          }
        ],
        "term_mappings" => [
          %{
            "property_id" => %{"$ref" => "presence"},
            "wording" => "yes",
            "term_id" => %{"$ref" => "present"}
          },
          %{
            "property_id" => %{"$ref" => "presence"},
            "wording" => "no",
            "term_id" => %{"$ref" => "absent"}
          }
        ]
      }
    end

    test "every table accepts creates, with refs across them in processing order" do
      n = System.unique_integer([:positive])
      body = vocabulary_body(n)

      {report, _digest} = dry_run!(body)

      assert report.summary == %{
               "parts" => %{create: 2, update: 0, unchanged: 0},
               "properties" => %{create: 2, update: 0, unchanged: 0},
               "characters" => %{create: 2, update: 0, unchanged: 0},
               "terms" => %{create: 3, update: 0, unchanged: 0},
               "term_mappings" => %{create: 2, update: 0, unchanged: 0}
             }

      refute Repo.get_by(Part, key: "leaf#{n}")

      apply!(body)

      domatia = Vocabulary.get_character_by_key("leaf#{n}.lower-surface.domatia")
      assert domatia.part.key == "leaf#{n}.lower-surface"
      assert domatia.property.kind == "presence"

      assert Repo.get_by!(Part, key: "leaf#{n}.lower-surface").parent_id ==
               Repo.get_by!(Part, key: "leaf#{n}").id

      present = Repo.get_by!(Term, property_id: domatia.property_id, name: "present")

      assert Repo.get_by!(Term, property_id: domatia.property_id, name: "sparse").broader_id ==
               present.id

      assert Repo.get_by!(TermMapping, property_id: domatia.property_id, wording: "yes").term_id ==
               present.id

      assert {:already_applied, _} = Import.dry_run(body, hash(body))
    end

    test "$find updates by each table's natural key" do
      n = System.unique_integer([:positive])
      apply!(vocabulary_body(n))

      presence = %{"$find" => %{"name" => "presence #{n}"}}

      body = %{
        "parts" => [%{"$find" => %{"key" => "leaf#{n}"}, "name" => "leaf (renamed) #{n}"}],
        "properties" => [%{"$find" => %{"name" => "length #{n}"}, "definition" => "Tip to base."}],
        "characters" => [%{"$find" => %{"key" => "leaf#{n}.length"}, "label" => "blade length"}],
        "terms" => [
          %{
            "$find" => %{"property_id" => presence, "name" => "absent"},
            "definition" => "Not seen."
          }
        ],
        "term_mappings" => [
          %{"$find" => %{"property_id" => presence, "wording" => "no"}, "wording" => "none"}
        ]
      }

      {report, _digest} = dry_run!(body)
      assert Enum.all?(report.records, &(&1.action == "update"))

      apply!(body)
      assert Repo.get_by!(Part, key: "leaf#{n}").name == "leaf (renamed) #{n}"
      assert Repo.get_by!(Property, name: "length #{n}").definition == "Tip to base."
      assert Repo.get_by!(Character, key: "leaf#{n}.length").label == "blade length"
    end

    test "keys, a property's kind and a character's or term's property can't be changed" do
      n = System.unique_integer([:positive])
      apply!(vocabulary_body(n))
      other = property_fixture()

      body = %{
        "parts" => [%{"$find" => %{"key" => "leaf#{n}"}, "key" => "leaf-#{n}"}],
        "properties" => [%{"$find" => %{"name" => "presence #{n}"}, "kind" => "categorical"}],
        "characters" => [%{"$find" => %{"key" => "leaf#{n}.length"}, "property_id" => other.id}],
        "terms" => [
          %{
            "$find" => %{
              "property_id" => %{"$find" => %{"name" => "presence #{n}"}},
              "name" => "absent"
            },
            "property_id" => other.id
          }
        ]
      }

      assert [
               %{table: "parts", field: "key"},
               %{table: "properties", field: "kind"},
               %{table: "characters", field: "property_id"},
               %{table: "terms", field: "property_id"}
             ] = errors(body) |> Enum.uniq_by(&{&1.table, &1.field})
    end

    test "a mapping's term must belong to its property (the prepare hook)" do
      presence = property_fixture(kind: "presence")
      other_term = term_fixture()

      body = %{
        "term_mappings" => [
          %{"property_id" => presence.id, "wording" => "yes", "term_id" => other_term.id}
        ]
      }

      assert [
               %{
                 table: "term_mappings",
                 field: "term_id",
                 message: "is a term of another property"
               }
             ] =
               errors(body)
    end

    test "a character's unit is only for a measure (the prepare hook)" do
      n = System.unique_integer([:positive])
      part = part_fixture()
      length = property_fixture(kind: "measure", unit: "cm")
      color = property_fixture()

      character = fn key, property, unit ->
        %{
          "key" => key,
          "part_id" => part.id,
          "property_id" => property.id,
          "label" => key,
          "unit" => unit
        }
      end

      apply!(%{"characters" => [character.("bud-length-#{n}", length, "mm")]})
      assert Repo.get_by!(Character, key: "bud-length-#{n}").unit == "mm"

      body = %{"characters" => [character.("bud-color-#{n}", color, "mm")]}

      assert [%{table: "characters", field: "unit", message: "is only for a measure"}] =
               errors(body)
    end

    test "a character has no position: its part's characters are listed by label" do
      part = part_fixture()

      body = %{
        "characters" => [
          %{
            "key" => "positioned-#{System.unique_integer([:positive])}",
            "part_id" => part.id,
            "property_id" => property_fixture().id,
            "label" => "positioned",
            "position" => 0
          }
        ]
      }

      assert [%{table: "characters", field: "position", message: "is not a field of characters"}] =
               errors(body)
    end

    test "a constraint the table holds is the later record's error" do
      n = System.unique_integer([:positive])

      body = %{
        "parts" => [
          %{"key" => "root-a-#{n}", "name" => "root #{n}", "position" => 0},
          %{"key" => "root-b-#{n}", "name" => "root #{n}", "position" => 1}
        ]
      }

      assert [
               %{
                 table: "parts",
                 index: 1,
                 field: "name",
                 message: "is already a part under this parent"
               }
             ] =
               errors(body)
    end
  end

  describe "material" do
    setup do
      %{
        species: species_fixture(),
        section: taxon_fixture(level: "section"),
        character: character_fixture(),
        part: part_fixture()
      }
    end

    defp material_body(n, ctx) do
      %{
        "import_id" => "material-#{n}",
        "materials" => [
          %{
            "$ref" => "m:c#{n}",
            "kind" => "inat_comment",
            "text" => "  Bristle tips make this a red oak.\n",
            "written_on" => "2026-02-07",
            "url" => "https://www.inaturalist.org/observations/#{n}",
            "inat_observation_id" => n,
            "location" => "Monroe Lake, Bloomington, IN, US",
            "jeff_id_as_written" => "Quercus",
            "community_id_as_written" => "Quercus prinoides",
            "authorship" => "jeff",
            "triage_state" => "unreviewed",
            "external_key" => "c#{n}"
          },
          %{
            "$ref" => "m:s#{n}",
            "kind" => "manuscript",
            "text" => "A copy of the comment.",
            "location" => "Manuscript / Learning The Oaks",
            "authorship" => "cited",
            "set_aside" => true,
            "set_aside_by" => "rule",
            "duplicate_of_id" => %{"$ref" => "m:c#{n}"},
            "triage_state" => "triaged",
            "external_key" => "s#{n}"
          }
        ],
        "material_links" => [
          %{
            "material_id" => %{"$ref" => "m:c#{n}"},
            "species_id" => %{"$find" => %{"scientific_name" => ctx.species.scientific_name}},
            "role" => "about",
            "part_id" => %{"$find" => %{"key" => ctx.part.key}}
          },
          %{
            "material_id" => %{"$ref" => "m:c#{n}"},
            "species_id" => %{"$find" => %{"scientific_name" => ctx.species.scientific_name}},
            "role" => "about",
            "character_id" => %{"$find" => %{"key" => ctx.character.key}}
          },
          %{
            "material_id" => %{"$ref" => "m:s#{n}"},
            "taxon_id" => %{"$find" => %{"level" => "section", "name" => ctx.section.name}},
            "role" => "about"
          },
          %{
            "material_id" => %{"$ref" => "m:s#{n}"},
            "species_id" => ctx.species.id,
            "role" => "mentions"
          }
        ]
      }
    end

    test "materials and their links create together, refs across them, text as sent", ctx do
      n = System.unique_integer([:positive])
      body = material_body(n, ctx)

      {report, _digest} = dry_run!(body)

      assert report.summary == %{
               "materials" => %{create: 2, update: 0, unchanged: 0},
               "material_links" => %{create: 4, update: 0, unchanged: 0}
             }

      refute Materials.linked?({:species, ctx.species.id})

      apply!(body)

      comment = Repo.get_by!(Material, external_key: "c#{n}")
      assert comment.text == "  Bristle tips make this a red oak.\n"
      assert comment.written_on == ~D[2026-02-07]
      assert comment.triage_state == "unreviewed"

      copy = Repo.get_by!(Material, external_key: "s#{n}")
      assert copy.duplicate_of_id == comment.id
      assert copy.set_aside_by == "rule"

      assert [_, _] = Repo.all(from(l in Link, where: l.material_id == ^comment.id))
      assert Materials.linked?({:taxon, ctx.section.id})

      assert {:already_applied, _} = Import.dry_run(body, hash(body))
    end

    test "a material's text and key can't change; other fields update by $find", ctx do
      n = System.unique_integer([:positive])
      apply!(material_body(n, ctx))

      assert [%{table: "materials", field: "text"}] =
               errors(%{
                 "materials" => [%{"$find" => %{"external_key" => "c#{n}"}, "text" => "Fixed."}]
               })
               |> Enum.uniq_by(&{&1.table, &1.field})

      assert [%{table: "materials", field: "external_key"}] =
               errors(%{
                 "materials" => [
                   %{"$find" => %{"external_key" => "c#{n}"}, "external_key" => "x"}
                 ]
               })

      apply!(%{
        "materials" => [%{"$find" => %{"external_key" => "c#{n}"}, "triage_state" => "triaged"}]
      })

      assert Repo.get_by!(Material, external_key: "c#{n}").triage_state == "triaged"
    end

    test "a link is found by all its key columns", ctx do
      n = System.unique_integer([:positive])
      apply!(material_body(n, ctx))

      find = %{
        "material_id" => %{"$find" => %{"external_key" => "s#{n}"}},
        "species_id" => ctx.species.id,
        "taxon_id" => nil,
        "role" => "mentions",
        "character_id" => nil,
        "part_id" => nil
      }

      {report, _} = dry_run!(%{"material_links" => [%{"$find" => find, "role" => "about"}]})

      assert [%{action: "update", changes: %{"role" => %{"to" => "about"} = change}}] =
               report.records

      refute Map.has_key?(change, "from")
    end

    test "an update reports material's new values only, never its stored ones" do
      m = material_fixture(location: "Stored place", jeff_id_as_written: "Quercus stored")

      body = %{
        "materials" => [
          %{"id" => m.id, "location" => "New place", "jeff_id_as_written" => "Q. new"}
        ]
      }

      {report, _} = dry_run!(body)

      assert [%{action: "update", changes: changes}] = report.records

      assert changes == %{
               "location" => %{"to" => "New place"},
               "jeff_id_as_written" => %{"to" => "Q. new"}
             }

      refute inspect(report) =~ "Stored place"
    end

    test "a duplicate of a duplicate is refused (the prepare hook)" do
      original = material_fixture()
      duplicate = material_fixture(duplicate_of_id: original.id)

      body = %{
        "materials" => [
          %{
            "kind" => "id_remark",
            "text" => "A third copy.",
            "authorship" => "jeff",
            "duplicate_of_id" => duplicate.id
          }
        ]
      }

      assert [%{table: "materials", field: "duplicate_of_id", message: "is itself a duplicate"}] =
               errors(body)
    end

    test "a material that has duplicates, or itself, can't become a duplicate" do
      original = material_fixture()
      material_fixture(duplicate_of_id: original.id)
      other = material_fixture()

      assert [%{field: "duplicate_of_id", message: "has duplicates of its own"}] =
               errors(%{"materials" => [%{"id" => original.id, "duplicate_of_id" => other.id}]})

      assert [%{field: "duplicate_of_id", message: "can't be the material itself"}] =
               errors(%{"materials" => [%{"id" => other.id, "duplicate_of_id" => other.id}]})
    end

    test "a link's rules and the table's unique key are record errors", ctx do
      m = material_fixture()

      body = %{
        "material_links" => [
          %{"material_id" => m.id, "role" => "about"},
          %{
            "material_id" => m.id,
            "role" => "about",
            "species_id" => ctx.species.id,
            "character_id" => ctx.character.id,
            "part_id" => ctx.part.id
          },
          %{"material_id" => m.id, "role" => "about", "species_id" => ctx.species.id},
          %{"material_id" => m.id, "role" => "about", "species_id" => ctx.species.id}
        ]
      }

      assert [
               %{index: 0, field: "species_id", message: "needs a species or a taxon"},
               %{index: 1, field: "part_id", message: "can't be set with a character"},
               %{index: 3, field: "material_id", message: "already has this link"}
             ] = errors(body)
    end
  end

  describe "observations" do
    setup do
      %{
        species: species_fixture(),
        lookalike: species_fixture(),
        section: taxon_fixture(level: "section"),
        character: character_fixture(),
        part: part_fixture()
      }
    end

    defp observations_body(n, ctx) do
      observation = %{"$ref" => "o:#{n}"}

      %{
        "import_id" => "observations-#{n}",
        "observations" => [
          %{
            "$ref" => "o:#{n}",
            "inat_id" => n,
            "species_id" => %{"$find" => %{"scientific_name" => ctx.species.scientific_name}},
            "observed_on" => "2025-06-14",
            "latitude" => 39.1,
            "longitude" => -86.5,
            "positional_accuracy" => 12,
            "obscured" => false,
            "place_guess" => "Monroe Lake, IN",
            "observer_login" => "jeffdc",
            "quality_grade" => "research",
            "inat_taxon_id" => 54_779,
            "inat_taxon_name" => "Quercus prinoides",
            "photos" => [
              %{
                "inat_id" => 101,
                "url" => "https://static.inaturalist.org/photos/101/medium.jpg",
                "license_code" => "cc-by"
              }
            ],
            "annotations" => [%{"attribute" => "Leaves", "value" => "Green Leaves"}],
            "fetched_at" => "2026-12-01T10:00:00Z"
          }
        ],
        "observation_traits" => [
          %{"observation_id" => observation, "character_id" => ctx.character.id},
          %{"observation_id" => observation, "part_id" => %{"$find" => %{"key" => ctx.part.key}}}
        ],
        "observation_lookalikes" => [
          %{"observation_id" => observation, "species_id" => ctx.lookalike.id},
          %{
            "observation_id" => observation,
            "taxon_id" => %{"$find" => %{"level" => "section", "name" => ctx.section.name}}
          }
        ],
        "observation_tags" => [
          %{"observation_id" => observation, "tag" => " Exemplar "},
          %{"observation_id" => observation, "tag" => "exemplar", "part_id" => ctx.part.id}
        ]
      }
    end

    test "observations and their traits, look-alikes and tags create together", ctx do
      n = System.unique_integer([:positive])
      body = observations_body(n, ctx)

      {report, _digest} = dry_run!(body)

      assert report.summary == %{
               "observations" => %{create: 1, update: 0, unchanged: 0},
               "observation_traits" => %{create: 2, update: 0, unchanged: 0},
               "observation_lookalikes" => %{create: 2, update: 0, unchanged: 0},
               "observation_tags" => %{create: 2, update: 0, unchanged: 0}
             }

      refute Observations.get_by_inat_id(n)

      apply!(body)

      observation = Observations.get_by_inat_id(n)
      assert observation.species_id == ctx.species.id
      assert observation.observed_on == ~D[2025-06-14]
      assert observation.fetched_at == ~U[2026-12-01 10:00:00Z]
      assert [%{inat_id: 101, license_code: "cc-by"}] = observation.photos
      assert [%{attribute: "Leaves"}] = observation.annotations
      assert length(observation.traits) == 2
      assert Observations.linked?({:taxon, ctx.section.id})

      assert MapSet.new(observation.tags, &{&1.tag, &1.part_id}) ==
               MapSet.new([{"exemplar", nil}, {"exemplar", ctx.part.id}])
    end

    test "an observation's iNat number can't change; other fields update by $find", ctx do
      n = System.unique_integer([:positive])
      apply!(observations_body(n, ctx))

      assert [%{table: "observations", field: "inat_id"}] =
               errors(%{
                 "observations" => [%{"$find" => %{"inat_id" => n}, "inat_id" => n + 1}]
               })

      {report, _} =
        dry_run!(%{
          "observations" => [%{"$find" => %{"inat_id" => n}, "quality_grade" => "casual"}]
        })

      # Observations aren't private: an update shows what it changes from.
      assert [%{changes: %{"quality_grade" => %{"from" => "research", "to" => "casual"}}}] =
               report.records
    end

    test "a trait, look-alike or tag is found by all its columns and keeps its observation",
         ctx do
      n = System.unique_integer([:positive])
      apply!(observations_body(n, ctx))
      other = observation_fixture()
      observation = %{"$find" => %{"inat_id" => n}}

      trait = %{
        "observation_id" => observation,
        "character_id" => ctx.character.id,
        "part_id" => nil
      }

      lookalike = %{
        "observation_id" => observation,
        "species_id" => ctx.lookalike.id,
        "taxon_id" => nil
      }

      tag = %{
        "observation_id" => observation,
        "tag" => "exemplar",
        "character_id" => nil,
        "part_id" => ctx.part.id
      }

      assert [
               %{table: "observation_traits", field: "observation_id"},
               %{table: "observation_lookalikes", field: "observation_id"},
               %{table: "observation_tags", field: "observation_id"}
             ] =
               errors(%{
                 "observation_traits" => [
                   %{"$find" => trait, "observation_id" => other.id}
                 ],
                 "observation_lookalikes" => [
                   %{"$find" => lookalike, "observation_id" => other.id}
                 ],
                 "observation_tags" => [%{"$find" => tag, "observation_id" => other.id}]
               })
               |> Enum.uniq_by(&{&1.table, &1.index})

      {report, _} =
        dry_run!(%{
          "observation_traits" => [%{"$find" => trait, "character_id" => character_fixture().id}],
          "observation_lookalikes" => [
            %{"$find" => lookalike, "species_id" => species_fixture().id}
          ]
        })

      assert [%{action: "update"}, %{action: "update"}] = report.records
    end

    test "a look-alike is never the observation's own taxon, nor its place a look-alike",
         ctx do
      n = System.unique_integer([:positive])
      apply!(observations_body(n, ctx))
      observation = %{"$find" => %{"inat_id" => n}}

      assert [
               %{
                 table: "observations",
                 field: "species_id",
                 message: "is already a look-alike of this observation"
               },
               %{
                 table: "observation_lookalikes",
                 field: "species_id",
                 message: "is the observation's own taxon"
               }
             ] =
               errors(%{
                 "observations" => [
                   %{"$find" => %{"inat_id" => n}, "species_id" => ctx.lookalike.id}
                 ],
                 "observation_lookalikes" => [
                   %{"observation_id" => observation, "species_id" => ctx.species.id}
                 ]
               })
    end

    test "a tag is on any character or part, or none, once", ctx do
      observation = observation_fixture()

      body = %{
        "observation_tags" => [
          %{
            "observation_id" => observation.id,
            "tag" => "exemplar",
            "character_id" => ctx.character.id
          },
          %{"observation_id" => observation.id, "tag" => "Exemplar", "part_id" => ctx.part.id},
          %{"observation_id" => observation.id, "tag" => "exemplar", "part_id" => ctx.part.id},
          %{
            "observation_id" => observation.id,
            "tag" => "x",
            "character_id" => ctx.character.id,
            "part_id" => ctx.part.id
          }
        ]
      }

      assert [
               %{index: 2, field: "tag", message: "is already a tag of this observation"},
               %{index: 3, field: "part_id", message: "can't be set with a character"}
             ] = errors(body)
    end

    test "a character an observation shows or is tagged on can't be deleted", ctx do
      observation_trait_fixture({:character, ctx.character.id})
      observation_tag_fixture(observation_fixture(), "exemplar", {:character, ctx.character.id})

      expected = "#{ctx.character.key} is still used by 2 observations"

      assert [%{table: "character_deletes", message: ^expected}] =
               errors(%{"character_deletes" => [%{"character_id" => ctx.character.id}]})
    end
  end

  describe "claims" do
    setup do
      presence = property_fixture(kind: "presence")
      length = property_fixture(kind: "measure", unit: "cm")

      %{
        species: species_fixture(),
        domatia: character_fixture(property_id: presence.id),
        present: term_fixture(property_id: presence.id, name: "present"),
        bud_length: character_fixture(property_id: length.id, unit: "mm")
      }
    end

    defp claims_body(n, ctx) do
      species = %{"$find" => %{"scientific_name" => ctx.species.scientific_name}}

      %{
        "import_id" => "claims-#{n}",
        "sources" => [
          %{"$ref" => "flora", "source_type" => "Book", "kind" => "flora", "name" => "Flora #{n}"}
        ],
        "claims" => [
          %{
            "$ref" => "c:domatia",
            "source_id" => %{"$ref" => "flora"},
            "species_id" => species,
            "kind" => "trait",
            "character_id" => %{"$find" => %{"key" => ctx.domatia.key}},
            "value_as_written" => "yes",
            "made_by" => "agent"
          },
          %{
            "$ref" => "c:bud",
            "source_id" => %{"$ref" => "flora"},
            "species_id" => species,
            "kind" => "trait",
            "character_id" => %{"$find" => %{"key" => ctx.bud_length.key}},
            "value_as_written" => "(2)3-4(5)",
            "note" => "need more data",
            "made_by" => "code"
          }
        ],
        "claim_values" => [
          %{
            "$ref" => "v:domatia",
            "claim_id" => %{"$ref" => "c:domatia"},
            "position" => 0,
            "kind" => "term",
            "term_id" => %{
              "$find" => %{"property_id" => ctx.present.property_id, "name" => "present"}
            }
          },
          %{
            "claim_id" => %{"$ref" => "c:bud"},
            "position" => 0,
            "kind" => "measure",
            "abs_min" => 2,
            "min" => 3,
            "max" => 4,
            "abs_max" => 5,
            "unit" => "mm"
          }
        ],
        "value_tags" => [
          %{"claim_value_id" => %{"$ref" => "v:domatia"}, "tag" => "mature leaves"}
        ]
      }
    end

    test "claims, values and tags create together, refs across them", ctx do
      n = System.unique_integer([:positive])
      body = claims_body(n, ctx)

      {report, _digest} = dry_run!(body)

      assert report.summary == %{
               "sources" => %{create: 1, update: 0, unchanged: 0},
               "claims" => %{create: 2, update: 0, unchanged: 0},
               "claim_values" => %{create: 2, update: 0, unchanged: 0},
               "value_tags" => %{create: 1, update: 0, unchanged: 0}
             }

      refute Claims.about_species?(ctx.species.id)

      apply!(body)

      assert [domatia, bud] = Claims.list_for_species(ctx.species.id)
      assert [%ClaimValue{kind: "term", tags: [%ValueTag{tag: "mature leaves"}]}] = domatia.values

      assert [%ClaimValue{abs_min: 2.0, min: 3.0, max: 4.0, abs_max: 5.0, unit: "mm"}] =
               bud.values

      assert bud.note == "need more data"
      assert {domatia.made_by, domatia.checked_at} == {"agent", nil}
      assert {bud.made_by, bud.checked_at} == {"code", nil}

      assert {:already_applied, _} = Import.dry_run(body, hash(body))
    end

    test "a claim updates by $find on its source, species and character; a value by claim and position",
         ctx do
      n = System.unique_integer([:positive])
      apply!(claims_body(n, ctx))

      find = %{
        "source_id" => %{"$find" => %{"name" => "Flora #{n}"}},
        "species_id" => ctx.species.id,
        "character_id" => %{"$find" => %{"key" => ctx.bud_length.key}}
      }

      body = %{
        "claims" => [%{"$ref" => "bud", "$find" => find, "page" => "112"}],
        "claim_values" => [
          %{"$find" => %{"claim_id" => %{"$ref" => "bud"}, "position" => 0}, "abs_max" => 6}
        ]
      }

      {report, _} = dry_run!(body)

      assert [
               %{action: "update", changes: %{"page" => %{"from" => nil, "to" => "112"}}},
               %{action: "update", changes: %{"abs_max" => %{"from" => 5.0, "to" => 6.0}}}
             ] = report.records

      assert [%{table: "claim_values", field: "claim_id"}] =
               errors(%{
                 "claim_values" => [
                   %{
                     "$find" => %{"claim_id" => %{"$find" => find}, "position" => 0},
                     "claim_id" => claim_fixture().id
                   }
                 ]
               })
    end

    test "a claim says who made it; a package checks it, or unchecks it to add values", ctx do
      n = System.unique_integer([:positive])
      apply!(claims_body(n, ctx))

      find = %{
        "source_id" => %{"$find" => %{"name" => "Flora #{n}"}},
        "species_id" => ctx.species.id,
        "character_id" => %{"$find" => %{"key" => ctx.bud_length.key}}
      }

      apply!(%{"claims" => [%{"$find" => find, "checked_at" => "2026-12-09T12:00:00Z"}]})

      assert [_domatia, %{checked_at: ~U[2026-12-09 12:00:00Z]}] =
               Claims.list_for_species(ctx.species.id)

      {report, _} = dry_run!(%{"claims" => [%{"$find" => find, "checked_at" => nil}]})

      assert [%{action: "update", changes: %{"checked_at" => %{"to" => nil}}}] = report.records

      apply!(%{"claims" => [%{"$find" => find, "checked_at" => nil}]})

      assert [_domatia, %{checked_at: nil, made_by: "code"}] =
               Claims.list_for_species(ctx.species.id)

      claim = %{
        "source_id" => source_fixture().id,
        "species_id" => ctx.species.id,
        "kind" => "trait",
        "character_id" => ctx.domatia.id,
        "value_as_written" => "yes"
      }

      assert [%{table: "claims", field: "made_by", message: "can't be blank"}] =
               errors(%{"claims" => [claim]})

      assert [%{table: "claims", field: "made_by", message: "is invalid"}] =
               errors(%{"claims" => [Map.put(claim, "made_by", "someone")]})
    end

    test "a claim's character can't change once stored", ctx do
      n = System.unique_integer([:positive])
      apply!(claims_body(n, ctx))

      find = %{
        "source_id" => %{"$find" => %{"name" => "Flora #{n}"}},
        "species_id" => ctx.species.id,
        "character_id" => %{"$find" => %{"key" => ctx.bud_length.key}}
      }

      assert [%{table: "claims", field: "character_id", message: "can't be changed once stored"}] =
               errors(%{"claims" => [%{"$find" => find, "character_id" => ctx.domatia.id}]})
    end

    test "a value must fit its claim's character (the prepare hook)", ctx do
      claim = claim_fixture(species_id: ctx.species.id, character_id: ctx.bud_length.id)
      domatia = claim_fixture(species_id: ctx.species.id, character_id: ctx.domatia.id)

      body = %{
        "claim_values" => [
          %{"claim_id" => claim.id, "position" => 0, "kind" => "measure", "min" => 3},
          %{
            "claim_id" => domatia.id,
            "position" => 0,
            "kind" => "term",
            "term_id" => term_fixture().id
          }
        ]
      }

      assert [
               %{index: 0, field: "unit", message: "is required for a measure"},
               %{index: 1, field: "term_id", message: "is a term of another property"}
             ] = errors(body)
    end

    test "a claim's and a value's rules are record errors", ctx do
      claim = claim_fixture(species_id: ctx.species.id, character_id: ctx.bud_length.id)

      body = %{
        "claims" => [
          %{
            "source_id" => claim.source_id,
            "species_id" => ctx.species.id,
            "kind" => "trait",
            "value_as_written" => "x",
            "made_by" => "code"
          }
        ],
        "claim_values" => [
          %{
            "claim_id" => claim.id,
            "position" => 0,
            "kind" => "measure",
            "min" => 4,
            "max" => 3,
            "unit" => "mm"
          },
          %{
            "claim_id" => claim.id,
            "position" => 0,
            "kind" => "measure",
            "min" => 3,
            "unit" => "mm"
          },
          %{
            "claim_id" => claim.id,
            "position" => 0,
            "kind" => "measure",
            "min" => 3,
            "unit" => "mm"
          }
        ]
      }

      assert [
               %{table: "claim_values", index: 0, field: "min"},
               %{table: "claim_values", index: 2, field: "kind"},
               %{table: "claims", index: 0, field: "character_id"}
             ] = errors(body) |> Enum.sort_by(&{&1.table, &1.index, &1.field})

      assert Repo.aggregate(from(c in Claim, where: c.species_id == ^ctx.species.id), :count) == 1
    end
  end

  describe "sections" do
    setup do
      %{
        oak_compendium: oak_compendium_fixture(),
        species: species_fixture(),
        taxon: taxon_fixture()
      }
    end

    defp sections_body(n, ctx) do
      %{
        "import_id" => "sections-#{n}",
        "sections" => [
          %{
            "$ref" => "s:leaves",
            "source_id" => %{"$find" => %{"kind" => "oak_compendium"}},
            "species_id" => %{"$find" => %{"scientific_name" => ctx.species.scientific_name}},
            "kind" => "leaves",
            "text" => "Leaves 8–15 cm, lobes 5–7.\r\nSinuses deep.",
            "provenance" => "site_text_2026_11",
            "agent_text" => true,
            "external_key" => "site-2026-11:species:#{n}:leaves"
          },
          %{
            "$ref" => "s:overview",
            "source_id" => ctx.oak_compendium.id,
            "taxon_id" => %{"$find" => %{"level" => "subgenus", "name" => ctx.taxon.name}},
            "kind" => "overview",
            "text" => "An overview.",
            "provenance" => "site_text_2026_11",
            "external_key" => "site-2026-11:taxon:#{n}"
          }
        ]
      }
    end

    test "sections create with their kinds, and are already applied when re-sent", ctx do
      n = System.unique_integer([:positive])
      body = sections_body(n, ctx)
      {report, _digest} = dry_run!(body)

      assert report.summary == %{"sections" => %{create: 2, update: 0, unchanged: 0}}

      refute Sections.about?({:species, ctx.species.id})
      apply!(body)

      assert [
               %Section{
                 kind: "leaves",
                 text: "Leaves 8–15 cm, lobes 5–7.\nSinuses deep.",
                 agent_text: true
               }
             ] = Sections.list_for({:species, ctx.species.id})

      assert [%Section{kind: "overview"}] = Sections.list_for({:taxon, ctx.taxon.id})
      assert {:already_applied, _} = Import.dry_run(body, hash(body))
    end

    test "update by $find on their natural keys; the subject and key can't change", ctx do
      n = System.unique_integer([:positive])
      apply!(sections_body(n, ctx))
      key = "site-2026-11:species:#{n}:leaves"

      body = %{"sections" => [%{"$find" => %{"external_key" => key}, "agent_text" => false}]}
      apply!(body)

      assert [%Section{agent_text: false}] = Sections.list_for({:species, ctx.species.id})

      assert [%{table: "sections", field: "kind"}, %{field: "kind"}] =
               errors(%{
                 "sections" => [%{"$find" => %{"external_key" => key}, "kind" => "bark"}]
               })

      assert [%{table: "sections", field: "species_id"}, %{field: "species_id"}] =
               errors(%{
                 "sections" => [
                   %{"$find" => %{"external_key" => key}, "species_id" => species_fixture().id}
                 ]
               })
    end

    test "a new text moves the lock on, so a tab that loaded the old text can't save over it",
         ctx do
      n = System.unique_integer([:positive])
      apply!(sections_body(n, ctx))
      [loaded] = Sections.list_for({:species, ctx.species.id})
      find = %{"$find" => %{"external_key" => "site-2026-11:species:#{n}:leaves"}}

      apply!(%{"sections" => [Map.put(find, "agent_text", false)]})
      assert [%Section{lock_version: same}] = Sections.list_for({:species, ctx.species.id})
      assert same == loaded.lock_version

      {report, _digest} = dry_run!(%{"sections" => [Map.put(find, "text", "Imported.")]})
      # The report says so.
      assert [%{changes: %{"lock_version" => %{"from" => from, "to" => to}}}] = report.records
      assert {from, to} == {loaded.lock_version, loaded.lock_version + 1}

      apply!(%{"sections" => [Map.put(find, "text", "Imported.")]})

      assert {:error, :stale} =
               Sections.update_text(
                 editor_scope_fixture(),
                 loaded.id,
                 "Typed.",
                 loaded.lock_version
               )

      assert [%Section{text: "Imported."}] = Sections.list_for({:species, ctx.species.id})
    end

    test "a section's rules are record errors: one subject, Oak Compendium's only, a kind of its subject's",
         ctx do
      body = %{
        "sections" => [
          %{
            "source_id" => ctx.oak_compendium.id,
            "species_id" => ctx.species.id,
            "taxon_id" => ctx.taxon.id,
            "kind" => "overview",
            "provenance" => "typed"
          },
          %{
            "source_id" => source_fixture().id,
            "species_id" => ctx.species.id,
            "kind" => "notes",
            "provenance" => "typed"
          },
          %{
            "source_id" => ctx.oak_compendium.id,
            "species_id" => ctx.species.id,
            "kind" => "overview",
            "provenance" => "typed"
          },
          %{
            "source_id" => ctx.oak_compendium.id,
            "taxon_id" => ctx.taxon.id,
            "provenance" => "typed"
          }
        ]
      }

      assert [
               %{table: "sections", index: 0, field: "species_id"},
               %{table: "sections", index: 1, field: "source_id"},
               %{table: "sections", index: 2, field: "kind"},
               %{table: "sections", index: 3, field: "kind"}
             ] = errors(body) |> Enum.sort_by(&{&1.index, &1.field})

      # The lock is the workbench's: an import can't set it.
      locked = put_in(body, ["sections", Access.at(0), "lock_version"], 5)
      assert [%{field: "lock_version", message: "is not a field of sections"}] = errors(locked)
    end
  end

  describe "term merges" do
    setup do
      habitat = property_fixture()
      character = character_fixture(property_id: habitat.id)
      acidic = term_fixture(property_id: habitat.id, name: "acidic", position: 0)
      soil = term_fixture(property_id: habitat.id, name: "acidic soil", position: 1)
      claim = extracted_claim_fixture(character_id: character.id)
      claim_value_fixture(claim_id: claim.id, kind: "term", term_id: acidic.id)
      %{habitat: habitat, acidic: acidic, soil: soil, claim: claim}
    end

    defp merge_body(ctx, from, into) do
      term = fn name -> %{"$find" => %{"property_id" => ctx.habitat.id, "name" => name}} end
      %{"term_merges" => [%{"from_id" => term.(from), "into_id" => term.(into)}]}
    end

    test "a dry run reports what moves and keeps the term; the apply merges it", ctx do
      body = merge_body(ctx, "acidic", "acidic soil")
      {report, _digest} = dry_run!(body)

      assert report.summary == %{"term_merges" => %{merge: 1}}

      assert [
               %{
                 table: "term_merges",
                 action: "merge",
                 id: id,
                 changes: %{
                   "from" => %{"id" => from_id, "name" => "acidic"},
                   "into" => %{"id" => into_id, "name" => "acidic soil"},
                   "claim_values_moved" => 1,
                   "claim_values_merged" => 0,
                   "term_mappings_moved" => 0,
                   "narrower_terms_moved" => 0,
                   "wording_added" => true,
                   "definition_taken" => false
                 }
               }
             ] = report.records

      assert id == ctx.acidic.id and from_id == ctx.acidic.id and into_id == ctx.soil.id
      assert Vocabulary.get_term(ctx.acidic.id)

      apply!(body)
      assert Vocabulary.get_term(ctx.acidic.id) == nil
      assert [%{term_id: term_id}] = Claims.get_claim(ctx.claim.id).values
      assert term_id == ctx.soil.id
      assert ["acidic"] == wordings(ctx.soil)
    end

    defp wordings(term),
      do: Repo.all(from m in TermMapping, where: m.term_id == ^term.id, select: m.wording)

    test "merges chain in one body, each after the one before", ctx do
      wet = term_fixture(property_id: ctx.habitat.id, name: "wet soil", position: 2)
      body = merge_body(ctx, "acidic", "acidic soil")
      [chained] = merge_body(ctx, "acidic soil", "wet soil")["term_merges"]
      body = %{"term_merges" => body["term_merges"] ++ [chained]}

      assert %{summary: %{"term_merges" => %{merge: 2}}} = apply!(body)
      assert Vocabulary.get_term(ctx.acidic.id) == nil
      assert Vocabulary.get_term(ctx.soil.id) == nil
      assert [%{term_id: term_id}] = Claims.get_claim(ctx.claim.id).values
      assert term_id == wet.id
      assert ["acidic", "acidic soil"] == Enum.sort(wordings(wet))
    end

    test "a merge into a term an earlier merge deleted fails, and nothing is written", ctx do
      clay = term_fixture(property_id: ctx.habitat.id, name: "clay", position: 2)
      [first] = merge_body(ctx, "acidic", "acidic soil")["term_merges"]
      [second] = merge_body(ctx, "clay", "acidic")["term_merges"]
      body = %{"term_merges" => [first, second]}

      assert [%{table: "term_merges", index: 1, field: "into_id", message: message}] =
               errors(body)

      assert message =~ "matches no terms record"

      assert {:error, [_]} = Import.apply(body, hash(body), :crypto.hash(:sha256, "any"))
      assert Vocabulary.get_term(ctx.acidic.id) && Vocabulary.get_term(clay.id)
      assert [] == wordings(ctx.soil)
    end

    test "a merge into a term made in the same body applies as its dry run showed", ctx do
      body = %{
        "terms" => [
          %{
            "$ref" => "neutral",
            "property_id" => ctx.habitat.id,
            "name" => "neutral",
            "position" => 2
          }
        ],
        "term_merges" => [
          %{
            "from_id" => %{"$find" => %{"property_id" => ctx.habitat.id, "name" => "acidic"}},
            "into_id" => %{"$ref" => "neutral"}
          }
        ]
      }

      {dry, _digest} = dry_run!(body)
      assert [_term, %{changes: %{"into" => %{"id" => %{"$ref" => "neutral"}}}}] = dry.records

      applied = apply!(body)
      assert [%{id: neutral_id}, %{action: "merge"}] = applied.records
      assert [%{term_id: ^neutral_id}] = Claims.get_claim(ctx.claim.id).values
    end

    test "a merge in a body that fails elsewhere writes nothing", ctx do
      body =
        merge_body(ctx, "acidic", "acidic soil")
        |> Map.put("terms", [%{"property_id" => ctx.habitat.id, "position" => 5}])

      assert [%{table: "terms", field: "name"}] = errors(body)
      assert {:error, [_]} = Import.apply(body, hash(body), :crypto.hash(:sha256, "any"))
      assert Vocabulary.get_term(ctx.acidic.id)
      assert [%{term_id: term_id}] = Claims.get_claim(ctx.claim.id).values
      assert term_id == ctx.acidic.id
      assert [] == wordings(ctx.soil)
    end

    test "is refused into itself, across properties, or as an update of a row", ctx do
      assert [%{table: "term_merges", message: "a term can't be merged into itself"}] =
               errors(merge_body(ctx, "acidic", "acidic"))

      other = term_fixture(property_id: property_fixture().id, name: "acidic soil")
      across = %{"term_merges" => [%{"from_id" => ctx.acidic.id, "into_id" => other.id}]}

      assert [%{message: "acidic and acidic soil are terms of different properties"}] =
               errors(across)

      as_update = %{"term_merges" => [%{"id" => 1, "from_id" => 1, "into_id" => 2}]}

      assert [%{message: "a merge updates no row: give from_id and into_id alone"}] =
               errors(as_update)

      assert Vocabulary.get_term(ctx.acidic.id)
    end
  end

  describe "deletes" do
    setup do
      habitat = property_fixture(name: "habitat #{System.unique_integer([:positive])}")
      part = part_fixture()
      character = character_fixture(part_id: part.id, property_id: habitat.id, label: "habitat")
      wet = term_fixture(property_id: habitat.id, name: "wet", position: 0)
      dry = term_fixture(property_id: habitat.id, name: "dry", position: 1)
      %{habitat: habitat, part: part, character: character, wet: wet, dry: dry}
    end

    defp term_find(ctx, name),
      do: %{"$find" => %{"property_id" => ctx.habitat.id, "name" => name}}

    defp property_gone?(property), do: Repo.get(Property, property.id) == nil

    defp mapping_fixture(ctx, wording, term) do
      {:ok, mapping} =
        Vocabulary.create_term_mapping(%{
          property_id: ctx.habitat.id,
          wording: wording,
          term_id: term.id
        })

      mapping
    end

    test "a dry run reports each delete and writes nothing; the apply deletes", ctx do
      body = %{
        "term_deletes" => [
          %{"term_id" => term_find(ctx, "wet")},
          %{"term_id" => ctx.dry.id}
        ],
        "character_deletes" => [
          %{"character_id" => %{"$find" => %{"key" => ctx.character.key}}}
        ],
        "property_deletes" => [%{"property_id" => %{"$find" => %{"name" => ctx.habitat.name}}}]
      }

      {report, _digest} = dry_run!(body)

      assert report.summary == %{
               "term_deletes" => %{delete: 2},
               "character_deletes" => %{delete: 1},
               "property_deletes" => %{delete: 1}
             }

      habitat = ctx.habitat.name
      key = ctx.character.key

      assert [
               %{
                 table: "term_deletes",
                 index: 0,
                 action: "delete",
                 id: wet_id,
                 changes: %{"property" => ^habitat, "name" => "wet"}
               },
               %{
                 table: "term_deletes",
                 index: 1,
                 id: dry_id,
                 changes: %{"name" => "dry", "term_mappings_deleted" => 0, "wordings" => []}
               },
               %{
                 table: "character_deletes",
                 action: "delete",
                 id: character_id,
                 changes: %{"key" => ^key, "label" => "habitat"}
               },
               %{
                 table: "property_deletes",
                 action: "delete",
                 id: property_id,
                 changes: %{"name" => ^habitat}
               }
             ] = report.records

      assert {wet_id, dry_id} == {ctx.wet.id, ctx.dry.id}
      assert {character_id, property_id} == {ctx.character.id, ctx.habitat.id}
      assert Vocabulary.get_term(ctx.wet.id) && Vocabulary.get_character(ctx.character.id)
      refute property_gone?(ctx.habitat)

      assert %{summary: %{"property_deletes" => %{delete: 1}}} = apply!(body)
      refute Vocabulary.get_term(ctx.wet.id) || Vocabulary.get_term(ctx.dry.id)
      refute Vocabulary.get_character(ctx.character.id)
      assert property_gone?(ctx.habitat)
    end

    test "a term is refused while claim values or narrower terms use it", ctx do
      claim = extracted_claim_fixture(character_id: ctx.character.id)
      claim_value_fixture(claim_id: claim.id, kind: "term", term_id: ctx.wet.id)
      damp = mapping_fixture(ctx, "damp", ctx.wet)

      term_fixture(property_id: ctx.habitat.id, name: "boggy", broader_id: ctx.wet.id)
      body = %{"term_deletes" => [%{"term_id" => ctx.wet.id}, %{"term_id" => ctx.dry.id}]}

      assert [
               %{
                 table: "term_deletes",
                 index: 0,
                 field: nil,
                 message: "wet is still used by 1 claim value and 1 narrower term"
               }
             ] = errors(body)

      assert {:error, [_]} = Import.apply(body, hash(body), :crypto.hash(:sha256, "any"))
      assert Vocabulary.get_term(ctx.wet.id) && Vocabulary.get_term(ctx.dry.id)
      assert Repo.get(TermMapping, damp.id)
    end

    test "a term's mappings are deleted with it, and reported", ctx do
      ids = Enum.map(["soggy", "Damp", "moist"], &mapping_fixture(ctx, &1, ctx.wet).id)
      kept = mapping_fixture(ctx, "parched", ctx.dry)
      body = %{"term_deletes" => [%{"term_id" => ctx.wet.id}]}

      {report, _digest} = dry_run!(body)

      assert [
               %{
                 table: "term_deletes",
                 action: "delete",
                 changes: %{
                   "name" => "wet",
                   "term_mappings_deleted" => 3,
                   "wordings" => ["Damp", "moist", "soggy"]
                 }
               }
             ] = report.records

      assert Enum.all?(ids, &Repo.get(TermMapping, &1))

      apply!(body)
      refute Vocabulary.get_term(ctx.wet.id)
      refute Enum.any?(ids, &Repo.get(TermMapping, &1))
      assert Repo.get(TermMapping, kept.id)
    end

    test "a mapping re-pointed earlier in the body is kept", ctx do
      damp = mapping_fixture(ctx, "damp", ctx.wet)
      soggy = mapping_fixture(ctx, "soggy", ctx.wet)

      body = %{
        "term_mappings" => [%{"id" => damp.id, "term_id" => ctx.dry.id}],
        "term_deletes" => [%{"term_id" => ctx.wet.id}]
      }

      {report, _digest} = dry_run!(body)

      assert %{changes: %{"term_mappings_deleted" => 1, "wordings" => ["soggy"]}} =
               Enum.find(report.records, &(&1.table == "term_deletes"))

      apply!(body)
      refute Vocabulary.get_term(ctx.wet.id)
      assert %TermMapping{term_id: dry_id} = Repo.get(TermMapping, damp.id)
      assert dry_id == ctx.dry.id
      refute Repo.get(TermMapping, soggy.id)
    end

    test "a narrower term deleted earlier in the body no longer counts", ctx do
      term_fixture(property_id: ctx.habitat.id, name: "boggy", broader_id: ctx.wet.id)
      broader_first = %{"term_deletes" => [%{"term_id" => ctx.wet.id}]}

      assert [%{message: "wet is still used by 1 narrower term"}] = errors(broader_first)

      narrower_first = %{
        "term_deletes" => [
          %{"term_id" => term_find(ctx, "boggy")},
          %{"term_id" => ctx.wet.id}
        ]
      }

      assert %{summary: %{"term_deletes" => %{delete: 2}}} = apply!(narrower_first)
      refute Vocabulary.get_term(ctx.wet.id)
    end

    test "a character is refused while claims, material or source text fields use it", ctx do
      claim_fixture(species_id: species_fixture().id, character_id: ctx.character.id)

      material_link_fixture(
        species_id: species_fixture().id,
        character_id: ctx.character.id
      )

      plant = part_fixture(key: "plant", name: "plant")
      habit = character_fixture(part_id: plant.id, key: "plant.growth-form")

      body = %{
        "character_deletes" => [
          %{"character_id" => ctx.character.id},
          %{"character_id" => %{"$find" => %{"key" => "plant.growth-form"}}}
        ]
      }

      key = ctx.character.key
      expected = "#{key} is still used by 1 claim and 1 material link"

      assert [
               %{table: "character_deletes", index: 0, message: ^expected},
               %{
                 index: 1,
                 message: "plant.growth-form is still used by the sources' growth habit text"
               }
             ] = errors(body)

      assert Vocabulary.get_character(ctx.character.id) && Vocabulary.get_character(habit.id)
    end

    test "a property is refused while characters or terms are on it", ctx do
      body = %{"property_deletes" => [%{"property_id" => ctx.habitat.id}]}

      assert [
               %{
                 table: "property_deletes",
                 message: message
               }
             ] = errors(body)

      assert message == "#{ctx.habitat.name} is still used by 1 character and 2 terms"
      refute property_gone?(ctx.habitat)
    end

    test "a refused delete fails the body, and nothing is written", ctx do
      body = %{
        "term_deletes" => [%{"term_id" => ctx.wet.id}, %{"term_id" => ctx.dry.id}],
        "property_deletes" => [%{"property_id" => ctx.habitat.id}]
      }

      assert [%{table: "property_deletes", message: message}] = errors(body)
      assert message =~ "is still used by 1 character"
      assert Vocabulary.get_term(ctx.wet.id) && Vocabulary.get_term(ctx.dry.id)
    end

    test "an apply after the row changed is refused", ctx do
      body = %{"term_deletes" => [%{"term_id" => ctx.wet.id}]}
      {_report, digest} = dry_run!(body)

      apply!(%{"terms" => [%{"id" => ctx.wet.id, "name" => "soggy"}]})

      assert Import.apply(body, hash(body), digest) == {:error, :plan_changed}
      assert Vocabulary.get_term(ctx.wet.id)
    end

    test "a delete names its row alone, once", ctx do
      as_update = %{"term_deletes" => [%{"id" => ctx.wet.id, "term_id" => ctx.wet.id}]}

      assert [%{message: "a delete updates no row: give term_id alone"}] = errors(as_update)

      twice = %{"term_deletes" => [%{"term_id" => ctx.wet.id}, %{"term_id" => ctx.wet.id}]}
      id = ctx.wet.id

      assert [%{index: 1, field: "term_id", message: message}] = errors(twice)
      assert message == "no terms record has id #{id}"

      missing = %{"property_deletes" => [%{"property_id" => %{"$find" => %{"name" => "none"}}}]}

      assert [%{field: "property_id", message: "$find matches no properties record"}] =
               errors(missing)
    end
  end

  describe "material deletes" do
    setup do
      species = species_fixture()
      material = material_fixture(kind: "id_remark", text: "A private remark.")
      link = material_link_fixture(material_id: material.id, species_id: species.id)
      %{species: species, material: material, link: link}
    end

    defp material_find(material), do: %{"$find" => %{"external_key" => material.external_key}}

    test "a dry run names the material by its key and kind, never its text; the apply deletes it with its links",
         ctx do
      other = material_fixture()

      body = %{
        "material_deletes" => [
          %{"material_id" => material_find(ctx.material)},
          %{"material_id" => other.id}
        ]
      }

      assert Import.private_tables(body) == ["material_deletes"]

      {report, _digest} = dry_run!(body)
      assert report.summary == %{"material_deletes" => %{delete: 2}}
      key = ctx.material.external_key

      assert [
               %{
                 table: "material_deletes",
                 action: "delete",
                 id: id,
                 changes: %{"external_key" => ^key, "kind" => "id_remark"} = changes
               },
               %{table: "material_deletes", index: 1}
             ] = report.records

      assert id == ctx.material.id
      assert map_size(changes) == 2
      refute inspect(report) =~ "A private remark."
      assert Materials.get_material(ctx.material.id)

      apply!(body)
      refute Materials.get_material(ctx.material.id) || Materials.get_material(other.id)
      refute Repo.get(Link, ctx.link.id)
    end

    test "an original's duplicates stand alone once it is deleted", ctx do
      duplicate = material_fixture(duplicate_of_id: ctx.material.id)

      apply!(%{"material_deletes" => [%{"material_id" => ctx.material.id}]})

      assert %Material{duplicate_of_id: nil} = stored = Materials.get_material(duplicate.id)

      assert stored
             |> Material.changeset(%{})
             |> Materials.validate_duplicate_of()
             |> Map.get(:valid?)
    end

    test "is refused while a claim or section cites it, naming what does", ctx do
      citation_fixture(material_id: ctx.material.id)
      citation_fixture(material_id: ctx.material.id)
      body = %{"material_deletes" => [%{"material_id" => ctx.material.id}]}

      assert [%{table: "material_deletes", index: 0, message: message}] = errors(body)
      assert message == "#{ctx.material.external_key} is still cited by 2 claims"
      assert Materials.get_material(ctx.material.id)
      assert Repo.get(Link, ctx.link.id)
    end

    test "names its material alone, once", ctx do
      twice = %{
        "material_deletes" => [
          %{"material_id" => ctx.material.id},
          %{"material_id" => ctx.material.id}
        ]
      }

      assert [%{index: 1, field: "material_id", message: message}] = errors(twice)
      assert message == "no materials record has id #{ctx.material.id}"

      missing = %{
        "material_deletes" => [%{"material_id" => %{"$find" => %{"external_key" => "none"}}}]
      }

      assert [%{field: "material_id", message: "$find matches no materials record"}] =
               errors(missing)
    end
  end
end
