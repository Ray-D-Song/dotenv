local modern = vim.fn.has('nvim-0.12') == 1
local compatible = vim.fn.has('nvim-0.11') == 1 and vim.fn.has('nvim-0.13') == 0
local parsers = { 'markdown', 'markdown_inline', 'latex', 'html' }
local parser_name = modern and 'nvim-treesitter' or 'nvim-treesitter-legacy'

return {
  {
    'nvim-treesitter/nvim-treesitter',
    name = parser_name,
    branch = modern and 'main' or 'master',
    -- Separate plugin names keep Lazy restore from mixing the two APIs.
    commit = modern and '5cd21b87616e532f40c0dea11ec35b42e3301d17' or 'cf12346a3414fa1b06af75c79faebe7f76df080a',
    enabled = compatible,
    lazy = false,
    build = ':TSUpdate',
    opts = {
      ensure_installed = parsers,
      auto_install = false,
      highlight = {
        enable = true,
        disable = function(_, buf)
          return not vim.tbl_contains({ 'markdown', 'tex', 'plaintex' }, vim.bo[buf].filetype)
        end,
      },
    },
    config = function(_, opts)
      if not modern then
        require('nvim-treesitter.configs').setup(opts)
        return
      end
      local ts = require('nvim-treesitter')
      ts.setup({})
      ts.install(parsers)
      vim.api.nvim_create_autocmd('FileType', {
        group = vim.api.nvim_create_augroup('dotenv.treesitter', { clear = true }),
        pattern = { 'markdown', 'tex', 'plaintex' },
        callback = function(event)
          -- First launch can precede asynchronous parser installation.
          pcall(vim.treesitter.start, event.buf)
        end,
      })
    end,
  },
  {
    'MeanderingProgrammer/render-markdown.nvim',
    enabled = compatible,
    ft = 'markdown',
    keys = {
      { 'tp', function() require('editor.markdown_support').toggle() end, ft = 'markdown', desc = 'Toggle Markdown preview' },
    },
    dependencies = { { 'nvim-treesitter/nvim-treesitter', name = parser_name }, 'nvim-tree/nvim-web-devicons' },
    opts = {
      render_modes = true, -- keep conceal active for Snacks images in insert mode
      anti_conceal = { enabled = false },
      latex = { enabled = false },
      pipe_table = { grid = true },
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
        convert = {
          notify = false, -- concise errors and source recovery in markdown_support
          magick = {
            -- Keep the shared TeX strut so glyphs retain the same inline scale.
            ['math-inline'] = { '-density', 192, '{src}[{page}]' },
          },
        },
        math = {
          latex = {
            font_size = 'fontsize{9}{11}', -- exact 9pt display math; inline math keeps 12pt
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
