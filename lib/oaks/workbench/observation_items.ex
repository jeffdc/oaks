defmodule Oaks.Workbench.ObservationItems do
  @moduledoc """
  The workbench's read model of Jeff's observations on a species' or
  taxon's page (`Oaks.Workbench.species_workspace/1`,
  `Oaks.Workbench.taxon_workspace/1`): each observation placed there, as
  `Oaks.Observations` orders them, with what it is of, the traits it
  shows, the taxa it looks like and its tags, named as the page names
  them, and Jeff's comments on it as material items
  (`Oaks.Workbench.material_item/0`).

  An observation set aside hides its comments with it wherever material
  is listed: `mark_aside/1` marks them, and the material panels put them
  with the set-aside material, their own marks untouched.
  """

  alias Oaks.Materials
  alias Oaks.Observations
  alias Oaks.Observations.Observation
  alias Oaks.Workbench
  alias Oaks.Workbench.Fields

  @typedoc "A species or higher taxon by id."
  @type subject :: Observations.subject()

  @typedoc """
  A species or higher taxon as the page names it: its name, its rank
  (`"species"` for a species) and, for a taxon, its path below the genus
  (`Oaks.Workbench.taxon_workspace/1`).
  """
  @type subject_ref :: %{
          subject: subject(),
          name: String.t(),
          level: String.t(),
          path: [String.t()] | nil
        }

  @typedoc """
  An observation as a page shows it: the observation; what it is of (nil
  until placed); each trait it shows and each tag (`place` and `title`, the
  navigator's, for a tag on a part or character; nil on the whole
  observation) and look-alike, by its row's id, for removing it; Jeff's
  comments on it; how many of them are new, which flag a set-aside
  observation; and, while it is placed nowhere, the taxa it can be placed
  at with one key (`choices`: iNat's and Jeff's ID, as stored, matched to
  ours, `Oaks.Observations.stored_choices/1`; nil each when none).
  """
  @type item :: %{
          observation: Observation.t(),
          of: subject_ref() | nil,
          shows: [%{id: integer(), place: Fields.place(), title: String.t()}],
          looks_like: [%{id: integer(), of: subject_ref()}],
          tags: [
            %{
              id: integer(),
              tag: String.t(),
              place: Fields.place() | nil,
              title: String.t() | nil
            }
          ],
          comments: [Workbench.material_item()],
          new_comments: non_neg_integer(),
          choices: %{inat: subject_ref() | nil, jeff: subject_ref() | nil}
        }

  @doc """
  The observations as items for the page of `subject`, whose vocabulary
  is `tree` and its `outline` (`Oaks.Workbench.outline/1`). A trait or a
  tag on a part or character the vocabulary no longer has is left out.
  """
  @spec items([Observation.t()], subject(), [Oaks.Vocabulary.tree_node()], [
          Workbench.outline_row()
        ]) :: [item()]
  def items([], _subject, _tree, _outline), do: []

  def items(observations, subject, tree, outline) do
    refs = refs()
    rows = Map.new(outline, &{{&1.type, &1.item.id}, &1})

    comments =
      observations
      |> Enum.map(& &1.inat_id)
      |> Materials.list_for_observations()
      |> Workbench.material_items(subject, tree)
      |> Enum.group_by(& &1.material.inat_observation_id)

    Enum.map(observations, fn o ->
      comments = Map.get(comments, o.inat_id, [])

      %{
        observation: o,
        of: refs[subject_of(o)],
        shows:
          for(
            t <- o.traits,
            row = rows[trait_of(t)],
            do: %{id: t.id, place: {row.type, row.key}, title: Workbench.row_title(row)}
          ),
        looks_like: for(l <- o.lookalikes, ref = refs[subject_of(l)], do: %{id: l.id, of: ref}),
        tags: Enum.flat_map(o.tags, &tag(&1, rows)),
        comments: comments,
        new_comments:
          Enum.count(
            for c <- comments, m <- [c.material | c.duplicates], m.triage_state == "new", do: m
          ),
        choices: choices(o, refs)
      }
    end)
  end

  # One-key places for an observation placed nowhere: Jeff's ID only
  # where it differs from iNat's.
  defp choices(%{species_id: nil, taxon_id: nil} = o, refs) do
    %{inat: inat, jeff: jeff} = Observations.stored_choices(o)
    %{inat: refs[inat], jeff: if(jeff != inat, do: refs[jeff])}
  end

  defp choices(_placed, _refs), do: %{inat: nil, jeff: nil}

  # A tag on the whole observation, or on a part or character the
  # vocabulary still has.
  defp tag(tag, rows) do
    case trait_of(tag) do
      nil ->
        [%{id: tag.id, tag: tag.tag, place: nil, title: nil}]

      trait ->
        case rows[trait] do
          nil ->
            []

          row ->
            [
              %{
                id: tag.id,
                tag: tag.tag,
                place: {row.type, row.key},
                title: Workbench.row_title(row)
              }
            ]
        end
    end
  end

  @doc "Every species and higher taxon (`Oaks.Workbench.subjects/0`), keyed by what it is."
  @spec refs() :: %{subject() => subject_ref()}
  def refs, do: Map.new(Workbench.subjects(), &{&1.subject, &1})

  @doc "Where an observation is placed: a species or taxon, or nil."
  @spec placed_at(Observation.t()) :: subject() | nil
  def placed_at(observation), do: subject_of(observation)

  defp subject_of(%{species_id: id}) when not is_nil(id), do: {:species, id}
  defp subject_of(%{taxon_id: id}) when not is_nil(id), do: {:taxon, id}
  defp subject_of(_row), do: nil

  defp trait_of(%{character_id: id}) when not is_nil(id), do: {:character, id}
  defp trait_of(%{part_id: id}) when not is_nil(id), do: {:part, id}
  defp trait_of(_row), do: nil

  @doc """
  Marks the material items whose observation, or a duplicate's, is set
  aside (`observation_aside`).
  """
  @spec mark_aside([Workbench.material_item()]) :: [Workbench.material_item()]
  def mark_aside(items) do
    aside =
      for(
        item <- items,
        m <- [item.material | item.duplicates],
        m.inat_observation_id,
        uniq: true,
        do: m.inat_observation_id
      )
      |> Observations.set_aside_among()
      |> MapSet.new()

    Enum.map(items, fn item ->
      %{
        item
        | observation_aside:
            Enum.any?(
              [item.material | item.duplicates],
              &MapSet.member?(aside, &1.inat_observation_id)
            )
      }
    end)
  end
end
