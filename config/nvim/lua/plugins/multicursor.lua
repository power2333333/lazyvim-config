return {
  {
    "mg979/vim-visual-multi",
    branch = "master",
    lazy = false,
    config = function()
      require("config.multicursor").setup()
    end,
  },
}
