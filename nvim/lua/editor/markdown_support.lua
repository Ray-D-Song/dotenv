-- Compatibility hooks for the Snacks revision in lazy-lock.json. Keep these
-- together: upstream currently has neither Rio detection nor a document toggle.
local M = { instances = {}, blocks = {} }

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

function M.setup(snacks)
  if M.did_setup then return end
  M.did_setup = true
  local terminal = require('snacks.image.terminal')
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

  -- Upstream prefers any installed tectonic, even with an uncached bundle.
  -- Use the system TeX Live selected by this configuration instead.
  local convert = require('snacks.image.convert')
  local original_convert = convert.convert
  convert.convert = function(opts)
    local job = original_convert(opts)
    for _, step in ipairs(job.steps) do
      if step.name == 'tex' then
        step.cmd = vim.deepcopy(step.cmd)
        step.cmd.cmd = {
          cmd = 'pdflatex', cwd = '{dirname}',
          args = { '-no-shell-escape', '-halt-on-error', '-interaction=nonstopmode', '-output-directory={cache}', '{src}' },
        }
        step.cmd.on_error = nil -- do not display a partial PDF after a TeX error
      end
    end
    return job
  end

  local doc = require('snacks.image.doc')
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
      local have_latex = vim.fn.executable('pdflatex') == 1
      cb(vim.tbl_filter(function(img) return img.type ~= 'math' or have_latex end, images))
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
  vim.notify('Markdown rendering ' .. (next_enabled and 'enabled' or 'disabled'))
end

function M.commands()
  vim.api.nvim_create_user_command('MarkdownRenderToggle', M.toggle, { desc = 'Toggle Markdown, images and math for this buffer' })
  vim.keymap.set('n', '<leader>mr', M.toggle, { desc = 'Toggle Markdown rendering' })
end

return M
