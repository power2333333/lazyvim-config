return {
  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "c", "cpp" } },
  },
  {
    "neovim/nvim-lspconfig",
    opts = function(_, opts)
      for name, options in pairs(require("config.languages").options()) do
        opts.servers[name] = vim.tbl_deep_extend("force", opts.servers[name] or {}, options)
      end
    end,
  },
}
