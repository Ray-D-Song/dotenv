local lazy_path = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazy_path) then
  local lazyrepo = "https://github.com/folke/lazy.nvim.git"
  local out = vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=stable", lazyrepo, lazy_path })
  if vim.v.shell_error ~= 0 then
    vim.api.nvim_echo({
      { "Failed to clone lazy.nvim:\n", "ErrorMsg" },
      { out,                            "WarningMsg" },
      { "\nPress any key to exit..." },
    }, true, {})
    vim.fn.getchar()
    os.exit(1)
  end
end
vim.opt.rtp:prepend(lazy_path)

vim.g.mapleader = " "
vim.g.maplocalleader = "\\"

vim.opt.autoread = false

require("lazy").setup({
  spec = {
    {
      import = 'style',
    },
    {
      import = 'lsp.config',
    },
    {
      import = 'editor.telescope'
    },
    {
      import = 'editor.gitsigns'
    },
    {
      import = 'editor.markdown'
    },
    {
      import = 'editor.auto-session'
    },
    {
      "manuuurino/autoread.nvim",
      cmd = "Autoread",
      opts = {},
    },
    {
      "mg979/vim-visual-multi",
      branch = "master",
      init = function()
      end
    },
    {
      "ray-d-song/inlay-hint-trim.nvim",
      config = function()
        require("inlay-hint-trim").setup({
          max_length = 24,
          ellipsis = "…",
          clients = {
            ["typescript-tools"] = true,
            ["tsserver"] = true,
            ["ts_ls"] = true,
          },
        })
      end,
    },
    {
      "catgoose/nvim-colorizer.lua",
      name = "colorizer",
      opts = {},
    },
    {
      "nvim-tree/nvim-tree.lua",
      version = "*",
      lazy = false,
      dependencies = {
        "nvim-tree/nvim-web-devicons",
      },
      config = function()
        require("nvim-tree").setup {
          sync_root_with_cwd = true,
          respect_buf_cwd = true,
          update_focused_file = {
            enable = true,
            update_root = false,
          },
          renderer = {
            root_folder_label = ":t",
            icons = {
              web_devicons = { file = { color = false } },
              git_placement = "right_align",
              glyphs = { git = { untracked = "•" } },
            },
          },
          view = {
            width = 28,
            side = "left",
            preserve_window_proportions = true,
          },
          actions = {
            open_file = {
              quit_on_open = false,
            },
          },
          on_attach = function(bufnr)
            local api = require("nvim-tree.api")

            -- Use default mappings
            api.config.mappings.default_on_attach(bufnr)

            -- Disable quit/close keymaps (only if they exist)
            pcall(vim.keymap.del, 'n', 'q', { buffer = bufnr })

            -- Override q to do nothing instead of closing
            vim.keymap.set('n', 'q', '<nop>', { buffer = bufnr, noremap = true, silent = true })
          end,
        }

        -- Opening the tree can yield to BufEnter before the window is visible.
        local opening = true
        vim.api.nvim_create_autocmd("VimEnter", {
          callback = function()
            vim.defer_fn(function()
              local api = require("nvim-tree.api")
              if not api.tree.is_visible() then
                api.tree.toggle({ focus = false })
              end
              opening = false
            end, 100)
          end,
        })

        -- Prevent closing nvim-tree (with debounce to avoid rapid triggers)
        vim.api.nvim_create_autocmd("BufEnter", {
          callback = function()
            if opening then return end

            opening = true
            vim.defer_fn(function()
              local api = require("nvim-tree.api")
              if not api.tree.is_visible() then
                local has_tree = vim.iter(vim.api.nvim_list_bufs()):any(function(buf)
                  return vim.bo[buf].filetype == "NvimTree"
                end)
                if not has_tree then
                  api.tree.toggle({ focus = false })
                end
              end
              opening = false
            end, 50)
          end,
        })

        -- Override quit commands to prevent closing when only nvim-tree is left
        vim.api.nvim_create_autocmd("QuitPre", {
          callback = function()
            local tree_wins = {}
            local wins = vim.api.nvim_list_wins()

            -- Find all nvim-tree windows
            for _, win in ipairs(wins) do
              local buf = vim.api.nvim_win_get_buf(win)
              local ft = vim.api.nvim_buf_get_option(buf, "filetype")
              if ft == "NvimTree" then
                table.insert(tree_wins, win)
              end
            end

            -- If trying to close the last non-nvim-tree window, prevent quit
            if #wins - #tree_wins <= 1 then
              -- Preserve normal unsaved-buffer checks and explicit forced quits.
              for _, buf in ipairs(vim.api.nvim_list_bufs()) do
                if vim.bo[buf].modified then return end
              end
              vim.cmd("qa")
            end
          end,
        })
      end,
    },
    {
      "ray-d-song/calm.nvim",
      lazy = false,
      priority = 1000,
      config = function()
        vim.o.background = "light"
        require("calm").setup({ preset = "paper", highlights = require("calm.presets.paper").highlights })
        vim.cmd.colorscheme("calm")
        -- Flush the theme before the remaining plugins block the first redraw.
        vim.cmd.redraw()
      end,
    },
    {
      'smoka7/hop.nvim',
      version = "*",
      opts = {
        keys = 'etovxqpdygfblzhckisuran'
      }
    },
  },
  checker = { enabled = false },
})
