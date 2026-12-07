return {
  {
    "saghen/blink.cmp",
    opts = function(_, opts)
      require("config.completion_calls").setup(opts)
      require("config.tab_closers").configure_completion(opts)
    end,
  },
}
