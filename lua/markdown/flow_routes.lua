-- General flowcharts use declaration order for the main path. Draw every
-- non-adjacent edge in a separate lane outside the nodes. A crossing (╪)
-- never implies a junction. Reuse a lane only after its last endpoint.
local width = vim.fn.strdisplaywidth
local M = {}

local function canvas(limit, record)
  local rows, bottom, invalid = {}, 0, false
  local function put(x, y, text, item)
    if x < 1 or y < 1 or x + width(text) - 1 > limit then invalid = true return end
    bottom = math.max(bottom, y)
    rows[y] = rows[y] or {}
    local old = rows[y][x]
    if old then
      local a, b = old[1], text
      local crossing = (a == '─' or a == '┄') and (b == '│' or b == '┊')
          or (b == '─' or b == '┄') and (a == '│' or a == '┊')
      if crossing and not item and not old[2] then
        text = '╪'
      else
        invalid = true
      end
    end
    rows[y][x] = { text, item }
  end
  local function finish()
    if invalid then return end
    local out = {}
    for y = 1, bottom do
      local row, parts, col = rows[y] or {}, {}, 1
      local xs = vim.tbl_keys(row)
      table.sort(xs)
      for _, x in ipairs(xs) do
        if x < col then return end
        local text, item = unpack(row[x])
        if item then record(y, x - 1, item) end
        parts[#parts + 1] = (' '):rep(x - col) .. text
        col = x + width(text)
      end
      out[y] = { { table.concat(parts), 'Normal' } }
    end
    return out
  end
  return put, finish
end

local function prepare(graph)
  local nodes, routes = graph.nodes, {}
  local component = {}
  for i, v in ipairs(nodes) do component[v] = i end
  for _, v in ipairs(nodes) do
    v.ports = { [-1] = {}, [1] = {} }
    v.left, v.right = '[', ']'
    if v.decision then v.left, v.right = '◇', '◇'
    elseif v.round then v.left, v.right = '(', ')' end
    for _, edge in ipairs(v.links) do
      local other = component[edge.to]
      if other ~= component[v] then
        for _, node in ipairs(nodes) do
          if component[node] == other then component[node] = component[v] end
        end
      end
      if edge.to.index == v.index + 1 and not v.direct then
        v.direct = edge
      else
        edge.from = v
        edge.start = math.min(v.index, edge.to.index)
        edge.finish = math.max(v.index, edge.to.index)
        routes[#routes + 1] = edge
      end
    end
  end
  -- Placing disconnected components in one column implies a relationship.
  for _, id in pairs(component) do
    if id ~= component[nodes[1]] then return end
  end
  table.sort(routes, function(a, b)
    if a.start ~= b.start then return a.start < b.start end
    return a.finish < b.finish
  end)
  local lanes = { [-1] = {}, [1] = {} }
  for _, edge in ipairs(routes) do
    local a, b = edge.from, edge.to
    local function load(side)
      return #a.ports[side] + #b.ports[side]
    end
    local side = a.index < b.index and 1 or -1
    if load(side) > load(-side) then side = -side end
    local slots, n = lanes[side], 1
    while slots[n] and slots[n] >= edge.start do n = n + 1 end
    slots[n], edge.side, edge.lane = edge.finish, side, n
    table.insert(a.ports[side], edge)
    table.insert(b.ports[side], edge)
  end
  return routes, lanes
end

local function vertical(graph, limit, record, routes, lanes)
  local put, finish = canvas(limit, record)
  local left, right, title = 0, 0, 0
  local margins = { [-1] = 0, [1] = 0 }
  for _, v in ipairs(graph.nodes) do
    v.w = width(v.label) + 4
    local half = math.floor(v.w / 2)
    left, right = math.max(left, half), math.max(right, v.w - half - 1)
    if v.direct and v.direct.label then right = math.max(right, width(v.direct.label) + 1) end
    if v.group then title = math.max(title, width(v.group.label)) end
  end
  if title > 0 then
    left = math.max(left + 2, title + 5)
    right = right + 2
  end
  for _, edge in ipairs(routes) do
    local side_width = edge.side < 0 and left or right
    local half = math.floor(edge.from.w / 2)
    local endpoint = edge.side < 0 and half or edge.from.w - half - 1
    local margin = endpoint + (edge.label and width(edge.label) + 1 or 0) + (edge.both and 1 or 0) - side_width
    margins[edge.side] = math.max(margins[edge.side], margin)
  end
  local function distance(side, lane)
    return (side < 0 and left or right) + margins[side] + 1 + 2 * lane
  end
  local mid = 1 + (#lanes[-1] > 0 and distance(-1, #lanes[-1]) or left)
  if title > 0 then
    local extra = #lanes[1] > 0 and margins[1] + 1 + 2 * #lanes[1] or 0
    right = math.max(right, math.min(left, limit - mid - extra))
  end
  if mid + right > limit then return end
  local y, group, top = 1, nil, nil
  for _, v in ipairs(graph.nodes) do
    if v.group ~= group then
      group = v.group
      if group then
        local prev = graph.nodes[v.index - 1]
        local entry = prev and prev.direct
        put(mid - left, y, '╭─ ')
        put(mid - left + 3, y, group.label, group)
        local gap = left - width(group.label) - 4
        put(mid - gap - 1, y, ' ' .. ('─'):rep(gap) .. (entry and '┼' or '─') .. ('─'):rep(right - 1) .. '╮')
        top, y = y, y + 1
        if entry then
          put(mid, y, entry.dotted and '┊' or '│')
          put(mid, y + 1, '▼')
          y = y + 2
        end
      end
    end
    local x = mid - math.floor(v.w / 2)
    local h = math.max(1, #v.ports[-1], #v.ports[1])
    if h > 1 then
      put(x, y, '╭' .. ('─'):rep(v.w - 2) .. '╮')
      y = y + 1
    end
    for i = 1, h do
      put(x, y, h == 1 and v.left or '│')
      put(x + v.w - 1, y, h == 1 and v.right or '│')
      if i == math.ceil(h / 2) then put(x + 2, y, v.label, v) end
      for _, side in ipairs({ -1, 1 }) do
        local edge = v.ports[side][i]
        if edge then
          local dest = edge.to == v
          local arrow = dest or edge.both
          local sx = side < 0 and x - 1 or x + v.w
          local rail = mid + side * distance(side, edge.lane)
          if dest then edge.ey = y else edge.sy = y end
          edge.rail = rail
          if arrow then
            put(sx, y, side < 0 and '▶' or '◀')
            sx = sx + side
          end
          local stroke = edge.dotted and '┄' or '─'
          if edge.label and not dest then
            put(sx, y, stroke)
            local n = width(edge.label)
            put(side < 0 and sx - n or sx + 1, y, edge.label, edge)
            sx = sx + side * (n + 1)
          end
          for col = sx, rail - side, side do put(col, y, stroke) end
        end
      end
      y = y + 1
    end
    if h > 1 then
      put(x, y, '╰' .. ('─'):rep(v.w - 2) .. '╯')
      y = y + 1
    end
    local next_node = graph.nodes[v.index + 1]
    if group and (not next_node or next_node.group ~= group) then
      for line = top + 1, y - 1 do
        put(mid - left, line, '│')
        put(mid + right, line, '│')
      end
      put(mid - left, y, '╰' .. ('─'):rep(left - 1) .. (v.direct and '┼' or '─') .. ('─'):rep(right - 1) .. '╯')
      y = y + 1
    end
    local edge = v.direct
    if edge then
      if edge.both then put(mid, y, '▲') y = y + 1 end
      put(mid, y, edge.dotted and '┊' or '│')
      if edge.label then put(mid + 2, y, edge.label, edge) end
      y = y + 1
      if not next_node.group or next_node.group == group then
        put(mid, y, '▼')
        y = y + 1
      end
    else
      y = y + 1
    end
  end
  for _, e in ipairs(routes) do
    local a, b = math.min(e.sy, e.ey), math.max(e.sy, e.ey)
    put(e.rail, a, e.side < 0 and '┌' or '┐')
    for i = a + 1, b - 1 do put(e.rail, i, e.dotted and '┊' or '│') end
    put(e.rail, b, e.side < 0 and '└' or '┘')
  end
  return finish()
end

-- A fan-in followed by a fan-out reads naturally in three columns.
-- The two buses meet only through the central node.
local function hub(graph, limit, record)
  local center, inputs, outputs
  for _, v in ipairs(graph.nodes) do
    if v.incoming > 1 then
      if center then return end
      center = v
    end
  end
  if not center then return end
  inputs, outputs = {}, {}
  local function plain(edge)
    return not edge.both and not edge.dotted and not edge.label
  end
  for _, v in ipairs(graph.nodes) do
    if v.incoming == 0 then
      if #v.links ~= 1 or v.links[1].to ~= center or not plain(v.links[1]) then return end
      table.insert(inputs, v)
    end
  end
  for _, edge in ipairs(center.links) do
    if not plain(edge) or #edge.to.links > 0 then return end
    table.insert(outputs, edge.to)
  end
  if #inputs ~= center.incoming or #inputs + #outputs + 1 ~= #graph.nodes then return end
  local put, finish = canvas(limit, record)
  local function box(x, y, v)
    put(x, y, v.left .. ' ')
    put(x + 2, y, v.label, v)
    put(x + width(v.label) + 2, y, ' ' .. v.right)
  end
  local mid = math.max(#inputs, #outputs)
  local rail = 1
  for _, v in ipairs(inputs) do rail = math.max(rail, width(v.label) + 8) end
  local function bus(list, x, incoming)
    local n = #list
    for i, v in ipairs(list) do
      local row = mid + 2 * i - n - 1
      if incoming then
        box(x - 7 - width(v.label), row, v)
        put(x - 3, row, '───')
      else
        put(x + 1, row, '──▶')
        box(x + 4, row, v)
      end
    end
    for d = 1 - n, n - 1 do
      local ch = '│'
      if n == 1 then ch = '─'
      elseif d == 0 then ch = n % 2 == 1 and '┼' or (incoming and '├' or '┤')
      elseif d == 1 - n then ch = incoming and '┐' or '┌'
      elseif d == n - 1 then ch = incoming and '┘' or '└'
      elseif (d + n) % 2 == 1 then ch = incoming and '┤' or '├' end
      put(x, mid + d, ch)
    end
  end
  bus(inputs, rail, true)
  put(rail + 1, mid, '──▶')
  box(rail + 4, mid, center)
  if #outputs > 0 then
    rail = rail + width(center.label) + 8
    put(rail, mid, '──')
    bus(outputs, rail + 2, false)
  end
  return finish()
end

-- Horizontal chains use the same lanes above and below the nodes.
local function horizontal(graph, limit, record, routes, lanes)
  local put, finish = canvas(limit, record)
  local y = #lanes[-1] > 0 and 2 + #lanes[-1] * 2 or 1
  local needed = 0
  for i, v in ipairs(graph.nodes) do
    v.min_width = 2 * math.max(#v.ports[-1], #v.ports[1]) + 1
    needed = needed + math.max(width(v.label) + 2, v.min_width)
    if i < #graph.nodes then
      needed = needed + (v.direct and 3 + width(v.direct.label or '') or 2)
    end
  end
  local x = 1
  for _, v in ipairs(graph.nodes) do
    local framed = needed <= limit or v.decision or v.round
    local w = math.max(width(v.label) + (framed and 2 or 0), v.min_width)
    if x + w - 1 > limit then return end
    if framed then
      put(x, y, v.left)
      put(x + w - 1, y, v.right)
    end
    put(x + math.floor((w - width(v.label)) / 2), y, v.label, v)
    for side, ports in pairs(v.ports) do
      for i, e in ipairs(ports) do
        local col = x + math.floor((w - 1) / 2) + 2 * i - #ports - 1
        local rail = y + side * (1 + 2 * e.lane)
        local dest = e.to == v
        if dest then e.ex = col else e.sx = col end
        e.rail = rail
        for row = y + side, rail - side, side do
          local arrow = row == y + side and (dest or e.both)
          put(col, row, arrow and (side < 0 and '▼' or '▲') or (e.dotted and '┊' or '│'))
        end
      end
    end
    x = x + w
    local edge = v.direct
    if edge then
      local dash = edge.dotted and '┄' or '─'
      put(x, y, edge.both and '◀' or dash)
      x = x + 1
      if edge.label then
        put(x, y, edge.label, edge)
        x = x + width(edge.label)
      end
      put(x, y, dash .. '▶')
      x = x + 2
    else
      x = x + 2
    end
  end
  for _, e in ipairs(routes) do
    local a, b = math.min(e.sx, e.ex), math.max(e.sx, e.ex)
    put(a, e.rail, e.side < 0 and '┌' or '└')
    local size = width(e.label or '')
    local start = math.floor((a + b - size + 1) / 2)
    if e.label then put(start, e.rail, e.label, e) end
    for i = a + 1, b - 1 do
      if i < start or i >= start + size then put(i, e.rail, e.dotted and '┄' or '─') end
    end
    put(b, e.rail, e.side < 0 and '┐' or '┘')
  end
  return finish()
end

function M.draw(graph, limit, record)
  local routes, lanes = prepare(graph)
  if not routes then return end
  if graph.lr then
    return hub(graph, limit, record) or horizontal(graph, limit, record, routes, lanes)
  end
  return vertical(graph, limit, record, routes, lanes)
end

return M
