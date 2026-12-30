defmodule MeksDevWeb.RSSTest do
  use MeksDevWeb.ConnCase, async: true

  test "the feed image is a file the site serves", %{conn: conn} do
    feed = conn |> get("/feed.xml") |> response(200)
    [_, image_url] = Regex.run(~r{<image>\s*<url>(.+?)</url>}, feed)

    assert conn |> get(URI.parse(image_url).path) |> response(200)
  end
end
