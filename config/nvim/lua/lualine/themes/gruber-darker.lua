-- Lualine's auto theme finds this module whenever Gruber Darker is active.
-- Use a neutral statusline except for the yellow Insert-mode accent.
local theme = {}
for _, mode in ipairs({ "normal", "insert", "visual", "replace", "command", "terminal" }) do
  theme[mode] = {
    a = { bg = "#4b4347", fg = "#979797", gui = "bold" },
    b = { bg = "#1a1a1a", fg = "#6e666a" },
    c = { bg = "#2c2c2c", fg = "#d8d8d8" },
  }
end
theme.insert.a = { bg = "#ffdd33", fg = "#181818", gui = "bold" }
theme.insert.b = { bg = "#1a1a1a", fg = "#ffdd33" }
theme.inactive = {
  a = { bg = "#4b4347", fg = "#979797", gui = "bold" },
  b = { bg = "#1a1a1a", fg = "#979797" },
  c = { bg = "#2c2c2c", fg = "#d8d8d8" },
}
return theme
