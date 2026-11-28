defmodule Oaks.Links do
  @moduledoc """
  One link shape for `species.external_links` and `taxa.links`, embedded in
  both columns.

  A link is `{name, url, source}`: `name` and `url` are required, `source`
  is optional, and the URL must be `http` or `https`. Each column is a JSON
  array of these, cast by its schema's changeset through `cast_embed/2`, so
  a bad link is a changeset error rather than text that fails later.
  """
  use Ecto.Schema
  import Ecto.Changeset

  import Oaks.ChangesetHelpers

  @primary_key false
  embedded_schema do
    field :name, :string
    field :url, :string
    field :source, :string
  end

  @type t :: %__MODULE__{
          name: String.t() | nil,
          url: String.t() | nil,
          source: String.t() | nil
        }

  @doc """
  Casts one link. Trims its strings, drops an empty `source` to nil, requires
  `name` and `url`, and checks the URL's scheme and host.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(link, attrs) do
    link
    |> cast(attrs, [:name, :url, :source])
    |> trim_strings()
    |> empty_strings_to_nil([:source])
    |> validate_required([:name, :url])
    |> validate_length(:name, max: 200)
    |> validate_url(:url)
    |> validate_length(:url, max: 1000)
    |> validate_length(:source, max: 100)
  end

  @doc "The link as a plain map, for JSON responses."
  @spec to_map(t()) :: %{name: String.t(), url: String.t(), source: String.t() | nil}
  def to_map(%__MODULE__{} = link) do
    %{name: link.name, url: link.url, source: link.source}
  end

  @doc """
  The host of a URL without a leading `www.`, or nil when it has none.
  """
  @spec host(String.t() | nil) :: String.t() | nil
  def host(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{host: host} when is_binary(host) and host != "" ->
        String.replace_prefix(host, "www.", "")

      _ ->
        nil
    end
  end

  def host(_url), do: nil
end
