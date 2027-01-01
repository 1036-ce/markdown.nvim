local api, width = vim.api, vim.fn.strdisplaywidth
local M = {}

-- Span is measured across the direction of travel, in columns for TD
-- and rows for LR. Reserve space for edge labels before placing siblings.
local function tree(root, lr, remaining, limit, height, record)
  local gap = lr and 1 or 3
  local function size(v, label)
    remaining = remaining - 1
    v.width = width(v.label) + 4
    v.child_span, v.label_width = 0, 0
    for i, edge in ipairs(v.links) do
      local child = edge.to
      size(child, edge.label)
      v.child_span = v.child_span + child.span + (i > 1 and gap or 0)
      v.label_width = math.max(v.label_width, width(edge.label or ''))
    end
    v.span = math.max(v.child_span, lr and 3 or math.max(v.width, 2 * width(label or '') + 4))
  end
  size(root)
  -- With at most one incoming edge per node, a cycle cannot be reached
  -- from the root. Check for disconnected cycles as well.
  if remaining ~= 0 or root.span > (lr and height or limit) then return end

  local canvas, rows, overflow = {}, 0, false
  local function put(x, y, text)
    local w = width(text)
    if x < 1 or y > height or x + w - 1 > limit then
      overflow = true
      return
    end
    rows = math.max(y, rows)
    canvas[y] = canvas[y] or {}
    table.insert(canvas[y], { x, text, w })
  end

  local function draw(v, x, y)
    if overflow then return end
    local kids = v.links
    local mid = (lr and y or x) + math.floor(v.span / 2)
    if lr then y = mid - 1 else x = mid - math.floor(v.width / 2) end
    local bar = ('─'):rep(v.width - 2)
    local corners = v.decision and { '◇', '◇', '◇', '◇' } or { '┌', '┐', '└', '┘' }
    if v.round then corners = { '╭', '╮', '╰', '╯' } end
    put(x, y, corners[1] .. bar .. corners[2])
    record(y + 1, x + 1, v)
    put(x, y + 1, '│ ' .. v.label .. ' ' .. (lr and #kids > 0 and '├' or '│'))
    if not lr and #kids > 0 then
      bar = ('─'):rep(mid - x - 1) .. '┬' .. ('─'):rep(x + v.width - mid - 2)
    end
    put(x, y + 2, corners[3] .. bar .. corners[4])
    if #kids == 0 then return end

    local start = mid - math.floor(v.child_span / 2)
    local ends, joints = {}, {}
    for i, edge in ipairs(kids) do
      local child = edge.to
      ends[i] = start + math.floor(child.span / 2)
      joints[ends[i]] = true
      start = start + child.span + gap
    end
    local fork = #kids > 1
    local cross = lr and x + v.width + 1 or y + 4
    if fork then
      if lr then put(cross - 1, mid, '─') else put(mid, cross - 1, '│') end
      for t = ends[1], ends[#kids] do
        local char
        if t == mid then char = joints[t] and '┼' or (lr and '┤' or '┴')
        elseif t == ends[1] then char = '┌'
        elseif t == ends[#kids] then char = lr and '└' or '┐'
        elseif joints[t] then char = lr and '├' or '┬'
        else char = lr and '│' or '─' end
        if lr then put(cross, t, char) else put(t, cross, char) end
      end
    end
    for i, link in ipairs(kids) do
      local child, t, label = link.to, ends[i], link.label or ''
      local offset = t - math.floor(child.span / 2)
      if lr then
        local left = fork and cross + 1 or x + v.width
        local edge = '─' .. label .. ('─'):rep(v.label_width - width(label) + 1) .. '▶'
        record(t, left, link)
        put(left, t, edge)
        draw(child, left + width(edge), offset)
      else
        local stem = fork and cross + 1 or y + 3
        record(stem, t + 1, link)
        put(t, stem, '│' .. (link.label and ' ' .. label or ''))
        put(t, stem + 1, '▼')
        draw(child, offset, stem + 2)
      end
    end
  end
  draw(root, 1, 1)
  if overflow then return end
  local out = {}
  for y = 1, rows do
    local row = canvas[y] or {}
    table.sort(row, function(a, b) return a[1] < b[1] end)
    local col, parts = 1, {}
    for _, part in ipairs(row) do
      if part[1] < col then return end
      parts[#parts + 1] = (' '):rep(part[1] - col) .. part[2]
      col = part[1] + part[3]
    end
    out[y] = { { table.concat(parts), 'Normal' } }
  end
  return out
end

local function layout(lines, limit, height)
  local graph = require('markdown.flow_parse')(lines)
  if not graph or width('─▼▶◇') ~= 4 then return end
  local root, lr, count = graph.root, graph.lr, #graph.nodes
  -- All layouts report label starts in screen cells. Source locations
  -- stay in bytes, so repeated labels and wide glyphs remain unambiguous.
  local rows, labels = nil, {}
  local function record(y, x, item)
    if not item.label then return end
    labels[y] = labels[y] or {}
    local group = item.styled and 'Accent' or item.title and 'Group' or item.decision and 'Decision'
        or item.links and 'Node' or 'Edge'
    labels[y][x] = {
      row = item.row, byte = item.byte, size = #item.label, raw_size = item.raw_size or #item.label,
      offsets = item.offsets, hl = 'MarkdownPreviewDiagram' .. group,
    }
  end
  if not graph.route and not graph.special then
    rows = tree(root, lr, count, limit, height, record)
  end
  if not rows and not graph.route and not lr then
    labels = {}
    rows = require('markdown.flow').compact(root, count, limit, record)
  end
  if not rows and (graph.route or graph.special or not lr) then
    labels = {}
    rows = require('markdown.flow_routes').draw(graph, limit, record)
  end
  return rows, labels
end

-- Apply the same highlights to the cursor row and all other rows.
local function decorate(rows, labels, limit)
  local text = {}
  for i, chunks in ipairs(rows) do
    local raw = chunks[1][1]
    text[i] = raw
    local spans = labels[i]
    local parts, start = {}, 1
    local function add(stop, group)
      if stop > start then
        parts[#parts + 1] = { raw:sub(start, stop - 1), group }
        start = stop
      end
    end
    if spans then
      local x, byte = 0, 1
      for _, ch in ipairs(vim.fn.split(raw, [[\zs]])) do
        local span = spans[x]
        if span then
          add(byte, 'MarkdownPreviewDiagramLine')
          add(byte + span.size, span.hl)
        end
        byte, x = byte + #ch, x + width(ch)
      end
    end
    add(#raw + 1, 'MarkdownPreviewDiagramLine')
    -- Keep the same background to the right of both virtual and cursor
    -- rows. Otherwise CursorLine bleeds through to the end of the window.
    local pad = limit - width(raw)
    if pad > 0 then parts[#parts + 1] = { (' '):rep(pad), 'Normal' } end
    rows[i] = parts
  end
  return text
end

function M.clear(buf, state)
  for _, view in pairs(state.diagram_views or {}) do
    api.nvim_buf_clear_namespace(buf, view.ns, 0, -1)
  end
  state.diagram_views = nil
end

function M.prepare(ctx)
  local state, win = ctx.state, ctx.win
  local tick = api.nvim_buf_get_changedtick(ctx.buf)
  local height = api.nvim_win_get_height(win)
  state.diagram_views = state.diagram_views or {}
  for id, view in pairs(state.diagram_views) do
    if view.tick ~= tick or not api.nvim_win_is_valid(id) or api.nvim_win_get_buf(id) ~= ctx.buf
        or (id == win and (view.width ~= ctx.width or view.height ~= height)) then
      api.nvim_buf_clear_namespace(ctx.buf, view.ns, 0, -1)
      state.diagram_views[id] = nil
    end
  end
  if not state.diagram_views[win] then
    local ns = api.nvim_create_namespace('markdown.mermaid.' .. win)
    api.nvim__ns_set(ns, { wins = { win } })
    state.diagram_views[win] = { ns = ns, width = ctx.width, height = height, tick = tick, blocks = {} }
  end
  ctx.diagrams = state.diagram_views[win]
end

-- Neovim cannot put the cursor on a virtual line. Paint the active
-- diagram row on the opening fence, keeping the other rows above/below it.
local function paint(buf, view, block, sub)
  if block.active == sub then return end
  local rows, first = block.rows, block.first
  block.above = api.nvim_buf_set_extmark(buf, view.ns, first, 0, {
    id = block.above, priority = 230, virt_text_win_col = 0,
    virt_text = rows[sub],
    virt_lines = vim.list_slice(rows, 1, sub - 1), virt_lines_above = true,
  })
  block.below = api.nvim_buf_set_extmark(buf, view.ns, first, 0, {
    id = block.below, virt_lines = vim.list_slice(rows, sub + 1),
  })
  block.active = sub
end

local function install(ctx, block, sub)
  if not ctx.diagrams then M.prepare(ctx) end
  local view = ctx.diagrams
  if not block.active then
    view.blocks[block.first] = block
    api.nvim_buf_set_extmark(ctx.buf, view.ns, block.first + 1, 0, {
      end_row = block.last, conceal_lines = '',
    })
  end
  paint(ctx.buf, view, block, sub)
end

function M.focus(ctx, block, sub)
  local previous = block.active or 1
  if block.active == sub then return end
  local before = vim.fn.winsaveview()
  -- Extmarks invalidate the row. Let Neovim draw the new anchor, viewport
  -- and cursor together instead of flushing a frame mid-motion.
  install(ctx, block, sub)
  -- When the viewport starts inside a diagram, topfill counts the virtual
  -- rows above the anchor. Preserve the first visible row as it moves.
  if before.topline == block.first + 1 then
    local fill = math.max(0, math.min(ctx.height - 1, before.topfill + sub - previous))
    vim.fn.winrestview({ topline = before.topline, topfill = fill })
  end
end

-- Build cursor stops only when a motion reaches the diagram. Skip layout
-- padding, but retain spaces within labels and every connector glyph.
function M.positions(block)
  if block.points then return block.points end
  local lines = { diagram = block }
  for i, text in ipairs(block.text) do
    local points, x, source, offset = {}, 0, nil, 0
    local labels = block.labels[i]
    local removed = 0
    for _, glyph in ipairs(vim.fn.split(text, [[\zs]])) do
      if labels and labels[x] then source, offset, removed = labels[x], 0, 0 end
      if source and source.offsets then removed = source.offsets[offset] or removed end
      if source or glyph ~= ' ' then
        points[#points + 1] = {
          text = glyph, x = x, byte = source and source.byte + offset + removed or 0,
          source_row = source and block.first + source.row,
        }
      end
      if source then
        offset = offset + #glyph
        if offset >= source.size then source = nil end
      end
      x = x + width(glyph)
    end
    if #points == 0 then points[1] = { text = ' ', x = 0, byte = 0 } end
    lines[i] = points
  end
  block.points = lines
  return lines
end

-- Resizing a split rebuilds its layout. A node can move to another row
-- when the diagram switches between boxed and compact rendering.
local function resume(ctx, block)
  local last = ctx.state.cursors[ctx.win]
  if not last or not last.lines.diagram or last.row ~= block.first
      or last.tick ~= api.nvim_buf_get_changedtick(ctx.buf) then return 1 end
  if last.source_row then
    for sub, labels in pairs(block.labels) do
      for _, label in pairs(labels) do
        if block.first + label.row == last.source_row and last.byte >= label.byte
            and last.byte < label.byte + label.raw_size then
          return sub
        end
      end
    end
  end
  return math.min(last.sub, #block.rows)
end

function M.show(ctx, node, positions)
  local first, col = node:start()
  local last = node:named_child(node:named_child_count() - 1):start()
  if col ~= 0 or last - first > 129 then return end
  local height = api.nvim_win_get_height(ctx.win)
  if positions then
    local views = ctx.state.diagram_views
    local view = views and views[ctx.win]
    if view and view.width == ctx.width and view.height == height and view.tick == ctx.tick
        and view.blocks[first] ~= nil then
      return view.blocks[first]
    end
    -- Reuse a result for all rows crossed by the same offscreen motion.
    if ctx.diagram_first == first then return ctx.diagram_visible end
  else
    if not ctx.diagrams then M.prepare(ctx) end
    local block = ctx.diagrams.blocks[first]
    if block ~= nil then return block end
  end
  local lines = api.nvim_buf_get_lines(ctx.buf, first + 1, last, false)
  local rows, labels = layout(lines, ctx.width, height - 2)
  local block = rows and {
    saved = math.max(0, last - first + 1 - #rows),
    first = first, last = last, rows = rows, labels = labels, text = decorate(rows, labels, ctx.width),
  } or false
  if positions then
    ctx.diagram_first, ctx.diagram_visible = first, block
  elseif block then
    install(ctx, block, resume(ctx, block))
  else
    ctx.diagrams.blocks[first] = false
  end
  return block
end

return M
