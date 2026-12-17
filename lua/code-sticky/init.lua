local config = require("code-sticky.config")
local store = require("code-sticky.store")

local M = {}

--- lhs values from the previous setup() call's default jump mappings, so a
--- re-setup() (e.g. hot-reload, or lazy.nvim re-running config) can unbind
--- the old ones before binding the new ones instead of leaving stale maps.
---@type string[]
local bound_jump_lhs = {}

local function apply_default_mappings()
  for _, lhs in ipairs(bound_jump_lhs) do
    pcall(vim.keymap.del, "n", lhs)
  end
  bound_jump_lhs = {}

  if vim.g.code_sticky_default_mappings == false then
    return
  end

  -- Each mapping can be disabled individually by setting it to `false`.
  local km = config.options.keymaps
  if km.jump_next then
    vim.keymap.set("n", km.jump_next, function()
      require("code-sticky.signs").jump("next", vim.v.count1)
    end, { desc = "code-sticky: jump to next sticky" })
    table.insert(bound_jump_lhs, km.jump_next)
  end
  if km.jump_prev then
    vim.keymap.set("n", km.jump_prev, function()
      require("code-sticky.signs").jump("prev", vim.v.count1)
    end, { desc = "code-sticky: jump to previous sticky" })
    table.insert(bound_jump_lhs, km.jump_prev)
  end
end

---@param opts table|nil
function M.setup(opts)
  config.setup(opts)
  -- Bound here (not in plugin/) so plugin managers that source() plugin/
  -- before running opts/config (e.g. lazy.nvim) still end up with keymaps
  -- bound to the final `keymaps` table, not the defaults.
  apply_default_mappings()
end

--- :CodeSticky [buffer|list [archive]|archive|undo|redo|sort|sweep|jumpfloat [on|off|toggle]|qf [questions|issues|memos|answered]]
---@param subcmd string|nil
function M.dispatch(subcmd)
  local float = require("code-sticky.float")
  local notes = require("code-sticky.notes")

  -- Split "<subcommand> [argument]" on whitespace, so that e.g. "listfoo"
  -- is an unknown subcommand rather than "list" with a stray argument.
  local arg
  if subcmd then
    local head, rest = vim.trim(subcmd):match("^(%S*)%s*(.*)$")
    subcmd = head
    arg = rest ~= "" and rest or nil
  end

  local takes_arg = { list = true, jumpfloat = true, qf = true }
  if arg and subcmd ~= "" and not takes_arg[subcmd] then
    vim.notify("code-sticky: '" .. subcmd .. "' takes no argument, got '" .. arg .. "'", vim.log.levels.ERROR)
    return
  end

  if subcmd == "list" then
    if arg and arg ~= "archive" then
      vim.notify("code-sticky: list expects no argument or 'archive', got '" .. arg .. "'", vim.log.levels.ERROR)
      return
    end
    notes.open_list(arg)
  elseif subcmd == "buffer" then
    float.open_at_cursor({ display = "window" })
  elseif subcmd == "archive" then
    M.archive_at_cursor()
  elseif subcmd == "undo" then
    M.undo()
  elseif subcmd == "redo" then
    M.redo()
  elseif subcmd == "jumpfloat" then
    M.set_jump_opens_float(arg)
  elseif subcmd == "qf" then
    require("code-sticky.qf").open(arg)
  elseif subcmd == "sort" then
    M.sort()
  elseif subcmd == "sweep" then
    M.sweep()
  elseif subcmd == nil or subcmd == "" then
    float.open_at_cursor({ display = "float" })
  else
    vim.notify("code-sticky: unknown subcommand '" .. subcmd .. "'", vim.log.levels.ERROR)
  end
end

--- Toggle or explicitly set `jump_opens_float` at runtime, without touching
--- `setup()`'s config table (so it doesn't need a restart to try out).
---@param arg "on"|"off"|"toggle"|nil  nil/"toggle" flips the current value
function M.set_jump_opens_float(arg)
  local opts = config.options
  local new_value
  if arg == "on" then
    new_value = true
  elseif arg == "off" then
    new_value = false
  elseif arg == nil or arg == "toggle" then
    new_value = not opts.jump_opens_float
  else
    vim.notify("code-sticky: jumpfloat expects on/off/toggle, got '" .. arg .. "'", vim.log.levels.ERROR)
    return
  end
  opts.jump_opens_float = new_value
  vim.notify("code-sticky: jump_opens_float " .. (new_value and "on" or "off"), vim.log.levels.INFO)
