-- With plugins installed: nvim --headless -i NONE -u nvim/init.lua -l tests/startup.lua
local messages = vim.api.nvim_exec2('messages', { output = true }).output
assert(not messages:find('vim.tbl_flatten', 1, true), messages)
assert(vim.fn.exists(':ColorizerToggle') == 2)

assert(vim.g.colors_name == 'calm' and vim.o.background == 'light')
assert(vim.api.nvim_get_hl(0, { name = 'Normal' }).bg == 0xfcfcfb)
assert(vim.api.nvim_get_hl(0, { name = 'String' }).fg == 0x196c58)
assert(vim.o.laststatus == 3 and vim.o.cmdheight == 0)
assert(vim.api.nvim_eval_statusline(vim.o.statusline, {}).str:find('NORMAL'))
assert(vim.wo.cursorline)
