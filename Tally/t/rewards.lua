-- rewards.lua: packet messages, currencies (gained/spent), merit and job points, pins, throttle, reports. Run: texlua t/rewards.lua
package.path = './?.lua;' .. package.path
local R = require('rewards')
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print('FAIL', msg, tostring(a), tostring(b)) end end

R.set_self('Aryden', 15834, 'Ninja')
-- action messages as PointWatch reads them
eq(R.exp_msg(1234, 8, 't'), 'xp', 'message 8 is xp'); eq(R.exp_msg(100, 105, 't'), 'xp', 'message 105 is xp'); eq(R.core('xp'), 1334, 'xp total')
eq(R.exp_msg(45000, 253, 't'), 'xp', 'message 253 (EXP chain) is xp'); eq(R.core('xp'), 46334, 'chain xp is counted as well'); R.exp_msg(-45000, 253, 't'); R.exp_msg(0, 253, 't'); eq(R.core('xp'), 46334, 'zero and negative amounts are ignored')
R.wipe(); eq(R.exp_msg(1234, 8, 't'), 'xp'); eq(R.exp_msg(100, 105, 't'), 'xp')   -- back to 1334 for the lines below
eq(R.exp_msg(300, 371, 't'), 'lp', '371 is limit points'); eq(R.exp_msg(200, 372, 't'), 'lp', '372 is limit points'); eq(R.core('lp'), 500, 'lp total')
eq(R.exp_msg(56, 718, 't'), 'cp', '718 capacity'); eq(R.exp_msg(44, 735, 't'), 'cp', '735 capacity'); eq(R.core('cp'), 100, 'cp total')
eq(R.exp_msg(300, 809, 't'), 'ep', '809 exemplar'); eq(R.exp_msg(10, 810, 't'), 'ep', '810 exemplar'); eq(R.core('ep'), 310, 'ep total')
eq(R.exp_msg(99, 6, 't'), nil, 'other messages ignored'); eq(R.exp_msg(0, 8, 't'), nil, 'zero ignored'); eq(R.exp_msg('x', 8, 't'), nil, 'junk ignored')
eq(R.core_count('xp'), 2, 'counts')
eq(R.looks_like_reward('Aryden obtains 50 Bayld.'), true, 'bayld line looks like a reward'); eq(R.looks_like_reward('Bolvanger obtains 50 Bayld.'), false, 'not mine')

