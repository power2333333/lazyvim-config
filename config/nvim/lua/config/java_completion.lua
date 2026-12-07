local M = { version = 2 }
local installed = setmetatable({}, { __mode = "k" })

-- Limit the workaround to Java's print abbreviations. Auto-import edits and
-- completions from other languages keep their original ranges and callbacks.
local aliases = { sout = true, sysout = true, soutm = true, serr = true, syserr = true }

local function abbreviation(item, line, col)
  local client = item.client_id and vim.lsp.get_client_by_id(item.client_id)
  local text = item.textEdit and item.textEdit.newText or item.insertText
  if
    not client
    or client.name ~= "jdtls"
    or item.kind ~= vim.lsp.protocol.CompletionItemKind.Snippet
    or type(text) ~= "string"
    or not text:match("^System%.[oe][ur][tr]%.print")
  then
    return
  end
  local start, query = line:sub(1, col):match("()([%w_$]+)$")
  if not start then
    return
  end
  local label = item.label:lower()
  local matches = aliases[label] and vim.startswith(label, query:lower())
  -- JDTLS also offers the same template under its expanded method name.
  if not matches and label:match("^system%.[oe][ur][tr]%.print") then
    for alias in pairs(aliases) do
      if vim.startswith(alias, query:lower()) then
        matches = true
        break
      end
    end
  end
  if matches then
    return start - 1
  end
end

function M.transform_items(ctx, items)
  if vim.bo[ctx.bufnr].filetype ~= "java" then
    return items
  end
  for _, item in ipairs(items) do
    local start = abbreviation(item, ctx.line, ctx.cursor[2])
    if start and item.textEdit then
      local client = vim.lsp.get_client_by_id(item.client_id)
      local edit = vim.deepcopy(item.textEdit)
      for _, key in ipairs({ "range", "insert", "replace" }) do
        local range = edit[key]
        if range and range.start.line == ctx.cursor[1] - 1 and range["end"].line == range.start.line then
          local server_start = vim.str_byteindex(ctx.line, client.offset_encoding, range.start.character, false)
          if server_start >= start and server_start <= ctx.cursor[2] then
            range.start.character = vim.str_utfindex(ctx.line, client.offset_encoding, start, false)
          end
        end
      end
      item.textEdit = edit
    end
  end
  return items
end

-- Blink has already resolved the item and converted its edit to UTF-8 here.
-- Read the live buffer instead of the request-time context: resolve may have
-- returned an empty range or a range for a previous line after further edits.
function M.prepare_item(ctx, item)
  if ctx.mode ~= "default" or ctx.bufnr ~= vim.api.nvim_get_current_buf() or vim.bo[ctx.bufnr].filetype ~= "java" then
    return item
  end
  local cursor = vim.api.nvim_win_get_cursor(0)
  local line = vim.api.nvim_get_current_line()
  local start = abbreviation(item, line, cursor[2])
  if not start or not item.textEdit then
    return item
  end
  item = vim.deepcopy(item)
  local finish = cursor[2]
  local suffix = line:sub(finish + 1):match("^[%w_$]+")
  if suffix and item.label:lower() == line:sub(start + 1, finish):lower() .. suffix:lower() then
    finish = finish + #suffix
  end
  item.textEdit = {
    newText = item.textEdit.newText,
    range = {
      start = { line = cursor[1] - 1, character = start },
      ["end"] = { line = cursor[1] - 1, character = finish },
    },
  }
  return item
end

local function wrap_execute(previous)
  local execute = function(source, ctx, item, callback, default)
    local corrected = require("config.java_completion").prepare_item(ctx, item)
    local apply = function(alternate_ctx, alternate_item)
      local context = alternate_ctx or ctx
      return default(context, require("config.java_completion").prepare_item(context, alternate_item or corrected))
    end
    return previous(source, ctx, corrected, callback, apply)
  end
  installed[execute] = true
  return execute
end

function M.setup(provider)
  if not (provider.transform_items and installed[provider.transform_items]) then
    local previous = provider.transform_items
    local transform = function(ctx, items)
      if previous then
        items = previous(ctx, items)
      end
      return require("config.java_completion").transform_items(ctx, items)
    end
    installed[transform] = true
    provider.transform_items = transform
  end
  provider.override = provider.override or {}
  if not (provider.override.execute and installed[provider.override.execute]) then
    provider.override.execute = wrap_execute(provider.override.execute or function(source, ctx, item, callback, default)
      return source:execute(ctx, item, callback, default)
    end)
  end
end

-- Existing provider instances capture their override table at construction.
-- Install on the live instance too, so the helper works without restarting.
function M.setup_runtime(provider)
  M.setup(provider.config)
  if not installed[provider.module.execute] then
    provider.module.execute = wrap_execute(provider.module.execute)
  end
end

return M
