defmodule MeksDev.Blog.Post do
  @enforce_keys [:id, :title, :author, :date, :slug, :body]
  defstruct [:id, :title, :author, :date, :slug, :description, :location, :body, tags: []]

  def build(filename, attrs, body) do
    base_url = Application.fetch_env!(:meks_dev, :base_url)

    # NimblePublisher has already converted the Markdown to HTML.
    html = String.replace(body, ~r/src="\//, ~s(src="#{base_url}/))

    struct!(
      __MODULE__,
      Map.merge(attrs, %{id: filename, body: html})
    )
  end
end
