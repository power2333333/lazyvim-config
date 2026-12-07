return {
  {
    "akinsho/bufferline.nvim",
    init = function()
      require("config.tab_buffers").setup()
    end,
    opts = function(_, opts)
      require("config.tab_buffers").configure(opts.options)
      opts.highlights = opts.highlights or {}
      -- Diagnostic severity can override the file name's normal highlight.
      for _, name in ipairs({
        "tab",
        "background",
        "buffer_visible",
        "close_button",
        "close_button_visible",
        "duplicate",
        "duplicate_visible",
        "error",
        "error_visible",
        "warning",
        "warning_visible",
        "info",
        "info_visible",
        "hint",
        "hint_visible",
      }) do
        opts.highlights[name] = vim.tbl_extend("force", opts.highlights[name] or {}, { fg = "#909090" })
      end
    end,
    keys = {
      { "<S-h>", "<Cmd>TabBufferPrevious<CR>", desc = "Previous buffer in current tab" },
      { "<S-l>", "<Cmd>TabBufferNext<CR>", desc = "Next buffer in current tab" },
      { "[b", "<Cmd>TabBufferPrevious<CR>", desc = "Previous buffer in current tab" },
      { "]b", "<Cmd>TabBufferNext<CR>", desc = "Next buffer in current tab" },
    },
  },
}
