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

  test "links to both recordings of The Roots of Resiliency", %{document: document} do
    links = document |> Floki.find("#speaking a") |> Floki.attribute("href")

    assert "https://www.youtube.com/watch?v=dPG9PpM7nT0" in links
    assert "https://goatmire.bold.video/v/ywzpw" in links
  end
end
