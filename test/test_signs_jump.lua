local h = dofile("test/helper.lua")
local store = require("code-sticky.store")
local signs = require("code-sticky.signs")

local ns = vim.api.nvim_create_namespace("code_sticky_signs")

local function extmark_lines(bufnr)
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {})
  local lines = {}
  for _, m in ipairs(marks) do
    table.insert(lines, m[2] + 1) -- extmark row is 0-based
  end
  table.sort(lines)
  return lines
end

-- refresh: places one sign per sticky-marked line, with the right kind.
do
  local root = h.scaffold()
  vim.fn.writefile({
    "line1",
    "line2",
    "line3",
    "line4",
    "line5",
  }, root .. "/lua/sample.lua")

  store.upsert_notes(root, "lua/sample.lua", 2, nil, { "just a memo" })
  store.upsert_notes(root, "lua/sample.lua", 4, nil, { "? unresolved question" })

  vim.cmd.edit(root .. "/lua/sample.lua")
  local bufnr = vim.api.nvim_get_current_buf()
  signs.refresh(bufnr)

  h.eq({ 2, 4 }, extmark_lines(bufnr), "signs placed on the two noted lines")

  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  local by_line = {}
  for _, m in ipairs(marks) do
    by_line[m[2] + 1] = m[4]
  end
  h.eq("N", vim.trim(by_line[2].sign_text), "memo line gets the memo sign")
  h.eq("?", vim.trim(by_line[4].sign_text), "question line gets the question sign")

  vim.cmd("bwipeout!")
end

-- jump: ]n/[n style next/prev over sticky lines, wrapping around.
do
  local root = h.scaffold()
  vim.fn.writefile({
    "l1", "l2", "l3", "l4", "l5", "l6", "l7", "l8",
  }, root .. "/lua/sample.lua")

  store.upsert_notes(root, "lua/sample.lua", 3, nil, { "memo a" })
  store.upsert_notes(root, "lua/sample.lua", 6, nil, { "memo b" })

  vim.cmd.edit(root .. "/lua/sample.lua")
  vim.api.nvim_win_set_cursor(0, { 1, 0 })

  signs.jump("next")
  h.eq(3, vim.api.nvim_win_get_cursor(0)[1], "jump next lands on first sticky after cursor")

  signs.jump("next")
  h.eq(6, vim.api.nvim_win_get_cursor(0)[1], "jump next lands on second sticky")

  signs.jump("next")
  h.eq(3, vim.api.nvim_win_get_cursor(0)[1], "jump next wraps back to the first sticky")

  signs.jump("prev")
  h.eq(6, vim.api.nvim_win_get_cursor(0)[1], "jump prev wraps to the last sticky")

  signs.jump("prev")
  h.eq(3, vim.api.nvim_win_get_cursor(0)[1], "jump prev lands on the earlier sticky")

  vim.cmd("bwipeout!")
end

-- jump_opens_float: runtime toggle via :CodeSticky jumpfloat [on|off|toggle],
-- without needing setup() to be re-run.
do
  local config = require("code-sticky.config")
  local cs = require("code-sticky")

  h.eq(false, config.options.jump_opens_float, "starts at the documented default")

  cs.dispatch("jumpfloat on")
  h.eq(true, config.options.jump_opens_float, "jumpfloat on sets it true")

  cs.dispatch("jumpfloat toggle")
  h.eq(false, config.options.jump_opens_float, "jumpfloat toggle flips it back to false")

  cs.dispatch("jumpfloat")
  h.eq(true, config.options.jump_opens_float, "bare jumpfloat toggles too")

  cs.dispatch("jumpfloat off")
  h.eq(false, config.options.jump_opens_float, "jumpfloat off sets it false")
end

-- A-4: count-prefixed jump (e.g. 2]n) steps multiple sticky lines at once,
-- wrapping across the boundary as needed.
do
  local root = h.scaffold()
  vim.fn.writefile({
    "l1", "l2", "l3", "l4", "l5", "l6",
  }, root .. "/lua/sample.lua")

  store.upsert_notes(root, "lua/sample.lua", 1, nil, { "memo a" })
  store.upsert_notes(root, "lua/sample.lua", 3, nil, { "memo b" })
  store.upsert_notes(root, "lua/sample.lua", 5, nil, { "memo c" })

  vim.cmd.edit(root .. "/lua/sample.lua")
  vim.api.nvim_win_set_cursor(0, { 1, 0 })

  signs.jump("next", 2)
  h.eq(5, vim.api.nvim_win_get_cursor(0)[1], "count=2 next from line1 steps to line5")

  signs.jump("next", 2)
  h.eq(3, vim.api.nvim_win_get_cursor(0)[1], "count=2 next from line5 wraps around to line3")

  vim.api.nvim_win_set_cursor(0, { 5, 0 })
  signs.jump("prev", 1)
  h.eq(3, vim.api.nvim_win_get_cursor(0)[1], "count=1 prev from line5 lands on line3")

  vim.cmd("bwipeout!")
