local M = {}

-- The inline layout (Space gi) is one window with diff mode off: its changes come from Diffview's hunk list, not ]c.
local function inline(view)
  return view.cur_layout and view.cur_layout.name == 'diff1_inline'
end

local function inline_rows()
  return vim.tbl_map(function(row) return row + 1 end, require('diffview.scene.inline_diff').hunk_anchor_rows(vim.api.nvim_get_current_buf()))
end

-- Moves the cursor to the next/previous change in the current window, if there is one.
local function move_to_change(view, direction)
  if not inline(view) then return vim.cmd.normal({ direction > 0 and ']c' or '[c', bang = true }) end
  local row, target = vim.fn.line('.'), nil
  for _, line in ipairs(inline_rows()) do
    if direction > 0 and line > row then target = line; break end
    if direction < 0 and line < row then target = line end
  end
  if target then vim.api.nvim_win_set_cursor(0, { target, 0 }) end
end

local function hunks(view)
  if inline(view) then
    local inline_diff = require('diffview.scene.inline_diff')
    vim.wait(1000, function() return inline_diff.get_hunks(vim.api.nvim_get_current_buf()) ~= nil end, 10) -- Rendered asynchronously.
    return inline_rows()
  end
  vim.cmd('diffupdate')
  local starts, inside = {}, false
  local count = vim.api.nvim_buf_line_count(0)
  for line = 1, count do
    local changed = vim.fn.diff_hlID(line, 1) ~= 0 or vim.fn.diff_filler(line) > 0
    if changed and not inside then starts[#starts + 1] = line end
    inside = changed
  end
  if vim.fn.diff_filler(count + 1) > 0 and not inside then starts[#starts + 1] = count end
  return starts
end

function M.jump(direction)
  local view = require('diffview.lib').get_current_view()
  if not view or not (vim.wo.diff or inline(view) and vim.api.nvim_get_current_win() == view.cur_layout:get_main_win().id) then
    vim.cmd.normal({ direction > 0 and ']c' or '[c', bang = true })
    return
  end
  if view.navigating_hunks then return end
  local repetitions = vim.v.count1
  view.navigating_hunks = true
  local async = require('diffview.async')
  async.void(function()
    local ok, err = xpcall(function()
      local files = {}
      if view.files then
        files = view.panel:ordered_file_list() -- Follows the panel's tree order.
      else
        for _, entry in ipairs(view.panel.entries) do
          vim.list_extend(files, entry.files)
        end
      end
      for _ = 1, repetitions do
        local row = vim.fn.line('.')
        move_to_change(view, direction)
        if vim.fn.line('.') == row then
          local index
          for i, file in ipairs(files) do if file == view.cur_entry then index = i; break end end
          if not index then return end
          for step = 1, #files do
            if not vim.api.nvim_tabpage_is_valid(view.tabpage) or vim.api.nvim_get_current_tabpage() ~= view.tabpage then return end
            local file = files[(index - 1 + direction * step) % #files + 1]
            async.await(view:set_file(file, true))
            if vim.api.nvim_get_current_tabpage() ~= view.tabpage then return end
            local starts = hunks(view)
            if #starts > 0 then
              vim.api.nvim_win_set_cursor(0, { direction > 0 and starts[1] or starts[#starts], 0 })
              vim.cmd('normal! zz')
              break
            end
          end
        end
      end
    end, debug.traceback)
    view.navigating_hunks = nil
    if not ok then vim.notify(err, vim.log.levels.ERROR) end
  end)()
end

return M
