local M = { version = 4 }
local saved = {}
local enter_description = "Visual Multi: complete or newline"

local function restore(buf, mapping)
  local opts = {}
  for _, key in ipairs({ "expr", "silent", "nowait", "noremap", "script", "replace_keycodes" }) do
    if mapping[key] ~= nil then
      opts[key] = mapping[key] == true or mapping[key] == 1
    end
  end
  opts.desc = mapping.desc
  opts.callback = mapping.callback
  vim.api.nvim_buf_set_keymap(buf, "i", mapping.lhs, mapping.rhs or "", opts)
end

function M.highlights()
  -- DiffChange has no background in this theme. Give virtual cursors their own
  -- block colour so that they also remain visible on spaces and empty lines.
  for _, name in ipairs({ "VM_Cursor", "VM_Insert", "VM_Mono" }) do
    vim.api.nvim_set_hl(0, name, { fg = "#181818", bg = "#ffdd33", ctermfg = 234, ctermbg = 221 })
  end
end

local function normalize(key)
  return vim.api.nvim_replace_termcodes(key, true, true, true)
end

function M.repair_completion(buf)
  if not package.loaded["blink.cmp"] or not package.loaded["blink.cmp.config"] then
    return
  end
  vim.api.nvim_buf_call(buf, function()
    local config = require("blink.cmp.config")
    if not config.enabled() then
      return
    end
    local apply = require("blink.cmp.keymap.apply")
    local mappings = require("blink.cmp.keymap").get_mappings(config.keymap, "default")
    local present, existing = {}, {}
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(buf, "i")) do
      present[normalize(mapping.lhs)] = true
      if mapping.desc and vim.startswith(mapping.desc, apply.DESC_PREFIX) then
        existing[#existing + 1] = mapping
      end
    end
    local missing = {}
    for key, commands in pairs(mappings) do
      if not present[normalize(key)] then
        missing[key] = commands
      end
    end
    if not next(missing) then
      return
    end
    -- Blink skips the whole buffer if even one of its maps survives. Temporarily
    -- hide those maps, rebuild only missing ones, then restore the same callbacks
    -- (including their original fallback mappings).
    for _, mapping in ipairs(existing) do
      vim.api.nvim_buf_del_keymap(buf, "i", mapping.lhs)
    end
    local ok, err = pcall(apply.keymap_to_current_buffer, missing)
    for _, mapping in ipairs(existing) do
      restore(buf, mapping)
    end
    if not ok then
      error(err)
    end
  end)
end

local function vm_mappings_enabled(buf)
  return vim.b[buf].visual_multi ~= nil and vim.g.Vm and vim.g.Vm.mappings_enabled == 1
end

local function bridge_completion(buf)
  if not vm_mappings_enabled(buf) then
    return
  end
  vim.keymap.set("i", "<CR>", function()
    local cmp = package.loaded["blink.cmp"]
    if cmp and cmp.accept() then
      return ""
    end
    return "<Plug>(VM-I-Return)"
  end, { buffer = buf, expr = true, remap = true, silent = true, desc = enter_description })
  for _, direction in ipairs({
    { "<Down>", "select_next", "<Plug>(VM-I-Down-Arrow)" },
    { "<Up>", "select_prev", "<Plug>(VM-I-Up-Arrow)" },
  }) do
    vim.keymap.set("i", direction[1], function()
      local cmp = package.loaded["blink.cmp"]
      if cmp and cmp[direction[2]]({ auto_insert = false }) then
        return ""
      end
      return direction[3]
    end, { buffer = buf, expr = true, remap = true, silent = true, desc = "Visual Multi: select completion or move" })
  end
end

function M.setup()
  local group = vim.api.nvim_create_augroup("LocalVisualMultiCompatibility", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = M.highlights })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "visual_multi_start",
    callback = function()
      local buf = vim.api.nvim_get_current_buf()
      -- Install completion maps before VM takes its snapshot, including when the
      -- user selects several words before entering insert mode for the first time.
      require("lazy").load({ plugins = { "blink.cmp" } })
      require("config.multicursor_completion").setup()
      M.repair_completion(buf)
      saved[buf] = vim.api.nvim_buf_get_keymap(buf, "i")
      M.highlights()
    end,
  })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "visual_multi_mappings",
    callback = function()
      bridge_completion(vim.api.nvim_get_current_buf())
    end,
  })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "visual_multi_exit",
    callback = function()
      local buf = vim.api.nvim_get_current_buf()
      -- VM removes its insert maps on exit, including any Lua completion maps it
      -- replaced. Restore the actual buffer-local callbacks rather than defaults.
      for _, mapping in ipairs(saved[buf] or {}) do
        restore(buf, mapping)
      end
      saved[buf] = nil
      M.repair_completion(buf)
    end,
  })
  vim.api.nvim_create_autocmd("InsertEnter", {
    group = group,
    callback = function(event)
      -- Run after Blink's own first-load InsertEnter callback.
      vim.schedule(function()
        if not vim.api.nvim_buf_is_valid(event.buf) then
          return
        end
        if vm_mappings_enabled(event.buf) then
          require("config.multicursor_completion").setup()
          bridge_completion(event.buf)
        elseif vim.b[event.buf].visual_multi == nil then
          M.repair_completion(event.buf)
        end
      end)
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(event)
      saved[event.buf] = nil
    end,
  })
  M.highlights()
  require("config.multicursor_blink").setup()
end

function M.refresh()
  M.highlights()
  if package.loaded["blink.cmp"] then
    require("config.multicursor_completion").setup()
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then
      if vm_mappings_enabled(buf) then
        bridge_completion(buf)
      elseif vim.b[buf].visual_multi == nil then
        M.repair_completion(buf)
      end
    end
  end
end

return M
