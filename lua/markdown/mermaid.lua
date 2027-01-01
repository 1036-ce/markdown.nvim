local api, width = vim.api, vim.fn.strdisplaywidth
local M = {}

-- Keep the label and stroke on the edge. Two arrows entering the same
-- node can have different meanings and must remain distinguishable.
local function arrow(s)
  local a, b = s:find('-->', 1, true)
  local start, stop, label = s:find('%-%.(.-)%.%->')
  local short = s:find('-.->', 1, true)
  if short and (not start or short <= start) then
    start, stop, label = short, short + 3, nil
  end
  if start and (not a or start < a) then
    return start, stop, { dotted = true, label = label and vim.trim(label) }
  end
  return a, b, {}
end

local function parse(lines)
  local nodes, direction, count = {}, nil, 0
  local special = false
  local function node(s)
    local id, tail = s:match('^([%w_]+)%s*(.*)$')
    if not id then return end
    local v = nodes[id]
    if not v then
      count = count + 1
      if count > 48 then return end
      v = { label = id, links = {}, incoming = 0 }
      nodes[id] = v
    end
    if tail ~= '' then
      local label = tail:match('^%[([^%[%]]+)%]$') or tail:match('^%{([^{}]+)%}$')
      if not label or label:find('%c') then return end
      v.label = label:match('^"(.+)"$') or label
      v.decision = tail:sub(1, 1) == '{'
    end
    return v
  end

  for _, raw in ipairs(lines) do
    if #raw > 512 then return end
    local s = vim.trim(raw):gsub(';%s*$', '')
    if s ~= '' and not s:match('^%%%%') then
      if not direction then
        direction = s:match('^flowchart%s+(%u%u)$') or s:match('^graph%s+(%u%u)$')
        if direction ~= 'TD' and direction ~= 'TB' and direction ~= 'LR' then return end
      else
        local prev, edge
        while true do
          local a, b, next_edge = arrow(s)
          local v = node(vim.trim(a and s:sub(1, a - 1) or s))
          if not v or v == prev then return end
          if prev then
            v.incoming = v.incoming + 1
            edge.to = v
            table.insert(prev.links, edge)
            if v.incoming > 1 or edge.dotted then special = true end
          end
          if not a then break end
          prev, edge, s = v, next_edge, vim.trim(s:sub(b + 1))
          local label = s:match('^|([^|]+)|')
          if label then
            if edge.label then return end
            edge.label = label
            s = vim.trim(s:sub(#label + 3))
          end
          if edge.label and edge.label:find('%c') then return end
        end
      end
    end
  end
  local root
  for _, v in pairs(nodes) do
    if v.incoming == 0 then
      if root then return end
      root = v
    end
  end
  return root, direction == 'LR', count, special
end

-- Span is measured across the direction of travel, in columns for TD
-- and rows for LR. Reserve space for edge labels before placing siblings.
local function tree(root, lr, remaining, limit, height)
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
    put(x, y, corners[1] .. bar .. corners[2])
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
        put(left, t, edge)
        draw(child, left + width(edge), offset)
      else
        local stem = fork and cross + 1 or y + 3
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
  local root, lr, count, special = parse(lines)
  if not root or width('─▼▶◇') ~= 4 then return end
  if not special then
    local rows = tree(root, lr, count, limit, height)
    if rows then return rows end
  end
  if not lr then
    return require('markdown.flow').compact(root, count, limit, height * 2)
  end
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

-- Anchor the picture to the opening fence and hide the rest of its source.
-- Motions can query a block beyond the viewport without installing marks.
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
  local rows = layout(lines, ctx.width, height - 2)
  local block = rows and {
    saved = math.max(0, last - first + 1 - #rows),
    split = #rows > height - 2 and math.floor(#rows / 2) or nil,
    height = #rows,
    first = first, last = last,
  } or false
  if positions then
    ctx.diagram_first, ctx.diagram_visible = first, block
    return block
  end
  local view = ctx.diagrams
  view.blocks[first] = block
  if not block then return false end

  local function anchor(row, text, virtual, above)
    api.nvim_buf_set_extmark(ctx.buf, view.ns, row, 0, {
      virt_text = text, virt_text_pos = 'overlay', priority = 230,
      virt_lines = virtual, virt_lines_above = above,
    })
  end
  -- Both fences are real cursor positions. Give each half of a tall
  -- diagram its own stop, so scrolling never jumps over a screen of text.
  if block.split then
    local mid = block.split
    anchor(first, rows[mid], vim.list_slice(rows, 1, mid - 1), true)
    anchor(last, rows[#rows], vim.list_slice(rows, mid + 1, #rows - 1), true)
  else
    anchor(first, table.remove(rows, 1), rows, false)
  end
  api.nvim_buf_set_extmark(ctx.buf, view.ns, first + 1, 0, {
    end_row = block.split and last - 1 or last, conceal_lines = '',
  })
  return block
end

return M
