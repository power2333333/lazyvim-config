local M = {}

function M.apply()
  if vim.g.colors_name ~= "gruber-darker" then
    return
  end

  -- PowerShell uses ANSI bright black for parameters such as -O2 and -o.
  -- The theme maps it to its background, so use a readable light gray instead.
  vim.g.terminal_color_8 = "#b0b0b0"

  for _, name in ipairs({ "Normal", "NormalNC", "Operator" }) do
    local style = vim.api.nvim_get_hl(0, { name = name, link = false })
    style.fg = 0xd8d8d8
    vim.api.nvim_set_hl(0, name, style)
  end

  -- Use the host terminal's default background for the editing canvas and gutters.
  for _, name in ipairs({ "Normal", "NormalNC", "NormalSB", "SignColumn", "FoldColumn", "EndOfBuffer", "Conceal" }) do
    local style = vim.api.nvim_get_hl(0, { name = name, link = false })
    style.bg = nil
    style.ctermbg = nil
    vim.api.nvim_set_hl(0, name, style)
  end

  for _, name in ipairs({ "Cursor", "lCursor", "CursorIM", "TermCursor" }) do
    vim.api.nvim_set_hl(0, name, { fg = "#181818", bg = "#ffdd33", reverse = false })
  end
  vim.api.nvim_set_hl(0, "String", { fg = "#508f29" })
  vim.api.nvim_set_hl(0, "Character", { fg = "#508f29" })

  -- Global groups cover every language, including definitions and calls.
  vim.api.nvim_set_hl(0, "Function", { fg = "#a0a0a0" })
  for _, name in ipairs({
    "@function",
    "@function.call",
    "@function.builtin",
    "@function.method",
    "@function.method.call",
    "@method",
    "@method.call",
    "@constructor",
    "@lsp.type.function",
    "@lsp.type.method",
  }) do
    vim.api.nvim_set_hl(0, name, { link = "Function" })
  end

  -- Foreground only: keep the current line's background beneath brackets.
  local normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
  for _, name in ipairs({ "Delimiter", "@punctuation.bracket", "@punctuation.special", "MatchParen" }) do
    vim.api.nvim_set_hl(0, name, { fg = normal.fg })
  end

  for _, name in ipairs({ "Number", "Float", "@number", "@number.float", "@float", "@lsp.type.number" }) do
    vim.api.nvim_set_hl(0, name, { fg = normal.fg })
  end

  -- Pointer names share these groups with other variables and parameters.
  for _, name in ipairs({
    "Identifier",
    "@variable",
    "@variable.member",
    "@variable.parameter",
    "@parameter",
    "@field",
    "@property",
    "@lsp.type.variable",
    "@lsp.type.parameter",
    "@lsp.type.property",
  }) do
    vim.api.nvim_set_hl(0, name, { fg = normal.fg })
  end
end

return M
