local M = {}
local timer
local session
local pending = false
local focused = true
local group_name = "LocalMultiCursorBlink"
local hidden_cursor = "LocalMultiCursorHidden"
local clear_cursor = "LocalMultiCursorClear"

local function highlights()
  -- Neovim's TUI understands blend=100 on a guicursor group as a hidden
  -- hardware cursor. VM already draws a match at every position, including the
  -- active one, so all visible blocks can then share a single software clock.
  vim.api.nvim_set_hl(0, hidden_cursor, { blend = 100, nocombine = true })
  vim.api.nvim_set_hl(0, clear_cursor, {})
end

local function show(visible)
  if session then
    session.visible = visible
    vim.api.nvim_set_hl(0, "MultiCursor", { link = visible and "VM_Insert" or clear_cursor })
    vim.cmd.redraw()
  end
end

function M.stop()
  if timer then
    timer:stop()
    timer:close()
    timer = nil
  end
  if session then
    local previous = session
    show(true)
    session = nil
    -- Do not overwrite a cursor style that another UI has since taken over.
    if vim.o.guicursor == previous.hidden_style then
      vim.o.guicursor = previous.cursor
    end
  end
end

local function can_blink()
  local mode = vim.api.nvim_get_mode().mode:sub(1, 1)
  if not focused or (mode ~= "i" and mode ~= "R") or vim.b.visual_multi == nil then
    return false
  end
  -- Read just the count/flag inside Vim; VM's full selection dictionary also
  -- contains all original lines and function references.
  return vim.fn.eval("get(get(b:VM_Selection, 'Vars', {}), 'insert', 0)") == 1
    and vim.fn.eval("len(get(b:VM_Selection, 'Regions', []))") > 1
end

local function schedule_tick()
  local current = session
  current.generation = (current.generation or 0) + 1
  local generation = current.generation
  timer:start(500, 0, vim.schedule_wrap(function()
    if session ~= current or current.generation ~= generation then
      return
    end
    if not can_blink() or vim.api.nvim_get_current_win() ~= current.win then
      M.stop()
      return
    end
    show(not current.visible)
    schedule_tick()
  end))
end

function M.reset()
  if not can_blink() then
    M.stop()
    return
  end
  local win = vim.api.nvim_get_current_win()
  if session and session.win ~= win then
    M.stop()
  end
  if not session then
    local cursor = vim.o.guicursor
    session = { cursor = cursor, win = win, visible = true }
    vim.opt.guicursor:append("i-r:blinkon0-" .. hidden_cursor .. "/" .. hidden_cursor)
    session.hidden_style = vim.o.guicursor
    timer = assert(vim.uv.new_timer())
  end
  show(true)
  -- Typing and cursor movement restart the visible half of the cycle, just as
  -- the ordinary insert cursor does. All blocks still change phase together.
  schedule_tick()
end

local function schedule_reset()
  if pending then
    return
  end
  pending = true
  vim.schedule(function()
    pending = false
    if vim.v.exiting == vim.NIL then
      M.reset()
    end
  end)
end

function M.setup()
  M.stop()
  highlights()
  local group = vim.api.nvim_create_augroup(group_name, { clear = true })
  vim.api.nvim_create_autocmd({ "InsertEnter", "CursorMovedI", "TextChangedI", "TextChangedP", "ModeChanged" }, {
    group = group,
    callback = schedule_reset,
  })
  vim.api.nvim_create_autocmd({ "InsertLeave", "BufLeave", "WinLeave", "VimLeavePre" }, {
    group = group,
    callback = M.stop,
  })
  vim.api.nvim_create_autocmd({ "FocusLost", "VimSuspend" }, {
    group = group,
    callback = function()
      focused = false
      M.stop()
    end,
  })
  vim.api.nvim_create_autocmd({ "FocusGained", "VimResume" }, {
    group = group,
    callback = function()
      focused = true
      schedule_reset()
    end,
  })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "visual_multi_exit",
    callback = M.stop,
  })
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      highlights()
      schedule_reset()
    end,
  })
  schedule_reset()
end

return M
