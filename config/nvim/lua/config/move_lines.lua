local M = {}

local function keys(direction)
  local first = math.min(vim.fn.line("v"), vim.fn.line("."))
  local last = math.max(vim.fn.line("v"), vim.fn.line("."))
  local count = vim.v.count1
  local target = direction > 0 and math.min(last + count, vim.api.nvim_buf_line_count(0))
    or math.max(first - count - 1, 0)
  if direction > 0 and target == last or direction < 0 and target == first - 1 then
    return ""
  end
  -- Leave Visual mode to commit the selection marks, then use <Cmd> so moving
  -- lines does not depend on command-line UI or on ':' mappings. Reselect the
  -- moved lines, reindent them using the current filetype, and keep them
  -- selected so repeated Alt-J/K presses move the same block.
  return ("<Esc><Cmd>silent keepjumps %d,%dmove %d<CR>gv=gv"):format(first, last, target)
end

local function install(buf)
  for _, entry in ipairs({
    { "<A-j>", 1, "Move selected lines down and reindent" },
    { "<A-k>", -1, "Move selected lines up and reindent" },
  }) do
    vim.keymap.set("x", entry[1], function()
      return keys(entry[2])
    end, { expr = true, silent = true, buffer = buf, desc = entry[3] })
  end
end

function M.setup()
  install(nil)
  -- Windows terminals send Alt-letter chords as escape-prefixed sequences.
  -- Allow an extra 50 ms for a split sequence without extending mapping waits.
  if vim.fn.has("win32") == 1 and vim.o.ttimeout and vim.o.ttimeoutlen >= 0 and vim.o.ttimeoutlen < 100 then
    vim.o.ttimeoutlen = 100
  end
end

function M.refresh()
  M.setup()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then
      local local_mapping = false
      for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(buf, "x")) do
        if mapping.lhs == "<M-j>" or mapping.lhs == "<M-k>" or mapping.lhs == "<A-j>" or mapping.lhs == "<A-k>" then
          local_mapping = true
          break
        end
      end
      if local_mapping then
        install(buf)
      end
    end
  end
end

return M
