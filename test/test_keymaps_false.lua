local h = dofile("test/helper.lua")

local function has_global_map(lhs)
  return not vim.tbl_isempty(vim.fn.maparg(lhs, "n", false, true))
end

local function buf_has_map(bufnr, lhs)
  return vim.api.nvim_buf_call(bufnr, function()
    return vim.fn.maparg(lhs, "n", false, true).buffer == 1
  end)
end

-- keymaps: each jump mapping can be disabled with false, and re-setup()
-- still unbinds the previously bound ones.
do
  local ok, err = pcall(require("code-sticky").setup, { keymaps = { jump_next = false } })
  h.ok(ok, "setup with keymaps.jump_next = false does not error: " .. tostring(err))
  h.ok(not has_global_map("]n"), "]n not bound when jump_next = false")
  h.ok(has_global_map("[n"), "[n still bound by default")

  ok, err = pcall(require("code-sticky").setup, { keymaps = { jump_next = "]x", jump_prev = false } })
  h.ok(ok, "setup with keymaps.jump_prev = false does not error: " .. tostring(err))
  h.ok(has_global_map("]x"), "]x bound")
  h.ok(not has_global_map("[n"), "previously bound [n is unbound on re-setup")
end

-- float_keymaps: every item (including close) can be false; close still
-- accepts a string or a list of strings.
do
  local ok, err = pcall(require("code-sticky").setup, {
    float_keymaps = { close = false, new_sibling = false, focus_next = false, focus_prev = false, archive = false },
  })
  h.ok(ok, "setup with all float_keymaps = false: " .. tostring(err))

  local root = h.scaffold()
  vim.cmd.edit(root .. "/lua/sample.lua")
  local float = require("code-sticky.float")
  local handle
  ok, err = pcall(function()
    handle = float.open_at_cursor({ display = "float" })
  end)
  h.ok(ok, "opening a sticky float with close = false does not error: " .. tostring(err))
  if handle then
    for _, lhs in ipairs({ "q", "<C-n>", "<Tab>", "<S-Tab>", "ga" }) do
      h.ok(not buf_has_map(handle.bufnr, lhs), lhs .. " not bound in float when disabled")
    end
    vim.api.nvim_win_close(handle.winid, true)
  end

  require("code-sticky").setup({ float_keymaps = { close = "x" } })
  handle = float.open_at_cursor({ display = "float" })
  h.ok(buf_has_map(handle.bufnr, "x"), "close as a single string is bound")
  vim.api.nvim_win_close(handle.winid, true)

  require("code-sticky").setup({ float_keymaps = { close = { "q", "<Esc>" } } })
  handle = float.open_at_cursor({ display = "float" })
  h.ok(buf_has_map(handle.bufnr, "q"), "close list: q bound")
  h.ok(buf_has_map(handle.bufnr, "<Esc>"), "close list: <Esc> bound")
  vim.api.nvim_win_close(handle.winid, true)

  vim.cmd("%bwipeout!")
end

-- notes_keymaps: every item can be false.
do
  require("code-sticky").setup({ notes_keymaps = { preview = false, jump = false, archive = false } })
  local store = require("code-sticky.store")
  local root = h.scaffold()
  store.upsert_notes(root, "lua/sample.lua", 2, nil, { "a memo" })

  local ok, err = pcall(vim.cmd.edit, store.notes_path(root))
  h.ok(ok, "opening notes.md with all notes_keymaps = false does not error: " .. tostring(err))
  local bufnr = vim.api.nvim_get_current_buf()
  for _, lhs in ipairs({ "K", "<CR>", "ga" }) do
    h.ok(not buf_has_map(bufnr, lhs), lhs .. " not bound in notes.md when disabled")
  end
  vim.cmd("%bwipeout!")
end

h.finish()
