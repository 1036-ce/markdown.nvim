local api = vim.api
local ts = vim.treesitter
local config = require('markdown.config')
local ns = api.nvim_create_namespace('markdown.preview')
local conceal_ns = api.nvim_create_namespace('markdown.conceal')
local M = {}

local blocks = ts.query.parse('markdown', [[
  (atx_heading) @heading
  (setext_heading) @setext
  [(list_marker_minus) (list_marker_plus) (list_marker_star)
   (list_marker_dot) (list_marker_parenthesis)] @list
  [(block_quote_marker) (block_continuation)] @quote
  (thematic_break) @rule
  [(fenced_code_block) (indented_code_block)] @code
  (fenced_code_block_delimiter) @fence
]])

local tables = ts.query.parse('markdown', '[(pipe_table) (ERROR)] @table')

local diagrams = ts.query.parse('markdown', [[
  ((fenced_code_block
    (info_string (language) @lang)
    (code_fence_content)
    (fenced_code_block_delimiter)) @diagram
    (#eq? @lang "mermaid"))
]])

local function flowcharts(ctx, tree, first, last, positions)
  if not tree or not config.options.code_blocks or not config.options.mermaid then return end
  if not positions and ctx.state.diagram_views then
    require('markdown.mermaid').prepare(ctx)
  end
  -- A compact LR diagram can expose more fences below the original
  -- viewport. Only count blocks crossing a query boundary once.
  local minimum = 0
  while first < last do
    local stop = last
    for id, node in diagrams:iter_captures(tree:root(), ctx.buf, first, stop) do
      if diagrams.captures[id] == 'diagram' and node:start() >= minimum then
        local block = require('markdown.mermaid').show(ctx, node, positions)
        if positions then return block end
        if block then last = last + block.saved end
      end
    end
    first, minimum = stop, stop
  end
  if not positions then ctx.last = last end
end

local inlines = ts.query.parse('markdown_inline', [[
  (strong_emphasis) @Bold
  (emphasis) @Italic
  (strikethrough) @Strike
  (code_span) @Code
  [(emphasis_delimiter) (code_span_delimiter)] @hide
  [(inline_link) (full_reference_link) (collapsed_reference_link) (image)] @link
  [(uri_autolink) (email_autolink)] @url
]])

local function mark(ctx, row, col, erow, ecol, group, extra)
  if ctx.conceals then
    local at = ctx.row
    if extra and extra.conceal and row <= at and at <= erow then
      local start = row == at and col or 0
      local finish = erow == at and ecol or #ctx.text
      if finish > start then
        ctx.conceals[start] = { finish, row == at and extra.conceal or '' }
      end
    end
    return
  end
  if ctx.conceal_row then
    local at = ctx.conceal_row
    if extra and extra.conceal and row <= at and at <= erow then
      local start = row == at and col or 0
      local finish = erow == at and ecol or #ctx.text
      if finish > start then
        api.nvim_buf_set_extmark(ctx.buf, conceal_ns, at, start, {
          end_row = at,
          end_col = finish,
          conceal = row == at and extra.conceal or '',
          _conceal_continuation = row ~= at,
          hl_group = group and 'MarkdownPreview' .. group,
          priority = extra.priority or 150,
          undo_restore = false,
        })
      end
    end
    return
  end
  -- Use the same conceal rules for measuring inline Markdown inside cells.
  if ctx.measure then
    if ctx.spans then
      table.insert(ctx.spans, { col + 1, ecol, group, extra and extra.conceal })
    end
    if extra and extra.conceal then
      ctx.measure = ctx.measure - vim.fn.strdisplaywidth(ctx.buf:sub(col + 1, ecol))
        + vim.fn.strdisplaywidth(extra.conceal)
    end
    return
  end
  if ctx.view and ctx.view.rows[row] == 'wrapped' then
    return
  end
  local opts = extra or {}
  if ctx.state and ctx.state.concealed and ctx.state.concealed[row] and opts.conceal ~= nil then
    if not opts.virt_text then
      return
    end
    opts.conceal = nil
  end
  opts.ephemeral = true
  opts.priority = opts.priority or 150
  opts.end_row, opts.end_col = erow, ecol
  opts.hl_group = group and 'MarkdownPreview' .. group
  api.nvim_buf_set_extmark(ctx.buf, ns, row, col, opts)
end

local function replace(ctx, row, col, finish, text, group)
  if finish <= col then
    return
  end
  mark(ctx, row, col, row, finish, group, { conceal = text or '' })
end

local function line(ctx, row)
  return api.nvim_buf_get_lines(ctx.buf, row, row + 1, false)[1] or ''
end

local function list(ctx, node, row, col, finish)
  local opts = config.options
  local kind = node:type()
  local task = node:next_named_sibling()
  if task and task:type():find('^task_list_marker_') then
    if opts.checkboxes then
      local checked = task:type() == 'task_list_marker_checked'
      local _, last = task:end_()
      replace(ctx, row, col, last, opts.symbols.checkbox[checked and 2 or 1],
        checked and 'Checked' or 'Unchecked')
    end
  elseif kind ~= 'list_marker_dot' and kind ~= 'list_marker_parenthesis' then
    local depth, parent = 0, node:parent()
    while parent do
      if parent:type() == 'list' then
        depth = depth + 1
      end
      parent = parent:parent()
    end
    local bullets = opts.symbols.bullets
    local pos = line(ctx, row):find('[%-%+%*]', col + 1)
    if pos and pos <= finish then
      replace(ctx, row, pos - 1, pos, bullets[math.min(depth, #bullets)], 'Bullet')
    end
  end
end

local function block(ctx, name, node)
  local opts = config.options
  local r, c, er, ec = node:range()
  if name == 'heading' and opts.headings then
    local level = node:named_child(0):type():match('h(%d)')
    mark(ctx, r, c, er, ec, 'Heading' .. level)
  elseif name == 'setext' and opts.headings then
    local underline = node:named_child(node:named_child_count() - 1)
    local row, col, _, last = underline:range()
    mark(ctx, r, c, row, 0, 'Heading' .. (underline:type() == 'setext_h1_underline' and 1 or 2))
    replace(ctx, row, col, last)
  elseif name == 'list' then
    list(ctx, node, r, c, ec)
  elseif name == 'quote' and ec > c then
    for pos in line(ctx, r):sub(c + 1, ec):gmatch('()>') do
      replace(ctx, r, c + pos - 1, c + pos, opts.symbols.quote, 'Quote')
    end
  elseif name == 'rule' then
    if ctx.conceal_row then
      mark(ctx, r, c, r, #line(ctx, r), nil, { conceal = '' })
      return
    end
    local rule = opts.symbols.rule
    local width = math.max(1, ctx.width - c)
    local count = math.floor(width / math.max(1, vim.fn.strdisplaywidth(rule)))
    mark(ctx, r, c, r, #line(ctx, r), nil, {
      conceal = '',
      virt_text = { { rule:rep(count), 'MarkdownPreviewRule' } },
      virt_text_pos = 'overlay',
    })
  elseif name == 'code' and opts.code_blocks then
    if ctx.diagrams and ctx.diagrams.blocks[r] then return end
    mark(ctx, r, c, er, ec, 'CodeBlock', { hl_eol = true, priority = 80 })
  elseif name == 'fence' and opts.code_blocks then
    if ctx.diagrams and ctx.diagrams.blocks[r] then return end
    replace(ctx, r, c, #line(ctx, r))
  end
end

local function inline(ctx, name, node)
  local r, c, er, ec = node:range()
  if name == 'hide' then
    replace(ctx, r, c, ec)
  elseif name == 'link' or name == 'url' then
    if not config.options.links then
      return
    end
    local symbols = config.options.symbols
    local image = node:type() == 'image'
    local group = image and 'Image' or 'Link'
    local a, b, x, y = r, c + 1, er, ec - 1
    if name == 'link' then
      local label = node:named_child(0)
      if label and (label:type() == 'link_text' or label:type() == 'image_description') then
        a, b, x, y = label:range()
      else
        b = c + (image and 2 or 1)
        x, y = r, b
      end
    end
    if image then
      replace(ctx, r, c, c + 1, symbols.image, group)
      replace(ctx, r, c + 1, b, ' ', group)
    else
      replace(ctx, r, c, b)
    end
    mark(ctx, a, b, x, y, group)
    if not image and name == 'link' then
      replace(ctx, x, y, y + 1, ' ', group)
      y = y + 1
    end
    mark(ctx, x, y, er, ec, group, { conceal = image and '' or symbols.link })
  else
    mark(ctx, r, c, er, ec, name)
  end
end

local function capture(ctx, tree, query, handler, first, last)
  if tree then
    for id, node in query:iter_captures(tree:root(), ctx.buf, first, last) do
      handler(ctx, query.captures[id], node)
    end
  end
end

local function measure_inline(text, collect)
  local ctx = { buf = text, measure = vim.fn.strdisplaywidth(text), spans = collect and {} }
  local tree = ts.get_string_parser(text, 'markdown_inline'):parse()[1]
  capture(ctx, tree, inlines, inline, 0, 1)
  return ctx.measure, ctx.spans
end

local function draw(ctx, first, last)
  capture(ctx, ctx.parser:trees()[1], blocks, block, first, last)
  local child = ctx.parser:children().markdown_inline
  if not child then
    return
  end
  -- The built-in query produces one ordered region per inline span. Its
  -- trees are sparse and accumulate as the reader scrolls through the file.
  local regions = ctx.regions or child:included_regions()
  local trees = ctx.trees or child:trees()
  local lo, hi = 1, #regions + 1
  while lo < hi do
    local mid = math.floor((lo + hi) / 2)
    local region = regions[mid]
    if region[#region][4] < first then
      lo = mid + 1
    else
      hi = mid
    end
  end
  for i = lo, #regions do
    if regions[i][1][1] >= last then
      break
    end
    capture(ctx, trees[i], inlines, inline, first, last)
  end
end

function M.diagram_positions(ctx, row)
  ctx.parser:parse({ row, row + 1 })
  local tree = ctx.parser:trees()[1]
  local diagram = flowcharts(ctx, tree, row, row + 1, true)
  if diagram then
    return require('markdown.mermaid').positions(diagram)
  end
end

-- Collect the same decorations as a redraw, including for a destination
-- outside the viewport. Never install extmarks while measuring a motion.
function M.positions(ctx, row, text)
  local lines = M.diagram_positions(ctx, row)
  if lines then return lines end
  ctx.cell_width = measure_inline
  if config.options.tables then
    local tree = ctx.parser:trees()[1]
    for _, node in tables:iter_captures(tree:root(), ctx.buf, row, row + 1) do
      local lines = require('markdown.table').positions(ctx, node, row, text)
      if lines then
        return lines
      end
    end
  end
  ctx.row, ctx.text, ctx.conceals = row, text, {}
  draw(ctx, row, row + 1)
  return nil, ctx.conceals
end

function M.init_tables(buf)
  -- Neovim 0.12 skips ephemeral inline text unless the buffer has a
  -- persistent inline mark. This empty anchor occupies no screen cells.
  api.nvim_buf_set_extmark(buf, ns, 0, 0, { virt_text = { { '' } }, virt_text_pos = 'inline' })
end

local function sync_conceals(buf, state)
  local tick = api.nvim_buf_get_changedtick(buf)
  if state.conceal_tick ~= tick then
    api.nvim_buf_clear_namespace(buf, conceal_ns, 0, -1)
    state.concealed, state.conceal_tick = {}, tick
    state.parsed_first, state.parsed_last = nil, nil
    state.inline_regions, state.inline_trees = nil, nil
  end
end

local function skip_conceal_row(buf, tree, row, text)
  local opts = config.options
  if not tree or (not opts.tables and not (opts.code_blocks and opts.mermaid)) then
    return false
  end
  local root = tree:root()
  local col = (text:find('[^%s>]') or 1) - 1
  local node = root:named_descendant_for_range(row, col, row, col + 1)
  while node do
    local kind = node:type()
    if opts.tables then
      if kind == 'pipe_table' then
        return true
      elseif kind == 'ERROR' and text:find('|', 1, true) then
        local start = node:start()
        if start > 0 and (not node:parent() or node:parent():type() ~= 'ERROR') then
          local prev = root:named_descendant_for_range(start - 1, 0, start - 1, 1)
          while prev and prev:type() ~= 'pipe_table' do
            prev = prev:parent()
          end
          if prev and prev:end_() == start then
            return true
          end
        end
      end
    end
    if opts.code_blocks and opts.mermaid and kind == 'fenced_code_block' then
      for child in node:iter_children() do
        if child:type() == 'info_string' then
          for info in child:iter_children() do
            if info:type() == 'language' and ts.get_node_text(info, buf) == 'mermaid' then
              return true
            end
          end
          break
        end
      end
    end
    node = node:parent()
  end
  return false
end

local function conceal_row(buf, state, row, width)
  sync_conceals(buf, state)
  if state.concealed[row] ~= nil then
    return
  end
  local text = api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ''
  if text == '' then
    state.concealed[row] = true
    return
  end
  if #text <= width and not text:find('[%c]') then
    return
  end
  local tree = state.parser:trees()[1]
  if not tree or not state.parser:is_valid(false) then
    local start = math.max(0, row - 64)
    local stop = math.min(api.nvim_buf_line_count(buf), row + 64)
    state.parser:parse({ start, stop })
    state.parsed_first, state.parsed_last = start, stop
    state.inline_regions, state.inline_trees = nil, nil
    tree = state.parser:trees()[1]
  end
  if skip_conceal_row(buf, tree, row, text) then
    state.concealed[row] = false
    return
  end
  if not state.parsed_first or row < state.parsed_first or row >= state.parsed_last then
    local start = math.max(0, row - 64)
    local stop = math.min(api.nvim_buf_line_count(buf), row + 64)
    state.parser:parse({ start, stop })
    state.parsed_first, state.parsed_last = start, stop
    state.inline_regions, state.inline_trees = nil, nil
  end
  local child = state.parser:children().markdown_inline
  if child and not state.inline_regions then
    state.inline_regions, state.inline_trees = child:included_regions(), child:trees()
  end
  api.nvim_buf_clear_namespace(buf, conceal_ns, row, row + 1)
  draw({
    buf = buf, parser = state.parser, state = state, conceal_row = row, text = text,
    regions = state.inline_regions, trees = state.inline_trees,
  }, row, row + 1)
  state.concealed[row] = true
end

function M.clear(buf, state)
  if state.diagram_views then
    require('markdown.mermaid').clear(buf, state)
  end
  if package.loaded['markdown.table'] then
    require('markdown.table').clear(buf, state)
  end
  state.concealed, state.conceal_tick = nil, nil
  state.parsed_first, state.parsed_last = nil, nil
  state.inline_regions, state.inline_trees = nil, nil
  state.win_widths = nil
  api.nvim_buf_clear_namespace(buf, conceal_ns, 0, -1)
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
end

function M.start(active)
  local ctx
  local function text_width(win, state)
    local raw = api.nvim_win_get_width(win)
    local wo = vim.wo[win]
    local cached = state.win_widths and state.win_widths[win]
    if cached and cached[1] == raw and cached[3] == wo.number
        and cached[4] == wo.relativenumber and cached[5] == wo.signcolumn
        and cached[6] == wo.foldcolumn then
      return cached[2]
    end
    if not wo.number and not wo.relativenumber and wo.foldcolumn == '0' then
      if wo.signcolumn == 'no' then
        return raw
      elseif wo.signcolumn == 'auto' then
        return math.max(0, raw - 2)
      end
    end
    return 0
  end
  api.nvim_set_decoration_provider(ns, {
    _on_conceal = function(_, win, buf, row)
      local state = active[buf]
      if state then
        conceal_row(buf, state, row, text_width(win, state))
      end
    end,
    on_win = function(_, win, buf, top, bottom)
      local state = active[buf]
      if not state then
        return false
      end
      sync_conceals(buf, state)
      -- The previous bottom is an estimate based on source line heights.
      -- Compact tables and diagrams may expose more rows on this redraw.
      local compact = config.options.tables or (config.options.code_blocks and config.options.mermaid)
      local last = compact and math.max(bottom + 1, top + api.nvim_win_get_height(win)) or bottom + 1
      local hl = ts.highlighter.active[buf]
      if hl and hl.tree == state.parser and hl.parsing then
        return false
      end
      if not hl or hl.tree ~= state.parser or last > bottom + 1 then
        local stop = math.max(last, bottom + 1)
        state.parser:parse({ top, stop })
        state.parsed_first, state.parsed_last = top, stop
        state.inline_regions, state.inline_trees = nil, nil
      end
      local raw = api.nvim_win_get_width(win)
      local width = raw - vim.fn.getwininfo(win)[1].textoff
      local wo = vim.wo[win]
      state.win_widths = state.win_widths or {}
      state.win_widths[win] = { raw, width, wo.number, wo.relativenumber, wo.signcolumn, wo.foldcolumn }
      ctx = {
        buf = buf,
        win = win,
        first = top, last = last,
        parser = state.parser,
        state = state,
        cell_width = measure_inline,
        width = width,
      }
      local tree = state.parser:trees()[1]
      flowcharts(ctx, tree, top, last)
      if ctx.last > last then state.parser:parse({ last, ctx.last }) end
      if config.options.tables then
        if state.table_views then
          require('markdown.table').prepare(ctx)
        end
        if tree then
          for _, node in tables:iter_captures(tree:root(), buf, top, ctx.last) do
            require('markdown.table').draw(ctx, node)
          end
        end
        if ctx.view then
          require('markdown.table').finish(ctx)
        end
      end
    end,
    on_range = function(_, _, _, first, _, last, col)
      draw(ctx, first, last + (col > 0 and 1 or 0))
    end,
    on_end = function()
      ctx = nil
    end,
  })
end

function M.stop()
  api.nvim_set_decoration_provider(ns, {})
end

return M
