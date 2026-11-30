-- Git changes and history. Space gg current changes, Space gm changes against main and Space gb against the branch this one
-- was created from (else a picked one) open Diffview straight away: its file panel on the left, the side-by-side diff of the
-- selected file on the right, Enter in the panel switching files. Space gh commit history and Space gf history of the current
-- file are full-width lists in the one editing view, like the folder tree; Enter opens the commit in the same Diffview.
-- q goes back.
local M = {}
local pane = require('preview_pane')
local ns = vim.api.nvim_create_namespace('git-view')
local timer = vim.uv.new_timer()
local empty_tree = '4b825dc642cb6eb9a060e54bf8d69288fbee4904'
local max_preview_lines = 20000

M.preview_enabled = true
M.all_branches = true -- Space gh shows every local and remote branch; a toggles to the current branch only.
local lists = {} -- list buffer -> { spec, items (line -> item), back (buffer) }

local function git(root, args)
  local result = vim.system(vim.list_extend({ 'git', '-C', root }, args), { text = true }):wait()
  return result.code == 0 and result.stdout or nil, result
end

-- The repository of the file being edited, else of the working directory.
local function repository()
  local list = lists[vim.api.nvim_get_current_buf()]
  if list then return list.spec.root end
  local view = package.loaded['diffview.lib'] and require('diffview.lib').get_current_view()
  if view then return view.adapter.ctx.toplevel end
  local file = vim.bo.buftype == '' and vim.api.nvim_buf_get_name(0) or ''
  local dir = file ~= '' and vim.fs.dirname(file) or vim.fn.getcwd()
  local out = git(dir, { 'rev-parse', '--show-toplevel' })
  if not out then vim.notify('Not inside a Git repository', vim.log.levels.WARN) end
  return out and vim.trim(out)
end

-- A change list's groups of files: `spec.sections`, else one group between `base` and `target` (a commit, or the
-- working tree when nil).
local function sections_of(spec)
  return spec.sections or { { revs = { spec.base, spec.target }, diff = spec.diff, untracked = spec.untracked } }
end

