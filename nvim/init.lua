vim.opt.number = true
vim.opt.cursorline = true
vim.opt.numberwidth = 5
vim.opt.fillchars:append({ eob = " " })
vim.g.c_functions = 1

vim.o.laststatus = 3
vim.o.cmdheight = 0
vim.o.showmode = false
vim.g.status_modes = {
  n = "NORMAL", i = "INSERT", R = "REPLACE", c = "COMMAND", t = "TERMINAL",
  v = "VISUAL", V = "V-LINE", ["\22"] = "V-BLOCK", s = "SELECT", S = "SELECT", ["\19"] = "SELECT",
}
vim.o.statusline = [[%#StatusMode# %{get(g:status_modes,mode(),toupper(mode()))} %*  %<%f%m%r%=%{toupper(&filetype)}    %l:%v ]]

vim.o.updatetime = 300
vim.opt.lazyredraw = true
vim.opt.termguicolors = true

require('lazy_index')
require('keymap')

