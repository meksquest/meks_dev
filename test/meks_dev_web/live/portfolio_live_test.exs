defmodule MeksDevWeb.PortfolioLiveTest do
  use MeksDevWeb.ConnCase, async: true

  setup %{conn: conn} do
    html = conn |> get(~p"/") |> html_response(200)
    %{document: Floki.parse_document!(html)}
  end

  test "renders every section the navigation links to", %{document: document} do
    for section <- ~w(hero about writing speaking projects) do
      assert [_] = Floki.find(document, "section##{section}")
    end
  end

  test "introduces Meks by name, pronouns, and role", %{document: document} do
    hero = document |> Floki.find("#hero") |> Floki.text()

    assert hero =~ "Meks McClure"
    assert hero =~ "(they/them)"
    assert hero =~ "Software engineer · Technical speaker · Artist"
  end

  test "describes the page for search results and link previews", %{document: document} do
    assert document |> Floki.find("title") |> Floki.text() =~ "Meks McClure"

    for selector <- [~s(meta[name="description"]), ~s(meta[property="og:description"])] do
      assert [description] = document |> Floki.find(selector) |> Floki.attribute("content")
      assert description =~ "software engineer"
    end
  end

  test "features the code review post", %{conn: conn, document: document} do
    path = "/blogs/the-theatre-of-pull-requests-and-code-review"

    assert path in (document |> Floki.find("#writing a") |> Floki.attribute("href"))
    assert conn |> get(path) |> html_response(200) =~ "Saša Jurić"
  end

  test "links to both recordings of The Roots of Resiliency", %{document: document} do
    links = document |> Floki.find("#speaking a") |> Floki.attribute("href")

    assert "https://www.youtube.com/watch?v=dPG9PpM7nT0" in links
    assert "https://goatmire.bold.video/v/ywzpw" in links
  end
end
