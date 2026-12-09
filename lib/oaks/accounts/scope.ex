defmodule Oaks.Accounts.Scope do
  @moduledoc """
  Defines the scope of the caller to be used throughout the app.

  The `Oaks.Accounts.Scope` allows public interfaces to receive
  information about the caller, such as if the call is initiated from an
  end-user, and if so, which user. Additionally, such a scope can carry fields
  such as "super user" or other privileges for use in authorization checks,
  or to ensure specific code paths can only be accessed for a given scope.

  It is useful for logging as well as for scoping pubsub subscriptions and
  broadcasts when a caller subscribes to an interface or performs a particular
  action.

  Feel free to extend the fields on this struct to fit the needs of
  growing application requirements.
  """

  alias Oaks.Accounts.User

  defstruct user: nil

  @type t :: %__MODULE__{user: User.t() | nil}

  @doc """
  Creates a scope for the given user.

  Returns nil if no user is given.
  """
  def for_user(%User{} = user) do
    %__MODULE__{user: user}
  end

  def for_user(nil), do: nil

  @doc """
  Whether the scope is an editor's: a scope with a user. Every logged-in
  user can edit, so this is the one check the context write functions
  make first, refusing `{:error, :unauthorized}` without it.
  """
  @spec editor?(t() | nil) :: boolean()
  def editor?(%__MODULE__{user: %User{}}), do: true
  def editor?(_scope), do: false

  @doc "`editor?/1` as a `with` step: `:ok`, or `{:error, :unauthorized}`."
  @spec require_editor(t() | nil) :: :ok | {:error, :unauthorized}
  def require_editor(scope), do: if(editor?(scope), do: :ok, else: {:error, :unauthorized})
end
