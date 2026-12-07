-- A small Windows runner for individual Python, Java, C and C++ entry files.
local M = { version = 4 }
local state = { buf = nil, job = nil, source = nil, running = false }
M._state = state

local function notify(message, level)
  vim.notify(message, level or vim.log.levels.INFO, { title = "Run" })
end

local function executable(name)
  local path = vim.fn.exepath(name)
  if path == "" then
    error("找不到 " .. name .. "，请先安装并加入 PATH。", 0)
  end
  return path
end

local function quote(value)
  return "'" .. tostring(value):gsub("'", "''") .. "'"
end

local function invocation(argv)
  return "& " .. table.concat(vim.tbl_map(quote, argv), " ")
end

local function utf16le(text)
  -- iconv() does not reliably expose UTF-16 NUL bytes on Windows.
  local bytes = {}
  local function unit(value)
    bytes[#bytes + 1] = string.char(value % 256, math.floor(value / 256))
  end
  for _, codepoint in ipairs(vim.fn.str2list(text, 1)) do
    if codepoint < 0x10000 then
      unit(codepoint)
    else
      codepoint = codepoint - 0x10000
      unit(0xD800 + math.floor(codepoint / 0x400))
      unit(0xDC00 + codepoint % 0x400)
    end
  end
  return table.concat(bytes)
end

-- Kept separate from the terminal so compile/run commands can be checked directly.
function M.plan(buf)
  local file = vim.api.nvim_buf_get_name(buf)
  local extension = vim.fn.fnamemodify(file, ":e"):lower()
  local name = vim.fn.fnamemodify(file, ":t:r")
  local directory = vim.fs.dirname(file)
  local output = vim.fs.joinpath(vim.fn.stdpath("cache"), "run", vim.fn.sha256(file):sub(1, 16))
  local plan = { file = file, cwd = directory, output = output }

  if extension == "py" then
    local python = vim.fn.exepath("python")
    if python ~= "" then
      plan.run = { python, "-u", file }
    elseif vim.fn.executable("py") == 1 then
      plan.run = { executable("py"), "-3", "-u", file }
    else
      plan.run = { executable("python3"), "-u", file }
    end
  elseif extension == "c" or extension == "cpp" or extension == "cc" or extension == "cxx" then
    local cpp = extension ~= "c"
    local binary = vim.fs.joinpath(output, name .. ".exe")
    plan.compile = {
      executable(cpp and "g++" or "gcc"),
      cpp and "-std=c++17" or "-std=c17",
      "-Wall",
      "-Wextra",
      "-g",
      file,
      "-o",
      binary,
    }
    plan.run = { binary }
  elseif extension == "java" then
    local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
    -- A package declaration may follow a license header or line comments.
    text = text:gsub("^\239\187\191", ""):gsub("/%*.-%*/", ""):gsub("//[^\n]*", "")
    local package = text:match("^%s*package%s+([%w_.$%s]+)%s*;")
    package = package and package:gsub("%s", "")
    local root = directory
    if package then
      local segments = vim.split(package, ".", { plain = true })
      for i = #segments, 1, -1 do
        if vim.fs.basename(root):lower() ~= segments[i]:lower() then
          error("Java 的 package 与文件夹结构不一致，请把文件放入对应的包目录。", 0)
        end
        root = vim.fs.dirname(root)
      end
    end
    plan.cwd = root
    plan.compile = {
      executable("javac"),
      "-J-Dstdout.encoding=UTF-8",
      "-J-Dstderr.encoding=UTF-8",
      "-encoding",
      "UTF-8",
      "-d",
      output,
      "-classpath",
      output,
      "-sourcepath",
      root,
      file,
    }
    -- Compile the small entry file's companion classes as well. This also
    -- avoids depending on javac's implicit discovery of sibling source files.
    local siblings = {}
    for sibling, kind in vim.fs.dir(directory) do
      local path = vim.fs.joinpath(directory, sibling)
      if kind == "file" and sibling:match("%.java$") and vim.fs.normalize(path) ~= vim.fs.normalize(file) then
        siblings[#siblings + 1] = path
      end
    end
    table.sort(siblings)
    vim.list_extend(plan.compile, siblings)
    plan.run = {
      executable("java"),
      "-Dfile.encoding=UTF-8",
      "-Dstdout.encoding=UTF-8",
      "-Dstderr.encoding=UTF-8",
      "-cp",
      output,
      package and (package .. "." .. name) or name,
    }
  else
    error("基础版支持 .py、.java、.c、.cpp、.cc 和 .cxx，请在程序入口文件中执行 :Run。", 0)
  end
  return plan
end

function M.command(plan)
  local lines = {
    "$ErrorActionPreference = 'Stop'",
    "$ProgressPreference = 'SilentlyContinue'",
    "$env:PYTHONUTF8 = '1'",
    "$utf8 = [System.Text.UTF8Encoding]::new($false)",
    "$OutputEncoding = $utf8",
    "try { [Console]::InputEncoding = $utf8; [Console]::OutputEncoding = $utf8 } catch {}",
    "try {",
    "Write-Host " .. quote("[Run] " .. plan.file),
  }
  if plan.compile then
    vim.list_extend(lines, {
      "Write-Host '[Run] Compiling...'",
      invocation(plan.compile),
      "$compileExit = $LASTEXITCODE",
      "if ($compileExit -ne 0) { Write-Host '[Run] Compilation failed. Program was not started.' -ForegroundColor Red; exit $compileExit }",
    })
  end
  vim.list_extend(lines, {
    "Write-Host '[Run] Running... (Ctrl+C to stop)'",
    invocation(plan.run),
    "$runExit = $LASTEXITCODE",
    "if ($null -eq $runExit) { $runExit = 0 }",
    "Write-Host ''",
    "Write-Host ('[Run] Finished. Exit code: ' + $runExit)",
    "exit $runExit",
    "} catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }",
  })
  -- EncodedCommand avoids an extra layer of Windows shell quoting, including
  -- for filenames with spaces, apostrophes, non-ASCII characters or dollar signs.
  local encoded = vim.base64.encode(utf16le(table.concat(lines, "\n")))
  return { executable("powershell.exe"), "-NoLogo", "-NoProfile", "-OutputFormat", "Text", "-EncodedCommand", encoded }
end

local function running()
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) or not vim.api.nvim_buf_is_loaded(state.buf) then
    -- A wiped terminal can outlive its exit callback in a long-running or
    -- live-reloaded session. Never try to display its stale buffer handle.
    local job = state.job
    state.buf, state.job, state.running = nil, nil, false
    if job then
      pcall(vim.fn.jobstop, job)
    end
    return false
  end
  if state.running then
    -- Also observes an exit callback retained by a live-reloaded runner.
    if vim.b[state.buf].run_exit_code ~= nil or not state.job then
      state.running = false
    else
      local ok, status = pcall(vim.fn.jobwait, { state.job }, 0)
      if ok and (status[1] >= 0 or status[1] == -3) then
        state.running = false
      end
    end
  end
  return state.running
end

local function normal_windows(tab)
  return vim.tbl_filter(function(win)
    return vim.api.nvim_win_get_config(win).relative == ""
  end, vim.api.nvim_tabpage_list_wins(tab))
end

local function show(buf, previous)
  -- Validate before creating a tab, so a missing terminal cannot leave a
  -- duplicate code page behind on every :Run.
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    error("运行终端已经关闭，请重新执行 :Run。", 0)
  end
  local windows = vim.fn.win_findbuf(previous or buf)
  local win = windows[1]
  if win then
    vim.api.nvim_set_current_win(win)
    if #normal_windows(vim.api.nvim_win_get_tabpage(win)) > 1 then
      -- Move an existing split to its own tab, preserving its running job
      -- and the original code windows in the previous tab.
      vim.cmd("wincmd T")
      win = vim.api.nvim_get_current_win()
    end
  else
    vim.cmd("tab split")
    win = vim.api.nvim_get_current_win()
  end
  if vim.api.nvim_win_get_buf(win) ~= buf then
    vim.api.nvim_win_set_buf(win, buf)
  end
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].winfixheight = false
  return win
