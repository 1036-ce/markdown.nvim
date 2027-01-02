local api = vim.api
local md = require('markdown')
md.setup()
vim.cmd('edit tests/fixtures/tables.md')
local buf = api.nvim_get_current_buf()
local source = api.nvim_buf_get_lines(buf, 0, -1, false)
local tick = vim.b.changedtick
local function marks()
  local ns = api.nvim_get_namespaces()['markdown.preview']
  return api.nvim_buf_get_extmarks(buf, ns, 0, -1, {})
end

md.enable()
redraw()
local expected = {
  [1] = '│ Name  │ Lang │ Count │',
  [2] = '├───────┼──────┼───────┤',
  [3] = '│ 中文  │ Lua  │     2 │',
  [4] = '├───────┼──────┼───────┤',
  [5] = '│ Git ↗ │  sh  │   100 │',
  [6] = '├───────┼──────┼───────┤',
  [7] = '│ A|B   │  no  │     7 │',
  [8] = '├───────┼──────┼───────┤',
  [9] = '│ 🚀    │  Go  │     6 │',
  [11] = '│ A │ B │ C │   │',
  [12] = '├───┼───┼───┼───┤',
  [13] = '│ 1 │   │ 3 │   │',
  [14] = '├───┼───┼───┼───┤',
  [15] = '│ x │ y │   │   │',
  [16] = '├───┼───┼───┼───┤',
  [17] = '│ a │ b │ c │ d │',
  [18] = '├───┼───┼───┼───┤',
  [19] = '│ a │   │ z │   │',
  [21] = '│ │ A │ B │',
  [22] = '│ ├───┼───┤',
  [23] = '│ │ 1 │ 2 │',
  [27] = '  │ A │ B │',
  [28] = '  ├───┼───┤',
  [29] = '  │ 1 │ 2 │',
  [32] = '| A | B |',
  [33] = '|---|---|',
  [34] = '| 1 | 2 |',
  [37] = '│ A   │ B   │',
  [38] = '├─────┼─────┤',
  [39] = '│ one │ two │',
  [40] = '├─────┼─────┤',
  [41] = '│     │     │',
  [42] = '├─────┼─────┤',
  [43] = '│ x   │ y   │',
}
for row, text in pairs(expected) do
  eq(text, screen(row), 'table row ' .. row)
