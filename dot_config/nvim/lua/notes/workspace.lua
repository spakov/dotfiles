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
--   M.daily_full_width: false puts the daily split under the editor (the
--     default). true makes it a panel across the whole bottom, under the explorer
--     too, styled like Trouble's.
--
-- The daily split stays put: anything opened into it moves to the editor instead,
-- and opening the daily note in the editor shows it in the split instead (it is
-- unlisted, so the bufferline would have nothing to mark). Trouble takes its place
-- while Trouble is open, and it rolls over at midnight.
-- M.show_day(date) shows another day there (the calendar calls it over nvim's
-- socket); it stays on that day until today is picked again.
-- Sessions never contain it: it and the explorer close before a session saves,
-- and the explorer's state is kept in the session as g:NotesExplorer.
local M = {}

M.daily_full_width = false

local state = {
  root = nil, -- the vault: cwd when the workspace started
  win = nil, -- the daily split
  where = nil, -- "editor" (under it) or "bottom" (full width): where the split is
  path = nil, -- today's daily note
  date = nil, -- the date path was resolved for
  follow = true, -- the split follows today (false while showing a picked day)
  hidden = false, -- closed to make room for Trouble
  trouble = false, -- Trouble was open when last checked
  height = nil, -- the full-width split's height, kept when it's closed and reopened
  moving = false, -- the guard is putting a buffer back
  closed_buf = nil, -- the buffer of the editor window closed last
}

local function today()
  return os.date("%Y-%m-%d")
end

-- A file's real path, so /home/... and /var/home/... (a symlink) compare equal.
local function canon(path)
  return vim.fs.normalize(vim.uv.fs_realpath(path) or path)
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
  state.path, state.date = canon(path), date
  return state.path
end

-- The full-width daily split: a plain note window with Trouble's panel colors,
-- so it stands apart from the editor.
local function style_panel(win)
  local wo = vim.wo[win]
  wo.winfixbuf = false
  wo.winfixwidth = true
  wo.number = false
  wo.relativenumber = false
  wo.signcolumn = "no"
  wo.foldcolumn = "0"
  wo.statuscolumn = ""
  wo.cursorline = false
  wo.list = false
  wo.spell = vim.go.spell
  wo.wrap = true
  wo.linebreak = true
  wo.winhighlight = "Normal:TroubleNormal,NormalNC:TroubleNormalNC,EndOfBuffer:TroubleNormal"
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
  -- Loading a buffer brings back the window options it last had, so style after.
  if win == state.win and state.where == "bottom" then
    style_panel(win)
  end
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
  local where = M.daily_full_width and "bottom" or "editor"
  local height = math.max(8, math.floor(vim.api.nvim_win_get_height(main) * 0.25))
  if where == "bottom" and state.height then
    height = math.min(state.height, vim.o.lines - 10) -- as it was last
  end
  state.moving = true
  vim.api.nvim_win_call(main, function()
    vim.cmd(("%s %dsplit"):format(where == "bottom" and "botright" or "belowright", height))
    state.win = vim.api.nvim_get_current_win()
  end)
  state.where = where
  load_daily(state.win, path)
  vim.w[state.win].notes_daily = true
  vim.wo[state.win].winfixheight = true
  if where == "bottom" then
    state.height = vim.api.nvim_win_get_height(state.win)
  end
  if valid(back) then
    vim.api.nvim_set_current_win(back)
  end
  return state.win
end

local function hide_daily()
  if valid(state.win) then
    pcall(vim.api.nvim_win_close, state.win, false)
  end
  state.win, state.where = nil, nil
end

-- With M.daily_full_width, an explorer opening down the whole left side cuts the
-- split short: put it back across the full width.
local function place_daily()
  if not state.root or not M.daily_full_width or not valid(state.win) then
    return
  end
  if state.hidden or state.reopen or vim.v.exiting ~= vim.NIL then
    return
  end
  if vim.api.nvim_win_get_width(state.win) >= vim.o.columns then
    return
  end
  local focused = vim.api.nvim_get_current_win() == state.win
  hide_daily()
  local win = M.show_daily()
  if focused and win then
    vim.api.nvim_set_current_win(win)
  end
end

-- The daily split's window, if it's open.
function M.daily_win()
  return valid(state.win) and state.win or nil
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
  local open = trouble_open()
  if open then
    if valid(state.win) then
      hide_daily()
      state.hidden = true
    end
  elseif state.hidden then
    state.hidden = false
    M.show_daily()
  end
  state.trouble = open
end

-- Remember the full-width split's height (as made, or as resized by hand), so it
-- comes back the same after Trouble or the explorer moves it. Not while Trouble
-- is opening, which can squeeze it first.
local function track_height()
  if valid(state.win) and state.where == "bottom" and not state.trouble and not trouble_open() then
    state.height = vim.api.nvim_win_get_height(state.win)
  end
end

-- An editor window showing today's note goes back to what it had (its previous
-- buffer, else the most recently used listed one, else an empty one), and the
-- note shows in the daily split. It's the same unlisted buffer, so in the editor
-- the bufferline would mark no tab at all. focus: move to the daily split.
local function evict_daily(win, buf, focus)
  if not valid(win) or vim.api.nvim_win_get_buf(win) ~= buf then
    return
  end
  local prev = vim.api.nvim_win_call(win, function()
    return vim.fn.bufnr("#")
  end)
  if prev == -1 or prev == buf or not vim.bo[prev].buflisted then
    local recent = vim.tbl_filter(function(b)
      return b.bufnr ~= buf
    end, vim.fn.getbufinfo({ buflisted = 1 }))
    table.sort(recent, function(a, b)
      return a.lastused > b.lastused
    end)
    prev = recent[1] and recent[1].bufnr or nil
  end
  state.moving = true
  if prev then
    vim.api.nvim_win_set_buf(win, prev)
  else
    vim.api.nvim_win_call(win, vim.cmd.enew)
  end
  state.moving = false
  local daily = M.show_daily()
  if focus and daily then
    vim.api.nvim_set_current_win(daily)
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
      if canon(vim.api.nvim_buf_get_name(ev.buf)) == state.path then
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

  -- Today's note opened in the editor (gd on a link, a picker, :edit) shows in the
  -- daily split instead.
  vim.api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    callback = function(ev)
      local win = vim.api.nvim_get_current_win()
      if state.moving or not state.path or not is_editor(win) then
        return
      end
      if canon(vim.api.nvim_buf_get_name(ev.buf)) == state.path then
        vim.schedule(function()
          evict_daily(win, ev.buf, true)
        end)
      end
    end,
  })

  vim.api.nvim_create_autocmd("WinResized", {
    group = group,
    callback = track_height,
  })

  vim.api.nvim_create_autocmd({ "WinNew", "WinClosed" }, {
    group = group,
    callback = function()
      vim.schedule(place_daily)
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
  -- A session saved with today's note in the editor.
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local buf = vim.api.nvim_win_get_buf(win)
    if is_editor(win) and state.path and canon(vim.api.nvim_buf_get_name(buf)) == state.path then
      evict_daily(win, buf, false)
    end
  end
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