end

-- An entry whose line number lies past the end of the (since shortened)
-- file has no sign, so it is not a jump target either: jumping skips it
-- instead of raising "Invalid cursor line: out of range".
do
  local root = h.scaffold() -- lua/sample.lua has 3 lines
  store.upsert_notes(root, "lua/sample.lua", 2, nil, { "in range" })
  store.upsert_notes(root, "lua/sample.lua", 99, nil, { "orphan" })

  vim.cmd.edit(root .. "/lua/sample.lua")
  vim.api.nvim_win_set_cursor(0, { 3, 0 })

  local ok, err = pcall(signs.jump, "next", 1)
  h.ok(ok, "jump next past an out-of-range entry does not error: " .. tostring(err))
  h.eq(2, vim.api.nvim_win_get_cursor(0)[1], "jump next skips the out-of-range entry and wraps to line 2")

  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  ok, err = pcall(signs.jump, "prev", 1)
  h.ok(ok, "jump prev past an out-of-range entry does not error: " .. tostring(err))
  h.eq(2, vim.api.nvim_win_get_cursor(0)[1], "jump prev skips the out-of-range entry and wraps to line 2")

  vim.cmd("bwipeout!")
end

-- Only out-of-range entries: no jump target at all, cursor stays put.
do
  local root = h.scaffold()
  store.upsert_notes(root, "lua/sample.lua", 99, nil, { "orphan" })

  vim.cmd.edit(root .. "/lua/sample.lua")
  vim.api.nvim_win_set_cursor(0, { 1, 0 })

  local ok, err = pcall(signs.jump, "next", 1)
  h.ok(ok, "jump with only out-of-range entries does not error: " .. tostring(err))
  h.eq(1, vim.api.nvim_win_get_cursor(0)[1], "cursor does not move when no entry is in range")

  vim.cmd("bwipeout!")
end

-- B-3: saving notes.md directly (hand-editing it, not via a sticky float)
-- refreshes signs in the noted code buffer.
do
  local root = h.scaffold()
  vim.fn.writefile({
    "l1", "l2", "l3",
  }, root .. "/lua/sample.lua")

  vim.cmd.edit(root .. "/lua/sample.lua")
  local code_bufnr = vim.api.nvim_get_current_buf()
  h.eq({}, extmark_lines(code_bufnr), "no signs before any note exists")

  vim.fn.mkdir(vim.fs.dirname(store.notes_path(root)), "p")
  vim.cmd.edit(store.notes_path(root))
  vim.api.nvim_buf_set_lines(0, -1, -1, false, { "## lua/sample.lua:2", "hand-added memo" })
  vim.cmd("write")

  h.eq({ 2 }, extmark_lines(code_bufnr), "BufWritePost on notes.md refreshed signs in the code buffer")

  vim.cmd("%bwipeout!")
end

h.finish()
