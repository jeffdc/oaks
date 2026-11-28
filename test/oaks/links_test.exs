defmodule Oaks.LinksTest do
  use ExUnit.Case, async: true

  alias Oaks.Links

  test "requires a name and a url" do
    changeset = Links.changeset(%Links{}, %{})

    refute changeset.valid?
    assert changeset.errors[:name]
    assert changeset.errors[:url]
  end

  test "accepts http and https urls" do
    for url <- ["http://example.org", "https://example.org/a"] do
      assert Links.changeset(%Links{}, %{name: "Example", url: url}).valid?
    end
  end

  test "refuses another scheme" do
    changeset = Links.changeset(%Links{}, %{name: "Example", url: "ftp://example.org"})

    refute changeset.valid?
    assert changeset.errors[:url]
  end

  test "drops an empty source to nil" do
    changeset = Links.changeset(%Links{}, %{name: "Example", url: "https://x.org", source: "  "})

    assert changeset.valid?
    assert Ecto.Changeset.get_change(changeset, :source) == nil
  end
end
