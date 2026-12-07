local M = {}
local api = vim.api
local groups = {}
local initialized = false
local tabline_visible, dashboard_laststatus
local refresh_pending = false

local function eligible(buf)
  local options = vim.bo[buf]
  return options.buflisted and (options.buftype == "" or options.buftype == "terminal")
end

local function displayable(buf)
  return api.nvim_buf_is_valid(buf)
    and eligible(buf)
    and (api.nvim_buf_get_name(buf) ~= ""
      or vim.bo[buf].modified
      or (api.nvim_buf_is_loaded(buf)
        and (api.nvim_buf_line_count(buf) > 1 or api.nvim_buf_get_lines(buf, 0, 1, false)[1] ~= "")))
end

local function members(tab)
  groups[tab] = groups[tab] or {}
  return groups[tab]
end

local function remember(tab)
  local group = members(tab)
  for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
    local buf = api.nvim_win_get_buf(win)
    if api.nvim_win_get_config(win).relative == "" and eligible(buf) then
      group[buf] = true
    end
  end
end

function M.configure(options)
  options.custom_filter = function(buf)
    local group = groups[api.nvim_get_current_tabpage()]
    return group ~= nil and group[buf] == true and displayable(buf)
  end
  -- Bufferline's automatic visibility uses the global buffer count.
  options.auto_toggle_bufferline = false
  options.always_show_bufferline = false
end

local function refresh_bars()
  local dashboard = vim.bo.filetype == "snacks_dashboard"
  if dashboard then
    if vim.o.laststatus ~= 0 then
      dashboard_laststatus = vim.o.laststatus
      vim.o.laststatus = 0
    end
  elseif dashboard_laststatus ~= nil then
    if vim.o.laststatus == 0 then
      vim.o.laststatus = dashboard_laststatus
    end
    dashboard_laststatus = nil
  end

  -- Multiple groups still need their numbered selectors, even in an empty group.
  local visible = #api.nvim_list_tabpages() > 1
  if not visible and not dashboard then
    for buf in pairs(members(api.nvim_get_current_tabpage())) do
      if displayable(buf) then
        visible = true
        break
      end
    end
  end
  if tabline_visible ~= visible then
    tabline_visible = visible
    vim.o.showtabline = visible and 2 or 0
  end
  vim.cmd.redrawtabline()
end

local function queue_refresh()
  if refresh_pending then
    return
  end
  refresh_pending = true
  vim.schedule(function()
    refresh_pending = false
    if vim.v.exiting == vim.NIL then
      refresh_bars()
    end
  end)
end

