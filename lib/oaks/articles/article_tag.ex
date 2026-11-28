defmodule Oaks.Articles.ArticleTag do
  @moduledoc """
  A tag on an article, one row each: `article_id` and `tag`, unique together.
  Tags have no data of their own, so there is no tags table.
  """
  use Ecto.Schema
  import Ecto.Changeset
  import Oaks.ChangesetHelpers, only: [trim_strings: 1]

  alias Oaks.Articles.Article

  @primary_key false

  @type t :: %__MODULE__{
          article_id: integer() | nil,
          tag: String.t() | nil
        }

  schema "article_tags" do
    belongs_to :article, Article
    field :tag, :string
  end

  @doc """
  Casts one tag; trims it, requires it and refuses a repeat on the article.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(article_tag, attrs) do
    article_tag
    |> cast(attrs, [:article_id, :tag])
    |> trim_strings()
    |> validate_required([:article_id, :tag])
    |> foreign_key_constraint(:article_id)
    # The index is idx_article_tags_pair, but SQLite reports a unique
    # failure by its columns, which ecto_sqlite3 names
    # article_tags_article_id_tag_index, the default.
    |> unique_constraint([:article_id, :tag], error_key: :tag)
  end
end
