"""Run with DOTENV_TEST_PLUGIN_ROOT pointing to the installed plugin directory."""
import base64
import fcntl
import os
from pathlib import Path
import pty
import re
import select
import signal
import struct
import subprocess
import tempfile
import termios
import time


def check(wrapped):
    root = Path(__file__).resolve().parents[1]
    plugins = Path(os.environ['DOTENV_TEST_PLUGIN_ROOT']).resolve()
    # Lua long strings preserve paths without shell quoting or interpolation.
    lua_path = lambda path: '[[' + str(path) + ']]'
    with tempfile.TemporaryDirectory(prefix='dotenv-terminal-') as temp:
        init = Path(temp) / 'init.lua'
        init.write_text(f'''
vim.opt.rtp:prepend({lua_path(root / 'nvim')})
vim.opt.rtp:prepend({lua_path(plugins / 'snacks.nvim')})
require('snacks').setup({{ image = {{ enabled = true, doc = {{ enabled = false }} }} }})
require('editor.markdown_support').setup(Snacks)
vim.api.nvim_create_autocmd('VimEnter', {{ once = true, callback = function()
  local terminal = require('snacks.image.terminal')
  if {str(wrapped).lower()} then
    terminal.transform = function(data)
      return '\\27Ptmux;' .. data:gsub('\\27', '\\27\\27') .. '\\27\\\\'
    end
  end
  for id = 1, 32 do
    terminal.request({{ i = id, f = 100, t = 'd', data = vim.base64.encode(string.rep('a', 3072)) }})
  end
  terminal.write('DOTENV_TRANSFER_DONE')
end }})
''')
        master, slave = pty.openpty()
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack('HHHH', 40, 120, 960, 720))

        def session():
            os.setsid()
            fcntl.ioctl(0, termios.TIOCSCTTY, 0)

        env = {k: v for k, v in os.environ.items() if k != 'TMUX'}
        env['TERM'] = 'xterm-256color'
        proc = subprocess.Popen(
            ['nvim', '-u', str(init), '-i', 'NONE', '-n'],
            stdin=slave, stdout=slave, stderr=slave, env=env, preexec_fn=session,
        )
        os.close(slave)
        output = b''
        try:
            deadline = time.monotonic() + 10
            while time.monotonic() < deadline and b'DOTENV_TRANSFER_DONE' not in output:
                if select.select([master], [], [], 0.1)[0]:
                    output += os.read(master, 65536)
        finally:
            if proc.poll() is None:
                os.killpg(proc.pid, signal.SIGTERM)
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                os.killpg(proc.pid, signal.SIGKILL)
                proc.wait()
            os.close(master)

    if wrapped:
        packets = re.findall(rb'\x1bPtmux;((?:\x1b\x1b|[^\x1b])*)\x1b\\', output)
        output = b''.join(packet.replace(b'\x1b\x1b', b'\x1b') for packet in packets)
    packets = re.findall(rb'\x1b_G(.*?)\x1b\\', output, re.S)
    assert len(packets) == 32, f'{wrapped=}: expected 32 complete graphics commands, got {len(packets)}'
    ids = []
    for packet in packets:
        control, payload = packet.split(b';', 1)
        ids.append(int(re.search(rb'(?:^|,)i=(\d+)', control)[1]))
        bad = re.search(rb'[^A-Za-z0-9+/=]', payload)
        assert bad is None, repr(payload[max(0, bad.start()-30):bad.start()+120]) if bad else ''
        assert base64.b64decode(payload, validate=True) == b'a' * 3072, 'Image bytes were lost or interleaved'
    assert ids == list(range(1, 33)), 'Graphics commands arrived out of order'


if __name__ == '__main__':
    check(False)
    check(True)
    print('PASS: nonblocking TTY preserves 32 image packets, directly and with tmux wrapping')
