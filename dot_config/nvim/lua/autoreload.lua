-- Reload buffers when their files change on disk, e.g. when Claude Code, Codex or
-- notebookd writes from another window. Focus events alone miss that (an unfocused
-- tmux pane never gets one), so this watches each open file's directory; watching
-- the directory also catches tools that write by renaming a new file into place.
-- Unmodified buffers reload silently ('autoread'); one with unsaved changes gets
-- nvim's usual prompt instead.
local M = {}

local watchers = {} -- dir -> { handle = uv_fs_event_t, files = { [buf] = basename } }
local buf_dir = {} -- buf -> dir it is watched under
local pending = {} -- buf -> true while a check is queued

local function check(buf)
  if pending[buf] then
    return
  end
  pending[buf] = true
  local function run()
    if not vim.api.nvim_buf_is_valid(buf) then
      pending[buf] = nil
      return
    end
    -- Not while typing a command: retry shortly.
    if vim.api.nvim_get_mode().mode:sub(1, 1) == "c" then
      return vim.defer_fn(run, 500)
    end
    pending[buf] = nil
    pcall(vim.cmd.checktime, buf)
  end
  vim.defer_fn(run, 150) -- let a burst of writes settle
end

local function unwatch(buf)
  local dir = buf_dir[buf]
  if not dir then
    return
  end
  buf_dir[buf] = nil
  local w = watchers[dir]
  if not w then
    return
  end
  w.files[buf] = nil
  if next(w.files) == nil then
    w.handle:stop()
    w.handle:close()
    watchers[dir] = nil
  end
end

local function watch(buf)
  unwatch(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" or vim.bo[buf].buftype ~= "" then
    return
  end
  local dir, file = vim.fs.dirname(name), vim.fs.basename(name)
  if not vim.uv.fs_stat(dir) then
    return
  end
  local w = watchers[dir]
  if not w then
    local handle = vim.uv.new_fs_event()
    if not handle then
      return
    end
    w = { handle = handle, files = {} }
    local ok = handle:start(dir, {}, function(err, changed)
      if err then
        return
      end
      vim.schedule(function()
        for b, f in pairs(w.files) do
          if not changed or vim.fs.basename(changed) == f then
            check(b)
          end
        end
      end)
    end)
    if not ok then
      handle:close()
      return
    end
    watchers[dir] = w
  end
  w.files[buf] = file
  buf_dir[buf] = dir
end

function M.setup()
  vim.o.autoread = true
  local group = vim.api.nvim_create_augroup("autoreload", { clear = true })
  vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile", "BufFilePost" }, {
    group = group,
    callback = function(ev)
      watch(ev.buf)
    end,
  })
  vim.api.nvim_create_autocmd({ "BufDelete", "BufWipeout" }, {
    group = group,
    callback = function(ev)
      unwatch(ev.buf)
    end,
  })
  vim.api.nvim_create_autocmd("FileChangedShellPost", {
    group = group,
    callback = function(ev)
      vim.notify("Reloaded " .. vim.fn.fnamemodify(ev.file, ":~:."), vim.log.levels.INFO)
    end,
  })
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then
      watch(buf)
    end
  end
end

return M
