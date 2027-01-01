local defaults = {
  enabled = false,
  filetypes = { 'markdown' },
  headings = true,
  tables = true,
  table_max_width = 100,
  code_blocks = true,
  mermaid = true,
  links = true,
  checkboxes = true,
  symbols = {
    bullets = { '•', '◦', '▪' },
    checkbox = { '☐', '☑' },
    quote = '│',
    rule = '─',
    link = '↗',
    image = '▧',
  },
}

local M = { options = defaults }

function M.setup(opts)
  local options = vim.tbl_deep_extend('force', defaults, opts or {})
  for key, default in pairs(defaults) do
    vim.validate(key, options[key], type(default))
  end
  local width = options.table_max_width
  assert(width >= 0 and width % 1 == 0, 'table_max_width must be a non-negative integer')
  local function check_list(name, list, count)
    assert(vim.islist(list) and #list > 0 and (not count or #list == count), 'Invalid ' .. name)
    for _, item in ipairs(list) do
      assert(type(item) == 'string' and item ~= '' and not item:find('%c'), 'Invalid ' .. name)
      if name ~= 'filetypes' then
        assert(vim.fn.strchars(item) == 1, name .. ' symbols must be single characters')
      end
    end
  end
  check_list('filetypes', options.filetypes)
  check_list('bullets', options.symbols.bullets)
  check_list('checkbox', options.symbols.checkbox, 2)
  for _, key in ipairs({ 'quote', 'rule', 'link', 'image' }) do
    check_list(key, { options.symbols[key] }, 1)
  end
  M.options = options
end

function M.supports(buf)
  return vim.tbl_contains(M.options.filetypes, vim.bo[buf].filetype)
end

return M
