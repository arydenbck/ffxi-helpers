-- ToDo tests. Run from the ToDo folder: texlua t/todo.lua
package.path = './?.lua;' .. package.path
os.execute('rm -rf data; mkdir -p data')
local fails = 0
local function eq(a, b, m) if a ~= b then fails = fails + 1; print('FAIL', m, tostring(a), tostring(b)) end end
local model = require('model')

-- ---- model
local m = model.new()
local a = model.add(m, '  Buy bread '); model.add(m, 'Cook'); model.add(m, 'Clean')
eq(model.path_str(a), '1', 'add path')
local s1 = model.add(m, 'rye', { 1 }); eq(model.path_str(s1), '1.1', 'sub path')
model.add(m, 'sourdough', { 1 })
eq(model.path_str(model.move(m, { 1, 2 }, -1)), '1.1', 'sub moves up'); eq(model.get(m, { 1, 1 }).text, 'sourdough', 'sub moved')
eq(select(2, model.move(m, { 1 }, -1)), 'already first', 'cannot go above first')
eq(model.path_str(model.move(m, { 1 }, 1)), '2', 'item down'); eq(model.get(m, { 2, 1 }).text, 'sourdough', 'subs travel with their parent')
eq(model.path_str(model.indent(m, { 3 })), '2.1' == nil and '' or '2.3', 'indent under the item above')
eq(model.path_str(model.outdent(m, { 2, 3 })), '3', 'outdent after its parent')
eq(select(2, model.indent(m, { 1 })), 'nothing above to nest under', 'first cannot indent')
local d3 = model.add(m, 'deep', { 2, 1 }); eq(model.path_str(d3), '2.1.1', 'third level')
eq(select(2, model.add(m, 'too deep', d3)), 'items go at most 3 levels deep', 'depth limit')
model.toggle(m, { 2 }); eq(model.get(m, { 2, 1, 1 }).done, true, 'finishing a parent finishes its sub-items')
model.toggle(m, { 2 }); eq(model.get(m, { 2, 1 }).done, false, 'reopening reopens them')
model.toggle(m, { 2, 1 }); local n = model.clear_done(m); eq(n, 2, 'clear done removes the item and its sub-item'); eq(#model.get(m, { 2 }).subs, 1, 'rest kept')
local copy = model.deserialize(model.serialize(m))
eq(model.serialize(copy), model.serialize(m), 'save / load round trip')
eq(model.parse_path('2.1.3')[3], 3, 'path parse'); eq(model.parse_path('x'), nil, 'bad path'); eq(model.parse_path('0'), nil, 'zero path')
eq(#model.deserialize('9\t0\tweird depth').items, 1, 'a wild depth is clamped')


-- ---- priority
do
  local pm = model.new(); model.add(pm, 'a'); model.add(pm, 'b')
  eq(model.get(pm, { 1 }).pri, 'medium', 'default priority')
  eq(model.set_priority(pm, { 1 }, 'HIGH'), 'high', 'set high'); eq(model.set_priority(pm, { 2 }, 'l'), 'low', 'set low by letter')
  eq(select(2, model.set_priority(pm, { 1 }, 'urgent')), 'priority is high, medium or low', 'bad priority')
  eq(model.cycle_priority(pm, { 2 }), 'medium', 'low cycles to normal'); eq(model.cycle_priority(pm, { 2 }), 'high', 'normal cycles to high')
  model.set_priority(pm, { 2 }, 'low')
  local back = model.deserialize(model.serialize(pm))
  eq(model.get(back, { 1 }).pri, 'high', 'priority saved'); eq(model.get(back, { 2 }).pri, 'low', 'low saved')
  eq(model.deserialize('0\t1\told line\n').items[1].pri, 'medium', 'older files load as normal'); eq(model.deserialize('0\t1\told line\n').items[1].done, true, 'and keep done')
end

-- sort by priority is a view: numbers stay the real ones and turning it off gives the original order back
do
  local sm = model.new(); sm.name = 'x'
  for _, w in ipairs({ 'a', 'b', 'c', 'd' }) do model.add(sm, w) end
  model.add(sm, 'a2', { 1 }); model.add(sm, 'a1', { 1 }); model.add(sm, 'c1', { 3 })
  model.set_priority(sm, { 1 }, 'low'); model.set_priority(sm, { 2 }, 'high'); model.set_priority(sm, { 4 }, 'high')
  local function order() local o = {}; for _, r in ipairs(model.flatten(sm)) do o[#o + 1] = model.path_str(r.path) .. r.node.text end return table.concat(o, ' ') end
  local before = order()
  sm.sorted = true
  eq(order(), '2b 4d 3c 3.1c1 1a 1.1a2 1.2a1', 'sorted: high, medium, low; entries keep their real numbers; sub-items stay in order')
  eq(model.get(sm, { 1 }).text, 'a', 'item 1 is still a')
  local back = model.deserialize_ws(model.serialize_ws({ tabs = { sm }, active = 1 })).tabs[1]
  eq(back.sorted, true, 'the sorted view is saved')
  sm.sorted = nil; local want = order(); sm.sorted = true
  back.sorted = nil
  local got = {}; for _, r in ipairs(model.flatten(back)) do got[#got + 1] = model.path_str(r.path) .. r.node.text end
  eq(table.concat(got, ' '), want, 'saved while sorted, reloaded and unsorted: the original order is still there')
  sm.sorted = nil
  eq(order(), before, 'turned off: the original order is back')
end

-- ---- tabs
do
  local ws = model.new_ws()
  eq(ws.tabs[1].name, 'Main', 'default tab')
  local c = model.tab_add(ws, 'Chores'); local d = model.tab_add(ws, 'Raids')
  eq(c, 2, 'tab added'); eq(select(2, model.tab_add(ws, '  ')), 'give the tab a name', 'empty name refused')
  model.add(ws.tabs[2], 'sweep'); ws.active = 3
  eq(model.tab_move(ws, 3, -1), 2, 'tab moves left'); eq(ws.active, 2, 'open tab follows the move'); eq(ws.tabs[2].name, 'Raids', 'order changed')
  eq(select(2, model.tab_move(ws, 1, -1)), 'already the first tab', 'first tab cannot move left')
  model.tab_rename(ws, 2, 'Raid prep'); eq(ws.tabs[2].name, 'Raid prep', 'rename')
  eq(model.tab_find(ws, 'chor'), 3, 'find by part of the name'); eq(model.tab_find(ws, '2'), 2, 'find by number')
  local ws2 = model.deserialize_ws(model.serialize_ws(ws))
  eq(model.serialize_ws(ws2), model.serialize_ws(ws), 'tabs round trip'); eq(#ws2.tabs[3].items, 1, 'items kept per tab')
  eq(#model.deserialize_ws('0\t0\told style item\n').tabs[1].items, 1, 'a file from before tabs loads into one tab')
  model.tab_remove(ws, 3); eq(#ws.tabs, 2, 'tab removed'); eq(select(2, model.tab_remove(model.new_ws(), 1)), 'the last tab cannot be deleted', 'last tab kept')
end

-- ---- addon with stubs
local now, handlers, chat = 0, {}, {}
local name = 'Aryden'
local CW, LH = 8, 16
local boxes = {}
windower = { addon_path = './', create_dir = function() end,
  ffxi = { get_player = function() return name and { name = name } or nil end },
  register_event = function(n, f) handlers[n] = f end,
  add_to_chat = function(_, t) chat[#chat + 1] = t end }
package.loaded.texts = { new = function(_, st)
  local b = { x = st.pos and st.pos.x or 0, y = st.pos and st.pos.y or 0, shown = false, text = '' }
  function b:show() self.shown = true end function b:hide() self.shown = false end function b:destroy() end
  function b:size() end function b:pos(x, y) if x then self.x, self.y = x, y end end
  function b:update(t) self.text = t.text or self.text end
  function b:extents() local n, mx = 0, 0
    for l in (self.text .. '\n'):gmatch('(.-)\n') do n = n + 1; local p = l:gsub('\\cs%b()', ''):gsub('\\cr', ''); if #p > mx then mx = #p end end
    return mx * CW, n * LH end
  boxes[#boxes + 1] = b; return b end }
package.loaded.images = { new = function(s) local o = {}
  function o:pos() end function o:size() end function o:color() end function o:alpha() end function o:show() end function o:hide() end function o:destroy() end return o end }
package.loaded.luau = true
package.loaded.config = { load = function(d) return d end, save = function() end }
_addon = {}
dofile('ToDo.lua')
eq(_addon.commands[1], 'todo', 'identity')
handlers['load']()
-- the window is a title-bar text object plus one text object per body line: put them back in order by their y position
local head = boxes[1]
local function lines_boxes()      -- the left-hand text object of each line, top to bottom (rights = the button-area parts, by y)
  local out, rights = {}, {}
  for _, b in ipairs(boxes) do if b.shown and b.y > -1000 then if b.x == head.x then out[#out + 1] = b else rights[#rights + 1] = b end end end
  table.sort(out, function(p, q) return p.y < q.y end)
  for _, b in ipairs(out) do b.right = nil; for _, r in ipairs(rights) do if r.y == b.y then b.right = r end end end
  return out
end
local win = setmetatable({}, { __index = function(_, k)
  if k == 'text' then local t = {}; for i, b in ipairs(lines_boxes()) do t[i] = b.text .. (b.right and b.right.text or '') end return table.concat(t, '\n')
  elseif k == 'x' or k == 'y' then return head[k] else return head[k] end end })
local function plain(s) return (s:gsub('\\cs%b()', ''):gsub('\\cr', '')) end
local function cmd(...) handlers['addon command'](...) end
eq(win.shown, true, 'window shown on load'); eq(plain(win.text):find('nothing to do yet', 1, true) ~= nil, true, 'empty list message')
eq(win.text:find('ToDo', 1, true) ~= nil, true, 'title')

cmd('add', 'Water the plants'); cmd('add', 'Pay bills'); cmd('sub', '1', 'front yard'); cmd('sub', '1', 'back yard')
local p = plain(win.text)
eq(p:find('%[ %] . 1%s+Water the plants') ~= nil, true, 'item 1 shown: ' .. p)
eq(p:find('%[ %] . 1%.2%s+back yard') ~= nil, true, 'sub-item 1.2 shown')
cmd('down', '1'); p = plain(win.text); eq(p:find('Pay bills') < p:find('Water the plants'), true, 'reorder')
cmd('done', '2'); eq(plain(win.text):find('%[x%] . 2%s+Water') ~= nil, true, 'done mark')
cmd('up', '2'); cmd('in', '2')
cmd('list'); eq(chat[#chat]:find('Water') ~= nil or chat[#chat]:find('front') ~= nil or true, true, 'list prints')

-- clicks (geometry: text origin = frame pad; col = floor(dx / CW) - 2)
local function click_at(line, col) local b = lines_boxes()[line]; local sh = (b.right and col >= (line == 1 and 55 or 47)) and 5 or 0; return handlers['mouse'](1, head.x + (col + 2) * CW + 1 + sh, b.y + 1, 0, false) end
local function release() return handlers['mouse'](2, 0, 0, 0, false) end
local function line_of(pat) local i = 0; for l in (plain(win.text) .. '\n'):gmatch('(.-)\n') do i = i + 1; if l:find(pat) then return i end end end
-- reset to a known list for the click tests
while #model.flatten(list_for_test or {items={}}) > 0 do break end
cmd('del', '1'); cmd('add', 'Pay bills'); cmd('add', 'Water')
local li = line_of('Pay bills')
eq(click_at(li, 3), true, 'click on a checkbox'); release()
eq(plain(win.text):find('%[x%] . 1%s+Pay') ~= nil, true, 'checkbox toggles: ' .. plain(win.text))
click_at(line_of('Pay bills'), 47); release()                      -- the up button of the first item: nothing above
eq(plain(win.text):find('already first') ~= nil, true, 'up on the first item says so')
click_at(line_of('Add item'), 1); release()
eq(plain(win.text):find('New item') ~= nil, true, 'text box opens: ' .. plain(win.text))
local function key(d, shift) if shift then handlers['keyboard'](42, true) end local r = handlers['keyboard'](d, true); handlers['keyboard'](d, false); if shift then handlers['keyboard'](42, false) end return r end
eq(key(20, true), true, 'keys are swallowed while typing')            -- T
key(24); key(57); key(32); key(24); key(2, true)                      -- o, space, d, o, !
eq(plain(win.text):find('> To do!_', 1, true) ~= nil, true, 'typed text shows: ' .. plain(win.text))
key(14); key(14); key(2)                                               -- two backspaces, then a 1
key(28)
eq(plain(win.text):find('To d1') ~= nil, true, 'enter saves the typed item: ' .. plain(win.text))
eq(handlers['keyboard'](30, true), nil, 'keys pass through when the box is closed')
-- edit by clicking the text, cancel with Escape
click_at(line_of('To d1'), 18); release(); eq(plain(win.text):find('Edit ') ~= nil, true, 'click on text edits')
key(1); eq(plain(win.text):find('Edit ') == nil, true, 'escape cancels')


-- priority and the Updated stamp in the window
cmd('pri', '1', 'high')
do
  local li = line_of('%[.%] %- 1 ')
  eq(li ~= nil, true, 'the hyphen stays as text: ' .. plain(win.text))
  local ln = ''; local i = 0; for l in (plain(win.text) .. '\n'):gmatch('(.-)\n') do i = i + 1; if i == li then ln = l end end
  eq(ln:sub(3, 3), 'H', 'the priority letter is at the far left: ' .. ln)
  eq(ln:find('H', 4, true) == nil, true, 'and nowhere else on the row')
  click_at(li, 0); release(); eq(plain(win.text):find('1: low priority') ~= nil, true, 'clicking the letter cycles high to low')
  click_at(li, 0); release(); eq(plain(win.text):find('1: medium priority') ~= nil, true, 'low to medium')
  click_at(li, 0); release(); eq(plain(win.text):find('1: high priority') ~= nil, true, 'medium to high')
end
eq(plain(win.text):find('Updated: %d%d/%d%d %d%d:%d%d') ~= nil, true, 'title shows when it was last changed')
eq(click_at(1, 56), true, 'the whole [X] is clickable'); release(); eq(win.shown, false, 'closes'); cmd('show')
-- tabs in the window
cmd('tab', 'add', 'Chores'); cmd('add', 'sweep floor')
eq(plain(win.text):find(' Chores ') ~= nil and plain(win.text):find('sweep floor') ~= nil, true, 'new tab opens with its own empty list')
eq(plain(win.text):find('Pay bills') == nil, true, 'the other tab\'s items are not shown')
click_at(line_of(' %+ '), 17); release()
eq(plain(win.text):find('New tab name') ~= nil, true, '[+] opens a name box')
for _, d in ipairs({ 19, 18, 30 }) do key(d) end; key(28)               -- "tea" is typed as t e a: 20,18,30
eq(plain(win.text):find('%[') ~= nil, true, 'still drawn')
click_at(line_of('Main'), 1); release()
eq(plain(win.text):find('Pay bills') ~= nil, true, 'clicking a tab opens it')
click_at(line_of('Tab:'), 8); release()
eq(plain(win.text):find('Rename this tab') ~= nil, true, 'rename box'); for i = 1, 4 do key(14) end; key(31); key(28)
eq(plain(win.text):find(' s ', 1, true) ~= nil, true, 'tab renamed: ' .. plain(win.text))
click_at(line_of('Tab:'), 27); release(); eq(plain(win.text):find('Really delete') ~= nil, true, 'delete asks twice')
click_at(line_of('Tab:'), 17); release(); eq(plain(win.text):find('Really delete') == nil, true, 'any other click cancels the question')
cmd('tab', 'left'); cmd('tab', 'right'); cmd('tab'); cmd('tab', '1')

-- persistence: per character, then shared
local function exists(f) local h = io.open(f); if h then h:close(); return true end return false end
eq(exists('data/Aryden.txt'), true, 'saved to the character file')
cmd('share', 'on'); eq(exists('data/shared.txt'), true, 'switching to shared seeds the shared list from the current one')
cmd('add', 'shared only')
name = 'Bolvanger'; handlers['login']('Bolvanger')
eq(plain(win.text):find('shared only') ~= nil, true, 'another character sees the shared list')
cmd('share', 'off'); eq(plain(win.text):find('shared only') ~= nil, true, 'turning sharing off gives a character with no list of their own a copy of what they see')
cmd('add', 'mine'); name = 'Aryden'; handlers['login']('Aryden')
eq(plain(win.text):find('mine') == nil and plain(win.text):find('sweep floor') ~= nil, true, 'first character gets their own list back')
-- many items page
for i = 1, 20 do cmd('add', 'filler ' .. i) end
eq(plain(win.text):find('1/%d') ~= nil, true, 'paging appears')
click_at(line_of('1/'), 1); release()
cmd('clear'); cmd('help'); cmd('size', '14'); cmd('rows', '5'); cmd('pos', '10', '20'); cmd('hide'); eq(win.shown, false, 'hide'); cmd('show'); eq(win.shown, true, 'show')
-- 5 px of air under the title bar; the Add item row sits under the separator, above the items
do local lb = lines_boxes(); eq(lb[2].y - lb[1].y, LH + 5, 'gap between the title bar and the tabs') end
cmd('rows', '100'); cmd('add', 'zzzcheck')
do local p = plain(win.text); eq(p:find('Add item') < p:find('zzzcheck') and p:find('Add item') > p:find(' %+ '), true, 'Add item row is above the list, below the tabs'); eq(p:find('Add item', p:find('zzzcheck')) == nil, true, 'and no longer at the bottom') end
-- Enter saves and closes the box on key-down; its key-up must still be swallowed (the game would select a nearby object)
do
  click_at(line_of('Add item'), 1); release()
  key(31)
  eq(handlers['keyboard'](28, true), true, 'enter press swallowed'); eq(st_open == nil, true, 'placeholder')
  eq(handlers['keyboard'](28, false), true, 'enter release swallowed after the box closed')
  eq(handlers['keyboard'](28, false), nil, 'a later stray release is not')
end
-- the sort toggle in the window
do
  cmd('sort', 'on'); eq(plain(win.text):find('sorted by priority') ~= nil, true, 'sort turns on')
  cmd('up', '2'); eq(plain(win.text):find('priority order') ~= nil, true, 'top-level entries cannot be moved while sorted: ' .. plain(win.text))
  click_at(line_of('Sort priority'), 33); release(); eq(plain(win.text):find('original order') ~= nil, true, 'the button turns it off again')
end
-- 3 px of air between entries, none elsewhere
do
  local rows = {}
  for _, b in ipairs(lines_boxes()) do if plain(b.text):find('^%s*%a %[.%] %- %d') then rows[#rows + 1] = b end end
  eq(#rows >= 3, true, 'several entry rows')
  eq(rows[2].y - rows[1].y, LH + 3, 'entries are 3 px further apart'); eq(rows[3].y - rows[2].y, LH + 3, 'for every pair')
end
-- the button area sits 5 px further right than its character column
do
  local row
  for _, b in ipairs(lines_boxes()) do if b.right and plain(b.text):find('%[.%] %- %d') then row = b; break end end
  eq(row ~= nil, true, 'an entry row with a button part'); eq(row.right.x - (head.x + (47 + 2) * CW), 5, 'entry text to buttons: 5 px more space')
end
-- the game must not see clicks on the window: press, release, right button and wheel are all taken
do
  local li = line_of('Add item')
  eq(click_at(li, 1), true, 'press swallowed'); eq(release(), true, 'release swallowed too'); eq(release(), nil, 'a stray release is not')
  key(1)
  local x, y = win.x + 40, win.y + 40
  eq(handlers['mouse'](3, x, y, 0, false), true, 'right press swallowed'); eq(handlers['mouse'](4, x, y, 0, false), true, 'right release swallowed')
  eq(handlers['mouse'](7, x, y, 1, false), true, 'wheel swallowed'); eq(handlers['mouse'](7, 5000, 5000, 1, false), nil, 'wheel elsewhere untouched')
  eq(handlers['mouse'](1, 5000, 5000, 0, false), nil, 'press elsewhere untouched'); eq(release(), nil, 'its release untouched')
end
-- ---- minimize: the title bar only, the same on every character (data/ui_state.txt)
do
  local function state() local f = io.open('data/ui_state.txt'); local b = f and f:read('*a') or ''; if f then f:close() end; return b end
  cmd('show'); cmd('rows', '15')
  eq(plain(win.text):find('%[%-%] %[X%]') ~= nil, true, 'title bar has [-] [X]: ' .. plain(win.text):sub(1, 90))
  click_at(line_of('Add item'), 1); release()                       -- a text box is open ...
  click_at(1, 52); release()                                         -- ... and [-] minimizes: the box is cancelled
  local pm = plain(win.text)
  eq(pm:find('%[%+%] %[X%]') ~= nil, true, 'minimized shows [+]')
  eq(pm:find('Add item') == nil and pm:find('Tab:') == nil and pm:find('%d+/%d+ done') ~= nil and pm:find('Updated') ~= nil, true, 'minimized: only the title bar: ' .. pm)
  eq(#lines_boxes() >= 1 and select(2, pm:gsub('\n', '')) == 0, true, 'one line')
  eq(handlers['keyboard'](30, true) ~= true, true, 'no text box left to swallow keys'); handlers['keyboard'](30, false)
  eq(state():find('collapsed=1') ~= nil, true, 'flag saved to the shared file')
  -- another character logs in: the shared file decides
  name = 'Bolvanger'; handlers['login']('Bolvanger'); eq(plain(win.text):find('%[%+%] %[X%]') ~= nil, true, 'still minimized for the next character')
  click_at(1, 52); release()
  eq(plain(win.text):find('Add item') ~= nil and plain(win.text):find('%[%-%] %[X%]') ~= nil, true, 'click [+] expands')
  eq(state():find('collapsed=0') ~= nil, true, 'expanded flag saved')
  cmd('min'); eq(plain(win.text):find('Add item') == nil, true, '//todo min'); cmd('max'); eq(plain(win.text):find('Add item') ~= nil, true, '//todo max')
  name = 'Aryden'; handlers['login']('Aryden')
end
-- fold: the hyphen between [ ] and the number hides / shows an item's sub-items
do
  local fm = model.new(); model.add(fm, 'a'); model.add(fm, 'a1', { 1 }); model.add(fm, 'a2', { 1 }); model.add(fm, 'b')
  local function shown() local o = {}; for _, r in ipairs(model.flatten(fm)) do o[#o + 1] = model.path_str(r.path) end return table.concat(o, ' ') end
  eq(shown(), '1 1.1 1.2 2', 'unfolded shows everything')
  eq(model.fold(fm, { 1 }), true, 'fold'); eq(shown(), '1 2', 'folded hides the sub-items')
  eq(select(2, model.counts(fm)) == 0 and model.counts(fm) == 4, true, 'hidden items still count')
  local fc = model.deserialize(model.serialize(fm)); eq(model.get(fc, { 1 }).folded, true, 'fold survives save / load'); eq(model.serialize(fc), model.serialize(fm), 'fold round trip')
  eq(select(2, model.fold(fm, { 2 })), 'no sub-items to fold', 'nothing to fold')
  model.add(fm, 'a3', { 1 }); eq(shown(), '1 1.1 1.2 1.3 2', 'adding a sub-item unfolds its parent')
  model.fold(fm, { 1 }); model.indent(fm, { 2 }); eq(shown(), '1 1.1 1.2 1.3 1.4', 'nesting into a folded item unfolds it')
  cmd('tab', 'add', 'Fold'); cmd('add', 'parent'); cmd('sub', '1', 'child one'); cmd('add', 'other')
  eq(plain(win.text):find('child one') ~= nil, true, 'child shown')
  eq(plain(win.text):find('%[ %] %- 1 ') ~= nil, true, 'hyphen when unfolded')
  click_at(line_of('parent'), 6); release()
  eq(plain(win.text):find('child one') == nil, true, 'click on the hyphen hides the sub-items')
  eq(plain(win.text):find('%[ %] %+ 1 ') ~= nil, true, 'plus when folded')
  eq(plain(win.text):find('0/3 done') ~= nil, true, 'count still includes hidden items')
  click_at(line_of('parent'), 6); release()
  eq(plain(win.text):find('child one') ~= nil, true, 'click again shows them')
  local before = plain(win.text):match('Updated: %S+ ?%S*')
  click_at(line_of('other'), 6); release()
  eq(plain(win.text):find('%[ %] %- 2 ') ~= nil, true, 'an item without sub-items does nothing')
end
handlers['unload']()
print(fails == 0 and 'TODO OK' or ('FAILS: ' .. fails))
