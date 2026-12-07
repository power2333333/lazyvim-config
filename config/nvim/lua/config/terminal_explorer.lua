local M = {}

-- Resizing a Windows terminal can leave PowerShell's pending input at its old
-- coordinates. Keep every visible terminal at its original size while browsing.
function M.layout(layout)
  local terminal = false
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].buftype == "terminal" then
      terminal = true
      break
    end
  end
  local box = layout.layout
  if not terminal or not box or (box.position ~= "left" and box.position ~= "right") then
    return layout
  end

  local top = (vim.o.showtabline == 2 or (vim.o.showtabline == 1 and #vim.api.nvim_list_tabpages() > 1)) and 1 or 0
  local bottom = vim.o.cmdheight + (vim.o.laststatus > 0 and 1 or 0)
  local width = math.min(box.width or 40, vim.o.columns)
  box.col = box.position == "right" and vim.o.columns - width or 0
  box.position = "float"
  box.relative = "editor"
  box.row = top
  box.width, box.min_width = width, width
  box.height = math.max(3, vim.o.lines - top - bottom)
  box.backdrop = false
  return layout
end

function M.setup(opts)
  opts.picker = vim.tbl_deep_extend("force", opts.picker or {}, {
    sources = {
      explorer = {
        -- Returning from the explorer should also work for terminal buffers.
        main = { file = false },
        layout = { config = M.layout },
      },
    },
  })
end

return M
