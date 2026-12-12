-- Report module on the session fixture. Run: texlua t/report.lua
package.path = './?.lua;' .. package.path
local sent, chat = {}, {}
windower = { addon_path = './', send_command = function(c) sent[#sent + 1] = c end, add_to_chat = function(_, m) chat[#chat + 1] = m end,
  create_dir = function(d) os.execute('mkdir -p "' .. d .. '"') end,
  ffxi = { get_party = function() return {} end, get_mob_by_id = function() end, get_mob_by_index = function() end } }
local report, store, roster, metrics = require('report'), require('store'), require('roster'), require('metrics')
local snap = require('snapshot')
local fails = 0
local function eq(a, b, m) if a ~= b then fails = fails + 1; print('FAIL', m, tostring(a), tostring(b)) end end
local pl, el = snap.read('data/export/Tally_session_1205.csv'); store.load(pl, el)
local rows = report.rows(store, roster, 100, false)
eq(#rows >= 2, true, 'fixture has players')

-- value names
eq(report.find('DPS'), 'dps', 'dps'); eq(report.find('%'), 'pct', '%'); eq(report.find('WSMax'), 'max', 'header name'); eq(report.find('wsmax'), 'max', 'lowercase header')
eq(report.find('mb'), 'mb', 'key'); eq(report.find('nonsense'), nil, 'unknown')
local keys, bad = report.parse_values('dps, wsmax % bogus dps')
eq(table.concat(keys, ','), 'dps,max,pct', 'parse_values drops repeats'); eq(bad[1], 'bogus', 'unknown name reported')
eq(report.values_string({ 'dps', 'pct' }), 'dps,pct', 'values_string')
eq(report.channel('P'), 'party', 'alias p'); eq(report.channel('ls2'), 'ls2', 'ls2'); eq(report.channel('l'), 'ls', 'alias l'); eq(report.channel('xyz'), nil, 'bad channel')

-- ranking: by the first value, highest first, and a different first value reorders
local r1 = report.rank(rows, { 'dps' })
for i = 2, #r1 do eq(r1[i - 1].sort >= r1[i].sort, true, 'ranked by dps, descending') end
eq(r1[1].rank, 1, 'rank starts at 1'); eq(#r1[1].cells, 1, 'one cell per value')
local r2 = report.rank(rows, { 'max', 'dps' })
for i = 2, #r2 do eq(r2[i - 1].sort >= r2[i].sort, true, 'ranked by WSMax') end
eq(#r2[1].cells, 2, 'two cells'); eq(r2[1].cells[1], report.value(r2[1].rec, 'max'), 'cell text is the value')
for _, e in ipairs(r2) do eq(e.sort > 0, true, 'players with nothing in the ranked value are left out') end

-- chat lines
local lines = report.chat_lines(rows, { 'dps', 'pct' }, 5, 'Tally Damage 12:11')
eq(lines[1]:find('^Tally Damage 12:11 %- top %d by DPS %(DPS, %%%)$') ~= nil, true, 'heading: ' .. lines[1])
eq(#lines >= 2, true, 'at least one player line')
for _, l in ipairs(lines) do eq(#l <= report.MAX_LINE or l == lines[1], true, 'line fits: ' .. #l); eq(l:find('[;\n]') == nil, true, 'no ; or newline') end
eq(lines[2]:find('^1%.') ~= nil, true, 'first player is rank 1')
-- many players pack into several lines, none too long
local big = {}
for i = 1, 18 do big[i] = { key = i, name = 'Player' .. i, total = 1000 * (19 - i), dps = 100 * (19 - i), pct = 5.5, h = nil, melee = 0, ranged = 0, ws = 0, spell = 0, mb = 0, ja = 0, sc = 0, add = 0, spike = 0, counter = 0, kick = 0, max = 0, mb_max = 0, sc_max = 0, taken = 0, heal = 0, tk_max = 0, heal_max = 0 } end
local bl = report.chat_lines(big, { 'total', 'dps', 'pct' }, 18, 'T')
eq(#bl > 3, true, 'eighteen players need several lines: ' .. #bl); for i = 2, #bl do eq(#bl[i] <= report.MAX_LINE, true, 'packed line fits ' .. #bl[i]) end
eq(bl[2]:find('1%.Player1 19,000 1,800 5.5%%') ~= nil or bl[2]:find('1%.Player1 18,000 1,800 5.5%%') ~= nil, true, 'cells in the order asked: ' .. bl[2])
local none = report.chat_lines({}, { 'heal' }, 5, 'T'); eq(#none, 1, 'nothing to report: one line'); eq(none[1]:find('nothing recorded') ~= nil, true, 'says so')

-- posting: me prints at once, other channels queue and are paced
report.post('me', { 'a', 'b' }); eq(#chat, 2, 'me prints directly'); eq(#sent, 0, 'nothing sent to the game for me')
eq(report.post('party', { 'one', 'two', 'three' }), 3, 'three lines queued'); eq(report.pending(), 3, 'pending 3')
eq(report.pump(10), true, 'first goes at once'); eq(sent[1], 'input /p one', 'party prefix'); eq(report.pump(10.5), false, 'too soon'); eq(#sent, 1, 'still one')
eq(report.pump(11.5), true, 'after the gap'); eq(sent[2], 'input /p two', 'second line'); eq(report.pump(13), true, 'third'); eq(report.pending(), 0, 'drained'); eq(report.pump(20), false, 'nothing left')
report.post('ls2', { 'x' }); report.pump(30); eq(sent[#sent], 'input /l2 x', 'ls2 prefix')
report.post('say', { 'y' }); report.pump(40); eq(sent[#sent], 'input /s y', 'say prefix')
report.post('party', { 'p', 'q' }); eq(report.cancel(), 2, 'cancel drops the queue'); eq(report.pending(), 0, 'empty')
report.post(nil, { 'tell me' }, 'Bob'); report.pump(50); eq(sent[#sent], 'input /t Bob tell me', 'tell')

-- templates
eq(report.valid_name('Tank_1'), 'tank_1', 'valid name, lowercased'); eq(report.valid_name('1abc'), nil, 'must start with a letter'); eq(report.valid_name('a b'), nil, 'no spaces')
eq(report.valid_name('party'), nil, 'channel names are reserved'); eq(report.valid_name('file'), nil, 'command words are reserved'); eq(report.valid_name('p'), nil, 'channel alias reserved'); eq(report.valid_name(string.rep('x', 17)), nil, 'too long'); eq(report.valid_name(nil), nil, 'nil')
local ts, replaced = report.template_set('', 'tank', { 'dps', 'pct', 'heal' }); eq(ts, 'tank:dps,pct,heal@6', 'first template, default limit 6'); eq(replaced, false, 'new')
ts, replaced = report.template_set(ts, 'dd', { 'dps', 'max' }); eq(ts, 'tank:dps,pct,heal@6|dd:dps,max@6', 'second template appended')
ts, replaced = report.template_set(ts, 'tank', { 'heal' }, 3); eq(ts, 'tank:heal@3|dd:dps,max@6', 'same name replaces in place, with its new limit'); eq(replaced, true, 'replaced flag')
eq(#report.templates(ts), 2, 'two templates'); eq(report.templates(ts)[2].name, 'dd', 'order kept')
eq(table.concat(report.template_keys(ts, 'DD'), ','), 'dps,max', 'lookup is case-insensitive'); eq(report.template_keys(ts, 'nope'), nil, 'unknown template')
eq(report.template_keys('bad:zzz', 'bad'), nil, 'a template with no valid values is unusable')
local after, found = report.template_delete(ts, 'tank'); eq(after, 'dd:dps,max@6', 'deleted'); eq(found, true, 'found'); local _, nf = report.template_delete(after, 'tank'); eq(nf, false, 'already gone')
eq(#report.templates('garbage|:|x'), 0, 'garbage ignored')
-- row limits
local _, lim = report.template_keys('top5:dps@5', 'top5'); eq(lim, 5, 'limit read back')
_, lim = report.template_keys('old:dps,pct', 'old'); eq(lim, 6, 'a template saved without a limit gets 6')
_, lim = report.template_keys('big:dps@99', 'big'); eq(lim, 18, 'a stored limit above 18 is capped'); _, lim = report.template_keys('zero:dps@0', 'zero'); eq(lim, 1, 'and below 1 raised')
eq(report.parse_limit(nil), 6, 'default limit'); eq(report.parse_limit('1'), 1, 'min'); eq(report.parse_limit('18'), 18, 'max'); eq(report.parse_limit('5'), 5, 'five')
eq(select(2, report.parse_limit('0')), 'bad', '0 refused'); eq(select(2, report.parse_limit('19')), 'bad', '19 refused'); eq(select(2, report.parse_limit('abc')), 'bad', 'text refused'); eq(select(2, report.parse_limit('2.5')), 'bad', 'fraction refused')
ts = report.template_set('', 'top5dd', { 'dps' }, 5); eq(ts, 'top5dd:dps@5', 'stored with its limit')

-- files
os.remove('data/reports/t_report.txt'); os.remove('data/reports/t_report.csv')
local path = report.save(rows, { 'dps', 'max', 'pct' }, 'Tally Damage', 't_report', 'txt')
eq(path, './data/reports/t_report.txt', 'path'); local f = io.open(path); local body = f:read('*a'); f:close()
eq(body:find('Tally Damage') ~= nil and body:find('ranked by DPS') ~= nil, true, 'file heading'); eq(body:find('WSMax') ~= nil, true, 'file has the value headers')
eq(select(2, body:gsub('\n', '\n')) >= 4 + #report.rank(rows, { 'dps' }) - 1, true, 'file lists every ranked player')
local cpath = report.save(rows, { 'dps', 'pct' }, 'T', 't_report', 'csv', function(id) return id == 1 and 1 or nil end)
f = io.open(cpath); local cb = f:read('*a'); f:close(); eq(cb:find('^rank,name,party,DPS,%%\n') ~= nil, true, 'csv header: ' .. cb:sub(1, 30))
eq(report.save(rows, {}, 'T', '../../bad name!', 'txt') ~= nil, true, 'unsafe characters are dropped from the name')
eq(report.save(rows, {}, 'T', '', 'txt'):find('report_%d+_%d+') ~= nil, true, 'default name is a timestamp')
os.remove('data/reports/t_report.txt'); os.remove('data/reports/t_report.csv'); os.remove('data/reports/badname.txt'); os.execute('rm -f data/reports/report_*.txt')
print(fails == 0 and 'REPORT OK' or ('FAILS: ' .. fails))
