-- Isolated integration harness. Clone the four plugins and lazy.nvim at the
-- revisions in nvim/lazy-lock.json into DOTENV_TEST_PLUGIN_ROOT first.
local root = assert(vim.env.DOTENV_TEST_PLUGIN_ROOT, 'Set DOTENV_TEST_PLUGIN_ROOT')
vim.opt.runtimepath:prepend(vim.fn.getcwd() .. '/nvim')
vim.opt.runtimepath:prepend(root .. '/lazy.nvim')
vim.g.mapleader = ' '
require('lazy').setup({
  spec = { { import = 'editor.markdown' } },
  dev = { path = root, patterns = { '.' }, fallback = false },
  root = vim.fn.stdpath('data') .. '/lazy',
  lockfile = vim.fn.stdpath('data') .. '/test-lock.json',
  install = { missing = false },
  checker = { enabled = false },
  change_detection = { enabled = false },
  performance = { rtp = { paths = { vim.fn.getcwd() .. '/nvim' } } },
})
