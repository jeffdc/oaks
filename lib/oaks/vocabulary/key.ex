defmodule Oaks.Vocabulary.Key do
  @moduledoc """
  The rule for a part's or character's `key`: a stable dotted slug
  (`leaf.lower-surface.domatia`), what imports `$find` and the workbench's
  URLs carry, so labels can change freely. Once set it never changes.
  """
  import Ecto.Changeset

  @format ~r/\A[a-z0-9-]+(\.[a-z0-9-]+)*\z/

  @doc "Checks the key's format, and refuses a change to a stored key."
  @spec validate(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def validate(changeset) do
    changeset
    |> validate_format(:key, @format,
      message: "must be lowercase words of letters, digits and hyphens, joined by dots"
    )
    |> refuse_rekey()
  end

  defp refuse_rekey(%Ecto.Changeset{data: %{key: stored}} = changeset) when is_binary(stored) do
    if changed?(changeset, :key),
      do: add_error(changeset, :key, "can't be changed once set"),
      else: changeset
  end

  defp refuse_rekey(changeset), do: changeset
end
