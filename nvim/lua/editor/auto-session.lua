return {
  "rmagatti/auto-session",
  lazy = false,
  dependencies = { "nvim-tree/nvim-tree.lua" },

  init = function()
    vim.o.sessionoptions = "blank,buffers,curdir,folds,help,tabpages,winsize,winpos,terminal,localoptions"
  end,

  opts = {
    auto_save = true,
    auto_restore = true,
    suppressed_dirs = { "~/", "~/Projects", "~/Downloads", "/" },
    pre_restore_cmds = { function() require('nvim-tree.api').tree.close() end },
    post_restore_cmds = {
      function()
        local tree = require('nvim-tree.api').tree
        if not tree.is_visible() then tree.toggle({ focus = false }) end
      end
    },
  },
}
