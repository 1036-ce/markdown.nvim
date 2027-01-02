local api = vim.api
local M = {}
local border = 'MarkdownPreviewTableBorder'

-- Satisfy short columns first, then share the remaining cells among long
-- columns. Drop padding before resorting to the normal overflow behavior.
function M.fit(layout, limit, window_width)
  local n = #layout.widths
  local fixed = layout.prefix + #layout.indent + n + 1
  local minimum, order = 0, {}
  for i, size in ipairs(layout.widths) do
    minimum = minimum + math.min(size, 2)
    order[i] = i
  end
  -- Relax the limit only enough to preserve all columns and wide glyphs.
  local width = math.max(limit, fixed + minimum)
  if width > window_width then
    return
  end
  local available = width - fixed
  local pad = available >= minimum + n * 2 and 1 or 0
  available = available - n * pad * 2
  table.sort(order, function(a, b)
    return layout.widths[a] < layout.widths[b]
  end)
  local widths, bars = {}, {}
  for j, i in ipairs(order) do
    widths[i] = math.min(layout.widths[i], math.floor(available / (n - j + 1)))
    available = available - widths[i]
    bars[i] = ('─'):rep(widths[i] + 2 * pad)
  end
  return {
    layout = layout, widths = widths, pad = pad, width = width - available,
    rule = '├' .. table.concat(bars, '┼') .. '┤',
  }
end