-- Changed files of one section, with line counts.
local function changed_files(root, section)
  local revs = section.revs
  local status = git(root, vim.list_extend({ 'diff', '-M', '-z', '--name-status' }, revs)) or ''
  local counts = git(root, vim.list_extend({ 'diff', '-M', '-z', '--numstat' }, revs)) or ''
  local files, by_path = {}, {}
  local tokens = vim.split(status, '\0', { trimempty = true })
  local i = 1
  while i <= #tokens do
    local letter = tokens[i]:sub(1, 1)
    local file = { status = letter }
    if letter == 'R' or letter == 'C' then
      file.old, file.path, i = tokens[i + 1], tokens[i + 2], i + 3
    else
      file.path, i = tokens[i + 1], i + 2
    end
    files[#files + 1], by_path[file.path] = file, file
  end
  tokens = vim.split(counts, '\0', { trimempty = true })
  i = 1
  while i <= #tokens do
    local added, removed, path = tokens[i]:match('^(%S+)\t(%S+)\t(.*)$')
    if path == '' then path, i = tokens[i + 2], i + 3 else i = i + 1 end
    local file = by_path[path or '']
    if file then file.added, file.removed = tonumber(added), tonumber(removed) end
  end
  if section.untracked then
    for _, path in ipairs(vim.split(git(root, { 'ls-files', '--others', '--exclude-standard', '-z' }) or '', '\0', { trimempty = true })) do
      if not by_path[path] then files[#files + 1] = { status = '?', path = path, untracked = true } end
    end
  end
  return files
end

local status_hl = { A = 'Added', ['?'] = 'Added', M = 'Changed', R = 'Changed', C = 'Changed', T = 'Changed', D = 'Removed', U = 'DiagnosticError' }

-- Renders `files` of `section` as a tree with single-child folders joined (src/app/models/), folders first.
local function render_files(section, files, lines, marks, items)
  local tree = { dirs = {}, files = {} }
  for _, file in ipairs(files) do
    local node, parts = tree, vim.split(file.path, '/')
    for depth = 1, #parts - 1 do
      local path = table.concat(parts, '/', 1, depth)
      node.dirs[parts[depth]] = node.dirs[parts[depth]] or { name = parts[depth], path = path, dirs = {}, files = {} }
      node = node.dirs[parts[depth]]
    end
    node.files[#node.files + 1] = file
  end
  local devicons_ok, devicons = pcall(require, 'nvim-web-devicons')
  local function mark(col, end_col, hl) marks[#marks + 1] = { #lines, col, end_col, hl } end
  local function walk(node, indent)
    local names = vim.tbl_keys(node.dirs)
    table.sort(names)
    for _, name in ipairs(names) do
      local dir = node.dirs[name]
      local label = dir.name
      while #dir.files == 0 and vim.tbl_count(dir.dirs) == 1 do
        local _, only = next(dir.dirs)
        label, dir = label .. '/' .. only.name, only
      end
      local prefix = indent .. '  ' .. ' '
      lines[#lines + 1] = prefix .. label .. '/'
      mark(#indent + 2, #prefix, 'Directory')
      mark(#prefix, #lines[#lines], 'Directory')
      items[#lines] = { kind = 'dir', path = dir.path, section = section }
      walk(dir, indent .. '  ')
    end
    table.sort(node.files, function(a, b) return a.path < b.path end)
    for _, file in ipairs(node.files) do
      local name = vim.fs.basename(file.path)
      local icon, icon_hl = '', 'Normal'
      if devicons_ok then icon, icon_hl = devicons.get_icon(name, name:match('%.([^.]+)$'), { default = true }) end
      local prefix = indent .. file.status .. ' '
      local line = prefix .. icon .. ' ' .. name
      lines[#lines + 1] = line
      mark(#indent, #indent + 1, status_hl[file.status] or 'Changed')
      mark(#prefix, #prefix + #icon, icon_hl)
      if file.old then
        local renamed = '  ← ' .. file.old
        mark(#line, #line + #renamed, 'Comment')
        line = line .. renamed
      end
      if file.added then
        local added, removed = '  +' .. file.added, ' -' .. file.removed
        mark(#line, #line + #added, 'Added')
        mark(#line + #added, #line + #added + #removed, 'Removed')
        line = line .. added .. removed
      end
      lines[#lines] = line
      items[#lines] = { kind = 'file', file = file, section = section }
    end
  end
  walk(tree, '')
end

-- What the cursor is on, kept across refreshes: the same file in the same section, else the same file.
local function item_path(item) return item.file and item.file.path or item.path or item.sha or ('\0' .. item.kind) end
local function item_focus(item) return { section = item.section and item.section.name, path = item_path(item) } end

-- Git's graph colors (per branch, kept along its line) mapped to highlight groups; the commit dots stay uncolored.
local graph_colors = { DiagnosticError = { 31 }, DiagnosticOk = { 32 }, DiagnosticWarn = { 33 }, DiagnosticInfo = { 34 }, Function = { 35 }, DiagnosticHint = { 36 } }
local graph_hl = {}
for group, codes in pairs(graph_colors) do
  for _, code in ipairs(codes) do graph_hl[tostring(code)], graph_hl['1;' .. code] = group, group end
end
local graph_chars = { ['*'] = '●', ['|'] = '│', ['/'] = '╱', ['\\'] = '╲', ['-'] = '─', ['_'] = '_' }

-- Converts git's colored ASCII graph into box-drawing characters with highlights starting at byte `col`.
local function graph(text, row, col, marks)
  local out, group = {}, nil
  local i = 1
  while i <= #text do
    local code, stop = text:match('^\27%[([%d;]*)m()', i)
    if code then
      group = graph_hl[code]
      i = stop
    else
      local char = text:sub(i, i)
      local shown = graph_chars[char] or char
      if group and char ~= ' ' then marks[#marks + 1] = { row, col, col + #shown, group } end
      out[#out + 1] = shown
      col = col + #shown
      i = i + 1
    end
  end
  return (table.concat(out):gsub('%s+$', ''))
end

local function render_log(spec, lines, marks, items)
  local args = { 'log', '--color=always', '--format=%x1e%H%x1f%h%x1f%ad%x1f%an%x1f%s%x1f%D', '--date=short', '-n', '2000' }
  if spec.path then -- One file's history is one line of commits; git's graph would only add "..." rows.
    vim.list_extend(args, { '--follow', '--', spec.path })
  else
    args[#args + 1] = '--graph'
    if spec.all then vim.list_extend(args, { '--branches', '--remotes', 'HEAD' }) end
  end
  local out = git(spec.root, args) or ''
  local count = 0
  local blank = (' '):rep(8 + 2 + 10 + 2 + 16 + 2)
  for record in out:gmatch('[^\n]+') do
    local row = #lines + 1
    local graph_text, fields = record:match('^(.-)\30(.*)$')
    if not fields then -- A line of the graph between commits.
      lines[row] = blank .. graph(record, row, #blank, marks)
    else
      local full, short, date, author, subject, refs = unpack(vim.split(fields, '\31'))
      author = vim.fn.strcharpart(author, 0, 16)
      local line = ('%s  %s  %s%s  '):format(short, date, author, (' '):rep(16 - vim.fn.strchars(author)))
      marks[#marks + 1] = { row, 0, #short, 'Identifier' }
      marks[#marks + 1] = { row, #short + 2, #short + 12, 'Comment' }
      marks[#marks + 1] = { row, #short + 14, #line, 'Special' }
      line = line .. graph(spec.path and '*' or graph_text, row, #line, marks) .. ' '
      if refs ~= '' then
        local decoration = '(' .. refs:gsub('HEAD %-> ', ''):gsub('tag: ', '') .. ') '
        marks[#marks + 1] = { row, #line, #line + #decoration - 1, 'Constant' }
        line = line .. decoration
      end
      lines[row] = line .. subject
      items[row] = { kind = 'commit', sha = full, short = short, head = refs:find('HEAD') ~= nil }
      count = count + 1
    end
  end
  if count == 0 then lines[#lines + 1] = '  No commits' ; marks[#marks + 1] = { #lines, 0, #lines[#lines], 'Comment' } end
  return count
end

local function render(buf, focus)
  local list = lists[buf]
  local spec = list.spec
  local lines, marks, items = { '' }, {}, { { kind = 'header' } }
  local summary
  if spec.kind == 'log' then
    local count = render_log(spec, lines, marks, items)
    summary = (count == 2000 and 'latest ' or '') .. count .. (count == 1 and ' commit' or ' commits')
    if not spec.path then summary = summary .. '  ·  a: ' .. (spec.all and 'current branch only' or 'all branches') end
  else
    local function count(files, added, removed)
      for _, file in ipairs(files) do added, removed = added + (file.added or 0), removed + (file.removed or 0) end
      return added, removed
    end
    local paths, added, removed = {}, 0, 0
    for _, section in ipairs(sections_of(spec)) do
      local files = changed_files(spec.root, section)
      for _, file in ipairs(files) do paths[file.path] = true end
      added, removed = count(files, added, removed)
      if section.title and #files > 0 then
        local section_added, section_removed = count(files, 0, 0)
        lines[#lines + 1] = ' ' .. section.title .. '  ·  ' .. #files .. (#files == 1 and ' file' or ' files') .. '  +' .. section_added .. ' -' .. section_removed
        marks[#marks + 1] = { #lines, 1, #section.title + 1, 'Statement' }
        marks[#marks + 1] = { #lines, #section.title + 1, #lines[#lines], 'Comment' }
        items[#lines] = { kind = 'section', section = section }
      end
      render_files(section, files, lines, marks, items)
    end
    local total = vim.tbl_count(paths)
    if total == 0 then lines[#lines + 1] = '  No changes'; marks[#marks + 1] = { #lines, 0, #lines[#lines], 'Comment' } end
    summary = total .. (total == 1 and ' file' or ' files') .. '  +' .. added .. ' -' .. removed
  end
  lines[1] = ' ' .. spec.title .. '  ·  ' .. summary
  marks[#marks + 1] = { 1, 1, #spec.title + 1, 'Title' }
  marks[#marks + 1] = { 1, #spec.title + 1, #lines[1], 'Comment' }

  local win = vim.fn.bufwinid(buf)
  local previous = win ~= -1 and list.items[vim.api.nvim_win_get_cursor(win)[1]]
  focus = focus or (previous and item_focus(previous))
  list.items = items
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, m in ipairs(marks) do
    pcall(vim.api.nvim_buf_set_extmark, buf, ns, m[1] - 1, m[2], { end_col = m[3], hl_group = m[4] })
  end
  if win ~= -1 then
    local row, row_same_path, row_default
    for line = 2, #lines do
      local item = items[line]
      if item and focus and item_path(item) == focus.path then
        if (item.section and item.section.name) == focus.section then row = line; break end
        row_same_path = row_same_path or line -- Staged or unstaged since: the file in its other section.
      end
      if item and item.head then row_default = line end -- The history starts on the checked-out commit.
      if item and not row_default and (item.kind == 'file' or item.kind == 'commit') then row_default = line end
    end
    row = row or row_same_path or row_default or math.min(#lines, 2)
    vim.api.nvim_win_set_cursor(win, { row, 0 })
  end
end

-- Preview of the item under the cursor, produced by Git asynchronously.
local function preview_command(spec, item)
  if spec.kind == 'log' then
    if item.kind ~= 'commit' then return nil end
    local args = { 'show', '--stat', '--patch', '--format=fuller', item.sha }
    if spec.path then vim.list_extend(args, { '--', spec.path }) end
    return args, 'git', item.short
  end
  if item.kind == 'header' then return vim.list_extend({ 'diff', '-M', '--stat' }, { spec.base, spec.target }), 'git', spec.title end
  local revs = item.section.revs
  if item.kind == 'section' then return vim.list_extend({ 'diff', '-M', '--stat' }, revs), 'git', item.section.title end
  if item.kind == 'dir' then return vim.list_extend(vim.list_extend({ 'diff', '-M' }, revs), { '--', item.path }), 'diff', item.path .. '/' end
  local file = item.file
  if file.untracked then return { 'diff', '--no-index', '--', '/dev/null', file.path }, 'diff', file.path, true end
  local args = vim.list_extend(vim.list_extend({ 'diff', '-M' }, revs), { '--' })
  if file.old then args[#args + 1] = file.old end
  args[#args + 1] = file.path
  return args, 'diff', file.path, true
end

local function item_key(buf, item)
  return lists[buf].spec.name .. ':' .. (item.section and item.section.name or '') .. ':' .. item_path(item)
end

local function update(win, force)
  if not M.preview_enabled or not vim.api.nvim_win_is_valid(win) then return end
  local buf = vim.api.nvim_win_get_buf(win)
  local list = lists[buf]
  if not list then return end
  if list.spec.kind == 'log' then return pane.close(win) end
  local item = list.items[vim.api.nvim_win_get_cursor(win)[1]]
  if not item then return end
  local key = item_key(buf, item)
  if not force and pane.key(win) == key then return end
  local args, filetype, title, single_file = preview_command(list.spec, item)
  if not args then return end
  list.pending = key
  vim.system(vim.list_extend({ 'git', '-C', list.spec.root, '--no-pager', '-c', 'color.ui=never' }, args), { text = true }, vim.schedule_wrap(function(result)
    if list.pending ~= key or not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_buf(win) ~= buf then return end
    list.pending = nil
    local out = result.stdout ~= '' and result.stdout or result.stderr
    local lines = vim.split(out, '\n', { trimempty = false })
    if lines[#lines] == '' then lines[#lines] = nil end
    if single_file then -- The title already names the file: start at the first change.
      for index, line in ipairs(lines) do
        if line:match('^@@') then lines = vim.list_slice(lines, index); break end
      end
    end
    if #lines == 0 then lines = { '(no textual changes)' } end
    if #lines > max_preview_lines then
      lines = vim.list_slice(lines, 1, max_preview_lines)
      lines[#lines + 1] = ('… (preview stops after %d lines)'):format(max_preview_lines)
    end
    pane.show(win, key, lines, {
      title = title,
      filetype = filetype,
      keep = function(owner) return lists[vim.api.nvim_win_get_buf(owner)] ~= nil end,
      on_enter = function(owner) vim.api.nvim_set_current_win(owner); M.select() end,
    })
  end))
end

local diff_origin -- Tab page the diff was opened from.
local diff_name -- Which comparison the open diff is: 'changes', 'against:<base>', or nil for a commit's.
local diff_mark -- The open diff's mark (below).

-- A diff is an entry in the editing window's jump list, so Ctrl-o and Ctrl-i go into and out of it like any jump.
-- While a diff is shown, the window it was opened from holds a mark: a hidden stand-in buffer that remembers the diff
-- (comparison, file, layout, pane, cursor). q and Ctrl-o in the diff jump back from the mark, Ctrl-i forward; a jump
-- that lands on the mark (Ctrl-o/Ctrl-i, going back from a list or the tree) reopens the diff where it was left.
local marks = {} -- mark buffer -> { root, revs, name, path, layout, side ('a', 'b' or 'panel'), cursor }
local enter_mark

local function silently(fn)
  local ignore = vim.o.eventignore
  vim.o.eventignore = 'all'
  local ok, err = pcall(fn)
  vim.o.eventignore = ignore
  assert(ok, err)
end

local function new_mark()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(buf, 'gitdiff://' .. buf)
  vim.bo[buf].modifiable = false
  vim.b[buf].git_diff_mark = true
  marks[buf] = {}
  vim.api.nvim_create_autocmd('BufWipeout', { buffer = buf, callback = function() marks[buf] = nil end })
  vim.api.nvim_create_autocmd('BufWinEnter', { buffer = buf, callback = function() vim.schedule(function() enter_mark(buf) end) end })
  return buf
end

-- The window showing `mark` in the current tab page.
local function mark_window(mark)
  for _, win in ipairs(mark and vim.api.nvim_tabpage_list_wins(0) or {}) do
    if vim.api.nvim_win_get_buf(win) == mark then return win end
  end
end

-- Puts the mark in `win` as the jump after what it shows, which is kept loaded to come back to.
local function hold(win, mark)
  local buf = vim.api.nvim_win_get_buf(win)
  if vim.bo[buf].bufhidden ~= '' and vim.bo[buf].bufhidden ~= 'hide' then vim.bo[buf].bufhidden = 'hide' end
  vim.api.nvim_win_call(win, function() vim.cmd("normal! m'") end)
  silently(function() vim.api.nvim_win_set_buf(win, mark) end)
end

local function launch(state)
  local args = { '-C' .. state.root }
  vim.list_extend(args, state.revs)
  if state.path then args[#args + 1] = '--selected-file=' .. vim.fs.joinpath(state.root, state.path) end
  diff_origin, diff_name = vim.api.nvim_get_current_tabpage(), state.name
  require('diffview').open(args)
end

-- Opens Diffview (file panel and side-by-side diff) in place of what is shown; q returns to it. An open diff is
-- replaced rather than stacked, so going back still lands where the first one was opened from.
local function open_diff(root, revs, path, name)
  local lib = require('diffview.lib')
  local current = lib.get_current_view()
  if current then
    current:close()
    lib.dispose_view(current)
    if diff_origin and vim.api.nvim_tabpage_is_valid(diff_origin) then vim.api.nvim_set_current_tabpage(diff_origin) end
  end
  local win = vim.api.nvim_get_current_win()
  win = pane.owner_of(win) or win
  if not (current and marks[diff_mark]) then
    diff_mark = new_mark()
    if vim.api.nvim_win_get_config(win).relative == '' then hold(win, diff_mark) end
  end
  marks[diff_mark] = { root = root, revs = revs, name = name, path = path }
  launch(marks[diff_mark])
end

-- The same Space g key again in its own diff goes back, like it does in the lists.
local function showing(name)
  return name and diff_name == name and package.loaded['diffview.lib'] and require('diffview.lib').get_current_view() ~= nil
end

-- The first file in `section` (any section when nil) under the folder `path` (anywhere when nil).
local function first_file(list, section, path)
  for line = 1, vim.api.nvim_buf_line_count(0) do
    local item = list.items[line]
    if item and item.kind == 'file' and (not section or item.section == section) and (not path or vim.startswith(item.file.path, path .. '/')) then return item end
  end
end

local show

-- Enter: the diff of the file under the cursor; on a commit, its changes in Diffview like Space gg (just the file's, in a file's history).
function M.select()
  local buf = vim.api.nvim_get_current_buf()
  local list = lists[buf]
  if not list then return end
  local spec = list.spec
  local item = list.items[vim.fn.line('.')]
  if not item then return end
  if spec.kind == 'log' then
    if item.kind ~= 'commit' then return end
    local parent = git(spec.root, { 'rev-parse', '--verify', '--quiet', item.sha .. '^1' })
    parent = parent and vim.trim(parent) or empty_tree
    return open_diff(spec.root, { parent .. '..' .. item.sha }, spec.path)
  end
  local file = item.kind == 'file' and item or first_file(list, item.section, item.kind == 'dir' and item.path or nil)
  if file then open_diff(spec.root, file.section.diff, file.file.path) end
end

-- q: back to what the window showed before the Git lists, or to the folder tree.
function M.back()
  local list = lists[vim.api.nvim_get_current_buf()]
  local back = list and list.back
  if back and vim.api.nvim_buf_is_valid(back) and vim.bo[back].filetype ~= 'neo-tree' then
    vim.api.nvim_win_set_buf(0, back)
  else
    require('neo-tree.command').execute({ source = 'filesystem', position = 'current', dir = list and list.spec.root or vim.fn.getcwd() })
  end
end

-- In the history graph the cursor only stops on commits: rows that only draw branch lines are stepped over.
local function skip_graph_rows(buf)
  local list = lists[buf]
  local row = vim.fn.line('.')
  local last = list.row or row
  list.row = row
  if row == 1 or list.items[row] then return end
  local step = row < last and -1 or 1
  local count = vim.api.nvim_buf_line_count(buf)
  for target = row + step, step > 0 and count or 2, step do
    if list.items[target] then list.row = target; return vim.api.nvim_win_set_cursor(0, { target, 0 }) end
  end
  for target = row - step, step > 0 and 2 or count, -step do
    if list.items[target] then list.row = target; return vim.api.nvim_win_set_cursor(0, { target, 0 }) end
  end
end

local function setup_buffer(buf, kind)
  local function map(lhs, rhs, desc) vim.keymap.set('n', lhs, rhs, { buffer = buf, nowait = true, desc = desc }) end
  map('<CR>', M.select, kind == 'log' and 'Open the commit' or 'Open the diff')
  map('o', M.select, kind == 'log' and 'Open the commit' or 'Open the diff')
  map('q', M.back, 'Back')
  map('R', function() render(buf); update(vim.api.nvim_get_current_win(), true) end, 'Refresh')
  if kind == 'log' then
    map('a', function()
      local spec = lists[buf].spec
      if spec.path then return end
      M.all_branches = not M.all_branches
      lists[buf].spec = M.history_spec(spec.root)
      render(buf)
    end, 'Toggle all branches / current branch')
  else
    map('P', function()
      M.preview_enabled = not M.preview_enabled
      if M.preview_enabled then update(vim.api.nvim_get_current_win(), true) else pane.close(vim.api.nvim_get_current_win()) end
    end, 'Toggle preview')
    map('l', function() pane.focus(vim.api.nvim_get_current_win()) end, 'Move into the preview')
    for lhs, key in pairs({ ['<C-d>'] = '<C-d>', ['<C-u>'] = '<C-u>', ['<C-f>'] = '<C-d>', ['<C-b>'] = '<C-u>' }) do
      map(lhs, function() pane.scroll(vim.api.nvim_get_current_win(), key) end, 'Scroll the preview')
    end
  end
  vim.api.nvim_create_autocmd('CursorMoved', {
    buffer = buf,
    callback = function()
      if kind == 'log' then return skip_graph_rows(buf) end
      local win = vim.api.nvim_get_current_win()
      timer:stop()
      timer:start(30, 0, vim.schedule_wrap(function() update(win) end))
    end,
  })
  -- Coming back from a diff or a file: the changes may have moved on.
  vim.api.nvim_create_autocmd({ 'BufEnter', 'FocusGained' }, {
    buffer = buf,
    callback = function()
      if not lists[buf] or vim.api.nvim_get_current_buf() ~= buf then return end
      render(buf)
      update(vim.api.nvim_get_current_win(), true)
    end,
  })
  vim.api.nvim_create_autocmd('BufWipeout', { buffer = buf, callback = function() lists[buf] = nil end })
end

-- Shows the list described by `spec` in the editing window; the same key in that list goes back.
show = function(spec)
  local in_diff = vim.t.diffview_title ~= nil
  local win = require('search').selection_window()
  if win ~= 0 then vim.api.nvim_set_current_win(win) end
  win = vim.api.nvim_get_current_win()
  local current = vim.api.nvim_get_current_buf()
  local current_list = lists[current]
  if current_list and current_list.spec.name == spec.name then
    if not in_diff and spec.top then return M.back() end
    current_list.spec = spec
    render(current)
    return update(win, true)
  end

  local name = 'gitview://' .. spec.name
  local buf = vim.fn.bufnr('^' .. vim.pesc(name) .. '$')
  if buf == -1 or not lists[buf] then
    if buf ~= -1 then vim.api.nvim_buf_delete(buf, { force = true }) end
    buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(buf, name)
    vim.bo[buf].bufhidden = spec.top and 'hide' or 'wipe'
    vim.b[buf].git_view = true
    lists[buf] = { items = {} }
    setup_buffer(buf, spec.kind)
  end
  local list = lists[buf]
  list.spec = spec
  -- Switching between the top-level lists keeps going back to the file; a commit's files go back to the history.
  list.back = current_list and spec.top and current_list.spec.top and current_list.back or current
  vim.api.nvim_win_set_buf(win, buf)
  vim.bo[buf].filetype = 'gitview'
  for option, value in pairs({ number = false, relativenumber = false, cursorline = true, wrap = false, signcolumn = 'no', foldenable = false, list = false, spell = false, fillchars = 'eob: ' }) do
    vim.api.nvim_set_option_value(option, value, { scope = 'local', win = win })
  end
  render(buf)
  update(win, true)
end

-- Current changes: Diffview's panel lists staged and unstaged (including untracked) files apart.
function M.changes()
  if showing('changes') then return M.close_diff() end
  local root = repository()
  if root then open_diff(root, {}, nil, 'changes') end
end

-- The branch the current one was created from. Git doesn't store it, so: the branch's reflog ("Created from X", or the
-- "checkout: moving from X" that created it) unless it was rebased since; otherwise the branch it forked from last,
-- i.e. the one sharing the most of HEAD's history (fewest HEAD commits it lacks, then fewest of its own on top).
function M.parent_branch(root)
  local branch = vim.trim(git(root, { 'branch', '--show-current' }) or '')
  if branch == '' then return nil end
  local own = { [branch] = true, ['origin/' .. branch] = true }
  local upstream = git(root, { 'rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{upstream}' })
  if upstream then own[vim.trim(upstream)] = true end
  -- Branches HEAD has commits beyond (those containing HEAD would compare empty): name -> { ahead, behind }.
  local refs = git(root, { 'for-each-ref', '--format=%(refname:short)%09%(symref)%09%(ahead-behind:HEAD)', 'refs/heads', 'refs/remotes' }) or ''
  local candidates, best = {}, nil
  for name, symref, ahead, behind in refs:gmatch('([^\t\n]+)\t([^\t\n]*)\t(%d+) (%d+)') do
    ahead, behind = tonumber(ahead), tonumber(behind)
    if symref == '' and not own[name] and behind > 0 then
      candidates[name] = true
      if not best or behind < best.behind or (behind == best.behind and ahead < best.ahead) then
        best = { name = name, ahead = ahead, behind = behind }
      end
    end
  end
  local reflog = git(root, { 'reflog', 'show', '--format=%gs', 'refs/heads/' .. branch, '--' }) or ''
  if not reflog:find('(finish): refs/heads/', 1, true) then -- rebase or pull --rebase
    local created = reflog:match('branch: Created from ([^\n]+)\n?$')
    if created == 'HEAD' then
      local moves = git(root, { 'reflog', 'show', '--format=%gs', 'HEAD', '--' }) or ''
      for from in moves:gmatch('checkout: moving from ([^\n]+) to ' .. vim.pesc(branch) .. '\n') do created = from end
    end
    if created and candidates[created] then return created end
  end
  return best and best.name
end

-- Changes on this branch since it left `base` (main by default), including uncommitted ones.
function M.against(base)
  local root = repository()
  if not root then return end
  if not base then
    for _, candidate in ipairs({ 'origin/main', 'main', 'origin/master', 'master' }) do
      if git(root, { 'rev-parse', '--verify', '--quiet', candidate }) then base = candidate; break end
    end
    if not base then return vim.notify('No main branch found', vim.log.levels.WARN) end
  end
  if showing('against:' .. base) then return M.close_diff() end
  if not git(root, { 'merge-base', base, 'HEAD' }) then return vim.notify('No common history with ' .. base, vim.log.levels.WARN) end
  open_diff(root, { base .. '...HEAD', '--imply-local' }, nil, 'against:' .. base)
end

-- Changes since leaving the branch this one was created from; without one, pick a branch.
function M.against_parent()
  local root = repository()
  if not root then return end
  local parent = M.parent_branch(root)
  if parent then return M.against(parent) end
  vim.notify('No parent branch found; pick one to compare against')
  require('diff_base').pick()
end

function M.history_spec(root)
  local branch = vim.trim(git(root, { 'branch', '--show-current' }) or '')
  local title = M.all_branches and 'History of all branches' or ('History' .. (branch ~= '' and (' of ' .. branch) or ''))
  return { kind = 'log', top = true, name = 'history', root = root, title = title, all = M.all_branches }
end

function M.history()
  local root = repository()
  if root then show(M.history_spec(root)) end
end

function M.file_history()
  local file = vim.bo.buftype == '' and vim.api.nvim_buf_get_name(0) or ''
  if file == '' then return vim.notify('Open a file to see its history', vim.log.levels.WARN) end
  local root = repository()
  if not root then return end
  local path = vim.fs.relpath(vim.uv.fs_realpath(root) or root, vim.uv.fs_realpath(file) or file) or file
  show({ kind = 'log', top = true, name = 'file-history', root = root, title = 'History of ' .. path, path = path })
end

function M.root() return repository() end

-- In Diffview's file panel the file under the cursor is the one shown: moving with j/k switches the diff, focus stays in the panel.
local panel_timer = vim.uv.new_timer()
vim.api.nvim_create_autocmd('FileType', {
  group = vim.api.nvim_create_augroup('git-view-panel', { clear = true }),
  pattern = 'DiffviewFiles',
  callback = function(event)
    vim.api.nvim_create_autocmd('CursorMoved', {
      buffer = event.buf,
      callback = function()
        panel_timer:stop()
        panel_timer:start(30, 0, vim.schedule_wrap(function()
          local view = require('diffview.lib').get_current_view()
          if not view or not view.panel:is_focused() then return end
          local item = view.panel:get_item_at_cursor()
          if item and type(item.collapsed) ~= 'boolean' and item ~= view.cur_entry then view:set_file(item, false) end
        end))
      end,
    })
  end,
})

-- Where the diff is left: its file, layout, the pane in `win` and its cursor. A pane now showing another file (a jump
-- out of it) gives the cursor of the jump's last entry in its own file.
local function remember(view, state, win)
  state.path, state.layout, state.side, state.cursor = view.cur_entry and view.cur_entry.path or state.path, view.cur_layout.name, nil, nil
  if win == view.panel.winid then state.side = 'panel' end
  for _, side in ipairs({ 'a', 'b' }) do
    local side_win = view.cur_layout[side]
    if side_win and side_win.id == win then
      state.side = side
      local file_buf = side_win.file and side_win.file.bufnr
      if vim.api.nvim_win_get_buf(win) == file_buf then
        state.cursor = vim.api.nvim_win_get_cursor(win)
      else
        local jumps = vim.fn.getjumplist(win)[1]
        for i = #jumps, 1, -1 do
          if jumps[i].bufnr == file_buf then state.cursor = { jumps[i].lnum, jumps[i].col }; break end
        end
      end
    end
  end
end

local leaving = false
-- Closes the diff, remembering where it was left, and goes to the window holding its mark. Returns that window (nil
-- for a diff without one, which just goes back to the tab it was opened from), the diffed file and the mark.
local function leave(win)
  local lib = require('diffview.lib')
  local view = lib.get_current_view()
  if not view then return end
  local mark = diff_mark
  local state = marks[mark]
  if state then remember(view, state, win or vim.api.nvim_get_current_win()) end
  local entry, origin = view.cur_entry, diff_origin
  diff_name, diff_mark, leaving = nil, nil, true
  pcall(view.close, view)
  leaving = false
  lib.dispose_view(view)
  if origin and vim.api.nvim_tabpage_is_valid(origin) then vim.api.nvim_set_current_tabpage(origin) end
  local mark_win = state and mark_window(mark)
  if mark_win then vim.api.nvim_set_current_win(mark_win) end
  return mark_win, entry, mark
end

-- Back from a list to the diff: the list goes to the file the diff ended on (a history stays on its commit).
local function relist(entry)
  local buf = vim.api.nvim_get_current_buf()
  if not lists[buf] then return end
  render(buf, entry and lists[buf].spec.kind ~= 'log' and { path = entry.path } or nil)
  update(vim.api.nvim_get_current_win(), true)
end

-- Jumps `count` back (Ctrl-o, -1) or forward (Ctrl-i, 1) in the window holding the mark; back from the first jump
-- goes to the folder tree.
local function jump(win, direction, count, entry, mark)
  local list, index = unpack(vim.fn.getjumplist())
  local steps = direction < 0 and math.min(count, index) or math.min(count, #list - 1 - index)
  if steps > 0 then vim.cmd.normal({ args = { steps .. (direction < 0 and '\15' or '\9') }, bang = true }) end
  if vim.api.nvim_win_get_buf(win) == mark then
    local state = marks[mark]
    require('neo-tree.command').execute({ source = 'filesystem', position = 'current', dir = state and state.root or vim.fn.getcwd() })
  end
  relist(entry)
end

-- q / Ctrl-o in the diff: jump back from it, to where it was opened from.
function M.close_diff()
  local count = vim.v.count1
  local win, entry, mark = leave()
  if win then return jump(win, -1, count, entry, mark) end
  relist(entry)
end

-- Ctrl-i in the diff: jump forward from it, to where Ctrl-o came into it from; nothing when there is no such jump.
function M.forward_diff()
  local count, origin = vim.v.count1, diff_origin
  if not (origin and vim.api.nvim_tabpage_is_valid(origin)) then return end
  local tab = vim.api.nvim_tabpage_get_number(origin)
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(origin)) do
    if diff_mark and vim.api.nvim_win_get_buf(win) == diff_mark then
      local list, index = unpack(vim.fn.getjumplist(win, tab))
      if index + 1 >= #list then return end
      local mark_win, entry, mark = leave()
      if mark_win then jump(mark_win, 1, count, entry, mark) end
      return
    end
  end
end

-- Something opening from the diff (a picked file, a list, the tree): close the diff and return the window to open it
-- in, which holds the mark, so going back from what opens there returns to the diff.
function M.leave_diff() return (leave()) end

-- A diff closed some other way (:DiffviewClose): what it was opened from shows again.
function M.view_closed()
  if leaving then return end
  local mark = diff_mark
  vim.schedule(function()
    if next(require('diffview.lib').views) then return end -- Replaced by a refreshed view (lua/diff_refresh.lua).
    diff_mark, diff_name = nil, nil
    local win = mark_window(mark)
    if win and not vim.t.diffview_title then
      vim.api.nvim_set_current_win(win)
      jump(win, -1, 1, nil, mark)
    end
  end)
end

-- Reopens the diff of a mark where it was left: same file, layout and pane, at the same cursor.
local function restore(view, state)
  local lib = require('diffview.lib')
  local deadline, cycled = vim.uv.now() + 5000, false
  local function step()
    if vim.uv.now() > deadline or lib.get_current_view() ~= view then return end
    local layout = view.cur_layout
    if not (view.ready and view.cur_entry and view.cur_entry.opened and layout) then return vim.defer_fn(step, 20) end
    if state.layout and layout.name ~= state.layout then -- Space gi had switched it to the other layout.
      if not cycled then cycled = true; require('diffview.actions').cycle_layout() end
      return vim.defer_fn(step, 20)
    end
    if state.side == 'panel' then return view.panel:focus() end
    local side_win = layout[state.side or 'b'] or layout.b
    if not (side_win and side_win.id and vim.api.nvim_win_is_valid(side_win.id)) then return vim.defer_fn(step, 20) end
    vim.api.nvim_set_current_win(side_win.id)
    if state.cursor then pcall(vim.api.nvim_win_set_cursor, side_win.id, state.cursor) end
  end
  step()
end

-- A jump landed on a mark: its diff opens again, the window keeping the mark.
enter_mark = function(mark)
  local state = marks[mark]
  if not (state and state.root) or vim.api.nvim_get_current_buf() ~= mark or vim.t.diffview_title then return end
  diff_mark = mark
  launch(state)
  local view = require('diffview.lib').get_current_view()
  if view then restore(view, state) end
end

-- Split windows are only for the diff: a file that lands in one of its windows some other way (gd, :edit) closes the
-- diff and opens full-window in the editing view, at the same place; Ctrl-o goes back into the diff.
vim.api.nvim_create_autocmd('BufWinEnter', {
  group = vim.api.nvim_create_augroup('git-view-leave-diff', { clear = true }),
  callback = function(event)
    if not vim.t.diffview_title or vim.bo[event.buf].buftype ~= '' then return end
    local name = vim.api.nvim_buf_get_name(event.buf)
    if name == '' or vim.startswith(name, 'diffview://') then return end
    local view = require('diffview.lib').get_current_view()
    local win = vim.api.nvim_get_current_win()
    if not view or vim.api.nvim_win_get_config(win).relative ~= '' then return end
    for _, layout_win in ipairs(view.cur_layout and view.cur_layout.windows or {}) do
      if layout_win.id == win and layout_win.file and layout_win.file.bufnr == event.buf then return end -- Diffview showing its own file.
    end
    local next_layout = view.cur_entry and view.cur_entry.layout
    if next_layout and next_layout ~= view.cur_layout then -- Space gi: Diffview building the new layout's windows.
      for _, file in ipairs(next_layout:files()) do
        if file.bufnr == event.buf then return end
      end
    end
    vim.schedule(function()
      if not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_buf(win) ~= event.buf then return end
      local cursor = vim.api.nvim_win_get_cursor(win)
      vim.api.nvim_set_current_win(win)
      local target = require('search').selection_window() -- Closes the diff; the editing view's window.
      vim.api.nvim_set_current_win(target)
      vim.cmd("normal! m'")
      vim.api.nvim_win_set_buf(target, event.buf)
      pcall(vim.api.nvim_win_set_cursor, target, cursor)
    end)
  end,
})

-- The line to open a diffed file at: its first change, read from the diff's right-hand side.
local function diff_line(view, file)
  local right = view.cur_entry == file and view.cur_layout and view.cur_layout.b
  if not (right and right.id and vim.api.nvim_win_is_valid(right.id)) then return nil end
  if view.cur_layout.name == 'diff1_inline' then -- One window, diff mode off: use Diffview's hunk list.
    local row = require('diffview.scene.inline_diff').hunk_anchor_rows(vim.api.nvim_win_get_buf(right.id))[1]
    return row and row + 1
  end
  return vim.api.nvim_win_call(right.id, function()
    if vim.fn.diff_hlID(1, 1) ~= 0 then return 1 end
    local cursor = vim.api.nvim_win_get_cursor(0)
    vim.cmd('keepjumps normal! gg]c')
    local line = vim.fn.line('.')
    vim.api.nvim_win_set_cursor(0, cursor)
    return line
  end)
end

-- Enter in the file panel: close the diff and open the real file in the editing view, at its first change; on a folder, fold it.
function M.open_file()
  local view = require('diffview.lib').get_current_view()
  local item = view and view.panel:get_item_at_cursor()
  if not item then return end
  if type(item.collapsed) == 'boolean' then return view.panel:toggle_item_fold(item) end
  if not vim.uv.fs_stat(item.absolute_path) then return vim.notify('Deleted: ' .. item.path, vim.log.levels.WARN) end
  local line = diff_line(view, item)
  leave()
  vim.cmd.edit(vim.fn.fnameescape(item.absolute_path))
  if line then pcall(vim.api.nvim_win_set_cursor, 0, { line, 0 }) end
end

return M
