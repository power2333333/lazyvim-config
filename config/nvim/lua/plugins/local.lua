return {
  {
    "mason-org/mason.nvim",
    opts = { providers = { "mason.providers.client" } },
  },
  {
    "saghen/blink.cmp",
    opts = {
      fuzzy = { implementation = "lua" },
      -- Keep completion candidates; show explanatory text only on request.
      signature = { enabled = false },
      completion = {
        menu = {
          max_height = 6,
          draw = { components = { label = { width = { max = 45 } } } },
        },
        documentation = { auto_show = false },
      },
    },
  },
  {
    "folke/noice.nvim",
    opts = function(_, opts)
      opts.lsp = vim.tbl_deep_extend("force", opts.lsp or {}, {
        progress = { enabled = false },
        -- Retain Ctrl+K / gK, without opening every overload while typing.
        signature = {
          auto_open = { enabled = false },
          opts = { size = { max_height = 6, max_width = 72 } },
        },
        hover = {
          silent = true,
          opts = { size = { max_height = 8, max_width = 72 } },
        },
      })
      -- Routine save/undo messages remain available in :Noice history.
      opts.routes = opts.routes or {}
      table.insert(opts.routes, 1, {
        filter = {
          event = "msg_show",
          any = {
            { find = "%d+L, %d+B" },
            { find = "; after #%d+" },
            { find = "; before #%d+" },
          },
        },
        opts = { skip = true },
      })
    end,
  },
  {
    "folke/snacks.nvim",
    opts = {
      scroll = { enabled = false },
      notifier = {
        -- Lower levels are kept in history, without interrupting editing.
        level = vim.log.levels.WARN,
        timeout = 2500,
        width = { min = 24, max = 60 },
        height = { min = 1, max = 4 },
      },
    },
  },
  {
    "neovim/nvim-lspconfig",
    opts = {
      -- Hide parameter names and inferred types inside code in every language.
      inlay_hints = { enabled = false },
      diagnostics = {
        -- Keep error/warning text, signs and underlines; hide minor inline hints.
        virtual_text = { severity = { min = vim.diagnostic.severity.WARN } },
        float = { max_width = 72, max_height = 8, border = "rounded" },
      },
    },
  },
}
