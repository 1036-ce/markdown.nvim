local api = vim.api
local config = require('markdown.config')
local render = require('markdown.render')
local highlight = require('markdown.highlight')
local motion = require('markdown.motion')
local M = { active = {} }
local group

-- Neovim 0.12's Markdown highlighter conceals entire fence rows. Suspend only
-- the two Markdown queries on this buffer. Keep the highlighter, its parser,
-- and injected code languages alive. Never edit the shared query objects.
local function suspend_markup(buf)
  local hl = vim.treesitter.highlighter.active[buf]
  if not hl or hl.tree:lang() ~= 'markdown' then
    return
  end
  local block = hl:get_query('markdown')
  local inline = hl:get_query('markdown_inline')
  local b, i = block._query, inline._query
  local lines, has_lines, has_conceal = hl._conceal_line, hl._has_conceal_line, hl._has_conceal
  block._query, inline._query = nil, nil
  hl._conceal_line, hl._has_conceal_line, hl._has_conceal = false, false, false
  hl._conceal_checked = {}
  local namespaces = api.nvim_get_namespaces()
  for _, name in ipairs({ 'nvim.treesitter.highlighter', 'nvim.treesitter.highlighter.conceal' }) do
    local ns = namespaces[name]
    if ns then
      api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    end
  end
  return function()
    block._query, inline._query = b, i
    hl._conceal_line, hl._has_conceal_line, hl._has_conceal = lines, has_lines, has_conceal
    hl._conceal_checked = {}
  end
end

local function restore(state, win)
  local saved = state.windows[win]
  if saved then
    state.windows[win] = nil
    if api.nvim_win_is_valid(win) then
      local wo = vim.wo[win][0]
      motion.restore(win, state)
      wo.conceallevel, wo.concealcursor = saved.level, saved.cursor
    end
  end
end

local function attach(win, state, parent)
  if state.windows[win] then
    return
  end
  local wo = vim.wo[win][0]
  local original = { level = wo.conceallevel, cursor = wo.concealcursor }
  -- A new split inherits preview options from its parent.
  if original.level == 2 and original.cursor == 'nvic' then
    original = state.windows[parent] or original
  end
  local cursor = state.cursors[parent]
  if cursor and cursor.virtualedit and wo.virtualedit == 'all' then
    -- A split inherits the parent's temporary virtual columns, too.
    local inherited = api.nvim_win_get_cursor(win)[1] == cursor.row + 1
    if inherited and cursor.lines.diagram then
      -- Keep the fence as the anchor until the new split lays out its graph.
      state.cursors[win] = cursor
    else
      wo.virtualedit = cursor.virtualedit
      if inherited then
        api.nvim_win_set_cursor(win, { cursor.row + 1, cursor.byte })
      end
    end
  end
  state.windows[win] = original
  wo.conceallevel, wo.concealcursor = 2, 'nvic'
end

-- FileType handlers can start or replace the highlighter after enable().
local function sync_highlighter(buf, state)
  local hl = vim.treesitter.highlighter.active[buf]
  if hl ~= state.highlighter then
    if state.resume then
      state.resume()
    end
    state.highlighter = hl
    state.resume = suspend_markup(buf)
  end
end

local function sync_windows()
  for _, win in ipairs(api.nvim_list_wins()) do
    local buf = api.nvim_win_get_buf(win)
    local state = M.active[buf]
    if state then
      sync_highlighter(buf, state)
      attach(win, state)
    end
  end
end

local function start()
  highlight.setup()
  render.start(M.active)
  group = api.nvim_create_augroup('MarkdownPreview', { clear = true })
  local function on(events, callback)
    api.nvim_create_autocmd(events, { group = group, callback = callback })
  end
  on('ColorScheme', highlight.setup)
  local previous
  on('WinLeave', function()
    previous = api.nvim_get_current_win()
  end)
  on('WinNew', function(ev)
    local state = M.active[ev.buf]
    if state then
      attach(api.nvim_get_current_win(), state, previous)
    end
  end)
  on({ 'BufEnter', 'BufWinEnter', 'WinEnter' }, sync_windows)
  on('BufLeave', function(ev)
    local state = M.active[ev.buf]
    if state then
      restore(state, api.nvim_get_current_win())
    end
  end)
  on('WinClosed', function(ev)
    for _, state in pairs(M.active) do
      state.windows[tonumber(ev.match)] = nil
      state.cursors[tonumber(ev.match)] = nil
    end
  end)
  on({ 'BufUnload', 'FileType' }, function(ev)
    local state = M.active[ev.buf]
    if not state then
      return
    end
    if ev.event == 'BufUnload' or not config.supports(ev.buf) then
      M.disable(ev.buf)
    else
      sync_highlighter(ev.buf, state)
    end
  end)
end

function M.enable(buf)
  if M.active[buf] then
    return true
  end
  local parser = assert(vim.treesitter.get_parser(buf, 'markdown'))
  if not next(M.active) then
    start()
  end
  M.active[buf] = {
    parser = parser,
    windows = {},
    tables = {},
    concealed = {},
    modifiable = vim.bo[buf].modifiable,
  }
  if api.nvim__buf_set_conceal_provider then
    api.nvim__buf_set_conceal_provider(buf, true)
    M.active[buf].conceal_provider = true
  end
  if config.options.tables then
    render.init_tables(buf)
  end
  motion.attach(buf, M.active[buf])
  vim.bo[buf].modifiable = false
  sync_windows()
  if config.options.code_blocks and config.options.mermaid then
    for win in pairs(M.active[buf].windows) do
      if api.nvim_win_get_cursor(win)[1] > 1 then
        api.nvim_win_call(win, function() motion.enter_diagram(buf, M.active[buf]) end)
      end
    end
  end
  api.nvim__redraw({ buf = buf, valid = false })
  return true
end

function M.disable(buf)
  local state = M.active[buf]
  if not state then
    return
  end
  M.active[buf] = nil
  motion.detach(buf, state)
  render.clear(buf, state)
  if state.conceal_provider then
    api.nvim__buf_set_conceal_provider(buf, false)
  end
  for win in pairs(state.windows) do
    if api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf then
      restore(state, win)
    end
  end
  if state.resume then
    state.resume()
  end
  vim.bo[buf].modifiable = state.modifiable
  if not next(M.active) then
    api.nvim_del_augroup_by_id(group)
    render.stop()
  end
  api.nvim__redraw({ buf = buf, valid = false })
end

return M
