local api = vim.api
local config = require('markdown.config')
local M = {}

function M.clear(buf, state)
  for _, view in pairs(state.table_views or {}) do
    api.nvim_buf_clear_namespace(buf, view.ns, 0, -1)
  end
  state.table_views = nil
end

-- Leave a right margin without shrinking narrow splits below 40 columns.
-- Neovim still wraps source text at the full window width.
local function table_limit(width)
  local maximum = config.options.table_max_width
  if maximum == 0 then
    return width
  end
  return math.min(maximum, width, math.max(40, math.floor(width * 0.9)))
end

-- A split can wrap at a different column from its neighbor. Keep only
-- that window's visible layout marks and invalidate them after resizing.
function M.prepare(ctx)
  local state, win = ctx.state, ctx.win
  local tick = api.nvim_buf_get_changedtick(ctx.buf)
  if state.table_tick ~= tick then
    M.clear(ctx.buf, state)
    state.tables, state.table_tick, state.table_views = {}, tick, {}
  end
  local views = state.table_views
  local wrap = vim.wo[win].wrap
  for id, view in pairs(views) do
    if not api.nvim_win_is_valid(id) or api.nvim_win_get_buf(id) ~= ctx.buf
        or (id == win and (view.width ~= ctx.width or view.wrap ~= wrap)) then
      api.nvim_buf_clear_namespace(ctx.buf, view.ns, 0, -1)
      views[id] = nil
    end
  end
  if not views[win] then
    local ns = api.nvim_create_namespace('markdown.table.' .. win)
    api.nvim__ns_set(ns, { wins = { win } })
    views[win] = {
      ns = ns, width = ctx.width, limit = table_limit(ctx.width), wrap = wrap,
      rows = {}, fits = {},
      compact = {}, anchors = {},
    }
  end
  local view = views[win]
  if view.adjust and api.nvim_win_get_cursor(win)[1] - 1 ~= view.adjust_row then
    for _, id in ipairs(view.adjust) do
      api.nvim_buf_del_extmark(ctx.buf, view.ns, id)
    end
    view.adjust, view.adjust_row = nil, nil
  end
  ctx.view = view
end

function M.finish(ctx)
  local view = ctx.view
  if view.top ~= ctx.first and next(view.compact) then
    view.dirty = true
  end
  view.top = ctx.first
  for row in pairs(view.rows) do
    if row < ctx.first - 1 or row >= ctx.last or (row < ctx.first and view.compact[row]) then
      api.nvim_buf_clear_namespace(ctx.buf, view.ns, row, row + 1)
      view.dirty = view.dirty or view.compact[row] ~= nil
      view.rows[row], view.compact[row] = nil, nil
    end
  end
  if view.dirty then
    require('markdown.wrap').flush(ctx)
  end
end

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
  layout.rule = '├' .. table.concat(bars, '┼') .. '┤'
  layout.width = prefix + #layout.indent + vim.fn.strdisplaywidth(layout.rule)
  return layout
end

