# TaskPaper

Reads [TaskPaper](https://www.taskpaper.com/) plain-text outlines in Elixir,
with no dependencies. Writing them is planned; until 1.0 the API may change.

```elixir
{:ok, outline} =
  TaskPaper.parse("""
  Groceries: @flagged
  \t- Buy milk @errand @due(2026-10-21)
  \t\tThe blue one
  """)

[project] = outline.items
project.text
#=> "Groceries"

[task] = project.children
task.text
#=> "Buy milk"
task.tags
#=> [{"errand", nil}, {"due", "2026-10-21"}]
task.notes
#=> "The blue one"
```

## Installation

```elixir
def deps do
  [{:taskpaper, "~> 0.1"}]
end
```

## How it reads an outline

TaskPaper has no formal specification. Where its descriptions differ, this
library follows TaskPaper's own parser, `birch-outline`.

- A task starts with `-`, `*`, or `+` and a space. A project ends with a
  colon, optionally followed by tags. Any other line is a note on the nearest
  item above it that is indented less.
- Any steady indent nests. A tab counts as four columns.
- A tag is `@name` or `@name(value)` between whitespace. Tags at the end of a
  line are taken out of its text. A tag inside a sentence is read, and stays
  in the text too.
- What a tag means, such as `@done` or `@due`, is up to you. Values are not
  interpreted.

Tag values are returned as written, backslash escapes included, so that a list
can be split at its commas. `TaskPaper.unescape/1` reads a value as one text,
and `TaskPaper.split_value/1` as a list.

Two things are extensions to the format:

- A leading `\` keeps a note that would otherwise be a task or a project.
- TaskPaper has no escape for `@`. With `word_joiner_escape: true`, a word
  joiner (U+2060) before an `@` is dropped after it has kept the `@` from
  being a tag.

## Development

With [devenv](https://devenv.sh), `devenv test` runs the same checks as CI, and
`devenv shell` gives you Elixir and Erlang for `mix test`. Without it, any
Elixir 1.20 will do.

This project is not affiliated with TaskPaper or its maker.

## License

Apache-2.0
