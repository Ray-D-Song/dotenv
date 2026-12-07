-- Run with tests/minimal_init.lua and the pinned plugins/parsers installed.
local function main()
  local terminal = require('snacks.image.terminal')
  terminal.write = function() end
  terminal.request = function() end
  terminal._terminal, terminal._env = { terminal = 'rio', version = 'test' }, nil
  vim.cmd.edit('examples/markdown-inline-math.md')
  local buf = vim.api.nvim_get_current_buf()
  local source = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local matches
  Snacks.image.doc.find(buf, function(found) matches = found end)
  assert(vim.wait(10000, function() return matches ~= nil end), 'Parsing timed out')
  assert(#matches == 22, 'Expected 21 inline formulas and one display formula, got ' .. #matches)

  local placements, height = {}, nil
  for _, img in ipairs(matches) do
    local inline = img.src:match('%.math%-inline%.tex$') ~= nil
    local p = Snacks.image.placement.new(buf, img.src, {
      inline = true, conceal = true, type = 'math', pos = img.pos, range = img.range,
    })
    assert(vim.wait(30000, function() return p:ready() or p.img:failed() end), 'Conversion timed out')
    assert(p:ready(), p.img._convert:error())
    if inline then
      assert(img.content:find('\\begin{math}', 1, true), 'Inline formulas must use text style')
      local pixels = Snacks.image.util.dim(p.img.file)
      height = height or pixels.height
      assert(math.abs(pixels.height - height) <= 1, 'Inline glyph scale differs: ' .. img.src)
      placements[#placements + 1] = p
    else
      assert(img.content:find('\\[', 1, true) and img.content:find('\\dfrac', 1, true),
        'Display formulas must retain display style and full-sized fractions')
      p:close()
    end
  end
  assert(#placements == 21, 'Single-dollar formulas must all stay inline')

  local size = terminal.size
  for _, cell in ipairs({ { 9, 18 }, { 13, 39 }, { 18, 36 } }) do
    terminal.size = function()
      return { cell_width = cell[1], cell_height = cell[2], scale = cell[1] / 8 }
    end
    for _, p in ipairs(placements) do
      local state = p:state()
      assert(state.loc.height == 1, 'Inline fraction must not move below its paragraph')
      local pixels = Snacks.image.util.dim(p.img.file)
      local ideal = pixels.width / pixels.height * cell[2] / cell[1]
      assert(state.loc.width >= ideal and state.loc.width < ideal + 1, 'Preserve padded aspect ratio')
      p:render_grid(state.loc)
      for _, eid in ipairs(p.eids) do
        local mark = vim.api.nvim_buf_get_extmark_by_id(buf, Snacks.image.placement.ns, eid, { details = true })[3]
        assert(not mark.virt_lines and mark.virt_text_pos == 'inline', 'No detached formula or anchor')
      end
    end
  end
  terminal.size = size
  for _, p in ipairs(placements) do p:close() end
  assert(vim.deep_equal(source, vim.api.nvim_buf_get_lines(buf, 0, -1, false)) and not vim.bo.modified,
    'Preview must not modify source')
  print('PASS: 21 inline formulas share a canvas height; fractions stay inline at three terminal cell sizes')
end

local ok, err = xpcall(main, debug.traceback)
if not ok then
  io.stderr:write(err .. '\n')
  vim.cmd('cquit 1')
else
  vim.cmd('qa!')
end
