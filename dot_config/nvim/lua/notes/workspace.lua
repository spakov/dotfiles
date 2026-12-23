-- The Notes workspace: whatever the session holds, an explorer, and today's daily
-- note in a split under the editor. Start it from the vault with
-- `nvim +NotesWorkspace`; <leader>nd jumps to the daily note and back.
--
-- Machine-specific parts plug in from outside this file:
--   M.daily_path(date): returns the path of date's daily note (YYYY-MM-DD), creating
--     the note if needed. The default is <vault>/Daily/<date>.md, created with just
--     its title.
--   M.explorer: { is_open(), open(on_show), close() }. The default is Snacks'.
--     Its window sets w:notes_side, so the workspace doesn't take it for an editor.
--     <leader>e shows and hides it while the workspace runs.
--
-- The daily split stays put: anything opened into it moves to the editor instead,
-- Trouble takes its place while Trouble is open, and it rolls over at midnight.
-- M.show_day(date) shows another day there (the calendar calls it over nvim's
-- socket); it stays on that day until today is picked again.
-- Sessions never contain it: it and the explorer close before a session saves,
-- and the explorer's state is kept in the session as g:NotesExplorer.
local M = {}

local state = {
  root = nil, -- the vault: cwd when the workspace started
  win = nil, -- the daily split
  path = nil, -- today's daily note
  date = nil, -- the date path was resolved for
  follow = true, -- the split follows today (false while showing a picked day)
  hidden = false, -- closed to make room for Trouble
  moving = false, -- the guard is putting a buffer back
  closed_buf = nil, -- the buffer of the editor window closed last
}

local function today()
  return os.date("%Y-%m-%d")
end

local function valid(win)
  return win ~= nil and vim.api.nvim_win_is_valid(win)
end

function M.daily_path(date)
  if not state.root then
    error("start the workspace first (:NotesWorkspace)", 0)
  end
  local path = vim.fs.joinpath(state.root, "Daily", date .. ".md")
  if not vim.uv.fs_stat(path) then
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    vim.fn.writefile({ "# " .. date }, path)
  end
  return path
end

local function explorers()
  return Snacks.picker.get({ source = "explorer" })
end

M.explorer = {
  is_open = function()
    return #explorers() > 0
  end,
  open = function(on_show)
    Snacks.explorer.open({ on_show = on_show })
  end,
  close = function()
    for _, picker in ipairs(explorers()) do
      picker:close()
    end
  end,
}

-- A side panel: Snacks' explorer or a plugged-in one.
local function is_side(win)
  return vim.w[win].snacks_layout or vim.w[win].notes_side
end

-- A normal editor window: not floating, not a special buffer, not the daily split.
local function is_editor(win)
  if not valid(win) or win == state.win then
    return false
  end
  if vim.api.nvim_win_get_config(win).relative ~= "" or is_side(win) then
    return false
  end
  return vim.bo[vim.api.nvim_win_get_buf(win)].buftype == ""
end

local function editor_win()
  local candidates = { vim.api.nvim_get_current_win(), vim.fn.win_getid(vim.fn.winnr("#")) }
  vim.list_extend(candidates, vim.api.nvim_tabpage_list_wins(0))
  for _, win in ipairs(candidates) do
    if is_editor(win) then
      return win
    end
  end
  -- None (say, only the dashboard is up): any plain window that isn't ours.
  for _, win in ipairs(candidates) do
    if valid(win) and win ~= state.win and vim.api.nvim_win_get_config(win).relative == "" and not is_side(win) then
      return win
    end
  end
end

-- The note the split shows: today's while following today, else the picked day's.
local function resolve(date)
  date = date or (state.follow and today()) or state.date
  if state.path and state.date == date then
    return state.path
  end
  local ok, path = pcall(M.daily_path, date)
  if not ok or not path or path == "" then
    vim.notify("No daily note: " .. tostring(path), vim.log.levels.ERROR, { title = "Notes" })
    return nil
  end
  state.path, state.date = vim.fs.normalize(path), date
  return state.path
end

