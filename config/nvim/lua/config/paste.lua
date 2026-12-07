local M = {}

function M.put()
  local view = vim.fn.winsaveview()
  local linewise = vim.fn.getregtype(vim.v.register) == "V"
  local keys = '"' .. vim.v.register .. vim.v.count1 .. "p"
  -- Use native put so registers, counts and undo keep their normal behavior.
  vim.cmd.normal({ args = { keys }, bang = true })
  if linewise then
    -- Follow the pasted line while retaining the original column and viewport.
    view.lnum = vim.api.nvim_win_get_cursor(0)[1]
    vim.fn.winrestview(view)
  end
end

function M.setup()
  vim.keymap.set("n", "p", M.put, { desc = "Paste lines and keep cursor column" })
end

return M
