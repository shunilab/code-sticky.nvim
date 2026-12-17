local h = dofile("test/helper.lua")
-- plugin/ is already sourced by run.sh before this file, as with lazy.nvim,
-- so the notes.md/archive.md autocmds must pick up a dir_name that is only
-- set afterwards (and changed again) by setup().
require("code-sticky").setup({ dir_name = ".elsewhere" })
require("code-sticky").setup({ dir_name = ".stickies" })

local store = require("code-sticky.store")

local ns = vim.api.nvim_create_namespace("code_sticky_signs")

local function buf_has_map(bufnr, lhs)
  return vim.api.nvim_buf_call(bufnr, function()
    return vim.fn.maparg(lhs, "n", false, true).buffer == 1
  end)
end

-- store paths follow the configured dir_name.
do
  local root = h.scaffold()
  h.eq(root .. "/.stickies/notes.md", store.notes_path(root), "notes_path uses dir_name")
  h.eq(root .. "/.stickies/archive.md", store.archive_path(root), "archive_path uses dir_name")
end

-- match_storage_file recognises only files under the current dir_name.
do
  h.eq({ "/p", "notes" }, { store.match_storage_file("/p/.stickies/notes.md") }, "notes.md under dir_name")
  h.eq({ "/p", "archive" }, { store.match_storage_file("/p/.stickies/archive.md") }, "archive.md under dir_name")
  h.eq({}, { store.match_storage_file("/p/.code-sticky/notes.md") }, "default dir is not matched once changed")
  h.eq({}, { store.match_storage_file("/p/docs/notes.md") }, "unrelated notes.md is not matched")
  h.eq({}, { store.match_storage_file("/p/x.stickies/notes.md") }, "dir_name must be a whole path component")
end

-- :edit <root>/<dir_name>/notes.md attaches the notes.md keymaps (incl. ga).
do
  local root = h.scaffold()
  store.upsert_notes(root, "lua/sample.lua", 2, nil, { "a memo" })
  vim.cmd.edit(store.notes_path(root))
  local bufnr = vim.api.nvim_get_current_buf()
  local km = require("code-sticky.config").options.notes_keymaps
  h.ok(buf_has_map(bufnr, km.jump), "<CR> bound on notes.md under custom dir_name")
  h.ok(buf_has_map(bufnr, km.preview), "K bound on notes.md under custom dir_name")
  h.ok(buf_has_map(bufnr, km.archive), "ga bound on notes.md under custom dir_name")
  vim.cmd("%bwipeout!")
end

-- :edit <root>/<dir_name>/archive.md attaches K/<CR> but not ga.
do
  local root = h.scaffold()
  store.upsert_notes(root, "lua/sample.lua", 2, nil, { "a memo" })
  store.archive(root, { path = "lua/sample.lua", lnum = 2, index = 1 })
  vim.cmd.edit(store.archive_path(root))
  local bufnr = vim.api.nvim_get_current_buf()
  local km = require("code-sticky.config").options.notes_keymaps
  h.ok(buf_has_map(bufnr, km.jump), "<CR> bound on archive.md under custom dir_name")
  h.ok(not buf_has_map(bufnr, km.archive), "ga not bound on archive.md under custom dir_name")
  vim.cmd("%bwipeout!")
end

-- A notes.md outside dir_name gets no keymaps.
do
  local root = h.scaffold()
  vim.fn.mkdir(root .. "/.code-sticky", "p")
  vim.cmd.edit(root .. "/.code-sticky/notes.md")
  h.ok(not buf_has_map(vim.api.nvim_get_current_buf(), "<CR>"), "no keymaps on a notes.md outside dir_name")
  vim.cmd("%bwipeout!")
end

-- Hand-saving <root>/<dir_name>/notes.md refreshes signs (BufWritePost).
do
  local root = h.scaffold()
  vim.cmd.edit(root .. "/lua/sample.lua")
  local code_bufnr = vim.api.nvim_get_current_buf()
  h.eq(0, #vim.api.nvim_buf_get_extmarks(code_bufnr, ns, 0, -1, {}), "no signs before any note exists")

  vim.fn.mkdir(vim.fs.dirname(store.notes_path(root)), "p")
  vim.cmd.edit(store.notes_path(root))
  vim.api.nvim_buf_set_lines(0, -1, -1, false, { "## lua/sample.lua:2", "hand-added memo" })
  vim.cmd("write")

  local marks = vim.api.nvim_buf_get_extmarks(code_bufnr, ns, 0, -1, {})
  h.eq(1, #marks, "BufWritePost on custom dir_name notes.md refreshed signs")
  h.eq(1, marks[1] and marks[1][2], "sign placed on line 2")
  vim.cmd("%bwipeout!")
end

-- root_markers follows dir_name unless given explicitly, so a project
-- without .git still resolves to the directory holding <dir_name>/ when
-- Neovim's cwd is a subdirectory (instead of scattering notes per cwd).
do
  local config = require("code-sticky.config")
  h.eq({ ".code-sticky", ".git" }, config.setup({}).root_markers, "default markers unchanged")
  h.eq({ ".stickies", ".git" }, config.setup({ dir_name = ".stickies" }).root_markers, "markers follow dir_name")
  h.eq(
    { ".git" },
    config.setup({ dir_name = ".stickies", root_markers = { ".git" } }).root_markers,
    "explicit root_markers are left alone"
  )

  require("code-sticky").setup({ dir_name = ".stickies" })
  local root = h.scaffold({ git = false })
  vim.fn.mkdir(root .. "/.stickies", "p")
  vim.uv.chdir(root .. "/lua")
  vim.cmd.edit(root .. "/lua/sample.lua")
  h.eq(root, store.root(0), "root resolved via the custom dir_name, not cwd")
  vim.uv.chdir(root)
  vim.cmd("%bwipeout!")
  require("code-sticky").setup({})
end

h.finish()
