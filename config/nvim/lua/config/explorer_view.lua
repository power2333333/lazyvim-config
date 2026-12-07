local M = {}

-- Capture before the sidebar narrows the editor. Each picker gets its own
-- snapshot, including when Snacks resumes an earlier explorer directory.
function M.configure(opts)
  local views = {}
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.api.nvim_win_get_config(win).relative == "" and vim.bo[buf].buftype == "" then
      views[win] = {
        buf = buf,
        tick = vim.api.nvim_buf_get_changedtick(buf),
        cursor = vim.api.nvim_win_get_cursor(win),
        view = vim.api.nvim_win_call(win, vim.fn.winsaveview),
      }
    end
  end

  local on_close = opts.on_close
  opts.on_close = function(picker)
    if on_close then
      on_close(picker)
    end
    -- Picker.close queues layout destruction after calling on_close. Queue
    -- twice so restoration runs after the editor has regained its full width.
    vim.schedule(function()
      vim.schedule(function()
        for win, saved in pairs(views) do
          if vim.api.nvim_win_is_valid(win)
            and vim.api.nvim_win_get_buf(win) == saved.buf
            and vim.api.nvim_buf_get_changedtick(saved.buf) == saved.tick
            and vim.deep_equal(vim.api.nvim_win_get_cursor(win), saved.cursor)
          then
            vim.api.nvim_win_call(win, function()
              -- Restore scrolling only. Never put the cursor back in an old
              -- buffer or undo navigation/edits made while browsing the tree.
              vim.fn.winrestview({
                leftcol = saved.view.leftcol,
                topline = saved.view.topline,
                topfill = saved.view.topfill,
                skipcol = saved.view.skipcol,
              })
            end)
          end
        end
      end)
    end)
  end
  return opts
end

function M.config(opts)
  -- Keep the explorer's normal source setup when extending its config hook.
  opts = require("snacks.picker.source.explorer").setup(opts)
  return M.configure(opts)
end

function M.setup(opts)
  opts.picker = opts.picker or {}
  opts.picker.sources = opts.picker.sources or {}
  opts.picker.sources.explorer = opts.picker.sources.explorer or {}
  opts.picker.sources.explorer.config = M.config
end

return M
