local api = vim.api
local M = {}

-- Let Tree-sitter identify the table. Split only within those rows, since
-- some Markdown parsers omit empty cells between adjacent pipes.
local function cells(text, prefix)
  local start = text:find('%S', prefix + 1)
  local result = {}
  if not start then
    return result
  end
  if text:sub(start, start) == '|' then
    start = start + 1
  end
  local function add(pipe)
    local raw = text:sub(start, pipe - 1)
    local offset = raw:find('%S') or 1
    result[#result + 1] = { col = start + offset - 2, text = raw:sub(offset):gsub('%s+$', '') }
    start = pipe + 1
  end
  for escape, pipe in text:gmatch('()\\*()|') do
    if pipe >= start and (pipe - escape) % 2 == 0 then
      add(pipe)
    end
  end
  if text:find('%S', start) then
    add(#text + 1)
  end
  return result
end

local function measure(ctx, layout, text)
  if not text:find('[`*_~%[<]') then
    if text:find('\\', 1, true) then
      text = text:gsub('\\|', '|')
    end
    return text:find('[^ -~]') and vim.fn.strdisplaywidth(text) or #text
  end
  if not layout.measured[text] then
    layout.measured[text] = ctx.cell_width((text:gsub('\\|', '|')))
  end
  return layout.measured[text]
end

local function ancestor(ctx, row, kind)
  local root = ctx.parser:trees()[1]:root()
  local node = root:named_descendant_for_range(row, 0, row, 1)
  while node and node:type() ~= kind do
    node = node:parent()
  end
  while node and node:parent() and node:parent():type() == kind do
    node = node:parent()
  end
  return node
end

local function layout_table(ctx, node)
  local header = node:named_child(0)
  if header and header:type() == 'ERROR' then
    header = node:named_child(1)
  end
  if not header or header:type() ~= 'pipe_table_header' then
    return
  end
  local first, col = header:start()
  local _, prefix = node:start()
  local last, endcol = node:end_()
  if endcol > 0 then
    last = last + 1
  end
  -- A fully empty row can move the table body into an adjacent ERROR
  -- node. Recover contiguous pipe rows only under a recognized header.
  local stop = last
  if ctx.parser:trees()[1]:root():has_error() then
    local err = ancestor(ctx, last, 'ERROR')
    if err and err:start() == last then
      last = err:end_()
    end
  end
  local lines = api.nvim_buf_get_lines(ctx.buf, first, last, false)
  if #lines < 2 then
    return
  end
  local pipe = lines[1]:find('|', 1, true)
  if pipe then
    col = math.min(col, pipe - 1)
  end
  -- The block prefix belongs to a list or quote. Indentation after it
  -- may differ on every row, so normalize it to the header's indentation.
  prefix = math.min(prefix, col)
  local layout = {
    prefix = prefix, indent = (' '):rep(col - prefix), first = first, last = last,
    align = {}, widths = {}, measured = {},
  }
  for i, cell in ipairs(cells(lines[2], prefix)) do
    local marker = cell.text
    if not marker:match('^:?-+:?$') then
      return
    end
    local right = marker:sub(-1) == ':'
    layout.align[i] = right and (marker:sub(1, 1) == ':' and 'center' or 'right') or 'left'
    layout.widths[i] = 1
  end
  if #layout.widths == 0 then
    return
  end
  for n, text in ipairs(lines) do
    if n ~= 2 then
      local recovered = first + n - 1 >= stop
      if not text:find('%S', prefix + 1) or (recovered and not text:find('|', prefix + 1, true)) then
        layout.last = first + n - 1
        break
      end
      for i, cell in ipairs(cells(text, prefix)) do
        layout.widths[i] = math.max(layout.widths[i] or 1, measure(ctx, layout, cell.text))
      end
    end
  end
  local bars = {}
  for i, width in ipairs(layout.widths) do
    bars[i] = ('─'):rep(width + 2)
  end
  layout.rule = layout.indent .. '├' .. table.concat(bars, '┼') .. '┤'
  return layout
end

local function draw_row(ctx, layout, mark, row, text)
  -- Replace gaps only. The actual cell text remains selectable and receives
  -- the same inline highlights and conceals as a normal paragraph.
  local pos = layout.prefix
  local function gap(finish, border)
    mark(ctx, row, pos, row, finish, nil, {
      conceal = finish > pos and '' or nil,
      virt_text = { { border, 'MarkdownPreviewTableBorder' } },
      virt_text_pos = 'inline',
    })
  end
  if row == layout.first + 1 then
    gap(#text, layout.rule)
    return
  end
  if row == layout.first then
    mark(ctx, row, pos, row, #text, 'TableHeader', { priority = 110 })
  end
  local entries = cells(text, pos)
  local border = layout.indent .. '│'
  for i, width in ipairs(layout.widths) do
    local cell = entries[i]
    local value = cell and cell.text or ''
    local slack = width - measure(ctx, layout, value)
    local align = layout.align[i]
    local left = align == 'right' and slack or align == 'center' and math.floor(slack / 2) or 0
    border = border .. (' '):rep(left + 1)
    if value ~= '' then
      gap(cell.col, border)
      for at in value:gmatch('()\\|') do
        local slash = cell.col + at - 1
        mark(ctx, row, slash, row, slash + 1, nil, { conceal = '' })
      end
      pos = cell.col + #value
      border = ''
    end
    border = border .. (' '):rep(slack - left + 1) .. '│'
  end
  gap(#text, border)
end

function M.draw(ctx, node, mark)
  if node:type() == 'ERROR' then
    local row = node:start()
    if row == 0 or row > ctx.first or not node:parent() or node:parent():type() == 'ERROR' then
      return
    end
    node = ancestor(ctx, row - 1, 'pipe_table')
    if not node or node:end_() ~= row then
      return
    end
  end
  local state = ctx.state
  local tick = api.nvim_buf_get_changedtick(ctx.buf)
  if state.table_tick ~= tick then
    state.tables, state.table_tick = {}, tick
  end
  local start = node:start()
  if state.tables[start] == nil then
    state.tables[start] = layout_table(ctx, node) or false
  end
  local layout = state.tables[start]
  if not layout then
    return
  end
  local first = math.max(layout.first, ctx.first)
  local last = math.min(layout.last, ctx.last)
  if first >= last then
    return
  end
  for i, text in ipairs(api.nvim_buf_get_lines(ctx.buf, first, last, false)) do
    draw_row(ctx, layout, mark, first + i - 1, text)
  end
end

return M
