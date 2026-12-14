defmodule Oaks.Observations.Build do
  @moduledoc """
  What one fetch from iNat found (`Oaks.INaturalist.Page`), against what is
  stored, as import bodies (`Oaks.Import`; docs/import.md). It reads and
  never writes: a load applies the bodies in the app
  (`Oaks.Observations.Load`), and the backfill writes them to files for
  production (`mix oaks.observations.backfill`).

  - **An observation not stored** is created with what iNat gives, placed
    at the taxon given for it (`placements`), else the one species or
    taxon its material is linked `about`, when the links name exactly one,
    else iNat's taxon matched to ours (`Oaks.Observations.match_inat_taxon/1`),
    else nowhere, for Jeff to place.
  - **One stored** is refreshed by `$find` on its iNat number: only what
    iNat gives, never its place, set-aside mark, traits, look-alikes or
    tags. **One set aside** isn't refreshed at all.
  - **Jeff's comments and identification remarks** not yet stored become
    material, by their iNat ids (`c…`, `i…`), hidden ones left out, each
    linked `about` the observation's taxon once this load is applied. A
    set-aside observation still gets its new ones: that is how the
    workbench flags it.
  - **What iNat didn't return** (deleted, or kept from the public) is
    reported (`missing`) and left alone.

  The bodies are JSON, the bytes to send, each under `max_bytes` and
  complete in itself: an observation's records are never split across two,
  and refs never cross. iNat's observation fields aren't kept.
  """

  alias Oaks.INaturalist
  alias Oaks.INaturalist.{Comment, Identification, Page}
  alias Oaks.Materials
  alias Oaks.Observations
  alias Oaks.Observations.Observation
  alias Oaks.Species
  alias Oaks.Taxonomy

  # Under the import endpoint's 8 MB.
  @max_bytes 7_500_000

  defstruct bodies: [], observations: [], missing: []

  @typedoc "How a new observation's taxon was chosen."
  @type placed_by :: :explicit | :comments | :inat | :none

  @typedoc """
  One fetched observation: created, refreshed (`update`) or left as it is
  but for its new material (`set_aside`); for a new one, how it was placed
  and where; iNat's taxon; and the external keys of its new material.
  """
  @type entry :: %{
          inat_id: pos_integer(),
          action: :create | :update | :set_aside,
          placed_by: placed_by() | nil,
          placement: Observations.subject() | nil,
          inat_taxon_name: String.t() | nil,
          materials: [String.t()]
        }

  @typedoc "A body to send: its `import_id`, its JSON bytes and the observations in it."
  @type body :: %{import_id: String.t(), json: binary(), inat_ids: [pos_integer()]}

  @type t :: %__MODULE__{
          bodies: [body()],
          observations: [entry()],
          missing: [pos_integer()]
        }

  @doc """
  Builds the bodies for `page`.

  Options:

  - `placements`: a new observation's taxon by iNat number, a
    `t:Oaks.Observations.subject/0` or nil to leave it unplaced. Raises
    `ArgumentError` for a species or taxon that isn't ours.
  - `fetched_at`: when the page was fetched (now).
  - `import_id`: the bodies' name, numbered from 1
    (`observations-<fetched_at>-<random>`).
  - `max_bytes`: the largest body (#{@max_bytes}).
  """
  @spec build(Page.t(), keyword()) :: t()
  def build(%Page{} = page, opts \\ []) do
    fetched_at = Keyword.get_lazy(opts, :fetched_at, fn -> DateTime.utc_now(:second) end)

    context = %{
      login: Observations.inat_login(),
      fetched_at: fetched_at,
      placements: Keyword.get(opts, :placements, %{})
    }

    observations = Enum.uniq_by(page.observations, & &1.id)
    stored = observations |> Enum.map(& &1.id) |> Observations.get_by_inat_ids()
    new = Enum.reject(observations, &Map.has_key?(stored, &1.id))
    about = new |> Enum.map(& &1.id) |> Materials.about_by_observation()
    matched = match_taxa(new)

    remarks = Map.new(observations, &{&1.id, jeff_remarks(&1, context.login)})

    stored_keys =
      remarks
      |> Map.values()
      |> List.flatten()
      |> Enum.map(&key/1)
      |> Materials.stored_external_keys()

    plans =
      Enum.map(observations, fn observation ->
        plan(observation, stored[observation.id], context, about, matched)
        |> Map.put(:remarks, Enum.reject(remarks[observation.id], &(key(&1) in stored_keys)))
      end)

    keys = natural_keys(plans)

    groups = Enum.map(plans, &records(&1, keys, context))

    prefix = opts[:import_id] || default_import_id(fetched_at)

    %__MODULE__{
      bodies: bodies(groups, prefix, Keyword.get(opts, :max_bytes, @max_bytes)),
      observations: Enum.map(plans, &entry/1),
      missing: Enum.uniq(page.missing)
    }
  end

  # -- What to do with each observation --

  defp plan(observation, nil, context, about, matched) do
    {placed_by, placement} =
      case Map.fetch(context.placements, observation.id) do
        {:ok, placement} ->
          {:explicit, placement}

        :error ->
          case about[observation.id] do
            [subject] -> {:comments, subject}
            _none_or_several -> inat_placement(matched[taxon_of(observation)])
          end
      end

    %{
      observation: observation,
      action: :create,
      placed_by: if(placement, do: placed_by, else: :none),
      placement: placement
    }
  end

  defp plan(observation, %Observation{} = stored, _context, _about, _matched) do
    %{
      observation: observation,
      action: if(stored.set_aside, do: :set_aside, else: :update),
      placed_by: nil,
      placement: stored_placement(stored)
    }
  end

  defp inat_placement(nil), do: {:none, nil}
  defp inat_placement(subject), do: {:inat, subject}

  defp stored_placement(%Observation{species_id: id}) when is_integer(id), do: {:species, id}
  defp stored_placement(%Observation{taxon_id: id}) when is_integer(id), do: {:taxon, id}
  defp stored_placement(_observation), do: nil

  defp taxon_of(observation), do: %{name: observation.taxon_name, rank: observation.taxon_rank}

  # Each iNat taxon once, however many observations are of it.
  defp match_taxa(observations) do
    observations
    |> Enum.map(&taxon_of/1)
    |> Enum.uniq()
    |> Map.new(&{&1, Observations.match_inat_taxon(&1)})
  end

  defp entry(plan) do
    %{
      inat_id: plan.observation.id,
      action: plan.action,
      placed_by: plan.placed_by,
      placement: plan.placement,
      inat_taxon_name: plan.observation.taxon_name,
      materials: Enum.map(plan.remarks, &key/1)
    }
  end

  # The natural key (`$find`) of every species and taxon the records point
  # at, by subject. One that is no longer ours is absent, and its link is
  # left out; an explicit placement that isn't ours is the caller's error.
  defp natural_keys(plans) do
    keys =
      plans
      |> Enum.map(& &1.placement)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.flat_map(fn subject ->
        case natural_key(subject) do
          nil -> []
          key -> [{subject, key}]
        end
      end)
      |> Map.new()

    for %{placed_by: :explicit, placement: subject} = plan <- plans,
        not Map.has_key?(keys, subject) do
      raise ArgumentError,
            "the placement of observation #{plan.observation.id}, #{inspect(subject)}, " <>
              "isn't one of ours"
    end

    keys
  end

  defp natural_key({:species, id}) do
    case Species.get_species(id) do
      %{scientific_name: name} -> {"species_id", %{"scientific_name" => name}}
      nil -> nil
    end
  end

  defp natural_key({:taxon, id}) do
    case Taxonomy.get_taxon_by_id(id) do
      %{level: level, name: name} -> {"taxon_id", %{"level" => level, "name" => name}}
      nil -> nil
    end
  end

  # -- Records --

  # An observation's records, each table's in order: its new material,
  # their links, and the observation itself unless it is set aside.
  defp records(plan, keys, context) do
    observation = plan.observation
    placement = keys[plan.placement]

    materials = Enum.map(plan.remarks, &material(&1, observation, context.login))

    links =
      if placement,
        do: Enum.map(plan.remarks, &link(&1, placement)),
        else: []

    observations =
      case plan.action do
        :create -> [create(observation, placement, context)]
        :update -> [update(observation, context)]
        :set_aside -> []
      end

    %{
      inat_id: observation.id,
      tables: [
        {"materials", materials},
        {"material_links", links},
        {"observations", observations}
      ]
    }
  end

  defp create(observation, placement, context) do
    fields = Map.put(fetched(observation, context), "inat_id", observation.id)

    case placement do
      {column, key} -> Map.put(fields, column, %{"$find" => key})
      nil -> fields
    end
  end

  defp update(observation, context),
    do: Map.put(fetched(observation, context), "$find", %{"inat_id" => observation.id})

  # Everything a load refreshes, blanks included, so what iNat no longer
  # gives is cleared.
  defp fetched(observation, context) do
    jeff = Observations.jeff_identification(observation)
    coordinates? = is_number(observation.latitude) and is_number(observation.longitude)

    %{
      "observed_on" => observation.observed_on && Date.to_iso8601(observation.observed_on),
      "latitude" => if(coordinates?, do: observation.latitude),
      "longitude" => if(coordinates?, do: observation.longitude),
      "positional_accuracy" => if(coordinates?, do: accuracy(observation)),
      "obscured" => observation.obscured,
      "place_guess" => observation.place_guess,
      "observer_login" => observation.observer_login,
      "observer_name" => observation.observer_name,
      "quality_grade" =>
        if(observation.quality_grade in Observation.quality_grades(),
          do: observation.quality_grade
        ),
      "inat_taxon_id" => observation.taxon_id,
      "inat_taxon_name" => observation.taxon_name,
      "jeff_taxon_id" => jeff && jeff.taxon_id,
      "jeff_taxon_name" => jeff && jeff.taxon_name,
      "description" => observation.description,
      "photos" => Enum.flat_map(observation.photos, &photo/1),
      "annotations" => Enum.flat_map(observation.annotations, &annotation/1),
      "fetched_at" => DateTime.to_iso8601(context.fetched_at)
    }
  end

  # Obscured coordinates are iNat's public point, so their uncertainty is
  # the public one; the observer's own is of the true point.
  defp accuracy(%{obscured: true, public_positional_accuracy: metres}), do: whole_metres(metres)
  defp accuracy(%{positional_accuracy: metres}), do: whole_metres(metres)

  defp whole_metres(metres) when is_integer(metres) and metres >= 0, do: metres
  defp whole_metres(_metres), do: nil

  # The medium size, about 500px: the others are its URL with the size
  # swapped.
  defp photo(%INaturalist.Photo{} = photo) do
    url = photo.thumbnail_url || photo.large_url || photo.original_url || photo.square_url

    if is_binary(url) and String.starts_with?(url, ["https://", "http://"]),
      do: [
        %{
          "inat_id" => photo.id,
          "url" => url,
          "license_code" => photo.license_code,
          "attribution" => photo.attribution
        }
      ],
      else: []
  end

  # An annotation iNat can't label, or voted down, isn't one iNat shows as
  # standing.
  defp annotation(%INaturalist.Annotation{attribute: attribute, value: value} = annotation)
       when is_binary(attribute) and is_binary(value) do
    if (annotation.vote_score || 0) < 0,
      do: [],
      else: [%{"attribute" => attribute, "value" => value}]
  end

  defp annotation(_annotation), do: []

  defp material(remark, observation, login) do
    %{
      "$ref" => key(remark),
      "external_key" => key(remark),
      "kind" => kind(remark),
      "text" => remark.body,
      "written_on" => remark.created_at && Date.to_iso8601(DateTime.to_date(remark.created_at)),
      "url" => observation.url,
      "inat_observation_id" => observation.id,
      "location" => observation.place_guess,
      "jeff_id_as_written" => jeff_id_as_written(remark, observation, login),
      "community_id_as_written" => community_id_as_written(remark, observation),
      "authorship" => "jeff",
      "triage_state" => "new"
    }
    |> Map.reject(fn {_field, value} -> is_nil(value) end)
  end

  defp link(remark, {column, key}),
    do: %{
      "material_id" => %{"$ref" => key(remark)},
      "role" => "about",
      column => %{"$find" => key}
    }

  # -- Jeff's remarks --

  @doc """
  The words `login` wrote on an observation: their comments and the
  identifications they wrote a remark on, not hidden, oldest first
  (undated last).
  """
  @spec jeff_remarks(INaturalist.Observation.t(), String.t()) :: [
          Comment.t() | Identification.t()
        ]
  def jeff_remarks(observation, login) do
    (observation.comments ++ observation.identifications)
    |> Enum.filter(&(&1.user_login == login and is_binary(&1.body) and not &1.hidden))
    |> Enum.sort_by(&{&1.created_at && DateTime.to_unix(&1.created_at, :microsecond), key(&1)})
  end

  defp key(%Comment{id: id}), do: "c#{id}"
  defp key(%Identification{id: id}), do: "i#{id}"

  defp kind(%Comment{}), do: "inat_comment"
  defp kind(%Identification{}), do: "id_remark"

  # An identification's remark is as of itself; a comment, as of the ID
  # Jeff had when he wrote it, his latest made by then.
  defp jeff_id_as_written(%Identification{taxon_name: name}, _observation, _login), do: name

  defp jeff_id_as_written(%Comment{created_at: nil}, _observation, _login), do: nil

  defp jeff_id_as_written(%Comment{created_at: written}, observation, login) do
    observation.identifications
    |> Enum.filter(fn identification ->
      identification.user_login == login and identification.created_at != nil and
        DateTime.compare(identification.created_at, written) != :gt
    end)
    |> Enum.max_by(& &1.created_at, DateTime, fn -> nil end)
    |> case do
      nil -> nil
      identification -> identification.taxon_name
    end
  end

  # iNat gives the community's taxon by id; its name is on an
  # identification of it, or the observation's own taxon. An
  # identification remark carries none, as the stored ones don't.
  defp community_id_as_written(%Identification{}, _observation), do: nil

  defp community_id_as_written(%Comment{}, %{community_taxon_id: nil}), do: nil

  defp community_id_as_written(%Comment{}, %{community_taxon_id: id} = observation) do
    case Enum.find(observation.identifications, &(&1.taxon_id == id and &1.taxon_name)) do
      %{taxon_name: name} -> name
      nil -> if observation.taxon_id == id, do: observation.taxon_name
    end
  end

  # -- Bodies --

  # Observations go into a body whole, in order, until the next would take
  # it over `max_bytes`. A record's size is its JSON's; the body adds its
  # name, the table keys and the commas between records.
  defp bodies(groups, prefix, max_bytes) do
    groups
    |> Enum.reject(fn group -> Enum.all?(group.tables, fn {_table, rows} -> rows == [] end) end)
    |> Enum.map(fn group ->
      tables = Enum.map(group.tables, fn {table, rows} -> {table, Enum.map(rows, &encode/1)} end)
      size = tables |> Enum.flat_map(&elem(&1, 1)) |> Enum.map(&(byte_size(&1) + 1)) |> Enum.sum()
      %{inat_ids: [group.inat_id], tables: tables, size: size}
    end)
    |> Enum.chunk_while(
      nil,
      fn
        group, nil ->
          {:cont, group}

        group, body ->
          if body.size + group.size + overhead(prefix) > max_bytes,
            do: {:cont, body, group},
            else: {:cont, merge(body, group)}
      end,
      fn
        nil -> {:cont, nil}
        body -> {:cont, body, nil}
      end
    )
    |> Enum.with_index(1)
    |> Enum.map(fn {body, n} ->
      import_id = "#{prefix}-#{n}"
      %{import_id: import_id, json: json(import_id, body.tables), inat_ids: body.inat_ids}
    end)
  end

  defp merge(body, group) do
    tables =
      Enum.zip_with(body.tables, group.tables, fn {table, rows}, {table, more} ->
        {table, rows ++ more}
      end)

    %{inat_ids: body.inat_ids ++ group.inat_ids, tables: tables, size: body.size + group.size}
  end

  # The body's name and its three table keys, with room to spare.
  defp overhead(prefix), do: byte_size(prefix) + 128

  defp encode(record), do: Jason.encode!(record)

  # Assembled from the records' own JSON, so the bytes are exactly the
  # ones measured.
  defp json(import_id, tables) do
    tables =
      for {table, rows} <- tables, rows != [] do
        [Jason.encode!(table), ":[", Enum.intersperse(rows, ","), "]"]
      end

    IO.iodata_to_binary([
      "{",
      Enum.intersperse([[~s("import_id":), Jason.encode!(import_id)] | tables], ","),
      "}"
    ])
  end

  # Two loads in one second (a sync, and Jeff adding one) mustn't share a
  # name: the import would refuse the second.
  defp default_import_id(fetched_at) do
    stamp = fetched_at |> DateTime.truncate(:second) |> DateTime.to_iso8601(:basic)
    "observations-#{stamp}-#{Base.encode16(:crypto.strong_rand_bytes(4), case: :lower)}"
  end
end
