-- Smaller robustness fixes: sign priority, float index after its entry
-- vanished, archive write ordering, exact buffer lookup, preview without
-- loading the code buffer, and :CodeSticky argument validation.
local h = dofile("test/helper.lua")
local cs = require("code-sticky")
cs.setup({})
local store = require("code-sticky.store")
local float = require("code-sticky.float")
local notes = require("code-sticky.notes")

--- Capture vim.notify calls made while `fn` runs.
local function with_notify(fn)
  local calls = {}
  local orig = vim.notify
  vim.notify = function(msg, level)
    table.insert(calls, { msg = msg, level = level })
  end
  local ok, err = pcall(fn)
  vim.notify = orig
  if not ok then
    table.insert(h.failures, "error: " .. tostring(err))
  end
  return calls
end

-- signs are placed with the configurable `sign_priority` (default 10), not
-- a 1-3 value that any other plugin's sign would hide.
do
  local root = h.scaffold()
  store.upsert_notes(root, "lua/sample.lua", 1, nil, { "! issue" })
  vim.cmd.edit(root .. "/lua/sample.lua")
  local ns = vim.api.nvim_get_namespaces().code_sticky_signs
  local function priority()
    local marks = vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })
    return marks[1] and marks[1][4].priority
  end
  h.eq(10, priority(), "default sign priority")

  cs.setup({ sign_priority = 42 })
  require("code-sticky.signs").refresh(0)
  h.eq(42, priority(), "configured sign priority")
  cs.setup({})
  vim.cmd("%bwipeout!")
end

-- a sticky whose entry was removed from notes.md outside Neovim: saving it
-- twice re-creates the entry once, instead of appending on every save.
do
  local root = h.scaffold()
  store.upsert_notes(root, "lua/sample.lua", 1, nil, { "keep me" })
  vim.cmd.edit(root .. "/lua/sample.lua")
  local handle = float.open_at_cursor()
  h.external_edit(store.notes_path(root), function()
    return {}
  end)
  h.no_prompt(function()
    vim.api.nvim_buf_set_lines(handle.bufnr, 0, -1, false, { "keep me", "v2" })
    vim.api.nvim_buf_call(handle.bufnr, function()
      vim.cmd("write")
    end)
    vim.api.nvim_buf_set_lines(handle.bufnr, 0, -1, false, { "keep me", "v3" })
    vim.api.nvim_buf_call(handle.bufnr, function()
      vim.cmd("write")
    end)
  end)
  local doc = store.read_notes(root)
  h.eq(1, #doc.entries, "entry re-created once, not duplicated per save")
  h.eq({ "keep me", "v3" }, (doc.entries[1] or {}).body, "latest content saved")
  vim.cmd("%bwipeout!")
end

-- archive.md is written before notes.md: if that write fails, the entry is
-- still in notes.md (both for a single archive and for sweep).
do
  local root = h.scaffold()
  store.upsert_notes(root, "lua/sample.lua", 1, nil, { "? q", "-> a" })
  vim.fn.mkdir(store.archive_path(root), "p") -- a directory: writing it fails
  pcall(store.archive, root, { path = "lua/sample.lua", lnum = 1, index = 1 })
  h.eq(1, #store.read_notes(root).entries, "failed archive leaves the entry in notes.md")
  pcall(store.sweep_answered, root)
  h.eq(1, #store.read_notes(root).entries, "failed sweep leaves the entry in notes.md")
  vim.cmd("%bwipeout!")
end

-- bufnr_for only accepts an exact file match; a modified look-alike buffer
-- ("notes.md.bak") is not mistaken for notes.md by read_notes.
do
  local root = h.scaffold()
  store.upsert_notes(root, "lua/sample.lua", 1, nil, { "real" })
  vim.cmd("%bwipeout!")
  vim.cmd.edit(store.notes_path(root) .. ".bak")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "## lua/sample.lua:9", "from the .bak buffer" })
  h.eq(-1, store.bufnr_for(store.notes_path(root)), "look-alike buffer is not an exact match")
  local doc = store.read_notes(root)
  h.eq({ "real" }, (doc.entries[1] or {}).body, "read_notes ignores the look-alike buffer")
  h.eq(vim.api.nvim_get_current_buf(), store.bufnr_for(store.notes_path(root) .. ".bak"), "exact match is found")
  vim.cmd("%bwipeout!")
end

-- K preview reads the code without loading it into a buffer, and a missing
-- file is reported instead of previewing an empty buffer.
do
  local root = h.scaffold()
  store.upsert_notes(root, "lua/sample.lua", 3, nil, { "note" })
  store.upsert_notes(root, "lua/gone.lua", 1, nil, { "orphan" })
  vim.cmd("%bwipeout!")
  vim.cmd.edit(store.notes_path(root))
  local doc = store.read_notes(root)

  vim.api.nvim_win_set_cursor(0, { doc.entries[1].heading_lnum, 0 })
  local before = #vim.api.nvim_list_wins()
  notes.preview()
  h.eq(before + 1, #vim.api.nvim_list_wins(), "preview window opened")
  local code_bufnr = store.bufnr_for(root .. "/lua/sample.lua")
  h.ok(code_bufnr == -1 or not vim.api.nvim_buf_is_loaded(code_bufnr), "preview did not load the code buffer")
  local shown
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(w).relative ~= "" then
      shown = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, -1, false)
      h.eq("lua", vim.bo[vim.api.nvim_win_get_buf(w)].filetype, "preview filetype detected from the file name")
    end
  end
  h.eq({ "local M = {}", "", "return M" }, shown, "preview shows the file content")
  notes.preview() -- toggle closed

  vim.api.nvim_win_set_cursor(0, { doc.entries[2].heading_lnum, 0 })
  local calls = with_notify(notes.preview)
  h.eq(before, #vim.api.nvim_list_wins(), "no preview window for a missing file")
  h.ok(calls[1] and calls[1].msg:match("file not found"), "missing file is reported")
  vim.cmd("%bwipeout!")
end

-- :CodeSticky rejects malformed subcommands/arguments instead of silently
-- running something else.
do
  local root = h.scaffold()
  vim.cmd.edit(root .. "/lua/sample.lua")
  local code_buf = vim.api.nvim_get_current_buf()
  for _, input in ipairs({ "listfoo", "list xyz", "undo now", "qfx" }) do
    local calls = with_notify(function()
      cs.dispatch(input)
    end)
    h.ok(calls[1] and calls[1].level == vim.log.levels.ERROR, ("'%s' is rejected with an error"):format(input))
    h.eq(code_buf, vim.api.nvim_get_current_buf(), ("'%s' does not open anything"):format(input))
  end
  cs.dispatch("list archive")
  h.eq(store.archive_path(root), vim.api.nvim_buf_get_name(0), "'list archive' still works")
  vim.cmd("%bwipeout!")
end

h.finish()
