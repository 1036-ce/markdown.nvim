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
  for level = 1, 6 do
    define('Heading' .. level, { link = '@markup.heading.' .. level .. '.markdown' })
  end
  local bg = color('CursorLine').bg or color('Visual').bg
  define('Code', { bg = bg, fg = color('String').fg })
  define('CodeBlock', { bg = bg })
  define('TableHeader', { fg = color('Title').fg, bold = true })
  -- Keep box drawing upright even when the theme uses italic comments.
  define('DiagramLine', { fg = color('Comment').fg })
  define('DiagramAccent', { fg = color('Special').fg, bold = true })
  define('Bold', { bold = true })
  define('Italic', { italic = true })
  define('Strike', { strikethrough = true })
  for name, link in pairs({
    Bullet = 'Special', Checked = 'DiagnosticOk', Unchecked = 'Comment',
    Quote = 'Comment', Rule = 'Comment',
    TableBorder = 'Comment',
    DiagramNode = 'Normal', DiagramDecision = 'Conditional',
    DiagramEdge = 'String', DiagramGroup = 'Title',
    Link = 'Underlined', Image = 'Special',
  }) do
    define(name, { link = link })
  end
end

return M
