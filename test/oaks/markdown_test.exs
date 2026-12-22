defmodule Oaks.MarkdownTest do
  use ExUnit.Case

  alias Oaks.Markdown

  test "escapes content it can't render, since callers output it raw" do
    html = Markdown.render_html(<<"<script>alert('x')</script> ", 0xFF>>)

    refute html =~ "<script>"
    assert html =~ "&lt;script&gt;alert(&#39;x&#39;)&lt;/script&gt;"
    assert String.valid?(html)
  end

  test "renders links and bare URLs" do
    html =
      Markdown.render_html("See https://www.inaturalist.org/taxa/47851 and [alba](/species/alba)")

    assert html =~ ~s(href="https://www.inaturalist.org/taxa/47851")
    assert html =~ ~s(href="/species/alba")
  end

  test "keeps safe inline HTML such as a table of photos" do
    html =
      Markdown.render_html("""
      <table><tr><td style="padding:5px;"><b>Q. montana?</b></td>
      <td><img src="https://inaturalist-open-data.s3.amazonaws.com/photos/1/large.jpeg" width="200" /></td></tr></table>
      """)

    assert html =~ "<table>"
    assert html =~ "<b>Q. montana?</b>"
    assert html =~ ~s(src="https://inaturalist-open-data.s3.amazonaws.com/photos/1/large.jpeg")
    refute html =~ "style="
  end

  test "strips inline styles from every tag, keeping the content" do
    for tag <- ~w(span div pre code p mark td) do
      html = Markdown.render_html(~s(<#{tag} style="color: red;">kept</#{tag}>))

      refute html =~ "style", html
      assert html =~ "kept", html
    end
  end

  test "strips scripts, event handlers, iframes, and javascript: URLs" do
    for evil <- [
          ~S|<script>alert(1)</script>|,
          ~S|<img src="x" onerror="alert(1)">|,
          ~S|<iframe src="https://evil.example"></iframe>|,
          ~S|[click](javascript:alert(1))|,
          ~S|<a href="javascript:alert(1)">x</a>|
        ] do
      html = Markdown.render_html(evil)

      refute html =~ "<script", evil
      refute html =~ "onerror", evil
      refute html =~ "<iframe", evil
      refute html =~ "javascript:", evil
    end
  end
end
