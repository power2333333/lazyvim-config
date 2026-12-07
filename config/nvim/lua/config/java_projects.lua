-- Explicit source roots for plain Java projects, including newly added packages.
local M = { policy = 2 }
local paths_cache, signatures, timers = {}, {}, {}
local queue
local build_markers = { "pom.xml", "build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts", "build.xml", ".project", ".classpath" }
local ignored = { bin = true, out = true, build = true, target = true, node_modules = true }

local function normal(path)
  return path and vim.fs.normalize(path):gsub("/+$", ""):lower() or ""
end

local function header(text)
  text = text:gsub("^\239\187\191", ""):gsub("/%*.-%*/", ""):gsub("//[^\n]*", "")
  local package = text:match("^%s*package%s+([%w_.$\128-\255%s]+)%s*;")
  return {
    package = package and package:gsub("%s", ""),
    pending = not package and (text:match("^%s*package%s") ~= nil or text:match("^%s*package$") ~= nil),
    has_type = text:match("%f[%w]class%s+[%w_$\128-\255]") ~= nil
      or text:match("%f[%w]interface%s+[%w_$\128-\255]") ~= nil
      or text:match("%f[%w]enum%s+[%w_$\128-\255]") ~= nil
      or text:match("%f[%w]record%s+[%w_$\128-\255]") ~= nil,
  }
end

local function source_root(directory, package)
  local root = directory
  local parts = vim.split(package, ".", { plain = true })
  for i = #parts, 1, -1 do
    if vim.fs.basename(root):lower() ~= parts[i]:lower() then
      return nil -- A real package/directory mismatch must remain a diagnostic.
    end
    root = vim.fs.dirname(root)
  end
  return root
end

local function managed(root)
  for _, marker in ipairs(build_markers) do
    if vim.uv.fs_stat(vim.fs.joinpath(root, marker)) then
      return true
    end
  end
  return false
end

function M.describe(buf)
  local file = vim.api.nvim_buf_get_name(buf)
  if file == "" then
    return { file = file, pending = true }
  end
  local directory = vim.fs.dirname(file)
  local info = header(table.concat(vim.api.nvim_buf_get_lines(buf, 0, math.min(256, vim.api.nvim_buf_line_count(buf)), false), "\n"))
  local project = vim.fs.root(file, build_markers)
  info.root = project or (info.package and source_root(directory, info.package)) or directory
  info.managed = project ~= nil
  info.file = file
  return info
end

function M.root(buf)
  return M.describe(buf).root
end

