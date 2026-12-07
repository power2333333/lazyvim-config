local M = {}
local pending = {}

function M.apply(buf)
  if not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= "" then
    return
  end
  local opts = vim.bo[buf]
  opts.shiftwidth = 4
  opts.tabstop = 4
  opts.softtabstop = opts.filetype == "make" and 0 or 4
  opts.vartabstop = ""
  opts.varsofttabstop = ""
  -- Make recipes require a literal Tab. Other files use four-space stops.
  opts.expandtab = opts.filetype ~= "make"
end

function M.setup()
  -- A fixed user-wide policy replaces indentation inferred from old files.
  vim.g.sleuth_automatic = 0
  pcall(vim.api.nvim_del_augroup_by_name, "sleuth")
  vim.opt_global.shiftwidth = 4
  vim.opt_global.tabstop = 4
  vim.opt_global.softtabstop = 4
  vim.opt_global.vartabstop = ""
  vim.opt_global.varsofttabstop = ""
  vim.opt_global.expandtab = true
  vim.opt.smarttab = true

  local group = vim.api.nvim_create_augroup("local_global_four_space_indent", { clear = true })
  vim.api.nvim_create_autocmd({ "FileType", "BufReadPost", "BufNewFile", "BufFilePost", "BufEnter" }, {
    group = group,
    callback = function(event)
      M.apply(event.buf)
      if pending[event.buf] then
        return
      end
      pending[event.buf] = true
      -- Apply after filetype/EditorConfig callbacks that may run later in the
      -- same event. Only options change; the buffer's existing text is intact.
      vim.schedule(function()
        pending[event.buf] = nil
        M.apply(event.buf)
      end)
    end,
    desc = "Keep indentation and Tab stops at four columns in every code file",
  })
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    M.apply(buf)
  end
end

return M
