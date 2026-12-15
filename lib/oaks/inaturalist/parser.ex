defmodule Oaks.INaturalist.Parser do
  @moduledoc """
  Reads iNaturalist's API JSON into `Oaks.INaturalist`'s structs. It takes
  what it can: a field missing, or of the wrong type, is nil (or an empty
  list), and an entry of a list without its ID is skipped. Only an
  observation without an ID is refused.
  """

  alias Oaks.INaturalist

  alias Oaks.INaturalist.{
    Annotation,
    Comment,
    Identification,
    Observation,
    ObservationField,
    Photo
  }

  alias Oaks.Licenses

  @doc """
  An observation from the API's JSON for it, its annotations labelled from
  `terms` (`Oaks.INaturalist.fetch_annotation_terms/0`; nil leaves them
  unlabelled).
  """
  @spec observation(term(), Annotation.terms() | nil) ::
          {:ok, Observation.t()} | {:error, :invalid_response}
  def observation(%{"id" => id} = raw, terms) when is_integer(id) and id > 0 do
    {latitude, longitude} = coordinates(raw["location"])
    user = map(raw["user"])
    taxon = map(raw["taxon"])

    {:ok,
     %Observation{
       id: id,
       uuid: string(raw["uuid"]),
       url: "https://www.inaturalist.org/observations/#{id}",
       observed_on: date(raw["observed_on"]),
       created_at: datetime(raw["created_at"]),
       updated_at: datetime(raw["updated_at"]),
       latitude: latitude,
       longitude: longitude,
       positional_accuracy: integer(raw["positional_accuracy"]),
       public_positional_accuracy: integer(raw["public_positional_accuracy"]),
       obscured: boolean(raw["obscured"]),
       geoprivacy: string(raw["geoprivacy"]),
       taxon_geoprivacy: string(raw["taxon_geoprivacy"]),
       place_guess: text(raw["place_guess"]),
       observer_id: integer(user["id"]),
       observer_login: string(user["login"]),
       observer_name: text(user["name"]),
       quality_grade: string(raw["quality_grade"]),
       taxon_id: integer(taxon["id"]),
       taxon_name: string(taxon["name"]),
       taxon_rank: string(taxon["rank"]),
       taxon_ancestor_ids: ancestry(taxon),
       iconic_taxon_name: string(taxon["iconic_taxon_name"]),
       community_taxon_id: integer(raw["community_taxon_id"]),
       description: text(raw["description"]),
       photos: entries(raw["photos"], &photo/1),
       annotations: entries(raw["annotations"], &annotation(&1, terms || %{})),
       fields: entries(raw["ofvs"], &field/1),
       comments: entries(raw["comments"], &comment/1),
       identifications: entries(raw["identifications"], &identification/1)
     }}
  end

  def observation(_raw, _terms), do: {:error, :invalid_response}

  @doc "iNat's controlled terms (`/v1/controlled_terms`), as annotation labels."
  @spec annotation_terms(term()) :: {:ok, Annotation.terms()} | {:error, :invalid_response}
  def annotation_terms(%{"results" => results}) when is_list(results) do
    {:ok,
     Map.new(
       for %{"id" => id, "label" => label} = attribute <- results,
           is_integer(id) and is_binary(label) do
         values =
           for %{"id" => value_id, "label" => value} <- list(attribute["values"]),
               is_integer(value_id) and is_binary(value),
               into: %{},
               do: {value_id, value}

         {id, %{label: label, values: values}}
       end
     )}
  end

  def annotation_terms(_json), do: {:error, :invalid_response}

  defp photo(%{"id" => id} = raw) when is_integer(id) do
    url = string(raw["url"])
    code = string(raw["license_code"])
    license = INaturalist.map_license(code)

    %Photo{
      id: id,
      square_url: photo_size_url(url, "square"),
      small_url: photo_size_url(url, "small"),
      thumbnail_url: photo_size_url(url, "medium"),
      large_url: photo_size_url(url, "large"),
      original_url: photo_size_url(url, "original"),
      license_code: code,
      mapped_license: license,
      attribution: text(raw["attribution"]),
      needs_permission?: Licenses.needs_permission?(license),
      unrecognized_license?: INaturalist.unrecognized_license?(code)
    }
  end

  defp photo(_raw), do: nil

  # The API gives each photo's "square" URL; other sizes swap the name.
  defp photo_size_url(url, size) when is_binary(url) do
    String.replace(url, ~r{/square\.(jpe?g|png|webp)(?=\?|\z)}i, "/#{size}.\\1")
  end

  defp photo_size_url(_url, _size), do: nil

  defp annotation(
         %{"controlled_attribute_id" => attribute_id, "controlled_value_id" => value_id} = raw,
         terms
       )
       when is_integer(attribute_id) and is_integer(value_id) do
    attribute = Map.get(terms, attribute_id, %{label: nil, values: %{}})

    %Annotation{
      attribute_id: attribute_id,
      attribute: attribute.label,
      value_id: value_id,
      value: Map.get(attribute.values, value_id),
      vote_score: integer(raw["vote_score"])
    }
  end

  defp annotation(_raw, _terms), do: nil

  defp field(%{"name" => name} = raw) when is_binary(name) do
    %ObservationField{
      name: name,
      datatype: string(raw["datatype"]),
      value: field_value(raw["value"]),
      taxon_name: string(map(raw["taxon"])["name"])
    }
  end

  defp field(_raw), do: nil

  defp field_value(value) when is_binary(value), do: value
  defp field_value(value) when is_number(value), do: to_string(value)
  defp field_value(_value), do: nil

  defp comment(%{"id" => id} = raw) when is_integer(id) do
    struct!(Comment, [id: id] ++ remark(raw))
  end

  defp comment(_raw), do: nil

  defp identification(%{"id" => id} = raw) when is_integer(id) do
    taxon = map(raw["taxon"])

    struct!(
      Identification,
      [
        id: id,
        taxon_id: integer(taxon["id"]) || integer(raw["taxon_id"]),
        taxon_name: string(taxon["name"]),
        taxon_rank: string(taxon["rank"]),
        category: string(raw["category"]),
        current: raw["current"] == true
      ] ++ remark(raw)
    )
  end

  defp identification(_raw), do: nil

  # What a comment and an identification share.
  defp remark(raw) do
    user = map(raw["user"])

    [
      uuid: string(raw["uuid"]),
      body: text(raw["body"]),
      created_at: datetime(raw["created_at"]),
      user_id: integer(user["id"]),
      user_login: string(user["login"]),
      hidden: raw["hidden"] == true
    ]
  end

  # A taxon's ancestors from the root, as `ancestor_ids` or the older
  # "48460/47126/..." `ancestry`, ending with the taxon itself.
  defp ancestry(%{"id" => id} = taxon) when is_integer(id) do
    ids =
      case taxon do
        %{"ancestor_ids" => ids} when is_list(ids) -> Enum.filter(ids, &is_integer/1)
        %{"ancestry" => ancestry} when is_binary(ancestry) -> ancestry_ids(ancestry)
        _none -> []
      end

    if List.last(ids) == id, do: ids, else: ids ++ [id]
  end

  defp ancestry(_taxon), do: []

  defp ancestry_ids(ancestry) do
    for part <- String.split(ancestry, "/"), {id, ""} <- [Integer.parse(part)], do: id
  end

  # iNat gives a point as "latitude,longitude".
  defp coordinates(location) when is_binary(location) do
    with [lat, lng] <- String.split(location, ","),
         {lat, ""} <- Float.parse(String.trim(lat)),
         {lng, ""} <- Float.parse(String.trim(lng)),
         true <- abs(lat) <= 90 and abs(lng) <= 180 do
      {lat, lng}
    else
      _ -> {nil, nil}
    end
  end

  defp coordinates(_location), do: {nil, nil}

  defp date(text) when is_binary(text) do
    case Date.from_iso8601(String.slice(text, 0, 10)) do
      {:ok, date} -> date
      {:error, _} -> nil
    end
  end

  defp date(_text), do: nil

  defp datetime(text) when is_binary(text) do
    case DateTime.from_iso8601(text) do
      {:ok, datetime, _offset} -> datetime
      {:error, _} -> nil
    end
  end

  defp datetime(_text), do: nil

  defp entries(list, parse), do: list |> list() |> Enum.map(parse) |> Enum.reject(&is_nil/1)

  defp list(list) when is_list(list), do: list
  defp list(_value), do: []

  defp map(map) when is_map(map), do: map
  defp map(_value), do: %{}

  defp integer(n) when is_integer(n), do: n
  defp integer(n) when is_float(n), do: round(n)
  defp integer(_n), do: nil

  defp boolean(b) when is_boolean(b), do: b
  defp boolean(_b), do: nil

  defp string(s) when is_binary(s) and s != "", do: s
  defp string(_s), do: nil

  # Free text: blank is no text.
  defp text(s) when is_binary(s), do: if(String.trim(s) == "", do: nil, else: s)
  defp text(_s), do: nil
end
