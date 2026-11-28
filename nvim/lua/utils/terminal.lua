-- ── Integrated terminal (toggleterm) ─────────────────────────────────────────
-- Position and size come from settings.terminal and are recalculated on every open
-- and when the window is resized (responsive).
local settings = require "core.settings"

local M = {}

--- toggleterm direction according to the current screen width
---@return "vertical"|"horizontal"|"float"
function M.direction()
  local cfg = settings.terminal
  if cfg.position == "float" then
    return "float"
  end
  if cfg.position == "bottom" or vim.o.columns < cfg.narrow_columns then
    return "horizontal"
  end
  return "vertical"
end

--- Size (columns or lines) for a toggleterm terminal
---@param term { direction: string }
---@return number
function M.size(term)
  local cfg = settings.terminal
  if term.direction == "vertical" then
    return math.max(cfg.min_width, math.floor(vim.o.columns * cfg.width))
  end
  return math.max(cfg.min_height, math.floor(vim.o.lines * cfg.height))
end

--- Adjust open terminals after a window resize
function M.refresh()
  for _, term in pairs(require("toggleterm.terminal").get_all()) do
    if term:is_open() and term:is_split() then
      -- toggleterm resizes the current window: it has to be done from the terminal's window
      vim.api.nvim_win_call(term.window, function()
        term:resize(M.size(term))
      end)
    end
  end
end

--- Keys of a terminal buffer, the same for toggleterm's and NvChad's: Esc closes the window (`close`; the
--- shell keeps running), Shift+Esc only hands the focus back to the previous window and leaves the terminal open
---@param buf integer
---@param close fun()
function M.attach_keys(buf, close)
  local function map(lhs, rhs, desc)
    vim.keymap.set({ "n", "t" }, lhs, rhs, { buffer = buf, desc = desc })
  end
  map("<Esc>", close, "Terminal close (Esc)")
  map("<S-Esc>", function()
    vim.cmd "stopinsert"
    -- toggleterm closes its floats on WinLeave: skip that event for this one jump so the terminal stays
    local ignore = vim.o.eventignore
    vim.opt.eventignore:append "WinLeave"
    pcall(vim.cmd, "wincmd p")
    vim.o.eventignore = ignore
  end, "Terminal unfocus (Shift+Esc)")
  -- the pretty runner prints an OSC 8 link with the plot path; `gx` opens it without a mouse
  vim.keymap.set("n", "gx", function()
    local line = vim.api.nvim_get_current_line()
    local at = vim.fn.col "." - 1
    for _, suffix in ipairs { "html", "png" } do
      local from = 1
      while true do
        local start, finish = line:find("/%S+%." .. suffix, from)
        if not start then
          break
        end
        if at >= start - 1 and at <= finish then
          vim.ui.open(line:sub(start, finish))
          return
        end
        from = finish + 1
      end
    end
  end, { buffer = buf, desc = "Open plot path under cursor" })
end

