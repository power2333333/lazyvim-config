local M = { delay = 2000 }
local timers, writing, errors, disk_versions = {}, {}, {}, {}

local function disk_version(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  local stat = vim.uv.fs_stat(name)
  if stat and stat.type == "file" then
    return table.concat({ name, stat.size, stat.mtime.sec, stat.mtime.nsec }, ":")
  end
end

local function cancel(buf)
  local timer = timers[buf]
  if timer then
    timers[buf] = nil
    if not timer:is_closing() then
      timer:stop()
      timer:close()
    end
  end
end

local function eligible(buf)
  if vim.g.autosave_enabled == false or not vim.api.nvim_buf_is_loaded(buf) or writing[buf] then
    return false
  end
  local opts = vim.bo[buf]
  if opts.buftype ~= "" or not opts.modified or not opts.modifiable or opts.readonly then
    return false
  end
  -- New/unnamed files still need their first explicit :w path/to/file.
  -- Skip terminals, plugin panels, remote URLs and files removed from disk.
  local name = vim.api.nvim_buf_get_name(buf)
  return name ~= "" and not name:match("^%a[%w+.-]*://") and vim.fn.filewritable(name) == 1
end

function M.save(buf)
  cancel(buf)
  if not eligible(buf) then
    return
  end
  local version = disk_version(buf)
  if not version or (disk_versions[buf] and disk_versions[buf] ~= version) then
    -- Let the user resolve an external change, rather than opening a write
    -- confirmation prompt from a background timer or overwriting the file.
    return
  end
  writing[buf] = true
  local autoformat = vim.b[buf].autoformat
  -- Only automatic writes skip LazyVim's formatter. Keep ordinary write
  -- events so language servers still receive save notifications.
  vim.b[buf].autoformat = false
  local ok, err = pcall(vim.api.nvim_buf_call, buf, function()
    vim.cmd("silent keepalt keepjumps update")
  end)
  if vim.api.nvim_buf_is_valid(buf) then
    vim.b[buf].autoformat = autoformat
  end
  writing[buf] = nil
  if ok then
    errors[buf] = nil
    disk_versions[buf] = disk_version(buf)
  elseif errors[buf] ~= tostring(err) then
    errors[buf] = tostring(err)
    vim.schedule(function()
      vim.notify("Automatic save failed: " .. tostring(err), vim.log.levels.WARN, { title = "Auto Save" })
    end)
  end
end

local function queue(buf)
  cancel(buf)
  if eligible(buf) then
    local timer
    timer = vim.defer_fn(function()
      if timers[buf] ~= timer then
        return
      end
      timers[buf] = nil
      M.save(buf)
    end, M.delay)
    timers[buf] = timer
  end
end

function M.toggle()
  vim.g.autosave_enabled = vim.g.autosave_enabled == false
  for buf in pairs(timers) do
    cancel(buf)
  end
  if vim.g.autosave_enabled then
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      queue(buf)
    end
  end
  vim.notify("Auto Save " .. (vim.g.autosave_enabled and "enabled" or "disabled"), vim.log.levels.INFO)
end

function M.setup()
  if vim.g.autosave_enabled == nil then
    vim.g.autosave_enabled = true
  end
  for buf in pairs(timers) do
    cancel(buf)
  end
  local group = vim.api.nvim_create_augroup("local_autosave", { clear = true })
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP", "InsertLeave" }, {
    group = group,
    callback = function(event)
      queue(event.buf)
    end,
    desc = "Save existing files after two seconds without edits",
  })
  vim.api.nvim_create_autocmd("BufLeave", {
    group = group,
    nested = true,
    callback = function(event)
      M.save(event.buf)
    end,
  })
  vim.api.nvim_create_autocmd("FocusLost", {
    group = group,
    nested = true,
    callback = function()
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        M.save(buf)
      end
    end,
  })
  vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost", "BufFilePost" }, {
    group = group,
    callback = function(event)
      cancel(event.buf)
      errors[event.buf] = nil
      disk_versions[event.buf] = disk_version(event.buf)
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(event)
      cancel(event.buf)
      errors[event.buf] = nil
      disk_versions[event.buf] = nil
    end,
  })
  vim.api.nvim_create_user_command("AutoSaveToggle", M.toggle, { desc = "Toggle automatic saving", force = true })
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then
      disk_versions[buf] = disk_versions[buf] or disk_version(buf)
    end
    queue(buf)
  end
end

return M
