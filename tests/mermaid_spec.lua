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
-- Test the actual cursor on the grid. Every row of an active diagram
-- uses the same source fence, so a buffer line number can't prove this.
local function at(keys, row, col, glyph)
  vim.cmd('normal ' .. keys)
  redraw()
  local r, c = vim.fn.winline(), vim.fn.wincol()
  eq({ row, col, glyph }, { r, c, vim.fn.screenstring(r, c) }, keys .. ' on ' .. screen(r))
end
local saved = vim.wo.virtualedit
at('j', 2, 6, '┌')
at('l', 2, 7, '─')
at('h', 2, 6, '┌')
at('gj', 3, 6, '│')
at('w', 3, 8, '读')
at('l', 3, 10, '取')
at('w', 3, 13, 'M')
at('e', 3, 20, 'n')
at('2b', 3, 8, '读')
at('$', 3, 22, '│')
at('0', 3, 6, '│')
at('2j', 5, 14, '│')
at('j', 6, 14, '▼')
at('w', 8, 9, '解')
at('8j0', 16, 7, '┌')
at('j', 17, 7, '│')
at('w', 17, 9, '是')
at('w', 17, 24, '否')
at('b', 17, 9, '是')
at('j$', 18, 22, '▼')
at('gk', 17, 22, '│')
at('5j0', 22, 1, 'b')
eq(saved, vim.wo.virtualedit)
at('4j0', 26, 1, '│')
at('w', 26, 3, '读')
at('2w', 26, 23, '解')
at('h', 26, 21, '│')
at('h', 26, 20, '▶')
move('4j', 17)
move('29k', 1)
eq(saved, vim.wo.virtualedit)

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
move('22j', 11)
move('22k', 1)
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

