local M = {}
local ns = vim.api.nvim_create_namespace("local_selected_whitespace")
local modes = { v = "v", V = "V", ["\22"] = "\22", s = "v", S = "V", ["\19"] = "\22" }

function M.setup()
  -- Retain other listchars (e.g. tabs) but hide unselected trailing spaces.
  vim.opt_global.listchars:append({ trail = " " })
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].buftype == "" then
      vim.api.nvim_win_call(win, function()
        vim.opt_local.listchars:append({ trail = " " })
      end)
    end
  end

  vim.api.nvim_set_decoration_provider(ns, {
    on_win = function(_, win, buf, top, bottom)
      local mode = modes[vim.api.nvim_get_mode().mode]
      if not mode or win ~= vim.api.nvim_get_current_win() or vim.bo[buf].buftype ~= "" then
        return false
      end
      -- Native region calculation respects character, line and block selections,
      -- including exclusive selections and multibyte characters before spaces.
      local regions = vim.fn.getregionpos(vim.fn.getpos("v"), vim.fn.getpos("."), { type = mode })
      for _, region in ipairs(regions) do
        local first, last = region[1], region[2]
        local row = first[2] - 1
        if row >= top and row < bottom and first[3] > 0 then
          local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
          local tail = line:find("[ \t]+$")
          if tail then
            local index, finish = math.max(tail, first[3]), math.min(#line, last[3])
            while index <= finish do
              local from, to = line:find(" +", index)
              if not from or from > finish then
                break
              end
              to = math.min(to, finish)
              vim.api.nvim_buf_set_extmark(buf, ns, row, from - 1, {
                virt_text = { { string.rep("·", to - from + 1), "Whitespace" } },
                virt_text_pos = "overlay",
                hl_mode = "combine",
                ephemeral = true,
              })
              index = to + 1
            end
          end
        end
      end
      return false
    end,
  })
end

return M
