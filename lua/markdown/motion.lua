local api, fn = vim.api, vim.fn
local render = require('markdown.render')
local M = {}

local function prose_fallback(ctx, row, text, items)
  local lines, line, x = {}, {}, 0
  if not api.nvim__buf_set_conceal_provider then
    local boundary = ctx.width
    local length = fn.virtcol({ row + 1, #text })
    local function next_byte()
      if length <= boundary then
        return math.huge
      end
      local col = fn.virtcol2col(ctx.win, row + 1, boundary + 1)
      boundary = boundary + ctx.width
      return col > 0 and col - 1 or math.huge
    end
    local stop = next_byte()
    for _, item in ipairs(items) do
      while item.byte >= stop do
        if #line > 0 then
          lines[#lines + 1] = line
        end
        line, x, stop = {}, 0, next_byte()
      end
      item.x = x
      line[#line + 1] = item
      x = x + fn.strdisplaywidth(item.text, x)
    end
    if #line > 0 then
      lines[#lines + 1] = line
    end
    lines.offscreen = true
    return lines
  end
  local lb = vim.wo[ctx.win].linebreak
  local breakat = lb and vim.o.breakat or nil
  for _, item in ipairs(items) do
    local w = fn.strdisplaywidth(item.text, x)
    if x > 0 and x + w > ctx.width then
      if lb then
        local split
        for j = #line, 1, -1 do
          local ch = line[j].text
          if #ch == 1 and breakat:find(ch, 1, true) then
            split = j
            break
          end
        end
        if split and split < #line then
          local rest = {}
          for j = split + 1, #line do
            rest[#rest + 1] = line[j]
            line[j] = nil
          end
          lines[#lines + 1] = line
          line, x = {}, 0
          for _, carried in ipairs(rest) do
            carried.x = x
            line[#line + 1] = carried
            x = x + fn.strdisplaywidth(carried.text, x)
          end
          w = fn.strdisplaywidth(item.text, x)
        end
      end
      if x > 0 and x + w > ctx.width then
        lines[#lines + 1] = line
        line, x = {}, 0
        w = fn.strdisplaywidth(item.text, x)
      end
    end
    item.x = x
    line[#line + 1] = item
    x = x + w
  end
  if #line > 0 then
    lines[#lines + 1] = line
  end
  lines.offscreen = true
  return lines
end

-- Points have a source byte (for yanks and leaving preview) and a screen
-- column (for vertical motions). A source line may have zero or many rows.
local function prose(ctx, row, text, conceals)
  if text == '' then
    return { { { byte = 0, x = 0, text = '' } } }
  end
  local items, byte, skip = {}, 0, 0
  for _, glyph in ipairs(fn.split(text, [[\zs]])) do
    if byte >= skip then
      local visible = glyph
      if conceals[byte] then
        skip, visible = unpack(conceals[byte])
      end
      if visible ~= '' then
        items[#items + 1] = { byte = byte, text = visible }
      end
    end
    byte = byte + #glyph
  end
  if #items == 0 then
    return {}
  end
  if not ctx.wrap then
    local x = 0
    for _, item in ipairs(items) do
      item.x = x
      x = x + fn.strdisplaywidth(item.text, x)
    end
    return { items }
  end
  local first = fn.screenpos(ctx.win, row + 1, items[1].byte + 1)
  local last = fn.screenpos(ctx.win, row + 1, items[#items].byte + 1)
  if first.row > 0 and last.row > 0 then
    if first.row == last.row then
      local x = 0
      for _, item in ipairs(items) do
        item.x = x
        x = x + fn.strdisplaywidth(item.text, x)
      end
      return { items }
    end
    local origin = ctx.wincol + ctx.textoff
    local lines, line, current_row = {}, {}, first.row
    for _, item in ipairs(items) do
      local sp = fn.screenpos(ctx.win, row + 1, item.byte + 1)
      if sp.row == 0 then
        return prose_fallback(ctx, row, text, items)
      end
      if sp.row ~= current_row then
        if #line > 0 then
          lines[#lines + 1] = line
        end
        line, current_row = {}, sp.row
      end
      item.x = sp.col - origin
      line[#line + 1] = item
    end
    if #line > 0 then
      lines[#lines + 1] = line
    end
    return lines
  end
  return prose_fallback(ctx, row, text, items)
end

local function read(ctx, row)
  local text = api.nvim_buf_get_lines(ctx.buf, row, row + 1, false)[1]
  local positions, conceals = render.positions(ctx, row, text)
  return positions or prose(ctx, row, text, conceals)
end

local function locate(lines, byte, source_row)
  local best, sub, index = math.huge, 1, 1
  for n, line in ipairs(lines) do
    for i, p in ipairs(line) do
      local distance = math.abs(byte - p.byte)
      if distance < best and (not source_row or p.source_row == source_row) then
        best, sub, index = distance, n, i
      end
    end
  end
  return sub, index
end

local function point(pos)
  return pos.lines[pos.sub][pos.index]
end

local function step_line(ctx, pos, dir)
  local row, lines, sub = pos.row, pos.lines, pos.sub + dir
  if lines.diagram and dir > 0 and not lines[sub] then row = lines.diagram.last end
  while not lines[sub] do
    row = row + dir
    if row < 0 or row >= ctx.count then
      return false
    end
    local fold = fn.foldclosed(row + 1)
    if fold >= 0 then
      if dir > 0 and fold < row + 1 then
        row = fn.foldclosedend(row + 1)
        if row >= ctx.count then return false end
      else
        row = fold - 1
      end
    end
    lines = read(ctx, row)
    sub = dir > 0 and 1 or #lines
  end
  pos.row, pos.lines, pos.sub = lines.diagram and lines.diagram.first or row, lines, sub
  pos.index = dir > 0 and 1 or #lines[sub]
  return true
end

local function vertical(ctx, pos, dir, goal)
  if not step_line(ctx, pos, dir) then return false end
  local best = math.huge
  for i, p in ipairs(pos.lines[pos.sub]) do
    local distance = math.abs(p.x - goal)
    if distance < best then
      best, pos.index = distance, i
    end
  end
  return true
end

local function word_boundary(pos, dir)
  local p = point(pos)
  local neighbor = pos.lines[pos.sub][pos.index + dir]
  if pos.lines.diagram and (not neighbor or not neighbor.source_row) then return true end
  if neighbor then
    local left, right = p, neighbor
    if dir < 0 then left, right = neighbor, p end
    -- Padding and borders separate adjacent cells, even for two words
    -- of the same character class.
    if left.x + fn.strdisplaywidth(left.text) < right.x then return true end
  else
    local adjacent = pos.lines[pos.sub + dir]
    if not adjacent then return true end
    neighbor = adjacent[dir < 0 and #adjacent or 1]
    -- A hard wrap in the middle of one long word isn't a word break.
    local left, right = p, neighbor
    if dir < 0 then left, right = neighbor, p end
    if left.byte + #left.text ~= right.byte then return true end
  end
  return fn.charclass(p.text) ~= fn.charclass(neighbor.text)
end

local function word(ctx, pos, key)
  local dir = key == 'b' and -1 or 1
  while true do
    local line = pos.lines[pos.sub]
    if line[pos.index + dir] then
      pos.index = pos.index + dir
    elseif not step_line(ctx, pos, dir) then
      return false
    end
    local p = point(pos)
    if p.text == '' then
      if key ~= 'e' then return true end
    elseif (not pos.lines.diagram or p.source_row) and fn.charclass(p.text) ~= 0
        and word_boundary(pos, key == 'e' and 1 or -1) then
      return true
    end
  end
end

local function current(win, last)
  if not last then return false end
  local cur = fn.getcurpos(win)
  return cur[2] == last.row + 1 and cur[3] == last.col and cur[4] == last.off
end

local function clear_adjust(buf, view)
  if view and view.adjust then
    for _, id in ipairs(view.adjust) do
      api.nvim_buf_del_extmark(buf, view.ns, id)
    end
    view.adjust, view.adjust_row = nil, nil
  end
end

function M.restore(win, state)
  local last = state.cursors[win]
  state.cursors[win] = nil
  local view = state.table_views and state.table_views[win]
  if view and api.nvim_win_is_valid(win) then
    clear_adjust(api.nvim_win_get_buf(win), view)
  end
  if last and last.virtualedit then
    local same = current(win, last)
    vim.wo[win][0].virtualedit = last.virtualedit
    if same then
      api.nvim_win_set_cursor(win, { (last.source_row or last.row) + 1, last.byte })
    end
  end
end

-- Compact rows may be attached to a neighbor, above or below its source.
-- Find the first screen line of this row using the renderer's own anchor.
local function compact_offset(ctx, row)
  local view = ctx.state.table_views and ctx.state.table_views[ctx.win]
  local data = view and view.compact[row]
  if not data then return 0 end
  local group = data.group
  if group.anchor == row then
    return data.offset + group.offset
  end
  if group.anchor >= ctx.count then return 0 end
  local start = fn.screenpos(ctx.win, group.anchor + 1, 1).row
  if start == 0 then return 0 end
  return math.max(0, start + group.offset + data.offset - fn.win_screenpos(ctx.win)[1] + 1 - fn.winline())
end

local function screen_column(ctx, row, column)
  vim.cmd.normal({ args = { column .. '|' }, bang = true })
  -- A double-width *source* glyph can straddle two different overlay
  -- characters. Give its second cell a cursor stop underneath the overlay.
  local range = fn.virtcol('.', true)
  if range[1] + 1 ~= column or range[2] ~= column then return end
  local col = fn.col('.') - 1
  local glyph = fn.strcharpart(fn.getline('.'):sub(col + 1), 0, 1, true)
  if #glyph <= 1 or fn.strdisplaywidth(glyph) ~= 2 then return end
  local view = ctx.state.table_views[ctx.win]
  local ids = {
    api.nvim_buf_set_extmark(ctx.buf, view.ns, row, col, {
      end_col = col + #glyph, conceal = ' ', priority = 300,
    }),
  }
  -- Keep the source line's wrapped display width unchanged on Neovim 0.13+,
  -- where stored conceal extmarks reflow 'wrap'.
  if api.nvim__buf_set_conceal_provider then
    ids[2] = api.nvim_buf_set_extmark(ctx.buf, view.ns, row, col + #glyph, {
      virt_text = { { '_' } }, virt_text_pos = 'inline', right_gravity = false, priority = 300,
    })
  end
  view.adjust, view.adjust_row = ids, row
  vim.cmd.normal({ args = { (column + 1) .. '|' }, bang = true })
end

local function place(ctx, pos, goal)
  local win, state, p = ctx.win, ctx.state, point(pos)
  local last = state.cursors[win]
  local view = state.table_views and state.table_views[win]
  clear_adjust(ctx.buf, view)
  local saved = last and last.virtualedit
  if pos.lines.projected or pos.lines.diagram then
    -- Overlay text can extend past EOL or have a different column order.
    -- Use the window's native virtual columns to place the real cursor.
    if not saved then
      saved = vim.wo[win][0].virtualedit
      vim.wo[win][0].virtualedit = 'all'
    end
    if pos.lines.diagram then
      require('markdown.mermaid').focus(ctx, pos.lines.diagram, pos.sub)
      api.nvim_win_set_cursor(win, { pos.row + 1, 0 })
      vim.cmd.normal({ args = { (p.x + 1) .. '|' }, bang = true })
      -- The buffer row is unchanged. Neovim can miss the extra screen
      -- row above the cursor when it reaches the bottom of the window.
      local overflow = fn.winline() - ctx.height
      if overflow > 0 then
        vim.cmd.normal({ args = { overflow .. vim.keycode('<C-e>') }, bang = true })
      end
    else
      api.nvim_win_set_cursor(win, { pos.row + 1, 0 })
      if view and view.focus ~= pos.row then
        view.focus = pos.row
        if view.compact[pos.row] then
          view.dirty = true
          api.nvim__redraw({ win = win, valid = false })
        end
      end
      if not view or not view.rows[pos.row] or view.compact[pos.row] then
        vim.cmd('redraw')
      end
      local offset = compact_offset(ctx, pos.row)
      local column = (offset + pos.sub - 1) * ctx.width + p.x + 1
      screen_column(ctx, pos.row, column)
    end
  else
    if saved then
      vim.wo[win][0].virtualedit = saved
      saved = nil
    end
    api.nvim_win_set_cursor(win, { pos.row + 1, p.byte })
  end
  local cur = fn.getcurpos()
  state.cursors[win] = {
    row = pos.row, col = cur[3], off = cur[4], byte = p.byte, source_row = p.source_row, goal = goal,
    virtualedit = saved, lines = pos.lines, sub = pos.sub, index = pos.index,
    width = ctx.width, height = ctx.height, wrap = ctx.wrap, tick = ctx.tick,
  }
end

local function context(buf, state)
  local win = api.nvim_get_current_win()
  local info = fn.getwininfo(win)[1]
  return {
    buf = buf, win = win, state = state, parser = state.parser,
    count = api.nvim_buf_line_count(buf), wrap = vim.wo[win].wrap,
    height = api.nvim_win_get_height(win),
    width = math.max(1, api.nvim_win_get_width(win) - info.textoff),
    textoff = info.textoff,
    wincol = info.wincol,
  }
end

-- A toggle can start in the middle of a fenced block. Move off the
-- hidden source immediately and preserve the exact byte for a round trip.
function M.enter_diagram(buf, state)
  local ctx = context(buf, state)
  local cursor = api.nvim_win_get_cursor(ctx.win)
  local row, byte = cursor[1] - 1, cursor[2]
  ctx.tick = api.nvim_buf_get_changedtick(buf)
  local lines = render.diagram_positions(ctx, row)
  if not lines or row == lines.diagram.first then return end
  local sub, index = locate(lines, byte, row)
  if row == lines.diagram.last then sub, index = #lines, 1 end
  place(ctx, { row = lines.diagram.first, lines = lines, sub = sub, index = index })
  local last = state.cursors[ctx.win]
  last.source_row, last.byte = row, byte
end

local function move(buf, state, key)
  local ctx = context(buf, state)
  local win = ctx.win
  local last = state.cursors[win]
  local cursor = api.nvim_win_get_cursor(win)
  local row, byte = cursor[1] - 1, cursor[2]
  local goal, lines
  ctx.tick = api.nvim_buf_get_changedtick(buf)
  local same = current(win, last)
  if same then
    byte, goal = last.byte, last.goal
    -- A split can return to its previous size with a new set of marks.
    -- Look up the live diagram rather than reusing a detached layout.
    if not last.lines.diagram and not last.lines.offscreen and last.width == ctx.width and last.height == ctx.height
        and last.wrap == ctx.wrap and last.tick == ctx.tick then
      lines = last.lines
    end
  end
  lines = lines or read(ctx, row)
  local diagram = lines.diagram
  local pos = { row = diagram and diagram.first or row, lines = lines }
  if last and lines == last.lines then
    pos.sub, pos.index = last.sub, last.index
  elseif diagram and same and last.source_row then
    pos.sub, pos.index = locate(lines, byte, last.source_row)
  elseif diagram and row ~= diagram.first and row ~= diagram.last then
    -- A native jump or enabling preview can start on hidden source.
    pos.sub, pos.index = locate(lines, byte, row)
  elseif diagram then
    pos.sub = row == diagram.last and #lines or diagram.active or 1
    pos.index = 1
    local x = fn.virtcol('.') - 1
    for i, p in ipairs(lines[pos.sub]) do
      if p.x <= x then pos.index = i end
    end
  else
    pos.sub, pos.index = locate(lines, byte)
  end
  local count = vim.v.count1
  if #lines == 0 then
    local backward = key == 'k' or key == 'b' or key == 'h'
    if not step_line(ctx, pos, backward and -1 or 1) then return end
    count = count - 1
  end
  if key == 'j' or key == 'k' then
    goal = goal or point(pos).x
    for _ = 1, count do
      if not vertical(ctx, pos, key == 'j' and 1 or -1, goal) then break end
    end
  else
    goal = nil
    if key == '0' then
      pos.index = 1
    elseif key == '$' then
      for _ = 2, count do
        if not step_line(ctx, pos, 1) then break end
      end
      pos.index = #pos.lines[pos.sub]
    elseif key == 'h' or key == 'l' then
      local dir = key == 'h' and -1 or 1
      for _ = 1, count do
        if pos.lines[pos.sub][pos.index + dir] then
          pos.index = pos.index + dir
        elseif not pos.lines.diagram and pos.lines[pos.sub + dir] then
          step_line(ctx, pos, dir)
        else
          break
        end
      end
    else
      for _ = 1, count do
        if not word(ctx, pos, key) then break end
      end
    end
  end
  place(ctx, pos, goal)
end

local function source_byte(buf, state, row, col)
  local win = api.nvim_get_current_win()
  local last = state.cursors[win]
  if current(win, last) then return last.byte end
  -- Mouse clicks and native motions can bypass the preview mappings.
  -- In a projected table, look up the glyph under the screen cursor.
  local view = state.table_views and state.table_views[win]
  if not view or view.rows[row] ~= 'wrapped' then return col end
  local ctx = context(buf, state)
  local data = view.compact[row]
  local anchor = data and data.group.anchor or row
  if anchor >= ctx.count then return col end
  local top = fn.screenpos(win, anchor + 1, 1).row
  if top == 0 then return col end
  if data then top = top + data.group.offset + data.offset end
  local info = fn.getwininfo(win)[1]
  local sub = info.winrow + info.winbar + fn.winline() - top
  local x = fn.wincol() - info.textoff - 1
  for _, p in ipairs(read(ctx, row)[sub] or {}) do
    if p.x == x then return p.byte end
  end
  return col
end

local function open_file(buf, state)
  local cursor = api.nvim_win_get_cursor(0)
  local row = cursor[1] - 1
  require('markdown.link').open(buf, state.parser, row, source_byte(buf, state, row, cursor[2]))
end

local keys = {
  h = 'h', j = 'j', k = 'k', l = 'l', w = 'w', b = 'b', e = 'e', ['0'] = '0', ['$'] = '$',
  gj = 'j', gk = 'k', ['<Left>'] = 'h', ['<Down>'] = 'j', ['<Up>'] = 'k', ['<Right>'] = 'l',
}

function M.attach(buf, state)
  state.cursors, state.maps = {}, {}
  for _, mode in ipairs({ 'n', 'x' }) do
    local existing = {}
    for _, map in ipairs(api.nvim_buf_get_keymap(buf, mode)) do
      existing[map.lhs] = map
    end
    local function map(key, callback)
      state.maps[#state.maps + 1] = { mode, key, existing[key], callback }
      vim.keymap.set(mode, key, callback, { buffer = buf, silent = true, desc = 'Markdown preview ' .. key })
    end
    for key, motion in pairs(keys) do
      map(key, function() move(buf, state, motion) end)
    end
    if mode == 'n' and require('markdown.config').options.links then
      map('gf', function() open_file(buf, state) end)
    end
  end
end

function M.detach(buf, state)
  api.nvim_buf_call(buf, function()
    for _, entry in ipairs(state.maps) do
      local mode, key, original, callback = unpack(entry, 1, 4)
      if fn.maparg(key, mode, false, true).callback == callback then
        vim.keymap.del(mode, key, { buffer = buf })
        if original then
          fn.mapset(mode, false, original)
        end
      end
    end
  end)
end

return M
