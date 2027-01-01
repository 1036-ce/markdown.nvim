local api, md = vim.api, require('markdown')
local columns, height = vim.o.columns, vim.o.lines
vim.cmd('enew')
local buf = api.nvim_get_current_buf()
vim.bo.filetype = 'markdown'
local function preview(lines, opts)
  md.setup(opts)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  api.nvim_win_set_cursor(0, { 1, 0 })
  assert(md.enable())
  redraw()
end
local function move(keys, row)
  vim.cmd('normal ' .. keys)
  redraw()
  eq(row, vim.fn.line('.'), keys)
end
local td = {
  '```mermaid', 'flowchart TD',
  '  A[读取 Markdown] --> B[解析语法树]',
  '  B --> C{是否开启渲染}',
  '  C -->|是| D[渲染内容]',
  '  C -->|否| E[显示原文]',
  '```',
}
local lr = vim.deepcopy(td)
lr[2] = 'flowchart LR'
local source = { 'before', unpack(td) }
table.insert(source, 'between')
vim.list_extend(source, lr)
table.insert(source, 'after')
preview(source)
local tick = api.nvim_buf_get_changedtick(buf)
eq('     ┌───────────────┐', screen(2))
eq('     │ 读取 Markdown │', screen(3))
eq('             │', screen(5))
eq('             ▼', screen(6))
eq('     ◇──────────────◇', screen(12))
eq('     │ 是否开启渲染 │', screen(13))
eq('             │', screen(15))
eq('      ┌──────┴───────┐', screen(16))
eq('      │ 是           │ 否', screen(17))
eq('      ▼              ▼', screen(18))
eq('│ 渲染内容 │   │ 显示原文 │', screen(20))
eq('between', screen(22))
eq('│ 读取 Markdown ├──▶│ 解析语法树 ├──▶│ 是否开启渲染 ├─┤', screen(26))
assert(screen(24):find('┌─是─▶│ 渲染内容 │', 1, true))
assert(screen(28):find('└─否─▶│ 显示原文 │', 1, true))
eq('after', screen(30))
move('j', 9)
move('j', 17)
move('2k', 1)

-- Each split makes its own decision about how much of the graph fits.
local wide = api.nvim_get_current_win()
vim.cmd('topleft 19vsplit')
redraw()
assert(screen(3):match('^flowchart TD') and screen(3):find('│ 读取 Markdown │', 1, true))
eq(22, vim.fn.screenpos(wide, 9, 1).row)
move('j', 3)
vim.cmd('close')
vim.o.columns = 45
redraw()
eq('between', screen(22))
eq('flowchart LR', screen(24))
move('2j', 11)
move('2k', 1)
vim.o.columns = columns
vim.o.lines = 15
redraw()
eq('[ 读取 Markdown ]', vim.trim(screen(2)))
eq('│', vim.trim(screen(3)))
eq('▼', vim.trim(screen(4)))
vim.o.lines = height
redraw()
eq('after', screen(30))
md.toggle()
redraw()
eq('flowchart TD', screen(3))
eq('between', screen(9))
md.toggle()
redraw()
eq('after', screen(30))
md.disable()
eq(tick, api.nvim_buf_get_changedtick(buf))
eq(source, api.nvim_buf_get_lines(buf, 0, -1, false))

