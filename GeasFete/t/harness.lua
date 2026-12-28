-- Loads GeasFete.lua against a stand-in for Windower and drives it: login, clicks, commands. Run from the GeasFete folder: texlua t/harness.lua
package.path = './?.lua;' .. package.path
local fails, checks = 0, 0
local function eq(a, b, m) checks = checks + 1; if a ~= b then fails = fails + 1; print('FAIL', m, tostring(a), tostring(b)) end end

os.execute('rm -rf data/progress_* data/inv_* data/geasfete_debug.log ../findall; mkdir -p ../findall/data')
local chat = {}
local handlers = {}
local objs = { texts = {}, images = {} }
local function deepcopy(t) if type(t) ~= 'table' then return t end local c = {} for k, v in pairs(t) do c[k] = deepcopy(v) end return c end

local player = { name = 'Aryden' }
local bags = { inventory = { max = 80, count = 2, [1] = { id = 4100, count = 20 } }, satchel = { max = 80 }, equipment = {}, temporary = { max = 0 } }
local keyitems = { 3000 }
local logged_in = true

_addon = {}
windower = {
  addon_path = './',
  add_to_chat = function(c, s) chat[#chat + 1] = s end,
  create_dir = function(p) os.execute('mkdir -p ' .. p) end,
  get_dir = function(d)
    local out = {}
    local p = io.popen('ls ' .. d .. ' 2>/dev/null')
    if p then for l in p:lines() do out[#out + 1] = l end p:close() end
    return out
  end,
  register_event = function(name, fn) handlers[name] = fn end,
  ffxi = { get_player = function() return logged_in and player or nil end, get_items = function() return bags end, get_key_items = function() return keyitems end,
           get_info = function() return { logged_in = logged_in } end },
}
coroutine.schedule = nil
package.loaded['luau'] = true
local settings_store
package.loaded['config'] = { load = function(d) settings_store = deepcopy(d); return settings_store end, save = function() end }
local function mkobj(kind, props)
  local o = { props = props or {}, shown = false, x = 0, y = 0, w = 10, h = 10, text = '' }
  function o:update(t) if t.text then self.text = t.text end end
  function o:show() self.shown = true end
  function o:hide() self.shown = false end
  function o:pos(x, y) if x then self.x, self.y = x, y end return self.x, self.y end
  function o:size(w, h) if h then self.w, self.h = w, h end end
  function o:color() end
  function o:alpha() end
  function o:destroy() self.dead = true end
  function o:extents()
    local t = self.text:gsub('\\cs%(%d+,%d+,%d+%)', ''):gsub('\\cr', '')
    local n, maxw = 0, 0
    for line in (t .. '\n'):gmatch('(.-)\n') do n = n + 1; if #line > maxw then maxw = #line end end
    return maxw * 8, 16 * n
  end
  objs[kind][#objs[kind] + 1] = o
  return o
end
package.loaded['texts'] = { new = function(fmt, props) return mkobj('texts', props) end }
package.loaded['images'] = { new = function(props) return mkobj('images', props) end }
package.loaded['resources'] = { items = { [4100] = { en = 'Ashweed' }, [4101] = { en = 'Titanite' } }, key_items = { [3000] = { en = 'Primary nazar' } } }

dofile('GeasFete.lua')
eq(#chat, 0, 'no start-up errors printed: ' .. table.concat(chat, ' | '))
for _, ev in ipairs({ 'load', 'login', 'logout', 'unload', 'prerender', 'mouse', 'addon command' }) do eq(type(handlers[ev]), 'function', 'handler ' .. ev) end

handlers.load()
handlers.prerender(); handlers.prerender()
local function text_of_frame()
  local out = {}
  for _, t in ipairs(objs.texts) do if t.shown and t.text ~= '' and t.x > -1000 then out[#out + 1] = t.text end end
  return out
end
local lines = text_of_frame()
eq(#lines > 5, true, 'window drew lines')
eq(lines[1]:find('GeasFete', 1, true) ~= nil, true, 'title drawn')
eq(io.open('data/inv_Aryden.lua') ~= nil, true, 'own snapshot written on load')

-- commands
local function say_since(n) local o = {} for i = n + 1, #chat do o[#o + 1] = chat[i] end return table.concat(o, '\n') end
local n = #chat
handlers['addon command']('done', 'wrathare')
eq(say_since(n):find('Wrathare done', 1, true) ~= nil, true, 'done command: ' .. say_since(n))
eq(io.open('data/progress_Aryden.lua') ~= nil, true, 'progress saved')
n = #chat; handlers['addon command']('done', 'ark', 'angel')
eq(say_since(n):find('matches 5 NMs', 1, true) ~= nil, true, 'ambiguous name asks for more: ' .. say_since(n))
n = #chat; handlers['addon command']('pick', 'Aglaophotis:', 'Silk', 'Cloth')
eq(say_since(n):find('Silk Cloth', 1, true) ~= nil, true, 'pick command: ' .. say_since(n))
n = #chat; handlers['addon command']('need')
eq(say_since(n):find('Darksteel Ingot', 1, true) ~= nil, true, 'need lists shortfalls')
n = #chat; handlers['addon command']('have', 'ashweed')
eq(say_since(n):find('Aryden 20', 1, true) ~= nil, true, 'have: ' .. say_since(n))
n = #chat; handlers['addon command']('have', 'nazar')
eq(say_since(n):find('Primary nazar (key item): yes', 1, true) ~= nil, true, 'key item have: ' .. say_since(n))
n = #chat; handlers['addon command']('reset', 'all')
eq(say_since(n):find('again within 15 seconds', 1, true) ~= nil, true, 'reset asks first')
n = #chat; handlers['addon command']('reset', 'all')
eq(say_since(n):find('reopened', 1, true) ~= nil, true, 'reset confirms: ' .. say_since(n))
n = #chat; handlers['addon command']('diag')
eq(io.open('data/geasfete_debug.log') ~= nil, true, 'diag writes its log')
n = #chat; handlers['addon command']('bogus')
eq(say_since(n):find('//gf', 1, true) ~= nil, true, 'help')

-- mouse: find the checkbox of the first NM and click it. Layout is the stand-in's (8 px per character, 16 per line).
local function find_frame_line(substr)
  for _, t in ipairs(objs.texts) do
    if t.shown and t.x > -1000 and t.text:gsub('\\cs%(%d+,%d+,%d+%)', ''):gsub('\\cr', ''):find(substr, 1, true) then return t end
  end
end
handlers.prerender(); handlers.prerender()
local row = find_frame_line('Aglaophotis')
eq(row ~= nil, true, 'found the Aglaophotis line')
local before_pending
local cx, cy = row.x + 8 * 3.5, row.y + 8      -- the [ ] box: columns 0-2 after the 2-space margin
local swallowed = handlers.mouse(1, cx, cy, 0, false)
eq(swallowed, true, 'click on the window is swallowed')
eq(handlers.mouse(2, cx, cy, 0, false), true, 'release swallowed too')
local row2 = find_frame_line('Aglaophotis')
eq(row2.text:find('[x]', 1, true) ~= nil, true, 'checkbox ticked after click: ' .. row2.text)
eq(handlers.mouse(1, 5, 5, 0, false), nil, 'click outside the window goes to the game')
eq(handlers.mouse(7, cx, cy, 1, false), true, 'wheel over the window is swallowed')
eq(handlers.mouse(3, cx, cy, 0, false), true, 'right click swallowed'); eq(handlers.mouse(4, cx, cy, 0, false), true, 'right release swallowed')
-- tabs
local tabrow = find_frame_line('Rollup')
local tx = tabrow.x + 8 * (2 + 1 + #" Zi'Tah " + 1 + #" Ru'Aun " + 1 + #' Reisenjima ' + 1 + 2)
handlers.mouse(1, tx, tabrow.y + 8, 0, false); handlers.mouse(2, tx, tabrow.y + 8, 0, false)
eq(find_frame_line('Still') == nil and find_frame_line('Item   ') ~= nil, true, 'Rollup tab opened by clicking its tab')
-- group buttons, Clear all, wheel scrolling
local function click_text(substr, col)                       -- click column col (0 = first content column) of the line containing substr
  local r = find_frame_line(substr)
  local x, y = r.x + 8 * (2 + col) + 3, r.y + 8
  handlers.mouse(1, x, y, 0, false); handlers.mouse(2, x, y, 0, false)
end
handlers.mouse(1, tx, tabrow.y + 8, 0, false); handlers.mouse(2, tx, tabrow.y + 8, 0, false)   -- (stay on Rollup: open Zi'Tah again)
local zt = find_frame_line("Zi'Tah"); local zx = zt.x + 8 * 3.5
handlers.mouse(1, zx, zt.y + 8, 0, false); handlers.mouse(2, zx, zt.y + 8, 0, false)
handlers.prerender()
eq(find_frame_line('v T1  Lv119  0/12 done') ~= nil or find_frame_line('v T1  Lv119  1/12 done') ~= nil, true, "back on the Zi'Tah tab with the count beside the group title")
click_text('v T2  Lv125', 49)                                  -- [Complete] on the T2 header
eq(find_frame_line('v T2  Lv125  6/6 done') ~= nil, true, 'Complete ticks the whole group: 6/6')
click_text('v T2  Lv125', 60)                                  -- [Clear] asks first
eq(find_frame_line('v T2  Lv125  6/6 done') ~= nil and find_frame_line('[Sure?]') ~= nil, true, 'first click on Clear only asks')
click_text('v T2  Lv125', 60)
eq(find_frame_line('v T2  Lv125  0/6 done') ~= nil, true, 'second click clears the group')
click_text('v T3  Lv135', 49)
local ca = find_frame_line('Clear all'); eq(ca ~= nil, true, 'Clear all button drawn')
local cx2 = ca.x + 8 * (2 + 36)
local before = find_frame_line('v T3  Lv135  3/3 done') ~= nil
eq(before, true, 'T3 completed')
local function click_clear_all() local r = find_frame_line('Clear all') or find_frame_line('Sure? clears'); local x = r.x + 8 * (2 + 38); handlers.mouse(1, x, r.y + 8, 0, false); handlers.mouse(2, x, r.y + 8, 0, false) end
local r0 = find_frame_line('Hide done'); local xs = r0.x + 8 * (2 + 36)
handlers.mouse(1, xs, r0.y + 8, 0, false); handlers.mouse(2, xs, r0.y + 8, 0, false)
eq(find_frame_line('v T3  Lv135  3/3 done') ~= nil, true, 'Clear all only asks on the first click')
r0 = find_frame_line('Hide done'); handlers.mouse(1, xs, r0.y + 8, 0, false); handlers.mouse(2, xs, r0.y + 8, 0, false)
eq(find_frame_line('v T3  Lv135  0/3 done') ~= nil, true, 'second click clears everything')
-- wheel: scrolls the window and is swallowed
local top = find_frame_line('Hide done')
eq(handlers.mouse(7, top.x + 20, top.y + 8, -1, false), true, 'wheel swallowed while scrolling')
eq(find_frame_line('v T1  Lv119') == nil, true, 'wheel down scrolled the first group out of view')
handlers.mouse(7, top.x + 20, top.y + 8, 5, false)
eq(find_frame_line('v T1  Lv119') ~= nil, true, 'wheel up brings it back')
-- collapse and drag
local function click_head(col) local r = find_frame_line('GeasFete'); local x = r.x + 8 * (2 + col); handlers.mouse(1, x, r.y + 8, 0, false); handlers.mouse(2, x, r.y + 8, 0, false) end
click_head(64); handlers.prerender()
eq(find_frame_line('[+]') ~= nil and find_frame_line('Hide done') == nil, true, 'clicking [-] collapses')
click_head(64); handlers.prerender()
eq(find_frame_line('[-]') ~= nil and find_frame_line('Hide done') ~= nil, true, 'clicking [+] expands again')
handlers['addon command']('min'); handlers.prerender()
handlers['addon command']('max')
handlers.unload()
os.execute('rm -rf data/progress_* data/inv_* data/geasfete_debug.log ../findall')
print(checks .. ' checks, ' .. fails .. ' failures')
os.exit(fails == 0 and 0 or 1)