-- Shows path in win. A buffer already loaded is reused; otherwise :edit loads it,
-- so a swap file gets nvim's usual dialog rather than an error.
local function load_daily(win, path)
  state.moving = true
  local buf = vim.fn.bufnr(path)
  if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
    vim.api.nvim_win_set_buf(win, buf)
  else
    vim.api.nvim_win_call(win, function()
      local ok, err = pcall(vim.cmd.edit, vim.fn.fnameescape(path))
      if not ok then
        vim.notify(tostring(err), vim.log.levels.WARN, { title = "Notes" })
      end
    end)
  end
  -- Unlisted: it has its own split, so no bufferline tab and no place in sessions.
  vim.bo[vim.api.nvim_win_get_buf(win)].buflisted = false
  state.moving = false
end

function M.show_daily()
  if valid(state.win) then
    return state.win
  end
  local path = resolve()
  local main = editor_win()
  if not path or not main then
    return nil
  end
  local back = vim.api.nvim_get_current_win()
  local height = math.max(8, math.floor(vim.api.nvim_win_get_height(main) * 0.25))
  state.moving = true
  vim.api.nvim_win_call(main, function()
    vim.cmd(("belowright %dsplit"):format(height))
    state.win = vim.api.nvim_get_current_win()
  end)
  load_daily(state.win, path)
  vim.w[state.win].notes_daily = true
  vim.wo[state.win].winfixheight = true
  if valid(back) then
    vim.api.nvim_set_current_win(back)
  end
  return state.win
end

local function hide_daily()
  if valid(state.win) then
    pcall(vim.api.nvim_win_close, state.win, false)
  end
  state.win = nil
end

-- At midnight (or whenever the date has moved on), show the new day's note.
local function roll_over()
  if not valid(state.win) or not state.follow or state.date == today() then
    return
  end
  local path = resolve()
  if path then
    load_daily(state.win, path)
  end
end

-- <leader>nd: to the daily note, or back from it.
function M.toggle_focus()
  roll_over()
  if vim.api.nvim_get_current_win() == state.win then
    local prev = vim.fn.win_getid(vim.fn.winnr("#"))
    local target = is_editor(prev) and prev or editor_win()
    if target then
      vim.api.nvim_set_current_win(target)
    end
    return
  end
  local win = M.show_daily()
  if win then
    vim.api.nvim_set_current_win(win)
  end
end

local function trouble_open()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "trouble" then
      return true
    end
  end
  return false
end

-- Trouble opens along the bottom: give it the daily split's room, and take it
-- back once Trouble closes.
local function sync_trouble()
  if not state.root then
    return
  end
  if trouble_open() then
    if valid(state.win) then
      hide_daily()
      state.hidden = true
    end
  elseif state.hidden then
    state.hidden = false
    M.show_daily()
  end
end

local function setup_autocmds()
  local group = vim.api.nvim_create_augroup("notes_workspace", { clear = true })

  -- Anything opened into the daily split (a picker, gd, the explorer) goes to the
  -- editor instead, and the daily note comes back.
  vim.api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    callback = function(ev)
      local win = vim.api.nvim_get_current_win()
      if state.moving or win ~= state.win or not state.path then
        return
      end
      if vim.fs.normalize(vim.api.nvim_buf_get_name(ev.buf)) == state.path then
        return
      end
      local buf = ev.buf
      vim.schedule(function()
        if not valid(state.win) or not vim.api.nvim_buf_is_valid(buf) then
          return
        end
        load_daily(state.win, state.path)
        local main = editor_win()
        if main then
          vim.api.nvim_win_set_buf(main, buf)
          vim.api.nvim_set_current_win(main)
        end
      end)
    end,
  })

  vim.api.nvim_create_autocmd({ "BufWinEnter", "FileType", "WinClosed" }, {
    group = group,
    callback = function()
      vim.schedule(sync_trouble)
    end,
  })

  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(ev)
      if tonumber(ev.match) == state.win then
        state.win = nil
      end
    end,
  })

  -- Closing the last editor window quits, rather than leaving the daily note and
  -- the explorer on their own. (Closing them from QuitPre instead aborts the :q.)
  -- The closed window's buffer goes back on screen first, in the daily split's
  -- place, so the session saves it rather than an empty layout.
  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(ev)
      if is_editor(tonumber(ev.match)) then
        state.closed_buf = ev.buf -- several windows can close before the check runs
      end
      vim.schedule(function()
        if not state.root or vim.v.exiting ~= vim.NIL or state.reopen then
          return
        end
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if
            is_editor(win)
            or (win ~= state.win and not is_side(win) and vim.api.nvim_win_get_config(win).relative == "")
          then
            return -- something besides the daily note and the explorer is left
          end
        end
        local buf = state.closed_buf
        if buf and vim.api.nvim_buf_is_loaded(buf) and valid(state.win) then
          state.moving = true
          vim.api.nvim_win_set_buf(state.win, buf)
          vim.w[state.win].notes_daily = nil
          state.win = nil -- an editor now, so the session keeps it
          state.moving = false
        end
        -- With unsaved changes, 'confirm' asks first; on Cancel, bring the daily note back.
        local ok, err = pcall(vim.cmd.quitall)
        if not ok then
          vim.notify(tostring(err), vim.log.levels.WARN, { title = "Notes" })
        end
        if not valid(state.win) then
          M.show_daily()
        end
      end)
    end,
  })

  vim.api.nvim_create_autocmd({ "FocusGained", "CursorHold" }, {
    group = group,
    callback = roll_over,
  })

  -- Keep the session to the work itself: no daily split, no explorer window.
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "PersistenceSavePre",
    callback = function()
      if not state.root then
        return
      end
      local open = M.explorer.is_open()
      vim.g.NotesExplorer = open and 1 or 0
      state.reopen = { explorer = open, daily = valid(state.win) }
      M.explorer.close()
      hide_daily()
    end,
  })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "PersistenceSavePost",
    callback = function()
      local reopen = state.reopen
      state.reopen = nil
      if not reopen or vim.v.exiting ~= vim.NIL then
        return
      end
      if reopen.daily then
        M.show_daily()
      end
      if reopen.explorer then
        M.start_explorer()
      end
    end,
  })
