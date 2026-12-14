-- Tally: Compact panel, row bars, hover tooltip and the grouped settings window on stubs. Run: texlua t/compact.lua
package.path = './?.lua;' .. package.path
windower = { addon_path = './', ffxi = { get_party = function() return {} end, get_mob_by_id = function() end, get_mob_by_index = function() end } }
local PAD, LH, CW = 4, 16, 8
local boxes = {}
package.loaded.texts = { new = function(_, st)
  local b = { x = st.pos and st.pos.x or 0, y = st.pos and st.pos.y or 0, shown = false, text = '', bgvisible = st.bg and st.bg.visible }
  function b:show() self.shown = true end function b:hide() self.shown = false end function b:destroy() end
  function b:pos(x, y) if x then self.x, self.y = x, y end return self.x, self.y end
  function b:update(t) self.text = t.text or self.text end
  function b:size(n) self.sz = n end
  function b:extents() local n, m = 0, 0
    for l in (self.text .. '\n'):gmatch('(.-)\n') do n = n + 1; local p = l:gsub('\\cs%b()', ''):gsub('\\cr', ''); if #p > m then m = #p end end
    return m * CW, n * LH end
  boxes[#boxes + 1] = b; return b end }
local imgs = {}
package.loaded.images = { new = function(s) local o = { x = s.pos.x, y = s.pos.y, w = s.size.width, h = s.size.height, shown = false, tex = s.texture and s.texture.path, al = s.color.alpha, r = s.color.red, g = s.color.green, b = s.color.blue }
  function o:pos(x, y) self.x, self.y = x, y end function o:size(w, h) self.w, self.h = w, h end
  function o:color(r, g, b) self.r, self.g, self.b = r, g, b end function o:alpha(a) self.al = a end
  function o:show() self.shown = true end function o:hide() self.shown = false end function o:destroy() end
  imgs[#imgs + 1] = o; return o end }
local metrics, store, hud, ui, roster = require('metrics'), require('store'), require('hud'), require('ui'), require('roster')
local snap = require('snapshot')
local fails = 0
local function eq(a, b, m) if a ~= b then fails = fails + 1; print('FAIL', m, tostring(a), tostring(b)) end end
local function plain(s) return (s:gsub('\\cs%b()', ''):gsub('\\cr', '')) end
local function lines_of(s) local t = {}; for l in (s .. '\n'):gmatch('(.-)\n') do t[#t + 1] = l end return t end

local s = { report = { channel = 'me', top = 5, values = 'dps,pct' }, visible = true, merge = false, top = 8, hud = { text = { size = 12 }, padding = PAD, pos = { x = 300, y = 200 }, bg = { alpha = 150 } }, cols = {}, order = '', mark = 'color' }
local saved, sent_n, saved_n = 0, 0, 0
local tpl_runs = {}
local pl, el = snap.read('data/export/Tally_session_1205.csv'); store.load(pl, el)
hud.self_id = 1; hud.init(s, function() end); hud.screen_height = function() return 1080 end; hud.force(); hud.update(store, roster, 100)
ui.init(s, { panel_rect = hud.panel_rect, refresh = function() store.mark_dirty(); hud.force() end,
             save = function() saved = saved + 1 end, reset_parse = function() parse_resets = (parse_resets or 0) + 1 end, template_run = function(n) tpl_runs[#tpl_runs + 1] = n; return 'queued 2 lines to Me only' end, template_delete = function(n) local str = require('report').template_delete(s.templates, n); s.templates = str; return 'deleted ' .. n end, report_send = function() sent_n = sent_n + 1; return 'queued 3 lines to Party' end, report_save = function() saved_n = saved_n + 1; return 'saved report_1.txt' end, screen_height = function() return 1080 end })
local panel = boxes[1]
eq(panel.sz, 12, 'panel text explicitly set to the configured size'); eq(boxes[2].sz, 12, 'tooltip too')
local L = lines_of(panel.text)

-- ---- layout: header + rows, nothing else
eq(L[1]:find('^  Tally') ~= nil, true, 'header: two spaces for the gear, then the title: [' .. plain(L[1]):sub(1, 14) .. ']')
eq(plain(L[1]):find('/s %[%-%] %[X%]$') ~= nil, true, 'header ends with party DPS per second, then [-] minimize and the [X] hide button')

-- minimize to the title bar and expand again
do
  local full_w = #plain(L[1])
  hud.set_collapsed(true); hud.update(store, roster, 101)
  local M = lines_of(panel.text)
  eq(#M, 1, 'minimized: one line, the title bar'); eq(plain(M[1]):find('/s %[%+%] %[X%]$') ~= nil, true, 'minimized header shows [+] and [X]')
  eq(#plain(M[1]), full_w, 'minimized panel keeps its width'); eq(s.collapsed, true, 'minimized state is a saved setting')
  eq(hud.collapsed(), true, 'collapsed() says so')
  hud.set_collapsed(false); hud.update(store, roster, 102)
  eq(#lines_of(panel.text) > 1, true, 'expanded again: rows are back'); eq(plain(lines_of(panel.text)[1]):find('%[%-%] %[X%]$') ~= nil, true, 'with [-] again')
  hud.set_collapsed(); eq(s.collapsed, true, 'nil toggles'); hud.set_collapsed(); hud.update(store, roster, 103)
  eq(hud.min_col ~= nil and hud.min_col == hud.close_col - 4, true, '[-] sits four columns left of [X]')
end
local nrows = #L - 1
eq(nrows >= 2, true, 'rows drawn: ' .. nrows)
eq(plain(L[2]):find('^1 %S+') ~= nil, true, 'row 1 starts with rank and name: [' .. plain(L[2]):sub(1, 20) .. ']')
eq(plain(L[2]):find('%%$') ~= nil, true, 'row ends with the % column')
eq(plain(L[1]):find('Total') == nil and plain(L[2]):find('Total') == nil, true, 'no Total on the panel (it is in the tooltip)')
for i = 2, #L do eq(#plain(L[i]), #plain(L[2]), 'row ' .. i .. ' same width as row 2') end

-- ---- row bars: one image per row, widths follow share of the top player, behind the text
local px, py, pw, ph = hud.panel_rect()
local bars = {}; for _, o in ipairs(imgs) do if o.al == 120 then bars[#bars + 1] = o end end
eq(#bars, nrows, 'one bar per row')
eq(bars[1].w, pw - 8, 'top bar spans the panel')
eq(bars[1].w >= bars[2].w and bars[2].w >= bars[#bars].w, true, 'bars shrink down the ranking')
eq(bars[1].y, py + PAD + LH + 1, 'first bar sits on the first row'); eq(bars[2].y - bars[1].y, LH, 'bars one line apart')
eq(bars[1].shown, true, 'bars shown')
eq(bars[1].r ~= nil, true, 'bar has a colour')

-- ---- background opacity
local bgimg = imgs[1]
eq(bgimg.w, pw, 'panel background image is the first image')
hud.set_alpha(200); eq(bgimg.al, 200, 'set_alpha changes the panel background'); eq(imgs[2].al ~= nil, true, 'tooltip background exists'); hud.set_alpha(225)

hud.set_size(14); eq(boxes[1].sz, 14, 'panel text resized'); eq(boxes[2].sz, 14, 'tooltip text resized'); hud.set_size(12)

-- ---- gear stays in the header line
local icon; for _, o in ipairs(imgs) do if o.tex then icon = o end end
eq(icon ~= nil and icon.y >= py + PAD and icon.y + icon.h <= py + PAD + LH, true, 'icon inside the header line')
eq(hud.icon_hit(px + PAD + 2, py + PAD + 2), true, 'click zone is the blank space left of the title')

-- ---- tooltip
local tipbox = boxes[2]
eq(tipbox.shown, false, 'tooltip hidden to start with')
local function row_y(i) return py + PAD + (i + 0.5) * LH end
hud.hover(px + 40, row_y(1))
eq(tipbox.shown, true, 'tooltip shows when hovering row 1')
local first = lines_of(tipbox.text)[1]
eq(plain(first), plain(L[2]):match('^%d+ (%S+)'), 'tooltip title is the hovered player')
eq(tipbox.text:find('DPS') ~= nil and tipbox.text:find('Total') ~= nil, true, 'tooltip has Total and DPS')
local tx, ty = tipbox:pos()
eq(ty >= py + ph, true, 'tooltip sits below the panel'); eq(tx, px + PAD, 'tooltip left-aligned with the panel (text is inside the padding)')
local t1 = tipbox.text
hud.hover(px + 40, row_y(2)); eq(tipbox.text ~= t1, true, 'hovering row 2 shows a different player')
hud.hover(px + 40, py - 50); eq(tipbox.shown, false, 'tooltip hides when the mouse leaves')
hud.hover(px + 40, row_y(1)); eq(tipbox.shown, true, 'shows again'); hud.hide_tip(); eq(tipbox.shown, false, 'hide_tip')
eq(hud.row_at(px + 40, py + PAD + 3), nil, 'header line is not a row')
eq(hud.row_at(px + 40, row_y(nrows + 3)), nil, 'below the last row is not a row')
-- near the bottom of the screen the tooltip goes above the panel
hud.screen_height = function() return py + ph + 20 end
hud.hover(px + 40, row_y(1)); local _, ty2 = tipbox:pos(); eq(ty2 < py, true, 'tooltip above the panel when there is no room below'); hud.hide_tip()
hud.screen_height = function() return 1080 end
-- moving the panel hides it
hud.hover(px + 40, row_y(1)); hud.move(500, 300); eq(tipbox.shown, false, 'tooltip hidden by a drag')
px, py, pw, ph = hud.panel_rect(); eq(bars[1].x, 500 + 4, 'bars moved with the panel'); eq(bars[1].y, py + PAD + LH + 1, 'bars moved down with the panel')

local win
local function cell(line, col) local x, y = win:pos(); return x + (col + 2 + 0.5) * CW, y + (line - 0.5) * LH end
local function click(line, col) local x, y = cell(line, col); return ui.click(x, y) end
-- ---- jobs: the tooltip names them and the bar takes the job colour
roster.set_job(1, 'DRK', 'NIN'); store.mark_dirty(); hud.force(); hud.update(store, roster, 100.5)
bars = {}; for _, o in ipairs(imgs) do if o.al == 120 then bars[#bars + 1] = o end end
do local seen, n = {}, 0; for _, b in ipairs(bars) do local k = b.r .. ',' .. b.g .. ',' .. b.b; if not seen[k] then n = n + 1 end; seen[k] = true end
  eq(n, #bars, 'every row bar has its own colour after a job is learned'); eq(#bars >= 1, true, 'bars drawn') end
px, py = hud.panel_rect(); hud.hover(px + 40, py + PAD + 1.5 * LH)
eq(plain(lines_of(boxes[2].text)[1]), 'Aryden  DRK/NIN', 'tooltip title carries main/sub job'); hud.hide_tip()
roster.set_job(1, 'NON'); eq(roster.job_of(1).main, 'DRK', 'NON does not erase a known job')
-- full job names from the packet parser become the three-letter ones; trusts get different colours
roster.set_job(77, 'Warrior', 'Ninja'); eq(roster.job_of(77).main, 'WAR', 'full job name becomes WAR'); eq(roster.job_of(77).sub, 'NIN', 'sub job too')
roster.set_job(77, 'WAR', 'NIN'); eq(roster.set_job(77, 'Warrior', 'Ninja'), false, 'same job given as full names is not a change')
do
  local seen, n = {}, 0
  for _, nm in ipairs({ 'Kupipi', 'Ulmia', 'Shantotto', 'Koru-Moru', 'Joachim', 'Ygnas', 'Lilisette' }) do
    local c = hud.color_of({ name = nm, kind = 'trust' }, nil); local k = c[1] .. ',' .. c[2] .. ',' .. c[3]
    if not seen[k] then n = n + 1 end; seen[k] = true
  end
  eq(n, 7, 'seven trusts get seven different colours')
  local a, b = hud.color_of({ name = 'Kupipi', kind = 'trust' }), hud.color_of({ name = 'Kupipi', kind = 'trust' })
  eq(a[1] == b[1] and a[2] == b[2], true, 'a name keeps its colour')
  local w = hud.color_of({ name = 'X', kind = 'pc' }, { main = 'WAR' }); eq(w[1], hud.JOB.WAR[1], 'WAR colour used when the job is known')
end

do   -- every player gets a colour of their own, even with the same job (or no known job)
  hud.set_active({})
  local seen, n = {}, 0
  for i = 1, 18 do
    local c = hud.color_of({ name = 'Dup' .. i, kind = 'pc' }, i <= 12 and { main = 'WAR' } or (i <= 15 and { main = 'WHM' } or nil))
    local k = c[1] .. ',' .. c[2] .. ',' .. c[3]; if not seen[k] then n = n + 1 end; seen[k] = true
  end
  eq(n, 18, '18 players (12 WAR, 3 WHM, 3 unknown) get 18 different colours')
  local a1, a2 = hud.color_of({ name = 'Dup1', kind = 'pc' }, { main = 'WAR' }), hud.color_of({ name = 'Dup1', kind = 'pc' }, { main = 'WAR' })
  eq(a1[1] == a2[1] and a1[2] == a2[2], true, 'a player keeps the colour while on the list')
  hud.set_active({ 'Dup1' })   -- everyone else left: their colours are free again
  local w = hud.color_of({ name = 'New', kind = 'pc' }, { main = 'WAR' })
  eq(w[1] ~= a1[1] or w[2] ~= a1[2], true, 'a second WAR still differs from the first')
end

-- ---- extra columns: off by default, a label line appears when one is switched on
eq(metrics.col_on({}, metrics.columns[1]), false, 'no extra column is on by default')
s.cols = { ttws = true }; store.mark_dirty(); hud.force(); hud.update(store, roster, 101)
L = lines_of(panel.text)
eq(plain(L[2]):find('DPS') ~= nil and plain(L[2]):find('TTWS') ~= nil, true, 'label line names DPS and TTWS: [' .. plain(L[2]) .. ']')
eq(plain(L[3]):find('^1 ') ~= nil, true, 'rows start after the label line')
bars = {}; for _, o in ipairs(imgs) do if o.al == 120 then bars[#bars + 1] = o end end
px, py = hud.panel_rect(); eq(bars[1].y, py + PAD + 2 * LH + 1, 'bars shift down one line for the label line')
hud.hover(px + 40, py + PAD + 2.5 * LH); eq(boxes[2].shown, true, 'hover still lands on row 1 with the label line')
-- hovering a column title on the label line explains the column
do
  local lx = function(col) return px + PAD + (col + 0.5) * CW end
  local ly = py + PAD + 1.5 * LH
  local c0 = plain(L[2]):find('TTWS', 1, true) - 1
  hud.hover(lx(c0 + 1), ly)
  eq(boxes[2].shown, true, 'help tooltip shows over a column title')
  eq(boxes[2].text:find('Time to weaponskill', 1, true) ~= nil, true, 'TTWS help text')
  local d0 = plain(L[2]):find('DPS', 1, true) - 1
  hud.hover(lx(d0), ly); eq(boxes[2].text:find('Damage per second', 1, true) ~= nil, true, 'DPS help text')
  hud.hover(lx(1), ly); eq(boxes[2].shown, false, 'no help over the rank/name area of the label line')
  hud.hover(lx(c0), py + PAD + 0.5 * LH); eq(boxes[2].shown, false, 'no help on the header line')
  hud.hover(lx(c0), ly); eq(boxes[2].shown, true, 'shows again'); hud.hide_tip()
end
hud.hide_tip(); s.cols = {}; store.mark_dirty(); hud.force(); hud.update(store, roster, 102)

-- chip labels have the same padding in both columns (one space inside the block's left edge)
do local L2 = ui.layout({ cols = {}, order = '' }, 1)
   for _, l in ipairs(L2) do
     local a, b = l:match('^  ( %S[^ ]*)'), l:sub(2 + 2 + 13 + 1, 2 + 2 + 13 + 1)
   end
   local row; for _, l in ipairs(L2) do if l:find('Accuracy', 1, true) then row = l end end
   eq(row:sub(3, 4), ' A', 'first chip: one space before the label'); eq(row:sub(3 + 13, 3 + 14), ' M', 'second chip: one space before the label, inside its block (col 13)')
   eq(row:sub(3 + 12, 3 + 12), ' ', 'gap between the blocks') end

-- ---- settings window: group chips
ui.open(); ui.tick(); win = boxes[3]
eq(win.sz, 12, 'settings window text is size 12')
eq(win.shown, true, 'settings window opens')
local WL = lines_of(win.text)
local function find_line(pat) WL = lines_of(win.text); for i, l in ipairs(WL) do if plain(l):find(pat, 1, true) then return i end end end
local acc = find_line('Accuracy')
eq(acc ~= nil, true, 'Accuracy chip is in the window')
local function green_chips() local n = 0; for _, o in ipairs(imgs) do if o.r == 80 and o.g == 170 and o.b == 90 and o.shown then n = n + 1 end end return n end
local function grey_chips() local n = 0; for _, o in ipairs(imgs) do if o.r == 60 and o.g == 64 and o.b == 76 and o.shown then n = n + 1 end end return n end
eq(green_chips(), 3, 'only the Columns tab, the Timers chip and the Panel chip are green to start with'); eq(grey_chips(), #ui.CHIPS + 5, 'every group chip, Reset parse data, the Abilities chip, Group by party and the Report and Rewards tabs are grey blocks')
local ccx, ccy = cell(acc, 3); local chip; for _, o in ipairs(imgs) do if o.r == 60 and o.shown and ccx >= o.x and ccx <= o.x + o.w and ccy >= o.y and ccy <= o.y + o.h then chip = o end end
eq(chip ~= nil, true, 'a block sits behind the Accuracy label')
eq(click(acc, 3), true, 'chip click consumed')
for _, k in ipairs(metrics.groups.accuracy) do eq(s.cols[k], true, 'accuracy column on: ' .. k) end
eq(green_chips(), 4, 'the Accuracy block is green now'); eq(chip.r, 80, 'it is the same block that changed colour')
hud.update(store, roster, 103)
eq(plain(lines_of(panel.text)[2]):find('Main%%') ~= nil, true, 'row labels now include Main%')
eq(click(acc, 3), true, 'click again'); eq(s.cols.acc_main, false, 'group switched back off'); eq(green_chips(), 3, 'block grey again')
eq(click(acc, 16), true, 'second chip on the line (Multi)'); eq(s.cols.m_da, true, 'Multi columns on'); click(acc, 16)
-- the blocks move with the window
local bx0 = chip.x; local wx0 = win:pos(); local cx0, cy0 = cell(acc, 3); ui.click(cx0 + 0, cy0); ui.click(cx0, cy0)   -- toggle twice: back to grey
do local x0, y0 = win:pos(); ui.click(x0 + 4, y0 + 2); ui.drag(x0 + 4 + 50, y0 + 2 + 30); eq(chip.x, bx0 + 50, 'chip block followed the window drag'); ui.release() end
-- paging: the [>] on the Columns line goes to page 2 and the list changes
local pg = find_line('[>]'); local first = plain(lines_of(win.text)[pg + 1]):match('^%s*(%S+)')
eq(click(pg, 17), true, '[>] click'); eq(plain(lines_of(win.text)[pg]):find('2/') ~= nil, true, 'now on page 2'); eq(plain(lines_of(win.text)[pg + 1]):match('^%s*(%S+)') ~= first, true, 'list changed')
eq(click(pg, 9), true, '[<] click'); eq(plain(lines_of(win.text)[pg]):find('1/') ~= nil, true, 'back on page 1')
-- Group by party chip toggles the setting and turns green
s.group = false; local gl = find_line('Group by party'); eq(gl ~= nil, true, 'Group by party line is in the window')
eq(click(gl, 4), true, 'group chip click'); eq(s.group, true, 'grouping on'); eq(green_chips(), 4, 'its block is green'); click(gl, 4); eq(s.group, false, 'grouping off again')
-- save / reset still work
do
  local rp = find_line('Reset parse data'); eq(rp ~= nil, true, 'Reset parse data block on the Columns tab')
  local before = parse_resets or 0
  eq(click(rp, 3), true, 'first click'); eq(find_line('Click again: WIPE') ~= nil, true, 'asks to click again'); eq(parse_resets or 0, before, 'nothing wiped yet')
  click(find_line('Group by party'), 3); click(find_line('Group by party'), 3)
  eq(find_line('Reset parse data') ~= nil, true, 'another click cancels the question')
  rp = find_line('Reset parse data'); click(rp, 3); click(find_line('Click again: WIPE'), 3); eq(parse_resets, before + 1, 'second click wipes the combat data')
  eq(find_line('Reset parse data') ~= nil, true, 'back to the plain block')
end
do
  local tx, ty = px + PAD, py + PAD                      -- text origin; the [X] is the last three characters of the header
  eq(hud.close_col ~= nil, true, 'hud knows where [X] is')
  eq(hud.close_hit(tx + (hud.close_col + 1) * CW, ty + LH * 0.5), true, 'click zone is the [X] at the right end of the header')
  eq(hud.close_hit(tx + 2 * CW, ty + LH * 0.5), false, 'not the gear end'); eq(hud.close_hit(tx + (hud.close_col + 1) * CW, ty + LH * 1.5), false, 'not the next line')
end
local sv = find_line('[Save]'); eq(click(sv, 2), true, 'save click'); eq(saved, 1, 'save hook called')
s.cols = { ttws = true }; eq(click(sv, 9), true, 'reset click'); eq(next(s.cols), nil, 'reset clears every extra column')
-- the colour of Save and Reset
eq(win.text:find('\\cs(80,220,80)[Save]', 1, true) ~= nil and win.text:find('\\cs(235,70,70)[Reset]', 1, true) ~= nil, true, 'Save green, Reset red')
-- every line is the same width
for i, l in ipairs(ui.layout(s, 1)) do eq(#l, ui.W, 'window line ' .. i .. ' width') end
-- column row toggles one column onto the row
local row1 = find_line('Melee'); eq(click(row1, 3), true, 'row click'); eq(s.cols.melee, true, 'Melee now on the row'); click(row1, 3)
-- ---- Report tab
-- hovering a column in the settings list explains it
do
  local n0 = #boxes
  local r = find_line('Melee'); local x, y = cell(r, 3)
  ui.hover(x, y)
  local hb = boxes[#boxes]
  eq(#boxes > n0 - 1 and hb ~= win and hb.shown, true, 'column help box shows over a settings row')
  eq(hb.text:find('Melee damage', 1, true) ~= nil, true, 'help text names the column')
  eq(hb.sz, 12, 'column help box is text size 12'); ui.tick(); eq(hb.shown, true, 'still shown after a frame tick')
  do local hx, hy = hb:pos(); local wx, wy = win:pos(); eq(hy, wy + (r - 1) * LH, 'help box level with the hovered line') end
  local gx, gy = cell(find_line('Column groups'), 3); ui.hover(gx, gy); eq(hb.shown, false, 'no help over a label line')
  ui.hover(x, y); eq(hb.shown, true, 'shows again'); ui.hover(x, y - 400); eq(hb.shown, false, 'hides away from the window')
  ui.hover(x, y); ui.click(x, y); eq(hb.shown, false, 'a click hides it'); click(r, 3)
end
local pr = find_line('Panel rows'); eq(pr ~= nil, true, 'Panel rows control on the Columns tab')
eq(click(pr, 20), true, 'panel rows [+]'); eq(s.top, 9, 'panel shows 9 rows'); for _ = 1, 40 do click(pr, 20) end; eq(s.top, 24, 'panel rows capped at 24')
for _ = 1, 40 do click(pr, 13) end; eq(s.top, 1, 'panel rows never below 1'); s.top = 8; ui.refresh()
local rt = find_line('Report'); eq(click(rt, 16), true, 'Report tab click')
WL = lines_of(win.text); eq(find_line('Send to') ~= nil, true, 'Report tab shows Send to'); eq(find_line('Ranked by: DPS') ~= nil, true, 'ranked by DPS to start')
eq(ui.tab(), 'report', 'on the report tab'); eq(find_line('Group by party'), nil, 'column settings are gone from this tab')
local pl = find_line('Party'); eq(click(pl, 3), true, 'Party chip'); eq(s.report.channel, 'party', 'channel is party')
local ls = find_line('LS 2'); eq(click(ls, 3), true, 'LS 2 chip'); eq(s.report.channel, 'ls2', 'channel is ls2 (one at a time)')
local ml = find_line('Me only'); click(ml, 16); eq(s.report.channel, 'me', 'back to Me only (second column of chips)')
local rl = find_line('Report rows'); eq(plain(lines_of(win.text)[rl]):find('5') ~= nil, true, 'rows shows 5')
eq(click(rl, 20), true, '[+]'); eq(s.report.top, 6, 'top 6'); click(rl, 13); click(rl, 13); click(rl, 13); eq(s.report.top, 3, 'top 3 after three [-]')
for _ = 1, 30 do click(rl, 13) end; eq(s.report.top, 1, 'top never below 1'); for _ = 1, 40 do click(rl, 20) end; eq(s.report.top, 24, 'top never above 24'); s.report.top = 5; ui.refresh()
local vl = find_line('WSMax'); eq(vl ~= nil, true, 'WSMax chip'); click(vl, 16); eq(s.report.values, 'dps,pct,max', 'WSMax appended, order kept')
local dl = find_line('DPS'); eq(click(dl, 16), true, 'DPS chip off'); eq(s.report.values, 'pct,max', 'DPS removed'); eq(find_line('Ranked by: %') ~= nil, true, 'ranked by the first value now')
click(find_line('WSMax'), 16); click(find_line('Total'), 3); eq(s.report.values:find('total') ~= nil, true, 'Total added')
s.report.values = 'dps'; ui.refresh(); click(find_line('DPS'), 16); eq(s.report.values, 'dps', 'the last value cannot be removed')
eq(click(find_line('[Send]'), 2), true, '[Send]'); eq(sent_n, 1, 'send hook called'); eq(find_line('queued 3 lines to Party') ~= nil, true, 'status shown')
eq(click(find_line('[Save file]'), 10), true, '[Save file]'); eq(saved_n, 1, 'save hook called'); eq(find_line('saved report_1.txt') ~= nil, true, 'save status shown')
eq(win.text:find('\\cs(80,220,80)[Send]', 1, true) ~= nil, true, 'Send is green')
-- saved templates are listed on this tab
eq(find_line('none saved yet') ~= nil, true, 'no templates: says so'); s.templates = 'tank:dps,pct,heal@5|dd:dps,max@3'; ui.refresh()
local function tpl_line(name) for i, l in ipairs(lines_of(win.text)) do if plain(l):find(name, 1, true) and plain(l):find('[Run]', 1, true) then return i end end end
local tk = tpl_line('tank'); local dd = tpl_line('dd'); eq(tk ~= nil and dd ~= nil, true, 'both templates listed'); eq(find_line('none saved yet'), nil, 'the empty note is gone')
eq(plain(lines_of(win.text)[tk]):find('%[Run%] %[Del%]') ~= nil, true, 'each has [Run] and [Del]'); eq(plain(lines_of(win.text)[tk]):find('tank%s+5 ') ~= nil, true, 'the row limit is shown'); eq(plain(lines_of(win.text)[dd]):find('dd%s+3 ') ~= nil, true, 'dd limit 3')
eq(click(tk, 3), true, 'click a template name'); eq(s.report.values, 'dps,pct,heal', 'it loads its values into the report'); eq(s.report.top, 5, 'and its row limit'); eq(find_line('loaded tank') ~= nil, true, 'status says so')
eq(click(tpl_line('dd'), 12), true, '[Run]'); eq(tpl_runs[1], 'dd', 'ran the dd template'); eq(find_line('queued 2 lines') ~= nil, true, 'run status shown')
eq(click(tpl_line('tank'), 19), true, 'first [Del] click'); eq(s.templates, 'tank:dps,pct,heal@5|dd:dps,max@3', 'not deleted yet'); eq(find_line('[Sure?]') ~= nil, true, 'asks to confirm')
click(tpl_line('dd'), 3); eq(find_line('[Sure?]'), nil, 'any other click cancels the confirmation'); eq(s.templates, 'tank:dps,pct,heal@5|dd:dps,max@3', 'still there')
click(tpl_line('tank'), 19); click(tpl_line('tank'), 19); eq(s.templates, 'dd:dps,max@3', 'second click deletes'); eq(tpl_line('tank'), nil, 'gone from the list'); eq(find_line('deleted tank') ~= nil, true, 'status says so')
click(tpl_line('dd'), 19); click(tpl_line('dd'), 19); eq(s.templates, '', 'last one deleted'); eq(find_line('none saved yet') ~= nil, true, 'back to the empty note')
local many = {}; for i = 1, 9 do many[i] = 't' .. i .. ':dps@6' end; s.templates = table.concat(many, '|'); ui.refresh()
eq(find_line('t6 ') ~= nil and find_line('t7 ') == nil, true, 'only six are listed'); eq(find_line('+3 more') ~= nil, true, 'the rest are counted'); s.templates = ''
click(find_line('Columns'), 3); eq(ui.tab(), 'cols', 'back to the Columns tab'); eq(find_line('Group by party') ~= nil, true, 'columns settings back')
ui.close()

-- ---- group by party
do
  local function mem(id, name) return { name = name, mob = { id = id, is_npc = false } } end
  windower.ffxi.get_party = function() return { p0 = mem(11, 'Ann'), p1 = mem(12, 'Bea'), a10 = mem(21, 'Cyd'), a20 = mem(31, 'Dax') } end
  roster.refresh(500)
  -- jobs are remembered by name, so they survive a reload; a job can also be set by hand
  roster.set_job(12, 'White Mage', 'Scholar'); eq(roster.job_of(12).main, 'WHM', 'Bea is WHM'); eq(roster.jobs_dirty, true, 'a new job is queued to be saved')
  local saved_str = roster.jobs_string(); eq(saved_str:find('bea:WHM/SCH', 1, true) ~= nil, true, 'saved string has Bea: ' .. saved_str)
  roster.load_jobs(saved_str); eq(roster.job_of(12).sub, 'SCH', 'job found again from the saved name after load'); eq(roster.job_of(11), nil, 'unknown member still has no job')
  roster.load_jobs('ann:NIN/WAR|bad:XYZ/ABC'); eq(roster.job_of(11).main, 'NIN', 'cache gives Ann her job'); eq(roster.cached_jobs().bad, nil, 'bad entries are dropped')
  roster.set_job_by_name('Dax', 'RDM', 'BLM'); eq(roster.job_of(31).main, 'RDM', 'set by hand'); roster.set_job_by_name('Dax', nil); eq(roster.job_of(31), nil, 'cleared by hand')
  roster.load_jobs('')
  eq(roster.party_of(11), 1, 'p0 is party 1'); eq(roster.party_of(21), 2, 'a10 is party 2'); eq(roster.party_of(31), 3, 'a20 is party 3'); eq(roster.party_of(99), nil, 'unknown id has no party')
  store.reset(); store.touch(1)
  local dmg = { [11] = 4000, [12] = 3000, [21] = 2000, [31] = 1000, [99] = 500 }
  for id, d in pairs(dmg) do local p = store.player(id, { name = ({ [11]='Ann',[12]='Bea',[21]='Cyd',[31]='Dax',[99]='Eve' })[id], kind = 'pc', owner = id }); store.swing(p, 'main', 'hit', d) end
  s.top = 8; s.group = false; s.cols = {}; hud.force(); store.mark_dirty(); hud.update(store, roster, 501)
  local flat = lines_of(panel.text)
  eq(#flat, 6, 'flat: header + 5 rows'); eq(plain(table.concat(flat, '|')):find('Party') == nil, true, 'flat view has no party lines')
  s.group = true; hud.force(); store.mark_dirty(); hud.update(store, roster, 502)
  local g = lines_of(panel.text)
  eq(#g, 1 + 4 + 5, 'grouped: header + 4 party lines (incl. Other) + 5 rows')
  eq(plain(g[2]):find('^  Party 1 %(2%)') ~= nil, true, 'first party line: [' .. plain(g[2]) .. ']')
  eq(plain(g[2]):find('66.7%%') ~= nil, true, 'Party 1 holds 7000 of 10500 = 66.7%')
  eq(plain(g[2]):find('7,000') ~= nil or plain(g[2]):find('/s') == nil, true, 'party line has the party DPS column')

  eq(plain(g[3]):find('^1 Ann') ~= nil and plain(g[4]):find('^2 Bea') ~= nil, true, 'ranks inside party 1')
  eq(plain(g[5]):find('Party 2') ~= nil and plain(g[6]):find('^1 Cyd') ~= nil, true, 'party 2 then its player, rank restarts at 1')
  eq(plain(g[7]):find('Party 3') ~= nil and plain(g[9]):find('Other') ~= nil, true, 'party 3, then Other for the id not in the roster')
  local pbars = 0; for _, o in ipairs(imgs) do if o.shown and o.al == 120 then pbars = pbars + 1 end end
  eq(pbars >= 9, true, 'a bar for every party line and player line')
  local px2, py2 = hud.panel_rect()
  eq(hud.row_at(px2 + 40, py2 + PAD + 1.5 * LH), nil, 'a party line is not a hover row'); eq(hud.row_at(px2 + 40, py2 + PAD + 2.5 * LH), 2, 'the player under it is')
  s.group = false; hud.force(); store.mark_dirty(); hud.update(store, roster, 503)
  eq(#lines_of(panel.text), 6, 'back to the flat list')
end

-- every job colour and every unknown-job colour is clearly different from every other
do
  local all = {}
  for k, c in pairs(hud.JOB) do all[#all + 1] = { k, c } end
  for i, c in ipairs(hud.PAL) do all[#all + 1] = { 'pal' .. i, c } end
  eq(#all, 22 + 12, 'palette sizes')
  local worst, wa, wb = 1e9
  for i = 1, #all do for j = i + 1, #all do
    local a, b = all[i][2], all[j][2]
    local d = math.sqrt((a[1]-b[1])^2 + (a[2]-b[2])^2 + (a[3]-b[3])^2)
    if d < worst then worst, wa, wb = d, all[i][1], all[j][1] end
  end end
  eq(worst >= 30, true, 'colours too close: ' .. tostring(wa) .. ' / ' .. tostring(wb) .. ' = ' .. math.floor(worst))
end

print(fails == 0 and 'COMPACT OK' or ('FAILS: ' .. fails))
