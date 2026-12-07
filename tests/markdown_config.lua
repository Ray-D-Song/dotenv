-- Exercise both parser-manager APIs without requiring downloaded plugins.
local has = vim.fn.has
local installed, highlighted, legacy
package.preload['nvim-treesitter'] = function()
  return {
    setup = function() end,
    install = function(langs) installed = langs end,
  }
end
package.preload['nvim-treesitter.configs'] = function()
  return { setup = function(opts) legacy = opts end }
end
vim.treesitter.start = function(buf) highlighted = buf end

for _, minor in ipairs({ 10, 11, 12, 13 }) do
  vim.fn.has = function(feature)
    local required = tonumber(feature:match('^nvim%-0%.(%d+)$'))
    return required and (minor >= required and 1 or 0) or has(feature)
  end
  local spec = dofile('nvim/lua/editor/markdown.lua')
  assert(spec[1].name == spec[2].dependencies[1].name, 'Dependency must reuse the selected parser manager')
  for _, plugin in ipairs(spec) do
    assert(plugin.enabled == (minor == 11 or minor == 12), 'Unexpected version gate')
  end
  if minor == 11 then
    assert(spec[1].name == 'nvim-treesitter-legacy', 'Legacy API needs its own lock entry')
    spec[1].config(nil, spec[1].opts)
    assert(legacy and legacy.highlight.enable and not installed, '0.11 must use legacy API')
  elseif minor == 12 then
    assert(spec[1].name == 'nvim-treesitter', 'Modern API needs its own lock entry')
    legacy = nil
    spec[1].config(nil, spec[1].opts)
    assert(installed and #installed == 4 and not legacy, '0.12 must use new install API')
    vim.api.nvim_exec_autocmds('FileType', { pattern = 'markdown' })
    assert(highlighted == vim.api.nvim_get_current_buf(), 'Markdown highlighting was not started')
    highlighted = nil
    vim.api.nvim_exec_autocmds('FileType', { pattern = 'lua' })
    assert(not highlighted, 'Unrelated filetypes must be unaffected')
    vim.treesitter.start = function() error('parser installation pending') end
    vim.api.nvim_exec_autocmds('FileType', { pattern = 'tex' })
  end
end
print('PASS: Neovim version gates, both parser APIs, scoped highlighting and pending parsers')
vim.cmd('qa!')
