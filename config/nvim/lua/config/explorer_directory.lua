local M = {}
local original_open

function M.open(opts)
  local picker = opts
    and type(opts.cwd) == "string"
    and opts.cwd ~= ""
    and Snacks.picker.get({ source = "explorer" })[1]
  if not picker then
    return original_open(opts)
  end
  -- Snacks handles :edit directory by calling open({ cwd = directory }).
  -- Its picker toggles an existing explorer closed and ignores that directory.
  -- Reuse the sidebar and change its root instead.
  local cwd = svim.fs.normalize(vim.fn.fnamemodify(opts.cwd, ":p"))
  -- Picker creation removes a trailing separator; set_cwd alone does not.
  -- Keep the slash on a drive root so E:/ never becomes drive-relative E:.
  if cwd ~= "/" and not cwd:match("^%a:/$") then
    cwd = cwd:gsub("/+$", "")
  end
  -- :edit issued inside the sidebar temporarily replaces its list/input
  -- buffer. Restore that buffer before Snacks deletes the directory buffer.
  for _, win in pairs(picker.layout.wins) do
    if win.win and vim.api.nvim_win_is_valid(win.win) and win.buf and vim.api.nvim_buf_is_valid(win.buf) then
      local shown = vim.api.nvim_win_get_buf(win.win)
      if shown ~= win.buf and vim.fn.isdirectory(vim.api.nvim_buf_get_name(shown)) == 1 then
        vim.api.nvim_win_set_buf(win.win, win.buf)
      end
    end
  end
  picker:set_cwd(cwd)
  picker.input:set("", "")
  picker.list:set_selected()
  require("snacks.explorer.actions").update(picker, { target = picker:cwd(), refresh = true })
  picker:focus("list")
  return picker
end

function M.setup()
  local explorer = require("snacks.explorer")
  original_open = original_open or explorer.open
  explorer.open = M.open
end

return M
