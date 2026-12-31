local api = vim.api
local lines = {}
for i = 1, 1000 do
  vim.list_extend(lines, {
    '## Chapter ' .. i, '', 'Text with **bold** and [link](https://example.org).', '',
    '- [x] item', '- [ ] another', '', '> Quote', '', '---',
  })
end
api.nvim_buf_set_lines(0, 0, -1, false, lines)
vim.bo.filetype = 'markdown'
local now = vim.uv.hrtime
local function elapsed(t) return (now() - t) / 1e6 end
-- Measure provider CPU time separately from Tree-sitter parsing, built-in
-- highlighting, scrolling and the rest of the screen redraw.
local register = api.nvim_set_decoration_provider
local cost = 0
local function instrument(ns, callbacks)
  if ns == api.nvim_get_namespaces()['markdown.preview'] then
    for name, callback in pairs(callbacks) do
      callbacks[name] = function(...)
        local t = now()
        local result = callback(...)
        cost = cost + elapsed(t)
        return result
      end
    end
  end
  return register(ns, callbacks)
end
api.nvim_set_decoration_provider = instrument
local start = now()
vim.cmd('Markdown enable')
api.nvim_set_decoration_provider = register
redraw()
local first = elapsed(start)
eq('## Chapter 1', screen(1))
eq('☑ item', screen(5))
local frames, provider = {}, {}
for i = 1, 100 do
  local row = 1 + i * 90
  cost = 0
  start = now()
  api.nvim_win_set_cursor(0, { row, 0 })
  vim.cmd('normal! zt')
  redraw()
  frames[i] = elapsed(start)
  provider[i] = cost
  eq('## Chapter ' .. (1 + i * 9), screen(1))
  eq('Text with bold and link ↗.', screen(3))
end
local function report(name, samples)
  table.sort(samples)
  print(('%s (ms)  median %.2f  p95 %.2f  max %.2f')
    :format(name, samples[50], samples[95], samples[100]))
end
print(('10k lines, 100x50, first preview %.2f ms'):format(first))
report('Full redraw', frames)
report('Preview provider', provider)
vim.cmd('Markdown disable')

for _, size in ipairs({ 1000, 10000 }) do
  vim.cmd('enew')
  local rows = { '| ID | 名称 | Score |', '| ---: | :--- | :---: |' }
  for i = 1, size do
    rows[#rows + 1] = ('| %d | item%d | %d |'):format(i, i, i)
  end
  api.nvim_buf_set_lines(0, 0, -1, false, rows)
  vim.bo.filetype = 'markdown'
  api.nvim_set_decoration_provider = instrument
  cost, start = 0, now()
  vim.cmd('Markdown enable')
  api.nvim_set_decoration_provider = register
  redraw()
  local total, initial = elapsed(start), cost
  local width = vim.fn.strdisplaywidth(screen(1))
  assert(screen(1):match('^│ +ID '))
  local cached = {}
  for i = 1, 100 do
    local row = math.floor(i * (size - 50) / 100)
    cost = 0
    api.nvim_win_set_cursor(0, { row, 0 })
    vim.cmd('normal! zt')
    redraw()
    cached[i] = cost
    eq(width, vim.fn.strdisplaywidth(screen(1)))
    assert(screen(1):find('item' .. (row - 2) .. ' ', 1, true))
  end
  print(('%d table rows, first preview %.2f ms, provider %.2f ms'):format(size, total, initial))
  report('Cached table provider', cached)
  vim.cmd('Markdown disable')
end
