-- Markdown: markdownlint-cli2 with ~/.config/markdownlint (stock rules, no line
-- length, 4-space nested bullets, tabs as 4 spaces), and saving fixes what it can.
-- No prettier: it would re-indent nested bullets to 2 spaces.

local markdownlint_config = vim.fn.expand("~/.config/markdownlint/default.markdownlint-cli2.yaml")

return {
  {
    "stevearc/conform.nvim",
    optional = true,
    opts = function(_, opts)
      opts.formatters = opts.formatters or {}
      opts.formatters["markdownlint-cli2"] = vim.tbl_extend("force", opts.formatters["markdownlint-cli2"] or {}, {
        prepend_args = { "--config", markdownlint_config },
      })
      opts.formatters_by_ft = opts.formatters_by_ft or {}
      opts.formatters_by_ft.markdown = { "markdownlint-cli2", "markdown-toc" }
      opts.formatters_by_ft["markdown.mdx"] = { "markdownlint-cli2", "markdown-toc" }
    end,
  },
  {
    "mfussenegger/nvim-lint",
    optional = true,
    opts = function(_, opts)
      opts.linters = opts.linters or {}
      opts.linters["markdownlint-cli2"] = { prepend_args = { "--config", markdownlint_config } }
      opts.linters_by_ft = opts.linters_by_ft or {}
      opts.linters_by_ft.markdown = { "markdownlint-cli2" }
    end,
  },
}
