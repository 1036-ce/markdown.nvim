vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.o.loadplugins = false
vim.cmd('filetype plugin on')
vim.cmd('runtime plugin/markdown.lua')
vim.o.swapfile = false
vim.o.lines = 50
vim.o.columns = 100
vim.o.laststatus = 0
vim.o.ruler = false
vim.o.showmode = false
vim.o.hidden = true

function _G.eq(expected, actual, msg)
  if not vim.deep_equal(expected, actual) then
    error(('%s: expected %s, got %s'):format(msg or 'mismatch',
      vim.inspect(expected), vim.inspect(actual)), 2)
  end
end

function _G.redraw()
  vim.cmd('redraw!')
  local hl = vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()]
  if hl and hl.parsing then
    assert(vim.wait(5000, function() return not hl.parsing end, 1), 'Parser timeout')
    vim.cmd('redraw!')
  end
end

function _G.screen(row)
  local cells = {}
  for col = 1, vim.o.columns do
    cells[col] = vim.fn.screenstring(row, col)
  end
  return (table.concat(cells):gsub('%s+$', ''))
end
