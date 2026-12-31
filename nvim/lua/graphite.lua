local bg, line = "#303030", "#505e62"
local white = { fg = "#ffffff" }
local pink = { fg = "#ffafd7" }
local cyan = { fg = "#affdff" }
local mint = { fg = "#affcd7" }

return {
  Normal = { fg = white.fg, bg = bg },
  NormalNC = { link = "Normal" },
  SignColumn = { bg = bg },
  EndOfBuffer = { fg = bg },
  LineNr = { fg = "#878787" },
  LineNrAbove = { link = "LineNr" },
  LineNrBelow = { link = "LineNr" },
  CursorLine = { bg = line },
  CursorLineNr = { fg = "#ffd952", bg = line, bold = true },
  CursorLineSign = { bg = line },
  Visual = { bg = "#465369" },
  NvimTreeNormal = { fg = white.fg, bg = "#282828" },
  NvimTreeCursorLine = { link = "CursorLine" },

  Identifier = white, Function = white, Type = white, Operator = white, Delimiter = white,
  Statement = pink, Keyword = pink, Conditional = pink, Repeat = pink, Include = pink,
  StorageClass = pink, Structure = pink, Typedef = pink, Exception = pink,
  String = cyan, Character = cyan, Special = cyan,
  Number = mint, Float = mint, Boolean = mint, Constant = mint,

  ["@variable"] = white,
  ["@lsp.type.variable"] = white,
  ["@lsp.type.parameter"] = white,
  ["@lsp.type.property"] = white,
  goBuiltins = pink, goPredefinedIdentifiers = pink,
  ["@constant.builtin.go"] = pink,
  ["@function.builtin.go"] = pink,
  ["@lsp.typemod.function.defaultLibrary.go"] = pink,
}