end

local function window_layout()
  local layout = { win = vim.api.nvim_get_current_win(), tabs = {} }
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    layout.tabs[tab] = true
  end
  return layout
end

local function rollback_terminal(buf, old, source, layout, keep_buffer)
  local replacement = old and vim.api.nvim_buf_is_valid(old) and old or source
  if not keep_buffer and replacement and vim.api.nvim_buf_is_valid(replacement) then
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      pcall(vim.api.nvim_win_set_buf, win, replacement)
    end
  end
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    if not layout.tabs[tab] then
      local windows = normal_windows(tab)
      if #windows == 1 then
        local win = windows[1]
        local shown = vim.api.nvim_win_get_buf(win)
        if shown == buf or shown == source or shown == old then
          -- Close only a page created by this failed Run. Other windows and
          -- unsaved buffers remain protected by the ordinary close checks.
          pcall(vim.api.nvim_win_close, win, false)
        end
      end
    end
  end
  if not keep_buffer and vim.api.nvim_buf_is_valid(buf) then
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end
  if vim.api.nvim_win_is_valid(layout.win) then
    pcall(vim.api.nvim_set_current_win, layout.win)
  end
end

local function focus_terminal()
  local layout = window_layout()
  local ok, err = pcall(show, state.buf)
  if not ok then
    rollback_terminal(state.buf, nil, state.source, layout, true)
    notify("无法打开运行终端：" .. tostring(err), vim.log.levels.ERROR)
    return false
  end
  vim.cmd("startinsert")
  return true