end
assert(vim.fn.screenattr(1, 3) ~= vim.fn.screenattr(1, 1), 'header and border styles')
assert(vim.fn.screenattr(3, 11) ~= vim.fn.screenattr(3, 3), 'bold in cell')
eq(1, #marks(), 'only the empty inline anchor should persist')
api.nvim_win_set_cursor(0, { 4, 8 })
vim.cmd('normal! yy')
eq(source[4] .. '\n', vim.fn.getreg('"'))
md.disable()
redraw()
eq(0, #marks())
eq(tick, vim.b.changedtick)
for i, text in ipairs(source) do
  eq(text, screen(i), 'restored source row ' .. i)
end

md.setup({ tables = false })
md.enable()
redraw()
eq(source[1], screen(1))
eq(source[2], screen(2))
eq(0, #marks())
md.disable()

md.setup()
vim.cmd('enew')
vim.bo.filetype = 'markdown'
api.nvim_buf_set_lines(0, 0, -1, false, {
  '  abc | def', '  ---|---', '中文|xy', ' |x|y|', '', 'plain | text', '',
  '> a | b', '> ---|---', '> 1 | 2', '> 3 | 4',
})
md.enable()
redraw()
eq('  │ abc  │ def │', screen(1))
eq('  │ 中文 │ xy  │', screen(3))
eq('  ├──────┼─────┤', screen(4))
eq('  │ x    │ y   │', screen(5))
eq('plain | text', screen(7))
eq('│ ├───┼───┤', screen(12), 'body divider retains the quote prefix')
eq('│ │ 3 │ 4 │', screen(13))
md.disable()

vim.cmd('enew')
vim.bo.filetype = 'markdown'
local rows = { 'A | B', '--- | ---:' }
for _ = 1, 150 do
  rows[#rows + 1] = 'one | 1'
end
rows[#rows + 1] = '**widest** | 999'
for _ = 1, 55 do
  rows[#rows + 1] = ''
end
vim.list_extend(rows, { 'X | Y', '--- | ---', 'a | b' })
api.nvim_buf_set_lines(0, 0, -1, false, rows)
md.enable()
redraw()
eq('│ A      │   B │', screen(1), 'offscreen cell determines width')
local state = require('markdown.state').active[api.nvim_get_current_buf()]
local layout = state.tables[0]
eq(1, vim.tbl_count(state.tables), 'only visible tables measured')
api.nvim_win_set_cursor(0, { 88, 0 })
vim.cmd('normal! zt')
redraw()
eq('│ one    │   1 │', screen(1))
assert(layout == state.tables[0], 'scrolling should reuse the same column widths')
md.disable()
api.nvim_buf_set_lines(0, 152, 153, false, { 'xx | 12' })
vim.cmd('normal! ggzt')
md.enable()
redraw()
eq('│ A   │  B │', screen(1), 'edit invalidates column widths')
md.disable()

-- A wide table keeps the full cell text and the existing window settings.
vim.cmd('enew')
vim.bo.filetype = 'markdown'
local wide = ('w'):rep(120)
api.nvim_buf_set_lines(0, 0, -1, false, { 'a | b', '---|---', wide .. '|end' })
vim.wo.wrap = true
md.enable()
redraw()
eq(true, vim.wo.wrap)
eq(90, vim.fn.strdisplaywidth(screen(2)), 'leave room beside the table')
eq('│ ' .. ('w'):rep(80) .. ' │ end │', screen(3))
eq('│ ' .. ('w'):rep(40) .. (' '):rep(40) .. ' │     │', screen(4))
vim.o.columns = 160
redraw()
eq(100, vim.fn.strdisplaywidth(screen(2)), 'default maximum width')
eq('│ ' .. ('w'):rep(90) .. ' │ end │', screen(3))
eq('│ ' .. ('w'):rep(30) .. (' '):rep(60) .. ' │     │', screen(4))
vim.o.columns = 100
redraw()
eq(wide .. '|end', api.nvim_buf_get_lines(0, 2, 3, false)[1])
vim.wo.wrap = false
redraw()
eq(false, vim.wo.wrap)
eq('│ ' .. ('w'):rep(98), screen(3))
md.disable()
vim.wo.wrap = true

-- A custom limit changes the layout, never the actual window's wrap column.
md.setup({ table_max_width = 50 })
md.enable()
redraw()
eq(50, vim.fn.strdisplaywidth(screen(1)))
for i = 3, 5 do
  eq('│ ' .. ('w'):rep(40) .. (i == 3 and ' │ end │' or ' │     │'), screen(i))
end
md.disable()
md.setup({ table_max_width = 0 })
md.enable()
redraw()
eq(100, vim.fn.strdisplaywidth(screen(2)), 'zero allows the full window width')
md.disable()
md.setup({ table_max_width = 4 })
api.nvim_buf_set_lines(0, 0, -1, false, { 'A|B', '---|---', '中文|🙂' })
md.enable()
redraw()
eq('├──┼──┤', screen(2), 'minimum width preserves both columns')
eq('│中│🙂│', screen(3))
eq('│文│  │', screen(4))
md.disable()
for _, invalid in ipairs({ -1, 1.5, '100' }) do
  eq(false, pcall(md.setup, { table_max_width = invalid }))
end
md.setup()

-- Cursor-only redraws must use the same wrapped row positions as a full draw.
vim.cmd('enew')
vim.bo.filetype = 'markdown'
local columns = vim.o.columns
vim.o.columns = 32
local data = ('x'):rep(27)
api.nvim_buf_set_lines(0, 0, -1, false, {
  'a|b', '---|---', data .. '|z', 'b|c', '', 'after',
})
md.enable()
redraw()
local function snapshot()
  local result = {}
  for i = 1, 12 do
    result[i] = screen(i)
  end
  return result
end
local before = snapshot()
vim.cmd('normal! 4G')
vim.cmd('redraw')
eq(before, snapshot(), 'moving across wrapped rows must not erase lines')
eq(3, vim.fn.screenpos(0, 3, 1).row, 'wrapped body position')
eq('│ ' .. ('x'):rep(24) .. ' │ z │', screen(3))
eq('│ xxx                      │   │', screen(4))
eq(screen(2), screen(5), 'separator follows the complete data row')
eq('│ b                        │ c │', screen(6))
eq('after', screen(8), 'no separator after the last row')
vim.o.columns = 35
redraw()
eq('│ ' .. data .. ' │ z │', screen(3), 'exact fit must not wrap')
eq('after', screen(7))
vim.o.columns = 32
vim.wo.wrap = false
vim.cmd('normal! 3G$')
redraw()
assert(screen(3):find('z') and screen(5):find('c'), 'horizontal scrolling lost a column')
eq(screen(2), screen(4), 'divider must scroll with the columns')
md.disable()
local table_ns = api.nvim_get_namespaces()['markdown.table.' .. api.nvim_get_current_win()]
eq(0, #api.nvim_buf_get_extmarks(0, table_ns, 0, -1, {}), 'wide marks after disable')
vim.wo.wrap = true

-- Scroll without forced redraws. The cursor must stay on the same data
-- as the rendered screen, even when the widest cell has left the window.
local long = { 'ID|Name', '---|---' }
for id = 1, 120 do
  long[#long + 1] = ('%03d|%s'):format(id, id == 1 and data or 'ok')
end
api.nvim_buf_set_lines(0, 0, -1, false, long)
vim.cmd('normal! gg')
md.enable()
redraw()
for _, key in ipairs({ 'j', 'k' }) do
  for _ = 1, 90 do
    vim.cmd('normal! ' .. key)
    vim.cmd('redraw')
    local line = vim.fn.line('.')
    if line > 2 then
      local row = vim.fn.screenpos(0, line, 1).row
      assert(row > 0 and screen(row):find(('│ %03d │'):format(line - 2), 1, true),
        'scrolling lost table row ' .. line)
    end
  end
end
local active_marks = api.nvim_buf_get_extmarks(0, table_ns, 0, -1, {})
assert(#active_marks > 0, 'missing table layout marks')
for _, item in ipairs(active_marks) do
  assert(item[2] <= vim.fn.line('w$') + 1, 'stale marks below the viewport')
end
md.disable()
vim.o.columns = columns

-- Both long columns can continue, keeping their independent alignments.
vim.cmd('enew')
vim.bo.filetype = 'markdown'
local mixed = {
  '| ID | 说明 | Text | N |', '|---|:---:|---|---:|',
  '| 1 | 中文🙂中文🙂 | **one** two three four five | 12 |',
  '| 2 | 字 | [site](url) | 3 |', '', 'after',
}
api.nvim_buf_set_lines(0, 0, -1, false, mixed)
vim.o.columns = 37
md.enable()
redraw()
eq('│ ID │    说明    │ Text       │  N │', screen(1))
eq('├────┼────────────┼────────────┼────┤', screen(2))
eq('│ 1  │ 中文🙂中文 │ one two    │ 12 │', screen(3))
eq('│    │     🙂     │ three four │    │', screen(4))
eq('│    │            │ five       │    │', screen(5))
eq(screen(2), screen(6), 'one separator after both cells finish wrapping')
eq('│ 2  │     字     │ site ↗     │  3 │', screen(7))
assert(vim.fn.screenattr(3, 21) ~= vim.fn.screenattr(3, 25), 'missing bold in wrapped cell')
eq('after', screen(9))
vim.cmd('normal! 3Gyy')
eq(mixed[3] .. '\n', vim.fn.getreg('"'))
vim.o.columns = columns
redraw()
eq('after', screen(7), 'restored natural table height')

-- One buffer can have a wrapped table next to a full-width table.
vim.cmd('normal! gg')
vim.cmd('topleft 32vsplit')
redraw()
eq('│    │ 中文🙂  │ three    │    │', screen(4):match('^(.-)││') .. '│')
local other = vim.fn.win_getid(vim.fn.winnr('#'))
eq(7, vim.fn.screenpos(other, 6, 1).row, 'wide split height')
eq(10, vim.fn.screenpos(0, 6, 1).row, 'narrow split height')
vim.cmd('close')
md.disable()
eq(mixed, api.nvim_buf_get_lines(0, 0, -1, false))

-- Every word is reachable, even if one cell is taller than a window.
local height = vim.o.lines
vim.o.lines, vim.o.columns = 15, 32
local tokens = {}
for i = 1, 80 do
  tokens[i] = ('%04d'):format(i)
end
api.nvim_buf_set_lines(0, 0, -1, false, {
  '| ID | detail | state |', '|---|---|---|',
  '| 1 | ' .. table.concat(tokens, ' ') .. ' | ok |', '| 2 | short | yes |',
})
md.enable()
redraw()
vim.cmd('normal! 3G0')
local seen = {}
for _ = 1, 42 do
  vim.cmd('redraw')
  for row = 1, height - 1 do
    for token in screen(row):gmatch('%d%d%d%d') do
      seen[token] = true
    end
  end
  if vim.fn.line('.') == 4 then break end
  vim.cmd('normal! gj')
end
eq(#tokens, vim.tbl_count(seen), 'unreachable cell continuation')
md.disable()
vim.o.lines, vim.o.columns = height, columns

-- Changing only hidden markup must leave both wrapping and row height alone.
vim.cmd('enew')
vim.bo.filetype = 'markdown'
local function rendered_table(url, padding)
  local raw = {
    'ID | Description', '---|' .. ('-'):rep(3 + padding),
    '1 | [Go](' .. url .. ')',
    '2 | [Go](' .. url .. ') **one** two three four five six seven',
    '3 | 中文🙂' .. (' '):rep(padding) .. '|',
    '4 | xy', '', 'after',
  }
  api.nvim_buf_set_lines(0, 0, -1, false, raw)
  vim.cmd('normal! gg')
  local changed = vim.b.changedtick
  md.enable()
  local result = {}
  for _, width in ipairs({ 32, 47, 80, 32 }) do
    vim.o.columns = width
    redraw()
    result[#result + 1] = snapshot()
  end
  vim.cmd('normal! 4Gyy')
  vim.cmd('redraw')
  eq(raw[4] .. '\n', vim.fn.getreg('"'))
  eq(result[1], snapshot(), 'moving to a link must preserve the rendered table')
  md.disable()
  eq(changed, vim.b.changedtick)
  eq(raw, api.nvim_buf_get_lines(0, 0, -1, false))
  return result
end
local short = rendered_table('x', 0)
eq('│ 1  │ Go ↗                    │', short[1][3])
eq(short[1][2], short[1][4])
eq('│ 2  │ Go ↗ one two three four │', short[1][5])
eq('│    │ five six seven          │', short[1][6])
eq(short[1][2], short[1][7])
eq(short[1][2], short[1][9])
eq('after', short[1][12])
eq('after', short[3][11])
local url = 'https://example.org/' .. ('x'):rep(120)
eq(short, rendered_table(url, 110), 'hidden URL, separator and padding changed line breaks')

-- Compressed links and the preceding row's divider can share one anchor.
api.nvim_buf_set_lines(0, 0, -1, false, {
  'ID | Description', '---|---', '1 | short', '2 | [Go](' .. url .. ')', '3 | end',
})
md.enable()
redraw()
eq(screen(2), screen(4), 'divider must precede the compressed row')
eq('│ 2  │ Go ↗        │', screen(5))
eq(screen(2), screen(6), 'divider must follow the compressed row')
eq('│ 3  │ end         │', screen(7))
md.disable()

-- A viewport full of compressed rows must stay readable in both directions.
vim.o.lines, vim.o.columns = 15, 32
local links = { 'ID | Description', '---|---' }
for id = 1, 42 do
  links[#links + 1] = ('%02d | [Go](%s)'):format(id, url)
end
vim.list_extend(links, { '', 'after' })
api.nvim_buf_set_lines(0, 0, -1, false, links)
vim.cmd('normal! gg')
md.enable()
redraw()
for _, key in ipairs({ 'j', 'k' }) do
  local ids = {}
  for _ = 1, #links - 1 do
    local last
    for row = 1, vim.o.lines - 1 do
      local text = screen(row)
      if text:match('^│ %d') then
        if last then
          eq('├────┼─────────────┤', screen(row - 1), 'missing divider between compressed links')
        end
        local id = assert(tonumber(text:match('^│ (%d+) │ Go ↗        │$')), text)
        if last then
          eq(last + 1, id, 'skipped link while scrolling')
        end
        ids[id], last = true, id
      end
      assert(not text:find('xxx'), 'URL visible in table')
    end
    vim.cmd('normal! ' .. key)
    vim.cmd('redraw')
  end
  eq(42, vim.tbl_count(ids), 'unreachable link row')
end
md.disable()
vim.o.lines, vim.o.columns = height, columns

-- The last row may be the only visible line after a jump.
vim.o.columns = 32
api.nvim_buf_set_lines(0, 0, -1, false, { 'A | B', '---|---', 'x | [Go](' .. url .. ')' })
vim.cmd('normal! gg')
md.enable()
redraw()
vim.cmd('normal! Gzt')
redraw()
eq('│ x │ Go ↗ │', screen(1))
md.disable()

-- When the link target is visible its text must take up cell width.
md.setup({ links = false })
vim.cmd('normal! gg')
md.enable()
redraw()
eq('│ x │ [Go](https://example.org │', screen(3))
eq('│   │ /' .. ('x'):rep(23) .. ' │', screen(4))
md.disable()
md.setup()

-- Wrapped tables with Chinese cells keep their layout under linebreak and
-- when cursor adjustments run and the cursor leaves the table.
vim.o.columns, vim.o.lines = 35, 30
vim.wo.linebreak = true
api.nvim_buf_set_lines(0, 0, -1, false, {
  '| 字段 | 含义 |',
  '|---|---|',
  '| `file_type` | Position Delete 或 Equality Delete |',
  '| `content_size_in_bytes` | Deletion Vector 数据块大小 |',
  '| `record_count` | 删除文件记录数或删除位图中的位置数量 |',
  '| `key_metadata` | 删除文件的加密元数据 |',
  '',
  'after',
})
vim.cmd('normal! gg')
md.enable()
redraw()
for row = 1, 20 do
  local text = screen(row)
  assert(not text:find('|', 1, true) and not text:find('`', 1, true),
    'raw table source leaked under linebreak at row ' .. row .. ': ' .. text)
end
md.disable()
vim.wo.linebreak = false
vim.o.lines, vim.o.columns = height, columns