function M.source_paths(root, refresh)
  if not root or managed(root) then
    return nil -- Maven, Gradle and Eclipse own their classpaths.
  end
  local key = normal(root)
  if paths_cache[key] and not refresh then
    return vim.deepcopy(paths_cache[key])
  end
  local found, defaults, packages = { ["."] = true }, {}, {}
  local function add(directory)
    local path = normal(directory)
    if path:sub(1, #key + 1) == key .. "/" then
      found[vim.fs.normalize(directory):sub(#key + 2)] = true
    end
  end
  local function observe(directory, info)
    if info.package then
      local source = source_root(directory, info.package)
      if source then
        add(source)
        packages[#packages + 1] = { root = normal(source), directory = normal(directory) }
      end
    elseif info.has_type and not info.pending then
      defaults[normal(directory)] = directory
    end
  end
  -- Preserve independent default-package exercises inside a larger source
  -- folder. Bound discovery and skip build outputs, hidden dirs and symlinks.
  local budget = 2048
  local function scan(directory, depth)
    if depth > 6 or budget <= 0 then
      return
    end
    local ok, iterator = pcall(vim.fs.dir, directory)
    if not ok then
      return
    end
    for name, kind in iterator do
      budget = budget - 1
      if budget < 0 then
        return
      end
      local path = vim.fs.joinpath(directory, name)
      if kind == "file" and name:match("%.java$") then
        local read, lines = pcall(vim.fn.readfile, path, "", 256)
        if read then
          local info = header(table.concat(lines, "\n"))
          observe(directory, info)
        end
      elseif kind == "directory" and name:sub(1, 1) ~= "." and not ignored[name] and not managed(path) then
        scan(path, depth + 1)
      end
    end
  end
  -- Never turn opening a file at a drive root into a whole-drive scan.
  if not key:match("^%a:$") and key ~= "" then
    scan(root, 0)
  end
  -- Include unsaved package/default-package declarations without saving them.
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "java" then
      local file = vim.api.nvim_buf_get_name(buf)
      if normal(file):sub(1, #key + 1) == key .. "/" then
        local info = M.describe(buf)
        if not info.managed then
          observe(vim.fs.dirname(file), info)
        end
      end
    end
  end
  for candidate, directory in pairs(defaults) do
    local safe = true
    for _, package in ipairs(packages) do
      if candidate:sub(1, #package.root + 1) == package.root .. "/"
        and (candidate == package.directory or package.directory:sub(1, #candidate + 1) == candidate .. "/") then
        -- An accidental missing package in one file must not change the
        -- source root of its correctly packaged neighbours.
        safe = false
        break
      end
    end
    if safe then add(directory) end
  end
  local paths = vim.tbl_keys(found)
  table.sort(paths)
  paths_cache[key] = paths
  return vim.deepcopy(paths)
end

function M.prepare(config, refresh)
  local paths = M.source_paths(config.root_dir, refresh)
  if paths then
    -- Mutate this table: Neovim has already retained it as client.settings
    -- by the time before_init runs.
    config.settings = config.settings or {}
    config.settings.java = config.settings.java or {}
    config.settings.java.project = config.settings.java.project or {}
    config.settings.java.project.sourcePaths = paths
  end
end

function M.apply(client, refresh)
  local before = vim.deepcopy(vim.tbl_get(client.settings or {}, "java", "project", "sourcePaths"))
  M.prepare(client.config, refresh)
  client.settings = client.config.settings
  local after = vim.tbl_get(client.settings or {}, "java", "project", "sourcePaths")
  if after and not vim.deep_equal(before, after) then
    client:notify("workspace/didChangeConfiguration", { settings = client.settings })
    return true
  end
  return false
end

function M.refresh(buf, force)
  if not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= "" or vim.bo[buf].filetype ~= "java" then
    return
  end
  local info = M.describe(buf)
  if info.pending or not info.root then
    return
  end
  local signature = info.file .. "\n" .. info.root .. "\n" .. (info.package or "") .. tostring(info.has_type)
  local changed = force or signatures[buf] ~= signature
  signatures[buf] = signature
  local attached
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf, name = "jdtls", _uninitialized = true })) do
    if normal(client.config.root_dir) == normal(info.root) and client.config._java_source_policy == M.policy
      and client.config._java_process_policy == require("config.java").process_policy
      and not client._is_stopping and not client:is_stopped() then
      attached = client
    else
      vim.lsp.buf_detach_client(buf, client.id)
      vim.diagnostic.reset(vim.lsp.diagnostic.get_namespace(client.id), buf)
      if not next(client.attached_buffers) and not client:is_stopped() then
        -- JDTLS needs time to flush its indexes after a graceful shutdown.
        -- A one-second timeout force-kills it on Windows and shows a warning.
        client.config._java_retired_for_root = true
        client:stop(10000)
      end
    end
  end
  if attached then
    if changed and attached.initialized then M.apply(attached, true) end
  elseif vim.lsp.is_enabled("jdtls") then
    for _, client in ipairs(vim.lsp.get_clients({ name = "jdtls", _uninitialized = true })) do
      if client._is_stopping and not client.rpc.is_closing() and client.config._java_source_policy == M.policy
        and normal(client.config.root_dir) == normal(info.root) then
        queue(buf) -- Let the previous process release this workspace first.
        return
      end
    end
    local config = vim.deepcopy(vim.lsp.config.jdtls)
    config.name, config.root_dir, config.workspace_folders = "jdtls", info.root, nil
    M.prepare(config, true)
    vim.lsp.start(config, { bufnr = buf, reuse_client = config.reuse_client })
  end
end

local function cancel(buf)
  local timer = timers[buf]
  timers[buf] = nil
  if timer and not timer:is_closing() then
    timer:stop()
    timer:close()
  end
end

queue = function(buf)
  if not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].filetype ~= "java" then
    return
  end
  cancel(buf)
  timers[buf] = vim.defer_fn(function()
    timers[buf] = nil
    if vim.v.exiting == vim.NIL then M.refresh(buf) end
  end, 700)
end

function M.setup()
  for buf in pairs(timers) do cancel(buf) end
  local group = vim.api.nvim_create_augroup("local_java_source_roots", { clear = true })
  vim.api.nvim_create_autocmd({ "FileType", "BufWritePost", "BufFilePost", "InsertLeave", "TextChanged", "TextChangedI", "LspAttach" }, {
    group = group,
    callback = function(event) queue(event.buf) end,
    desc = "Re-evaluate Java source roots when packages are added or files move",
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(event)
      cancel(event.buf)
      signatures[event.buf] = nil
    end,
  })
end

function M.teardown()
  for buf in pairs(timers) do cancel(buf) end
  pcall(vim.api.nvim_del_augroup_by_name, "local_java_source_roots")
end

return M
