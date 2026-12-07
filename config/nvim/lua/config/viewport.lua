local M = {}
local sizes, pending = {}, {}

local function code_window(win)
  return vim.api.nvim_win_is_valid(win)
    and vim.api.nvim_win_get_config(win).relative == ""
    and vim.bo[vim.api.nvim_win_get_buf(win)].buftype == ""
end

local function buffer_size(buf)
  return vim.api.nvim_buf_get_offset(buf, vim.api.nvim_buf_line_count(buf))
end

local function apply_windows()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    if code_window(win) then
      -- Local values can survive a restored session or a reused window.
      vim.wo[win].scrolloff = 0
      vim.wo[win].sidescrolloff = 0
      vim.wo[win].smoothscroll = false
      sizes[buf] = buffer_size(buf)
    end
  end
end

local function after_change(event)
  local buf = event.buf
  if not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= "" then
    return
  end
  local before, after = sizes[buf], buffer_size(buf)
  sizes[buf] = after
  -- Cursor movement, typing and manual scrolling should retain their view.
  -- Only a shrinking edit can leave an obsolete offset from the removed text.
  if not before or after >= before or pending[buf] then
    return
  end
  pending[buf] = true
  vim.schedule(function()
    pending[buf] = nil
    if not vim.api.nvim_buf_is_loaded(buf) then
      return
    end
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      if code_window(win) and not vim.wo[win].wrap then
        vim.api.nvim_win_call(win, function()
          if vim.fn.winsaveview().leftcol == 0 then
            return
          end
          local info = vim.fn.getwininfo(win)[1]
          local width = vim.api.nvim_win_get_width(win) - info.textoff
          local line_width = vim.fn.strdisplaywidth(vim.api.nvim_get_current_line())
          if math.max(line_width, vim.fn.virtcol(".")) <= width then
            -- Change the horizontal offset only; retain the cursor and topline.
            vim.fn.winrestview({ leftcol = 0 })
          end
        end)
      end
    end
  end)
end

function M.setup()
  vim.opt.scrolloff = 0
  vim.opt.sidescrolloff = 0
  vim.opt.scrolljump = 1
  vim.opt.sidescroll = 1
  vim.opt.smoothscroll = false
  -- Let Neovim follow the cursor at the edge without an animation restoring views.
  vim.g.snacks_scroll = false
  local scroll = package.loaded["snacks.scroll"]
  if scroll and scroll.enabled then
    scroll.disable()
  end
  apply_windows()
  local group = vim.api.nvim_create_augroup("local_viewport_at_edge", { clear = true })
  vim.api.nvim_create_autocmd({ "BufWinEnter", "WinEnter", "SessionLoadPost" }, {
    group = group,
    callback = apply_windows,
    desc = "Keep code windows still until the cursor reaches an edge",
  })
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP" }, {
    group = group,
    callback = after_change,
    desc = "Restore the left edge after deleting text that required horizontal scrolling",
  })
  vim.api.nvim_create_autocmd({ "BufUnload", "BufWipeout" }, {
    group = group,
    callback = function(event)
      sizes[event.buf] = nil
      pending[event.buf] = nil
    end,
  })
end

return M
