local api, width = vim.api, vim.fn.strdisplaywidth
local M = {}

-- Only lay out rooted trees. Reject the entire block on unsupported syntax,
-- so a missing edge can never silently change the meaning of a diagram.
local function parse(lines)
  local nodes, direction, count = {}, nil, 0
  local function node(s)
    local id, tail = s:match('^([%w_]+)%s*(.*)$')
    if not id then return end
    local v = nodes[id]
    if not v then
      count = count + 1
      if count > 48 then return end
      v = { label = id, children = {} }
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
          local a, b = s:find('-->', 1, true)
          local v = node(vim.trim(a and s:sub(1, a - 1) or s))
          if not v or v == prev then return end
          if prev then
            if v.parent then return end
            v.parent, v.edge = prev, edge
            table.insert(prev.children, v)
          end
          if not a then break end
          prev, s = v, vim.trim(s:sub(b + 1))
          edge = s:match('^|([^|]+)|')
          if edge then
            if edge:find('%c') then return end
            s = vim.trim(s:sub(#edge + 3))
          end
        end
      end
    end
  end
  local root
  for _, v in pairs(nodes) do
    if not v.parent then
      if root then return end
      root = v
    end
  end
  return root, direction == 'LR', count
end

-- Span is measured across the direction of travel, in columns for TD
-- and rows for LR. Reserve space for edge labels before placing siblings.
local function layout(lines, limit, height)
  local root, lr, remaining = parse(lines)
  if not root or width('─▼▶◇') ~= 4 then return end
  local gap = lr and 1 or 3
  local function size(v)
    remaining = remaining - 1
    v.width = width(v.label) + 4
    v.child_span, v.label_width = 0, 0
    for i, child in ipairs(v.children) do
      size(child)
      v.child_span = v.child_span + child.span + (i > 1 and gap or 0)
      v.label_width = math.max(v.label_width, width(child.edge or ''))
    end
    v.span = math.max(v.child_span, lr and 3 or math.max(v.width, 2 * width(v.edge or '') + 4))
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
    local kids = v.children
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
    for i, child in ipairs(kids) do
      ends[i] = start + math.floor(child.span / 2)
      joints[ends[i]] = true
      start = start + child.span + gap
    end
    local fork = #kids > 1
    local cross = lr and x + v.width + 1 or y + 3
    if fork then
      if lr then put(cross - 1, mid, '─') end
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
    for i, child in ipairs(kids) do
      local t, label = ends[i], child.edge or ''
      local offset = t - math.floor(child.span / 2)
      if lr then
        local left = fork and cross + 1 or x + v.width
        local edge = '─' .. label .. ('─'):rep(v.label_width - width(label) + 1) .. '▶'
        put(left, t, edge)
        draw(child, left + width(edge), offset)
      else
        local top = fork and cross + 1 or cross
        if v.label_width > 0 then
          put(t, top, '│' .. (child.edge and ' ' .. label or ''))
          top = top + 1
        end
        put(t, top, '▼')
        draw(child, offset, top + 1)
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
      return view.blocks[first] ~= false
    end
    -- Reuse a result for all rows crossed by the same offscreen motion.
    if ctx.diagram_first == first then return ctx.diagram_visible end
  else
    if not ctx.diagrams then M.prepare(ctx) end
    local block = ctx.diagrams.blocks[first]
    if block ~= nil then return block ~= false, block end
  end
  local lines = api.nvim_buf_get_lines(ctx.buf, first + 1, last, false)
  local rows = layout(lines, ctx.width, height - 2)
  if positions then
    ctx.diagram_first, ctx.diagram_visible = first, rows ~= nil
    return ctx.diagram_visible
  end
  local view = ctx.diagrams
  local saved = rows and math.max(0, last - first + 1 - #rows) or false
  view.blocks[first] = saved
  if rows then
    api.nvim_buf_set_extmark(ctx.buf, view.ns, first, 0, {
      virt_text = table.remove(rows, 1), virt_text_pos = 'overlay',
      virt_lines = rows, priority = 230,
    })
    api.nvim_buf_set_extmark(ctx.buf, view.ns, first + 1, 0, { end_row = last, conceal_lines = '' })
  end
  return rows ~= nil, saved
end

return M
