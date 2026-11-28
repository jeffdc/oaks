defmodule Oaks.Repo.Migrations.RewriteLinks do
  @moduledoc """
  Rewrites the two link columns in place to one shape: `{name, url, source}`,
  with `source` optional. A species link loses its dead `logo`, and a taxon
  link's `label` becomes `name`. An empty string (or an empty list) becomes
  NULL. Every link must have a non-empty name and an `http://` or `https://`
  URL; anything else raises, so a rehearsal fails rather than shipping a
  link the app can't cast.

  The checks read this database only, so they hold on the empty test
  database too.
  """
  use Ecto.Migration

  def up do
    rewrite!("species", "external_links", "name")
    rewrite!("taxa", "links", "label")
    check!()
  end

  def down do
    raise Ecto.MigrationError, "the links rewrite can't be rolled back"
  end

  defp rewrite!(table, column, name_key) do
    %{rows: rows} = repo().query!("SELECT id, #{column} FROM #{table} ORDER BY id")

    for [id, raw] <- rows do
      rewritten = rewrite_column(raw, name_key, "#{table} #{id} #{column}")

      if rewritten != raw do
        repo().query!("UPDATE #{table} SET #{column} = ?2 WHERE id = ?1", [id, rewritten])
      end
    end
  end

  defp rewrite_column(nil, _name_key, _where), do: nil
  defp rewrite_column("", _name_key, _where), do: nil

  defp rewrite_column(raw, name_key, where) when is_binary(raw) do
    list =
      case Jason.decode(raw) do
        {:ok, list} when is_list(list) -> list
        _ -> raise "#{where}: not a JSON array"
      end

    case Enum.map(list, &link(&1, name_key, where)) do
      [] -> nil
      links -> Jason.encode!(links)
    end
  end

  defp link(entry, name_key, where) when is_map(entry) do
    # A taxon's `label` becomes `name`; a species link already has `name`.
    name = entry[name_key]
    url = entry["url"]
    source = entry["source"]

    unless is_binary(name) and String.trim(name) != "" do
      raise "#{where}: a link has no #{name_key} (#{inspect(entry)})"
    end

    unless is_binary(url) and String.trim(url) != "" do
      raise "#{where}: the link #{inspect(name)} has no url"
    end

    unless http_url?(url) do
      raise "#{where}: the link #{inspect(name)} has a url that is not http(s): #{inspect(url)}"
    end

    %{
      "name" => name,
      "url" => url,
      "source" => if(is_binary(source) and String.trim(source) != "", do: source)
    }
  end

  defp link(entry, _name_key, where) do
    raise "#{where}: #{inspect(entry)} is not a link object"
  end

  defp http_url?(url) do
    case URI.parse(url) do
      %URI{scheme: scheme, host: host}
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        true

      _ ->
        false
    end
  end

  defp check! do
    check_links!("species", "external_links", "name")
    check_links!("taxa", "links", "name")
  end

  defp check_links!(table, column, name_key) do
    %{rows: rows} = repo().query!("SELECT id, #{column} FROM #{table} ORDER BY id")

    for [id, raw] <- rows, is_binary(raw) do
      links = Jason.decode!(raw)

      unless is_list(links) do
        raise "#{table} #{id} #{column}: not a list"
      end

      for link <- links do
        unless is_map(link) and is_binary(link[name_key]) and is_binary(link["url"]) and
                 http_url?(link["url"]) do
          raise "#{table} #{id} #{column}: #{inspect(link)} is not a valid link"
        end

        if Map.has_key?(link, "logo") do
          raise "#{table} #{id} #{column}: a link still has a logo"
        end
      end
    end
  end
end