end

function M.back()
  vim.cmd("stopinsert")
  local win = state.source_win
  if not win or not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_buf(win) ~= state.source then
    win = state.source and vim.fn.win_findbuf(state.source)[1]
  end
  if win then
    vim.api.nvim_set_current_win(win)
  elseif state.source and vim.api.nvim_buf_is_valid(state.source) then
    vim.cmd("tab split")
    vim.api.nvim_win_set_buf(0, state.source)
    for option, value in pairs(state.source_options or {}) do
      vim.wo[option] = value
    end
  end
  if state.source and vim.api.nvim_get_current_buf() == state.source then
    state.source_win = vim.api.nvim_get_current_win()
  end
end

-- Preserve state across live configuration updates, including an older
-- runner that did not yet expose its state table.
function M.adopt(previous)
  if previous then
    state = previous
    M._state = state
    running()
    return
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.b[buf].local_run_terminal then
      state.buf = buf
      state.source = vim.b[buf].run_source
      state.job = vim.b[buf].terminal_job_id
      state.running = state.job ~= nil and vim.b[buf].run_exit_code == nil
    end
  end
  state.source_win = state.source and vim.fn.win_findbuf(state.source)[1]
  if state.source_win then
    state.source_options = {}
    for _, option in ipairs({ "number", "relativenumber", "signcolumn", "winfixheight" }) do
      state.source_options[option] = vim.wo[state.source_win][option]
    end
  end
end

function M.fullscreen()
  if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
    focus_terminal()
  end
end