local function cycle(direction)
  local tab = api.nvim_get_current_tabpage()
  remember(tab)
  local group = members(tab)
  local bufferline = require("bufferline")
  -- Read Bufferline's rendered order after a tab switch, including when the
  -- bar is hidden, so the shortcut never falls back to global :bnext.
  _G.nvim_bufferline()
  local entries = bufferline.get_elements().elements
  local current = api.nvim_get_current_buf()
  local ids, index = {}, nil
  for _, entry in ipairs(entries) do
    if group[entry.id] and vim.fn.buflisted(entry.id) == 1 then
      ids[#ids + 1] = entry.id
      if entry.id == current then
        index = #ids
      end
    end
  end
  if #ids == 0 then
    return
  end
  index = index or (direction > 0 and 0 or 1)
  local target = ids[(index - 1 + direction) % #ids + 1]
  if target ~= current then
    api.nvim_set_current_buf(target)
  end
end

local function move(target)
  local source = api.nvim_get_current_tabpage()
  local buf = api.nvim_get_current_buf()
  if not displayable(buf) or api.nvim_win_get_config(0).relative ~= "" then
    error("Select a file or terminal in a regular window first", 0)
  end

  local destination
  if target ~= "new" then
    local number = target:match("^%d+$") and tonumber(target)
    destination = number and api.nvim_list_tabpages()[number]
    if not destination or destination == source then
      error("Use :TabBufferMove with a different tab number or 'new'", 0)
    end
  end

  local source_windows = vim.tbl_filter(function(win)
    return api.nvim_win_get_buf(win) == buf
  end, api.nvim_tabpage_list_wins(source))
  if destination then
    api.nvim_set_current_tabpage(destination)
    local win = api.nvim_get_current_win()
    for _, candidate in ipairs(api.nvim_tabpage_list_wins(destination)) do
      if api.nvim_win_get_buf(candidate) == buf and api.nvim_win_get_config(candidate).relative == "" then
        win = candidate
        break
      end
    end
    -- Keep a sidebar or other utility window intact if it has focus.
    if api.nvim_win_get_buf(win) == buf then
      api.nvim_set_current_win(win)
    elseif api.nvim_win_get_config(win).relative == "" and vim.bo[api.nvim_win_get_buf(win)].buftype == "" then
      api.nvim_win_set_buf(win, buf)
    else
      vim.cmd.sbuffer(buf)
    end
  else
    vim.cmd("$tab split")
    destination = api.nvim_get_current_tabpage()
  end
  members(destination)[buf] = true

  -- Reuse the original buffer to carry its edits or live terminal job.
  -- Only detach it from the source group after the destination displays it.
  local fallback
  for _, candidate in ipairs(api.nvim_list_bufs()) do
    if candidate ~= buf and members(source)[candidate] and displayable(candidate) then
      fallback = candidate
      break
    end
  end
  for _, win in ipairs(source_windows) do
    if api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf then
      fallback = fallback or api.nvim_create_buf(true, false)
      api.nvim_win_set_buf(win, fallback)
      members(source)[fallback] = true
    end
  end
  members(source)[buf] = nil
  queue_refresh()
end

function M.setup()
  if initialized then
    return
  end
  initialized = true
  for _, tab in ipairs(api.nvim_list_tabpages()) do
    remember(tab)
  end
  local group = members(api.nvim_get_current_tabpage())
  -- An existing session cannot tell us which tab last showed a hidden buffer.
  -- Keep previously opened, unassigned buffers reachable from the active tab.
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if eligible(buf) then
      local assigned = false
      for _, tracked in pairs(groups) do
        assigned = assigned or tracked[buf] == true
      end
      if not assigned then
        group[buf] = true
      end
    end
  end

  local events = api.nvim_create_augroup("local_tab_buffers", { clear = true })
  -- WinEnter and TabEnter can still see the old buffer during :tabnew.
  api.nvim_create_autocmd({ "BufEnter", "BufWinEnter", "TabNewEntered", "TermOpen" }, {
    group = events,
    callback = function()
      remember(api.nvim_get_current_tabpage())
      queue_refresh()
    end,
  })
  api.nvim_create_autocmd("TabClosed", {
    group = events,
    callback = function()
      for tab in pairs(groups) do
        if not api.nvim_tabpage_is_valid(tab) then
          groups[tab] = nil
        end
      end
      queue_refresh()
    end,
  })
  api.nvim_create_autocmd({ "BufDelete", "BufFilePost", "BufModifiedSet", "FileType", "TabEnter", "WinEnter" }, {
    group = events,
    callback = queue_refresh,
  })
  api.nvim_create_autocmd("User", {
    group = events,
    pattern = "LazyLoad",
    callback = function(event)
      if event.data == "lualine.nvim" or event.data == "bufferline.nvim" then
        queue_refresh()
      end
    end,
  })
  queue_refresh()
  api.nvim_create_user_command("TabBufferNext", function()
    cycle(1)
  end, { desc = "Next buffer in current tab" })
  api.nvim_create_user_command("TabBufferPrevious", function()
    cycle(-1)
  end, { desc = "Previous buffer in current tab" })
  api.nvim_create_user_command("TabBufferMove", function(opts)
    move(opts.args)
  end, {
    nargs = 1,
    desc = "Move the current buffer to a tab number or a new tab",
    complete = function()
      local targets = { "new" }
      for _, tab in ipairs(api.nvim_list_tabpages()) do
        if tab ~= api.nvim_get_current_tabpage() then
          targets[#targets + 1] = tostring(api.nvim_tabpage_get_number(tab))
        end
      end
      return targets
    end,
  })
end

function M.apply()
  M.setup()
  require("lazy").load({ plugins = { "bufferline.nvim" } })
  local config = require("bufferline.config").get()
  M.configure(config.user.options)
  M.configure(config.options)
  for lhs, command in pairs({
    ["<S-h>"] = "TabBufferPrevious",
    ["<S-l>"] = "TabBufferNext",
    ["[b"] = "TabBufferPrevious",
    ["]b"] = "TabBufferNext",
  }) do
    vim.keymap.set("n", lhs, "<Cmd>" .. command .. "<CR>")
  end
  tabline_visible = nil
  refresh_bars()
end

return M
