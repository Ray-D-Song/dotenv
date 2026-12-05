-- The frozen parser manager supports stable Nvim 0.11, not the 0.12 rewrite.
local compatible = vim.fn.has('nvim-0.11') == 1 and vim.fn.has('nvim-0.12') == 0

return {
  {
    'nvim-treesitter/nvim-treesitter',
    branch = 'master',
    enabled = compatible,
    lazy = false,
    build = ':TSUpdate',
    opts = {
      ensure_installed = { 'markdown', 'markdown_inline', 'latex', 'html' },
      auto_install = false,
      highlight = {
        enable = true,
        disable = function(_, buf)
          return not vim.tbl_contains({ 'markdown', 'tex', 'plaintex' }, vim.bo[buf].filetype)
        end,
      },
    },
    config = function(_, opts)
      require('nvim-treesitter.configs').setup(opts)
    end,
  },
  {
    'MeanderingProgrammer/render-markdown.nvim',
    enabled = compatible,
    ft = 'markdown',
    keys = {
      { 'tp', function() require('editor.markdown_support').toggle() end, ft = 'markdown', desc = 'Toggle Markdown preview' },
    },
    dependencies = { 'nvim-treesitter/nvim-treesitter', 'nvim-tree/nvim-web-devicons' },
    opts = {
      render_modes = true, -- keep conceal active for Snacks images in insert mode
      anti_conceal = { enabled = false },
      latex = { enabled = false },
      custom_handlers = {
        markdown = {
          extends = false,
          parse = function(ctx)
            local marks = require('render-markdown.handler.markdown').parse(ctx)
            return require('editor.markdown_support').markdown_marks(ctx.buf, marks)
          end,
        },
      },
      win_options = {
        conceallevel = { default = 0, rendered = 2 },
        concealcursor = { default = '', rendered = 'nvic' },
      },
    },
    config = function(_, opts)
      require('render-markdown').setup(opts)
      require('editor.markdown_support').commands()
    end,
  },
  {
    'folke/snacks.nvim',
    enabled = compatible,
    lazy = false,
    priority = 900, -- initialize after the existing theme
    opts = {
      image = {
        enabled = true,
        formats = { 'png', 'jpg', 'jpeg', 'gif', 'webp' },
        doc = { enabled = true, inline = true, float = false },
        convert = { notify = false }, -- concise errors and source recovery in markdown_support
        math = {
          latex = {
            font_size = 'normalsize',
            -- The default standalone text width clips long display equations
            -- before the terminal can scale them to the window width.
            tpl = table.concat(vim.fn.readfile(assert(vim.api.nvim_get_runtime_file('latex/math.tex', false)[1])), '\n'),
          },
        },
      },
    },
    config = function(_, opts)
      local snacks = require('snacks')
      snacks.setup(opts)
      require('editor.markdown_support').setup(snacks)
    end,
  },
}
