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

### Navigation

In preview, these buffer-local Normal and Visual mode mappings follow
the displayed text. Counts work, so `3j` moves down three text rows.

| Keys | Movement |
| --- | --- |
| `h`, `l`, left and right arrows | Move by visible character, skipping hidden markup and table borders. |
| `j`, `k`, `gj`, `gk`, up and down arrows | Move by screen row, including cell continuations. Skip dividers and hidden fences. |
| `w`, `b`, `e` | Move to the next word, previous word or word end in the displayed text. |
| `0`, `$` | Move to the first or last visible character of the current screen row. |

In Normal mode, press `gf` on a link label or its `↗` to open the local
file in the current window. This also works with reference links and
wrapped table cells. Relative paths start in the directory containing the
Markdown file. A fragment such as `#intro` is ignored. Use `Ctrl-O` to
return. Outside links, `gf` keeps its native behavior. Setting `links = false`
leaves your `gf` mapping untouched.

The plugin restores previous mappings when preview ends. You can add a
toggle mapping to your `init.lua` with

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
- Mermaid flowcharts can render as Unicode diagrams in the same buffer.
- For other code blocks, the fences and language label are hidden, leaving the two
  rows in place. Code syntax highlighting uses Neovim's active Tree-sitter highlighter
  and the parser for that language, when available.

The source, line count, folding and `wrap` settings stay intact. Hidden
characters can change where long lines wrap. There is no math typesetting
or image decoding.

### Mermaid flowcharts

Put a flowchart in a top-level `mermaid` fence and run `:Markdown toggle`.
The renderer uses Lua and Neovim's display widths, including for Chinese
labels. It requires no Mermaid parser, external command or graphics protocol.

```mermaid
flowchart TD
    A[Read Markdown] --> B{Preview enabled?}
    B -->|Yes| C[Render]
    B -->|No| D[Show source]
```

Use `flowchart` or `graph` with `TD` / `TB` (top down) or `LR` (left to
right). Separate connections with newlines or semicolons.

| Syntax | Preview |
| --- | --- |
| `A[Start]`, `A(Start)`, `A{Ready?}` | Rectangular, rounded and decision nodes |
| `A --> B --> C`, `A <--> B` | Chained or bidirectional arrows |
| `A -->\|Yes\| B`, `A -- Yes --> B` | Labels beside the connecting line |
| `A -.-> B`, `A -.retry.-> B` | Dotted arrows, optionally labeled |
| `A["Vec&lt;Item&gt;"]` | Quoted labels with common HTML entities decoded |

Branches can merge into a shared node. Loops and connections that skip
nodes run along the sides of the diagram. A `╪` marks a crossing where
the two paths stay separate. For complex graphs the order in which nodes
first appear determines their placement.

```mermaid
flowchart TD
    subgraph W["Read and validate"]
        A[Read] --> B{Valid?}
        B -.retry.-> A
    end
    B -- Yes --> C(Output)
    style C fill:#dcfce7,stroke:#16a34a
```

Top-down diagrams support a single level of named `subgraph` groups.
Keep each group's nodes together in the source. Basic `style` declarations
with hexadecimal colors or a stroke width in pixels mark a node with the
theme's `DiagramAccent` highlight. The preview does not evaluate CSS.

Each split uses its own available width and height. Long top-down chains
switch to compact rows when the boxes would exceed the window height.
Use `j` and `k` to move through the diagram one screen row at a time.
`h` and `l` visit text, borders, arrows and connectors, skipping layout
padding. `0` and `$` go to the first and last visible characters on the
row. `w`, `b` and `e` follow words in node and edge labels in reading
order. Turning preview off on a label returns the cursor to that character
in the Mermaid source. Generated borders and arrows return to the opening
fence.

Unsupported syntax, nested groups, self-loops, disconnected components
and diagrams that cannot fit the available width stay as ordinary code
blocks. A block can contain up to 48 nodes, 96 edges, 128 source lines
and 512 bytes per line. Tall diagrams scroll with the buffer.

Set `mermaid = false` to keep flowcharts as code. Setting
`code_blocks = false` also disables Mermaid rendering.

### Tables

Try `:edit tests/fixtures/tables.md` and `:Markdown toggle` from the project root.

```text
│ Name  │ Lang │ Count │
├───────┼──────┼───────┤
│ 中文  │ Lua  │     2 │
├───────┼──────┼───────┤
│ Git ↗ │  sh  │   100 │
├───────┼──────┼───────┤
│ A|B   │  no  │     7 │
├───────┼──────┼───────┤
│ 🚀    │  Go  │     6 │
```

Each pair of data rows has a horizontal divider. When a cell wraps, the
divider appears after the last line of the tallest cell in that row.

Outer pipes are optional. Use `\|` for a literal pipe inside a cell. Short
rows get empty cells and extra cells expand the table. Tables inside lists
and quotes retain their indentation. Fenced examples stay literal.

With `wrap` enabled, tables keep their natural width up to **100 display
columns** by default. Each split also leaves about 10% of its text area
free on the right. The margin shrinks near 40 columns and disappears in
narrower splits. Line numbers and other gutter columns are excluded.

Set `table_max_width` to a smaller or larger column count to change the
cap. Set it to `0` to use the full available width without a margin. If
the cap is too small to show every column, the table uses the minimum
width needed for its borders and cell contents.

Short columns keep their natural width and longer columns share the
remaining space. Text wraps **inside each cell**. Line breaks and row
heights follow the displayed text. Hidden link targets, formatting
delimiters and extra padding around cells take no space.

```text
│ ID │    说明    │ Text       │  N │
├────┼────────────┼────────────┼────┤
│ 1  │ 中文🙂中文 │ one two    │ 12 │
│    │     🙂     │ three four │    │
│    │            │ five       │    │
├────┼────────────┼────────────┼────┤
│ 2  │     字     │ site ↗     │  3 │
```

Wrapped cells can place the cursor beyond the original line's end.
Preview temporarily uses window-local `virtualedit=all` for those
positions and restores the source position when you leave preview.
Selections and operators still act on the Markdown buffer, so copied
ranges can differ from the displayed text in wrapped tables.

Use `:setlocal nowrap` to keep natural column widths and scroll horizontally.
If even the borders and minimum cell widths cannot fit, the table falls
back to the window's normal overflow behavior.

## Configuration

No `setup()` call is required. The defaults are

```lua
require('markdown').setup({
  enabled = false, -- true opens supported buffers in read-only preview
  filetypes = { 'markdown' },
  headings = true,
  tables = true,
  table_max_width = 100, -- display columns, 0 uses the full window
  code_blocks = true,
  mermaid = true, -- render supported flowcharts in fenced code blocks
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
`Link`, `Image`, `DiagramNode`, `DiagramDecision`, `DiagramEdge`, `DiagramLine`,
`DiagramGroup` or `DiagramAccent`.

## Development

The plugin registers a command at startup. The first preview loads the
renderer. A decoration provider places ephemeral extmarks over the ranges
Neovim redraws. It uses the block tree and looks up overlapping inline
trees by position. Closing the last preview removes the provider and its
window hooks. There are no polling timers or cursor-movement listeners.

The first visible row of a table triggers a single width calculation for
the whole table. Widths are cached until its buffer changes or preview
ends. Window-scoped layout marks near the viewport let Neovim account
for borders, padding and wrapped rows when positioning the cursor.
Navigation reuses the renderer's conceal rules and cell layout to map
visible characters to source bytes on demand. Leaving preview clears the
layout marks and the window's cached cursor positions.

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
