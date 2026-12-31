local api = vim.api
local md = require('markdown')
md.setup()
vim.cmd('edit tests/fixtures/tables.md')
local buf = api.nvim_get_current_buf()
local source = api.nvim_buf_get_lines(buf, 0, -1, false)
local tick = vim.b.changedtick
local ns = api.nvim_get_namespaces()['markdown.preview']
local function marks()
  return api.nvim_buf_get_extmarks(buf, ns, 0, -1, {})
end

md.enable()
redraw()
local expected = {
  [1] = '│ Name  │ Lang │ Count │',
  [2] = '├───────┼──────┼───────┤',
  [3] = '│ 中文  │ Lua  │     2 │',
  [4] = '│ Git ↗ │  sh  │   100 │',
  [5] = '│ A|B   │  no  │     7 │',
  [6] = '│ 🚀    │  Go  │     6 │',
  [8] = '│ A │ B │ C │   │',
  [9] = '├───┼───┼───┼───┤',
  [10] = '│ 1 │   │ 3 │   │',
  [11] = '│ x │ y │   │   │',
  [12] = '│ a │ b │ c │ d │',
  [13] = '│ a │   │ z │   │',
  [15] = '│ │ A │ B │',
  [16] = '│ ├───┼───┤',
  [17] = '│ │ 1 │ 2 │',
  [21] = '  │ A │ B │',
  [22] = '  ├───┼───┤',
  [23] = '  │ 1 │ 2 │',
  [26] = '| A | B |',
  [27] = '|---|---|',
  [28] = '| 1 | 2 |',
  [31] = '│ A   │ B   │',
  [33] = '│ one │ two │',
  [34] = '│     │     │',
  [35] = '│ x   │ y   │',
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
  '  abc | def', '  ---|---', '中文|xy', ' |x|y|', '', 'plain | text',
})
md.enable()
redraw()
eq('  │ abc  │ def │', screen(1))
eq('  │ 中文 │ xy  │', screen(3))
eq('  │ x    │ y   │', screen(4))
eq('plain | text', screen(6))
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
local output = screen(1) .. screen(2) .. screen(3) .. screen(4) .. screen(5) .. screen(6)
assert(output:find(wide, 1, true) and output:find('end', 1, true), 'wrapped content lost')
vim.wo.wrap = false
redraw()
eq(false, vim.wo.wrap)
eq('│ ' .. ('w'):rep(98), screen(3))
md.disable()
vim.wo.wrap = true
