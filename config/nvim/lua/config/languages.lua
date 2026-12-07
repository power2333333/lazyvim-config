-- Completion imports for Python, C/C++, JavaScript, TypeScript, React and Vue.
local M = {}
local function installation()
  return vim.fs.dirname(vim.fs.dirname(vim.fn.stdpath("config")))
end

local function modules()
  return vim.fs.joinpath(installation(), "tools", "language-servers", "node_modules")
end

local function node_command(package, executable)
  local folder = vim.fs.joinpath(modules(), package)
  local metadata_path = vim.fs.joinpath(folder, "package.json")
  local node = vim.fn.exepath("node")
  if node == "" or vim.fn.filereadable(metadata_path) == 0 then
    return
  end
  local metadata = vim.json.decode(table.concat(vim.fn.readfile(metadata_path), "\n"))
  local binary = type(metadata.bin) == "string" and metadata.bin or (metadata.bin or {})[executable]
  local entry = binary and vim.fs.joinpath(folder, binary)
  if entry and vim.fn.filereadable(entry) == 1 then
    return { node, entry, "--stdio" }
  end
end

local function root(markers)
  return function(buf, on_dir)
    local file = vim.api.nvim_buf_get_name(buf)
    on_dir(vim.fs.root(file, markers) or vim.fs.dirname(file))
  end
end

local function python_environment(_, config)
  local candidates = {
    vim.fs.joinpath(config.root_dir, ".venv", "Scripts", "python.exe"),
    vim.fs.joinpath(config.root_dir, "venv", "Scripts", "python.exe"),
  }
  if vim.env.VIRTUAL_ENV then
    candidates[#candidates + 1] = vim.fs.joinpath(vim.env.VIRTUAL_ENV, "Scripts", "python.exe")
  end
  candidates[#candidates + 1] = vim.fn.exepath("python")
  for _, executable in ipairs(candidates) do
    if executable ~= "" and vim.fn.executable(executable) == 1 then
      config.settings.python.pythonPath = executable
      return
    end
  end
end

function M.options()
  local capabilities = require("blink.cmp").get_lsp_capabilities()
  local frontend_root = root({ "tsconfig.json", "jsconfig.json", "package.json", ".git" })
  local preferences = {
    includeCompletionsForModuleExports = true,
    includeCompletionsForImportStatements = true,
    includeCompletionsWithInsertText = true,
    importModuleSpecifierPreference = "shortest",
  }
  local mingw = vim.fs.joinpath(installation(), "tools", "clangd", "mingw.json")
  local clangd = vim.fs.joinpath(installation(), "tools", "clangd", "23.1.0", "bin", "clangd.exe")
  if vim.fn.executable(clangd) == 0 then
    clangd = vim.fn.exepath("clangd")
  end
  local clangd_cmd = {
    clangd,
    "--background-index",
    "--completion-style=detailed",
    "--header-insertion=iwyu",
    "--all-scopes-completion",
  }
  local fallback = {}
  if clangd ~= "" and vim.fn.filereadable(mingw) == 1 then
    local toolchain = vim.json.decode(table.concat(vim.fn.readfile(mingw), "\n"))
    if toolchain.target and toolchain.target ~= "" then
      table.insert(fallback, "--target=" .. toolchain.target)
    end
    if toolchain.drivers and #toolchain.drivers > 0 then
      table.insert(clangd_cmd, "--query-driver=" .. table.concat(toolchain.drivers, ","))
    end
    for _, directory in ipairs(toolchain.includes or {}) do
      vim.list_extend(fallback, { "-isystem", directory })
    end
  end
  local pyright = node_command("pyright", "pyright-langserver")
  local typescript = node_command("typescript-language-server", "typescript-language-server")
  local vue = node_command("@vue/language-server", "vue-language-server")
  return {
    pyright = {
      mason = false,
      enabled = pyright ~= nil,
      cmd = pyright,
      capabilities = capabilities,
      root_dir = root({
        "pyrightconfig.json",
        "pyproject.toml",
        "setup.py",
        "setup.cfg",
        "requirements.txt",
        "Pipfile",
        ".git",
      }),
      before_init = python_environment,
      settings = {
        python = {
          analysis = {
            autoImportCompletions = true,
            autoSearchPaths = true,
            useLibraryCodeForTypes = true,
            diagnosticMode = "openFilesOnly",
          },
        },
      },
    },
    ts_ls = {
      mason = false,
      enabled = typescript ~= nil,
      cmd = typescript,
      capabilities = capabilities,
      root_dir = frontend_root,
      filetypes = { "javascript", "javascriptreact", "typescript", "typescriptreact", "vue" },
      init_options = {
        hostInfo = "neovim",
        preferences = preferences,
        tsserver = { path = vim.fs.joinpath(modules(), "typescript", "lib", "tsserver.js") },
        plugins = {
          {
            name = "@vue/typescript-plugin",
            location = vim.fs.joinpath(modules(), "@vue", "typescript-plugin"),
            languages = { "vue" },
          },
        },
      },
      settings = {
        javascript = { suggest = { autoImports = true }, preferences = preferences },
        typescript = { suggest = { autoImports = true }, preferences = preferences },
      },
    },
    vue_ls = {
      mason = false,
      enabled = vue ~= nil,
      cmd = vue,
      capabilities = capabilities,
      root_dir = frontend_root,
      init_options = { typescript = { tsdk = vim.fs.joinpath(modules(), "typescript", "lib") } },
    },
    clangd = {
      mason = false,
      capabilities = capabilities,
      -- Full updates avoid CRLF/EOF range mismatches that can desynchronize clangd.
      flags = { allow_incremental_sync = false },
      enabled = clangd ~= "",
      cmd = clangd_cmd,
      root_dir = root({ ".clangd", "compile_commands.json", "compile_flags.txt", "CMakeLists.txt", ".git" }),
      init_options = { clangdFileStatus = true, fallbackFlags = fallback },
    },
  }
end

function M.enable()
  for name, options in pairs(M.options()) do
    if options.enabled then
      options.mason = nil
      options.enabled = nil
      vim.lsp.config(name, options)
      vim.lsp.enable(name)
    end
  end
end

return M
