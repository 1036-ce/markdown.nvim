local api, fn = vim.api, vim.fn
local md = require('markdown')
local dir = fn.tempname()
fn.mkdir(dir .. '/docs', 'p')
local index = dir .. '/index.md'
local relative = dir .. '/docs/intro.md'
local absolute = dir .. '/other.md'
local spaced = dir .. '/docs/a b(1).md'
local native = dir .. '/native.txt'
local special = dir .. '/docs/中文 #100%|ok.md'
for _, file in ipairs({ relative, absolute, spaced, native, special }) do
  fn.writefile({ 'target' }, file)
end
local source = {
  '[**安装说明**](./docs/intro.md "Read me")',
  '[absolute](' .. absolute .. ')',
  '[space](<docs/a b(1).md>)',
  '[encoded](docs/a%20b(1).md#part)',
  '[one](other.md) and [two](./docs/intro.md)',
  '[more][Guide] and [manual][]',
  '', '[guide]: docs/intro.md', '[manual]: other.md', '',
  'ID|Description', '---|---',
  '1|[a long link label that wraps over two lines](./docs/intro.md)',
  '2|[first](other.md) [second](docs/intro.md)',
  '', './native.txt', '[missing](./no-such-file.md)',
  '<' .. vim.uri_from_fname(absolute) .. '>',
  '[special](docs/中文%20%23100%25%7Cok.md)',
}
fn.writefile(source, index)
vim.cmd.edit(index)
local buf = api.nvim_get_current_buf()
local columns = vim.o.columns
local calls = 0
local function original() calls = calls + 1 end
vim.keymap.set('n', 'gf', original, { buffer = buf })
md.enable()
redraw()

local function jump(row, keys, target)
  api.nvim_win_set_cursor(0, { row, 0 })
  vim.cmd('normal ' .. keys)
  vim.cmd('redraw')
  vim.cmd('normal gf')
  eq(target, api.nvim_buf_get_name(0), 'gf on line ' .. row .. ' after ' .. keys)
  vim.cmd('normal! \15') -- Ctrl-O
  eq(buf, api.nvim_get_current_buf(), 'return to preview')
  redraw()
end

jump(1, '02l', relative)
jump(1, '$', relative)
jump(2, '0', absolute)
jump(3, '$', spaced)
jump(4, '0', spaced)
jump(5, '0', absolute)
jump(5, '$', relative)
jump(6, '0', relative)
jump(6, '$', absolute)
jump(16, '0', native)
jump(18, '0', absolute)
jump(19, '$', special)
local notify, warning = vim.notify
vim.notify = function(msg) warning = msg end
api.nvim_win_set_cursor(0, { 17, 1 })
vim.cmd('normal gf')
vim.notify = notify
eq(buf, api.nvim_get_current_buf())
assert(warning and warning:find('no-such-file.md', 1, true))
eq(-1, fn.bufnr(dir .. '/no-such-file.md'))

vim.o.columns = 32
redraw()
jump(13, '0wj0', relative)
jump(13, '0wj$', relative)
jump(14, '0w', absolute)
jump(14, '$', relative)
-- A cursor placed directly on the second label can sit over the first
-- link's destination in the underlying Markdown.
vim.o.columns = 50
redraw()
api.nvim_win_set_cursor(0, { 14, 15 })
vim.cmd('redraw')
eq('s', fn.screenstring(fn.winline(), fn.wincol()))
vim.cmd('normal gf')
eq(relative, api.nvim_buf_get_name(0))
vim.cmd.buffer(buf)
eq(0, calls)
eq(source, api.nvim_buf_get_lines(buf, 0, -1, false))
eq(false, vim.bo.modified)
md.disable()
eq(original, fn.maparg('gf', 'n', false, true).callback)
vim.cmd('normal gf')
eq(1, calls)
md.setup({ links = false })
md.enable()
eq(original, fn.maparg('gf', 'n', false, true).callback)
md.disable()
md.setup()
vim.o.columns = columns
vim.cmd('enew')
for _, file in ipairs({ index, relative, absolute, spaced, native, special }) do
  api.nvim_buf_delete(fn.bufnr(file), {})
end
fn.delete(dir, 'rf')
