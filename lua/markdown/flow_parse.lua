-- A bounded flowchart grammar. Preserve byte offsets through trimming,
-- quoted labels and entity decoding for motions back into the source.
local entities = { lt = '<', gt = '>', amp = '&', quot = '"', apos = "'" }

local function label(item, text, row, byte)
  if text:sub(1, 1) == '"' and text:sub(-1) == '"' then
    text, byte = text:sub(2, -2), byte + 1
  end
  if text == '' or text:find('%c') then return false end
  item.row, item.byte, item.raw_size = row, byte, #text
  item.offsets = nil
  local removed = 0
  item.label = text:gsub('()&(%a+);', function(start, name)
    local glyph = entities[name]
    if not glyph then return end
    local pos = start - 1 - removed
    removed = removed + #name + 1
    item.offsets = item.offsets or {}
    item.offsets[pos + 1] = removed
    return glyph
  end)
  return true
end

local function arrow(s)
  if s:sub(1, 4) == '<-->' then return 4, { both = true } end
  if s:sub(1, 3) == '-->' then return 3, {} end
  if s:sub(1, 4) == '-.->' then return 4, { dotted = true } end
  local _, stop, text = s:find('^%-%.(.-)%.%->')
  if stop then return stop, { dotted = true }, text end
  _, stop, text = s:find('^%-%-%s+(.-)%s+%-%->')
  if stop then return stop, {}, text end
end

local shapes = {
  { '([', '])', 'round' }, { '((', '))', 'round' }, { '(', ')', 'round' },
  { '[', ']', 'box' }, { '{', '}', 'decision' },
}

-- Read a node before looking for the next arrow. A quoted node label
-- may itself contain brackets, arrows or semicolons.
local function node(graph, s, row, offset)
  local id, rest = s:match('^([%w_]+)%s*(.*)$')
  if not id then return end
  local v = graph.ids[id]
  if not v then
    if #graph.nodes >= 48 then return end
    v = { label = id, links = {}, incoming = 0, row = row, byte = offset, index = #graph.nodes + 1 }
    graph.ids[id] = v
    table.insert(graph.nodes, v)
  end
  if graph.group and not v.group then v.group = graph.group end
  for _, spec in ipairs(shapes) do
    local open, close, shape = unpack(spec)
    if rest:sub(1, #open) == open then
      local start = #open + 1
      local quoted = rest:sub(start, start) == '"'
      local finish = rest:find(quoted and '"' .. close or close, start + 1, true)
      if not finish then return end
      if quoted then finish = finish + 1 end
      local text = rest:sub(start, finish - 1)
      if not quoted and text:find(open, 1, true) then return end
      if not label(v, text, row, offset + #s - #rest + #open) then return end
      v.decision, v.round = shape == 'decision', shape == 'round'
      rest = rest:sub(finish + #close)
      break
    end
  end
  return v, vim.trim(rest)
end

local function chain(graph, s, row, finish)
  local prev, edge
  while true do
    local v, rest = node(graph, s, row, finish - #s)
    if not v or v == prev then return end
    if prev then
      graph.edges = graph.edges + 1
      if graph.edges > 96 then return end
      v.incoming = v.incoming + 1
      edge.to = v
      table.insert(prev.links, edge)
      if v.incoming > 1 or edge.dotted then graph.special = true end
      if edge.both then graph.route = true end
    end
    if rest == '' or rest:sub(1, 1) == ';' then return rest end
    local stop, link, raw = arrow(rest)
    if not stop then return end
    prev, edge, s = v, link, vim.trim(rest:sub(stop + 1))
    if raw then
      local text = vim.trim(raw)
      if not label(edge, text, row, finish - #rest + rest:find(text, 3, true) - 1) then return end
    elseif s:sub(1, 1) == '|' then
      local text = s:match('^|([^|]+)|')
      if not text or not label(edge, text, row, finish - #s + 1) then return end
      s = vim.trim(s:sub(#text + 3))
    end
  end
end

-- Mermaid styles are translated to the user's theme. Never execute CSS,
-- links or directives supplied by a Markdown document.
local function style(graph, s)
  local id, attrs = s:match('^style%s+([%w_]+)%s+(.+)$')
  local v = graph.ids[id]
  if not v then return false end
  for attr in (attrs .. ','):gmatch('(.-),') do
    local key, value = attr:match('^%s*([%a%-]+)%s*:%s*(%S+)%s*$')
    if key == 'fill' or key == 'color' or key == 'stroke' then
      if not value:match('^#%x%x%x$') and not value:match('^#%x%x%x%x%x%x$') then return false end
    elseif key ~= 'stroke-width' or not value:match('^%d+px$') then
      return false
    end
  end
  v.styled = true
  return true
end

return function(lines)
  local g = { nodes = {}, ids = {}, edges = 0 }
  for row, raw in ipairs(lines) do
    if #raw > 512 then return end
    local s = vim.trim(raw)
    local finish = #raw:gsub('%s+$', '')
    if s ~= '' and not s:match('^%%%%') then
      if not g.dir then
        local head, tail = s:match('^([^;]+)(.*)$')
        if not head then return end
        g.dir = head:match('^flowchart%s+(%u%u)%s*$') or head:match('^graph%s+(%u%u)%s*$')
        if g.dir ~= 'TD' and g.dir ~= 'TB' and g.dir ~= 'LR' then return end
        g.lr = g.dir == 'LR'
        s = tail
      end
      if s:match('^subgraph%s') then
        if g.group or g.lr then return end
        local title = s:match('^subgraph%s+[%w_]+%s*%[(.+)%]$') or s:match('^subgraph%s+([^%[%]]+)$')
        if not title then return end
        g.group, g.route = { title = true }, true
        if not label(g.group, title, row, finish - #s + s:find(title, 10, true) - 1) then return end
      elseif s == 'end' then
        if not g.group then return end
        g.group = nil
      elseif s:match('^style%s') then
        if not style(g, (s:gsub(';$', ''))) then return end
      else
        while s ~= '' do
          s = vim.trim((s:gsub('^;', '')))
          if s ~= '' then
            s = chain(g, s, row, finish)
            if not s then return end
          end
        end
      end
    end
  end
  if g.group or #g.nodes == 0 then return end
  for _, v in ipairs(g.nodes) do
    if v.incoming == 0 then
      if g.root then g.route = true end
      g.root = v
    end
  end
  if not g.root then g.route = true end
  return g
end
