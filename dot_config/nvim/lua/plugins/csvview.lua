-- CSV/TSV as an aligned table. <leader>uv toggles it, alongside LazyVim's other
-- UI toggles (<leader>u), so which-key shows its state; <leader>t stays free for
-- the test extra.
return {
  "hat0uma/csvview.nvim",
  ft = { "csv", "tsv" },
  opts = {
    view = {
      display_mode = "border",
    },
  },
  init = function()
    vim.api.nvim_create_autocmd("FileType", {
      pattern = { "csv", "tsv" },
      callback = function(ev)
        Snacks.toggle({
          name = "Table view",
          get = function()
            return require("csvview").is_enabled(ev.buf)
          end,
          set = function(on)
            if on ~= require("csvview").is_enabled(ev.buf) then
              require("csvview").toggle(ev.buf)
            end
          end,
        }):map("<leader>uv", { buffer = ev.buf })
      end,
    })
  end,
}
