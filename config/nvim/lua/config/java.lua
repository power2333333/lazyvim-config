-- Java completion and imports through Eclipse JDT Language Server.
-- Uses Neovim's existing LSP client and blink.cmp; no extra editing plugin.
local M = { process_policy = 1 }
local java_runtime

function M.use_syntax_highlighting(client)
  -- Keep Java's existing syntax colors as the single source of coloring.
  -- Semantic tokens can otherwise leave partial, stale colors after edits.
  vim.lsp.semantic_tokens.enable(false, { client_id = client.id })
end

function M.root(buf)
  return require("config.java_projects").root(buf)
end

function M.publish_diagnostics(err, params, ctx, config)
  local client = vim.lsp.get_client_by_id(ctx.client_id)
  if not client or client:is_stopped() then
    return
  end
  if params and params.uri then
    local buf = vim.fn.bufnr(vim.uri_to_fname(params.uri))
    if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
      -- A detached server can still send a final queued diagnostic. It must
      -- not paint over the buffer now owned by the new source-root client.
      if vim.bo[buf].filetype == "java" and not client.attached_buffers[buf] then
        return
      end
      local version = vim.lsp.util.buf_versions[buf]
      if type(params.version) == "number" and type(version) == "number" and params.version < version then
        return
      end
    end
  end
  return vim.lsp.diagnostic.on_publish_diagnostics(err, params, ctx, config)
end

function M.clear_stale_diagnostics()
  for namespace, info in pairs(vim.diagnostic.get_namespaces()) do
    local id = info.name:match("^nvim%.lsp%.jdtls%.(%d+)")
    if id then
      local client = vim.lsp.get_client_by_id(tonumber(id))
      if not client or client:is_stopped() then
        vim.diagnostic.reset(namespace)
      else
        for _, diagnostic in ipairs(vim.diagnostic.get(nil, { namespace = namespace })) do
          if not client.attached_buffers[diagnostic.bufnr] then
            vim.diagnostic.reset(namespace, diagnostic.bufnr)
          end
        end
      end
    end
  end
end

local function copy_config(source, target)
  vim.fn.mkdir(target, "p")
  for name, kind in vim.fs.dir(source) do
    local from, to = vim.fs.joinpath(source, name), vim.fs.joinpath(target, name)
    if kind == "directory" then
      copy_config(from, to)
    elseif kind == "file" and not vim.uv.fs_stat(to) then
      assert(vim.uv.fs_copyfile(from, to))
    end
  end
end

function M.java_executable()
  if java_runtime then
    return java_runtime
  end
  local java = vim.fn.exepath("java")
  assert(java ~= "", "Java is missing from PATH")
  if vim.fn.has("win32") == 1 then
    -- Oracle's javapath/java.exe is a shim that launches another process.
    -- Own the actual JVM so shutdown and process exit reach the LSP client.
    local details = vim.system({ java, "-XshowSettings:properties", "-version" }, { text = true }):wait(3000)
    local home = ((details.stderr or "") .. "\n" .. (details.stdout or "")):match("java%.home%s*=%s*([^\r\n]+)")
    local executable = home and vim.fs.joinpath(vim.trim(home), "bin", "java.exe")
    if details.code == 0 and executable and vim.fn.executable(executable) == 1 then
      java = executable
    end
  end
  java_runtime = java
  return java
end

local function server_directory()
  local installation = vim.fs.dirname(vim.fs.dirname(vim.fn.stdpath("config")))
  return vim.fs.joinpath(installation, "tools", "jdtls", "1.63.0")
end

local function server_launcher(server)
  local pattern = vim.fn.escape(server, "*?[{") .. "/plugins/org.eclipse.equinox.launcher_*.jar"
  return vim.fn.glob(pattern, false, true)[1]
end

function M.command(root)
  local server = server_directory()
  local launcher = server_launcher(server)
  assert(launcher, "Java language server is missing: " .. server)
  local java = M.java_executable()
  -- Isolate the new explicit-root policy from old inferred JDTLS classpaths.
  -- Keep the old cache intact so an existing server is never modified on disk.
  local key = vim.fn.sha256(vim.fs.normalize(root):lower() .. "\nsource-roots-v2"):sub(1, 16)
  local cache = vim.fs.joinpath(vim.fn.stdpath("cache"), "jdtls", "1.63.0", key)
  local config = vim.fs.joinpath(cache, "config")
  copy_config(vim.fs.joinpath(server, "config_win"), config)
  vim.fn.mkdir(vim.fs.joinpath(cache, "workspace"), "p")
  return {
    java,
    "-Declipse.application=org.eclipse.jdt.ls.core.id1",
    "-Dosgi.bundles.defaultStartLevel=4",
    "-Declipse.product=org.eclipse.jdt.ls.core.product",
    "-Dlog.level=WARNING",
    "-Dfile.encoding=UTF-8",
    "-Xms128m",
    "-Xmx1G",
    "--add-modules=ALL-SYSTEM",
    "--enable-native-access=ALL-UNNAMED",
    "--add-opens",
    "java.base/java.util=ALL-UNNAMED",
    "--add-opens",
    "java.base/java.lang=ALL-UNNAMED",
    "-jar",
    launcher,
    "-configuration",
    config,
    "-data",
    vim.fs.joinpath(cache, "workspace"),
  }
