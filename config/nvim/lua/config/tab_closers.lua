local M = {}
local right = vim.api.nvim_replace_termcodes("<Right>", true, false, true)
local closers = {}
for _, char in ipairs({
  ")",
  "]",
  "}",
  ";",
  '"',
  "'",
  "`",
  "）",
  "］",
  "｝",
  "；",
  "】",
  "》",
  "〉",
  "」",
  "』",
  "”",
  "’",
}) do
  closers[char] = true
end

function M.keys()
  if vim.api.nvim_get_mode().mode:sub(1, 1) ~= "i" then
    return
  end
  local line = vim.api.nvim_get_current_line()
  local col = vim.api.nvim_win_get_cursor(0)[2]
  local before = line:sub(1, col)
  local whitespace = line:sub(col + 1):match("^[ \t]+")
  if whitespace and not before:find("[^ \t]") then
    -- Reuse indentation already to the right instead of inserting another
    -- level before it. Keep Tab's usual four-column stops and preserve text.
    local visual = vim.fn.strdisplaywidth(before)
    local width = vim.fn.shiftwidth()
    local target = visual + width - visual % width
    local count = 0
    for char in whitespace:gmatch(".") do
      count = count + 1
      visual = char == "\t" and (visual + vim.bo.tabstop - visual % vim.bo.tabstop) or visual + 1
      if visual >= target then
        break
      end
    end
    return right:rep(count)
  end
  local count = 0
  -- Work in characters for cursor movement, and bytes for Neovim's column API.
  for char in line:sub(col + 1):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if not closers[char] then
      break
    end
    if char == '"' or char == "'" or char == "`" then
      local escapes = line:sub(1, col):match("\\+$") or ""
      if #escapes % 2 == 1 then
        break
      end
    end
    count = count + 1
    col = col + #char
  end
  if count > 0 then
    -- Native cursor keys also preserve insert mode, snippet tracking and repeat.
    return right:rep(count)
  end
end

function M.setup()
  vim.keymap.set("i", "<Tab>", function()
    return M.keys() or "\t"
  end, { expr = true, replace_keycodes = false, desc = "Skip existing indentation or consecutive closing punctuation" })
end

function M.configure_completion(opts)
  opts.keymap = opts.keymap or {}
  local commands = opts.keymap["<Tab>"]
  if not commands then
    -- Keep LazyVim's usual snippet/AI actions and ordinary indentation fallback.
    commands = { LazyVim.cmp.map({ "snippet_forward", "ai_nes", "ai_accept" }), "fallback" }
    if opts.keymap.preset == "super-tab" then
      table.insert(commands, 1, require("blink.cmp.keymap.presets").get("super-tab")["<Tab>"][1])
    end
  end
  if not vim.tbl_contains(commands, M.keys) then
    table.insert(commands, 1, M.keys)
  end
  opts.keymap["<Tab>"] = commands
end

return M
