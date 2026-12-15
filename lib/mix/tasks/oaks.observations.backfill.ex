defmodule Mix.Tasks.Oaks.Observations.Backfill do
  @moduledoc """
  Builds the import bodies that store the iNat observations behind Jeff's
  material, for production's import endpoint, and dry-runs them here.

      mix oaks.observations.backfill --out DIR [--import-id NAME]

  Run it against a fresh, migrated copy of production (`make download-db`,
  then `mix ecto.migrate`). It fetches every observation number Jeff's
  material holds from iNat, once, builds the bodies
  (`Oaks.Observations.Build`) and writes each to `DIR/<import_id>.json`,
  the exact bytes to send, under the import's 8 MB. It then dry-runs each
  against the local database, writing nothing, and writes the report to
  `DIR/report.txt` as well as printing it: the observations to create, how
  they were placed, the unplaced ones with iNat's taxon, the new materials,
  what iNat no longer has, what was left out, and each body's size and
  dry-run summary.

  It keeps only oaks: an observation whose iNat taxon is neither *Quercus*,
  within it, nor above it (a gall, an insect, a hickory) is left out, and
  Jeff's material on it is deleted, by a body of its own,
  `DIR/<import_id>-deletes.json`, dry-run too, with `DIR/deletes.txt`
  listing each material for Jeff to skim. And it stores only Jeff's words
  written after the latest day of his stored iNat material: the older
  ones not stored were left out on purpose.

  `--import-id` names the bodies, numbered from 1
  (`observations-backfill-<today>`). `--max-bytes` sets the largest body.
  """
  use Mix.Task

  require Logger

  alias Oaks.INaturalist
  alias Oaks.Materials
  alias Oaks.Observations.{Build, Load}

  @shortdoc "Builds and dry-runs the observations backfill's import bodies"

  @impl Mix.Task
  def run(args) do
    {opts, _rest} =
      OptionParser.parse!(args, strict: [out: :string, import_id: :string, max_bytes: :integer])

    out = opts[:out] || Mix.raise("Give the directory to write the bodies to: --out DIR")
    File.mkdir_p!(out)

    Mix.Task.run("app.config")
    # Not every query of thousands of observations.
    if Logger.compare_levels(Logger.level(), :info) == :lt, do: Logger.configure(level: :info)
    {:ok, _apps} = Application.ensure_all_started(:req)
    start_pacer()

    {:ok, {report, refused}, _apps} =
      Ecto.Migrator.with_repo(Oaks.Repo, fn _repo -> backfill(out, opts) end)

    File.write!(Path.join(out, "report.txt"), report)
    Mix.shell().info(report)

    if refused > 0, do: Mix.raise("The dry run refused #{refused} of the bodies: see the report")
  end

  defp start_pacer do
    case INaturalist.Pacer.start_link() do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
    end
  end

  defp backfill(out, opts) do
    inat_ids = Materials.list_inat_observation_ids()

    page =
      case INaturalist.fetch_observations(inat_ids) do
        {:ok, page} -> page
        {:error, reason} -> Mix.raise("iNaturalist's fetch failed: #{inspect(reason)}")
      end

    import_id = opts[:import_id] || "observations-backfill-#{Date.utc_today()}"
    written_after = Materials.latest_inat_written_on()

    build =
      Build.build(page,
        import_id: import_id,
        max_bytes: opts[:max_bytes] || 7_500_000,
        oaks_only: true,
        written_after: written_after
      )

    to_delete = materials_on(build.left_out)

    deletes =
      if to_delete == [],
        do: [],
        else: [Build.deletes_body(to_delete, import_id <> "-deletes")]

    bodies =
      Enum.map(build.bodies ++ deletes, fn body ->
        path = Path.join(out, body.import_id <> ".json")
        File.write!(path, body.json)
        {body, path, Load.dry_run(body)}
      end)

    File.write!(Path.join(out, "deletes.txt"), deletes_list(to_delete, build.left_out))

    refused = Enum.count(bodies, fn {_body, _path, result} -> not match?({:ok, _, _}, result) end)
    {report(length(inat_ids), written_after, build, to_delete, bodies), refused}
  end

  defp materials_on(left_out) do
    left_out
    |> Enum.map(& &1.inat_id)
    |> Materials.list_for_observations()
    |> Enum.sort_by(&{&1.inat_observation_id, &1.id})
  end

  # One line a material, its observation's taxon first: what Jeff skims
  # before the deletes go.
  defp deletes_list(materials, left_out) do
    taxa = Map.new(left_out, &{&1.inat_id, &1})

    Enum.map(materials, fn material ->
      taxon = taxa[material.inat_observation_id]

      [
        "#{material.inat_observation_id}\t#{taxon.taxon_name || "(no taxon)"} (#{taxon.taxon_rank})",
        "\t#{material.external_key}\t#{material.kind}\t#{material.triage_state}",
        "\t#{if material.set_aside, do: "set aside", else: "-"}\t",
        material.text |> String.replace(~r/\s+/, " ") |> String.trim() |> String.slice(0, 80),
        "\n"
      ]
    end)
  end

  # -- The report --

  defp report(asked, written_after, build, to_delete, bodies) do
    created = Enum.filter(build.observations, &(&1.action == :create))
    placed_by = Enum.frequencies_by(created, & &1.placed_by)
    keys = Enum.flat_map(build.observations, & &1.materials)
    comments = Enum.count(keys, &String.starts_with?(&1, "c"))
    unplaced = Enum.filter(created, &(&1.placed_by == :none))

    [
      "Observations backfill\n\n",
      "Observation numbers in Jeff's material: #{asked}\n",
      "Fetched from iNat: #{length(build.observations) + length(build.left_out)}\n",
      "Left out, of no oak: #{length(build.left_out)}\n",
      left_out_report(build.left_out),
      "Missing from iNat (deleted, or kept from the public), left alone: ",
      "#{length(build.missing)}\n",
      Enum.map(build.missing, &"  #{&1}\n"),
      "\nObservations to create: #{length(created)}\n",
      "  placed by their material's about links: #{placed_by[:comments] || 0}\n",
      "  placed by iNat's taxon: #{placed_by[:inat] || 0}\n",
      "  unplaced, for Jeff to place: #{placed_by[:none] || 0}\n",
      "Observations to refresh: #{Enum.count(build.observations, &(&1.action == :update))}\n",
      "Set aside, not refreshed: #{Enum.count(build.observations, &(&1.action == :set_aside))}\n",
      "New materials: #{length(keys)} (#{comments} comments, ",
      "#{length(keys) - comments} identification remarks), ",
      "written after #{written_after || "any day"}\n",
      deletes_report(to_delete),
      "\nUnplaced (iNat number, iNat's taxon):\n",
      Enum.map(unplaced, &"  #{&1.inat_id}  #{&1.inat_taxon_name || "(none)"}\n"),
      "\nBodies:\n",
      Enum.map(bodies, &body_report/1)
    ]
    |> IO.iodata_to_binary()
  end

  # By the kind of taxon iNat files each under (Insecta, Fungi, Plantae...).
  defp left_out_report(left_out) do
    left_out
    |> Enum.frequencies_by(&(&1.iconic_taxon_name || "(none)"))
    |> Enum.sort_by(fn {kind, n} -> {-n, kind} end)
    |> Enum.map(fn {kind, n} -> "  #{kind}: #{n}\n" end)
  end

  defp deletes_report(materials) do
    placed = fn material ->
      Enum.any?(material.links, &(&1.character_id || &1.part_id))
    end

    [
      "Materials to delete, on the observations left out: #{length(materials)} ",
      "(#{Enum.count(materials, &(&1.triage_state == "triaged"))} triaged, ",
      "#{Enum.count(materials, & &1.set_aside)} set aside, ",
      "#{Enum.count(materials, placed)} placed at a trait or part)\n"
    ]
  end

  defp body_report({body, path, result}) do
    sha256 = :crypto.hash(:sha256, body.json) |> Base.encode16(case: :lower)

    [
      "  #{Path.basename(path)}: #{byte_size(body.json)} bytes, ",
      "#{length(body.inat_ids)} observations, sha256 #{sha256}\n",
      dry_run_report(result)
    ]
  end

  defp dry_run_report({:ok, report, _digest}) do
    counts =
      for {table, counts} <- Enum.sort(report.summary) do
        "#{table} " <>
          Enum.map_join(Enum.sort(counts), ", ", fn {action, n} -> "#{n} #{action}" end)
      end

    "    dry run: #{Enum.join(counts, "; ")}\n"
  end

  defp dry_run_report({:already_applied, applied}),
    do: "    dry run: already applied (#{applied.import_id})\n"

  defp dry_run_report({:error, errors}) when is_list(errors) do
    [
      "    dry run refused, #{length(errors)} errors:\n",
      Enum.map(errors, fn error ->
        "      #{error.table}[#{error.index}] #{error.field}: #{error.message}\n"
      end)
    ]
  end

  defp dry_run_report({:error, reason}), do: "    dry run refused: #{inspect(reason)}\n"
end
