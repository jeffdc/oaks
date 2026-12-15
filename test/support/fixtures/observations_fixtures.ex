defmodule Oaks.ObservationsFixtures do
  @moduledoc """
  Jeff's iNat observations for tests (`Oaks.Observations`): observations
  with a unique iNat number, and their traits, look-alikes and tags.
  """

  import Oaks.AccountsFixtures, only: [editor_scope_fixture: 0]

  alias Oaks.Observations
  alias Oaks.Observations.{Lookalike, Observation, Tag, Trait}

  @doc """
  Creates an observation. Defaults: a unique iNat number, research grade,
  not placed and not set aside.
  """
  @spec observation_fixture(map() | keyword()) :: Observation.t()
  def observation_fixture(attrs \\ %{}) do
    defaults = %{inat_id: System.unique_integer([:positive]), quality_grade: "research"}

    {:ok, observation} =
      defaults |> Map.merge(Map.new(attrs)) |> Observations.create_observation()

    observation
  end

  @doc """
  Records that an observation shows a character or part (`{:character,
  id}` or `{:part, id}`), on a new observation unless one is given.
  """
  @spec observation_trait_fixture(Observations.trait(), Observation.t() | nil) :: Trait.t()
  def observation_trait_fixture(trait, observation \\ nil) do
    observation = observation || observation_fixture()
    {:ok, trait} = Observations.add_trait(editor_scope_fixture(), observation.id, trait)
    trait
  end

  @doc """
  Records that an observation looks like a species or taxon (`{:species,
  id}` or `{:taxon, id}`), on a new observation unless one is given.
  """
  @spec observation_lookalike_fixture(Observations.subject(), Observation.t() | nil) ::
          Lookalike.t()
  def observation_lookalike_fixture(subject, observation \\ nil) do
    observation = observation || observation_fixture()
    {:ok, lookalike} = Observations.add_lookalike(editor_scope_fixture(), observation.id, subject)
    lookalike
  end

  @doc "Tags an observation, on the whole of it or on a trait it shows (`on`)."
  @spec observation_tag_fixture(Observation.t(), String.t(), Observations.tag_on()) :: Tag.t()
  def observation_tag_fixture(observation, tag, on \\ :observation) do
    {:ok, tag} = Observations.add_tag(editor_scope_fixture(), observation.id, tag, on)
    tag
  end
end
