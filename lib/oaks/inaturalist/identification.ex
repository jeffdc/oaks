defmodule Oaks.INaturalist.Identification do
  @moduledoc """
  An identification on an iNaturalist observation: like a comment (its iNat
  ID, its remark as `body`, when, by whom, `hidden`), with the taxon it names
  (`taxon_id`, `_name`, `_rank`). Only a person's latest identification is
  `current`; an earlier one they withdrew or replaced isn't. `category` is
  how iNat weighed it against the others: "improving", "supporting",
  "leading" or "maverick".
  """

  @enforce_keys [:id]
  defstruct [
    :id,
    :uuid,
    :body,
    :created_at,
    :user_id,
    :user_login,
    :taxon_id,
    :taxon_name,
    :taxon_rank,
    :category,
    current: false,
    hidden: false
  ]

  @type t :: %__MODULE__{
          id: pos_integer(),
          uuid: String.t() | nil,
          body: String.t() | nil,
          created_at: DateTime.t() | nil,
          user_id: integer() | nil,
          user_login: String.t() | nil,
          taxon_id: integer() | nil,
          taxon_name: String.t() | nil,
          taxon_rank: String.t() | nil,
          category: String.t() | nil,
          current: boolean(),
          hidden: boolean()
        }
end
