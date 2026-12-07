local M = {}
local installed = setmetatable({}, { __mode = "k" })
local kinds = vim.lsp.protocol.CompletionItemKind
local callable = {
  [kinds.Method] = true,
  [kinds.Function] = true,
  [kinds.Constructor] = true,
  [kinds.Class] = true,
  [kinds.Snippet] = true,
}
local keywords = {
  ["if"] = true,
  ["for"] = true,
  ["while"] = true,
  ["switch"] = true,
  ["catch"] = true,
  ["with"] = true,
  ["match"] = true,
}

local function signature_parameters(ctx, item)
  local ft = ctx and ctx.bufnr and vim.bo[ctx.bufnr].filetype
  for _, signature in ipairs({
    item.labelDetails and item.labelDetails.detail or "",
    item.label or "",
    item.detail or "",
  }) do
    -- TypeScript prefixes display signatures with tags such as "(method)".
    signature = signature:gsub("^%(%a+%)%s+", "")
    local args = signature:match("%b()")
    if args then
      args = vim.trim(args:sub(2, -2))
      -- Implicit receivers are not arguments the user needs to enter.
      if item.kind == kinds.Method and ft == "python" then
        args = args:gsub("^self%s*,?%s*", ""):gsub("^cls%s*,?%s*", "")
        args = args:gsub("^/%s*,?%s*", "")
      end
      return args ~= "" and args ~= "void"
    end
  end
end

local function bare_call_allowed(ctx, item)
  if not ctx or ctx.mode ~= "default" or (item.kind ~= kinds.Function and item.kind ~= kinds.Method) then
    return false
  end
  -- Leave bracket choice and JSX/template context restrictions to Blink.
  local utils = require("blink.cmp.completion.brackets.utils")
  local ft = vim.bo[ctx.bufnr].filetype
  local pair = utils.get_for_filetype(ft, item)
  local following = ctx.line:sub(ctx.cursor[2] + 1)
  return pair[1] == "("
    and pair[2] == ")"
    and utils.should_run_resolution(ctx, ft, "kind")
    and not following:match("^[%w_$\128-\255]*%s*%(")
end

local function empty_call(text, ctx, item, signature_has_parameters)
  if type(text) ~= "string" then
    return
  end
  local prefix, args, suffix = text:match("^(.-)(%b())(.*)$")
  if not prefix and signature_has_parameters ~= nil and bare_call_allowed(ctx, item) then
    prefix = text:gsub("%${0}", ""):gsub("%$0", "")
    args, suffix = "()", ""
  end
  if not prefix then
    return
  end
  -- Only a single call, optionally followed by a semicolon/final tab stop.
  -- Leave declarations, control-flow templates and multi-statement snippets alone.
  local callee = vim.trim(prefix):gsub("^new%s+", "")
  local name = callee:gsub("%b<>", "")
  local tail = suffix:gsub("%${0}", ""):gsub("%$0", "")
  if
    name == ""
    or keywords[name]
    or name:find("[%s=;{}\"'`]")
    or not name:find("[%w_$\128-\255]")
    or tail:find("[^;%s]")
    or prefix:find("[\r\n]")
  then
    return
  end
  local contents = vim.trim(args:sub(2, -2))
  local parameters = vim.trim(contents:gsub("%${0}", ""):gsub("%$0", ""))
  local has_parameters
  if parameters == "void" then
    has_parameters = false
  elseif parameters ~= "" then
    has_parameters = true
  elseif signature_has_parameters ~= nil then
    has_parameters = signature_has_parameters
  else
    -- A lone final stop is ambiguous: keep it inside on repeated transforms.
    -- Literal () with no contrary signature information is a no-argument call.
    has_parameters = contents ~= ""
  end
  return prefix .. (has_parameters and "($0)" or "()$0") .. tail
end

function M.transform_items(ctx, items)
  for index, item in ipairs(items) do
    if callable[item.kind] then
      local has_parameters = signature_parameters(ctx, item)
      local edit_text = item.textEdit and empty_call(item.textEdit.newText, ctx, item, has_parameters)
      local insert_text = empty_call(item.insertText, ctx, item, has_parameters)
      if not item.textEdit and not item.insertText then
        insert_text = empty_call(item.label, ctx, item, has_parameters)
      end
      if edit_text or insert_text then
        local corrected = vim.deepcopy(item)
        if edit_text then
          corrected.textEdit.newText = edit_text
        end
        if insert_text then
          corrected.insertText = insert_text
        end
        corrected.insertTextFormat = vim.lsp.protocol.InsertTextFormat.Snippet
        items[index] = corrected
      end
    end
  end
  return items
end

function M.setup(opts, runtime)
  local disabled = runtime and function()
    return false
  end or false
  opts.completion = opts.completion or {}
  opts.completion.list = opts.completion.list or {}
  opts.completion.list.selection = opts.completion.list.selection or {}
  opts.completion.list.selection.auto_insert = disabled
  opts.completion.ghost_text = opts.completion.ghost_text or {}
  opts.completion.ghost_text.enabled = disabled
  opts.sources = opts.sources or {}
  if not installed[opts.sources.transform_items] then
    local previous = opts.sources.transform_items
    local transform = function(ctx, items)
      if previous then
        items = previous(ctx, items)
      end
      return M.transform_items(ctx, items)
    end
    installed[transform] = true
    opts.sources.transform_items = transform
  end
end

return M
