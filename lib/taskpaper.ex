defmodule TaskPaper do
  @moduledoc """
  Reads TaskPaper outlines.

  A project ends with a colon, then optional tags. A task starts with a
  dash, `*`, or `+` and a space, or is a dash alone. Any other line is a
  note under the nearest shallower item. How far a line is indented is only
  compared with the lines around it, a tab being four columns, so any
  steady indent nests.

  A tag is `@name` or `@name(value)` between whitespace; `)`, `(`, `\\`,
  and `,` are escaped in a value. The tags at the end of a line are taken
  out of its text; one inside a sentence is read and stays there too. A
  leading `\\` keeps a note that would otherwise be a task or a project.

  Tag values are returned as written, escapes included. Read one with
  `unescape/1`, or with `split_value/1` when it is a list.
  """

  alias TaskPaper.Item

  @word_joiner "\u2060"
  @tab 4

  @typedoc """
  An outline. `:skipped_notes` counts the note lines left out because they
  have no item above them to belong to.
  """
  @type t :: %__MODULE__{items: [Item.t()], skipped_notes: non_neg_integer()}

  @type error :: :invalid_encoding | :too_many_items

  defstruct items: [], skipped_notes: 0

  @doc """
  Whether the first 80 lines hold a task or a project. Text that is not
  UTF-8 does not. Much ordinary text has such a line, so this is a weak
  sign of the format.
  """
  @spec outline?(binary()) :: boolean()
  def outline?(text) when is_binary(text) do
    String.valid?(text) and
      text |> strip_bom() |> lines() |> Enum.take(80) |> Enum.any?(&structural_line?/1)
  end

  @doc """
  Reads an outline. Text with no task or project gives one with no items.

  Options:

  - `:max_items` stops at an outline with more items than this, with
    `{:error, :too_many_items}`. Default `:infinity`.
  - `:word_joiner_escape` drops a word joiner (U+2060) before an `@`.
    TaskPaper has no escape for `@`, and the joiner keeps one from being a
    tag. Default `false`, which leaves the joiner in the text.

  ## Examples

      iex> {:ok, outline} = TaskPaper.parse("Home:\\n\\t- Paint @due(2026-10-21)")
      iex> [%{type: :project, text: "Home", children: [task]}] = outline.items
      iex> {task.text, task.tags}
      {"Paint", [{"due", "2026-10-21"}]}

      iex> TaskPaper.parse(<<0xFF>>)
      {:error, :invalid_encoding}
  """
  @spec parse(binary(), max_items: non_neg_integer() | :infinity, word_joiner_escape: boolean()) ::
          {:ok, t()} | {:error, error()}
  def parse(text, opts \\ []) when is_binary(text) do
    opts = Keyword.validate!(opts, max_items: :infinity, word_joiner_escape: false)

    if String.valid?(text),
      do: read(text, opts[:max_items], opts[:word_joiner_escape]),
      else: {:error, :invalid_encoding}
  end

  @doc """
  A tag's value with its escapes read: `\\\\`, `\\(`, `\\)`, and `\\,`. Any
  other backslash is kept.

      iex> TaskPaper.unescape("A_\\\\(b\\\\)")
      "A_(b)"
  """
  @spec unescape(String.t()) :: String.t()
  def unescape(value) when is_binary(value),
    do: Regex.replace(~r/\\([\\(),])/, value, "\\1")

  @doc """
  A tag's value as a list, split at each comma that is not escaped. Each
  part is unescaped, and spaces around it are kept.

      iex> TaskPaper.split_value("Errands\\\\, Phone,Home")
      ["Errands, Phone", "Home"]
  """
  @spec split_value(String.t()) :: [String.t()]
  def split_value(value) when is_binary(value),
    do: value |> split_commas("", []) |> Enum.map(&unescape/1)

  defp split_commas(<<"\\", char::utf8, rest::binary>>, current, acc),
    do: split_commas(rest, <<current::binary, "\\", char::utf8>>, acc)

  defp split_commas(<<",", rest::binary>>, current, acc),
    do: split_commas(rest, "", [current | acc])

  defp split_commas(<<char::utf8, rest::binary>>, current, acc),
    do: split_commas(rest, <<current::binary, char::utf8>>, acc)

  defp split_commas("", current, acc), do: Enum.reverse([current | acc])

  defp read(text, max, joiner_escape?) do
    acc = %{items: [], open: [], notes: %{}, blanks: 0, last: 0, count: 0, skipped: 0}

    text
    |> strip_bom()
    |> lines()
    |> Enum.reduce_while(acc, fn line, acc ->
      acc = consume(line, acc)
      if acc.count > max, do: {:halt, :too_many_items}, else: {:cont, acc}
    end)
    |> case do
      :too_many_items ->
        {:error, :too_many_items}

      acc ->
        {:ok, %__MODULE__{items: finish(acc, joiner_escape?), skipped_notes: acc.skipped}}
    end
  end

  defp consume(line, acc) do
    {depth, content} = indent(line)

    if String.trim(content) == "" do
      %{acc | blanks: acc.blanks + 1}
    else
      case classify(content) do
        {:note, text, tags} -> attach_note(acc, depth, text, tags)
        {type, text, tags} -> add_item(acc, type, text, tags, depth)
      end
    end
  end

  # `open` is the items a later note could belong to, newest first: each
  # one shallower than the one before it. The new item hides the rest.
  defp add_item(acc, type, text, tags, depth) do
    acc = flush_blanks(acc, acc.last)
    id = acc.count + 1
    item = %Item{type: type, text: text, tags: tags}
    open = Enum.drop_while(acc.open, fn {open_depth, _id} -> open_depth >= depth end)

    %{
      acc
      | items: [{id, depth, item} | acc.items],
        open: [{depth, id} | open],
        count: id,
        last: id
    }
  end

  defp attach_note(acc, depth, text, tags) do
    case Enum.find(acc.open, fn {open_depth, _id} -> open_depth < depth end) do
      nil -> %{acc | skipped: acc.skipped + 1, blanks: 0}
      {_depth, id} when text == "" -> add_note(acc, id, nil, tags)
      {_depth, id} -> acc |> flush_blanks(id) |> add_note(id, text, tags)
    end
  end

  # Blank lines belong with the note after them, which may be of an item
  # further up. Before a new item they go with the last note or item.
  defp flush_blanks(%{blanks: blanks} = acc, id) when blanks == 0 or id == 0,
    do: %{acc | blanks: 0}

  defp flush_blanks(acc, id),
    do: flush_blanks(add_note(%{acc | blanks: acc.blanks - 1}, id, "", []), id)

  # Lines and tags newest first, until `finish/2`.
  defp add_note(acc, id, text, tags) do
    {texts, tag_lists} = Map.get(acc.notes, id, {[], []})
    texts = if text, do: [text | texts], else: texts
    %{acc | notes: Map.put(acc.notes, id, {texts, [tags | tag_lists]}), last: id}
  end

  defp finish(acc, joiner_escape?) do
    acc.items
    |> Enum.reduce([], fn {id, depth, item}, items ->
      {texts, tag_lists} = Map.get(acc.notes, id, {[], []})
      notes = texts |> Enum.reverse() |> Enum.join("\n") |> String.trim()

      item = %{
        item
        | text: drop_joiners(item.text, joiner_escape?),
          notes: drop_joiners(notes, joiner_escape?),
          note_tags: tag_lists |> Enum.reverse() |> Enum.concat()
      }

      [{depth, item} | items]
    end)
    |> nest(-1)
    |> elem(0)
  end

  defp drop_joiners(text, true), do: String.replace(text, @word_joiner <> "@", "@")
  defp drop_joiners(text, false), do: text

  defp nest([], _min), do: {[], []}

  defp nest([{depth, _item} | _] = items, min) when depth <= min, do: {[], items}

  defp nest([{depth, item} | rest], min) do
    {children, rest} = nest(rest, depth)
    {siblings, rest} = nest(rest, min)
    {[%{item | children: children} | siblings], rest}
  end

  defp classify(content) do
    case strip_escape(content) do
      {:note, text} -> note(text)
      :plain -> plain(content)
    end
  end

  defp strip_escape(<<"\\", rest::binary>>) do
    if structural?(rest), do: {:note, rest}, else: :plain
  end

  defp strip_escape(_content), do: :plain

  defp plain(content) do
    if task?(content) do
      {text, tags} = extract_tags(task_body(content))
      {:task, one_line(text), tags}
    else
      case split_project(content) do
        {:ok, name, tags} -> {:project, one_line(name), tags}
        :error -> note(content)
      end
    end
  end

  defp note(content) do
    {text, tags} = extract_tags(content)
    {:note, String.trim(text), tags}
  end

  defp structural?(content), do: task?(content) or match?({:ok, _, _}, split_project(content))

  defp structural_line?(line) do
    {_depth, content} = indent(line)
    structural?(content)
  end

  defp task?("-"), do: true
  defp task?(<<b, c, _rest::binary>>) when b in [?-, ?*, ?+] and c in [?\s, ?\t], do: true
  defp task?(_content), do: false

  defp task_body("-"), do: ""
  defp task_body(<<_bullet, _space, rest::binary>>), do: rest

  # The project colon is the last one with only tags after it, so a colon
  # in the name stays in the name and a tag before the colon stays there too.
  defp split_project(content) do
    content
    |> :binary.matches(":")
    |> Enum.reverse()
    |> Enum.find_value(fn {index, _len} ->
      name = binary_part(content, 0, index)
      suffix = binary_part(content, index + 1, byte_size(content) - index - 1)

      case tags_only(suffix) do
        {:ok, tags} -> {:ok, name, tags}
        :error -> nil
      end
    end) || :error
  end

  defp tags_only(text), do: consume_tags(String.trim_leading(text), [])

  defp consume_tags("", acc), do: {:ok, Enum.reverse(acc)}

  defp consume_tags(<<"@", rest::binary>>, acc) do
    case take_tag(rest) do
      {:ok, name, value, rest} -> consume_tags(String.trim_leading(rest), [{name, value} | acc])
      :error -> :error
    end
  end

  defp consume_tags(_text, _acc), do: :error

  # The text without the tags at its end, and every tag in it. `cut` is the
  # text before the run of tags being read, until something follows them.
  defp extract_tags(text), do: extract_tags(text, "", nil, [])

  defp extract_tags("", acc, cut, tags), do: {cut || acc, Enum.reverse(tags)}

  defp extract_tags(<<"@", rest::binary>> = text, acc, cut, tags) do
    with true <- tag_boundary?(acc),
         {:ok, name, value, after_tag} <- take_tag(rest) do
      tag = binary_part(text, 0, byte_size(text) - byte_size(after_tag))
      extract_tags(after_tag, acc <> tag, cut || acc, [{name, value} | tags])
    else
      _ -> extract_tags(rest, acc <> "@", nil, tags)
    end
  end

  defp extract_tags(<<c, rest::binary>>, acc, cut, tags) when c in [?\s, ?\t],
    do: extract_tags(rest, <<acc::binary, c>>, cut, tags)

  defp extract_tags(<<char::utf8, rest::binary>>, acc, _cut, tags),
    do: extract_tags(rest, <<acc::binary, char::utf8>>, nil, tags)

  defp tag_boundary?(""), do: true
  defp tag_boundary?(acc), do: String.ends_with?(acc, [" ", "\t"])

  defp tag_end?(""), do: true
  defp tag_end?(<<c, _rest::binary>>), do: c in [?\s, ?\t]

  # Values stay raw, backslashes included, so a comma can be split before it
  # is unescaped. Text right after a tag, as in `@Anna,`, makes it no tag.
  defp take_tag(text) do
    with {name, rest} when name != "" <- take_name(text, ""),
         {:ok, value, rest} <- optional_value(rest),
         true <- tag_end?(rest) do
      {:ok, name, value, rest}
    else
      _ -> :error
    end
  end

  defp optional_value(<<"(", rest::binary>>), do: take_value(rest, "")
  defp optional_value(rest), do: {:ok, nil, rest}

  # Letters, digits, and `-`, `.`, `_`, as TaskPaper has it, and emoji too.
  # Other punctuation and invisible characters end a name.
  defguardp is_name_char(c)
            when c in ?a..?z or c in ?A..?Z or c in ?0..?9 or c in [?-, ?., ?_] or c == 0xB7 or
                   (c >= 0xC0 and c not in 0x2000..0x200B and c not in 0x200E..0x203E and
                      c not in 0x2041..0x206F)

  defp take_name(<<char::utf8, rest::binary>>, acc) when is_name_char(char),
    do: take_name(rest, <<acc::binary, char::utf8>>)

  defp take_name(rest, acc), do: {acc, rest}

  defp take_value(<<"\\", char::utf8, rest::binary>>, acc) do
    take_value(rest, acc <> "\\" <> <<char::utf8>>)
  end

  defp take_value(<<")", rest::binary>>, acc), do: {:ok, acc, rest}
  defp take_value(<<"(", _rest::binary>>, _acc), do: :error
  defp take_value(<<char::utf8, rest::binary>>, acc), do: take_value(rest, acc <> <<char::utf8>>)
  defp take_value("", _acc), do: :error

  # How many columns a line is indented.
  defp indent(line), do: indent(line, 0)
  defp indent(<<"\t", rest::binary>>, columns), do: indent(rest, columns + @tab)
  defp indent(<<" ", rest::binary>>, columns), do: indent(rest, columns + 1)
  defp indent(rest, columns), do: {columns, rest}

  defp one_line(text) do
    text |> String.trim() |> String.replace(~r/[ \t]+/u, " ")
  end

  defp lines(text), do: String.split(text, ~r/\r\n|\r|\n/)
  defp strip_bom(<<"\uFEFF", rest::binary>>), do: rest
  defp strip_bom(text), do: text
end
