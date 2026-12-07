local M = {}

local function apply(buf)
  if vim.api.nvim_buf_is_loaded(buf) then
    -- r continues comments on Enter; o continues them with normal-mode o/O.
    -- Leave indentation, comment toggling and manual formatting unchanged.
    vim.bo[buf].formatoptions = vim.bo[buf].formatoptions:gsub("[ro]", "")
  end
end

function M.setup()
  vim.opt_global.formatoptions:remove({ "r", "o" })
  vim.api.nvim_create_autocmd({ "FileType", "BufEnter" }, {
    group = vim.api.nvim_create_augroup("local_plain_comment_newlines", { clear = true }),
    callback = function(event)
      apply(event.buf)
    end,
    desc = "Start new lines without automatically inserting comment leaders",
  })
  -- VeryLazy or a live reload can happen after filetype plugins added r/o.
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    apply(buf)
  end
end

return M
