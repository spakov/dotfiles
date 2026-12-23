-- <leader>n is for notes (lua/notes/workspace.lua sets <leader>nd, and a machine
-- may add more), so Snacks' notification history moves off it: <leader>snh (noice)
-- or :lua Snacks.notifier.show_history().
return {
  {
    "folke/snacks.nvim",
    keys = { { "<leader>n", false } },
  },
  {
    "folke/which-key.nvim",
    optional = true,
    opts = { spec = { { "<leader>n", group = "notes" } } },
  },
}
