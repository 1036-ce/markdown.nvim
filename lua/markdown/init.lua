local api = vim.api
local config = require('markdown.config')
local M = {}

local function enable(buf)
  if not config.supports(buf) then
    vim.notify('markdown.nvim: unsupported filetype', vim.log.levels.WARN)
    return false
  end
  if vim.fn.has('nvim-0.12') == 0 then
    vim.notify('markdown.nvim requires Neovim 0.12+', vim.log.levels.ERROR)
    return false
  end
  for _, lang in ipairs({ 'markdown', 'markdown_inline' }) do
    local ok, loaded = pcall(vim.treesitter.language.add, lang)
    if not ok or not loaded then
      vim.notify('markdown.nvim: missing Tree-sitter parser for ' .. lang, vim.log.levels.ERROR)
      return false
    end
  end
  return require('markdown.state').enable(buf)
end

function M.enable()
  return enable(api.nvim_get_current_buf())
end

function M.disable()
  local state = package.loaded['markdown.state']
  if state then
    state.disable(api.nvim_get_current_buf())
  end
end

function M.toggle()
  local state = package.loaded['markdown.state']
  if state and state.active[api.nvim_get_current_buf()] then
    M.disable()
  else
    return M.enable()
  end
end

function M.setup(opts)
  config.setup(opts)
  local group = api.nvim_create_augroup('MarkdownAutoEnable', { clear = true })
  local state = package.loaded['markdown.state']
  if state then
    for buf in pairs(state.active) do
      state.disable(buf)
    end
  end
  if config.options.enabled then
    api.nvim_create_autocmd('FileType', {
      group = group,
      pattern = config.options.filetypes,
      callback = function(ev)
        if config.supports(ev.buf) then
          enable(ev.buf)
        end
      end,
    })
    for _, buf in ipairs(api.nvim_list_bufs()) do
      if api.nvim_buf_is_loaded(buf) and config.supports(buf) then
        enable(buf)
      end
    end
  end
end

return M
