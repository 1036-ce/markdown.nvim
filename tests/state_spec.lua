local api = vim.api
local md = require('markdown')
local function options(level, cursor)
  eq(level, vim.wo.conceallevel, 'conceallevel')
  eq(cursor, vim.wo.concealcursor, 'concealcursor')
end

eq(nil, package.loaded['markdown.render'])
eq({ 'toggle', 'enable', 'disable' }, vim.fn.getcompletion('Markdown ', 'cmdline'))
local notify = vim.notify
local warning
vim.notify = function(msg) warning = msg end
vim.bo.filetype = 'lua'
eq(false, md.enable())
assert(warning:match('unsupported'))
eq(nil, package.loaded['markdown.render'])
vim.cmd('enew')
vim.bo.filetype = 'markdown'
local add = vim.treesitter.language.add
vim.treesitter.language.add = function(lang)
  if lang == 'markdown_inline' then return nil end
  return add(lang)
end
eq(false, md.enable())
assert(warning:match('markdown_inline'))
vim.treesitter.language.add = add
vim.notify = notify
eq(true, vim.bo.modifiable)
eq(nil, package.loaded['markdown.render'])

local path = vim.fn.tempname() .. '.md'
vim.cmd.edit(path)
local buf = api.nvim_get_current_buf()
local original = api.nvim_get_current_win()
local lines = { '# Unsaved', '', 'Hello **world**' }
api.nvim_buf_set_lines(buf, 0, -1, false, lines)
vim.wo[0][0].conceallevel = 1
vim.wo[0][0].concealcursor = 'n'
vim.wo[0][0].wrap = false
local tick = vim.b.changedtick
vim.cmd('Markdown toggle')
vim.cmd('Markdown enable')
eq(false, vim.bo.modifiable)
eq(true, vim.bo.modified)
eq(false, vim.wo.wrap)
eq(tick, vim.b.changedtick)
options(2, 'nvic')
eq(false, pcall(api.nvim_buf_set_lines, buf, 0, -1, false, {}))
eq(lines, api.nvim_buf_get_lines(buf, 0, -1, false))
vim.cmd('silent write')
eq(lines, vim.fn.readfile(path))
tick = vim.b.changedtick
eq(false, vim.bo.modified)
vim.cmd('vsplit')
local split = api.nvim_get_current_win()
options(2, 'nvic')
vim.cmd('enew')
vim.bo.filetype = 'lua'
eq(true, vim.bo.modifiable)
options(0, '')
eq(2, vim.wo[original].conceallevel)
vim.cmd.buffer(buf)
options(2, 'nvic')
vim.cmd('Markdown disable')
eq(true, vim.bo.modifiable)
options(1, 'n')
eq(1, vim.wo[original].conceallevel)
eq('n', vim.wo[original].concealcursor)
eq(false, vim.wo.wrap)
eq(tick, vim.b.changedtick)
md.enable()
vim.cmd('tab split')
options(2, 'nvic')
md.disable()
options(1, 'n')
vim.cmd('tabclose')
vim.wo[split][0].conceallevel = 0
vim.wo[split][0].concealcursor = 'v'
md.enable()
vim.cmd('enew')
local other = api.nvim_get_current_buf()
vim.bo.filetype = 'markdown'
eq(true, vim.bo.modifiable)
md.enable()
eq(false, vim.bo.modifiable)
api.nvim_set_current_win(original)
options(2, 'nvic')
md.disable()
options(1, 'n')
eq(false, vim.bo[other].modifiable)
api.nvim_set_current_win(split)
md.disable()
vim.cmd.buffer(buf)
options(0, 'v')
vim.cmd('only')
vim.bo.modifiable = false
vim.bo.readonly = true
md.toggle()
md.toggle()
eq(false, vim.bo.modifiable)
eq(true, vim.bo.readonly)
vim.bo.modifiable = true
vim.bo.readonly = false
md.setup({ enabled = true })
eq(false, vim.bo.modifiable)
vim.cmd('enew')
vim.bo.filetype = 'markdown'
eq(false, vim.bo.modifiable)
vim.bo.filetype = 'lua'
eq(true, vim.bo.modifiable)
api.nvim_buf_delete(buf, { force = true })
api.nvim_buf_delete(other, { force = true })
vim.fn.delete(path)
eq(nil, next(require('markdown.state').active))
eq(0, #api.nvim_get_autocmds({ event = 'CursorMoved', pattern = 'markdown' }))
md.setup()
vim.cmd('enew')