-- Reuse the inline renderer's byte ranges so hidden URLs and delimiters
-- take no space and styles follow their text across line breaks.
local function characters(ctx, value, base, offset)
  local raw = value
  value = value:gsub('\\|', '|'):gsub('\t', ' ')
  local replace, styles = {}, {}
  if value:find('[`*_~%[<]') then
    local _, spans = ctx.cell_width(value, true)
    for _, span in ipairs(spans) do
      local start, finish, group, conceal = unpack(span, 1, 4)
      if conceal then
        replace[start] = { finish, conceal }
      end
      if group then
        local style = 'MarkdownPreview' .. group
        for pos = start, conceal and start or finish do
          styles[pos] = style
        end
      end
    end
  end
  local chars, pos, skip, escaped = {}, 1, 0, 0
  for _, glyph in ipairs(vim.fn.split(value, [[\zs]])) do
    local at = pos
    if offset and glyph == '|' and raw:sub(at + escaped, at + escaped) == '\\' then
      escaped = escaped + 1
    end
    pos = pos + #glyph
    if at > skip then
      if replace[at] then
        skip, glyph = unpack(replace[at])
      end
      if glyph ~= '' then
        local width = #glyph == 1 and 1 or vim.fn.strdisplaywidth(glyph)
        chars[#chars + 1] = { glyph, styles[at] or base, width, offset and offset + at + escaped - 1 }
      end
    end
  end
  return chars
end

local function wrap(chars, width)
  local lines, start = {}, 1
  while start <= #chars do
    local stop, used, space = start, 0, nil
    while stop <= #chars and used + chars[stop][3] <= width do
      if chars[stop][1] == ' ' then
        space = stop
      end
      used = used + chars[stop][3]
      stop = stop + 1
    end
    if stop == start then
      stop = start + 1
    elseif chars[stop] and chars[stop][1] ~= ' ' and space and space > start then
      stop = space
    end
    local line = { width = 0, points = chars[start][4] and {} }
    local run = {}
    for i = start, stop - 1 do
      local ch = chars[i]
      if line.points then
        line.points[#line.points + 1] = { text = ch[1], byte = ch[4], x = line.width }
      end
      run[#run + 1] = ch[1]
      line.width = line.width + ch[3]
      if i == stop - 1 or chars[i + 1][2] ~= ch[2] then
        line[#line + 1] = { table.concat(run), ch[2] }
        run = {}
      end
    end
    lines[#lines + 1] = line
    start = stop
    while chars[start] and chars[start][1] == ' ' do
      start = start + 1
    end
  end
  return lines
end

local function compose(ctx, fit, row, text, cells, separate, positions)
  local height = 1
  local layout = fit.layout
  local prefix = text:sub(1, layout.prefix):gsub('>', require('markdown.config').options.symbols.quote)
    .. layout.indent
  local columns, lines = {}, {}
  local delimiter = row == layout.first + 1
  local base = row == layout.first and 'MarkdownPreviewTableHeader' or 'Normal'
  if not delimiter then
    for i, width in ipairs(fit.widths) do
      local value = cells[i] and cells[i].text or ''
      local offset = positions and cells[i] and cells[i].col
      columns[i] = wrap(characters(ctx, value, base, offset), width)
      height = math.max(height, #columns[i])
    end
  end
  for j = 1, height + (separate and 1 or 0) do
    local rule = delimiter or j > height
    local line = { { prefix .. (rule and fit.rule or '│'), border } }
    if not rule then
      local x = vim.fn.strdisplaywidth(prefix) + 1
      if positions then
        positions[j] = {}
      end
      for i, width in ipairs(fit.widths) do
        local part = columns[i][j]
        local slack = width - (part and part.width or 0)
        local align = layout.align[i]
        local left = align == 'right' and slack or align == 'center' and math.floor(slack / 2) or 0
        if positions and part then
          for _, point in ipairs(part.points) do
            point.x = point.x + x + fit.pad + left
            positions[j][#positions[j] + 1] = point
          end
        end
        x = x + width + fit.pad * 2 + 1
        line[#line + 1] = { (' '):rep(fit.pad + left), 'Normal' }
        if part then
          vim.list_extend(line, part)
        end
        line[#line + 1] = { (' '):rep(fit.pad + slack - left) .. '│', border }
      end
    end
    -- Overlay must also cover any source to the right of the table.
    if fit.width < ctx.width then
      line[#line + 1] = { (' '):rep(ctx.width - fit.width), 'Normal' }
    end
    lines[j] = line
  end
  return lines, height
end

function M.positions(ctx, fit, row, text, cells, projected)
  local positions = { projected = not not projected }
  compose(ctx, fit, row, text, cells, false, positions)
  if #positions[1] == 0 then
    positions[1][1] = { text = '', byte = 0, x = fit.layout.prefix + #fit.layout.indent + 1 }
  end
  return positions
end

-- Give cell continuations real screen positions. Virtual lines alone
-- cannot be reached with gj/gk when one cell exceeds the window height.
local function reserve(ctx, row, text, count)
  local chars = vim.fn.split(text, [[\zs]])
  if #chars < count or text:find('\t') or vim.wo[ctx.win].linebreak then
    return
  end
  local starts, remaining = { 0 }, vim.fn.strdisplaywidth(text)
  local target, used, offset = math.ceil(remaining / count), 0, 0
  local padding = {}
  for i, ch in ipairs(chars) do
    local width = #ch == 1 and 1 or vim.fn.strdisplaywidth(ch)
    local left = count - #starts
    if used + width > ctx.width or (left > 0 and (used >= target or #chars - i < left)) then
      if left == 0 or used == 0 then
        return
      end
      padding[#starts] = ctx.width - used
      starts[#starts + 1] = offset
      remaining = remaining - used
      target, used = math.ceil(remaining / left), 0
    end
    used, offset = used + width, offset + #ch
  end
  if #starts ~= count then
    return
  end
  for i, spaces in ipairs(padding) do
    if spaces > 0 then
      api.nvim_buf_set_extmark(ctx.buf, ctx.view.ns, row, starts[i], {
        virt_text = { { (' '):rep(spaces) } }, virt_text_pos = 'inline',
      })
    end
  end
  return starts
end

local function paint(ctx, row, bytes, lines, native, starts, ids)
  local extra = {}
  for i = native + 1, #lines do
    extra[#extra + 1] = lines[i]
  end
  for i = 1, native do
    local col = 0
    if starts then
      col = starts[i]
    elseif i > 1 then
      local middle = (i - 1) * ctx.width + math.ceil(ctx.width / 2)
      col = i == native and bytes or vim.fn.virtcol2col(ctx.win, row + 1, middle) - 1
    end
    local id = api.nvim_buf_set_extmark(ctx.buf, ctx.view.ns, row, col, {
      virt_text = lines[i] or { { (' '):rep(ctx.width) } },
      virt_text_win_col = 0, priority = 200,
      virt_lines = i == 1 and #extra > 0 and extra or nil,
    })
    if ids then
      ids[#ids + 1] = id
    end
  end
end

function M.draw(ctx, fit, row, text, cells, separate)
  -- Break only the displayed glyphs. The source height determines where
  -- Neovim can anchor the result, never how many lines the cell needs.
  local lines, height = compose(ctx, fit, row, text, cells, separate)
  local size = api.nvim_win_text_height(ctx.win, { start_row = row, end_row = row })
  local native = math.max(1, size.all - size.fill)
  if native > #lines then
    ctx.view.compact[row] = { lines = lines, native = native, bytes = #text }
    ctx.view.dirty = true
    return
  end
  local starts
  -- Keep the separator virtual so gj/gk only visit cell content.
  if height > native then
    starts = reserve(ctx, row, text, height)
    if starts then
      native = height
    end
  end
  paint(ctx, row, #text, lines, native, starts)
end

-- Concealing characters still reserves the full source height in Neovim.
-- Conceal the whole row instead and attach its displayed lines to a visible
-- neighbor. Adjacent hidden rows must share an anchor to preserve order.
function M.flush(ctx)
  local view = ctx.view
  if not view or not view.dirty then
    return
  end
  view.dirty = false
  for _, id in ipairs(view.anchors) do
    api.nvim_buf_del_extmark(ctx.buf, view.ns, id)
  end
  view.anchors = {}
  local function place(row, opts)
    -- Keep each group after the preceding row's own divider.
    local col = opts.virt_lines and not opts.virt_lines_above and -1 or 0
    local id = api.nvim_buf_set_extmark(ctx.buf, view.ns, row, col, opts)
    table.insert(view.anchors, id)
  end
  local function hide(first, last)
    if first < last then
      place(first, { end_row = last - 1, conceal_lines = '' })
    end
  end
  local count = api.nvim_buf_line_count(ctx.buf)
  for first, source in pairs(view.compact) do
    if not view.compact[first - 1] then
      local lines, row = {}, first
      local group = {}
      while view.compact[row] do
        view.compact[row].group = group
        view.compact[row].offset = #lines
        vim.list_extend(lines, view.compact[row].lines)
        row = row + 1
      end
      -- A long run needs a real screen position to scroll through. At
      -- EOF there may also be no visible neighbor on either side.
      local focus = view.focus
      local active = focus and focus >= first and focus < row
          and (view.compact[focus].native <= #lines or row == count)
      if active or source.native <= #lines or (first == ctx.first and row == count) then
        local anchor = active and focus or first
        if not active and source.native > #lines then
          for i = first + 1, row - 1 do
            if view.compact[i].native < view.compact[anchor].native then
              anchor = i
            end
          end
        end
        local target = view.compact[anchor]
        -- Keep the active cell on a native screen line, with earlier rows
        -- above the anchor. The displayed text and total height stay fixed.
        local before = math.max(0, math.min(target.offset, #lines - target.native))
        group.anchor, group.offset = anchor, -before
        if before > 0 then
          place(anchor, { virt_lines = vim.list_slice(lines, 1, before), virt_lines_above = true })
          lines = vim.list_slice(lines, before + 1)
        end
        hide(first, anchor)
        paint(ctx, anchor, target.bytes, lines, target.native, nil, view.anchors)
        hide(anchor + 1, row)
      else
        local above = row < count
        group.anchor, group.offset = row, -#lines
        place(above and row or first - 1, { virt_lines = lines, virt_lines_above = above })
        hide(first, row)
      end
    end
  end
end

return M
