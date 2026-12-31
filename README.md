# markdown.nvim

Read Markdown in the buffer you're already editing. Run `:Markdown toggle`
to switch between source and a read-only preview. The cursor and visual
selection never reveal hidden markup in preview.

Requires **Neovim 0.12+** with the `markdown` and `markdown_inline` Tree-sitter
parsers. Both ship with standard Neovim builds. No external programs, Lua
dependencies, or icon fonts are required.

## Try it locally

From the project directory, open the sample file with Neovim's default settings.

```sh
nvim --clean --cmd 'set runtimepath^=.' tests/fixtures/sample.md
```

Run `:Markdown toggle` twice to preview and return to the source. To use a
local checkout from your own `init.lua`, add it to the runtime path before
plugins load.

```lua
vim.opt.runtimepath:prepend(vim.fn.expand('~/workspace/Projects/markdown.nvim'))
```

## Install

Use one of the following installation methods.

### vim.pack

```lua
vim.pack.add({ 'https://github.com/1036-ce/markdown.nvim' })
```

### lazy.nvim

```lua
{
  '1036-ce/markdown.nvim',
  cmd = 'Markdown',
}
```

If you enable automatic preview in `opts`, use `ft = 'markdown'` in place of
`cmd` so the plugin loads when you open Markdown.

## Usage

| Command | Lua |
| --- | --- |
| `:Markdown toggle` | `require('markdown').toggle()` |
| `:Markdown enable` | `require('markdown').enable()` |
| `:Markdown disable` | `require('markdown').disable()` |

Each buffer has its own switch. All windows showing that buffer share its
preview. You can search, jump, select, and yank. Yanks contain the original
Markdown, including hidden URLs and delimiters.

Preview sets `nomodifiable` and leaves `readonly` untouched. Unsaved changes
remain in the buffer and you can still use `:write` on a writable file.
Disable preview before editing. The plugin restores the original
`modifiable`, `conceallevel`, and `concealcursor` settings. If your existing
configuration conceals markup, that behavior returns too.

No mappings are installed. An optional mapping for your `init.lua` is

```lua
vim.keymap.set('n', '<leader>mp', '<cmd>Markdown toggle<cr>', { desc = 'Toggle Markdown preview' })
```

## Rendering

- Headings keep their `#` markers and the theme's Markdown heading highlights.
  Emphasis, strikethrough and inline code hide their delimiters.
- Lists keep their indentation. Nested bullets, task markers, quote bars
  and horizontal rules use Unicode characters.
- Links show their label and an arrow. Images show a symbol and alt text.
- Pipe tables get a bold header, light borders, and left, center or right
  alignment from the delimiter row. Column widths use the displayed
  text, including wide characters and inline formatting.
- Both code fences and the language label are hidden, leaving the two
  rows in place. Code syntax highlighting uses Neovim's active Tree-sitter highlighter
  and the parser for that language, when available.

The source, line count, folding and `wrap` settings stay intact. Hidden
characters can change where long lines wrap. There is no math typesetting,
diagram rendering or image decoding.

### Tables

Try `:edit tests/fixtures/tables.md` and `:Markdown toggle` from the project root.

```text
│ Name  │ Lang │ Count │
├───────┼──────┼───────┤
│ 中文  │ Lua  │     2 │
│ Git ↗ │  sh  │   100 │
│ A|B   │  no  │     7 │
│ 🚀    │  Go  │     6 │
```

Outer pipes are optional. Use `\|` for a literal pipe inside a cell. Short
rows get empty cells and extra cells expand the table. Tables inside lists
and quotes retain their indentation. Fenced examples stay literal.

Wide tables keep their full content. With `wrap` enabled, a row can continue
on the next screen line. Use `:setlocal nowrap` for horizontal scrolling.

## Configuration

No `setup()` call is required. The defaults are

```lua
require('markdown').setup({
  enabled = false, -- true opens supported buffers in read-only preview
  filetypes = { 'markdown' },
  headings = true,
  tables = true,
  code_blocks = true,
  links = true, -- includes images
  checkboxes = true,
  symbols = {
    bullets = { '•', '◦', '▪' },
    checkbox = { '☐', '☑' },
    quote = '│',
    rule = '─',
    link = '↗',
    image = '▧',
  },
})
```

Each symbol must be one character. Deeper lists reuse the last bullet.
Additional filetypes are parsed as Markdown. Only standard Markdown is
tested. A missing Markdown parser leaves the buffer in source mode.

### Colors

Override any group with `vim.api.nvim_set_hl`. For example,

```lua
vim.api.nvim_set_hl(0, 'MarkdownPreviewHeading1', { fg = '#89b4fa', bold = true })
vim.api.nvim_set_hl(0, 'MarkdownPreviewBullet', { link = 'Identifier' })
```

All groups use the `MarkdownPreview` prefix followed by one of
`Heading1` through `Heading6`, `Bold`, `Italic`, `Strike`, `Code`, `CodeBlock`,
`TableHeader`, `TableBorder`, `Bullet`, `Checked`, `Unchecked`, `Quote`, `Rule`,
`Link` or `Image`.

## Development

The plugin registers a command at startup. The first preview loads the
renderer. A decoration provider places ephemeral extmarks over the ranges
Neovim redraws. It uses the block tree and looks up overlapping inline
trees by position. Closing the last preview removes the provider and its
window hooks. There are no polling timers or cursor-movement listeners.

The first visible row of a table triggers a single width calculation for
the whole table. Widths are cached until its buffer changes or preview
ends. Only redrawn rows receive borders and padding. Neovim 0.12 needs
one empty inline extmark per preview buffer to display these temporary
decorations. The plugin removes it when you disable preview.

Neovim 0.12 normally conceals whole fence lines. To preserve those rows,
`state.lua` temporarily suspends the two Markdown highlight queries on the
buffer's own highlighter. This integration uses internal Neovim fields
and should be checked when upgrading Neovim. Global queries and code
language queries stay in place.

Run the headless tests and the benchmark from the project root.

```sh
nvim -u tests/minimal_init.lua --headless -i NONE -n +'luafile tests/run.lua'
BENCHMARK=1 nvim -u tests/minimal_init.lua --headless -i NONE -n +'luafile tests/run.lua'
```

The benchmark builds 10,000 lines and checks the visible text after 100
jumps of 90 lines in a 100 × 50 grid. First preview includes module loading,
initial parsing and drawing. Full redraw includes Neovim's parsing and
highlighting. Provider time measures the plugin's redraw callbacks alone.
The local targets are under 50 ms for first preview and under 5 ms of
plugin rendering per frame. Timing varies with the machine and document.
Additional runs measure first preview and cached redraws for tables with
1,000 and 10,000 data rows. Very large tables can exceed the first-preview
target because the widest cell may be far outside the viewport.

## License

[MIT](LICENSE)
