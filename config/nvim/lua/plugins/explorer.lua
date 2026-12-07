return {
  {
    "folke/snacks.nvim",
    opts = function(_, opts)
      require("config.explorer_sort").setup()
      require("config.file_rename").setup()
      require("config.directory_rename").setup()
      require("config.explorer_directory").setup()
      require("config.terminal_explorer").setup(opts)
      require("config.explorer_view").setup(opts)
    end,
  },
}
