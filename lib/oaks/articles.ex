defmodule Oaks.Articles do
  @moduledoc """
  The Articles context.

  Provides functions for querying and managing articles (guides, reviews, etc.).
  Visibility depends on authentication: unauthenticated users only see
  published articles.
  """

  import Ecto.Query

  alias Ecto.Multi
  alias Oaks.Accounts.Scope
  alias Oaks.Articles.{Article, ArticleTag}
  alias Oaks.Repo

  # Slugs that collide with fixed routes (/articles/new, /api/v1/articles/tags).
  @reserved_slugs ~w(new tags)

  # -- List --

  @doc """
  Returns articles, optionally filtered by tag and publication status.

  When `authenticated` is false, only published articles are returned.
  """
  @spec list_articles(map(), boolean()) :: [Article.t()]
  def list_articles(params \\ %{}, authenticated \\ false) do
    Article
    |> maybe_filter_published(authenticated)
    |> maybe_filter_tag(params["tag"])
    |> order_by([a], desc: a.updated_at)
    |> preload(:article_tags)
    |> Repo.all()
  end

  @doc """
  Returns an article by slug, or nil if not found.

  When `authenticated` is false, returns nil for unpublished articles.
  """
  @spec get_article_by_slug(String.t(), boolean()) :: Article.t() | nil
  def get_article_by_slug(slug, authenticated \\ false) do
    article = Article |> Repo.get_by(slug: slug) |> Repo.preload(:article_tags)

    case article do
      nil -> nil
      %{is_published: false} when not authenticated -> nil
      _ -> article
    end
  end

  @doc """
  Returns all tags with their counts. Only counts published articles
  when not authenticated.
  """
  @spec list_tags(boolean()) :: [%{tag: String.t(), count: integer()}]
  def list_tags(authenticated \\ false) do
    ArticleTag
    |> join(:inner, [t], a in Article, on: a.id == t.article_id)
    |> maybe_filter_published_join(authenticated)
    |> group_by([t], t.tag)
    |> order_by([t], asc: t.tag)
    |> select([t], %{tag: t.tag, count: count(t.article_id)})
    |> Repo.all()
  end

  defp maybe_filter_published_join(query, true), do: query

  defp maybe_filter_published_join(query, false) do
    where(query, [_, a], a.is_published == true)
  end

  # -- CRUD --

  @doc """
  Creates an article from the given attributes, as an editor.

  Auto-generates a unique slug from the title and sets timestamps.
  If `is_published` is true, sets `published_at`.
  """
  @spec create_article(Scope.t() | nil, map()) ::
          {:ok, Article.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def create_article(scope, attrs) do
    with :ok <- Scope.require_editor(scope), do: insert_article(attrs)
  end

  defp insert_article(attrs) do
    now = now_iso8601()
    title = attrs["title"] || attrs[:title] || ""
    slug = generate_unique_slug(title)

    is_published = to_boolean(attrs["is_published"] || attrs[:is_published])

    db_attrs =
      attrs
      |> stringify_keys()
      |> Map.merge(%{
        "slug" => slug,
        "created_at" => now,
        "updated_at" => now,
        "published_at" => if(is_published, do: now, else: nil)
      })

    changeset = Article.changeset(%Article{}, db_attrs)
    tags = tag_list(attrs["tags"] || attrs[:tags])

    Multi.new()
    |> Multi.insert(:article, changeset)
    |> Multi.run(:tags, fn _repo, %{article: article} -> put_tags(article, tags) end)
    |> commit_article()
  end

  @doc """
  Updates an article with the given attributes, as an editor.

  Regenerates the slug when the title changes, but only for articles that
  have never been published, so shared links keep working. Sets
  `published_at` when transitioning from unpublished to published.
  """
  @spec update_article(Scope.t() | nil, Article.t(), map()) ::
          {:ok, Article.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def update_article(scope, %Article{} = article, attrs) do
    with :ok <- Scope.require_editor(scope), do: change_and_save(article, attrs)
  end

  defp change_and_save(article, attrs) do
    now = now_iso8601()
    attrs = stringify_keys(attrs)

    new_title = attrs["title"] || article.title

    slug =
      if new_title != article.title and is_nil(article.published_at) do
        generate_unique_slug(new_title, article.id)
      else
        article.slug
      end

    new_published = to_boolean(attrs["is_published"])

    published_at =
      if new_published && !article.is_published do
        now
      else
        article.published_at
      end

    db_attrs =
      attrs
      |> Map.merge(%{
        "slug" => slug,
        "updated_at" => now,
        "published_at" => published_at
      })

    changeset = Article.changeset(article, db_attrs)

    if Map.has_key?(attrs, "tags") do
      Multi.new()
      |> Multi.update(:article, changeset)
      |> Multi.run(:tags, fn _repo, %{article: updated} ->
        put_tags(updated, tag_list(attrs["tags"]))
      end)
      |> commit_article()
    else
      Repo.update(changeset)
    end
  end

  defp commit_article(multi) do
    case Repo.transaction(multi) do
      {:ok, %{article: article}} ->
        {:ok, Repo.preload(article, :article_tags, force: true)}

      {:error, :article, changeset, _} ->
        {:error, changeset}

      {:error, :tags, changeset, _} ->
        {:error, changeset}
    end
  end

  # A tag list from the form or a caller: its trimmed, unique, non-blank
  # tags.
  defp tag_list(nil), do: []

  defp tag_list(tags) when is_list(tags) do
    tags
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end

  defp tag_list(_tags), do: []

  defp put_tags(article, tags) do
    from(t in ArticleTag, where: t.article_id == ^article.id) |> Repo.delete_all()

    tags
    |> Enum.reduce_while({:ok, []}, fn tag, {:ok, rows} ->
      case Repo.insert(ArticleTag.changeset(%ArticleTag{}, %{article_id: article.id, tag: tag})) do
        {:ok, row} -> {:cont, {:ok, [row | rows]}}
        {:error, changeset} -> {:halt, {:error, changeset}}
      end
    end)
    |> case do
      {:ok, rows} -> {:ok, Enum.reverse(rows)}
      {:error, changeset} -> {:error, changeset}
    end
  end

  @doc """
  Deletes an article, as an editor.
  """
  @spec delete_article(Scope.t() | nil, Article.t()) ::
          {:ok, Article.t()} | {:error, :unauthorized | Ecto.Changeset.t()}
  def delete_article(scope, %Article{} = article) do
    with :ok <- Scope.require_editor(scope), do: Repo.delete(article)
  end

  @doc """
  Returns a changeset for form validation (no slug/timestamps required).
  """
  @spec change_article(Article.t(), map()) :: Ecto.Changeset.t()
  def change_article(%Article{} = article, attrs \\ %{}) do
    Article.form_changeset(article, attrs)
  end

  # -- Markdown --

  @doc """
  Renders markdown content to HTML via `Oaks.Markdown` (MDEx).
  Returns safe HTML string or empty string if content is nil.
  """
  @spec render_markdown(String.t() | nil) :: String.t()
  defdelegate render_markdown(content), to: Oaks.Markdown, as: :render_html

  # -- Serialization --

  @doc """
  Converts an article struct to an API response map.
  """
  @spec to_map(Article.t()) :: map()
  def to_map(article) do
    %{
      id: article.id,
      slug: article.slug,
      title: article.title,
      author: article.author,
      content: article.content,
      tags: tags(article),
      is_published: article.is_published,
      created_at: article.created_at,
      updated_at: article.updated_at,
      published_at: article.published_at
    }
  end

  # -- Slug Generation --

  @doc """
  Generates a URL-safe slug from a title.
  """
  def generate_slug(title) when is_binary(title) do
    title
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9\s-]/, "")
    |> String.replace(~r/[\s_]+/, "-")
    |> String.replace(~r/-+/, "-")
    |> String.trim("-")
  end

  def generate_slug(_), do: ""

  # -- Tags --

  @doc """
  Returns an article's tags.
  """
  @spec tags(Article.t()) :: [String.t()]
  def tags(%Article{article_tags: %Ecto.Association.NotLoaded{}} = article),
    do: list_article_tags(article.id)

  def tags(%Article{article_tags: article_tags}), do: Enum.map(article_tags, & &1.tag)

  @doc """
  Returns one article's tags, for a caller that hasn't loaded them.
  """
  @spec list_article_tags(integer()) :: [String.t()]
  def list_article_tags(article_id) do
    from(t in ArticleTag,
      where: t.article_id == ^article_id,
      order_by: [asc: t.tag],
      select: t.tag
    )
    |> Repo.all()
  end

  # -- Private --

  defp maybe_filter_published(query, true), do: query

  defp maybe_filter_published(query, false) do
    where(query, [a], a.is_published == true)
  end

  defp maybe_filter_tag(query, ""), do: query

  defp maybe_filter_tag(query, tag) when is_binary(tag) do
    tagged =
      from(t in ArticleTag, where: t.tag == ^tag, select: t.article_id)

    where(query, [a], a.id in subquery(tagged))
  end

  defp maybe_filter_tag(query, _tag), do: query

  defp generate_unique_slug(title, exclude_id \\ nil) do
    base_slug =
      case generate_slug(title) do
        "" -> "article"
        slug -> slug
      end

    find_available_slug(base_slug, exclude_id, 0)
  end

  defp find_available_slug(base_slug, exclude_id, 0) do
    if slug_taken?(base_slug, exclude_id) do
      find_available_slug(base_slug, exclude_id, 2)
    else
      base_slug
    end
  end

  defp find_available_slug(base_slug, exclude_id, n) do
    candidate = "#{base_slug}-#{n}"

    if slug_taken?(candidate, exclude_id) do
      find_available_slug(base_slug, exclude_id, n + 1)
    else
      candidate
    end
  end

  defp slug_taken?(slug, _exclude_id) when slug in @reserved_slugs, do: true

  defp slug_taken?(slug, nil) do
    Repo.exists?(from a in Article, where: a.slug == ^slug)
  end

  defp slug_taken?(slug, exclude_id) do
    Repo.exists?(from a in Article, where: a.slug == ^slug and a.id != ^exclude_id)
  end

  defp now_iso8601 do
    DateTime.utc_now() |> DateTime.to_iso8601()
  end

  defp stringify_keys(map) when is_map(map) do
    Map.new(map, fn
      {k, v} when is_atom(k) -> {Atom.to_string(k), v}
      {k, v} -> {k, v}
    end)
  end

  defp to_boolean(true), do: true
  defp to_boolean("true"), do: true
  defp to_boolean(_), do: false
end
