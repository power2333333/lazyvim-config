-- Local settings. LazyVim loads this before configuring plugins.
-- Saving preserves the current layout; <leader>cf still formats on request.
vim.g.autoformat = false
vim.opt.encoding = "utf-8"
vim.opt.fileencodings = { "utf-8", "gb18030", "big5", "latin1" }
vim.opt.clipboard = "unnamedplus"
-- Show trailing-space markers only inside an active selection.
require("config.selected_whitespace").setup()
-- Keep indentation consistent across languages, new files and older projects.
require("config.indentation").setup()
-- Keep the viewport still until the cursor reaches an edge, then scroll minimally.
require("config.viewport").setup()
-- Retain the Insert-mode cursor position even just past the last character.
vim.opt.virtualedit:append("onemore")
-- Keep a block cursor in Insert mode; blinking distinguishes it from Normal mode.
vim.opt.guicursor:append({ "n:block-blinkon0", "i:block-blinkwait500-blinkon500-blinkoff500", "a:Cursor/lCursor" })
local cursor_group = vim.api.nvim_create_augroup("local_gruber_yellow_cursor", { clear = true })
local terminal_cursor_applied = false
local terminal_cursor_suspended = false
local cursor_refresh_pending = false
local function apply_terminal_cursor()
  if vim.g.colors_name == "gruber-darker" and not terminal_cursor_suspended and vim.v.exiting == vim.NIL then
    -- The Windows TUI can omit this sequence even when Cursor has a background.
    vim.api.nvim_ui_send("\27]12;#ffdd33\7")
    terminal_cursor_applied = true
  end
end
local function schedule_terminal_cursor()
  if cursor_refresh_pending then
    return
  end
  cursor_refresh_pending = true
  vim.schedule(function()
    cursor_refresh_pending = false
    apply_terminal_cursor()
  end)
end
-- Reapply local theme colors after its highlight groups are loaded.
vim.api.nvim_create_autocmd("ColorScheme", {
  group = cursor_group,
  pattern = "gruber-darker",
  callback = function()
    require("config.theme_colors").apply()
    vim.schedule(function()
      -- Gruber Darker clears semantic groups in a later ColorScheme callback.
      require("config.theme_colors").apply()
      apply_terminal_cursor()
    end)
  end,
})
-- A terminal reset or a mode change can restore the host's default color.
-- Reapply after that transition, coalescing events from a single window switch.
vim.api.nvim_create_autocmd({
  "VimEnter",
  "UIEnter",
  "VimResume",
  "FocusGained",
  "WinEnter",
  "BufEnter",
  "TermLeave",
  "ModeChanged",
  "ShellCmdPost",
  "ShellFilterPost",
  "VimResized",
}, {
  group = cursor_group,
  callback = function(event)
    if event.event == "VimResume" then
      terminal_cursor_suspended = false
    end
    schedule_terminal_cursor()
  end,
})
vim.api.nvim_create_autocmd({ "VimLeavePre", "VimSuspend" }, {
  group = cursor_group,
  callback = function()
    terminal_cursor_suspended = true
    if terminal_cursor_applied then
      -- This Windows console path drops OSC 112; restore the host's matching yellow cursor with OSC 12.
      vim.api.nvim_ui_send("\27]12;#ffdd33\7")
      terminal_cursor_applied = false
    end
  end,
})
-- Noice displays commands in a popup; keep the editing area full height.
vim.opt.cmdheight = 0
vim.opt.shell = "powershell.exe"
vim.opt.shellcmdflag = "-NoLogo -NoProfile -ExecutionPolicy RemoteSigned -Command"
vim.opt.shellquote = ""
vim.opt.shellxquote = ""
vim.opt.shellredir = "2>&1 | Out-File -Encoding UTF8 %s; exit $LastExitCode"
vim.opt.shellpipe = "2>&1 | Out-File -Encoding UTF8 %s; exit $LastExitCode"
