defmodule MeksDev.BlogsTest do
  use ExUnit.Case, async: true

  alias MeksDev.Blogs

  test "code blocks keep their blank lines" do
    for post <- Blogs.all_posts(), [block] <- Regex.scan(~r{<pre>.*?</pre>}s, post.body) do
      refute block =~ "<p>", "broken code block in #{post.slug}: #{block}"
    end
  end

  test "every image a post uses is a file the site serves" do
    base_url = Application.fetch_env!(:meks_dev, :base_url)

    for post <- Blogs.all_posts(),
        [_, path] <- Regex.scan(~r{src="#{Regex.escape(base_url)}(/[^"]+)"}, post.body) do
      assert File.exists?("priv/static" <> path), "#{post.slug} is missing #{path}"
    end
  end

  test "every post has its own slug" do
    slugs = Enum.map(Blogs.all_posts(), & &1.slug)
    assert slugs == Enum.uniq(slugs)
  end
end
