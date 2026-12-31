# Imports a dev.to export into the blog.
#
#     mix run --no-start scripts/import_devto.exs path/to/devto-export
#
# Published posts go to priv/posts. Drafts go to priv/drafts, which git and
# Docker ignore and only the dev server shows. Files that already exist are left
# alone, so running it again never overwrites edits.
defmodule ImportDevto do
  @author "Meks McClure"
  @image_host "https://dev-to-uploads.s3.amazonaws.com/"
  @image_url ~r{https://dev-to-uploads\.s3\.amazonaws\.com/[\w./-]+}
  @image_types %{
    "image/png" => ~w(.png),
    "image/jpeg" => ~w(.jpg .jpeg),
    "image/gif" => ~w(.gif),
    "image/webp" => ~w(.webp)
  }

  # A draft of "The Theatre of Pull Requests", which is already on the blog.
  @already_migrated ~w(the-theater-of-pull-requests-and-code-review)

  # Markdown that dev.to displayed as intended but this site would not.
  @corrections %{
    "react-mock-interview-with-skilled" => [{"\n\tA few notes", "\nA few notes"}],
    "runtime-complexity-cheatsheet" => [
      {"n * log(n)", "n \\* log(n)"},
      {"n*log(n)", "n\\*log(n)"}
    ]
  }

  # The blog filters by a few broad topics, so dev.to's tags are merged into
  # these and any others are dropped.
  @topics %{
    "elixir" => ~w(elixir phoenix liveview),
    "ruby" => ~w(ruby rails sinatra rspec),
    "javascript" => ~w(javascript react redux nextjs alpinejs)
  }

  # dev.to's tags don't reliably mark these.
  @career ~w(
    early-careerists-at-elixirconf-2022
    first-year-as-a-software-engineer
    from-flatiron-grad-to-job-seeker-to-junior-developer
    my-first-tech-conference
    react-interview-questions-and-their-answers
    react-live-code-challenge-what-i-learned
    react-mock-interview-with-skilled
    why-i-decided-to-pursue-software-engineering
    your-first-90-days
  )

  def run(export_dir) do
    {:ok, _} = Application.ensure_all_started([:inets, :ssl])

    articles =
      export_dir
      |> Path.join("articles.json")
      |> File.read!()
      |> Jason.decode!()
      |> Enum.map(&Map.put(&1, "new_slug", new_slug(&1["slug"])))
      |> Enum.reject(&(&1["new_slug"] in @already_migrated))

    # Matched by slug alone, since older links use a previous dev.to username.
    links =
      for %{"published" => true} = article <- articles, into: %{} do
        {article["slug"], "/blogs/" <> article["new_slug"]}
      end

    imported = Enum.flat_map(articles, &import_article(&1, links))
    localized = Enum.flat_map(Path.wildcard("priv/posts/**/*.md"), &localize_images/1)

    download_all(imported ++ localized)
  end

  # dev.to ends every slug with a random suffix, and drafts with a second one.
  defp new_slug(slug) do
    slug |> String.replace(~r/-temp-slug-\d+$/, "") |> String.replace(~r/-[a-z0-9]+$/, "")
  end

  defp import_article(article, links) do
    slug = article["new_slug"]
    published? = article["published"]
    date = publish_date(article)
    [year, month_day] = String.split(date, "-", parts: 2)

    {path, image_dir} =
      if published?,
        do: {"priv/posts/#{year}/#{month_day}-#{slug}.md", "/images/posts/#{slug}"},
        else: {"priv/drafts/#{slug}.md", "/images/drafts/#{slug}"}

    if File.exists?(path) do
      IO.puts("skipped  #{path} (already exists)")
      []
    else
      body = convert_body(article, links)
      {body, images} = use_local_images(body, image_dir)

      File.mkdir_p!(Path.dirname(path))
      File.write!(path, front_matter(article, slug, date) <> "\n---\n\n" <> body <> "\n")
      IO.puts("imported #{path}")
      images
    end
  end

  # Some posts end with "Originally published by [NewAperio] on 2022-06-07.",
  # which is when they first appeared, before they were copied to dev.to.
  defp publish_date(article) do
    note = ~r/^Originally (?:published|posted) by .* on (\d{4}-\d\d-\d\d)/m

    case Regex.run(note, article["body_markdown"] || "") do
      [_, date] -> date
      nil -> String.slice(article["published_at"] || article["created_at"], 0, 10)
    end
  end

  defp front_matter(article, slug, date) do
    """
    %{
      title: #{inspect(article["title"])},
      author: #{inspect(@author)},
      date: ~D[#{date}],
      slug: #{inspect(slug)},
      description: #{inspect(description(article["processed_html"]))},
      tags: #{inspect(tags(article, slug))}
    }\
    """
  end

  defp tags(article, slug) do
    devto_tags = String.split(article["cached_tag_list"] || "", ", ", trim: true)

    topics =
      for {topic, names} <- Enum.sort(@topics), Enum.any?(names, &(&1 in devto_tags)), do: topic

    technical = if article["published"], do: ["technical"], else: []
    career = if slug in @career, do: ["career"], else: []

    technical ++ topics ++ career
  end

  # dev.to cuts its automatic descriptions off mid-word, so use the opening of
  # the first real paragraph instead: whole sentences, at least 40 characters.
  defp description(html) do
    paragraph =
      ~r{<p>(.*?)</p>}s
      |> Regex.scan(html || "", capture: :all_but_first)
      |> Enum.map(fn [paragraph] -> plain_text(paragraph) end)
      |> Enum.find("", &(String.length(&1) >= 40 and String.contains?(&1, " ")))

    text =
      paragraph
      |> String.split(~r/(?<=[.!?])\s+(?=\p{Lu})/u)
      |> Enum.reduce_while("", fn sentence, text ->
        text = String.trim(text <> " " <> sentence)
        if String.length(text) >= 40, do: {:halt, text}, else: {:cont, text}
      end)

    cond do
      text == "" -> nil
      String.length(text) <= 220 -> text
      true -> (text |> String.slice(0, 200) |> String.replace(~r/\s+\S*$/u, "")) <> "…"
    end
  end

  defp plain_text(html) do
    html
    |> String.replace(~r/<[^>]+>/, "")
    |> unescape()
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
  end

  defp unescape(text) do
    for {entity, char} <- [
          {"&lt;", "<"},
          {"&gt;", ">"},
          {"&quot;", "\""},
          {"&#39;", "'"},
          {"&nbsp;", " "},
          {"&amp;", "&"}
        ],
        reduce: text do
      text -> String.replace(text, entity, char)
    end
  end

  defp convert_body(article, links) do
    body =
      (article["body_markdown"] || "")
      |> String.replace("\r\n", "\n")
      |> String.trim()
      |> correct(article["new_slug"])
      |> String.replace(~r{(\[[^\[\]\n]+\]) \((https?://)}, "\\1(\\2")
      |> keep_line_breaks()

    body =
      Enum.reduce(links, body, fn {slug, to}, body ->
        String.replace(body, ~r{https://dev\.to/\w+/#{Regex.escape(slug)}(?![\w-])}, to)
      end)

    case article["main_image"] do
      url when url in [nil, ""] -> body
      url -> "![Cover image for #{article["title"]}](#{url})\n\n" <> body
    end
  end

  defp correct(body, slug) do
    for {from, to} <- Map.get(@corrections, slug, []), reduce: body do
      body -> String.replace(body, from, to)
    end
  end

  # dev.to shows a single newline as a line break. Standard Markdown needs two
  # trailing spaces for that.
  defp keep_line_breaks(body) do
    lines = String.split(body, "\n")

    lines
    |> Enum.zip(tl(lines) ++ [""])
    |> Enum.map_reduce(nil, fn {line, next}, fence ->
      case {fence, Regex.run(~r/^\s*(`{3,}|~{3,})([^`]*)$/, line)} do
        {nil, [_, marker, _]} ->
          {line, marker}

        {nil, nil} ->
          {break_line(line, next), nil}

        {fence, [_, marker, rest]} ->
          {line, if(closes?(fence, marker, rest), do: nil, else: fence)}

        {fence, nil} ->
          {line, fence}
      end
    end)
    |> elem(0)
    |> Enum.join("\n")
  end

  defp closes?(fence, marker, rest),
    do: String.starts_with?(marker, fence) and String.trim(rest) == ""

  defp break_line(line, next) do
    text? =
      &(String.trim(&1) != "" and not Regex.match?(~r/^\s*(#|```|~~~|\||[-*_=]{3,}\s*$)/, &1))

    list_item? = &Regex.match?(~r/^\s*([-*+]|\d+[.)])\s/, &1)

    if text?.(line) and text?.(next) and not list_item?.(next),
      do: String.trim_trailing(line) <> "  ",
      else: String.trim_trailing(line)
  end

  # Posts already on the blog can still point at images hosted by dev.to.
  defp localize_images(path) do
    content = File.read!(path)
    slug = path |> Path.basename(".md") |> String.replace(~r/^\d\d-\d\d-/, "")
    {updated, images} = use_local_images(content, "/images/posts/#{slug}")

    if images != [] do
      File.write!(path, updated)
      IO.puts("updated  #{path} (#{length(images)} images)")
    end

    images
  end

  defp use_local_images(body, image_dir) do
    urls = @image_url |> Regex.scan(body) |> List.flatten() |> Enum.uniq()
    images = Enum.map(urls, &{&1, "#{image_dir}/#{Path.basename(&1)}"})

    body =
      Enum.reduce(images, body, fn {url, local}, body -> String.replace(body, url, local) end)

    {body, Enum.map(images, fn {url, local} -> {url, "priv/static" <> local} end)}
  end

  defp download_all(images) do
    results =
      images
      |> Enum.reject(fn {_url, path} -> File.exists?(path) end)
      |> Task.async_stream(fn {url, path} -> {download(url, path), url, path} end,
        max_concurrency: 6,
        timeout: 60_000
      )
      |> Enum.map(fn {:ok, result} -> result end)

    failed = for {{:error, reason}, url, path} <- results, do: {url, path, reason}
    IO.puts("\nimages: #{length(results) - length(failed)} downloaded, #{length(failed)} failed")

    for {url, path, reason} <- failed,
        do: IO.puts("  FAILED #{url} -> #{path}: #{inspect(reason)}")

    if failed != [], do: System.halt(1)
  end

  defp download(@image_host <> _ = url, path) do
    ssl = [
      verify: :verify_peer,
      cacerts: :public_key.cacerts_get(),
      customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
    ]

    case :httpc.request(:get, {url, []}, [ssl: ssl, autoredirect: false], body_format: :binary) do
      {:ok, {{_, 200, _}, headers, data}} ->
        type = headers |> List.keyfind(~c"content-type", 0, {nil, ~c""}) |> elem(1) |> to_string()

        if Path.extname(path) in Map.get(@image_types, type, []) do
          File.mkdir_p!(Path.dirname(path))
          File.write(path, data)
        else
          {:error, {:unexpected_type, type}}
        end

      {:ok, {{_, status, _}, _, _}} ->
        {:error, {:status, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end
end

case System.argv() do
  [export_dir] -> ImportDevto.run(export_dir)
  _ -> Mix.raise("usage: mix run --no-start scripts/import_devto.exs path/to/devto-export")
end
