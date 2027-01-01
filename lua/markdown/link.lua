local api, ts = vim.api, vim.treesitter
local M = {}

local function child_text(node, kind, buf)
  for child in node:iter_children() do
    if child:type() == kind then
      return ts.get_node_text(child, buf)
    end
  end
end

local function label(text)
  return vim.fn.tolower((vim.trim(text):gsub('%s+', ' ')))
end

local function reference(tree, node, buf)
  local id = child_text(node, 'link_label', buf)
  local key = id and id:sub(2, -2) or child_text(node, 'link_text', buf)
  if not key then return end
  key = label(key)
  local query = ts.query.parse('markdown', '(link_reference_definition) @def')
  for _, def in query:iter_captures(tree:root(), buf) do
    local name = child_text(def, 'link_label', buf)
    if name and label(name:sub(2, -2)) == key then
      return child_text(def, 'link_destination', buf)
    end
  end
end

-- Start in the same markdown_inline injection used to render the label.
-- A cursor inside emphasis or on the replacement arrow belongs to the link.
local function destination(buf, parser, row, byte)
  local tree = parser:parse({ row, row + 1 })[1]
  local node = parser:named_node_for_range({ row, byte, row, byte + 1 }, { ignore_injections = false })
  while node do
    local kind = node:type()
    if kind == 'inline_link' or kind == 'image' then
      return child_text(node, 'link_destination', buf)
    elseif kind == 'uri_autolink' then
      return ts.get_node_text(node, buf)
    elseif kind == 'full_reference_link' or kind == 'collapsed_reference_link' then
      return reference(tree, node, buf)
    end
    node = node:parent()
  end
end

local function file_path(buf, target)
  local path = target:gsub('^<(.*)>$', '%1'):gsub('[?#].*$', '')
  if path:match('^file:///') then
    path = vim.uri_to_fname(path)
  elseif path:match('^%a[%w+.-]*:') and not path:match('^%a:[/\\]') then
    return
  else
    path = vim.uri_decode((path:gsub('\\(%p)', '%1')))
  end
  if path == '' or path:find('%c') then return end
  if not path:match('^[/\\]') and not path:match('^%a:[/\\]') and not path:match('^~/') then
    local name = api.nvim_buf_get_name(buf)
    path = vim.fs.joinpath(name ~= '' and vim.fs.dirname(name) or vim.fn.getcwd(), path)
  end
  return vim.fs.normalize(path, { expand_env = false })
end

function M.open(buf, parser, row, byte)
  local target = destination(buf, parser, row, byte)
  if not target then
    local count = vim.v.count > 0 and vim.v.count or ''
    vim.cmd.normal({ args = { count .. 'gf' }, bang = true })
    return
  end
  local path = file_path(buf, target)
  if not path or vim.fn.filereadable(path) == 0 then
    vim.notify('markdown.nvim: cannot open local file ' .. (path or target), vim.log.levels.WARN)
    return
  end
  -- Pass a literal filename, including any spaces or Ex metacharacters.
  api.nvim_cmd({ cmd = 'edit', args = { path }, magic = { file = false, bar = false } }, {})
end

return M
