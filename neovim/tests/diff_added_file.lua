-- Run: nvim --headless '+luafile tests/diff_added_file.lua'
local runner
local function resume()
  local ok, err = coroutine.resume(runner)
  if not ok then vim.api.nvim_err_writeln(debug.traceback(runner, tostring(err))); vim.cmd('cquit 1') end
end
local function wait(predicate, message)
  local deadline = vim.uv.hrtime() + 10000000000
  while not predicate() do
    assert(vim.uv.hrtime() < deadline, message .. ': ' .. vim.v.errmsg)
    vim.defer_fn(resume, 10)
    coroutine.yield()
  end
end
runner = coroutine.create(function()
  vim.o.columns, vim.o.lines = 160, 50
  local root = vim.fn.tempname() .. '-diff-added-file'
  vim.fn.mkdir(root, 'p')
  local function git(...)
    local args = { 'git', '-C', root }; vim.list_extend(args, { ... })
    local result = vim.system(args, { text = true }):wait()
    assert(result.code == 0, result.stderr)
  end
  git('init', '-q')
  git('config', 'user.name', 'Test'); git('config', 'user.email', 'test@example.invalid')
  local lines = {}
  for i = 1, 30 do lines[i] = 'original ' .. i end
  vim.fn.writefile(lines, root .. '/a.txt')
  git('add', '.')
  git('-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=/dev/null', 'commit', '-qm', 'Fixture')
  lines[5], lines[20] = 'changed five', 'changed twenty'
  vim.fn.writefile(lines, root .. '/a.txt')
  vim.fn.writefile({ 'new one', 'new two', 'new three' }, root .. '/n.txt') -- Untracked: diffed against the empty side.
  vim.cmd.cd(root)
  vim.cmd('DiffviewOpen')
  local view = require('diffview.lib').get_current_view()
  wait(function() return view.cur_entry and view.cur_entry.opened and view.files:len() == 2 end, 'Load files')
  vim.api.nvim_set_current_win(view.cur_layout:get_main_win().id)
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  local function jump(key, file, line)
    vim.api.nvim_input(key)
    wait(function() return not view.navigating_hunks and view.cur_entry.path == file and vim.fn.line('.') == line end, key .. ' -> ' .. file .. ':' .. line)
  end
  local function changed(win, line) return vim.api.nvim_win_call(win, function() return vim.fn.diff_hlID(line, 1) ~= 0 end) end
  local function sides() return view.cur_layout.a.id, view.cur_layout.b.id end

  jump('<C-j>', 'a.txt', 5)
  jump('<C-j>', 'a.txt', 20)
  jump('<C-j>', 'n.txt', 1)
  local left, right = sides()
  assert(vim.wo[left].diff, 'Empty side of the added file is not in diff mode')
  for line = 1, 3 do assert(changed(right, line), 'Added file line ' .. line .. ' is not shown as added') end

  -- The empty side, hidden again, must not stay in the diff: the modified file's unchanged lines stay unmarked.
  jump('<C-k>', 'a.txt', 20)
  left, right = sides()
  for _, win in ipairs({ left, right }) do
    assert(not changed(win, 1) and not changed(win, 30), 'Unchanged lines of the modified file are marked as changed')
    assert(changed(win, 5) and changed(win, 20), 'Changed lines of the modified file are not marked')
  end
  vim.api.nvim_win_call(right, function() vim.cmd('normal! 15Gzz') end)
  assert(not changed(right, 15) and not changed(left, 15), 'Scrolling the modified file marked unchanged lines')

  assert(vim.v.errmsg == '', vim.v.errmsg)
  vim.cmd('DiffviewClose')
  for _, win in ipairs(vim.api.nvim_list_wins()) do assert(not vim.wo[win].diff, 'Diff mode outlived the closed diff') end
  print('PASS diff added file: added file shown as added, Ctrl j/k into and out of it, the modified file next to it unaffected, no diff mode left after closing')
  vim.cmd('qa!')
end)
vim.schedule(resume)
