-- notes.md edited outside Neovim (e.g. an AI agent appending "-> answer")
-- while the plugin's hidden notes.md buffer is loaded. Every mutation must
-- write without the "file has been changed since reading it" prompt, keep
-- the external edit, and undo/redo must not silently roll it back.
-- Each risky call runs under h.no_prompt(): without the fix the prompt is
-- answered "n" (write skipped -> assertions fail) instead of hanging.
local h = dofile("test/helper.lua")
local store = require("code-sticky.store")

local function append_answer(path, line)
  h.external_edit(path, function(lines)
    table.insert(lines, line)
    return lines
  end)
end

-- upsert after an external edit: no prompt, the plugin's change is stacked
-- on top of the external edit.
do
  local root = h.scaffold()
  store.upsert_notes(root, "lua/sample.lua", 1, nil, { "? q1" }) -- loads the hidden buffer
  append_answer(store.notes_path(root), "-> because")

  h.no_prompt(function()
    store.upsert_notes(root, "lua/sample.lua", 2, nil, { "memo on line 2" })
  end)

  local doc = store.read(store.notes_path(root))
  h.eq(2, #doc.entries, "upsert after external edit was written to disk")
  h.eq({ "? q1", "-> because" }, doc.entries[1].body, "external edit survives the plugin's write")
  h.eq({ "memo on line 2" }, (doc.entries[2] or {}).body, "plugin's new entry written")

  -- undo of the plugin's change lands on the externally edited content
  local changed = h.no_prompt(function()
    return store.undo_notes(root)
  end)
  h.ok(changed, "undo reports a change")
  doc = store.read(store.notes_path(root))
  h.eq(1, #doc.entries, "undo removed the plugin's entry")
  h.eq({ "? q1", "-> because" }, doc.entries[1].body, "undo keeps the external edit")

  -- undoing further reverts the external edit itself, but says so
  local changed2, reason2 = h.no_prompt(function()
    return store.undo_notes(root)
  end)
  h.ok(changed2, "further undo reports a change")
  h.eq("external_reverted", reason2, "undoing the pulled-in external edit is reported")
  h.eq({ "? q1" }, store.read(store.notes_path(root)).entries[1].body, "external edit reverted only on explicit request")

  vim.cmd("%bwipeout!")
end

-- undo right after an external edit: nothing is rolled back, the external
-- edit is pulled into the history first; the next undo then reverts it.
do
  local root = h.scaffold()
  store.upsert_notes(root, "lua/sample.lua", 1, nil, { "? q1" })
  store.upsert_notes(root, "lua/sample.lua", 2, nil, { "? q2" })
  append_answer(store.notes_path(root), "-> answer to q2")

  local changed, reason = h.no_prompt(function()
    return store.undo_notes(root)
  end)
  h.eq(false, changed, "first undo after an external edit undoes nothing")
  h.eq("external_synced", reason, "first undo reports that the external edit was pulled in")
  local doc = store.read(store.notes_path(root))
  h.eq(2, #doc.entries, "both entries still on disk")
  h.eq({ "? q2", "-> answer to q2" }, (doc.entries[2] or {}).body, "external edit not rolled back by undo")

  local changed2, reason2 = h.no_prompt(function()
    return store.undo_notes(root)
  end)
  h.ok(changed2, "second undo reverts the external edit")
  h.eq("external_reverted", reason2, "and says it reverted an external edit")
  h.eq({ "? q2" }, store.read(store.notes_path(root)).entries[2].body, "external line removed")

  h.ok(h.no_prompt(function()
    return store.undo_notes(root)
  end), "third undo steps back over the plugin's second upsert")
  h.eq(1, #store.read(store.notes_path(root)).entries, "back to one entry")

  -- redo after another external edit: pulled in, not overwritten
  append_answer(store.notes_path(root), "-> late answer")
  local rchanged, rreason = h.no_prompt(function()
    return store.redo_notes(root)
  end)
  h.eq(false, rchanged, "redo after an external edit redoes nothing")
  h.eq("external_synced", rreason, "redo reports that the external edit was pulled in")
  h.eq({ "? q1", "-> late answer" }, store.read(store.notes_path(root)).entries[1].body, "external edit kept by redo")

  vim.cmd("%bwipeout!")
end

-- the notes.md buffer has unsaved user edits: those stay authoritative
-- (existing read_notes contract) and the write still doesn't prompt.
do
  local root = h.scaffold()
  store.upsert_notes(root, "lua/sample.lua", 1, nil, { "? q1" })
  local path = store.notes_path(root)
  local bufnr = vim.fn.bufnr(path)
  vim.api.nvim_buf_set_lines(bufnr, -1, -1, false, { "-> typed in the buffer" })
  append_answer(path, "-> written outside")

  h.no_prompt(function()
    store.upsert_notes(root, "lua/sample.lua", 2, nil, { "memo" })
  end)
  local doc = store.read(path)
  h.eq(2, #doc.entries, "write went through despite the external change")
  h.eq({ "? q1", "-> typed in the buffer" }, doc.entries[1].body, "unsaved buffer edits win over disk")

  vim.cmd("%bwipeout!")
end

h.finish()
