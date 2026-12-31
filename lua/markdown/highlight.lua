local api = vim.api
local M = {}

local function color(name)
  return api.nvim_get_hl(0, { name = name, link = false })
end

local function define(name, attrs)
  attrs.default = true
  api.nvim_set_hl(0, 'MarkdownPreview' .. name, attrs)
end

function M.setup()
  local palette = { 'Title', 'Function', 'Identifier', 'String', 'DiagnosticWarn', 'Comment' }
  for level, group in ipairs(palette) do
    local fg = color(group).fg
    define('Heading' .. level, { fg = fg, bold = true })
  end
  local bg = color('CursorLine').bg or color('Visual').bg
  define('Code', { bg = bg, fg = color('String').fg })
  define('CodeBlock', { bg = bg })
  define('Bold', { bold = true })
  define('Italic', { italic = true })
  define('Strike', { strikethrough = true })
  for name, link in pairs({
    Bullet = 'Special', Checked = 'DiagnosticOk', Unchecked = 'Comment',
    Quote = 'Comment', Rule = 'Comment', Language = 'Type',
    Link = 'Underlined', Image = 'Special',
  }) do
    define(name, { link = link })
  end
end

return M
