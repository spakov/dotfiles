-- bootstrap lazy.nvim, LazyVim and your plugins
require("config.lazy")

-- Reload files changed on disk by other tools, and the Notes workspace (:NotesWorkspace).
require("autoreload").setup()
require("notes.workspace").setup()