end

function M.options()
  local server = server_directory()
  return {
    enabled = vim.fn.executable("java") == 1
      and vim.fn.filereadable(vim.fs.joinpath(server, "config_win", "config.ini")) == 1
      and server_launcher(server) ~= nil,
    -- Installed alongside this portable LazyVim configuration.
    mason = false,
    filetypes = { "java" },
    exit_timeout = 10000,
    _java_source_policy = require("config.java_projects").policy,
    _java_process_policy = M.process_policy,
    handlers = {
      ["textDocument/publishDiagnostics"] = M.publish_diagnostics,
    },
    before_init = function(params, config)
      require("config.java_projects").prepare(config, true)
      params.initializationOptions = vim.tbl_extend("force", params.initializationOptions or {}, { settings = config.settings })
    end,
    reuse_client = function(client, config)
      local function normal(path)
        return path and vim.fs.normalize(path):gsub("/+$", ""):lower()
      end
      return client.name == "jdtls" and not client:is_stopped() and not client._is_stopping
        and client.config._java_source_policy == require("config.java_projects").policy
        and client.config._java_process_policy == M.process_policy
        and normal(client.config.root_dir) == normal(config.root_dir)
    end,
    on_attach = M.use_syntax_highlighting,
    on_init = function(client)
      require("config.java_projects").apply(client, true)
    end,
    on_exit = function(_, _, id)
      vim.schedule(function()
        vim.diagnostic.reset(vim.lsp.diagnostic.get_namespace(id))
      end)
    end,
    root_dir = function(buf, on_dir)
      on_dir(M.root(buf))
    end,
    cmd = function(dispatchers, config)
      local on_exit = dispatchers.on_exit
      local transport_handlers = vim.tbl_extend("force", dispatchers, {
        on_exit = function(code, signal)
          -- On Windows an intentional termination reports 1/SIGTERM. This
          -- client has already been replaced, so that is not a server crash.
          -- Keep the real status in the log; unexpected exits pass through.
          if config._java_retired_for_root and signal == 15 and (code == 0 or code == 1) then
            vim.lsp.log.info("JDTLS retired after a source-root change", code, signal)
            on_exit(0, 0)
          else
            on_exit(code, signal)
          end
        end,
      })
      local command = M.command(config.root_dir)
      -- A Windows process locks its cwd for its entire lifetime. JDTLS gets
      -- the project through rootUri/workspaceFolders, so run the JVM beside
      -- its private cache instead of locking a renameable source directory.
      local process_cwd = vim.fs.dirname(command[#command])
      config._java_spawn_cwd = process_cwd
      return vim.lsp.rpc.start(command, transport_handlers, {
        cwd = process_cwd,
        env = config.cmd_env,
        detached = config.detached,
      })
    end,
    settings = {
      java = {
        completion = {
          enabled = true,
          importOrder = { "java", "javax", "org", "com" },
        },
        -- Keep the user's current save/formatting behavior.
        saveActions = { organizeImports = false },
        signatureHelp = { enabled = true },
        -- Parameter-name overlays have appeared on stale lines after edits.
        inlayHints = { parameterNames = { enabled = "none" } },
        configuration = { updateBuildConfiguration = "interactive" },
        autobuild = { enabled = true },
      },
    },
  }
end

function M.enable()
  local options = M.options()
  if not options.enabled then
    return
  end
  require("config.java_projects").setup()
  options.mason = nil
  options.enabled = nil
  options.capabilities = require("blink.cmp").get_lsp_capabilities()
  vim.lsp.config("jdtls", options)
  -- A hot reload must also protect clients that were started by the old
  -- configuration, including the one about to be retired.
  for _, client in ipairs(vim.lsp.get_clients({ name = "jdtls", _uninitialized = true })) do
    client.handlers["textDocument/publishDiagnostics"] = M.publish_diagnostics
    client.exit_timeout = options.exit_timeout
    if client.config._java_process_policy ~= M.process_policy then
      -- Retire the entire legacy process before refreshing individual
      -- buffers. Otherwise its other buffers keep it alive while a new
      -- JVM tries to open the same private JDTLS workspace.
      for buf in pairs(vim.deepcopy(client.attached_buffers)) do
        vim.lsp.buf_detach_client(buf, client.id)
        vim.diagnostic.reset(vim.lsp.diagnostic.get_namespace(client.id), buf)
      end
      client.config._java_retired_for_root = true
      client:stop(10000)
    end
  end
  M.clear_stale_diagnostics()
  vim.lsp.enable("jdtls")
end

return M
