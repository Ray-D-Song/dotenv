local M = {}
local text, accent, keyword = "#252e39", "#185a93", "#83519b"
local cursor, status = "#f0f4f8", "#edf0f3"

function M.load()
  local preset = require("calm.presets.pyments").load()
  preset.palette = vim.tbl_extend("force", preset.palette, {
    bg = "#fcfcfb", bg_alt = "#f3f5f7", fg = text, fg_light = text, fg_dim = "#657282",
    border = "#dce1e7", cursor_line = cursor, selection = "#dce9f8", comment = "#627684",
    blue = accent, purple = text, magenta = keyword, diag_info = accent,
    keyword_green = keyword, keyword_type = keyword, operator_word = keyword, preproc = keyword,
    name_function = accent, name_class = accent, name_builtin = accent, name_decorator = keyword,
    name_constant = "#965320", name_attribute = text, name_tag = accent,
  })
  return preset
end

local str = { fg = "#196c58" }
local icon = { fg = "#647c97" }
M.highlights = {
  String = str, Character = str, ["@string"] = str, ["@character"] = str,
  CursorLineNr = { fg = "#2863a2", bg = cursor, bold = true },
  StatusLine = { fg = "#465568", bg = status },
  StatusMode = { fg = "#245e9a", bg = status, bold = true },
  NvimTreeNormal = { fg = "#4c5869", bg = "#f3f5f7" },
  NvimTreeNormalNC = { link = "NvimTreeNormal" },
  NvimTreeRootFolder = { fg = "#26374a", bold = true },
  NvimTreeFolderName = { fg = "#364453" },
  NvimTreeOpenedFolderName = { link = "NvimTreeFolderName" },
  NvimTreeSpecialFile = { fg = "#4c5869" },
  NvimTreeFolderIcon = icon, NvimTreeFileIcon = icon, NvimTreeIndentMarker = icon,
  NvimTreeGitNewIcon = { fg = "#798b9f" },
  NvimTreeCursorLine = { bg = "#e2eaf5" },
}

return M
