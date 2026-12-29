defmodule TaskPaper.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/marskal/taskpaper_ex"

  def project do
    [
      app: :taskpaper,
      version: @version,
      elixir: "~> 1.20",
      deps: deps(),
      description: "Reads TaskPaper plain-text outlines: projects, tasks, notes, and tags.",
      package: package(),
      source_url: @source_url,
      docs: [main: "readme", extras: ["README.md", "CHANGELOG.md"], source_ref: "v#{@version}"]
    ]
  end

  def application, do: []

  defp deps do
    [{:ex_doc, "~> 0.34", only: :dev, runtime: false}]
  end

  defp package do
    [
      licenses: ["Apache-2.0"],
      links: %{"GitHub" => @source_url},
      files: ~w(lib mix.exs README.md CHANGELOG.md LICENSE .formatter.exs)
    ]
  end
end