local function draw_inline(ctx, layout, row, text)
  -- Replace gaps only. The actual cell text remains selectable and receives
  -- the same inline highlights and conceals as a normal paragraph.
  local pos = layout.prefix
  -- Neovim needs persistent inline marks to include the table borders
  -- and padding when positioning the cursor and measuring screen rows.
  local free = ctx.width - vim.fn.strdisplaywidth(text)
  local wide = layout.width > free
  local check = wide and ctx.view.wrap and layout.width <= ctx.width
  if check and free < 0 then
    return false
  end
  local function decorate(start, finish, group, opts)
    opts.end_col, opts.priority = finish, opts.priority or 150
    opts.hl_group = group and 'MarkdownPreview' .. group
    api.nvim_buf_set_extmark(ctx.buf, ctx.view.ns, row, start, opts)
    ctx.view.rows[row] = true
  end
  local function gap(finish, border)
    if wide and finish > pos then
      -- Use existing pipe / space / dash positions first, so a separator
      -- that exactly fits the window doesn't wrap onto a blank line.
      local used = 0
      for ch in border:gmatch('.[\128-\191]*') do
        if pos == finish then
          break
        end
        decorate(pos, pos + 1, 'TableBorder', { conceal = ch })
        pos, used = pos + 1, used + #ch
      end
      border = border:sub(used + 1)
    end
    if check then
      free = free - vim.fn.strdisplaywidth(border)
    end
    if pos < finish or border ~= '' then
      decorate(pos, finish, nil, {
        conceal = finish > pos and '' or nil,
        virt_text = { { border, 'MarkdownPreviewTableBorder' } },
        virt_text_pos = 'inline',
      })
    end
  end
  if row == layout.first + 1 then
    gap(#text, layout.indent .. layout.rule)
    return true
  end
  if row == layout.first then
    decorate(pos, #text, 'TableHeader', { priority = 110 })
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
        decorate(slash, slash + 1, nil, { conceal = '' })
      end
      pos = cell.col + #value
      border = ''
    end
    border = border .. (' '):rep(slack - left + 1) .. '│'
  end
  gap(#text, border)
  if check and free < 0 then
    -- Even concealed source occupies space in Neovim's line layout.
    api.nvim_buf_clear_namespace(ctx.buf, ctx.view.ns, row, row + 1)
    return false
  end
  return true
end

local function get_layout(ctx, node)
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
  local start = node:start()
  if state.tables[start] == nil then
    state.tables[start] = layout_table(ctx, node) or false
  end
  return state.tables[start], start
end

local function natural(layout)
  return {
    layout = layout, widths = layout.widths, pad = 1, rule = layout.rule, width = layout.width,
  }
end

function M.positions(ctx, node, row, text)
  ctx.first = row
  local layout = get_layout(ctx, node)
  if not layout or row < layout.first or row >= layout.last then
    return
  end
  if row == layout.first + 1 then
    return {}
  end
  local wrap = require('markdown.wrap')
  local limit = table_limit(ctx.width)
  local fit
  if ctx.wrap and layout.width > limit then
    fit = wrap.fit(layout, limit, ctx.width)
  end
  local view = ctx.state.table_views and ctx.state.table_views[ctx.win]
  local projected = fit or (view and view.rows[row] == 'wrapped')
      or (ctx.wrap and vim.fn.strdisplaywidth(text) > ctx.width)
  return wrap.positions(ctx, fit or natural(layout), row, text, cells(text, layout.prefix), projected)
end

function M.draw(ctx, node)
  if not ctx.view then
    M.prepare(ctx)
  end
  local layout, start = get_layout(ctx, node)
  if not layout then
    return
  end
  local first = math.max(layout.first, ctx.first)
  -- Each divider consumes one screen line. Limit visible work to the
  -- rows that can still fit, even in a table with thousands of entries.
  local body = math.max(layout.first + 2, first)
  local dividers = math.min(layout.last - body - 1, math.floor((ctx.last - body) / 2))
  ctx.last = ctx.last - math.max(0, dividers)
  local last = math.min(layout.last, ctx.last)
  if first >= last then
    return
  end
  local view = ctx.view
  if view.wrap and layout.width > view.limit and view.fits[start] == nil then
    view.fits[start] = require('markdown.wrap').fit(layout, view.limit, view.width) or false
  end
  local fit = view.fits[start]
  for i, text in ipairs(api.nvim_buf_get_lines(ctx.buf, first, last, false)) do
    local row = first + i - 1
    if not view.rows[row] then
      local separate = row > layout.first + 1 and row + 1 < layout.last
      if fit or not draw_inline(ctx, layout, row, text) then
        local project = fit or natural(layout)
        require('markdown.wrap').draw(ctx, project, row, text, cells(text, layout.prefix), separate)
        view.rows[row] = 'wrapped'
      elseif separate then
        local prefix = text:sub(1, layout.prefix):gsub('>', config.options.symbols.quote)
        api.nvim_buf_set_extmark(ctx.buf, view.ns, row, 0, {
          virt_lines = { { { prefix .. layout.indent .. layout.rule, 'MarkdownPreviewTableBorder' } } },
          virt_lines_overflow = 'scroll',
        })
      end
    end
  end
end

return M
