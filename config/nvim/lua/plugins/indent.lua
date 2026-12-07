return {
  {
    "folke/snacks.nvim",
    opts = {
      -- Hide all indentation guides, including the active scope marker.
      indent = { enabled = false },
    },
  },
  {
    "tpope/vim-sleuth",
    enabled = false,
  },
  {
    "nvim-treesitter/nvim-treesitter",
    opts = {
      -- Use the native C/C++, Java and YAML rules. TOML follows the previous
      -- line's indentation rather than resetting indented key/value lines.
      -- Other languages retain Treesitter indentation with the user's global
      -- four-space width; each language still supplies its own syntax rules.
      indent = { disable = { "c", "cpp", "java", "yaml", "toml" } },
    },
  },
}
