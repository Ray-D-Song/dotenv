"""Exercise real startup/exit session hooks with isolated data and installed plugins."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def main():
    repo = Path(__file__).resolve().parents[1]
    plugins = Path(os.environ['DOTENV_TEST_PLUGIN_ROOT']).resolve()
    with tempfile.TemporaryDirectory(prefix='dotenv-sessions-') as temp:
        root = Path(temp)
        env = {k: v for k, v in os.environ.items() if k != 'NVIM'}
        for kind in ('CONFIG', 'DATA', 'STATE', 'CACHE'):
            env[f'XDG_{kind}_HOME'] = str(root / kind.lower())
        env['AUTOSESSION_UNIT_TESTING'] = '1'
        env['DOTENV_TEST_PLUGIN_ROOT'] = str(plugins)
        env['DOTENV_TEST_REPO'] = str(repo)
        config = root / 'config' / 'nvim'
        shutil.copytree(repo / 'nvim', config)
        init = root / 'init.lua'
        init.write_text('''
vim.opt.rtp:prepend(vim.env.DOTENV_TEST_REPO .. '/nvim')
vim.opt.rtp:prepend(vim.env.DOTENV_TEST_PLUGIN_ROOT .. '/lazy.nvim')
local lazy = require('lazy')
local setup = lazy.setup
-- Exercise the actual registration and file-tree config, without starting LSP installers.
lazy.setup = function(opts)
  opts.spec = vim.tbl_filter(function(spec)
    return spec.import == 'editor.auto-session' or spec[1] == 'nvim-tree/nvim-tree.lua'
  end, opts.spec)
  opts.root = vim.env.DOTENV_TEST_PLUGIN_ROOT
  opts.install = { missing = false }
  opts.change_detection = { enabled = false }
  setup(opts)
end
require('lazy_index')
vim.api.nvim_create_autocmd('VimEnter', { once = true, callback = function()
  vim.defer_fn(function()
    local ok, err = xpcall(function() dofile(vim.env.DOTENV_SESSION_ACTION) end, debug.traceback)
    if not ok then
      io.stderr:write(err .. '\\n')
      vim.cmd('cquit 1')
    end
  end, 300)
end })
''')

        def run(project, script, *args):
            action = root / 'action.lua'
            action.write_text(script)
            env['DOTENV_SESSION_ACTION'] = str(action)
            result = subprocess.run(
                ['nvim', '--headless', '-u', str(init), '-i', 'NONE', '-n', *args],
                cwd=project, env=env, capture_output=True, text=True, timeout=20,
            )
            assert result.returncode == 0, result.stdout + result.stderr
            assert 'Error' not in result.stderr, result.stderr

        snapshot = '''
local function snapshot()
  local tabs, buffers = {}, {}
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    local wins = {}
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
      local buf = vim.api.nvim_win_get_buf(win)
      if vim.bo[buf].buftype == '' and vim.fn.filereadable(vim.api.nvim_buf_get_name(buf)) == 1 then
        wins[#wins + 1] = { name = vim.api.nvim_buf_get_name(buf), cursor = vim.api.nvim_win_get_cursor(win) }
      end
    end
    tabs[#tabs + 1] = wins
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    if vim.bo[buf].buflisted and vim.bo[buf].buftype == '' and vim.fn.filereadable(name) == 1 then
      buffers[#buffers + 1] = name
    end
  end
  table.sort(buffers)
  return { tabs = tabs, buffers = buffers, active = vim.api.nvim_buf_get_name(0), tab = vim.fn.tabpagenr() }
end
'''
        project = root / 'project one'
        other = root / 'project two'
        for directory in (project, other):
            directory.mkdir()
            for name in ('first.txt', '第二个.txt', 'background.txt'):
                (directory / name).write_text(''.join(f'line {i}\n' for i in range(1, 61)))
        saved = root / 'snapshot.json'
        env['DOTENV_SESSION_SNAPSHOT'] = str(saved)
        run(project, snapshot + '''
vim.cmd.edit('first.txt')
vim.cmd.vsplit('第二个.txt')
vim.api.nvim_win_set_cursor(0, { 17, 2 })
vim.cmd.badd('background.txt')
vim.cmd.tabnew('first.txt')
vim.api.nvim_win_set_cursor(0, { 8, 1 })
vim.cmd.tabprevious()
vim.fn.writefile({ vim.json.encode(snapshot()) }, vim.env.DOTENV_SESSION_SNAPSHOT)
vim.cmd('qa')
''', '.')
        sessions = root / 'data' / 'nvim' / 'sessions'
        assert list(sessions.glob('*.vim')), 'Normal exit did not save a session'
        restore = snapshot + '''
assert(vim.v.this_session ~= '', 'Session was not automatically restored')
local expected = vim.json.decode(vim.fn.readfile(vim.env.DOTENV_SESSION_SNAPSHOT)[1])
local actual = snapshot()
assert(vim.deep_equal(actual, expected), 'Workspace changed: ' .. vim.inspect({ expected = expected, actual = actual }))
assert(require('nvim-tree.api').tree.is_visible(), 'File tree was not reopened')
assert(vim.bo.filetype ~= 'NvimTree', 'File tree stole the restored focus')
vim.cmd('qa')
'''
        run(project, restore, '.')
        run(project, restore)
        before = {p.name: p.read_bytes() for p in sessions.glob('*.vim')}
        run(project, '''
assert(vim.v.this_session == '', 'Explicit file startup must not restore the workspace')
assert(vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ':t') == 'first.txt')
local tree = assert(require('nvim-tree.api').tree.winid(), 'File tree was not opened')
assert(vim.api.nvim_win_get_width(tree) == 28, 'Unexpected file tree width')
vim.cmd('qa')
''', 'first.txt')
        assert before == {p.name: p.read_bytes() for p in sessions.glob('*.vim')}, 'Explicit file startup overwrote the saved workspace'
        run(other, '''
assert(vim.v.this_session == '', 'A different directory restored another workspace')
vim.cmd.edit('first.txt')
local buf = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(0, 0, 1, false, { 'unsaved change' })
local ok, err = pcall(vim.cmd.quit)
-- With 'hidden', :q can hide the file; quitting the remaining tree must still refuse.
if ok then ok, err = pcall(vim.cmd.quit) end
assert(not ok and (err:find('E37') or err:find('E162')), 'Normal exit must protect unsaved changes')
assert(vim.bo[buf].modified and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == 'unsaved change')
vim.fn.writefile({ 'protected' }, vim.env.DOTENV_SESSION_SNAPSHOT .. '.protected')
vim.cmd('qa!')
''')
        assert Path(str(saved) + '.protected').exists(), 'File-tree quit handler discarded unsaved edits'
        assert (other / 'first.txt').read_text().startswith('line 1\n'), 'Session handling wrote file contents'
        print('PASS: automatic restart restores files, splits, tabs, cursors and focus; directory/file launches and unsaved edits stay isolated')


if __name__ == '__main__':
    main()
