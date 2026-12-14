defmodule Oaks.INaturalist.Comment do
  @moduledoc """
  A comment on an iNaturalist observation: its iNat ID, its `body`, when it
  was made, who made it (`user_id`, `user_login`), and whether iNat's
  moderators `hidden` it.
  """

  @enforce_keys [:id]
  defstruct [:id, :uuid, :body, :created_at, :user_id, :user_login, hidden: false]

  @type t :: %__MODULE__{
          id: pos_integer(),
          uuid: String.t() | nil,
          body: String.t() | nil,
          created_at: DateTime.t() | nil,
          user_id: integer() | nil,
          user_login: String.t() | nil,
          hidden: boolean()
        }
end
