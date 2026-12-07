local M = { version = 2 }
local namespace = vim.api.nvim_create_namespace("LocalMultiCursorCompletion")

local function position(buf, id)
  return vim.api.nvim_buf_get_extmark_by_id(buf, namespace, id, {})
end

local function resume(positions)
  vim.b.local_vm_completion_positions = positions
  vim.cmd([[
    call b:VM_Selection.Insert.clear_hi()
    let b:VM_Selection.Insert.reupdate = v:false
    for s:vm_completion_region in b:VM_Selection.Regions
      call s:vm_completion_region.update_cursor(b:local_vm_completion_positions[s:vm_completion_region.index])
    endfor
    unlet s:vm_completion_region
    unlet b:local_vm_completion_positions
    call b:VM_Selection.Insert.start(1)
  ]])
end

local function live_item(buf, item, cursor)
  local edit = item.textEdit
  local range = edit and edit.range
  if not range or range.start.line ~= range["end"].line then
    return item
  end
  local row, col = cursor[1] - 1, cursor[2]
  local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
  local first, last = require("blink.cmp.fuzzy").get_keyword_range(
    line,
    col,
    require("blink.cmp.config").completion.keyword.range
  )
  -- A VM edit changes several lines between LSP requests. JDTLS can resolve
  -- an older item with a range behind the live word, even inside indentation.
  -- Never replay that stale interval at every cursor.
  local stale = range.start.line ~= row or range.start.character > col or range["end"].character < col
  local eats_indent = range.start.character < first
    and line:sub(range.start.character + 1, first):match("^%s+$") ~= nil
  if first < col and (stale or eats_indent) then
    item = vim.deepcopy(item)
    item.textEdit.range = {
      start = { line = row, character = first },
      ["end"] = { line = row, character = last },
    }
    -- The stale Java keyword may also include a separating space. Keep the
    -- separator already present after the live word without adding a second.
    if item.kind == vim.lsp.protocol.CompletionItemKind.Keyword and line:sub(last + 1):match("^[ \t]") then
      item.textEdit.newText = item.textEdit.newText:gsub("[ \t]+$", "")
    end
  end
  return item
end

local function apply(ctx, item, default)
  local buf = vim.api.nvim_get_current_buf()
  if
    ctx.mode ~= "default"
    or ctx.bufnr ~= buf
    or vim.b.visual_multi == nil
    or vim.fn.eval("get(b:VM_Selection.Vars, 'insert', 0)") ~= 1
    or vim.fn.eval("get(b:VM_Selection.Vars, 'single_region', 0)") == 1
    or vim.fn.eval("b:VM_Selection.Insert.replace") == 1
  then
    return default(ctx, item)
  end
  local cursor = vim.api.nvim_win_get_cursor(0)
  item = live_item(buf, item, cursor)
  local range = item.textEdit and item.textEdit.range
  if not range or range.start.line ~= cursor[1] - 1 or range["end"].line ~= range.start.line then
    return default(ctx, item)
  end
  local cursors = vim.fn.eval("map(copy(b:VM_Selection.Insert.cursors), '[v:val.l - 1, v:val._a - 1, v:val.index, v:val.active]')")
  if #cursors < 2 then
    return default(ctx, item)
  end

  local left = cursor[2] - range.start.character
  local right = range["end"].character - cursor[2]
  local targets = {}
  for _, c in ipairs(cursors) do
    local line = vim.api.nvim_buf_get_lines(buf, c[1], c[1] + 1, false)[1]
    local first, last = c[2] - left, c[2] + right
    if not line or first < 0 or last < first or last > #line then
      return default(ctx, item)
    end
    targets[#targets + 1] = { row = c[1], first = first, last = last, index = c[3], active = c[4] == true or c[4] == 1 }
  end
  for i = 2, #targets do
    if targets[i - 1].row == targets[i].row and targets[i - 1].last > targets[i].first then
      return default(ctx, item)
    end
  end

  -- Blink replaces a range, whereas VM replays only text inserted after the
  -- start of its current insert session. Isolate that replacement, replicate
  -- the actual expanded result, then give VM fresh text/cursor baselines.
  -- Extmarks keep every range aligned if completion also adds an import above.
  vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
  local active
  for _, target in ipairs(targets) do
    target.start_mark = vim.api.nvim_buf_set_extmark(buf, namespace, target.row, target.first, { right_gravity = false })
    target.end_mark = vim.api.nvim_buf_set_extmark(buf, namespace, target.row, target.last, { right_gravity = true })
    if target.active then
      active = target
    end
  end
  if not active then
    vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
    return default(ctx, item)
  end

  vim.cmd("call b:VM_Selection.Insert.auto_end()")
  local ok, err = xpcall(function()
    default(ctx, item)
    local first, last = position(buf, active.start_mark), position(buf, active.end_mark)
    local text = vim.api.nvim_buf_get_text(buf, first[1], first[2], last[1], last[2], {})
    local completed_cursor = vim.api.nvim_win_get_cursor(0)
    local row_offset = completed_cursor[1] - 1 - first[1]
    local column = completed_cursor[2] - (row_offset == 0 and first[2] or 0)
    for i = #targets, 1, -1 do
      local target = targets[i]
      if target ~= active then
        local start, finish = position(buf, target.start_mark), position(buf, target.end_mark)
        pcall(vim.cmd.undojoin)
        vim.api.nvim_buf_set_text(buf, start[1], start[2], finish[1], finish[2], text)
      end
    end
    local positions = {}
    for _, target in ipairs(targets) do
      local start = position(buf, target.start_mark)
      positions[target.index + 1] = { start[1] + row_offset + 1, column + (row_offset == 0 and start[2] or 0) + 1 }
    end
    resume(positions)
  end, debug.traceback)
  vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
  if not ok then
    -- Re-enable VM's normal tracking even when the source itself fails.
    vim.cmd("call b:VM_Selection.Insert.auto_start()")
    error(err)
  end
end

function M.setup()
  local sources = require("blink.cmp.sources.lib")
  if sources.execute == M.execute then
    return
  end
  M.original_execute = sources.execute
  M.execute = function(ctx, item, default)
    -- Provider-specific corrections (e.g. JDTLS snippet ranges) still run
    -- first; intercept only the final, UTF-8 edit passed to Blink's default.
    return M.original_execute(ctx, item, function(alternate_ctx, alternate_item)
      return apply(alternate_ctx or ctx, alternate_item or item, default)
    end)
  end
  sources.execute = M.execute
end

return M