end

--- Archive the sticky/stickies on the current cursor line. When several
--- entries share the line, prompt the user to pick one via vim.ui.select.
function M.archive_at_cursor()
  local bufname = vim.api.nvim_buf_get_name(0)
  if bufname == "" then
    vim.notify("code-sticky: buffer has no name", vim.log.levels.ERROR)
    return
  end
  local root = store.root(0)
  local relpath = store.path_for_storage(root, bufname)
  local lnum = vim.api.nvim_win_get_cursor(0)[1]
  local doc = store.read_notes(root)
  local group = store.group(doc, relpath, lnum)

  if #group == 0 then
    vim.notify("code-sticky: no sticky on this line", vim.log.levels.WARN)
    return
  end

  local function do_archive(index)
    require("code-sticky.float").archive_entry(root, relpath, lnum, index)
    require("code-sticky.signs").refresh(0)
  end

  if #group == 1 then
    do_archive(1)
    return
  end

  local items = {}
  for i, e in ipairs(group) do
    local first = e.body[1] or ""
    items[i] = ("[%d] %s"):format(i, first)
  end
  vim.ui.select(items, { prompt = "Archive which sticky?" }, function(_, idx)
    if idx then
      do_archive(idx)
    end
  end)
end

--- Undo the most recent notes.md mutation (upsert/delete/archive) for the
--- current project. Repeatable: calling it again steps back one further
--- mutation. Backed by Neovim's own (persistent, with 'undofile') undo tree
--- for the notes.md buffer, so it survives across restarts.
function M.undo()
  local root = store.root(0)
  local changed, reason = store.undo_notes(root)
  if reason == "external_synced" then
    vim.notify(
      "code-sticky: notes.md was changed outside Neovim; loaded those changes instead of undoing."
        .. " Run undo again to revert them",
      vim.log.levels.WARN
    )
  elseif changed then
    require("code-sticky.signs").refresh_all(root)
    require("code-sticky.float").resync(root)
    if reason == "external_reverted" then
      vim.notify("code-sticky: undid a change made to notes.md outside Neovim", vim.log.levels.WARN)
    else
      vim.notify("code-sticky: undid last notes.md change", vim.log.levels.INFO)
    end
  else
    vim.notify("code-sticky: nothing to undo", vim.log.levels.INFO)
  end
end

--- Sort notes.md entries by (path, lnum). Undo-able via `:CodeSticky undo`.
function M.sort()
  local root = store.root(0)
  local count = store.sort_notes(root)
  require("code-sticky.float").resync(root)
  vim.notify("code-sticky: sorted " .. count .. " entries", vim.log.levels.INFO)
end

--- Batch-archive every `answered` entry after confirming with the user.
function M.sweep()
  local root = store.root(0)
  local answered = store.collect(root, { answered = true })
  if #answered == 0 then
    vim.notify("code-sticky: no answered entries to sweep", vim.log.levels.INFO)
    return
  end
  local choice = vim.fn.confirm(("Move %d answered entries to archive.md?"):format(#answered), "&Yes\n&No", 2)
  if choice ~= 1 then
    return
  end
  local count = store.sweep_answered(root)
  require("code-sticky.signs").refresh_all(root)
  require("code-sticky.float").resync(root)
  vim.notify("code-sticky: swept " .. count .. " entries to archive.md", vim.log.levels.INFO)
end

--- Redo the most recently undone notes.md mutation. Mirror of `M.undo`.
function M.redo()
  local root = store.root(0)
  local changed, reason = store.redo_notes(root)
  if reason == "external_synced" then
    vim.notify(
      "code-sticky: notes.md was changed outside Neovim; loaded those changes instead of redoing",
      vim.log.levels.WARN
    )
  elseif changed then
    require("code-sticky.signs").refresh_all(root)
    require("code-sticky.float").resync(root)
    vim.notify("code-sticky: redid notes.md change", vim.log.levels.INFO)
  else
    vim.notify("code-sticky: nothing to redo", vim.log.levels.INFO)
  end
end

return M