end

-- Open the explorer, then hand focus back to the editor once it's on screen
-- (it opens asynchronously, so a following :wincmd can run too early).
function M.start_explorer()
  local main = editor_win()
  M.explorer.open(function()
    vim.schedule(function()
      if valid(main) then
        vim.api.nvim_set_current_win(main)
      end
    end)
  end)
end

-- The rest of start(), once pickers can open.
local function finish()
  M.show_daily()
  if vim.g.NotesExplorer ~= 0 and not M.explorer.is_open() then
    M.start_explorer()
  end
  local main = editor_win()
  if main then
    vim.api.nvim_set_current_win(main)
  end
  -- Roll over at midnight even if nvim sits untouched.
  local timer = vim.uv.new_timer()
  if timer then
    timer:start(60000, 60000, vim.schedule_wrap(roll_over))
  end
end

-- The vault, once the workspace has started.
function M.root()
  return state.root
end

-- The window that files open in.
function M.main_win()
  return editor_win()
end

function M.toggle_explorer()
  if M.explorer.is_open() then
    M.explorer.close()
  else
    M.explorer.open()
  end
end

function M.start()
  state.root = vim.fn.getcwd()
  vim.keymap.set("n", "<leader>e", M.toggle_explorer, { desc = "Explorer (Notes)" })
  -- Load the session right away, so the dashboard sees a buffer and stays away.
  pcall(function()
    require("persistence").load()
  end)
  -- From `nvim +NotesWorkspace` this runs mid-startup, before pickers can open.
  if vim.v.vim_did_enter == 0 then
    vim.api.nvim_create_autocmd("VimEnter", {
      once = true,
      callback = function()
        vim.schedule(finish)
      end,
    })
  else
    finish()
  end
end

-- Shows date's note (YYYY-MM-DD, or "today") in the daily split, opening the split
-- if needed. Picking today goes back to following today. Returns "" or an error,
-- for `nvim --server ... --remote-expr` callers.
function M.show_day(date)
  if not state.root then
    return "the Notes workspace isn't running in this nvim"
  end
  if date == "today" then
    date = today()
  end
  if not tostring(date):match("^%d%d%d%d%-%d%d%-%d%d$") then
    return "not a YYYY-MM-DD date: " .. tostring(date)
  end
  local path = resolve(date)
  if not path then
    return "no daily note for " .. date
  end
  state.follow = date == today()
  if valid(state.win) then
    load_daily(state.win, path)
  elseif not M.show_daily() then
    return "no room for the daily split"
  end
  return ""
end

function M.setup()
  setup_autocmds()
  vim.api.nvim_create_user_command("NotesWorkspace", M.start, {
    desc = "Restore the session with the explorer and today's daily note",
  })
  vim.keymap.set("n", "<leader>nd", M.toggle_focus, { desc = "Daily note (and back)" })
end

return M
