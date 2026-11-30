-- Run: nvim --headless '+luafile tests/diff_inline.lua'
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
  local root = vim.fn.tempname() .. '-diff-inline'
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
  for _, name in ipairs({ 'a.txt', 'c.txt' }) do vim.fn.writefile(lines, root .. '/' .. name) end
  git('add', '.')
  git('-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=/dev/null', 'commit', '-qm', 'Fixture')
  local a, c = vim.deepcopy(lines), vim.deepcopy(lines)
  a[5], a[20] = 'changed five', 'changed twenty'
  c[1], c[30] = 'changed first', 'changed last'
  vim.fn.writefile(a, root .. '/a.txt'); vim.fn.writefile(c, root .. '/c.txt')
  vim.cmd.cd(root)
  vim.cmd('DiffviewOpen')
  local view = require('diffview.lib').get_current_view()
  wait(function() return view.cur_entry and view.cur_entry.opened and view.files:len() == 2 end, 'Load files')
  local inline_diff = require('diffview.scene.inline_diff')
  local function diff_windows()
    local count = 0
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(view.tabpage)) do
      if vim.wo[win].diff then count = count + 1 end
    end
    return count
  end
  local function main_buf() return vim.api.nvim_win_get_buf(view.cur_layout:get_main_win().id) end
  assert(view.cur_layout.name == 'diff2_horizontal' and diff_windows() == 2, 'Diffs should start side by side')

  -- Space gi in the diff: one window, deleted lines shown above the changed ones.
  vim.api.nvim_set_current_win(view.cur_layout:get_main_win().id)
  vim.api.nvim_input(' gi')
  wait(function() return view.cur_layout.name == 'diff1_inline' and inline_diff.get_hunks(main_buf()) ~= nil end, 'Space gi -> inline')
  assert(diff_windows() == 0, 'The inline layout should be a single window without diff mode')
  local marks = vim.api.nvim_buf_get_extmarks(main_buf(), -1, 0, -1, { details = true })
  local deleted = false
  for _, mark in ipairs(marks) do
    for _, virt in ipairs(mark[4].virt_lines or {}) do
      for _, chunk in ipairs(virt) do if chunk[1]:find('original 5', 1, true) then deleted = true end end
    end
  end
  assert(deleted, 'The old line should be shown above the change')
  for line = 1, vim.api.nvim_buf_line_count(main_buf()) do
    assert(vim.fn.foldclosed(line) == -1, 'Inline diffs should show the whole file')
  end

  -- Ctrl-j/k walk the changes across files, staying inline.
  vim.api.nvim_set_current_win(view.cur_layout:get_main_win().id)
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  local function jump(key, file, line)
    vim.api.nvim_input(key)
    wait(function()
      return not view.navigating_hunks and view.cur_entry.path == file and vim.fn.line('.') == line
    end, key .. ' -> ' .. file .. ':' .. line)
    assert(view.cur_layout.name == 'diff1_inline', 'Changing files left the inline layout')
  end
  jump('<C-j>', 'a.txt', 5)
  jump('<C-j>', 'a.txt', 20)
  jump('<C-j>', 'c.txt', 1)
  jump('<C-j>', 'c.txt', 30)
  jump('<C-j>', 'a.txt', 5)
  jump('<C-k>', 'c.txt', 30)
  jump('<C-k>', 'c.txt', 1)
  jump('<C-k>', 'a.txt', 20)

  -- Enter in the file panel opens the real file at its first change.
  view.panel:focus()
  wait(function() return view.panel:is_focused() end, 'Focus the file panel')
  local item
  for line = 1, vim.api.nvim_buf_line_count(0) do
    vim.api.nvim_win_set_cursor(0, { line, 0 })
    item = view.panel:get_item_at_cursor()
    if item and item.path == 'a.txt' then break end
  end
  assert(item and item.path == 'a.txt', 'a.txt not in the panel')
  wait(function() return view.cur_entry == item and inline_diff.get_hunks(main_buf()) ~= nil end, 'Panel shows a.txt inline')
  vim.api.nvim_input('<CR>')
  wait(function() return vim.api.nvim_buf_get_name(0) == vim.fn.resolve(root .. '/a.txt') or vim.api.nvim_buf_get_name(0) == root .. '/a.txt' end, 'Enter opens a.txt')
  assert(vim.fn.line('.') == 5, 'Enter should open at the first change, got line ' .. vim.fn.line('.'))

  -- Space gi from the panel switches back to side by side.
  vim.cmd('DiffviewOpen')
  local function panel_ready()
    view = require('diffview.lib').get_current_view()
    if not (view and view.cur_entry and view.cur_entry.opened and view.files:len() == 2) then return false end
    view.panel:focus()
    return view.panel:is_focused() and vim.fn.maparg(' gi', 'n', false, true).desc ~= nil
  end
  wait(panel_ready, 'Reopen with the file panel focused')
  if view.cur_layout.name ~= 'diff1_inline' then
    vim.api.nvim_input(' gi')
    wait(function() return view.cur_layout.name == 'diff1_inline' end, 'Space gi from the panel -> inline')
    wait(panel_ready, 'Focus the file panel again')
  end
  vim.api.nvim_input(' gi')
  wait(function() return view.cur_layout.name == 'diff2_horizontal' and diff_windows() == 2 end, 'Space gi -> side by side')
  assert(vim.v.errmsg == '', vim.v.errmsg)
  vim.cmd('DiffviewClose')
  print('PASS inline diff: Space gi toggles from diff and panel, old lines above changes, whole file, Ctrl-j/k across files, Enter at first change')
  vim.cmd('qa!')
end)
vim.schedule(resume)
