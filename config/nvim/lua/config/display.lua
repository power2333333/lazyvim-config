local M = {}
local pending = false

-- A window-relative float can survive its parent in Neovim. In a picker
-- preview this leaves a second, stale view of the file over the editor.
function M.cleanup()
  local closed = {}
  local changed
  repeat
    changed = false
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      local config = vim.api.nvim_win_get_config(win)
      if config.relative == "win" and config.win and config.win ~= 0 and not vim.api.nvim_win_is_valid(config.win) then
        local buf = vim.api.nvim_win_get_buf(win)
        local hidden = vim.bo[buf].bufhidden
        -- Retain the buffer, including unsaved edits, when its view closes.
        vim.bo[buf].bufhidden = "hide"
        local ok = pcall(vim.api.nvim_win_close, win, false)
        if vim.api.nvim_buf_is_valid(buf) then
          vim.bo[buf].bufhidden = hidden
        end
        if ok then
          closed[#closed + 1] = win
          changed = true
        end
      end
    end
  until not changed
  return closed
end

local function schedule_cleanup()
  if pending then
    return
  end
  pending = true
  -- Allow the picker's own scheduled close/layout updates to finish first.
  vim.defer_fn(function()
    pending = false
    if vim.v.exiting == vim.NIL then
      M.cleanup()
    end
  end, 50)
end

function M.setup()
  vim.api.nvim_create_autocmd({ "WinClosed", "BufEnter", "TabEnter", "CursorHold" }, {
    group = vim.api.nvim_create_augroup("local_cleanup_orphan_floats", { clear = true }),
    callback = schedule_cleanup,
    desc = "Close floating previews whose parent window no longer exists",
  })
  return M.cleanup()
end

return M
