local api, fn = vim.api, vim.fn
local md = require('markdown')
md.setup()
vim.cmd('enew')
vim.bo.filetype = 'markdown'
local columns, height = vim.o.columns, vim.o.lines
local function preview(lines)
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  api.nvim_win_set_cursor(0, { 1, 0 })
  md.enable()
  redraw()
end

-- Exercise real mappings, including counts. Verify the cursor on the grid,
-- since a source byte by itself says nothing about a wrapped table cell.
local function move(keys, row, col, glyph)
  vim.cmd('normal ' .. keys)
  vim.cmd('redraw')
  eq({ row, col }, { fn.winline(), fn.wincol() }, keys .. ' on ' .. screen(row))
  if glyph then
    eq(glyph, fn.screenstring(row, col), 'character after ' .. keys)
  end
end

local calls = 0
local function original() calls = calls + 1 end
vim.keymap.set({ 'n', 'v' }, 'j', original, { buffer = true, desc = 'original' })
preview({ '**Go** [site](https://example.org/a/b) xx', '中文🙂 end', '---', '', '~~~sh', 'echo x', '~~~', 'done' })
move('0', 1, 1, 'G')
eq(3, fn.col('.'))
move('3l', 1, 4, 's')
move('e', 1, 7, 'e')
move('2l', 1, 9, '↗')
move('l', 1, 10, ' ')
move('h', 1, 9, '↗')
move('w', 1, 11, 'x')
move('2b', 1, 4, 's')
move('$', 1, 12, 'x')
move('j', 2, 10, 'd')
move('0', 2, 1, '中')
move('2l', 2, 5, '🙂')
move('j', 4, 1)
move('j', 6, 5, ' ')
move('j', 8, 4, 'e')
move('2k', 4, 1)
eq(0, calls)
md.disable()
vim.cmd('normal j')
eq(1, calls)
eq(original, fn.maparg('j', 'x', false, true).callback)
eq('', fn.maparg('l', 'n'))
eq('', fn.maparg('gj', 'n'))
eq('', fn.maparg('<Right>', 'n'))
vim.keymap.del({ 'n', 'v' }, 'j', { buffer = true })

preview({ '**hello** **world**', 'xx' })
move('0ve', 1, 5, 'o')
vim.cmd('normal y')
eq('hello', fn.getreg('"'))
api.nvim_feedkeys(vim.keycode('<Right><Down>'), 'mx', false)
vim.cmd('redraw')
eq({ 2, 2 }, { fn.winline(), fn.wincol() })
md.disable()

vim.o.columns = 30
preview({ ('a'):rep(30) .. 'ONE', 'next', 'more' })
move('$', 1, 30, 'a')
move('l', 2, 1, 'O')
move('h', 1, 30, 'a')
move('j', 2, 3, 'E')
move('0', 2, 1, 'O')
move('j', 3, 1, 'n')
move('2k', 1, 1, 'a')
move('w', 3, 1, 'n')
move('b', 1, 1, 'a')
move('e', 2, 3, 'E')
md.disable()

-- Natural-width cells must use the displayed alignment, even without
-- outer pipes or with inline markup inside the cell.
vim.o.columns = 90
preview({ 'ID|Name', '---|---', '1|**one**', '2|[Two](x)' })
move('0', 1, 3, 'I')
move('w', 1, 8, 'N')
move('j', 3, 8, 'o')
move('j', 5, 8, 'T')
move('$', 5, 12, '↗')
move('2k', 1, 11, 'e')
md.disable()

vim.o.columns = 37
local mixed = {
  '| ID | 说明 | Text | N |', '|---|:---:|---|---:|',
  '| 1 | 中文🙂中文🙂 | **one** two three four five | 12 |',
  '| 2 | 字 | [site](url) | 3 |', '', 'after',
}
vim.wo[0][0].virtualedit = 'onemore'
preview(mixed)
local tick = vim.b.changedtick
move('0', 1, 3, 'I')
move('w', 1, 11, '说')
move('l', 1, 13, '明')
move('w', 1, 21, 'T')
move('j', 3, 21, 'o')
move('j', 4, 21, 't')
move('0', 4, 12, '🙂')
move('w', 4, 21, 't')
move('e', 4, 25, 'e')
move('b', 4, 21, 't')
move('j', 5, 21, 'f')
move('j', 7, 21, 's')
move('k', 5, 21, 'f')
move('$', 5, 24, 'e')
eq(3, fn.line('.'))
vim.cmd('normal! yy')
eq(mixed[3] .. '\n', fn.getreg('"'))
move('0', 5, 21, 'f')
vim.cmd('split')
md.disable()
for _, win in ipairs(api.nvim_list_wins()) do
  eq('onemore', vim.wo[win].virtualedit)
  eq({ 3, mixed[3]:find('five') - 1 }, api.nvim_win_get_cursor(win))
end
vim.cmd('only')
vim.wo[0][0].virtualedit = ''
eq(tick, vim.b.changedtick)
eq(mixed, api.nvim_buf_get_lines(0, 0, -1, false))

-- Consecutive hidden URLs may share an anchor and span several viewports.
vim.o.columns, vim.o.lines = 40, 15
local links = { 'ID|Description', '---|---' }
for id = 1, 36 do
  links[#links + 1] = ('%02d|[word](%s)'):format(id, ('x'):rep(140))
end
preview(links)
move('0w', 1, 8, 'D')
local function check_link(key, id)
  vim.cmd('normal ' .. key)
  vim.cmd('redraw')
  eq(('│ %02d │ word ↗      │'):format(id), screen(fn.winline()))
  eq(8, fn.wincol())
end
for id = 1, 36 do check_link('j', id) end
for id = 35, 1, -1 do check_link('k', id) end
md.disable()

preview({ links[1], links[2], '01|short', links[4] })
move('0w', 1, 8, 'D')
move('j', 3, 8, 's')
move('j', 5, 8, 'w')
move('k', 3, 8, 's')
md.disable()
vim.o.columns, vim.o.lines = columns, height
