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
eq('     ◇──────────────◇', screen(10))
eq('     │ 是否开启渲染 │', screen(11))
eq('      ┌──────┴───────┐', screen(13))
eq('      │ 是           │ 否', screen(14))
eq('│ 渲染内容 │   │ 显示原文 │', screen(17))
eq('between', screen(19))
eq('│ 读取 Markdown ├──▶│ 解析语法树 ├──▶│ 是否开启渲染 ├─┤', screen(23))
assert(screen(21):find('┌─是─▶│ 渲染内容 │', 1, true))
assert(screen(25):find('└─否─▶│ 显示原文 │', 1, true))
eq('after', screen(27))
move('j', 9)
move('j', 17)
move('2k', 1)

-- Each split makes its own decision about how much of the graph fits.
local wide = api.nvim_get_current_win()
vim.cmd('topleft 19vsplit')
redraw()
assert(screen(3):match('^flowchart TD') and screen(3):find('│ 读取 Markdown │', 1, true))
eq(19, vim.fn.screenpos(wide, 9, 1).row)
move('j', 3)
vim.cmd('close')
vim.o.columns = 45
redraw()
eq('between', screen(19))
eq('flowchart LR', screen(21))
move('2j', 11)
move('2k', 1)
vim.o.columns = columns
vim.o.lines = 15
redraw()
eq('flowchart TD', screen(3))
vim.o.lines = height
redraw()
eq('after', screen(27))
md.toggle()
redraw()
eq('flowchart TD', screen(3))
eq('between', screen(9))
md.toggle()
redraw()
eq('after', screen(27))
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

-- Invalid syntax, disconnected components, joins and cycles stay literal.
for _, body in ipairs({
  { 'A --> B --> A' }, { 'A --> B', 'C --> B' }, { 'A --> B', 'C --> D' },
  { 'A --> B', 'C --> D --> C' }, { 'A -->' }, { 'A --> B', 'style B fill:red' },
  { 'subgraph group', 'A --> B', 'end' }, { 'A --> A' }, { ('x'):rep(513) },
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
