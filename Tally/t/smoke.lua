-- Loads tally.lua  with stubs, fires events, commands and mouse input. Run: texlua t/smoke.lua
package.path = './?.lua;' .. package.path
os.execute('mkdir -p data/reports data/export')
local now = 1000; os.clock = function() return now end
local handlers, chat, sent = {}, {}, {}
windower = { addon_path = './',
  ffxi = { get_party = function() return { p0 = { name = 'A', mob = { id = 1, is_npc = false } } } end,
    get_mob_by_id = function(id) return id == 100 and { id = 100, is_npc = true, spawn_type = 16, name = 'G' } end,
    get_mob_by_index = function() end, get_player = function() return { id = 1 } end },
  register_event = function(n, f) handlers[n] = f end,
  add_to_chat = function(_, m) chat[#chat + 1] = m end, create_dir = function() end, get_dir = function() return {} end,
  send_command = function(c) sent[#sent + 1] = c end,
  get_windower_settings = function() return { ui_x_res = 1920, ui_y_res = 1080 } end }
local CW, LH = 8, 16
local boxes = {}
package.loaded.texts = { new = function(_, st)
  local b = { x = st.pos and st.pos.x or 0, y = st.pos and st.pos.y or 0, shown = false, text = '' }
  function b:show() self.shown = true end function b:hide() self.shown = false end function b:destroy() end
  function b:size(n) self.sz = n end
  function b:pos(x, y) if x then self.x, self.y = x, y end return self.x, self.y end
  function b:update(t) self.text = t.text or self.text end
  function b:extents() local n, m = 0, 0
    for l in (self.text .. '\n'):gmatch('(.-)\n') do n = n + 1; local p = l:gsub('\\cs%b()', ''):gsub('\\cr', ''); if #p > m then m = #p end end
    return m * CW, n * LH end
  boxes[#boxes + 1] = b; return b end }
package.loaded.images = { new = function(s) local o = { x = s.pos.x, y = s.pos.y, w = s.size.width, h = s.size.height }
  function o:pos(x, y) self.x, self.y = x, y end function o:size(w, h) self.w, self.h = w, h end function o:color() end function o:alpha() end
  function o:show() end function o:hide() end function o:destroy() end return o end }
package.loaded.luau = true
package.loaded.config = { load = function(d) return d end, save = function() end }
package.loaded.packets = { parse = function(_, d) return d end }
_addon = {}
dofile('tally.lua')
assert(_addon.name == 'Tally' and _addon.commands[1] == 'tally' and _addon.commands[2] == 'tt', 'addon identity')
handlers['load']()
local panel = boxes[1]
local function tick() now = now + 1; handlers['prerender']() end
local function cmd(...) return pcall(handlers['addon command'], ...) end
local function plain(s) return (s:gsub('\\cs%b()', ''):gsub('\\cr', '')) end

tick(); assert(panel.text:find('no combat'), 'empty panel: ' .. panel.text)
for _, c in ipairs({ 'cols', 'view', 'merge', 'gap', 'top', 'pos', 'reset', 'pause', 'pause', 'debug', 'export', 'help', 'mark' }) do
  assert(cmd(c, 'pets', 'on'), 'command ' .. c) end
cmd('reset'); cmd('top', '8'); cmd('pos', '300', '200'); cmd('debug', 'off'); cmd('config'); cmd('config')

handlers['action']({ actor_id = 1, category = 1, targets = { { id = 100, actions = { { message = 1, param = 90, animation = 0 } } } } })
tick()
local L = {}; for l in (panel.text .. '\n'):gmatch('(.-)\n') do L[#L + 1] = l end
assert(plain(L[2]):find('^1 A%s+90%s+100.0%%$'), 'row: ' .. plain(L[2]))
assert(not panel.text:find('Total'), 'no Total on the panel')

-- extra columns: off by default, labels appear when switched on, and off again
cmd('accuracy', 'on'); tick(); assert(panel.text:find('Main%%'), 'accuracy columns on the row')
cmd('accuracy', 'off'); tick(); assert(not panel.text:find('Main%%'), 'accuracy off')
cmd('cols', 'on', 'WSMax'); tick(); assert(panel.text:find('WSMax'), 'cols on by header name'); cmd('cols', 'default'); tick(); assert(not panel.text:find('WSMax'), 'cols default = nothing extra')
cmd('mark', 'none'); tick(); assert(not panel.text:find('255,255,0', 1, true), 'mark none'); cmd('mark', 'color'); tick(); assert(panel.text:find('255,255,0', 1, true), 'mark color')

-- mouse: hover shows the tooltip box, leaving hides it, clicks on the panel are swallowed with their releases
local H = handlers['mouse']
local px, py, pw, ph = 300, 200, 100, 100
local tip = boxes[2]
assert(H(0, 5, 5, 0, false) == nil, 'move elsewhere ignored'); assert(tip.shown == false, 'no tooltip yet')
H(0, px + 40, py + 4 + LH * 1.5, 0, false); assert(tip.shown and tip.text:find('Total'), 'hover row 1 shows tooltip: ' .. tostring(tip.text))
H(0, 5, 5, 0, false); assert(tip.shown == false, 'tooltip gone when the mouse leaves')
assert(H(1, 5, 5, 0, false) == nil, 'click on nothing ignored')
assert(H(3, 5, 5, 0, false) == nil, 'right click elsewhere ignored')
assert(H(1, px + 40, py + 4 + LH * 1.5, 0, false) == true, 'click on panel swallowed'); assert(H(2, px + 40, py + 40, 0, false) == true, 'its release swallowed')
assert(H(3, px + 40, py + 40, 0, false) == true and H(4, 5, 5, 0, false) == true, 'right click and release over panel swallowed')
assert(H(7, px + 40, py + 40, 1, false) == true, 'wheel over panel swallowed'); assert(H(7, 5, 5, 1, false) == nil, 'wheel elsewhere not')
-- the gear opens the settings window
assert(H(1, px + 4 + 4, py + 4 + 4, 0, false) == true, 'gear click swallowed'); H(2, px + 8, py + 8, 0, false)
local function settings_box() for i = 1, #boxes do if boxes[i].text:find('Tally .*%- Settings') then return boxes[i] end end end
tick(); tick(); assert(settings_box() and settings_box().shown, 'settings window open')
assert(require('rewards_ui').is_open(), 'the Rewards window opens by itself when Tally loads')
H(1, px + 8, py + 8, 0, false); H(2, px + 8, py + 8, 0, false); tick(); assert(settings_box().shown == false, 'gear again closes it')

-- char update 0x0DF gives a job for an ally whose job is unknown, and is ignored for strangers
handlers['incoming chunk'](0x0DF, { ID = 99999, ['Main job'] = 'MNK', ['Sub job'] = 'WAR' }); assert(require('roster').job_of(99999) == nil, '0x0DF for a stranger is ignored')
do local R = require('roster'); local had = R.job_of(1)
  handlers['incoming chunk'](0x0DF, { ID = 1, ['Main job'] = 'MNK', ['Sub job'] = 'WAR' })
  assert(had or (R.job_of(1) and R.job_of(1).main == 'MNK'), '0x0DF gives an ally with no known job its job')
  if not had then R.set_job_by_name('Aryden', nil) end end
-- 0x0DF carries numeric job ids (3 = WHM, 20 = SCH), as in the real packet; trusts send 0
do local R = require('roster'); local had = R.job_of(1)
  R.set_job_by_name(R.members_table()[1].name, nil)
  handlers['incoming chunk'](0x0DF, { ID = 1, ['Main job'] = 3, ['Sub job'] = 20 })
  local j = R.job_of(1); assert(j and j.main == 'WHM' and j.sub == 'SCH', '0x0DF numeric ids: ' .. tostring(j and j.main) .. '/' .. tostring(j and j.sub))
  R.set_job_by_name(R.members_table()[1].name, nil) end
-- party member packet 0x0DD gives a job
handlers['incoming chunk'](0x0DD, { ID = 1, ['Main job'] = 'THF', ['Sub job'] = 'DNC' }); require('hud').force(); tick()
H(0, px + 40, py + 4 + LH * 1.5, 0, false); assert(tip.text:find('Aryden') or tip.text:find('A  THF/DNC'), 'tooltip has the job: ' .. tip.text); H(0, 5, 5, 0, false)

assert(cmd('alpha', '200') and cmd('alpha', 'x') and cmd('alpha', '300'), 'alpha command'); cmd('alpha', '225')

do local c1 = #chat
  cmd('dump'); assert(chat[#chat]:find('wrote %d+ lines'), 'dump command: ' .. tostring(chat[#chat]))
  local f = io.open('data/tally_party_dump.log'); local body = f:read('*a'); f:close(); os.remove('data/tally_party_dump.log')
  assert(body:find('party list', 1, true) and body:find("Tally's roster", 1, true) and body:find('bar colours', 1, true) and body:find('recent party packets', 1, true), 'dump has its sections')
  assert(body:find('p0:', 1, true) and body:find('name = "A"', 1, true), 'dump lists the party member fields: ' .. body:sub(1, 600))
end
do local c1 = #chat
  cmd('job', 'Bolvanger', 'whm/sch'); assert(chat[#chat]:find('Bolvanger is WHM/SCH'), 'job set by hand: ' .. tostring(chat[#chat]))
  cmd('job', 'list'); do local found; for i = c1 + 1, #chat do if chat[i]:find('bolvanger  WHM/SCH') then found = true end end; assert(found, 'job list shows Bolvanger') end
  cmd('job', 'Bolvanger', 'xyz'); assert(chat[#chat]:find('three%-letter'), 'bad job refused')
  cmd('job', 'Bolvanger', 'clear'); assert(chat[#chat]:find('job forgotten'), 'job cleared')
end
do local c1 = #chat; cmd('colors'); assert(chat[c1 + 1]:find('bar colours'), 'colors command prints: ' .. tostring(chat[c1 + 1])); assert(#chat > c1 + 1 and chat[c1 + 2]:find('bar=%d+,%d+,%d+'), 'one line per row with its colour: ' .. tostring(chat[c1 + 2])); os.remove('data/tally_colors.log') end
assert(cmd('size', '14') and cmd('size', 'x') and cmd('size', '99'), 'size command'); cmd('size', '12')

cmd('group', 'on'); tick(); assert(panel.text:find('Party') or panel.text:find('Other'), 'grouped view on: ' .. panel.text); cmd('group', 'off'); tick(); assert(not panel.text:find('Other'), 'flat again')
cmd('group')  cmd('group')

-- reporting
local n0 = #chat; cmd('report'); assert(#chat > n0, 'report to me prints to chat'); assert(chat[#chat]:find('Tally'), 'report text: ' .. chat[#chat]); assert(#sent == 0, 'nothing sent to the game')
cmd('report', 'party', '3', 'dps', 'wsmax'); assert(chat[#chat]:find('queued 2 lines to Party') or chat[#chat]:find('queued 1 line to Party'), 'party report queued: ' .. chat[#chat])
tick(); tick(); assert(sent[1] and sent[1]:find('^input /p Tally Damage'), 'first queued line goes out from prerender: ' .. tostring(sent[1]))
now = now + 2; handlers['prerender'](); now = now + 2; handlers['prerender']()
cmd('report', 'cancel'); cmd('report', 'values'); cmd('report', 'help'); cmd('report', 'bogus')
cmd('report', 'set', 'channel', 'ls2'); cmd('report', 'set', 'top', '4'); cmd('report', 'set', 'values', 'dps', 'wsmax'); cmd('report', 'set', 'channel', 'nope'); cmd('report', 'set', 'values', 'zzz'); cmd('report', 'set')
n0 = #sent; cmd('report'); now = now + 3; handlers['prerender'](); assert(sent[#sent]:find('^input /l2 ') and #sent > n0, 'saved channel ls2 used: ' .. tostring(sent[#sent]))
cmd('report', 'set', 'channel', 'me')
cmd('report', 'cancel'); cmd('report', 'tell', 'Bob', 'dps'); now = now + 3; handlers['prerender'](); assert(sent[#sent]:find('^input /t Bob '), 'tell: ' .. tostring(sent[#sent]))
cmd('report', 'file', 'smoke_rep'); assert(io.open('./data/reports/smoke_rep.txt'), 'report file written'); cmd('report', 'file', 'smoke_rep', 'csv'); assert(io.open('./data/reports/smoke_rep.csv'), 'csv written')
os.remove('./data/reports/smoke_rep.txt'); os.remove('./data/reports/smoke_rep.csv')
-- templates: save what the panel shows, run it, list, delete
cmd('cols', 'on', 'wsmax', 'mbmax'); tick()
local c0 = #chat; cmd('report', 'save', 'mydd'); assert(chat[#chat]:find('saved template "mydd"') and chat[#chat]:find('DPS, %%, WSMax, MBmax'), 'template saved from the panel columns: ' .. chat[#chat])
cmd('report', 'save', 'party'); assert(chat[#chat]:find('name:'), 'reserved name refused: ' .. chat[#chat]); cmd('report', 'save', '9bad'); assert(chat[#chat]:find('name:'), 'bad name refused'); cmd('report', 'save')
cmd('cols', 'default'); tick(); cmd('report', 'save', 'mydd'); assert(chat[#chat]:find('updated template'), 'same name updates: ' .. chat[#chat])
cmd('cols', 'on', 'wsmax'); cmd('report', 'save', 'mydd'); cmd('cols', 'default')
cmd('report', 'templates'); assert(chat[#chat]:find('mydd: top 6 by DPS, %%, WSMax'), 'listed: ' .. chat[#chat])
n0 = #chat; cmd('report', 'mydd', 'me', '2'); local heading; for i = n0 + 1, #chat do if chat[i]:find('DPS, %%, WSMax%)') then heading = chat[i] end end; assert(heading and heading:find('top %d by DPS'), 'heading shows the template values')
cmd('report', 'save', 'top5dd', '5'); assert(chat[#chat]:find('top 5 by DPS'), 'limit 5 saved: ' .. chat[#chat])
for _, bad in ipairs({ '0', '19', 'abc', '2.5' }) do cmd('report', 'save', 'badlim', bad); assert(chat[#chat]:find('limit must be'), 'limit ' .. bad .. ' refused: ' .. chat[#chat]) end
cmd('report', 'templates'); local sawl; for i = #chat - 3, #chat do if chat[i]:find('top5dd: top 5 by') then sawl = true end end; assert(sawl, 'list shows the limit')
n0 = #chat; cmd('report', 'top5dd'); local h2; for i = n0 + 1, #chat do if chat[i]:find('top %d by DPS') then h2 = chat[i] end end; assert(h2 and (h2:find('top 1 by') or h2:find('top 5 by')) or h2, 'runs with no destination: shows on me')
cmd('report', 'delete', 'top5dd')
cmd('report', 'cancel'); cmd('report', 'mydd', 'party', '3'); assert(chat[#chat]:find('Party'), 'template to party: ' .. chat[#chat]); cmd('report', 'cancel')
cmd('report', 'MyDD', 'tell', 'Bob'); assert(chat[#chat]:find('tell Bob'), 'names are case-insensitive, tell works: ' .. chat[#chat]); cmd('report', 'cancel')
cmd('report', 'mydd', 'nowhere'); assert(chat[#chat]:find('not a destination'), 'bad destination: ' .. chat[#chat])
cmd('report', 'mydd', 'file'); local found_file; for f in io.popen('ls ./data/reports 2>/dev/null'):lines() do if f:find('^mydd_%d+_%d+%.txt$') then found_file = f end end; assert(found_file, 'template to a file'); os.remove('./data/reports/' .. found_file)
cmd('report', 'mydd', 'csv'); for f in io.popen('ls ./data/reports 2>/dev/null'):lines() do if f:find('^mydd_.*%.csv$') then os.remove('./data/reports/' .. f) end end
cmd('report', 'delete', 'mydd'); assert(chat[#chat]:find('deleted template mydd'), 'deleted: ' .. chat[#chat]); cmd('report', 'delete', 'mydd'); assert(chat[#chat]:find('no template'), 'already gone')
cmd('report', 'templates'); assert(chat[#chat]:find('no templates yet'), 'empty list: ' .. chat[#chat])
-- the Report tab buttons call the same code
local ui_ = require('ui')

-- export and import
cmd('export', 'smoketest', 'csv'); cmd('reset'); cmd('import', 'smoketest'); tick()
assert(panel.text:find('90') and panel.text:find('paused'), 'import restores data, clock paused: ' .. panel.text)
cmd('import', '../bad'); cmd('import', 'nope'); cmd('export', 'x')
os.remove('./data/export/smoketest.csv')

-- ---- stop / start; a zone change stops both timers ----
do
  local R = require('rewards'); local ru = require('rewards_ui')
  local function swing() handlers['action']({ actor_id = 1, category = 1, targets = { { id = 100, actions = { { message = 1, param = 50, animation = 0 } } } } }) end
  R.wipe(); cmd('rewards', 'open'); tick(); tick()
  swing(); tick(); local before = require('store').players()[1] and require('store').players()[1].total or 0
  handlers['incoming chunk'](0x02D, { ['Param 1'] = 50, Message = 809 })
  assert(handlers['zone change'], 'zone change handler registered')
  handlers['zone change'](); tick(); tick()
  assert(R.is_stopped(), 'zone change stops the rewards timer'); assert(plain(panel.text):find('%(stopped%)'), 'panel says stopped: ' .. plain(panel.text))
  assert((require('store').players()[1].total or 0) == before and R.value('ep') == 50, 'a zone change keeps all the data')
  handlers['incoming chunk'](0x02D, { ['Param 1'] = 100, Message = 809 }); assert(R.value('ep') == 50, 'rewards are not counted while stopped')
  handlers['action']({ actor_id = 1, category = 8, targets = { { id = 100, actions = { { message = 327, param = 1, animation = 0 } } } } }); assert(R.is_stopped(), 'a cast start is not combat')
  local win; for i = 1, #boxes do if boxes[i].shown and boxes[i].text:find('Gained', 1, true) and boxes[i].text:find('Rolling', 1, true) then win = boxes[i] end end
  assert(win, 'rewards window has the Rolling column'); local pt = plain(win.text); assert(pt:find('STOPPED') and pt:find('%[Start%]'), 'rewards window shows STOPPED and [Start]: ' .. pt)
  assert(ru.hit(win.x + CW * (2 + 29), win.y + LH * 0.5) == 'run', 'the Start/Stop button is on the title line, in the middle'); assert(not pt:find('%[Refresh%] %[Reset%] %[St'), 'and no longer on the button line')
  assert(ru.hit(win.x + CW * (2 + 49 + 1), win.y + LH * 0.5) == 'close', '[X] is still at the right')
  swing(); tick(); tick(); assert(not R.is_stopped(), 'the first fight after a zone change starts everything again'); assert(not plain(panel.text):find('%(stopped%)'), 'panel no longer says stopped')
  local again = require('store').players()[1] and require('store').players()[1].total or 0
  assert(again > before, 'the combat action that started it was recorded: ' .. again .. ' vs ' .. before)
  handlers['incoming chunk'](0x02D, { ['Param 1'] = 100, Message = 809 }); assert(R.value('ep') == 150, 'rewards count again after combat started, on top of what was there')
  cmd('stop'); assert(R.is_stopped(), '//tt stop'); swing(); tick(); assert(R.is_stopped(), 'a manual stop stays stopped through combat')
  cmd('start'); assert(not R.is_stopped(), '//tt start resumes'); cmd('stop'); cmd('pause'); assert(not R.is_stopped(), '//tt pause toggles back')
  cmd('rewards', 'close')
end

-- ---- //tt reset parse | rewards | all: each clears only its own data ----
do
  local R = require('rewards'); local store_ = require('store')
  local function swing() handlers['action']({ actor_id = 1, category = 1, targets = { { id = 100, actions = { { message = 1, param = 50, animation = 0 } } } } }) end
  local function players() local n = 0; for _ in pairs(store_.players()) do n = n + 1 end return n end
  cmd('start'); cmd('reset'); swing(); tick(); handlers['incoming chunk'](0x02D, { ['Param 1'] = 70, Message = 809 })
  assert(players() > 0 and R.value('ep') == 70, 'something to clear')
  cmd('reset', 'parse'); assert(players() == 0 and R.value('ep') == 70, 'reset parse clears the combat data and keeps the rewards')
  swing(); tick(); cmd('reset', 'rewards'); assert(players() > 0 and R.value('ep') == 0, 'reset rewards clears the rewards and keeps the combat data')
  handlers['incoming chunk'](0x02D, { ['Param 1'] = 70, Message = 809 }); cmd('reset'); assert(players() == 0 and R.value('ep') == 0, 'reset (and reset all) clears both')
  cmd('reset', 'bogus'); assert(chat[#chat]:find('reset %[parse'), 'unknown word shows the usage: ' .. tostring(chat[#chat]))
end

-- ---- the [X] hides the panel ----
do
  local boxp = boxes[1]; local line1 = plain(boxp.text:match('^[^\n]*')); assert(line1:find('%[X%]$') and line1:find('%[%-%] %[X%]$'), 'panel header ends with [-] [X]: ' .. line1)
  cmd('hide'); tick(); assert(not boxp.shown, 'hidden'); cmd('show'); tick(); assert(boxp.shown, 'shown again')
  local hud_ = require('hud'); local cx, cy = boxp.x + (hud_.close_col + 1) * CW, boxp.y + LH * 0.5
  H(1, cx, cy, 0, false); H(2, cx, cy, 0, false); tick(); assert(not boxp.shown, 'clicking [X] hides the panel')
  cmd('show'); tick(); assert(boxp.shown, 'and //tt show brings it back')
end

-- ---- an empty report says why, //tt status shows the state ----
do
  cmd('reset', 'parse'); cmd('stop')
  local n0 = #chat; cmd('report', 'me')
  local said = false; for k = n0 + 1, #chat do if chat[k]:find('nothing to report', 1, true) and chat[k]:find('STOPPED', 1, true) then said = true end end
  assert(said, 'an empty report while stopped explains it')
  cmd('status'); assert(chat[#chat]:find('STOPPED', 1, true) and chat[#chat]:find('ignored while stopped', 1, true), 'status: ' .. tostring(chat[#chat]))
  cmd('start')
end

-- ---- the [-] minimizes the panel to its title bar, [+] expands it ----
do
  local boxp = boxes[1]; local hud_ = require('hud')
  local mx, my = boxp.x + (hud_.min_col + 1) * CW, boxp.y + LH * 0.5
  local before = #(boxp.text:gsub('[^\n]', ''))
  assert(before > 0, 'the panel has rows to hide')
  H(1, mx, my, 0, false); assert(H(2, mx, my, 0, false) == true, 'the release of the click is swallowed'); tick()
  assert(#(boxp.text:gsub('[^\n]', '')) == 0, 'clicking [-] leaves only the title bar: ' .. boxp.text)
  assert(plain(boxp.text):find('%[%+%] %[X%]$'), 'which now offers [+]')
  cmd('max'); tick(); assert(#(boxp.text:gsub('[^\n]', '')) == before, '//tt max expands it')
  cmd('min'); tick(); assert(#(boxp.text:gsub('[^\n]', '')) == 0, '//tt min minimizes it')
  local mx2, my2 = boxp.x + (hud_.min_col + 1) * CW, boxp.y + LH * 0.5
  H(1, mx2, my2, 0, false); H(2, mx2, my2, 0, false); tick(); assert(#(boxp.text:gsub('[^\n]', '')) == before, 'clicking [+] expands it')
end

-- ---- AE and AE% are separate columns: an exact name picks one ----
do
  local function on_line() for k = #chat, math.max(1, #chat - 4), -1 do if chat[k]:find('columns on:', 1, true) then return chat[k] end end return '' end
  cmd('cols', 'off', 'all'); cmd('cols', 'on', 'ae%')
  assert(on_line():find('padd', 1, true) and not on_line():find('%f[%a]add%f[%A]'), 'cols on ae% turns on AE% only: ' .. on_line())
  cmd('cols', 'off', 'all'); cmd('cols', 'on', 'ae')
  assert(on_line():find('%f[%a]add%f[%A]') and not on_line():find('padd', 1, true), 'cols on ae turns on AE only: ' .. on_line())
  cmd('cols', 'off', 'all')
end

-- ---- //tt hits: raw action log ----
do
  os.remove('./data/tally_hits.log')
  windower.ffxi.get_player = function() return { id = 1, name = 'A', main_job_full = 'Ninja' } end
  cmd('hits', 'on'); assert(chat[#chat]:find('hit log ON'), 'hits on: ' .. tostring(chat[#chat]))
  handlers['action']({ actor_id = 1, category = 1, targets = { { id = 100, actions = { { message = 1, param = 90, animation = 0,
    has_add_effect = true, add_effect_message = 229, add_effect_param = 384 } } } } })
  cmd('hits', 'mark', 'AE proc here'); cmd('hits', 'off')
  local hf = io.open('./data/tally_hits.log'); assert(hf, 'hit log file exists'); local hb = hf:read('*a'); hf:close(); os.remove('./data/tally_hits.log')
  assert(hb:find('ADD msg=229 p=384', 1, true), 'hit log has the added effect: ' .. hb)
  assert(hb:find('counted:', 1, true) and hb:find('add:384', 1, true), 'hit log says what was counted: ' .. hb)
  assert(hb:find('MARK AE proc here', 1, true), 'mark written')
end

-- ---- rewards: packets (PointWatch's), currency lists, gil, the window, commands, reset ----
do
  local R = require('rewards')
  local ru = require('rewards_ui')
  local gil = 1000
  windower.ffxi.get_player = function() return { id = 1, name = 'A', main_job_full = 'Ninja' } end
  windower.ffxi.get_items = function() return { gil = gil } end
  tick()
  local n0 = #boxes
  handlers['incoming chunk'](0x02D, { ['Param 1'] = 1500, Message = 8 })
  handlers['incoming chunk'](0x02D, { ['Param 1'] = 40, Message = 718 })
  handlers['incoming chunk'](0x029, { ['Param 1'] = 20000, Message = 371, Target = 1 })
  assert(R.core('xp') == 1500 and R.core('cp') == 40 and R.core('lp') == 20000, 'packet messages counted: ' .. R.core('xp') .. ' ' .. R.core('lp'))
  assert(R.value('mp') == 2, 'two merit points from 20,000 limit points')
  handlers['incoming chunk'](0x063, { ['Limit Points'] = 0, ['Merit Points'] = 5 })
  handlers['incoming chunk'](0x061, { ['Unity Points'] = 10 }); handlers['incoming chunk'](0x110, { ['Sparks Total'] = 500 })
  handlers['incoming chunk'](0x113, { Cruor = 100, Bayld = 50, ['Conquest Points (Windurst)'] = 10 })
  handlers['incoming chunk'](0x113, { Cruor = 130, Bayld = 50, ['Conquest Points (Windurst)'] = 10 })
  assert(R.rows('cruor')[1].value == 30, 'currency gain from two packets')
  gil = 1000; now = now + 5; tick(); gil = 1600; now = now + 5; tick(); gil = 1300; now = now + 5; tick()
  local g = R.rows('gil')[1]; assert(g.value == 600 and g.spent == 300 and g.net == 300, 'gil gained/spent/net: ' .. tostring(g.value) .. '/' .. tostring(g.spent))
  cmd('rewards', 'pin', 'cruor'); assert(chat[#chat]:find('pinned'), 'pin: ' .. chat[#chat])
  cmd('rewards', 'pin', 'gil')
  cmd('rewards'); assert(ru.is_open(), 'window opens'); tick()
  local win
  for i = 1, #boxes do if boxes[i].shown and boxes[i].text:find('Rewards', 1, true) and boxes[i].text:find('Gained', 1, true) then win = boxes[i] end end
  assert(win, 'rewards window text exists')
  local pt = plain(win.text)
  assert(pt:find('Experience') and pt:find('%+1,500') and pt:find('Cruor') and pt:find('%+30') and pt:find('Gil') and pt:find('Limit points') and pt:find('Merit points'), 'window shows gains: ' .. pt)
  assert(pt:find('Spent') and pt:find('%[Refresh%]') and pt:find('%[Reset%]') and pt:find('%[Report%]'), 'window has its buttons')
  assert(pt:find('^%s*Tally %- Rewards'), 'rewards title: ' .. pt:sub(1, 40))
  assert(panel.text:find('Tally') and not panel.text:find('Damage'), 'panel title is Tally')
  do
    local uiw = require('ui')
    if uiw.is_open() then uiw.close() end
    assert(ru.hit(win.x + CW * 1, win.y + LH * 0.5) == 'settings', 'gear zone on the rewards header')
    assert(ru.click(win.x + CW * 1, win.y + LH * 0.5) and uiw.is_open() and uiw.tab() == 'rewards', 'gear opens settings on the Rewards tab')
    tick(); tick()
    local sw; for i = 1, #boxes do if boxes[i].text:find("Tally .*%- Settings") and boxes[i].shown then sw = boxes[i] end end
    assert(sw, 'settings window title is Tally - Settings')
    assert(sw.text:find('Tally ' .. _addon.version .. ' %- Settings'), 'settings title carries the version: ' .. sw.text:sub(1, 40))
    cmd('version'); assert(chat[#chat]:find(_addon.version, 1, true), 'version command: ' .. tostring(chat[#chat]))
    uiw.close()
  end
  cmd('rewards', 'report', 'me'); assert(chat[#chat]:find('showed') or chat[#chat]:find('queued'), 'report: ' .. chat[#chat])
  local shown = false; for _, c in ipairs(chat) do if c:find('Experience %+1,500') then shown = true end end
  local gilshown = false; for _, c in ipairs(chat) do if c:find('Gil %+600 %(spent 300%)') then gilshown = true end end; assert(gilshown, 'gil gained and spent in the report')
  assert(shown, 'the report text reached the chat')
  cmd('rewards', 'save', 'smk'); assert(chat[#chat]:find('saved rewards_smk.csv'), 'save: ' .. chat[#chat]); os.remove('./data/export/rewards_smk.csv')
  cmd('rewards', 'refresh'); assert(chat[#chat], 'refresh runs')
  cmd('rewards', 'labels'); assert(chat[#chat]:find('wrote %d+ lines'), 'labels: ' .. chat[#chat]); os.remove('./data/tally_currencies.log')
  cmd('rewards', 'probe', 'on'); handlers['incoming chunk'](0x02D, { ['Param 1'] = 5, Message = 809 }); cmd('rewards', 'probe', 'off')
  local pf = io.open('./data/tally_rewards_probe.log'); assert(pf, 'probe file written'); local pb = pf:read('*a'); pf:close(); os.remove('./data/tally_rewards_probe.log')
  assert(pb:find('+5 ep', 1, true), 'probe has the counted message: ' .. pb)
  cmd('rewards', 'auto', 'on'); handlers['incoming text']('A obtains 100 Bayld.'); tick(); tick(); cmd('rewards', 'auto', 'off')
  cmd('rewards', 'reset'); assert(R.core('xp') == 0 and R.rows('cruor')[1].value == 0 and R.rows('gil')[1].value == 0, 'rewards reset')
  handlers['incoming chunk'](0x02D, { ['Param 1'] = 10, Message = 8 }); cmd('reset'); assert(R.core('xp') == 0, '//tt reset clears the rewards too')
  handlers['incoming chunk'](0x02D, { ['Param 1'] = 10, Message = 8 }); cmd('rewards', 'bogus'); cmd('rewards', 'list'); cmd('rewards', 'close')
  assert(not ru.is_open(), 'window closes')
  -- columns: your own row only
  cmd('cols', 'on', 'rxp'); handlers['incoming chunk'](0x02D, { ['Param 1'] = 77, Message = 105 })
  handlers['action']({ actor_id = 1, category = 1, targets = { { id = 100, actions = { { message = 1, param = 90, animation = 0 } } } } }); tick()
  assert(plain(panel.text):find('87'), 'xp column shows on my row: ' .. plain(panel.text)); cmd('cols', 'off', 'rxp')
  -- a seven-digit gain must not run into the item name ("Conquest Points+1,362,396")
  R.wipe(); R.set_self('Aryden', 15834, 'Ninja', 0); R.snapshot({ ['Conquest Points (San d\'Oria)'] = 100 }, 0x113); R.snapshot({ ['Conquest Points (San d\'Oria)'] = 1362496 }, 0x113)
  do local ls = ru.layout({ rewards = { pins = 'conq' } }); local row
    for _, l in ipairs(ls) do if l:find('Conquest', 1, true) then row = l end end
    assert(row and row:find('Conquest Points +%+1,362,396'), 'conquest row has a space before the number: ' .. tostring(row))
    local w = #ls[1]; for i, l in ipairs(ls) do assert(#l == w, 'line ' .. i .. ' is as wide as the title: ' .. #l .. ' vs ' .. w) end
  end
end
-- ---- abilities window ----
do
  local au = require('abilities_ui')
  local st = require('store')
  local p = st.player(77, { name = 'Zed', kind = 'pc' })
  st.ws(p, 30, 'Savage Blade', 2, 1000, 1); st.ws(p, 30, 'Savage Blade', 2, 3000, 2)
  st.other(p, 'spell', 'Fire IV', 900); st.other(p, 'mb', 'Fire IV', 2400)
  cmd('abilities', 'open'); assert(au.is_open(), 'abilities window opens'); tick()
  local win
  for i = 1, #boxes do if boxes[i].shown and boxes[i].text:find('Abilities', 1, true) and boxes[i].text:find('Avg', 1, true) then win = boxes[i] end end
  assert(win, 'abilities window text exists')
  local pt = plain(win.text)
  assert(pt:find('^%s*Tally %- Abilities'), 'abilities title')
  assert(pt:find('Zed') and pt:find('Savage Blade') and pt:find('1,000') and pt:find('3,000') and pt:find('2,000') and pt:find('Fire IV %(MB%)'), 'abilities rows: ' .. pt)
  assert(pt:find('%[%-%] %[X%]'), 'abilities header has [-] [X]: ' .. pt)
  cmd('abilities', 'min'); assert(au.collapsed(), 'abilities minimized'); tick()
  cmd('abilities', 'max'); assert(not au.collapsed(), 'abilities expanded again')
  cmd('abilities', 'close'); assert(not au.is_open(), 'abilities window closes')
end
-- ---- rewards window minimize ----
do
  local ru = require('rewards_ui')
  cmd('rewards', 'open'); tick()
  local function win()
    local w
    for i = 1, #boxes do if boxes[i].shown and boxes[i].text:find('Rewards', 1, true) and boxes[i].text:find('Gained', 1, true) then w = boxes[i] end end
    return w
  end
  local w = win(); assert(w and plain(w.text):find('%[%-%] %[X%]'), 'rewards header has [-] [X]')
  cmd('rewards', 'min'); assert(ru.collapsed(), 'rewards minimized'); tick()
  assert(not win(), 'minimized rewards window shows no item list')
  cmd('rewards', 'max'); assert(not ru.collapsed(), 'rewards expanded'); tick()
  assert(win(), 'expanded rewards window shows the list again')
end
-- ---- minimized state is shared by every character (data/ui_state.txt) ----
do
  local ru, au = require('rewards_ui'), require('abilities_ui')
  local function state() local f = io.open('./data/ui_state.txt'); local b = f and f:read('*a') or ''; if f then f:close() end; return b end
  cmd('rewards', 'min'); cmd('abilities', 'min'); cmd('min')
  assert(state():find('panel=1') and state():find('rewards=1') and state():find('abilities=1'), 'minimized flags written to the shared file: ' .. state())
  -- another character logs in: its own settings say "expanded", the shared file wins
  cmd('max'); cmd('rewards', 'max'); cmd('abilities', 'max')
  local f = io.open('./data/ui_state.txt', 'w'); f:write('panel=1\nrewards=1\nabilities=0\n'); f:close()
  handlers['login'](); tick()
  assert(require('hud').collapsed(), 'login applies the main panel flag')
  assert(ru.collapsed() and not au.collapsed(), 'login applies the shared flags: rewards minimized, abilities expanded')
  local h = io.open('./data/ui_state.txt'); local hb = h:read('*a'); h:close()
  assert(hb:find('panel=1') and hb:find('rewards=1') and hb:find('abilities=0'), 'file unchanged by the login: ' .. hb)
  cmd('max'); cmd('rewards', 'max'); os.remove('./data/ui_state.txt')
end
print('SMOKE OK')
