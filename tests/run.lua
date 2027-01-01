local ok, err = xpcall(function()
  if vim.env.BENCHMARK then
    dofile('tests/benchmark.lua')
  else
    dofile('tests/state_spec.lua')
    dofile('tests/render_spec.lua')
    dofile('tests/table_spec.lua')
    dofile('tests/motion_spec.lua')
    dofile('tests/link_spec.lua')
    dofile('tests/mermaid_spec.lua')
    print('All Markdown preview tests passed')
  end
end, debug.traceback)
if not ok then
  io.stderr:write(err .. '\n')
  vim.cmd('cquit')
end
vim.cmd('qa!')