-- Moving the anchor may change the number column, but all diagram cells
-- (including the background after short rows) should stay identical.
local number, relative, cursorline = vim.wo.number, vim.wo.relativenumber, vim.wo.cursorline
vim.wo.number, vim.wo.relativenumber, vim.wo.cursorline = true, true, true
preview(source)
local offset = vim.fn.getwininfo(api.nvim_get_current_win())[1].textoff
local function diagram_grid()
  local grid = {}
  for row = 2, 21 do
    for col = offset + 1, vim.o.columns do
      grid[#grid + 1] = { vim.fn.screenstring(row, col), vim.fn.screenattr(row, col) }
    end
  end
  return grid
end
local initial = diagram_grid()
for _, key in ipairs({ 'j', 'j', 'j', 'j', 'k', 'k', 'k' }) do
  vim.cmd('normal ' .. key)
  vim.cmd('redraw')
  assert(vim.deep_equal(initial, diagram_grid()), 'diagram changed during ' .. key)
end
md.disable()
vim.wo.number, vim.wo.relativenumber, vim.wo.cursorline = number, relative, cursorline

-- A diagram at either end must be reachable even without adjacent text.
local long = vim.deepcopy(td)
for i = 1, 80 do long[#long + 1] = 'row ' .. i end
vim.list_extend(long, td)
preview(long, { tables = false })
at('j0', 2, 6, '│')
move('19j', 8)
move('20k', 1)
move('119j', #long - #td + 1)
local found = false
for row = 1, api.nvim_win_get_height(0) do
  if screen(row):find('│ 渲染内容 │', 1, true) then found = true end
end
assert(found, 'last diagram not visible')
move('20k', #long - #td)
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
local expected = vim.split(pixels, '\n')
move('39j', #joined)
move('39k', 1)
vim.o.lines = 22
redraw()
local function check_row(key, i)
  vim.cmd('normal ' .. key)
  redraw()
  local row = vim.fn.winline()
  eq(expected[i], screen(row), key .. ' diagram line ' .. i)
  assert(row <= api.nvim_win_get_height(0))
  assert(not grid():find('flowchart', 1, true))
end
for i = 2, 40 do check_row('j', i) end
for i = 39, 1, -1 do check_row('k', i) end
vim.o.lines = height
redraw()
eq('after', screen(40))
md.disable()
eq(joined, api.nvim_buf_get_lines(buf, 0, -1, false))

-- Preserve the source position of each label, including two identical
-- labels in a chain, CJK text, and the label on a dotted edge.
local repeated = {
  'before', '```mermaid', 'flowchart TD',
  '  A["中文 Go"] --> B["中文 Go"]', '  B -->|下一步| C["完成"]',
  '```', 'after',
}
preview(repeated, { tables = false })
at('j3w', 8, 6, '中')
vim.cmd('topleft vsplit')
redraw()
at('l', 8, 8, '文')
at('j', 9, 8, '─')
vim.cmd('close')
redraw()
eq('中', vim.fn.screenstring(vim.fn.winline(), vim.fn.wincol()))
vim.o.columns = 80
redraw()
at('l', 8, 8, '文')
vim.o.columns = columns
redraw()
at('w', 8, 11, 'G')
md.disable()
eq({ 4, repeated[4]:find('Go"]$', 1) - 1 }, api.nvim_win_get_cursor(0))
eq(saved, vim.wo.virtualedit)
preview(repeated)
at('j5w', 10, 11, '下')
md.disable()
eq({ 5, repeated[5]:find('下一步', 1, true) - 1 }, api.nvim_win_get_cursor(0))

preview(joined)
move('19j0w', 2)
eq('关', vim.fn.screenstring(vim.fn.winline(), vim.fn.wincol()))
move('e', 2)
md.disable()
eq({ 8, joined[8]:find('据', 1, true) - 1 }, api.nvim_win_get_cursor(0))
eq(saved, vim.wo.virtualedit)
md.enable()
redraw()
eq('据', vim.fn.screenstring(vim.fn.winline(), vim.fn.wincol()), 'toggle back into label')
move('h', 2)
eq('数', vim.fn.screenstring(vim.fn.winline(), vim.fn.wincol()))
md.disable()
eq({ 8, joined[8]:find('数', 1, true) - 1 }, api.nvim_win_get_cursor(0))
eq(saved, vim.wo.virtualedit)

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

-- Regression cases for graphs that used to fall back to literal text.
local function graph(body, direction)
  local lines = { 'before', '```mermaid', 'flowchart ' .. (direction or 'TD') }
  vim.list_extend(lines, body)
  vim.list_extend(lines, { '```', 'after' })
  preview(lines)
  local text = grid()
  assert(not text:find('flowchart', 1, true), vim.inspect(body))
  return text, lines
end

local cycle = graph({ 'A[Read] --> B{Ready?}', 'B -- yes --> C[Write]', 'C -.retry.-> A' })
assert(cycle:find('│ yes', 1, true))
assert(cycle:find('┌┄.*▶%[ Read %]'))
assert(cycle:find('└┄.*retry┄%[ Write %]'))
move('j0w', 2)
eq('R', vim.fn.screenstring(vim.fn.winline(), vim.fn.wincol()))
md.disable()

local both = graph({ 'A <--> B', 'B <--> C', 'C --> A' })
assert(both:find('▲') and both:find('▼') and both:find('▶'))
md.disable()

local horizontal = graph({ 'A[读] <--> B[检查] --> C[输出]', 'C -.retry.-> A' }, 'LR')
assert(horizontal:find('◀─▶', 1, true) and horizontal:find('┄retry┄', 1, true))
assert(horizontal:find('▼', 1, true))
md.disable()

local incoming = graph({ 'A --> B', 'C --> B' })
assert(incoming:find('▼') and incoming:find('▶'))
md.disable()

local partial = graph({ 'A --> B --> E', 'A --> C --> E', 'A --> D --> F' })
eq(1, select(2, partial:gsub('%[ E %]', '')))
assert(partial:find('◀', 1, true) or partial:find('▶', 1, true))
md.disable()

local fan = graph({ 'A[输入一] --> M[汇合]', 'B[输入二] --> M', 'C --> M',
  'M --> D[输出一]', 'M --> E[输出二]', 'style M fill:#fef3c7,stroke-width:3px' }, 'LR')
assert(fan:find('┼──▶[ 汇合 ]──┤', 1, true))
assert(fan:find('──▶[ 输出二 ]', 1, true))
eq(1, select(2, fan:gsub('汇合', '')))
local row = screen(4)
local accent = vim.fn.strdisplaywidth(row:match('^(.-)汇合')) + 1
local normal = vim.fn.strdisplaywidth(row:match('^(.-)B %]')) + 1
assert(vim.fn.screenattr(4, accent) ~= vim.fn.screenattr(4, normal))
move('3j0w', 2)
move('w', 2)
eq('汇', vim.fn.screenstring(vim.fn.winline(), vim.fn.wincol()))
assert(vim.fn.screenattr(4, accent) ~= vim.fn.screenattr(4, normal), 'active row lost its accent')
md.disable()

local grouped, raw = graph({ 'S --> A', 'subgraph W["写入阶段"]', 'A --> B[提交]', 'end',
  'B --> C', 'style B fill:#dcfce7,stroke:#16a34a,color:#111' })
assert(grouped:find('╭─ 写入阶段', 1, true) and grouped:find('╰─', 1, true))
move('j2w', 2)
eq('写', vim.fn.screenstring(vim.fn.winline(), vim.fn.wincol()))
md.disable()
eq({ 5, raw[5]:find('写', 1, true) - 1 }, api.nvim_win_get_cursor(0))

local semis = 'graph LR; A(["a --> b"]) -->|"通过"| B["Vec&lt;中文&gt;"]'
preview({ '```mermaid', semis, '```' })
assert(screen(1):find('╭', 1, true))
assert(screen(2):find('a --> b', 1, true) and screen(2):find('─通过─▶', 1, true))
assert(screen(2):find('Vec<中文>', 1, true))
move('j$b', 1)
move('b', 1)
eq('中', vim.fn.screenstring(vim.fn.winline(), vim.fn.wincol()))
md.disable()
eq({ 2, semis:find('中', 1, true) - 1 }, api.nvim_win_get_cursor(0))

-- The active row can travel beyond twice the window height.
local chain = { 'before', '```mermaid', 'flowchart TD' }
for i = 1, 16 do chain[#chain + 1] = ('N%d --> N%d'):format(i, i + 1) end
vim.list_extend(chain, { '```', 'after' })
vim.o.lines = 22
preview(chain)
move('49j', 2)
eq('[ N17 ]', vim.trim(screen(vim.fn.winline())))
move('48k', 2)
eq('[ N1 ]', vim.trim(screen(vim.fn.winline())))
md.disable()
vim.o.lines = height

-- Invalid syntax, disconnected components and unsupported directives stay literal.
for _, body in ipairs({
  { 'A --> B', 'C --> D' }, { 'A --> B', 'C --> D --> C' },
  { 'A -->' }, { 'A --> B', 'style B fill:red' },
  { 'subgraph group', 'A --> B' }, { 'A --> A' }, { ('x'):rep(513) },
  { 'subgraph one', 'subgraph two', 'A --> B', 'end', 'end' },
  { 'A --> B', 'A --> C', 'C -.missing end-> B' },
  { 'A --> B', 'click A "https://example.org"' },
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
