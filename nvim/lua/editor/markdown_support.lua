-- Compatibility hooks for the Snacks revision in lazy-lock.json. Keep these
-- together: upstream currently has neither Rio detection nor a document toggle.
local M = { instances = {}, blocks = {}, failed = {} }

local function enabled(buf)
  return vim.api.nvim_buf_is_valid(buf) and vim.b[buf].dotenv_markdown_render ~= false
end

-- CommonMark sees a standalone '=' inside $$ as a Setext heading. Its inline
-- parser therefore splits the equation before LaTeX injection can see it.
-- Supplement display blocks across Markdown nodes without changing the text.
local function display_blocks(buf)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  if M.blocks[buf] and M.blocks[buf].tick == tick then
    return M.blocks[buf].blocks, M.blocks[buf].excluded
  end
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local excluded = {}
  local ok, parser = pcall(vim.treesitter.get_parser, buf)
  if not ok or not parser then return {}, {} end
  local tree = parser:parse()[1]
  local function visit(node)
    if node:type() == 'fenced_code_block' or node:type() == 'indented_code_block' then
      local first, _, last, last_col = node:range()
      if last_col == 0 then last = last - 1 end
      for row = first + 1, last + 1 do excluded[row] = true end
      return
    end
    for child in node:iter_children() do if child:named() then visit(child) end end
  end
  if tree then visit(tree:root()) end
  local blocks, first = {}, nil
  for row, line in ipairs(lines) do
    if not excluded[row] and line:match('^ ? ? ?%$%$%s*$') then
      if first then
        blocks[#blocks + 1] = { first = first, last = row, last_col = #line, content = table.concat(lines, '\n', first, row) }
        first = nil
      else
        first = row
      end
    end
  end
  M.blocks[buf] = { tick = tick, blocks = blocks, excluded = excluded }
  return blocks, excluded
end

-- Do not place heading decorations or line-concealing marks inside display
-- math (especially its standalone '='), which would erase image grid rows.
function M.markdown_marks(buf, marks)
  local blocks = display_blocks(buf)
  return vim.tbl_filter(function(mark)
    for _, block in ipairs(blocks) do
      if mark.start_row >= block.first - 1 and mark.start_row <= block.last - 1 then return false end
    end
    return true
  end, marks)
end

local function supplement_math(doc, buf, images, opts)
  if vim.bo[buf].filetype ~= 'markdown' or not Snacks.image.config.math.enabled then return images end
  local blocks, excluded = display_blocks(buf)
  images = vim.tbl_filter(function(img)
    if img.type ~= 'math' then return true end
    if excluded[img.range[1]] then return false end
    for _, block in ipairs(blocks) do
      if img.range[1] >= block.first and img.range[3] <= block.last then return false end
    end
    return true
  end, images)
  for _, block in ipairs(blocks) do
    if (not opts or not opts.from or block.last >= opts.from) and (not opts or not opts.to or block.first <= opts.to) then
      local img = {
        id = 'dotenv-math-' .. block.first, type = 'math', lang = 'latex', ext = 'math.tex',
        pos = { block.first, 0 }, range = { block.first, 0, block.last, block.last_col }, content = block.content,
      }
      doc.transforms.latex(img, { buf = buf })
      local cache = Snacks.image.config.cache
      vim.fn.mkdir(cache, 'p')
      img.src = cache .. '/' .. vim.fn.sha256(img.content):sub(1, 16) .. '-dotenv.math.tex'
      if vim.fn.filereadable(img.src) == 0 then
        local fd = assert(io.open(img.src, 'w'))
        fd:write(img.content)
        fd:close()
      end
      images[#images + 1] = img
    end
  end
  return images
end

function M.error_summary(output)
  local lines = vim.split(output, '\n', { plain = true })
  for i, line in ipairs(lines) do
    if line:match('^!') then
      return table.concat(lines, '\n', i, math.min(i + 2, #lines))
    end
  end
  for i = #lines, 1, -1 do
    if lines[i]:find('%S') then return lines[i]:sub(1, 300) end
  end
  return 'Unknown conversion error'
end

local function conversion_failed(job)
  if M.failed[job.src] then return end
  local step = job:current()
  local math = job.src:match('%.math%.tex$') or job.src:match('%.math%-inline%.tex$')
  local log = math and ('\nLog: ' .. job.src:gsub('%.tex$', '.log')) or ''
  M.failed[job.src] = true
  -- A failed formula must not retain any previous image's conceal marks.
  for _, instance in pairs(M.instances) do
    for id, placement in pairs(instance.imgs) do
      if placement.img.src == job.src then
        placement:close()
        instance.imgs[id] = nil
        for eid, owner in pairs(instance.idx) do
          if owner == placement then instance.idx[eid] = nil end
        end
      end
    end
  end
  -- Failed TeX runs may leave partial PDFs, which must not become cache hits.
  for _, item in ipairs(job.steps) do
    if item.name == 'tex' then
      vim.uv.fs_unlink(item.file)
      if item.meta.pdf then vim.uv.fs_unlink(item.meta.pdf) end
    end
  end
  vim.notify('Conversion failed (' .. (step and step.name or 'unknown') .. ')\n'
    .. M.error_summary(job:error()) .. log
    .. '\nSource: ' .. job.src, vim.log.levels.ERROR, { title = math and 'Markdown math' or 'Markdown image' })
end

function M.setup(snacks)
  if M.did_setup then return end
  M.did_setup = true
  local terminal = require('snacks.image.terminal')
  if not vim.api.nvim_ui_send and vim.uv.guess_handle(1) == 'tty' then
    -- Use Nvim's queued output, like its OSC 52 provider, to handle EAGAIN.
    terminal.write = function(data)
      data = terminal.transform and terminal.transform(data) or data
      vim.api.nvim_chan_send(vim.v.stderr, data)
    end
  end
  table.insert(terminal.envs(), {
    name = 'rio', terminal = 'rio', supported = true, placeholders = true,
  })
  local original_env = terminal.env
  terminal.env = function()
    local env = original_env()
    -- Even WSL's "local" Linux paths cannot be opened by a Windows terminal.
    env.remote = true
    return env
  end

  -- XeLaTeX + unicode-math/xeCJK support Unicode primes and Chinese labels.
  local convert = require('snacks.image.convert')
  local original_convert = convert.convert
  convert.convert = function(opts)
    local complete = opts.on_done
    local job = original_convert(vim.tbl_extend('force', {}, opts, {
      on_done = function(done)
        if done:error() then conversion_failed(done) end
        if complete then complete(done) end
      end,
    }))
    for _, step in ipairs(job.steps) do
      if step.name == 'tex' then
        step.cmd = vim.deepcopy(step.cmd)
        step.cmd.cmd = {
          cmd = 'xelatex', cwd = '{dirname}',
          args = { '-no-shell-escape', '-halt-on-error', '-interaction=nonstopmode', '-output-directory={cache}', '{src}' },
        }
        step.cmd.on_error = nil -- do not display a partial PDF after a TeX error
      end
    end
    return job
  end

  local doc = require('snacks.image.doc')
  local latex = doc.transforms.latex
  doc.transforms.latex = function(img, ctx)
    local content = vim.trim(img.content or '')
    local is_inline = img.ext == 'math.tex' and vim.bo[ctx.buf].filetype == 'markdown'
      and ((content:sub(1, 1) == '$' and content:sub(1, 2) ~= '$$') or content:sub(1, 2) == '\\(')
    if is_inline then
      content = content:gsub('^%$`?', ''):gsub('`?%$$', '')
        :gsub('^\\%(', ''):gsub('\\%)$', '')
      -- A common baseline box prevents tightly cropped short glyphs growing
      -- larger than neighbouring formulas. Inline fractions use text style.
      img.content = '\\begin{math}\\let\\dfrac\\tfrac\\vphantom{\\tfrac{0}{0}}'
        .. content .. '\\end{math}'
    end
    latex(img, ctx)
    if is_inline then
      img.content = img.content:gsub('\\' .. snacks.image.config.math.latex.font_size .. ' \\selectfont',
        '\\normalsize \\selectfont', 1)
      img.content = img.content:gsub('FakeBold=1%.6', 'FakeBold=1.2', 1)
      -- Remove page margins so glyphs fill more of the fixed terminal row.
      img.content = img.content:gsub('border=1pt', 'border=0pt', 1)
      img.ext = 'math-inline.tex'
    end
  end

  local placement = require('snacks.image.placement')
  local state = placement.state
  placement.state = function(self)
    local ret = state(self)
    if self.opts.inline and self.img.src:match('%.math%-inline%.tex$') then
      local pixels = Snacks.image.util.dim(self.img.file)
      local cell = terminal.size()
      -- shortcut: tall inline structures shrink; use display blocks until multirow inline layout is needed.
      -- Fit the actual padded aspect ratio to one row, without upstream's
      -- rounded row count or extra two columns changing the glyph scale.
      ret.loc.width = math.max(1, math.ceil(pixels.width / pixels.height * cell.cell_height / cell.cell_width))
      ret.loc.height = 1
    end
    return ret
  end

  local find = doc.find
  doc.find = function(buf, cb, opts)
    find(buf, function(images) cb(supplement_math(doc, buf, images, opts)) end, opts)
  end
  local attach = doc.attach
  doc.attach = function(buf)
    if vim.bo[buf].filetype ~= 'markdown' or #vim.api.nvim_list_uis() == 0 then return end
    terminal.detect(function()
      if not vim.api.nvim_buf_is_valid(buf) then return end
      local env = terminal.env()
      if env.supported and env.placeholders then attach(buf) end
    end)
  end

  local find_visible = doc.find_visible
  doc.find_visible = function(buf, cb)
    if not enabled(buf) then return cb({}) end
    find_visible(buf, function(images)
      -- Check again after async parsing so a toggle cannot resurrect images.
      if not enabled(buf) then return cb({}) end
      local have_latex = vim.fn.executable('xelatex') == 1
      cb(vim.tbl_filter(function(img)
        return not M.failed[img.src] and (img.type ~= 'math' or have_latex)
      end, images))
    end)
  end

  local inline = require('snacks.image.inline')
  local new = inline.new
  inline.new = function(buf)
    M.instances[buf] = M.instances[buf] or new(buf)
    return M.instances[buf]
  end

  local group = vim.api.nvim_create_augroup('dotenv.markdown', { clear = true })
  -- The first FileType event can precede the TUI attachment at startup.
  vim.api.nvim_create_autocmd({ 'UIEnter', 'VimEnter' }, {
    group = group,
    callback = function()
      vim.schedule(function()
        for _, buf in ipairs(vim.api.nvim_list_bufs()) do
          if vim.api.nvim_buf_is_loaded(buf) then doc.attach(buf) end
        end
      end)
    end,
  })
  vim.api.nvim_create_autocmd('BufWipeout', {
    group = group,
    callback = function(ev)
      M.instances[ev.buf], M.blocks[ev.buf] = nil, nil
    end,
  })
  vim.api.nvim_create_autocmd('ColorScheme', {
    group = group,
    callback = function()
      vim.schedule(function()
        vim.api.nvim_set_hl(0, 'SnacksImageMath', { fg = snacks.util.color('Normal') })
        for buf, instance in pairs(M.instances) do
          if enabled(buf) then instance:update() end
        end
      end)
    end,
  })
end

function M.toggle()
  local buf = vim.api.nvim_get_current_buf()
  if vim.bo[buf].filetype ~= 'markdown' then return end
  local render = require('render-markdown')
  local next_enabled = not enabled(buf)
  vim.b[buf].dotenv_markdown_render = next_enabled
  if next_enabled then render.buf_enable() else render.buf_disable() end
  local instance = M.instances[buf]
  if instance then
    if not next_enabled then
      for _, image in pairs(instance.imgs) do image:close() end
      instance.imgs, instance.idx = {}, {}
    else
      instance:update()
    end
  elseif next_enabled and package.loaded['snacks.image.doc'] then
    require('snacks.image.doc').attach(buf)
  end
  vim.notify('Markdown ' .. (next_enabled and 'preview' or 'source'))
end

function M.commands()
  vim.api.nvim_create_user_command('MarkdownRenderToggle', M.toggle, { desc = 'Toggle Markdown, images and math for this buffer' })
  vim.api.nvim_create_user_command('MarkdownRenderRetry', function()
    M.failed = {}
    Snacks.image.image.clear()
    for buf, instance in pairs(M.instances) do
      if enabled(buf) then instance:update() end
    end
  end, { desc = 'Retry visible formulas after fixing input or dependencies' })
end

return M
