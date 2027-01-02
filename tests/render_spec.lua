local api = vim.api
local md = require('markdown')
vim.cmd('edit tests/fixtures/sample.md')
for level = 1, 6 do
  api.nvim_set_hl(0, '@markup.heading.' .. level .. '.markdown', {
    fg = 0xabcdef, bg = 0x101010 + level, bold = level % 2 == 1,
  })
end
local buf = api.nvim_get_current_buf()
local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
redraw()
local hl = vim.treesitter.highlighter.active[buf]
local query = hl:get_query('markdown'):query()
local original = vim.fn.screenattr(25, 1)
local heading_attrs = {}
for level = 1, 6 do
  heading_attrs[level] = vim.fn.screenattr(level, level + 2)
end
local setext_attr = vim.fn.screenattr(31, 1)
eq('# Hello 世界 ##', screen(1))
for _ = 1, 2 do
  md.enable()
  redraw()
  for level = 1, 6 do
    eq(heading_attrs[level], vim.fn.screenattr(level, 1), 'marker style ' .. level)
    eq(heading_attrs[level], vim.fn.screenattr(level, level + 2), 'heading style ' .. level)
  end
  eq(setext_attr, vim.fn.screenattr(31, 1), 'Setext heading style')
  local expected = {
    [1] = '# Hello 世界 ##', [2] = '## Title bold', [3] = '### Three', [4] = '#### Four',
    [5] = '##### Five', [6] = '###### Six', [8] = 'bold and italic and strike and code',
    [9] = 'A GitHub ↗ and ▧ alt', [11] = '• first', [12] = '  ◦ second',
    [13] = '    ▪ third', [14] = '☐ open', [15] = '☑ done', [16] = '1. numbered',
    [18] = '│ quote', [19] = '│ more', [20] = '│ │ nested', [22] = ('─'):rep(100),
    [24] = '', [25] = 'local value = "**raw**"', [26] = 'print(value)',
    [27] = '', [29] = 'Back to text.', [31] = 'Setext', [32] = '',
    [34] = 'ref ↗ and https://example.org↗',
  }
  for row, text in pairs(expected) do
    eq(text, screen(row), 'preview row ' .. row)
  end
  for _, col in ipairs({ 1, 10, 21, 32 }) do
    assert(vim.fn.screenattr(8, col) ~= vim.fn.screenattr(8, 6), 'missing style at ' .. col)
  end
  assert(vim.fn.screenattr(25, 1) ~= vim.fn.screenattr(25, 7), 'Lua highlighting lost')
  assert(vim.fn.screenattr(25, 1) ~= original, 'missing code background')
  api.nvim_win_set_cursor(0, { 9, 12 })
  redraw()
  eq(expected[9], screen(9), 'cursor on link')
  vim.cmd('normal! V')
  redraw()
  eq(expected[9], screen(9), 'selected link')
  vim.cmd('normal! y')
  eq(lines[9] .. '\n', vim.fn.getreg('"'))
  md.disable()
  redraw()
  eq(query, hl:get_query('markdown'):query())
  for row, text in ipairs(lines) do
    eq(text, screen(row), 'source row ' .. row)
  end
  eq(lines, api.nvim_buf_get_lines(buf, 0, -1, false))
  eq(false, vim.bo.modified)
end

md.enable()
vim.cmd('set filetype=markdown')
redraw()
eq('', screen(24))
eq('', screen(27))
md.disable()

-- At startup, automatic preview can run before the Markdown ftplugin.
vim.treesitter.stop(buf)
md.setup({ enabled = true })
vim.treesitter.start(buf, 'markdown')
api.nvim_exec_autocmds('BufWinEnter', { buf = buf })
redraw()
eq(false, vim.bo.modifiable)
eq('', screen(24))
eq('', screen(27))
eq('Back to text.', screen(29))
md.disable()

md.setup({ headings = false, links = false, checkboxes = false, code_blocks = false,
  symbols = { bullets = { '+' }, quote = '┃', rule = '=' } })
md.enable()
redraw()
for _, row in ipairs({ 1, 9, 14, 15, 24, 27 }) do
  eq(lines[row], screen(row))
end
eq('  + second', screen(12))
eq('┃ quote', screen(18))
eq(('='):rep(100), screen(22))
md.disable()

md.setup()
vim.cmd('enew')
vim.bo.filetype = 'markdown'
api.nvim_buf_set_lines(0, 0, -1, false, {
  '  ## Header ##', '', '![图](image.png)后面[网站](link)中文', '', '~~~ js title',
  'console.log("*literal*")', '~~~', '', '    **indented**', '', '\\*literal\\*',
  '', '```sh', 'echo "hello"', '```',
})
md.enable()
redraw()
eq('  ## Header ##', screen(1))
eq('▧ 图后面网站 ↗中文', screen(3))
eq('', screen(5))
eq('console.log("*literal*")', screen(6))
eq('', screen(7))
eq('    **indented**', screen(9))
eq('\\*literal\\*', screen(11))
eq('', screen(13))
eq('echo "hello"', screen(14))
eq('', screen(15))
md.disable()
redraw()
eq('```sh', screen(13))

