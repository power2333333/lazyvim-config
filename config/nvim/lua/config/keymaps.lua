-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

require("config.paste").setup()
require("config.tab_closers").setup()
require("config.terminal_directory").setup_keymaps()
require("config.move_lines").setup()

-- Capture at execution time so pending typed characters are included.
vim.keymap.set(
  "i",
  "<Esc>",
  "<Cmd>let w:insert_escape_view = winsaveview()<CR>"
    .. "<Cmd>lua vim.cmd('noh'); LazyVim.cmp.actions.snippet_stop()<CR>"
    .. "<Esc><Cmd>call winrestview(w:insert_escape_view)<Bar>unlet w:insert_escape_view<CR>",
  { desc = "Escape without moving the cursor" }
)

-- Reopen the previous explorer instead of recalculating the project root.
-- <leader>e already maps to <leader>fe in LazyVim.
vim.keymap.set("n", "<leader>fe", function()
  local explorer = Snacks.picker.get({ source = "explorer" })[1]
  if explorer then
    explorer:close()
    return
  end

  local previous = require("snacks.picker.resume").state.explorer
  if previous then
    -- Navigation changes the filter's cwd, but not the original open options.
    previous.opts.cwd = previous.filter.cwd
    Snacks.picker.resume({ source = "explorer" })
  else
    Snacks.explorer({ cwd = LazyVim.root() })
  end
end, { desc = "Explorer Snacks (restore last directory)" })