-- merit points: whole numbers only, 10,000 limit points each, counting from where the limit points started
R.reset()
R.points_packet({ ['Limit Points'] = 9000, ['Merit Points'] = 10, ['Max Merit Points'] = 30, Order = 2 })
R.exp_msg(500, 371, 't'); eq(R.value('mp'), 0, 'no merit yet: 9,500 of 10,000')
R.exp_msg(700, 371, 't'); eq(R.value('mp'), 1, 'crossing 10,000 gives one merit point (derived, carries the start)')
R.points_packet({ ['Limit Points'] = 200, ['Merit Points'] = 11, ['Max Merit Points'] = 30 }); eq(R.value('mp'), 1, 'the merit packet agrees')
R.points_packet({ ['Limit Points'] = 200, ['Merit Points'] = 5 }); eq(R.value('mp'), 1, 'spending merits does not lower the gain')
R.reset(); R.points_packet({ ['Limit Points'] = 0, ['Merit Points'] = 1 }); R.points_packet({ ['Limit Points'] = 100, ['Merit Points'] = 3 })
eq(R.value('mp'), 2, 'the merit packet alone is enough')
-- job points: 30,000 capacity points each; per-job labels
R.reset(); R.points_packet({ ['Ninja Capacity Points'] = 29000, ['Ninja Job Points'] = 5, ['Warrior Job Points'] = 2, ['Warrior Capacity Points'] = 100 })
R.exp_msg(1500, 718, 't'); eq(R.value('jp'), 1, 'job point from 29,000 + 1,500 capacity points')
R.reset(); R.points_packet({ ['Ninja Capacity Points'] = 0 }); R.reset(); R.exp_msg(29999, 718, 't'); eq(R.value('jp'), 0, 'not yet'); R.exp_msg(1, 718, 't'); eq(R.value('jp'), 1, '30,000 capacity points is one job point')
R.reset(); R.points_packet({ ['Ninja Job Points'] = 5 }); R.points_packet({ ['Ninja Job Points'] = 7 }); eq(R.value('jp'), 2, 'job points from the packet')
-- unity points (0x061) and sparks (0x110) are currencies
R.reset(); R.stats_packet({ ['Unity Points'] = 100, ['Current Exemplar Points'] = 5 }); R.stats_packet({ ['Unity Points'] = 130 })
local g = {}; for _, r in ipairs(R.rows('unity')) do g[#g + 1] = r end
eq(g[1].value, 30, 'unity points gained via 0x061')
R.sparks_packet({ ['Sparks Total'] = 1000 }); R.sparks_packet({ ['Sparks Total'] = 1250 }); eq(R.rows('sparks')[1].value, 250, 'sparks via 0x110')

-- currency packets matched by label; gained, spent and net kept apart
R.reset()
local pkt = { ['Conquest Points (San d\'Oria)'] = 100, ['Conquest Points (Bastok)'] = 20, ['Cruor'] = 1000, ['Escha Silt'] = 1000, ['Escha Beads'] = 50,
    ['Imperial Standing'] = 40, ['Imperial Standing Accolades'] = 3, ['Unity Accolades'] = 130, ['Bayld'] = 7000, ['Zorg'] = 4, _name = 'x', ['Unknown 1'] = 5 }
eq(R.snapshot(pkt, 0x113), 0, 'first read sets the baseline, no change'); eq(R.has_snapshot(), true, 'snapshot seen')
pkt['Cruor'] = 1400; pkt['Conquest Points (Bastok)'] = 45; pkt['Imperial Standing Accolades'] = 5
eq(R.snapshot(pkt, 0x113), 3, 'three currencies changed')
local got = {}
for _, r in ipairs(R.rows('cruor,conq,isacc,imperial')) do got[r.label] = r end
eq(got['Cruor'].value, 400, 'cruor +400'); eq(got['Conquest Points (Bastok)'].value, 25, 'conquest Bastok +25'); eq(got['Conquest Points (San d\'Oria)'].value, 0, 'Sandy 0')
eq(got['Imperial Standing Accolades'].value, 2, 'accolades have their own row'); eq(got['Imperial Standing'].value, 0, 'imperial standing not mixed up with its accolades')
-- the escha case: kill (+500), buy (-800), kill (+500)
pkt['Escha Silt'] = 1500; R.snapshot(pkt, 0x113); pkt['Escha Silt'] = 700; R.snapshot(pkt, 0x113); pkt['Escha Silt'] = 1200; R.snapshot(pkt, 0x113)
local silt = R.rows('silt')[1]
eq(silt.value, 1000, 'silt gained 1000'); eq(silt.spent, 800, 'silt spent 800'); eq(silt.net, 200, 'silt net +200'); eq(silt.start, 1000, 'started at 1000'); eq(silt.now, 1200, 'now 1200')
eq(R.rows('bayld,scyld')[2].known, false, 'a currency never seen is shown as unknown')
eq(R.rows('unity')[1].known, true, 'unity matched through the currency lists too')
-- gil
R.gil(5000); R.gil(5600); R.gil(5100); R.gil(5300); local gil = R.rows('gil')[1]
eq(gil.value, 800, 'gil gained'); eq(gil.spent, 500, 'gil spent'); eq(gil.net, 300, 'gil net')

-- reset: baselines move up, core clears
R.exp_msg(500, 8, 't'); R.reset(); eq(R.core('xp'), 0, 'reset clears xp'); eq(R.rows('cruor')[1].value, 0, 'reset zeroes the currency gain'); eq(R.rows('silt')[1].spent, 0, 'and the spending')
pkt['Cruor'] = 1450; R.snapshot(pkt, 0x113); eq(R.rows('cruor')[1].value, 50, 'gain counted from the reset')

-- pins
eq(R.is_pinned('xp,cruor', 'cruor'), true, 'pinned'); eq(R.toggle_pin('xp,cruor', 'xp'), 'cruor', 'unpin')
eq(R.toggle_pin('cruor', 'xp'), 'xp,cruor', 'pin keeps the settings order'); eq(R.toggle_pin('xp', 'nonsense'), 'xp', 'unknown key ignored')
eq(R.toggle_pin('gil', 'xp'), 'xp,gil', 'gil is a pinnable item')

-- throttle: a burst of reward lines costs one request
R.trigger(100, 'a'); R.trigger(100.5, 'b'); R.trigger(101, 'c')
eq(R.due(101), false, 'not before the delay'); eq(R.due(103.1), true, 'due after the delay'); eq(R.due(103.2), false, 'only once')
R.trigger(104, 'd'); eq(R.due(108), false, 'not within 10 s of the last request'); eq(R.due(113.5), true, 'due after the gap')
eq(R.manual_due(114), false, 'manual: 2 s gap'); eq(R.manual_due(120), true, 'manual ok later')

-- chat report: every point type, rate per hour for all of them (EP included)
R.reset(); R.exp_msg(1000, 8, 't'); R.exp_msg(20000, 371, 't'); R.exp_msg(300, 809, 't'); R.exp_msg(61000, 718, 't')
local rows = {}; for _, r in ipairs(R.rows('xp,lp,mp,cp,jp,ep')) do rows[r.key] = r end
eq(rows.mp.value, 2, 'MP 2 from 20,000 LP'); eq(rows.jp.value, 2, 'JP 2 from 61,000 CP'); eq(rows.ep.value, 300, 'EP 300'); eq(rows.ep.per_hour > 0, true, 'EP has a rate per hour')
local lines = R.chat_lines('xp,lp,mp,cp,jp,ep', 'Tally Rewards 0:10')
eq(#lines >= 1, true, 'lines'); eq(lines[1]:find('Experience %+1,000') ~= nil, true, 'xp in the report: ' .. lines[1])
local joined = table.concat(lines, ' | '); eq(joined:find('Merit points %+2') ~= nil and joined:find('Exemplar points %+300') ~= nil, true, 'merit and exemplar in the report: ' .. joined)
for _, l in ipairs(R.chat_lines('xp,lp,mp,cp,jp,ep,cruor,gil', 'T', 40)) do eq(#l <= 60, true, 'line length ok: ' .. l) end
pkt['Escha Silt'] = 1200; R.snapshot(pkt, 0x113); pkt['Escha Silt'] = 900; R.snapshot(pkt, 0x113); pkt['Escha Silt'] = 1300; R.snapshot(pkt, 0x113)
eq(table.concat(R.chat_lines('silt', 'T'), ' '):find('Escha Silt %+400 %(spent 300%)') ~= nil, true, 'gained and spent in the report')

-- cell and csv
eq(R.cell('xp', 15834) ~= '-', true, 'own row has a number'); eq(R.cell('xp', 1), '-', 'other rows show a dash')
local n = R.csv('data/rewards_test.csv', 'x'); local f = io.open('data/rewards_test.csv'); local body = f:read('*a'); f:close(); os.remove('data/rewards_test.csv')
eq(n > 0 and body:find('item,gained,spent,net,per_hour', 1, true) ~= nil and body:find('Escha Silt,', 1, true) ~= nil, true, 'csv written')


-- ---- things the first game log showed ----
-- two labels that both match "domain points" must not overwrite each other (they flipped 1880 <-> 0 on every read)
R.wipe()
local dp = { ['Domain Points'] = 1880, ['Domain Points Stored'] = 0 }
R.snapshot(dp, 0x118); eq(R.snapshot(dp, 0x118), 0, 'same packet twice: nothing changed'); eq(R.snapshot(dp, 0x118), 0, 'and again')
local dom = R.rows('domain'); eq(#dom, 2, 'each label has its own row'); eq(dom[1].value + dom[2].value, 0, 'no phantom gains or spending'); eq(dom[1].spent + dom[2].spent, 0, 'no phantom spending')
-- "spent job points" is not job points
R.wipe(); R.points_packet({ ['Ninja Job Points'] = 500, ['Ninja Spent Job Points'] = 2100 }); R.points_packet({ ['Ninja Job Points'] = 500, ['Ninja Spent Job Points'] = 2200 })
eq(R.value('jp'), 0, 'spent job points do not count as job points gained')
-- at the merit cap, limit points roll over but no merit point is gained
R.wipe(); R.points_packet({ ['Limit Points'] = 5424, ['Merit Points'] = 75 }); R.exp_msg(6300, 372, 't'); R.points_packet({ ['Limit Points'] = 1724, ['Merit Points'] = 75 })
eq(R.value('mp'), 0, 'merits already at 75: no merit point gained')
R.wipe(); R.points_packet({ ['Limit Points'] = 5424, ['Merit Points'] = 74 }); R.exp_msg(6300, 372, 't'); eq(R.value('mp'), 1, 'one short of the cap: the merit point counts')
-- at the job point cap of 500, capacity points do not give job points
R.wipe(); R.set_self('Aryden', 15834, 'Ninja', 0); R.points_packet({ ['Ninja Job Points'] = 500, ['Ninja Capacity Points'] = 100 }); R.exp_msg(60000, 718, 't')
eq(R.value('jp'), 0, 'job points already at 500: none gained')
R.wipe(); R.points_packet({ ['Ninja Job Points'] = 498, ['Ninja Capacity Points'] = 100 }); R.exp_msg(90000, 718, 't'); eq(R.value('jp'), 2, 'two short of the cap: only two count')
-- conquest points: only your own nation
R.wipe(); R.set_self('Aryden', 15834, 'Ninja', 0)
local cq = { ['Conquest Points (San d\'Oria)'] = 100, ['Conquest Points (Bastok)'] = 5, ['Conquest Points (Windurst)'] = 7 }
R.snapshot(cq, 0x113); cq['Conquest Points (San d\'Oria)'] = 150; R.snapshot(cq, 0x113)
local cr = R.rows('conq'); eq(#cr, 1, 'one conquest row'); eq(cr[1].label, "Conquest Points (San d'Oria)", 'your nation'); eq(cr[1].value, 50, 'gained 50')
R.set_self('Aryden', 15834, 'Ninja', 2); cr = R.rows('conq'); eq(#cr, 1, 'one row for Windurst too'); eq(cr[1].label, 'Conquest Points (Windurst)', 'Windurst')
R.set_self('Aryden', 15834, 'Ninja', nil); eq(#R.rows('conq'), 3, 'unknown nation: all three are shown rather than none')
R.set_self('Aryden', 15834, 'Ninja', 0)
-- chat lines that carry the new balance are a read of that currency
R.wipe(); R.snapshot({ Potpourri = 93838 }, 0x118)
eq(R.chat('Aryden gains potpourri for a total of 93839!'), true, 'potpourri line used'); eq(R.rows('potpourri')[1].value, 1, 'potpourri +1 from the chat total')
R.snapshot({ ['Sparks of Eminence'] = 1000 }, 0x113)
eq(R.chat('You receive 100 sparks of eminence, and now possess a total of 1,100.'), true, 'sparks line used'); eq(R.rows('sparks')[1].value, 100, 'sparks +100')
eq(R.chat('Bolvanger gains potpourri for a total of 5!'), false, 'someone else\'s line ignored')
-- noisy lines do not look like rewards
eq(R.looks_like_reward('You do not meet the requirements to obtain the wind crystal.Wind crystal lost.'), false, 'wind crystal line')
eq(R.looks_like_reward('Aryden obtains a bat fang.'), false, 'item drop line')
eq(R.looks_like_reward('You already possess that item and are unable to receive your just reward!'), false, 'already possess')
eq(R.looks_like_reward('Aryden gains 100 limit points.'), true, 'limit point line')

-- the label list
R.wipe(); R.snapshot({ Cruor = 5, ['Dominion Notes'] = 9 }, 0x113)
local lab = table.concat(R.labels_report(), '\n'); eq(lab:find('Cruor') ~= nil and lab:find('-> Cruor', 1, true) ~= nil, true, 'matched label listed'); eq(lab:find('Dominion Notes') ~= nil and lab:find('(not tracked)', 1, true) ~= nil, true, 'unmatched label listed')

-- assault points, chocobucks, legion, nyzul, op credits, zeni
R.wipe(); R.set_self('Aryden', 15834, 'Ninja', 0)
local ex = { ['Assault Points (Ilrusi Atoll)'] = 0, ['Assault Points (Lebros Cavern)'] = 2905, ['Assault Points (Leujaoam Sanctum)'] = 3535, ['Assault Points (M.J.T.G.)'] = 3680,
  ['Assault Points (Periqia)'] = 2535, ['Chocobucks (Bastok)'] = 0, ["Chocobucks (San d'Oria)"] = 0, ['Chocobucks (Windurst)'] = 0, ['Legion Points'] = 24450,
  ['Nyzul Tokens'] = 6133, ['Op Credits'] = 7, ['Zeni'] = 996, ['Resistance Credits'] = 300, ['Dominion Notes'] = 7574 }
R.snapshot(ex, 0x113); ex['Assault Points (Periqia)'] = 2600; ex['Zeni'] = 1000; ex['Legion Points'] = 24400; ex['Op Credits'] = 9; ex['Nyzul Tokens'] = 6200; ex['Chocobucks (Windurst)'] = 3
R.snapshot(ex, 0x113)
eq(#R.rows('assault_all'), 5, 'all assault areas: five rows'); eq(#R.rows('choco_all'), 3, 'all chocobucks: three rows')
eq(#R.rows('assault_periqia'), 1, 'one assault area on its own'); eq(R.rows('assault_periqia')[1].value, 65, 'Periqia +65')
eq(R.rows('assault_lebros')[1].value, 0, 'Lebros unchanged'); eq(R.rows('choco_windurst')[1].value, 3, 'Windurst chocobucks +3')
eq(#R.rows('assault_periqia,assault_all'), 5, 'a member and the group together do not repeat rows'); eq(#R.rows('assault,choco'), 8, 'the 0.7.4 pin names still work')
eq(R.rows('assault_all')[1].label, 'Assault Points (Ilrusi Atoll)', 'rows keep the game\'s own labels')
local function one(p) return R.rows(p)[1] end
eq(one('zeni').value, 4, 'zeni +4'); eq(one('legion').spent, 50, 'legion spent 50'); eq(one('opcred').value, 2, 'op credits +2'); eq(one('nyzul').value, 67, 'nyzul +67')
local per = 0; for _, r in ipairs(R.rows('assault_all')) do per = per + r.value end; eq(per, 65, 'assault +65 in Periqia')
eq(table.concat(R.labels_report(), ' '):find('Resistance Credits[^\n]*not tracked') ~= nil, true, 'op credits did not swallow resistance credits')


-- ---- rolling rate (PointWatch's method), stop / start ----
do
  local real_clock = os.clock
  local T = 0; os.clock = function() return T end
  R.wipe(); R.set_self('A', 1, 'Ninja', 0)
  for _, at in ipairs({ 10, 70, 130, 190, 250 }) do T = at; R.exp_msg(400, 809, 'test') end
  T = 310
  eq(R.value('ep'), 2000, 'five kills of 400 EP')
  eq(R.rows('ep')[1].rolling, 24000, 'rolling: 2000 over the oldest age 300 s = 24000/hr')
  eq(R.rows('ep')[1].per_hour, math.floor(2000 / 310 * 3600), 'per hour is still the whole-session average')
  T = 1000; eq(R.rows('ep')[1].rolling, 0, 'gains older than 10 minutes drop out')
  R.exp_msg(400, 809, 'test'); T = 1020; eq(R.rows('ep')[1].rolling, 0, 'oldest gain is 20 s old: under the 29 s floor, so 0')
  T = 1060; eq(R.rows('ep')[1].rolling, 24000, '400 over 60 s = 24000/hr')
  -- stop: time and counting stand still
  local e0 = R.elapsed(); R.stop(); eq(R.is_stopped(), true, 'stopped')
  T = T + 500; eq(R.elapsed(), e0, 'elapsed does not move while stopped'); eq(R.rows('ep')[1].rolling, 24000, 'rolling holds still while stopped')
  eq(R.exp_msg(999, 809, 'test'), nil, 'points are not counted while stopped'); eq(R.value('ep'), 2400, 'ep unchanged while stopped')
  R.snapshot({ Cruor = 100 }, 0x113); R.snapshot({ Cruor = 150 }, 0x113)
  eq(R.rows('cruor')[1].value, 0, 'currency change while stopped is not a gain'); eq(R.rows('cruor')[1].net, 0, 'and not in the net either')
  R.reset(); eq(R.is_stopped(), true, 'a reset keeps the timer stopped')
  R.start(); eq(R.is_stopped(), false, 'started'); R.snapshot({ Cruor = 200 }, 0x113)
  eq(R.rows('cruor')[1].value, 50, 'counted again after start'); eq(R.rows('cruor')[1].net, 50, 'net counts only what happened while running')
  T = T + 100; eq(math.floor(R.elapsed()), 100, 'elapsed runs again from the reset')
  local w = R.csv('./data/export/rewards_roll.csv', 't'); local f = io.open('./data/export/rewards_roll.csv'); local body = f:read('*a'); f:close(); os.remove('./data/export/rewards_roll.csv')
  eq(body:find('item,gained,spent,net,per_hour,start,now,rolling', 1, true) ~= nil, true, 'csv has the rolling column')
  os.clock = real_clock
end

if fails > 0 then print('FAILS: ' .. fails) os.exit(1) else print('REWARDS OK') end
