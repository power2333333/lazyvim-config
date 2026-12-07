local M = {}
local sources = {}
local last_source

local function directory(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then
    return
  end
  local file = vim.api.nvim_buf_get_name(buf)
  if file == "" or file:match("^%a[%w+.-]*://") then
    return
  end
  local stat = vim.uv.fs_stat(file)
  if stat and stat.type == "directory" then
    return
  end
  local parent = vim.fs.dirname(file)
  stat = parent and vim.uv.fs_stat(parent)
  if stat and stat.type == "directory" then
    return parent
  end
end

local function current_source()
  local buf = vim.api.nvim_get_current_buf()
  if directory(buf) then
    return buf
  end
  local source = vim.b[buf].file_terminal_source
  if directory(source) then
    return source
  end
end

function M.remember()
  local buf = current_source()
  if buf then
    sources[vim.api.nvim_get_current_tabpage()] = buf
    last_source = buf
  end
end

function M.source()
  local tab = vim.api.nvim_get_current_tabpage()
  local buf = current_source() or sources[tab]
  if directory(buf) then
    return buf
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
    buf = vim.api.nvim_win_get_buf(win)
    if directory(buf) then
      return buf
    end
  end
  if directory(last_source) then
    return last_source
  end
end

function M.cwd()
  return directory(M.source()) or vim.fn.getcwd()
end

function M.open(opts)
  local source, cwd = M.source(), M.cwd()
  local interactive = opts.args == ""
  local command = interactive and require("snacks.terminal").parse(vim.o.shell) or vim.fn.expandcmd(opts.args)
  -- Match :terminal's current-window/split layout, but pass cwd to the process
  -- directly so no editor, explorer or project directory needs to change.
  vim.api.nvim_cmd({
    cmd = (opts.smods.vertical or opts.smods.horizontal) and "new" or "enew",
    bang = opts.bang,
    mods = opts.smods,
  }, {})
  local buf = vim.api.nvim_get_current_buf()
  local job = vim.fn.jobstart(command, {
    term = true,
    cwd = cwd,
    on_exit = interactive and function(_, code)
      -- Like :terminal without arguments, close a shell that exits normally.
      if code == 0 then
        vim.schedule(function()
          if vim.api.nvim_buf_is_valid(buf) then
            vim.api.nvim_buf_delete(buf, { force = true })
          end
        end)
      end
    end or nil,
  })
  if job <= 0 then
    error("Unable to start terminal in " .. cwd)
  end
  vim.b[buf].file_terminal_source = source
end

function M.abbreviation(word)
  if vim.fn.getcmdtype() ~= ":" then
    return word
  end
  local command = vim.fn.getcmdline():sub(1, vim.fn.getcmdpos() - 1)
  if not vim.endswith(command, word) then
    return word
  end
  -- Parse command boundaries, so words in shell commands, searches or quoted
  -- arguments are never rewritten. Also supports :tabnew | terminal.
  while command ~= "" do
    local ok, parsed = pcall(vim.api.nvim_parse_cmd, command, {})
    if not ok then
      return word
    end
    if parsed.nextcmd == "" then
      return parsed.cmd == "terminal" and #parsed.args == 0 and "Terminal" or word
    end
    command = parsed.nextcmd
  end
  return word
end

function M.snacks(focus)
  local source, cwd = M.source(), M.cwd()
  local terminal = require("snacks.terminal")[focus and "focus" or "toggle"](nil, { cwd = cwd })
  if terminal and terminal.buf then
    vim.b[terminal.buf].file_terminal_source = source
  end
  return terminal
end

function M.setup_keymaps()
  vim.keymap.set("n", "<leader>ft", function()
    M.snacks()
  end, { desc = "Terminal (current file directory)" })
  vim.keymap.set("n", "<leader>fT", function()
    M.snacks()
  end, { desc = "Terminal (current file directory)" })
  vim.keymap.set({ "n", "t" }, "<C-/>", function()
    M.snacks(true)
  end, { desc = "Terminal (current file directory)" })
  vim.keymap.set({ "n", "t" }, "<C-_>", function()
    M.snacks(true)
  end, { desc = "which_key_ignore" })
end

function M.setup()
  local group = vim.api.nvim_create_augroup("local_terminal_file_directory", { clear = true })
  vim.api.nvim_create_autocmd({ "BufEnter", "BufLeave", "BufFilePost", "TabNew" }, {
    group = group,
    callback = M.remember,
    desc = "Remember the edited file for terminals opened in a blank tab",
  })
  vim.api.nvim_create_autocmd("TabClosed", {
    group = group,
    callback = function()
      for tab in pairs(sources) do
        if not vim.api.nvim_tabpage_is_valid(tab) then
          sources[tab] = nil
        end
      end
    end,
  })
  vim.api.nvim_create_user_command("Terminal", M.open, {
    nargs = "*",
    bang = true,
    complete = "shellcmd",
    desc = "Open a terminal in the edited file's directory",
    force = true,
  })
  for _, word in ipairs({ "te", "ter", "term", "termi", "termin", "termina", "terminal" }) do
    vim.cmd(
      "cnoreabbrev <expr> "
        .. word
        .. " luaeval(\"require('config.terminal_directory').abbreviation(_A)\", "
        .. vim.fn.string(word)
        .. ")"
    )
  end
  M.remember()
end

return M