function M.run()
  if running() then
    if focus_terminal() then
      notify("程序还在运行。可先按 Ctrl+C 停止，或执行 :RunStop，然后再 :Run。", vim.log.levels.WARN)
    end
    return
  end

  local source = vim.api.nvim_get_current_buf()
  if source == state.buf then
    source = state.source
  end
  if not source or not vim.api.nvim_buf_is_valid(source) or vim.bo[source].buftype ~= "" then
    notify("请切到要运行的代码文件，再执行 :Run。", vim.log.levels.WARN)
    return
  end
  if vim.api.nvim_buf_get_name(source) == "" then
    notify("请先保存文件，并使用 .py、.java、.c 或 .cpp 等扩展名。", vim.log.levels.WARN)
    return
  end

  local ok, plan = pcall(M.plan, source)
  if not ok then
    notify(plan, vim.log.levels.ERROR)
    return
  end
  local saved, save_error = pcall(vim.api.nvim_buf_call, source, function()
    vim.cmd("silent update")
  end)
  if not saved then
    notify("保存失败，已取消运行：" .. tostring(save_error), vim.log.levels.ERROR)
    return
  end
  -- Save hooks can change Java source, so build the final plan after saving.
  local prepared, argv = pcall(function()
    plan = M.plan(source)
    if plan.compile then
      vim.fn.mkdir(plan.output, "p")
    end
    return M.command(plan)
  end)
  if not prepared then
    notify("无法准备运行命令：" .. tostring(argv), vim.log.levels.ERROR)
    return
  end
  local source_win = vim.fn.win_findbuf(source)[1]
  if source_win then
    state.source_win = source_win
    state.source_options = {}
    for _, option in ipairs({ "number", "relativenumber", "signcolumn", "winfixheight" }) do
      state.source_options[option] = vim.wo[source_win][option]
    end
  end
  local old = state.buf
  local previous = { source = state.source, job = state.job, running = state.running }
  local layout = window_layout()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].swapfile = false
  vim.b[buf].local_run_terminal = true
  local shown, show_error = pcall(show, buf, old and vim.api.nvim_buf_is_valid(old) and old or nil)
  if not shown then
    rollback_terminal(buf, old, source, layout)
    notify("无法打开运行终端：" .. tostring(show_error), vim.log.levels.ERROR)
    return
  end
  state.buf, state.source, state.job, state.running = buf, source, nil, false

  local started, job = pcall(vim.fn.jobstart, argv, {
    term = true,
    cwd = plan.cwd,
    on_exit = function(_, code)
      vim.schedule(function()
        if state.buf == buf then
          state.running = false
        end
        if vim.api.nvim_buf_is_valid(buf) then
          vim.b[buf].run_exit_code = code
        end
      end)
    end,
  })
  if not started or job <= 0 then
    state.buf, state.source, state.job, state.running = old, previous.source, previous.job, previous.running
    rollback_terminal(buf, old, source, layout)
    notify("无法启动运行终端：" .. tostring(job), vim.log.levels.ERROR)
    return
  end
  state.job = job
  state.running = true
  vim.b[buf].run_source = source
  if old and vim.api.nvim_buf_is_valid(old) then
    vim.api.nvim_buf_delete(old, { force = true })
  end
  vim.cmd("startinsert")
end

function M.stop()
  if running() then
    -- Interrupt through the pseudo-console, just like pressing Ctrl+C. This
    -- lets Python/Java/native programs and PowerShell end their console jobs.
    vim.fn.chansend(state.job, "\003")
  end
  return true
end

function M.close()
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    local tab = vim.api.nvim_win_get_tabpage(win)
    if state.source_win and vim.api.nvim_win_is_valid(state.source_win) then
      vim.api.nvim_set_current_win(state.source_win)
    end
    if #normal_windows(tab) > 1 or #vim.api.nvim_list_tabpages() > 1 then
      vim.api.nvim_win_close(win, true)
    elseif state.source and vim.api.nvim_buf_is_valid(state.source) then
      vim.api.nvim_win_set_buf(win, state.source)
      for option, value in pairs(state.source_options or {}) do
        vim.wo[win][option] = value
      end
    else
      vim.api.nvim_win_call(win, function()
        vim.cmd("enew")
      end)
    end
  end
  -- Keep the unlisted output buffer hidden until the next Run replaces it.
  -- Deleting a Windows terminal during shutdown can make Neovim exit.
  M.stop()
  vim.bo[buf].buflisted = false
end

function M.setup()
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = vim.api.nvim_create_augroup("local_run_terminal_state", { clear = true }),
    callback = function(event)
      if event.buf == state.buf then
        state.buf, state.job, state.running = nil, nil, false
      end
    end,
    desc = "Forget Run terminals when their buffers are removed",
  })
  vim.api.nvim_create_user_command(
    "Run",
    M.run,
    { desc = "Save, compile and run the current entry file", force = true }
  )
  vim.api.nvim_create_user_command("RunStop", M.stop, { desc = "Stop the Run terminal's program", force = true })
  vim.api.nvim_create_user_command("RunClose", M.close, { desc = "Stop and close only the Run terminal", force = true })
  vim.api.nvim_create_user_command(
    "RunBack",
    M.back,
    { desc = "Return to code without stopping the program", force = true }
  )
  -- Expand only a standalone :run, leaving search text and longer commands alone.
  vim.cmd([[cnoreabbrev <expr> run getcmdtype() ==# ':' && getcmdline() ==# 'run' ? 'Run' : 'run']])
end

return M
