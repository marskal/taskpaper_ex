defmodule TaskPaper.Item do
  @moduledoc """
  A project or a task in an outline.

  - `:type` is `:project` or `:task`.
  - `:text` is its line, without the bullet or the project's colon, and
    without the tags at the end.
  - `:tags` are the tags on that line, and `:note_tags` those in its notes,
    in the order written.
  - `:notes` are its note lines joined by newlines, or `""`.
  - `:children` are the items under it.
  """

  @type tag :: {name :: String.t(), raw_value :: String.t() | nil}

  @type t :: %__MODULE__{
          type: :project | :task,
          text: String.t(),
          notes: String.t(),
          tags: [tag()],
          note_tags: [tag()],
          children: [t()]
        }

  defstruct type: :task, text: "", notes: "", tags: [], note_tags: [], children: []
end
