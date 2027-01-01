local width = vim.fn.strdisplaywidth
local M = {}

-- A level has either one node or several parallel paths. Paths keep their
-- column until they all enter one shared successor. Reject partial joins,
-- crossings and cycles instead of guessing which nodes an arrow connects.
local function levels(root, count)
  local out, seen, nodes = {}, {}, { root }
  while #nodes > 0 do
    local edges, targets = {}, {}
    for _, node in ipairs(nodes) do
      if seen[node] or (#nodes > 1 and #node.links > 1) then return end
      seen[node], count = true, count - 1
      for _, edge in ipairs(node.links) do
        edges[#edges + 1] = edge
        targets[#targets + 1] = edge.to
      end
    end
    if #nodes > 1 and #edges > 0 and #edges ~= #nodes then return end
    local join = #edges > 1 and targets[1].incoming > 1
    if join then
      if #nodes == 1 or targets[1].incoming ~= #edges then return end
      for _, target in ipairs(targets) do
        if target ~= targets[1] then return end
      end
      targets = { targets[1] }
    else
      for _, target in ipairs(targets) do
        if target.incoming ~= 1 then return end
      end
    end
    out[#out + 1] = { nodes = nodes, edges = edges, join = join }
    nodes = targets
  end
  if count == 0 then return out end
end

local function measure(layers)
  local columns, widest = {}, 0
  for _, layer in ipairs(layers) do
    if #layer.nodes == 1 then columns = { 0 } end
    layer.columns = columns
    for i, node in ipairs(layer.nodes) do
      node.text = node.decision and ('◇ ' .. node.label .. ' ◇') or ('[ ' .. node.label .. ' ]')
      if node.round then node.text = '( ' .. node.label .. ' )' end
      columns[i] = math.max(columns[i], width(node.text))
    end
    if #layer.nodes == 1 and #layer.edges > 1 then columns = {} end
    layer.paths = columns
    for i, edge in ipairs(layer.edges) do
      columns[i] = math.max(columns[i] or 0, 2 * width(edge.label or '') + 4)
    end
    local total = -3
    for _, w in ipairs(layer.columns) do total = total + w + 3 end
    widest = math.max(widest, total)
  end
  return widest
end

local function centers(columns, middle)
  local span, points = -3, {}
  for _, w in ipairs(columns) do span = span + w + 3 end
  local start = middle - math.floor(span / 2)
  for i, w in ipairs(columns) do
    points[i] = start + math.floor(w / 2)
    start = start + w + 3
  end
  return points
end

local function junction(points, middle, join)
  local joints, chars = {}, {}
  for _, x in ipairs(points) do joints[x] = true end
  for x = points[1], points[#points] do
    local ch = '─'
    if x == middle then ch = joints[x] and '┼' or (join and '┬' or '┴')
    elseif x == points[1] then ch = join and '└' or '┌'
    elseif x == points[#points] then ch = join and '┘' or '┐'
    elseif joints[x] then ch = join and '┴' or '┬' end
    chars[#chars + 1] = ch
  end
  return (' '):rep(points[1]) .. table.concat(chars)
end

-- Use one row per node and keep arrow labels beside their own paths.
function M.compact(root, count, limit, record)
  local layers = levels(root, count)
  if not layers or width('┊') ~= 1 then return end
  local span = measure(layers)
  if span > limit then return end
  local middle = math.floor(span / 2)
  local indent = (' '):rep(middle)
  local rows = {}
  local function emit(text)
    rows[#rows + 1] = { { text, 'Normal' } }
  end
  for _, layer in ipairs(layers) do
    local points, line = centers(layer.columns, middle), ''
    for i, node in ipairs(layer.nodes) do
      local start = points[i] - math.floor(width(node.text) / 2)
      record(#rows + 1, start + 2, node)
      line = line .. (' '):rep(start - width(line)) .. node.text
    end
    emit(line)
    if #layer.edges > 0 then
      points = centers(layer.paths, middle)
      if #layer.nodes == 1 and #points > 1 then
        emit(indent .. '│')
        emit(junction(points, middle, false))
      end
      local paths, arrows = '', ''
      for i, edge in ipairs(layer.edges) do
        record(#rows + 1, points[i] + 2, edge)
        local label = edge.label and ' ' .. edge.label or ''
        local stroke = edge.dotted and '┊' or '│'
        paths = paths .. (' '):rep(points[i] - width(paths)) .. stroke .. label
        arrows = arrows .. (' '):rep(points[i] - width(arrows)) .. '▼'
      end
      emit(paths)
      if layer.join then
        emit(junction(points, middle, true))
        emit(indent .. '│')
        emit(indent .. '▼')
      else
        emit(arrows)
      end
    end
  end
  return rows
end

return M
