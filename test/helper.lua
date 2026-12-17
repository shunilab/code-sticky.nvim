local M = {}

M.failures = {}

--- Assert equality, collecting failures instead of throwing so a single
--- bad assertion doesn't abort the rest of the test file.
function M.eq(expected, actual, msg)
  if not vim.deep_equal(expected, actual) then
    table.insert(
      M.failures,
      ("%s\n  expected: %s\n  actual:   %s"):format(
        msg or "assertion failed",
        vim.inspect(expected),
        vim.inspect(actual)
      )
    )
  end
end

function M.ok(cond, msg)
  if not cond then
    table.insert(M.failures, msg or "expected truthy value")
  end
end

--- Build a throwaway project directory with a sample source file and cd
--- into it, so store.root()/relpath() resolve predictably.
---@param opts { git: boolean? }|nil
---@return string root
function M.scaffold(opts)
  opts = opts or {}
  local root = vim.fn.tempname()
  vim.fn.mkdir(root, "p")
  -- Resolve symlinks (e.g. macOS /var -> /private/var) so the returned root
  -- matches what store.root() resolves via vim.fs.root/normalize.
  root = vim.fs.normalize(vim.uv.fs_realpath(root))
  if opts.git ~= false then
    vim.fn.mkdir(root .. "/.git", "p")
  end
  vim.fn.mkdir(root .. "/lua", "p")
  vim.fn.writefile({ "local M = {}", "", "return M" }, root .. "/lua/sample.lua")
  vim.uv.chdir(root)
  return root
end

--- Simulate an edit made outside Neovim (e.g. an AI agent): rewrite `path`
--- through `edit(lines) -> lines`, then push its mtime a few seconds into
--- the future so Neovim's "changed since reading" check trips regardless of
--- the filesystem's mtime granularity (no sleep needed).
---@param path string
---@param edit fun(lines: string[]): string[]
function M.external_edit(path, edit)
  vim.fn.writefile(edit(vim.fn.readfile(path)), path)
  local t = os.time() + 5
  vim.uv.fs_utime(path, t, t)
end

--- Run `fn` with an "n" queued in typeahead, so that if `fn` raises a
--- y/n prompt (e.g. "WARNING: The file has been changed since reading
--- it!!!") it is answered "no" instead of hanging the headless test. Any
--- unconsumed typeahead is drained afterwards so it can't leak into later
--- feedkeys()-driven tests. Returns whatever `fn` returns.
function M.no_prompt(fn)
  vim.api.nvim_feedkeys("n", "t", false)
  local results = { pcall(fn) }
  while vim.fn.getchar(1) ~= 0 do
    vim.fn.getchar(0)
  end
  if not results[1] then
    table.insert(M.failures, "error: " .. tostring(results[2]))
    return nil
  end
  return unpack(results, 2)
end

function M.finish()
  if #M.failures > 0 then
    for _, f in ipairs(M.failures) do
      print("FAIL: " .. f)
    end
    vim.cmd("cquit 1")
  else
    print("PASS")
    vim.cmd("qall!")
  end
end

return M
