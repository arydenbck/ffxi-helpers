-- GeasFete tests. Run from the GeasFete folder: texlua t/geasfete.lua
package.path = './?.lua;' .. package.path
local fails, checks = 0, 0
local function eq(a, b, m) checks = checks + 1; if a ~= b then fails = fails + 1; print('FAIL', m, tostring(a), tostring(b)) end end
local core = require('core')
local data = dofile('nms.lua')
local list = core.build(data)

-- ---- data
eq(#list, 85, 'entry count')
local zonecount = {}
for _, e in ipairs(list) do zonecount[e.zone] = (zonecount[e.zone] or 0) + 1 end
eq(zonecount["Escha - Zi'Tah"], 25, "Zi'Tah NMs"); eq(zonecount["Escha - Ru'Aun"], 32, "Ru'Aun NMs"); eq(zonecount['Reisenjima'], 28, 'Reisenjima NMs')
local keys = {}
for _, e in ipairs(list) do eq(keys[e.key], nil, 'unique key ' .. e.key); keys[e.key] = true end
for _, e in ipairs(list) do
  eq((e.items ~= nil) ~= (e.pool ~= nil), true, 'an NM has items or a pool, not both: ' .. e.name)
  if e.pool then eq(#e.pool, 9, 'pool of nine for ' .. e.zone) end
end
local wanted = core.wanted(list)
eq(wanted['Primary nazar'].ki, true, 'nazar are key items'); eq(wanted['Ashweed'].ki, false, 'ashweed is an item')
eq(wanted['Darksteel Ingot'] ~= nil, true, 'pool items are wanted too')

-- ---- plan with nothing held
local state = core.new_state()
local none = function() return 0 end
local p = core.plan(list, state, none)
eq(p.pending, 85, 'all pending')
eq(p.need['Darksteel Ingot'], 24, "Zi'Tah T1 defaults to the first pool item: 12 NMs x 2")
eq(p.need['Bhefhel Marlin'], 12, "Ru'Aun T1 default")
eq(p.need['Ancient Lumber'], 24, 'Reisenjima T1 default')
eq(p.need['Ethereal Incense'], 15, 'T2 items add up'); eq(p.need['Ayapec\'s Shell'], 15, 'T2 shells')
eq(p.need['Byakko Scrap'], 8, 'Byakko scrap 3 + 5'); eq(p.need['Seiryu Scrap'], 8, 'Seiryu scrap 3 + 5')
eq(p.need['Primary nazar'], 1, 'nazar')
-- the sheet's Rollup numbers
eq(p.need['Ashweed'], 1 + 1 + 1 + 1 + 1 + 3 + 3 + 0, "Ashweed: Alp/Bucca/Puca, Pazuzu, Wrathare (3 zi'tah) + EV, HM (2) + Albumen 3 + Erinys 3")
eq(p.need['Void Grass'], 9, 'void grass'); eq(p.need['Void Crystal'], 9, 'void crystal'); eq(p.need['Voidsnapper'], 9, 'voidsnapper')
eq(p.need['Titanite'], 10, 'titanite'); eq(p.need['Gravewood Log'], 1 + 1 + 1 + 1 + 1 + 1 + 3, 'gravewood: alp, blaze, wrathare (zitah 3) + HM, TT, GK (3) + schah 3')

-- ticking an NM drops its items; a grouped NM (several items) drops them all at once
local wep
for _, e in ipairs(list) do if e.name == 'Wrathare' then wep = e end end
core.toggle(state, wep.key)
p = core.plan(list, state, none)
eq(p.pending, 84, 'one done'); eq(p.need['Duskcrawler'], 7, 'duskcrawler drops by one with Wrathare')
core.toggle(state, wep.key)
p = core.plan(list, state, none)
eq(p.need['Duskcrawler'], 8, 'duskcrawler: blazewing, pazuzu, wrathare, MR, TT, vinipata x3')

-- shared pop counts once
local abp
for _, e in ipairs(list) do if e.name == 'Alpluachra / Bucca / Puca' then abp = e end end
eq(#abp.items, 2, 'Alpluachra / Bucca / Puca is one entry with two items')

-- ---- Tier I choice
local t1
for _, e in ipairs(list) do if e.name == 'Aglaophotis' then t1 = e end end
local ok, r = core.set_pick(state, t1, 'silk')
eq(ok, true, 'pick by partial name'); eq(r, 'Silk Cloth', 'resolved name')
p = core.plan(list, state, none)
eq(p.need['Silk Cloth'], 2, 'picked item needed'); eq(p.need['Darksteel Ingot'], 22, 'the other eleven still default'); eq(p.auto[t1.key], nil, 'a manual pick is not auto')
local ok2, err = core.set_pick(state, t1, 'Gold Obi'); eq(ok2, false, 'item from another zone refused')
local ok3 = core.set_pick(state, wep, 'Ashweed'); eq(ok3, false, 'only Tier I NMs take a choice')
core.set_pick(state, t1, 'auto'); eq(state.pick[t1.key], nil, 'auto clears the pick')
-- auto prefers what you hold
local have = function(n) if n == 'Mahogany Lumber' then return 9 end return 0 end
p = core.plan(list, core.new_state(), have)
eq(p.need['Mahogany Lumber'], 9, "auto: three NMs' worth of the item you hold (3 each)"); eq(p.need['Darksteel Ingot'], 18, 'the rest fall back to the first item')
-- shortfalls
local sh = core.shop(p, have)
local row
for _, x in ipairs(sh) do if x.name == 'Mahogany Lumber' then row = x end end
eq(row.short, 0, 'no shortfall on what you hold')
eq(sh[1].short >= sh[#sh].short, true, 'biggest shortfall first')

-- ---- who has what
local chars = { Aryden = { src = 'live', counts = { Ashweed = 2 } }, Mule = { src = 'snapshot', counts = { Ashweed = 5, Titanite = 3 } },
                Old = { src = 'findall', counts = { Ashweed = 100 } } }
local h, who = core.make_have(chars, { ['Primary nazar'] = true }, { ['Primary nazar'] = true }, { Old = true })
eq(h('Ashweed'), 7, 'mules counted, excluded character left out'); eq(h('Primary nazar'), 1, 'key item from this character'); eq(h('Secondary nazar'), 0, 'key item missing')
eq(#who('Ashweed'), 3, 'who lists everyone, including the excluded'); eq(who('Ashweed')[1].char, 'Aryden', 'who sorted')

-- ---- save / load
local st2 = core.new_state()
core.toggle(st2, wep.key); core.set_pick(st2, t1, 'Gold Ingot')
local back = core.deserialize_state(core.serialize_state(st2))
eq(back.done[wep.key], true, 'done round trip'); eq(back.pick[t1.key], 'Gold Ingot', 'pick round trip')
eq(next(core.deserialize_state('this is not lua').done), nil, 'garbage gives an empty state')
eq(next(core.deserialize_state('os.execute("echo hi")').done), nil, 'a saved file cannot run code')
local st3 = core.new_state(); st3.done['Gone|NM'] = true; core.prune(st3, list); eq(st3.done['Gone|NM'], nil, 'progress for NMs no longer in the list is dropped')

-- ---- find
eq(#core.find(list, 'wrathare'), 1, 'find by name'); eq(#core.find(list, 'ark angel'), 5, 'find by part of a name'); eq(core.find(list, 'ark angel ev')[1].name, 'Ark Angel EV', 'exact match wins')
eq(#core.find(list, 'bucca'), 1, 'find a merged NM by one of its names')

-- ---- groups
local gcount = 0; for _ in ipairs(p.groups) do gcount = gcount + 1 end
eq(gcount, 14, 'groups: 4 + 6 + 4 zone/tier/level blocks') 

-- ---- inventory (stubbed game)
local function stub_game(items, kitems)
  _G.windower = { ffxi = { get_items = function() return items end, get_key_items = function() return kitems end },
    get_dir = function(d) return d == 'snap/' and { 'inv_Mule.lua', 'other.txt' } or d == 'fa/' and { 'Ghost.lua', 'Broken.lua', 'Empty.lua', 'Old.lua', 'settings.xml', 'storages.json' } or {} end }
end
local res = { items = { [4100] = { en = 'Ashweed', enl = 'ashweed' }, [4101] = { en = 'Titanite', enl = 'titanite' }, [900] = { en = "Tuft of Camahueto's Fur", enl = "Tuft of Camahueto's Fur" }, [1] = { en = 'Other' } },
          key_items = { [3000] = { en = 'Primary nazar' }, [3001] = { en = 'Something else' } } }
local inv = require('inv')
local index = inv.index(wanted, res)
eq(index.items[4100], 'Ashweed', 'item id resolved'); eq(index.items[1], nil, 'unrelated ids ignored'); eq(index.kis[3000], 'Primary nazar', 'key item resolved')
eq(#index.missing > 10, true, 'names the game does not know are reported')
do -- abbreviated game names
    local r2 = { items = { [1] = { en = 'Mahogany Lbr.' }, [2] = { en = 'Behemoth Leather' }, [3] = { en = 'Ebony Lbr.' }, [4] = { en = 'Ebony Lbr.x' }, [5] = { en = 'Gold Ingot' } } }
    local ix = inv.index({ ['Mahogany Lumber'] = {}, ['Behemoth Leather'] = {}, ['Ebony Lumber'] = {}, ['Silk Cloth'] = {}, ['Gold Ingot'] = {} }, r2)
    eq(ix.items[1], 'Mahogany Lumber', 'Mahogany Lbr. matched'); eq(ix.items[2], 'Behemoth Leather', 'exact name still exact')
    eq(ix.items[3], 'Ebony Lumber', 'one abbreviation match'); eq(ix.items[4], nil, 'longer names are not abbreviations')
    eq(ix.missing[1], 'Silk Cloth', 'unknown stays missing'); eq(#ix.missing, 1, 'only the unknown is missing'); eq(#ix.fuzzy, 2, 'abbreviation matches are listed')
end
stub_game({ inventory = { max = 80, count = 3, [1] = { id = 4100, count = 12 }, [2] = { id = 4100, count = 3 }, [3] = { id = 1, count = 99 } },
            satchel = { max = 80, [1] = { id = 4101, count = 10 }, [2] = { id = 900, count = 5 } },
            equipment = { main = 1, main_bag = 0 }, temporary = { max = 10, [1] = { id = 4100, count = 50 } }, gil = 5 }, { 3000, 3001 })
local counts = inv.scan_items(index)
eq(counts.Ashweed, 15, 'stacks add up across slots'); eq(counts.Titanite, 10, 'other bags counted'); eq(counts["Tuft of Camahueto's Fur"], 5, 'apostrophe names match'); eq(counts.Other, nil, 'unwanted items ignored')
eq(inv.scan_kis(index)['Primary nazar'], true, 'key item seen'); eq(inv.scan_kis(index)['Something else'], nil, 'other key items ignored')
stub_game({ inventory = { max = 0 } }, {}); eq(inv.scan_items(index), nil, 'bags not loaded yet (zoning) reports nothing, not "empty"')
stub_game(nil, {}); eq(inv.scan_items(index), nil, 'no data at all')

-- snapshots round trip through disk
os.execute('rm -rf snap fa; mkdir -p snap fa')
local f = io.open('snap/inv_Mule.lua', 'w'); f:write(inv.snapshot_text('Mule', { Ashweed = 7, Titanite = 2 }, 1700000000)); f:close()
stub_game(nil, {})
local snaps = inv.read_snapshots('snap/')
eq(snaps.Mule.counts.Ashweed, 7, 'snapshot read back'); eq(snaps.Mule.src, 'snapshot', 'snapshot source')
-- findall's real layout: per bag, item id (text) -> count; slips and key items are not counted
f = io.open('fa/Ghost.lua', 'w'); f:write('return {\n["gil"] = 5,\n["inventory"] = {\n  ["4100"] = 20,\n  },\n["safe"] = {\n  ["4101"] = 4,\n  ["4100"] = 1,\n  },\n["slip 03"] = {\n  ["4100"] = 1,\n  },\n["key items"] = {\n  ["4100"] = 1,\n  },\n["temporary"] = {\n  ["4100"] = 9,\n  },\n}\n'); f:close()
f = io.open('fa/Broken.lua', 'w'); f:write('this is [[ not lua'); f:close()
f = io.open('fa/Empty.lua', 'w'); f:write('return { ["inventory"] = {  }, ["gil"] = 0 }'); f:close()
local fa = inv.read_findall('fa/', index)
eq(fa.Ghost.counts.Ashweed, 21, 'findall stacks added up (slip, key items, temporary ignored)'); eq(fa.Ghost.counts.Titanite, 4, 'findall other bag'); eq(fa.Broken, nil, 'a file that does not load is skipped'); eq(fa.Empty, nil, 'an empty character is skipped')
-- an older guess at the layout (stack tables) still works as a fallback
f = io.open('fa/Old.lua', 'w'); f:write("return { inventory = { [1] = { id = 4100, count = 3 } } }"); f:close()
eq(inv.read_findall('fa/', index).Old.counts.Ashweed, 3, 'stack-table fallback')
local all = inv.collect('Aryden', { Ashweed = 1 }, snaps, fa)
eq(all.Aryden.src, 'live', 'live wins'); eq(all.Mule.src, 'snapshot', 'snapshot beats findall for the same name'); eq(all.Ghost.src, 'findall', 'findall used for characters with nothing else')
os.execute('rm -rf snap fa')

-- ---- view
local view = require('view')
local mm = { list = list, zones = data.zones, state = core.new_state(), exclude = {}, me = 'Aryden', chars = all }
mm.have, mm.who = core.make_have(all, { ['Primary nazar'] = true }, {}, {})
mm.plan = core.plan(list, mm.state, mm.have); mm.shop = core.shop(mm.plan, mm.have)
local stt = { tab = 1, page = 1, per_page = 22, folded = {}, status = '' }
for tab = 1, 6 do
  stt.tab = tab; stt.page = 1
  local lines, zones, spans, pages = view.layout(mm, stt)
  for i, l in ipairs(lines) do
    eq(#l <= view.CONTENT, true, ('tab %d line %d fits (%d chars)'):format(tab, i, #l))
    for _, z in ipairs(zones[i] or {}) do eq(z[2] <= view.CONTENT - 1 and z[1] <= z[2], true, ('tab %d line %d zone in range'):format(tab, i)) end
    for _, s in ipairs(spans[i] or {}) do eq(s[1] <= s[2] and s[2] <= view.CONTENT - 1, true, ('tab %d line %d span in range %d-%d'):format(tab, i, s[1], s[2])) end
  end
  eq(#lines[1], view.CONTENT, 'title line is the full content width')
  eq(lines[1]:sub(-1), ']', 'title ends in a visible character')
end
-- mules are named next to the item on the Rollup page
eq(view.with_mules('Scarletite Ingot', { 'Aruthacondoin' }, 44), 'Scarletite Ingot (Aruthacondoin)', 'mule in parentheses')
eq(view.with_mules('Ashweed', {}, 44), 'Ashweed', 'no mule: plain name')
do
  local long = view.with_mules('Scarletite Ingot', { 'Aruthacondoin', 'Katanya', 'Gwynnath', 'Sirenia' }, 44)
  eq(#long <= 44 and long:find('+', 1, true) ~= nil, true, 'long mule list is cut with +N: ' .. long)
  stt.tab = 4; stt.page = 1; stt.scroll = 0
  local found
  for _, l in ipairs(view.layout(mm, stt)) do if l:find('Ashweed (', 1, true) then found = l end end
  eq(found ~= nil and found:find('Ghost', 1, true) ~= nil and found:find('Mule', 1, true) ~= nil and not found:find('Aryden', 1, true), true, 'rollup lists the mules, not this character: ' .. tostring(found))
end
-- paging reaches every line
stt.tab = 2; stt.scroll = 0
local _, _, _, pages = view.layout(mm, stt); eq(pages >= 2, true, "Ru'Aun needs more than one page")
-- picking shows the pool
stt.tab = 1; stt.page = 1; stt.picking = t1.key
local lines = view.layout(mm, stt)
local seen = false; for _, l in ipairs(lines) do if l:find('Mahogany Lumber x3', 1, true) then seen = true end end
eq(seen, true, 'the Tier I pool is listed under the NM being picked')
stt.picking = nil
-- collapsed
stt.collapsed = true; local cl = view.layout(mm, stt); eq(#cl, 1, 'collapsed window is just the title bar'); stt.collapsed = false
-- clicking zones: a checkbox toggles the right NM
local lines2, zones2 = view.layout(mm, { tab = 1, page = 1, per_page = 40, folded = {}, status = '' })
local clicked
for i, zl in ipairs(zones2) do for _, z in ipairs(zl) do if z[3] == 'toggle' and lines2[i]:find('Aglaophotis', 1, true) then clicked = z[4] end end end
eq(clicked, t1.key, 'the checkbox on the Aglaophotis line toggles Aglaophotis')

-- group header: the count sits right next to the group's title, with Complete / Clear buttons
do
  local ls, zs = view.layout(mm, { tab = 1, page = 1, per_page = 40, folded = {}, status = '' })
  local hdr, hz
  for i, l in ipairs(ls) do if l:find('v T1  Lv119', 1, true) then hdr, hz = l, zs[i] end end
  eq(hdr ~= nil, true, 'T1 header present')
  eq(hdr:find('v T1  Lv119  0/12 done', 1, true) == 1, true, 'count next to the group info: ' .. tostring(hdr))
  local acts = {}; for _, z in ipairs(hz) do acts[z[3]] = z end
  eq(acts.fold ~= nil and acts.completegroup ~= nil and acts.cleargroup ~= nil, true, 'fold, complete and clear zones on the header')
  eq(hdr:sub(acts.completegroup[1] + 1, acts.completegroup[2] + 1), '[Complete]', 'Complete button text')
  eq(hdr:sub(acts.cleargroup[1] + 1, acts.cleargroup[2] + 1), ('[Clear]  '):sub(1, acts.cleargroup[2] - acts.cleargroup[1] + 1), 'Clear button text')
  eq(acts.fold[4], "Escha - Zi'Tah|T1|119", 'group key')
  local ls2, zs2 = view.layout(mm, { tab = 1, page = 1, per_page = 40, folded = {}, status = '', confirm = 'g:' .. acts.fold[4] })
  local seen2 = false; for _, l in ipairs(ls2) do if l:find('[Sure?]', 1, true) then seen2 = true end end
  eq(seen2, true, 'Clear asks "Sure?" on the first click')
  local ls3 = view.layout(mm, { tab = 1, page = 1, per_page = 40, folded = {}, status = '', confirm = 'all' })
  local seen3 = false; for _, l in ipairs(ls3) do if l:find('Sure? clears every zone', 1, true) then seen3 = true end end
  eq(seen3, true, 'Clear all asks first')
end
-- scrolling: an offset into the lines, clamped to the end
do
  local sc = { tab = 2, page = 1, per_page = 10, folded = {}, status = '', scroll = 0 }
  local a = view.layout(mm, sc)
  sc.scroll = 5; local b = view.layout(mm, sc)
  local function find(ls, t) for i, l in ipairs(ls) do if l:find(t, 1, true) then return i end end end
  eq(find(a, 'Met') ~= nil and find(b, 'Met') == nil, true, 'scrolling 5 lines moves the first NMs out of view')
  sc.scroll = 9999; view.layout(mm, sc)
  eq(sc.scroll > 0 and sc.scroll < 200, true, 'scroll is clamped to the end of the list: ' .. sc.scroll)
  sc.scroll = -4; view.layout(mm, sc); eq(sc.scroll, 0, 'and to the top')
end

-- print one page of each view so the layout can be eyed
if arg and arg[1] == 'show' then
  for tab = 1, 6 do
    stt.tab = tab; stt.page = 1; stt.per_page = 30
    local ls, _, sp = view.layout(mm, stt)
    print(('---- tab %d'):format(tab))
    for _, l in ipairs(ls) do print('|' .. l) end
  end
end
print(checks .. ' checks, ' .. fails .. ' failures')
os.exit(fails == 0 and 0 or 1)
