-- Previous Macchiato configuration: backups/theme-before-gruber-darker-20261101.
return {
  {
    "blazkowolf/gruber-darker.nvim",
    lazy = true,
    priority = 1000,
    opts = { italic = { strings = false, comments = false } },
  },
  {
    "catppuccin/nvim",
    name = "catppuccin",
    opts = { flavour = "macchiato" },
  },
  {
    "waytoopurple/fieldlights.nvim",
    lazy = true,
    priority = 1000,
  },
  {
    "LazyVim/LazyVim",
    opts = { colorscheme = "gruber-darker" },
  },
}