-- A diagram at either end must be reachable even without adjacent text.
local long = vim.deepcopy(td)
for i = 1, 80 do long[#long + 1] = 'row ' .. i end
vim.list_extend(long, td)
preview(long, { tables = false })
move('j', 8)
move('k', 1)
move('81j', #long)
local found = false
for row = 1, api.nvim_win_get_height(0) do
  if screen(row):find('│ 渲染内容 │', 1, true) then found = true end
end
assert(found, 'last diagram not visible')
move('k', #long - #td)
md.disable()

preview({ '~~~mermaid', 'graph LR;', '%% comment', 'A["中文"] --> B --> C;', '~~~', 'end' })
eq('│ 中文 ├──▶│ B ├──▶│ C │', screen(2))
eq('end', screen(4))
md.disable()

-- The first screenful contains more blocks than the source viewport.
local compact = {}
for i = 1, 13 do
  vim.list_extend(compact, {
    '```mermaid', 'graph LR', '%% memo', 'A --> B --> C', '```', '**end ' .. i .. '**',
  })
end
preview(compact)
for _ = 1, 2 do
  eq('end 12', screen(48))
  redraw()
end
md.disable()

-- Parallel paths with different strokes and labels share a single
-- successor. Check the actual grid and both halves in a small window.
local joined = {
  'before', '```mermaid', 'flowchart TD',
  'A["开始 → 读取"] --> B --> C --> D --> E',
  'E -->|内容| F["正文"]', 'E -->|有索引时| G["Index"]',
  'F --> H["Merge"]', 'G -.关联数据.-> H',
  'H -->|Stream| I --> J --> K --> L -->|Result| M["完成"]',
  '```', 'after',
}
preview(joined)
local function grid()
  local text = {}
  for row = 1, api.nvim_win_get_height(0) do text[row] = screen(row) end
  return table.concat(text, '\n')
end
local pixels = grid()
eq('[ 开始 → 读取 ]', vim.trim(screen(2)))
eq('│', vim.trim(screen(3)))
eq('▼', vim.trim(screen(4)))
eq('│', vim.trim(screen(15)))
assert(screen(16):find('┌.*┴.*┐'))
assert(screen(17):find('│ 内容 +│ 有索引时'))
assert(screen(18):match('^ +▼ +▼$'))
assert(screen(20):find('│ +┊ 关联数据'))
assert(screen(21):find('└.*┬.*┘'))
eq('│', vim.trim(screen(22)))
eq('▼', vim.trim(screen(23)))
eq('[ Merge ]', vim.trim(screen(24)))
eq('│ Stream', vim.trim(screen(25)))
eq('▼', vim.trim(screen(26)))
eq(1, select(2, pixels:gsub('Merge', '')))
eq('[ 完成 ]', vim.trim(screen(39)))
eq('after', screen(40))
move('j', #joined)
move('k', 1)
vim.o.lines = 22
redraw()
move('j', 2)
assert(grid():find('开始 → 读取', 1, true))
move('j', #joined - 1)
assert(grid():find('└.*┬.*┘'), 'join hidden when moving down')
assert(grid():find('[ 完成 ]', 1, true))
move('j', #joined)
move('k', #joined - 1)
move('k', 2)
assert(grid():find('开始 → 读取', 1, true), 'top hidden when moving up')
move('k', 1)
vim.o.lines = height
redraw()
eq('after', screen(40))
md.disable()
eq(joined, api.nvim_buf_get_lines(buf, 0, -1, false))

preview({ '```mermaid', 'graph TB', 'A -.->|等待| B --> C', '```' })
eq('┊ 等待', vim.trim(screen(2)))
eq('▼', vim.trim(screen(3)))
eq('[ B ]', vim.trim(screen(4)))
eq('│', vim.trim(screen(5)))
eq('▼', vim.trim(screen(6)))
md.disable()

preview({ '```mermaid', 'flowchart TD', 'A --> B', 'A --> C', '```' })
eq('│', vim.trim(screen(4)))
assert(screen(5):find('┌.*┴.*┐'))
eq('│       │', vim.trim(screen(6)))
eq('▼       ▼', vim.trim(screen(7)))
md.disable()

-- Invalid syntax, disconnected components, partial joins and cycles stay literal.
for _, body in ipairs({
  { 'A --> B --> A' }, { 'A --> B', 'C --> B' }, { 'A --> B', 'C --> D' },
  { 'A --> B', 'C --> D --> C' }, { 'A -->' }, { 'A --> B', 'style B fill:red' },
  { 'subgraph group', 'A --> B', 'end' }, { 'A --> A' }, { ('x'):rep(513) },
  { 'A --> B --> D', 'A --> C --> D', 'D -.loop.-> B' },
  { 'A --> B --> E', 'A --> C --> E', 'A --> D --> F' },
  { 'A --> B', 'A --> C', 'C -.missing end-> B' },
}) do
  local lines = { 'before', '```mermaid', 'flowchart TD' }
  vim.list_extend(lines, body)
  table.insert(lines, '```')
  preview(lines)
  eq('flowchart TD', screen(3), vim.inspect(body))
  move('j', 3)
  md.disable()
end

preview({ '```mermaid', 'sequenceDiagram', 'A->>B: ok', '```' })
eq('sequenceDiagram', screen(2))
md.disable()
preview({ '```mermaid', 'flowchart TD', 'A --> B' })
eq('flowchart TD', screen(2))
md.disable()
preview({ '```text', 'flowchart TD', 'A --> B', '```' })
eq('flowchart TD', screen(2))
md.disable()
preview(td, { mermaid = false })
eq('flowchart TD', screen(2))
md.disable()
preview(td, { code_blocks = false })
eq('```mermaid', screen(1))
md.disable()
md.setup()
