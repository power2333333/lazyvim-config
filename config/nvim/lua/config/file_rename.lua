local M = {}
local original

function M.rename_file(opts)
  opts = opts or {}
  if opts.to then
    return original(opts)
  end

  local from = svim.fs.normalize(vim.fn.fnamemodify(opts.from or opts.file or vim.api.nvim_buf_get_name(0), ":p"))
  local root = svim.fs.normalize(vim.fn.getcwd(0))
  -- Drive roots already end in a slash. Count the actual prefix rather than
  -- assuming one more separator, which drops the first letter at E:/ etc.
  local prefix = root:gsub("/+$", "") .. "/"
  local path_prefix = from:sub(1, #prefix)
  local inside = vim.fn.has("win32") == 1 and path_prefix:lower() == prefix:lower() or path_prefix == prefix
  if not inside then
    prefix = svim.fs.normalize(vim.fs.dirname(from)):gsub("/+$", "") .. "/"
  end
  local relative = from:sub(#prefix + 1)

  vim.ui.input({
    prompt = "New File Name: ",
    default = relative,
    completion = "file",
  }, function(value)
    if not value or value == "" or value == relative then
      return
    end
    -- Keep Snacks' existing rename, buffer updates and LSP notifications.
    original(vim.tbl_extend("force", opts, { from = from, to = svim.fs.normalize(prefix .. value) }))
  end)
end

function M.setup()
  local rename = require("snacks.rename")
  original = original or rename.rename_file
  rename.rename_file = M.rename_file
end

return M
