if vim.g.loaded_markdown_nvim then
  return
end
vim.g.loaded_markdown_nvim = true

local actions = { 'toggle', 'enable', 'disable' }
vim.api.nvim_create_user_command('Markdown', function(args)
  if not vim.tbl_contains(actions, args.args) then
    error('Expected :Markdown toggle, enable or disable')
  end
  require('markdown')[args.args]()
end, {
  nargs = 1,
  desc = 'Control Markdown preview in the current buffer',
  complete = function(prefix)
    return vim.tbl_filter(function(action)
      return vim.startswith(action, prefix)
    end, actions)
  end,
})
