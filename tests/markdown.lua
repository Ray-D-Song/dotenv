-- Run from the repository root with tests/minimal_init.lua and installed parsers.
local function png_width(file)
  local fd = assert(io.open(file, 'rb'))
  local header = fd:read(24)
  fd:close()
  assert(header:sub(1, 8) == '\137PNG\r\n\26\n', 'Conversion did not produce PNG')
  local a, b, c, d = header:byte(17, 20)
  return ((a * 256 + b) * 256 + c) * 256 + d
end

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
  assert(vim.fn.maparg('tp', 'n', false, true).buffer == 1, 'tp must be local to Markdown buffers')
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
    local width = png_width(conversion.file)
    if i == 4 then
      -- Compare actual pixels with the previous font size, retaining the
      -- wide-page regression independently of the smaller preview font.
      local normal_src = vim.fn.tempname() .. '.math.tex'
      vim.fn.writefile(vim.split(equation.content:gsub('\\fontsize{9}{11}', '\\normalsize', 1), '\n', { plain = true }), normal_src)
      local normal = Snacks.image.convert.convert({ src = normal_src })
      normal:run()
      assert(vim.wait(30000, function() return normal:done() end), 'Font comparison timed out')
      assert(not normal:error(), normal:error())
      local normal_width = png_width(normal.file)
      vim.fn.delete(normal_src)
      assert(normal_width > 800, 'Long equation was clipped by the LaTeX page width')
      assert(width > normal_width * 0.7 and width < normal_width * 0.85, '9pt display preview should shrink without clipping')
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
    vim.cmd.normal('tp')
    assert(vim.b[buf].dotenv_markdown_render == false)
    local found
    Snacks.image.doc.find_visible(buf, function(result) found = result end)
    assert(#found == 0, 'Disabled buffer must not create new images')
    vim.cmd.normal('tp')
    assert(vim.b[buf].dotenv_markdown_render == true)
  end
  assert(closed == 1 and updated == 3, 'Toggle must close placements and refresh without reattaching')
  assert(saved == 0 and not vim.bo.modified, 'Rendering must not save or edit the file')
  assert(vim.deep_equal(original, vim.api.nvim_buf_get_lines(buf, 0, -1, false)), 'Source changed')
  support.instances[buf] = nil

  -- Regression for Unicode prime U+2032 and Chinese text in a cases formula.
  vim.cmd.edit('examples/markdown-unicode.md')
  assert(vim.fn.maparg('tp', 'n', false, true).buffer == 1, 'tp must also attach to later Markdown buffers')
  local unicode_images
  Snacks.image.doc.find(vim.api.nvim_get_current_buf(), function(found) unicode_images = found end)
  assert(vim.wait(10000, function() return unicode_images ~= nil end))
  assert(#unicode_images == 3, 'Expected three Unicode/Chinese equations')
  for _, equation in ipairs(unicode_images) do
    local job = Snacks.image.convert.convert({ src = equation.src })
    assert(job.steps[1].cmd.cmd.cmd == 'xelatex', 'Unicode formulas must use XeLaTeX')
    job:run()
    assert(vim.wait(30000, function() return job:done() end))
    assert(job:ready(), job:error())
    local log = table.concat(vim.fn.readfile(equation.src:gsub('%.tex$', '.log')), '\n')
    assert(not log:find('Missing character:', 1, true), 'Unicode or Chinese glyphs were silently dropped')
  end

  -- Exercise real placement failure, rather than merely checking a return code.
  vim.cmd.enew()
  vim.bo.filetype = 'markdown'
  local bad_buf = vim.api.nvim_get_current_buf()
  local raw = { '# Failure regression', '', '$$', 'x^2', '$$', '', '$$', '\\DefinitelyNotADefinedMathCommand{x}', '$$' }
  vim.api.nvim_buf_set_lines(bad_buf, 0, -1, false, raw)
  vim.bo.modified = false
  local bad_matches
  Snacks.image.doc.find(bad_buf, function(found) bad_matches = found end)
  assert(vim.wait(10000, function() return bad_matches ~= nil end))
  local failed_src = bad_matches[2].src
  local notifications, notify = {}, vim.notify
  vim.notify = function(msg) notifications[#notifications + 1] = msg end
  local instance = Snacks.image.inline.new(bad_buf)
  assert(vim.wait(30000, function()
    return support.failed[failed_src] and vim.tbl_count(instance.imgs) == 1
      and next(instance.imgs) and select(2, next(instance.imgs)):ready()
  end), 'Failed formula must release its placement while valid formula still renders')
  for _, placement in pairs(instance.imgs) do assert(placement.img.src ~= failed_src) end
  assert(vim.deep_equal(raw, vim.api.nvim_buf_get_lines(bad_buf, 0, -1, false)) and not vim.bo.modified)
  assert(#notifications == 1 and notifications[1]:find('Undefined control sequence', 1, true))
  assert(notifications[1]:find('Log:', 1, true) and #notifications[1] < 1200, 'Report the actual error, not pages of package loading')
  local found
  Snacks.image.doc.find_visible(bad_buf, function(images) found = images end)
  assert(vim.wait(10000, function() return found ~= nil end))
  assert(#found == 1, 'Do not repeatedly retry a failed formula on every cursor movement')
  vim.api.nvim_buf_set_lines(bad_buf, 7, 8, false, { 'y^2' })
  vim.cmd.MarkdownRenderRetry()
  assert(vim.wait(30000, function()
    if next(support.failed) or vim.tbl_count(instance.imgs) ~= 2 then return false end
    for _, placement in pairs(instance.imgs) do if not placement:ready() then return false end end
    return true
  end), 'Retry must recover after correcting an equation')

  assert(vim.wait(1000, function() return vim.wo.concealcursor == 'nvic' end), 'Preview must conceal the cursor line')
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = bad_buf })
  for _, placement in pairs(instance.imgs) do
    assert(not placement.hidden, 'Moving onto a formula must keep its preview visible')
  end
  local edited = vim.api.nvim_buf_get_lines(bad_buf, 0, -1, false)
  local modified = vim.bo.modified
  vim.cmd.normal('tp')
  assert(vim.b[bad_buf].dotenv_markdown_render == false and not next(instance.imgs), 'tp must show source and remove images')
  assert(#vim.api.nvim_buf_get_extmarks(bad_buf, Snacks.image.placement.ns, 0, -1, {}) == 0, 'Source view must not retain conceal marks')
  vim.cmd.normal('tp')
  assert(vim.wait(10000, function() return vim.tbl_count(instance.imgs) == 2 end), 'tp must restore formula previews')
  assert(vim.deep_equal(edited, vim.api.nvim_buf_get_lines(bad_buf, 0, -1, false)) and vim.bo.modified == modified)
  vim.notify = notify
  support.instances[bad_buf] = nil
  vim.bo.modified = false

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
  assert(vim.fn.maparg('tp', 'n') == '', 'tp must not override motions in other filetypes')
  support.toggle()
  assert(vim.b.dotenv_markdown_render == nil, 'Other filetypes must be unaffected')
  print('PASS: smaller formulas, cursor-stable preview, buffer-local tp, 12 equations, PNG transfer and failure recovery')
end

local ok, err = xpcall(main, debug.traceback)
if not ok then
  io.stderr:write(err .. '\n')
  vim.cmd('cquit 1')
else
  vim.cmd('qa!')
end