-- A custom Markdown-compatible filetype may have no native highlighter.
md.setup({ filetypes = { 'markdown', 'notes' }, symbols = {
  link = '+', image = '@', checkbox = { 'o', 'x' },
} })
vim.cmd('enew')
vim.bo.filetype = 'notes'
api.nvim_buf_set_lines(0, 0, -1, false, {
  '- [ ] todo', '- [x] done', '', '[link](url) ![alt](pic)',
})
md.enable()
redraw()
eq('o todo', screen(1))
eq('x done', screen(2))
eq('link + @ alt', screen(4))
md.disable()
md.setup()

-- Exercise partial redraws, then edit and re-enter the same preview.
vim.cmd('enew')
vim.bo.filetype = 'markdown'
vim.v.errmsg = ''
local text = {}
for i = 1, 150 do
  vim.list_extend(text, { '## Section ' .. i, '', 'Text with **bold**', '' })
end
api.nvim_buf_set_lines(0, 0, -1, false, text)
md.enable()
redraw()
for _ = 1, 12 do
  vim.cmd('normal! 4\005')
  vim.cmd('redraw')
  local active = vim.treesitter.highlighter.active[api.nvim_get_current_buf()]
  if active.parsing then
    redraw()
  end
  local top = vim.fn.line('w0')
  eq('## Section ' .. ((top - 1) / 4 + 1), screen(1))
  eq('Text with bold', screen(47))
end
md.disable()
api.nvim_buf_set_lines(0, 48, 49, false, { '# New text' })
api.nvim_win_set_cursor(0, { 49, 0 })
vim.cmd('normal! zt')
md.enable()
redraw()
eq('# New text', screen(1))
md.disable()
eq('', vim.v.errmsg)

if api.nvim__buf_set_conceal_provider then
  local columns, height = vim.o.columns, vim.o.lines

  -- Long prose lines with concealed URLs wrap by rendered display width.
  vim.o.columns, vim.o.lines = 40, 20
  vim.cmd('enew')
  vim.bo.filetype = 'markdown'
  api.nvim_buf_set_lines(0, 0, -1, false, {
    'See [site](https://example.org/very/long/path/that/exceeds/forty/columns/easily) and more text here that is still short.',
    'Prefix [a](https://example.org/1111111111111111111111111111111111111111) middle [b](https://example.org/2222222222222222222222222222222222222222) suffix',
    '中文[链接标题](https://example.org/very/long/path/that/exceeds/forty/columns/easily)后续还有很长一段中文文本测试折行效果看看对不对',
    '',
    ('-'):rep(80),
    'after',
  })
  md.enable()
  redraw()
  eq('See site ↗ and more text here that is st', screen(1))
  eq('ill short.', screen(2))
  eq('Prefix a ↗ middle b ↗ suffix', screen(3))
  eq('中文链接标题 ↗后续还有很长一段中文文本测', screen(4))
  eq('试折行效果看看对不对', screen(5))
  eq('', screen(6))
  eq(('─'):rep(40), screen(7))
  eq('after', screen(8))
  md.disable()
  local cns = api.nvim_get_namespaces()['markdown.conceal']
  eq(0, #api.nvim_buf_get_extmarks(0, cns, 0, -1, {}))

  -- Splits of different widths and wide-to-narrow resizes reflow independently.
  vim.o.columns, vim.o.lines = 70, 12
  vim.cmd('enew')
  vim.bo.filetype = 'markdown'
  api.nvim_buf_set_lines(0, 0, -1, false, {
    'See [site](https://example.org/very/long/path/that/exceeds/forty) and trailing words.',
    'after',
  })
  md.enable()
  vim.cmd('vsplit')
  vim.cmd('vertical resize 20')
  redraw()
  eq('See site ↗ and trail│See site ↗ and trailing words.', screen(1))
  eq('ing words.          │after', screen(2))
  eq('after               │~', screen(3))
  vim.cmd('only')
  md.disable()

  -- Jumping to the bottom fills the viewport using concealed line heights.
  vim.o.columns, vim.o.lines = 40, 12
  vim.cmd('enew')
  vim.bo.filetype = 'markdown'
  local many = {}
  for i = 1, 50 do
    many[i] = ('%02d See [site](https://example.org/very/long/path/%02d/exceeds/forty) tail %02d.'):format(i, i, i)
  end
  api.nvim_buf_set_lines(0, 0, -1, false, many)
  md.enable()
  redraw()
  vim.cmd('normal! G')
  vim.cmd('redraw')
  eq('40 See site ↗ tail 40.', screen(1))
  eq('50 See site ↗ tail 50.', screen(11))
  md.disable()

  vim.o.columns, vim.o.lines = columns, height
end
