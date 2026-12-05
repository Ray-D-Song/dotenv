-- Run from the repository root with tests/minimal_init.lua and installed parsers.
local function main()
  for _, lang in ipairs({ 'markdown', 'markdown_inline', 'latex', 'html' }) do
    assert(pcall(vim.treesitter.language.add, lang), 'Missing parser: ' .. lang)
  end
  local terminal = require('snacks.image.terminal')
  -- Avoid writing graphics escapes to a headless process. Check the actual
  -- outgoing protocol payload separately below.
  local requests = {}
  terminal.write = function() end
  terminal.request = function(opts) requests[#requests + 1] = opts end
  for _, case in ipairs({
    { name = 'rio', supported = true, placeholders = true },
    { name = 'wezterm', supported = true, placeholders = false },
    { name = 'alacritty', supported = false, placeholders = false },
  }) do
    terminal._terminal, terminal._env = { terminal = case.name, version = 'test' }, nil
    local env = terminal.env()
    assert(not not env.supported == case.supported, case.name .. ' support')
    assert(not not env.placeholders == case.placeholders, case.name .. ' placeholders')
    assert(env.remote == true, 'WSL/SSH must use data streaming')
  end
  terminal._terminal, terminal._env = { terminal = 'rio', version = 'test' }, nil

  vim.cmd.edit('examples/markdown-math.md')
  local buf = vim.api.nvim_get_current_buf()
  local original = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local matches
  Snacks.image.doc.find(buf, function(found) matches = found end)
  assert(vim.wait(10000, function() return matches ~= nil end), 'Markdown parsing timed out')
  local equations = vim.tbl_filter(function(img) return img.type == 'math' end, matches)
  assert(#equations == 9, 'Expected all 9 equations, found ' .. #equations)
  assert(#matches == 10, 'Expected 9 equations plus the local image')
  for i, equation in ipairs(equations) do
    local conversion = Snacks.image.convert.convert({ src = equation.src })
    conversion:run()
    assert(vim.wait(30000, function() return conversion:done() end), 'Conversion timed out: ' .. i)
    assert(not conversion:error(), 'Equation ' .. i .. ': ' .. (conversion:error() or ''))
    local fd = assert(io.open(conversion.file, 'rb'))
    local header = fd:read(24)
    fd:close()
    assert(header:sub(1, 8) == '\137PNG\r\n\26\n', 'Equation did not produce PNG: ' .. i)
    if i == 4 then
      local a, b, c, d = header:byte(17, 20)
      assert(((a * 256 + b) * 256 + c) * 256 + d > 1200, 'Long equation was clipped by the LaTeX page width')
    end
  end

  local image = Snacks.image.image.new(vim.fn.getcwd() .. '/examples/markdown-image.png')
  assert(vim.wait(10000, function() return image.sent == true end), 'Image transfer timed out')
  assert(requests[1].t == 'd', 'Image must use data transfer, not a Linux filename')
  local chunks = {}
  for _, req in ipairs(requests) do
    assert(req.t ~= 'f', 'File transfer is not supported across WSL/SSH')
    if req.data then chunks[#chunks + 1] = req.data end
  end
  local fd = assert(io.open(image.file, 'rb'))
  assert(vim.base64.decode(table.concat(chunks)) == fd:read('*a'), 'Transferred bytes differ')
  fd:close()

  local support = require('editor.markdown_support')
  local marks = support.markdown_marks(buf, { { start_row = 42 }, { start_row = 46 } })
  assert(#marks == 1 and marks[1].start_row == 46, 'Math must exclude heading decorations without hiding real headings')
  local closed, updated, saved = 0, 0, 0
  support.instances[buf] = {
    imgs = { { close = function() closed = closed + 1 end } }, idx = {},
    update = function() updated = updated + 1 end,
  }
  vim.api.nvim_create_autocmd('BufWritePost', { buffer = buf, callback = function() saved = saved + 1 end })
  for _ = 1, 3 do
    vim.cmd.MarkdownRenderToggle()
    assert(vim.b[buf].dotenv_markdown_render == false)
    local found
    Snacks.image.doc.find_visible(buf, function(result) found = result end)
    assert(#found == 0, 'Disabled buffer must not create new images')
    vim.cmd.MarkdownRenderToggle()
    assert(vim.b[buf].dotenv_markdown_render == true)
  end
  assert(closed == 1 and updated == 3, 'Toggle must close placements and refresh without reattaching')
  assert(saved == 0 and not vim.bo.modified, 'Rendering must not save or edit the file')
  assert(vim.deep_equal(original, vim.api.nvim_buf_get_lines(buf, 0, -1, false)), 'Source changed')
  support.instances[buf] = nil

  -- Code examples and incomplete blocks must stay literal. The boxed equation
  -- deliberately contains a standalone '=' which CommonMark treats as a title.
  vim.cmd.enew()
  vim.bo.filetype = 'markdown'
  vim.api.nvim_buf_set_lines(0, 0, -1, false, {
    '```latex', '$$', 'x^2', '$$', '```', '',
    '    $$', '    y^2', '    $$', '',
    '$$', '\\boxed{', 'x', '=', 'y', '}', '$$', '',
    '$$', 'unclosed',
  })
  local code_matches
  Snacks.image.doc.find(vim.api.nvim_get_current_buf(), function(found) code_matches = found end)
  assert(vim.wait(10000, function() return code_matches ~= nil end))
  assert(#code_matches == 1, 'Fenced code, indented code and incomplete equations must stay literal')
  assert(code_matches[1].content:find('\\boxed{', 1, true), 'Multiline boxed equation was lost')

  vim.api.nvim_buf_set_lines(0, 0, -1, false, { '  $$', '  x^2', '  $$' })
  code_matches = nil
  Snacks.image.doc.find(vim.api.nvim_get_current_buf(), function(found) code_matches = found end)
  assert(vim.wait(10000, function() return code_matches ~= nil end))
  assert(#code_matches == 1 and code_matches[1].range[4] == 4, 'Indented delimiters must be fully concealed')
  local get_parser = vim.treesitter.get_parser
  vim.treesitter.get_parser = function() error('missing parser') end
  -- A missing parser must leave source visible, including at first install.
  support.blocks[vim.api.nvim_get_current_buf()] = nil
  local missing
  Snacks.image.doc.find(vim.api.nvim_get_current_buf(), function(found) missing = found end)
  vim.treesitter.get_parser = get_parser
  assert(missing and #missing == 0, 'Missing parser must degrade to source')

  vim.cmd('enew!')
  vim.bo.filetype = 'lua'
  support.toggle()
  assert(vim.b.dotenv_markdown_render == nil, 'Other filetypes must be unaffected')
  print('PASS: 9 formulas, local image, Rio/WezTerm fallback, streamed PNG, buffer toggles, unchanged source')
end

local ok, err = xpcall(main, debug.traceback)
if not ok then
  io.stderr:write(err .. '\n')
  vim.cmd('cquit 1')
else
  vim.cmd('qa!')
end
