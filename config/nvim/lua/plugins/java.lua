return {
  {
    "nvim-treesitter/nvim-treesitter",
    opts = {
      ensure_installed = { "java" },
      -- Add syntax colors without changing Java's existing fold rules.
      folds = { disable = { "java" } },
    },
  },
  {
    "saghen/blink.cmp",
    opts = function(_, opts)
      opts.completion = opts.completion or {}
      opts.completion.accept = vim.tbl_extend("force", opts.completion.accept or {}, {
        -- JDTLS resolves import edits after completion; its first request can
        -- exceed Blink's 100 ms default while Java documentation is loaded.
        resolve_timeout_ms = 2000,
      })
      opts.sources = opts.sources or {}
      opts.sources.providers = opts.sources.providers or {}
      opts.sources.providers.lsp = opts.sources.providers.lsp or {}
      require("config.java_completion").setup(opts.sources.providers.lsp)
    end,
  },
  {
    "neovim/nvim-lspconfig",
    opts = function(_, opts)
      require("config.java_projects").setup()
      opts.inlay_hints = opts.inlay_hints or {}
      opts.inlay_hints.exclude = opts.inlay_hints.exclude or {}
      if not vim.tbl_contains(opts.inlay_hints.exclude, "java") then
        table.insert(opts.inlay_hints.exclude, "java")
      end
      opts.servers = opts.servers or {}
      opts.servers.jdtls = vim.tbl_deep_extend("force", opts.servers.jdtls or {}, require("config.java").options())
    end,
  },
}