--- Run `cmd` in the integrated terminal with cwd `dir`, leaving the cursor in it (Esc closes the window).
--- Through toggleterm's Lua API (not `:TermExec cmd='...'`): the command line parser of `:TermExec` cuts the
--- command at the first inner single quote, so any command with a quoted path (`dotnet run --project '/a b/x.csproj'`)
--- arrived truncated (`dotnet run --project \`). The API takes `cmd` as one value, no parsing involved.
---@param cmd string
---@param dir string
function M.run(cmd, dir)
  local direction = M.direction()
  -- a closed terminal keeps its previous direction: we update it
  for _, term in pairs(require("toggleterm.terminal").get_all()) do
    if not term:is_open() then
      term.direction = direction
    end
  end
  -- go_back = false: toggleterm's default sends the command and hands the focus back to the editor, which left
  -- the cursor OUTSIDE the terminal you just asked to run something in (and Esc, the terminal's own key, did
  -- nothing there). Passing false keeps it in the terminal: it is focused (or opened) and ready to type.
  require("toggleterm").exec(cmd, nil, nil, dir, direction, nil, false)
  -- going back to an already open terminal only moves the window: enter terminal mode explicitly
  if vim.bo.buftype == "terminal" then
    pcall(vim.cmd, "startinsert")
  end
end

--- The dedicated terminals, one per `name` (the app keeps running in its own while something else uses theirs)
local named_terms = {}

---@param name string
---@return table? the kept terminal, or nil when there is none (or its buffer is gone)
function M.named(name)
  local term = named_terms[name]
  if term ~= nil and term.bufnr and vim.api.nvim_buf_is_valid(term.bufnr) then
    return term
  end
  return nil
end

--- Run `cmd` in the terminal kept under `name` (created once, re-created when killed, re-opened when closed)
---@param name string display name ("http test", "noodle")
---@param cmd string
---@param dir string
function M.run_in(name, cmd, dir)
  local direction = M.direction()
  local term = M.named(name)
  if not term then
    term = require("toggleterm.terminal").Terminal:new {
      dir = dir,
      direction = direction,
      display_name = name,
      close_on_exit = false,
    }
    named_terms[name] = term
  else
    term.dir = dir
    term.direction = direction
  end
  if not term:is_open() then
    term:open()
  end
  term:send(cmd)
end

--- Is the terminal's process still alive?
---@param term table?
---@return boolean
local function alive(term)
  if not term or not term.job_id then
    return false
  end
  local ok, pid = pcall(vim.fn.jobpid, term.job_id)
  return ok and pid > 0
end

--- A named terminal that still has a live process; a dead one is discarded.
---@param name string
---@return table?
local function live_named(name)
  local term = M.named(name)
  if term and not alive(term) then
    pcall(vim.api.nvim_buf_delete, term.bufnr, { force = true })
    named_terms[name] = nil
    return nil
  end
  return term
end

--- A live named float, or a fresh one (created lazily).
---@param name string
---@param cmd string
---@param dir string
---@return table
local function ensure_float(name, cmd, dir)
  local term = live_named(name)
  if term then
    term.dir = dir
    term.direction = "float"
    term.cmd = cmd
    return term
  end
  term = require("toggleterm.terminal").Terminal:new {
    dir = dir,
    direction = "float",
    display_name = name,
    close_on_exit = true,
    cmd = cmd,
  }
  named_terms[name] = term
  return term
end

--- Toggle a persistent floating terminal running `cmd` (an IPython REPL, a TUI…).
--- Opening focuses it; pressing the same key again (or Esc) hides it and the process survives.
---@param name string display name ("Python REPL")
---@param cmd string
---@param dir string
---@return table
function M.float_repl(name, cmd, dir)
  local term = ensure_float(name, cmd, dir)
  if term:is_open() then
    term:close()
  else
    term:open()
  end
  return term
end

--- Send a line or a block to a floating REPL, starting it when needed. A block is
--- written to a temp file and run with `%run -i`: indentation, definitions and variables
--- survive, unlike pasting a multi-line block into a prompt that may still be starting.
---@param name string
---@param cmd string
---@param dir string
---@param text string
---@param block boolean? true = run the selection as a file, false = one line + Enter
---@return table?
function M.send_text(name, cmd, dir, text, block)
  local term = ensure_float(name, cmd, dir)
  local previous = vim.api.nvim_get_current_win()
  local was_open = term:is_open()
  if not was_open then
    term:open()
    -- the REPL is starting: send once it prints its first prompt, not into the shell
    pcall(vim.cmd, "stopinsert")
    if vim.api.nvim_win_is_valid(previous) then
      pcall(vim.api.nvim_set_current_win, previous)
    end
  end
  if not term.job_id then
    return nil
  end

  local function send()
    if not term.job_id or not term.bufnr or not vim.api.nvim_buf_is_valid(term.bufnr) then
      return
    end
    local payload
    if block then
      local file = vim.fn.tempname() .. ".py"
      local ok = vim.fn.writefile(vim.split(text, "\n", { plain = true }), file)
      if ok ~= 0 then
        return
      end
      payload = "%run -i " .. file .. "\r"
      vim.defer_fn(function()
        vim.fn.delete(file)
      end, 30000)
    else
      payload = text .. "\r"
    end
    vim.fn.chansend(term.job_id, payload)
    term:scroll_bottom()
  end

  if was_open then
    send()
    return term
  end

  local tries = 0
  local function wait_prompt()
    tries = tries + 1
    if not term.bufnr or not vim.api.nvim_buf_is_valid(term.bufnr) then
      return
    end
    local count = vim.api.nvim_buf_line_count(term.bufnr)
    local tail = table.concat(vim.api.nvim_buf_get_lines(term.bufnr, math.max(0, count - 40), count, false), "\n")
    if tail:match "In %[%d+%]:" or tail:match ">>> " or tries >= 40 then
      send()
      return
    end
    vim.defer_fn(wait_prompt, 100)
  end
  wait_prompt()
  return term
end

--- Run a full-screen TUI (gh-dash, gh-observer, noodle…) in the terminal kept under `name`: an already running one
--- is only focused (sending the command again would type it into the TUI), otherwise it is opened and started.
---@param name string display name ("gh-dash")
---@param cmd string
---@param dir string
function M.tui(name, cmd, dir)
  local term = M.named(name)
  if term and M.busy(term) then
    return M.focus_term(term)
  end
  M.run_in(name, cmd, dir)
end

--- The toggleterm terminal with this id, only if it ever started a job (a window closed with Esc keeps it)
---@param id integer
---@return table?
function M.get(id)
  local ok, terminals = pcall(require, "toggleterm.terminal")
  if not ok then
    return nil
  end
  local term = terminals.get(id, true)
  return term and term.job_id and term or nil
end

--- Is `term` running something besides its shell? (pure guards: a dead job is never busy)
---@param term table?
---@return boolean
function M.busy(term)
  if not term or not term.job_id then
    return false
  end
  local ok, pid = pcall(vim.fn.jobpid, term.job_id)
  if not ok then
    return false
  end
  local alive, children = pcall(vim.api.nvim_get_proc_children, pid)
  return alive and children ~= nil and #children > 0
end

--- Focus `term`: open its window when closed, then go there ready to type (sends nothing)
---@param term table
function M.focus_term(term)
  if not term:is_open() then
    term:open(nil, term.direction or M.direction())
  end
  if term.window and vim.api.nvim_win_is_valid(term.window) then
    vim.api.nvim_set_current_win(term.window)
    pcall(vim.cmd, "startinsert")
  end
end

--- Focus the shared command terminal (id 1, where every lang/task command runs); opens a shell when none yet
function M.focus()
  local term = M.get(1)
  if not term then
    term = require("toggleterm.terminal").Terminal:new { direction = M.direction() }
  end
  M.focus_term(term)
end

--- A brand new shell terminal, opened and focused
---@param direction "vertical"|"horizontal"|"float"? nil = the configured one (right or bottom by width)
---@return table
function M.new_shell(direction)
  local term = require("toggleterm.terminal").Terminal:new { direction = direction or M.direction() }
  M.focus_term(term)
  return term
end

-- ── Quick terminal pane (Alt+T) ──────────────────────────────────────────────
-- One shell per tab, in a split below the pane you are in. Esc closes the window and leaves the shell alive in its
-- hidden buffer; Alt+T brings it back with its scrollback. Unlisted, so a closed one is not saved in the session.
local panes = {}

---@param tab integer
---@return integer?
local function pane_buffer(tab)
  local buf = panes[tab]
  if not buf or not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "terminal" then
    panes[tab] = nil
    return nil
  end
  local job = vim.b[buf].terminal_job_id
  if not job then
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    panes[tab] = nil
    return nil
  end
  local ok, pid = pcall(vim.fn.jobpid, job)
  if not ok or pid <= 0 then -- the shell exited: its "Process exited" buffer is not worth reopening
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    panes[tab] = nil
    return nil
  end
  return buf
end

--- The window to split when the cursor is in a float: the largest normal one.
---@return integer
local function base_window()
  local win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_config(win).relative == "" then
    return win
  end
  local best, area
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_get_config(w).relative == "" then
      local a = vim.api.nvim_win_get_width(w) * vim.api.nvim_win_get_height(w)
      if not area or a > area then
        best, area = w, a
      end
    end
  end
  return best or win
end

--- Closes the quick terminal window; the shell stays alive in its hidden buffer (Esc).
local function close_pane()
  local win = vim.api.nvim_get_current_win()
  pcall(vim.cmd, "stopinsert")
  if #vim.api.nvim_tabpage_list_wins(0) > 1 then
    pcall(vim.api.nvim_win_close, win, true)
  end
  pcall(vim.cmd, "stopinsert")
end

--- Opens the quick terminal below the current pane, focuses it, or closes it when it already has the focus. Alt+T.
function M.pane()
  local tab = vim.api.nvim_get_current_tabpage()
  local buf = pane_buffer(tab)
  if buf and vim.api.nvim_get_current_buf() == buf then
    return close_pane()
  end
  if buf then
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
      if vim.api.nvim_win_get_buf(win) == buf then
        vim.api.nvim_set_current_win(win)
        pcall(vim.cmd, "startinsert")
        return
      end
    end
  end
  vim.api.nvim_set_current_win(base_window())
  local cfg = settings.terminal
  local height = math.max(cfg.min_height, math.floor(vim.api.nvim_win_get_height(0) * cfg.height))
  pcall(vim.cmd, "belowright split")
  local win = vim.api.nvim_get_current_win()
  if buf then
    vim.api.nvim_win_set_buf(win, buf)
  else
    vim.cmd "terminal"
    buf = vim.api.nvim_get_current_buf()
    panes[tab] = buf
    vim.bo[buf].buflisted = false
    vim.bo[buf].bufhidden = "hide"
    M.attach_keys(buf, close_pane)
  end
  pcall(vim.api.nvim_win_set_height, win, height)
  vim.api.nvim_set_current_win(win)
  pcall(vim.cmd, "startinsert")
end

--- One picker row for the terminal info (pure, tested): name + id, where it is and what runs
---@param info { id: integer, name: string, dir: string?, cmd: string?, busy: boolean, open: boolean }
---@return { label: string, desc: string, value: table }
function M.item(info, term)
  local state = info.busy and "●running" or (info.open and "○idle" or "○closed")
  return {
    label = ("%s #%d"):format(info.name, info.id),
    desc = ("%s · %s · %s"):format(state, info.dir or "", info.cmd or "shell"),
    value = term,
  }
end

--- The picker of every terminal: Enter focuses it (opens its window when closed, sends nothing)
function M.pick()
  local terminals = require("toggleterm.terminal").get_all()
  if #terminals == 0 then
    return require("utils.log").info "Terminal: nothing open yet (Tn opens a shell)"
  end
  table.sort(terminals, function(a, b)
    return (a.id or 0) < (b.id or 0)
  end)
  local items = {}
  for _, term in ipairs(terminals) do
    items[#items + 1] = M.item({
      id = term.id,
      name = term.display_name or "terminal",
      dir = term.dir,
      cmd = term.cmd and tostring(term.cmd):sub(1, 40) or nil,
      busy = M.busy(term),
      open = term:is_open(),
    }, term)
  end
  require("tasks.picker").choose(items, { title = "Terminals", hint = "Enter focus" }, function(term)
    M.focus_term(term)
  end)
end

--- Ctrl-C to the terminal under the cursor, else to the shared command terminal when it runs something
---@return boolean sent?
function M.stop()
  local buf = vim.api.nvim_get_current_buf()
  local ok, job = pcall(vim.api.nvim_buf_get_var, buf, "terminal_job_id")
  if ok and job then
    local sent = pcall(vim.fn.chansend, job, "\3")
    return sent
  end
  local shared = M.get(1)
  if M.busy(shared) then
    return pcall(vim.fn.chansend, shared.job_id, "\3")
  end
  require("utils.log").info "Terminal: nothing is running"
  return false
end

return M
