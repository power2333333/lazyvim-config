-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")

require("config.display").setup()

require("config.runner").setup()
require("config.terminal_directory").setup()

require("config.comment_newlines").setup()

require("config.autosave").setup()

-- Restore the editing area after shell commands or terminal size changes.
vim.api.nvim_create_autocmd({ "ShellCmdPost", "ShellFilterPost", "VimResized" }, {
  group = vim.api.nvim_create_augroup("local_restore_command_area", { clear = true }),
  callback = function()
    vim.schedule(function()
      if vim.o.cmdheight ~= 0 then
        vim.o.cmdheight = 0
      end
      vim.cmd("redraw!")
    end)
  end,
})
