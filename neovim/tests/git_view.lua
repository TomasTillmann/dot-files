-- Run: env -u VIRTUAL_ENV nvim --headless '+luafile tests/git_view.lua'
-- Space gg/gm/gb open Diffview with its file panel and side-by-side diff (the panel's cursor picks the diff, Enter opens the file); Space gh/gf history lists in the
-- one editing view with the history graph, Enter on a commit opening the same Diffview; no tab bar, q back, and files picked from a diff opening in
-- the editing view. Real keys throughout.
local runner
local function resume()
  local ok, err = coroutine.resume(runner)
  if not ok then vim.api.nvim_err_writeln(debug.traceback(runner, tostring(err))); vim.cmd('cquit 1') end
end
local function wait(predicate, message)
  local deadline = vim.uv.hrtime() + 15e9
  while not predicate() do
    assert(vim.uv.hrtime() < deadline, message .. (vim.v.errmsg ~= '' and (': ' .. vim.v.errmsg) or ''))
    vim.defer_fn(resume, 20); coroutine.yield()
  end
end
local function settle(ms)
  local ready = vim.uv.hrtime() + (ms or 200) * 1e6
  wait(function() return vim.uv.hrtime() >= ready end, 'Events did not settle')
end
local function keys(input)
  wait(function() return vim.api.nvim_get_mode().mode == 'n' end, 'Normal mode before ' .. input)
  vim.api.nvim_input(input)
  settle(120)
end

runner = coroutine.create(function()
  local ok, err = xpcall(function()
    vim.o.columns, vim.o.lines = 200, 50
    local root = vim.fn.tempname() .. '-git-view'
    vim.fn.mkdir(root .. '/src/app', 'p')
    root = assert(vim.uv.fs_realpath(root))
    local function git(...)
      local result = vim.system({ 'git', '-C', root, ... }, { text = true }):wait()
      assert(result.code == 0, result.stderr)
      return vim.trim(result.stdout)
    end
    local function commit(message)
      git('add', '.')
      git('-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=/dev/null', 'commit', '-qm', message)
      return git('rev-parse', 'HEAD')
    end
    git('init', '-q', '-b', 'main')
    git('config', 'user.name', 'Test'); git('config', 'user.email', 'test@example.invalid')
    vim.fn.writefile({ 'base' }, root .. '/base.txt')
    vim.fn.writefile({ 'local function model()', '  return 1', 'end' }, root .. '/src/app/model.lua')
    vim.fn.writefile({ 'first', 'second', 'git_view_token here' }, root .. '/target.txt')
    commit('Base')
    git('update-ref', 'refs/remotes/origin/main', 'HEAD')
    git('switch', '-qc', 'release')
    vim.fn.writefile({ 'release' }, root .. '/release.txt')
    commit('Release work')
    -- A side branch off release, so the history graph forks.
    git('switch', '-qc', 'side')
    vim.fn.writefile({ 'side' }, root .. '/side.txt')
    commit('Side work')
    git('switch', '-q', 'release')
    git('switch', '-qc', 'feature')
    vim.fn.writefile({ 'feature' }, root .. '/feature.txt')
    vim.fn.writefile({ 'local function model()', '  return 2', 'end' }, root .. '/src/app/model.lua')
    local feature = commit('Feature work')
    local head = feature
    -- Uncommitted: a staged new file, a file with staged and further unstaged edits, and an untracked file.
    vim.fn.writefile({ 'staged' }, root .. '/staged.txt')
    vim.fn.writefile({ 'base staged' }, root .. '/base.txt')
    git('add', 'staged.txt', 'base.txt')
    vim.fn.writefile({ 'base changed' }, root .. '/base.txt')
    vim.fn.writefile({ 'brand new' }, root .. '/new.txt')
    vim.cmd.cd(vim.fn.fnameescape(root))
    vim.cmd.edit(vim.fn.fnameescape(root .. '/target.txt'))
    local editor, target = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()

    local pane = require('preview_pane')
    local function lines() return vim.api.nvim_buf_get_lines(0, 0, -1, false) end
    local function row_of(pattern)
      for row, line in ipairs(lines()) do if line:find(pattern) then return row end end
    end
    local function preview()
      local win = pane.win(vim.api.nvim_get_current_win())
      return win and vim.api.nvim_win_get_buf(win), win
    end
    local function preview_has(text)
      wait(function()
        local buf = preview()
        return buf and table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n'):find(text, 1, true)
      end, 'Preview did not show ' .. text)
    end
    local function view() return require('diffview.lib').get_current_view() end
    local function diff_ready(path)
      wait(function()
        local v = view()
        return v and v.ready and v.cur_entry and (not path or v.cur_entry.path == path) and v.cur_entry.opened
      end, 'Diff of ' .. tostring(path) .. ' did not open')
      settle()
      local v = view()
      assert(#vim.api.nvim_list_tabpages() == 2 and vim.o.showtabline == 0, 'Diff should be one hidden tab')
      assert(v.panel:is_open(), 'Diffview file panel is not open')
      assert(vim.api.nvim_win_is_valid(v.cur_layout.a.id) and vim.api.nvim_win_is_valid(v.cur_layout.b.id), 'Diff is not side by side')
      return v
    end
    local function view_ready() return diff_ready(nil) end
    -- The panel's files as kind:path ('working' or 'staged').
    local function entries(v)
      local found = {}
      for _, entry in ipairs(v.panel:ordered_file_list()) do found[entry.kind .. ':' .. entry.path] = true end
      return found
    end
    -- Real keys: focus the panel and move to the file's row; its diff shows while focus stays in the panel.
    local function panel_move(v, name, path)
      v.panel:focus()
      wait(function() return vim.api.nvim_get_current_win() == v.panel.winid end, 'Panel did not take focus')
      local row
      for index, line in ipairs(vim.api.nvim_buf_get_lines(v.panel.bufid, 0, -1, false)) do
        if line:find(name, 1, true) then row = index; break end
      end
      assert(row, 'Panel has no row for ' .. name)
      keys(row .. 'G')
      diff_ready(path or name)
      assert(vim.api.nvim_get_current_win() == v.panel.winid, 'Moving in the panel took focus away from it')
    end
    local function back_to(buf)
      wait(function() return vim.api.nvim_get_current_buf() == buf and #vim.api.nvim_list_tabpages() == 1 end, 'Did not go back to the file')
      assert(vim.api.nvim_get_current_win() == editor, 'Went back to another window')
    end
    local function in_list(title)
      wait(function() return vim.b.git_view and lines()[1]:find(title, 1, true) end, 'List ' .. title .. ' not shown')
      assert(vim.api.nvim_get_current_win() == editor, 'List is not in the editing window')
      assert(#vim.api.nvim_list_tabpages() == 1, 'List should leave a single tab')
    end
    local function goto_row(pattern)
      local row = assert(row_of(pattern), 'No row matching ' .. pattern .. ' in ' .. table.concat(lines(), '|'))
      vim.api.nvim_win_set_cursor(0, { row, 0 })
      settle(150)
    end

    -- Space gg: Diffview straight away, its file panel on the left listing staged and unstaged files apart, the diff beside it.
    local state = require('telescope.actions.state')
    keys(' gg')
    local v = view_ready()
    assert(v.rev_arg == nil, 'Current changes compare ' .. tostring(v.rev_arg))
    local files = entries(v)
    for _, entry in ipairs({ 'staged:staged.txt', 'staged:base.txt', 'working:base.txt', 'working:new.txt' }) do
      assert(files[entry], 'Current changes lack ' .. entry .. ': ' .. vim.inspect(vim.tbl_keys(files)))
    end
    assert(not files['working:src/app/model.lua'] and not files['staged:src/app/model.lua'], 'Current changes list a committed file')
    -- Moving in the panel shows the file under the cursor; Enter opens the real file at its change.
    panel_move(v, 'new.txt')
    panel_move(v, 'staged.txt')
    keys('<CR>')
    wait(function() return vim.api.nvim_buf_get_name(0) == root .. '/staged.txt' and #vim.api.nvim_list_tabpages() == 1 end, 'Enter did not open the file')
    assert(vim.api.nvim_get_current_win() == editor and vim.bo.buftype == '', 'File did not open in the editing view')
    vim.api.nvim_set_current_buf(target)
    -- q closes the diff and goes back to the file; the same key from the diff does too.
    keys(' gg'); view_ready()
    keys('q')
    back_to(target)
    keys(' gg'); view_ready()
    keys(' gg')
    back_to(target)

    -- Telescope from a diff: the diff closes and the file opens in the one editing view.
    keys(' gg'); view_ready()
    keys(' sg')
    wait(function() return vim.bo.filetype == 'TelescopePrompt' end, 'Space sg did not open a picker')
    vim.api.nvim_input('git_view_token')
    wait(function()
      local picker = state.get_current_picker(vim.api.nvim_get_current_buf())
      local count = 0
      if picker and picker.manager then for _ in picker.manager:iter() do count = count + 1 end end
      return count == 1 and state.get_selected_entry() ~= nil
    end, 'Space sg did not find the token')
    vim.api.nvim_input('<CR>')
    wait(function() return vim.api.nvim_get_current_buf() == target and vim.fn.line('.') == 3 end, 'Picked file did not open')
    settle()
    assert(#vim.api.nvim_list_tabpages() == 1 and vim.api.nvim_get_current_win() == editor, 'File did not open in the editing view')

    -- Ctrl-o in a diff goes back like q; a file jumped to from a pane (gd, :edit) closes the diff and opens full-window, at its line.
    local function left_diff(buf, line)
      wait(function() return #vim.api.nvim_list_tabpages() == 1 and vim.bo.buftype == '' and (not buf or vim.api.nvim_get_current_buf() == buf) end, 'Jump did not leave the diff')
      settle()
      assert(vim.api.nvim_get_current_win() == editor and #vim.api.nvim_tabpage_list_wins(0) == 1, 'Jumped file is not full-window in the editing view')
      if line then assert(vim.fn.line('.') == line, 'Jumped file lost its line: ' .. vim.fn.line('.')) end
    end
    keys(' gg'); v = view_ready()
    v.panel:focus()
    keys('<C-o>')
    left_diff(target)
    keys(' gg'); v = view_ready()
    vim.api.nvim_set_current_win(v.cur_layout.b.id)
    keys('<C-o>')
    left_diff(target)
    keys(' gg'); v = view_ready()
    vim.api.nvim_set_current_win(v.cur_layout.b.id)
    keys(':edit +2 src/app/model.lua<CR>')
    left_diff(vim.fn.bufnr(root .. '/src/app/model.lua'), 2)
    vim.api.nvim_set_current_buf(target)

    -- The diff is a jump: from a file a jump (:edit, gd) took out of it, Ctrl-o steps back through later jumps and then
    -- into the diff where it was left, and once more to where the diff was opened from; Ctrl-i retraces the same steps.
    local model = vim.fn.bufnr(root .. '/src/app/model.lua')
    local function in_diff(path, cursor)
      local d = diff_ready(path)
      wait(function() return vim.api.nvim_get_current_win() == d.cur_layout.b.id end, 'Not back in the diff pane the jump left')
      wait(function() return vim.deep_equal(vim.api.nvim_win_get_cursor(0), cursor) end, 'Not back where the jump left the diff')
    end
    local function at(buf, line)
      wait(function() return #vim.api.nvim_list_tabpages() == 1 and vim.api.nvim_get_current_buf() == buf and vim.fn.line('.') == line end, 'Not at ' .. vim.api.nvim_buf_get_name(buf) .. ':' .. line)
      assert(vim.api.nvim_get_current_win() == editor, 'Jumped outside the editing view')
    end
    vim.api.nvim_win_set_cursor(editor, { 3, 0 })
    keys(' gg'); v = view_ready(); panel_move(v, 'new.txt')
    vim.api.nvim_set_current_win(v.cur_layout.b.id)
    vim.api.nvim_win_set_cursor(0, { 1, 6 })
    keys(':edit +2 src/app/model.lua<CR>')
    left_diff(model, 2)
    keys('G')
    keys('<C-o>'); at(model, 2)
    keys('<C-o>'); in_diff('new.txt', { 1, 6 })
    keys('<C-o>'); at(target, 3)
    keys('<C-i>'); in_diff('new.txt', { 1, 6 })
    keys('<C-i>'); at(model, 2)
    keys('<C-i>'); at(model, 3)
    keys('<C-o>'); at(model, 2)
    keys('<C-o>'); in_diff('new.txt', { 1, 6 })
    keys('q'); at(target, 3)
    -- Diff opened and closed: Ctrl-i goes into it again; with nothing after it, Ctrl-i in the diff stays.
    keys(' gg'); v = view_ready(); panel_move(v, 'new.txt')
    keys('<C-o>'); at(target, 3)
    keys('<C-i>'); v = diff_ready('new.txt')
    wait(function() return vim.api.nvim_get_current_win() == v.panel.winid end, 'Ctrl-i did not return to the file panel')
    keys('<C-i>')
    assert(#vim.api.nvim_list_tabpages() == 2 and require('diffview.lib').get_current_view() == v, 'Ctrl-i left a diff with no jump after it')
    keys('q'); at(target, 3)

    -- Space e from a diff: the tree replaces it, on the diffed file.
    keys(' gg'); v = view_ready(); panel_move(v, 'new.txt')
    keys(' e')
    wait(function() return vim.bo.filetype == 'neo-tree' end, 'Space e from a diff did not open the tree')
    assert(#vim.api.nvim_list_tabpages() == 1 and vim.api.nvim_get_current_win() == editor, 'Tree not in the editing view')
    wait(function() return vim.api.nvim_get_current_line():find('new.txt', 1, true) end, 'Tree did not reveal the diffed file')

    -- Space gm: changes since leaving main, committed and uncommitted; q goes back to the tree.
    keys(' gm')
    v = view_ready()
    assert(v.rev_arg == 'origin/main...HEAD', 'Unexpected comparison ' .. tostring(v.rev_arg))
    files = entries(v)
    for _, path in ipairs({ 'release.txt', 'feature.txt', 'src/app/model.lua', 'base.txt' }) do assert(files['working:' .. path], 'Against main lacks ' .. path) end
    assert(not files['working:new.txt'], 'Against main lists an untracked file')
    panel_move(v, 'model.lua', 'src/app/model.lua')
    keys('q')
    wait(function() return vim.bo.filetype == 'neo-tree' and #vim.api.nvim_list_tabpages() == 1 end, 'q did not go back to the tree')
    -- Enter on a file opens it at its first change (line 2 here).
    keys(' gm'); v = view_ready(); panel_move(v, 'model.lua', 'src/app/model.lua')
    keys('<CR>')
    wait(function() return vim.api.nvim_buf_get_name(0) == root .. '/src/app/model.lua' and #vim.api.nvim_list_tabpages() == 1 end, 'Enter did not open model.lua')
    assert(vim.fn.line('.') == 2, 'model.lua opened at line ' .. vim.fn.line('.'))

    -- Space gb: changes since leaving release, the branch feature was created from.
    vim.api.nvim_set_current_buf(target)
    keys(' gb')
    v = view_ready()
    assert(v.rev_arg == 'release...HEAD', 'Unexpected comparison ' .. tostring(v.rev_arg))
    files = entries(v)
    assert(files['working:feature.txt'] and not files['working:release.txt'], 'Release comparison: ' .. vim.inspect(vim.tbl_keys(files)))
    keys('q')
    back_to(target)

    -- The branch picker Space gb falls back to without a parent branch, with the picker's Git actions disabled.
    require('diff_base').pick()
    wait(function() return vim.bo.filetype == 'TelescopePrompt' end, 'Branch picker did not open')
    vim.api.nvim_input('<C-r>')
    vim.api.nvim_input('^side')
    wait(function()
      local picker = state.get_current_picker(vim.api.nvim_get_current_buf())
      local entry = picker and picker:get_selection()
      return entry and entry.value == 'side'
    end, 'Picker did not select side')
    vim.api.nvim_input('<CR>')
    v = view_ready()
    assert(v.rev_arg == 'side...HEAD', 'Unexpected comparison ' .. tostring(v.rev_arg))
    files = entries(v)
    assert(files['working:feature.txt'] and not files['working:release.txt'] and not files['working:side.txt'], 'Side comparison: ' .. vim.inspect(vim.tbl_keys(files)))
    assert(git('rev-parse', 'HEAD') == head and git('branch', '--show-current') == 'feature', 'Picker changed the repository')
    keys('q')
    back_to(target)

    -- Space gh: every branch as a commit graph, full width without preview, starting on HEAD; a toggles to this branch.
    keys(' gh')
    in_list('History of all branches')
    local history = table.concat(lines(), '\n')
    assert(row_of('%(feature%) Feature work') and row_of('%(side%) Side work') and row_of('Release work') and row_of('Base'), 'History: ' .. history)
    assert(history:find('●', 1, true) and history:find('╱', 1, true), 'History has no graph: ' .. history)
    assert(lines()[vim.fn.line('.')]:find('Feature work', 1, true), 'History did not start on HEAD: ' .. vim.api.nvim_get_current_line())
    settle(150)
    assert(not pane.win(editor) and #vim.api.nvim_tabpage_list_wins(0) == 1, 'History shows a preview')
    local graph_only = 0
    for row, line in ipairs(lines()) do
      if row > 1 and not line:find('^%x+  %d') then graph_only = graph_only + 1 end
    end
    assert(graph_only > 0, 'Expected rows that only draw branch lines: ' .. history)
    keys('gg')
    for _ = 1, #lines() do
      assert(vim.fn.line('.') == 1 or vim.api.nvim_get_current_line():find('^%x+  %d'), 'j stopped on a graph-only row: ' .. vim.api.nvim_get_current_line())
      keys('j')
    end
    keys('gg'); goto_row('Feature work')
    keys('a')
    in_list('History of feature')
    assert(lines()[2]:find('Feature work', 1, true) and not row_of('Side work'), 'Current-branch history: ' .. table.concat(lines(), '|'))
    -- Enter on a commit: its changes in the same Diffview as Space gg; q back to the history on that commit.
    keys('<CR>')
    v = view_ready()
    assert(v.rev_arg and v.rev_arg:find(feature, 1, true), 'Commit diff compares ' .. tostring(v.rev_arg))
    files = entries(v)
    assert(files['working:feature.txt'] and files['working:src/app/model.lua'] and not files['working:base.txt'], 'Commit files: ' .. vim.inspect(vim.tbl_keys(files)))
    panel_move(v, 'model.lua', 'src/app/model.lua')
    keys('q'); in_list('History of feature')
    assert(vim.api.nvim_get_current_line():find('Feature work', 1, true), 'q did not return to the commit')
    keys('a'); in_list('History of all branches')
    keys('q')
    wait(function() return vim.api.nvim_get_current_buf() == target end, 'q from the history did not return to the file')

    -- Space gf: the current file's history; Enter diffs that file in the commit.
    vim.cmd.edit(vim.fn.fnameescape(root .. '/src/app/model.lua'))
    keys(' gf')
    in_list('History of src/app/model.lua')
    assert(lines()[2]:find('Feature work', 1, true) and lines()[3]:find('Base', 1, true) and #lines() == 3, 'File history: ' .. table.concat(lines(), '|'))
    keys('<CR>')
    diff_ready('src/app/model.lua')
    keys('q'); in_list('History of src/app/model.lua')
    keys('q')
    wait(function() return vim.api.nvim_buf_get_name(0) == root .. '/src/app/model.lua' end, 'q did not return to model.lua')

    assert(vim.v.errmsg == '', vim.v.errmsg)
    vim.fn.delete(root, 'rf')
    print('PASS git view: Space gg/gm/gb open Diffview with its file panel, moving in the panel shows the file under the cursor, Enter opens the real file, history lists with branch graph, commits in the same Diffview, no tab bar, q back, picks from diffs open in place')
  end, debug.traceback)
  if not ok then vim.api.nvim_err_writeln(err) end
  vim.cmd(ok and 'qa!' or 'cquit 1')
end)

vim.schedule(resume)
