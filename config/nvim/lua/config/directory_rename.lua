local M = { version = 2 }
local original

local function normalize(path)
  return svim.fs.normalize(vim.fn.fnamemodify(path, ":p"))
end

local function same(left, right)
  if vim.fn.has("win32") == 1 then
    return left:lower() == right:lower()
  end
  return left == right
end

local function relocated(path, from, to)
  if same(path, from) then
    return to
  end
  if same(path:sub(1, #from + 1), from .. "/") then
    return to .. path:sub(#from + 1)
  end
end

local function forget_branch(tree, path)
  for key, node in pairs(tree.nodes) do
    if relocated(key, path, path) then
      -- Remove both indexes. A refresh alone leaves the old open nodes in
      -- memory until the async finder scans their parent directory.
      if node.parent and node.parent.children[node.name] == node then
        node.parent.children[node.name] = nil
      end
      node.open, node.expanded = false, nil
      tree.nodes[key] = nil
    end
  end
end

local function relocate_tree(tree, from, to)
  local opened = {}
  local branch = tree:node(from)
  if branch then
    tree:walk(branch, function(node)
      if node.dir and node.open then
        opened[#opened + 1] = relocated(node.path, from, to)
      end
    end, { all = true })
  end
  forget_branch(tree, from)
  -- The destination may still have cached nodes from an earlier rename.
  forget_branch(tree, to)
  for _, path in ipairs(opened) do
    tree:open(path)
  end
end

local function relocate_resume(from, to)
  local state = require("snacks.picker.resume").state.explorer
  if state then
    state.filter.cwd = relocated(state.filter.cwd, from, to) or state.filter.cwd
    if type(state.opts.cwd) == "string" then
      state.opts.cwd = relocated(state.opts.cwd, from, to) or state.opts.cwd
    end
  end
end

-- Remember every directory scope so changing the global directory cannot
-- accidentally discard a window-local directory in another tab.
local function directories()
  local ret = { { win = vim.api.nvim_get_current_win(), scope = "global", path = normalize(vim.fn.getcwd(-1, -1)) } }
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    local number = vim.api.nvim_tabpage_get_number(tab)
    local windows = vim.api.nvim_tabpage_list_wins(tab)
    if vim.fn.haslocaldir(-1, number) == 1 then
      ret[#ret + 1] = { win = windows[1], scope = "tabpage", path = normalize(vim.fn.getcwd(-1, number)) }
    end
    for _, win in ipairs(windows) do
      if vim.fn.haslocaldir(win, number) == 1 then
        ret[#ret + 1] = { win = win, scope = "window", path = normalize(vim.fn.getcwd(win, number)) }
      end
    end
  end
  return ret
end

local function restore_directories(dirs, from, to)
  for _, dir in ipairs(dirs) do
    if vim.api.nvim_win_is_valid(dir.win) then
      vim.api.nvim_win_call(dir.win, function()
        local path = to and relocated(dir.path, from, to) or nil
        -- Update explorer roots explicitly after the rename, without a
        -- temporary DirChanged event sending them to the parent folder.
        vim.cmd("noautocmd call chdir(" .. vim.fn.string(path or dir.path) .. ", " .. vim.fn.string(dir.scope) .. ")")
      end)
    end
  end
end

function M.rename(from, to)
  from, to = normalize(from), normalize(to)
  if vim.fn.isdirectory(from) ~= 1 then
    return original(from, to)
  end
  if from == to then
    return true
  end
  local function failure(message)
    Snacks.notify.error("无法重命名文件夹：" .. message, { title = "文件树" })
    return false
  end
  if vim.uv.fs_stat(to) and not same(from, to) then
    return failure("目标名称已存在：" .. to)
  end
  if relocated(to, from, to) and not same(from, to) then
    return failure("不能将文件夹移动到它自己的内部")
  end

  local dirs, buffers = directories(), {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    local target = name ~= "" and relocated(normalize(name), from, to) or nil
    if target and vim.bo[buf].buftype == "" then
      buffers[#buffers + 1] = { buf = buf, name = target }
    end
  end

  -- Windows locks the process working directory. Release that handle before
  -- renaming it (or an ancestor), then restore Vim's scopes to their new paths.
  local process_cwd = normalize(assert(vim.uv.cwd()))
  if relocated(process_cwd, from, to) then
    local changed, err = vim.uv.chdir(vim.fs.dirname(from))
    if not changed then
      return failure(tostring(err))
    end
  end
  local prepared, prepare_error = pcall(vim.fn.mkdir, vim.fs.dirname(to), "p")
  if not prepared then
    restore_directories(dirs)
    return failure(tostring(prepare_error))
  end
  -- Expanded explorer folders have Windows filesystem watches which can
  -- also keep a directory open. Release those handles before the move.
  local Watch = require("snacks.explorer.watch")
  local closing = 0
  for path, handle in pairs(Watch._watches) do
    if relocated(normalize(path), from, to) then
      Watch._watches[path] = nil
      if not handle:is_closing() then
        handle:stop()
        closing = closing + 1
        handle:close(function() closing = closing - 1 end)
      end
    end
  end
  -- On Windows, close() releases the directory handle on the next loop
  -- iteration. Process only fast events here so queued explorer finders
  -- cannot restart the old watches while the rename is in progress.
  if closing > 0 then
    vim.wait(200, function() return closing == 0 end, 1, true)
  end
  local renamed, err, code = vim.uv.fs_rename(from, to)
  -- Short-lived background processes can also hold their Windows cwd open.
  -- Give those handles a bounded chance to close; persistent failures still
  -- report the real filesystem error and restore the original directories.
  if not renamed and vim.fn.has("win32") == 1 and (code == "EPERM" or code == "EBUSY") then
    vim.wait(200, function()
      renamed, err, code = vim.uv.fs_rename(from, to)
      return renamed or (code ~= "EPERM" and code ~= "EBUSY")
    end, 10, true)
  end
  restore_directories(dirs, from, renamed and to or nil)
  if not renamed then
    vim.schedule(Watch.watch)
    return failure(tostring(err))
  end

  -- The explorer starts watches before rescanning its tree. Relocate the
  -- cache synchronously so neither that finder nor queued callbacks can
  -- start a new watch on a directory that has just disappeared.
  local Tree = require("snacks.explorer.tree")
  relocate_tree(Tree, from, to)
  relocate_resume(from, to)
  local pickers = Snacks.picker.get({ source = "explorer", tab = false })
  for _, picker in ipairs(pickers) do
    local cwd = relocated(normalize(picker:cwd()), from, to)
    if cwd then
      picker:set_cwd(cwd)
    end
  end

  -- Retain the buffers themselves, including any unsaved edits.
  for _, item in ipairs(buffers) do
    if vim.api.nvim_buf_is_valid(item.buf) then
      vim.api.nvim_buf_set_name(item.buf, item.name)
    end
  end
  Tree:refresh(vim.fs.dirname(from))
  Tree:refresh(vim.fs.dirname(to))
  for _, picker in ipairs(pickers) do
    require("snacks.explorer.actions").update(picker, { target = to, refresh = true })
  end
  vim.schedule(Watch.watch)
  return true
end

-- Repair stale nodes left in a running session by the previous handler.
-- This only rebuilds explorer state; it never renames or saves any files.
function M.refresh()
  local Tree = require("snacks.explorer.tree")
  local Watch = require("snacks.explorer.watch")
  local missing = {}
  local function is_missing(path)
    local _, _, code = vim.uv.fs_stat(path)
    return code == "ENOENT" or code == "ENOTDIR"
  end
  for path, node in pairs(Tree.nodes) do
    if node.dir and node.open and is_missing(path) then
      missing[#missing + 1] = path
    end
  end
  for _, path in ipairs(missing) do
    forget_branch(Tree, path)
  end
  for path in pairs(Watch._watches) do
    if is_missing(path) then
      Watch.stop(path)
    end
  end
  for _, picker in ipairs(Snacks.picker.get({ source = "explorer", tab = false })) do
    local cwd = picker:cwd()
    while vim.fn.isdirectory(cwd) == 0 and vim.fs.dirname(cwd) ~= cwd do
      cwd = vim.fs.dirname(cwd)
    end
    if vim.fn.isdirectory(cwd) == 1 then
      picker:set_cwd(cwd)
      Tree:refresh(cwd)
      Tree:get(cwd, function() end, picker.opts)
      require("snacks.explorer.actions").update(picker, { refresh = true, target = false })
    end
  end
  Watch.watch()
end

function M.setup()
  local rename = require("snacks.rename")
  original = original or rename._rename
  M._original = original
  rename._rename = M.rename
end

return M
