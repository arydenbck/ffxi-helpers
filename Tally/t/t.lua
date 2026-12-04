-- Stub harness (texlua). Run from the addon dir:  texlua t/t.lua
package.path = './?.lua;' .. package.path
local now = 1000
os.clock = function() return now end

local mobs = {
  [1] = { id = 1, name = 'Aryden', is_npc = false, spawn_type = 1, pet_index = 50 },
  [2] = { id = 2, name = 'Friend', is_npc = false, spawn_type = 1, pet_index = 0 },
  [3] = { id = 3, name = 'Shantotto', is_npc = true, spawn_type = 13 },
  [50] = { id = 50, name = 'Wyvern', is_npc = true, spawn_type = 14 },
  [100] = { id = 100, name = 'Goblin', is_npc = true, spawn_type = 16 },
  [101] = { id = 101, name = 'Shopkeeper', is_npc = true, spawn_type = 2 },
}
local boxes = {}
windower = {
  addon_path = './',
  ffxi = {
    get_party = function() return {
      p0 = { name = 'Aryden', mob = mobs[1] }, p1 = { name = 'Friend', mob = mobs[2] },
      p2 = { name = 'Shantotto', mob = mobs[3] } } end,
    get_mob_by_id = function(id) return mobs[id] end,
    get_mob_by_index = function(i) return mobs[i] end,
    get_player = function() return { id = 1 } end,
  },
  register_event = function() end,
  add_to_chat = function() end,
  create_dir = function() end,
}
package.loaded['texts'] = { new = function(_, s) local b = { shown = true }
  function b:show() end function b:hide() end function b:destroy() end
  function b:update(t) self.text = t.text end; boxes[#boxes + 1] = b; return b end }
package.loaded['resources'] = {
  spells = { [23] = { en = 'Dia' }, [144] = { en = 'Fire' }, [230] = { en = 'Bio' } },
  weapon_skills = { [3] = { en = 'Wasp Sting' } },
  job_abilities = { [10] = { en = 'Jump' } },
  action_messages = { [264] = { en = '${target} takes ${number} points of damage.' } },
}

local roster, classify, store, dot, metrics, hud =
  require('roster'), require('classify'), require('store'), require('dot'), require('metrics'), require('hud')
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print('FAIL', msg, tostring(a), tostring(b)) end end

roster.refresh(now)
eq(roster.is_ally(1), true, 'self'); eq(roster.is_ally(50), true, 'pet'); eq(roster.is_ally(3), true, 'trust')
eq(roster.info(50).kind, 'pet', 'pet kind'); eq(roster.info(50).owner, 1, 'pet owner')
eq(roster.info(3).kind, 'trust', 'trust kind'); eq(roster.info(3).owner, 1, 'trust owner')
eq(roster.is_enemy(100, now), true, 'goblin'); eq(roster.is_enemy(101, now), false, 'npc shop'); eq(roster.is_enemy(2, now), false, 'friend')

local function run(act)
  local ev, eng = classify.action(act, roster, dot, now)
  if eng then store.touch(now) end
  for _, e in ipairs(ev) do
    local info = e.actor == 0 and { name = 'Unattributed DoT', kind = 'other', owner = 0 } or roster.info(e.actor)
    if info then local p = store.player(e.actor, info)
      if e.t == 'swing' then store.swing(p, e.hand, e.result, e.dmg)
      elseif e.t == 'round' then store.round(p, e.hand, e.n)
      elseif e.t == 'ws' then store.ws(p, e.id, e.name, e.hits, e.dmg)
      else store.other(p, e.line, e.key, e.dmg) end end
  end
  return ev, eng
end

-- melee: 3 main (hit, crit, miss), 1 off hit  => rounds main=3, off=1
local melee = { actor_id = 1, category = 1, targets = { { id = 100, actions = {
  { message = 1, param = 100, animation = 0 }, { message = 67, param = 200, animation = 0 },
  { message = 15, param = 0, animation = 0 }, { message = 1, param = 50, animation = 1 } } } } }
run(melee)
local p = store.players()[1]
eq(p.main.swings, 3, 'main swings'); eq(p.main.hits, 1, 'main hits'); eq(p.main.crits, 1, 'crit'); eq(p.main.misses, 1, 'miss')
eq(p.off.swings, 1, 'off swings'); eq(p.main.rounds[3], 1, 'round 3'); eq(p.off.rounds[1], 1, 'off round 1')
eq(p.total, 350, 'melee total')

-- party member hit on a non-enemy NPC does not engage / record
local ev, eng = classify.action({ actor_id = 2, category = 1, targets = { { id = 101, actions = { { message = 1, param = 5, animation = 0 } } } } }, roster, dot, now)
eq(eng, false, 'npc not engaged'); eq(#ev, 0, 'npc no events')
-- buff on self does not engage
ev, eng = classify.action({ actor_id = 1, category = 6, param = 10, targets = { { id = 1, actions = { { message = 100 } } } } }, roster, dot, now)
eq(eng, false, 'self buff')
-- enemy action on us does not engage and records nothing
ev, eng = classify.action({ actor_id = 100, category = 1, targets = { { id = 1, actions = { { message = 1, param = 40, animation = 0 } } } } }, roster, dot, now)
eq(eng, false, 'enemy action'); eq(#ev, 0, 'enemy events')

-- WS: 2 hits, one miss entry => hits 3 (misses count)
run({ actor_id = 1, category = 3, param = 3, targets = { { id = 100, actions = {
  { message = 185, param = 300, has_add_effect = true, add_effect_message = 288, add_effect_param = 500 },
  { message = 185, param = 310 }, { message = 188, param = 0 } } } } })
local w = p.ws[3]
eq(w.uses, 1, 'ws uses'); eq(w.hits_hist[3], 1, 'ws hist'); eq(w.dmg, 610, 'ws dmg'); eq(p.lines.sc, 500, 'skillchain credited to ws user')
eq(p.total, 350 + 610 + 500, 'total after ws')

-- spell + DoT credit
run({ actor_id = 2, category = 4, param = 23, targets = { { id = 100, actions = { { message = 2, param = 60 } } } } })
local t = classify.tick(264, 100, 7, roster, dot, now)
eq(t.actor, 2, 'dot credited to single applier'); eq(t.line, 'dot', 'dot line')
run({ actor_id = 1, category = 4, param = 230, targets = { { id = 100, actions = { { message = 2, param = 55 } } } } })
t = classify.tick(264, 100, 7, roster, dot, now)
eq(t.actor, 0, 'two appliers -> unattributed')
-- resisted spell is not an applier
dot.clear()
run({ actor_id = 2, category = 4, param = 23, targets = { { id = 100, actions = { { message = 85, param = 0 } } } } })
eq(classify.tick(264, 100, 7, roster, dot, now).actor, 0, 'resist not applied')
-- tick on ally / non-tick / zero damage
eq(classify.tick(264, 2, 7, roster, dot, now), nil, 'tick on ally ignored')
eq(classify.tick(1, 100, 7, roster, dot, now), nil, 'non-tick id')
-- ttl
dot.applied(100, 2, 'Dia', now); now = now + 200
eq(dot.credit(100, now), nil, 'ttl expired')

-- pet melee and merge
mobs[50].is_npc = true
run({ actor_id = 50, category = 1, targets = { { id = 100, actions = { { message = 1, param = 70, animation = 0 } } } } })
local rows = metrics.damage_rows(store.players(), false, 10, roster.info)
local names = {}; for _, r in ipairs(rows) do names[r.name] = r.total end
eq(names['Wyvern'], 70, 'pet own row')
rows = metrics.damage_rows(store.players(), true, 10, roster.info)
names = {}; for _, r in ipairs(rows) do names[r.name] = r.total end
eq(names['Wyvern'], nil, 'pet merged away'); eq(names['Aryden'], 350 + 610 + 500 + 55 + 70, 'owner has pet damage')

-- clock: 5 s gap
store.reset(); now = 2000
store.touch(now); eq(store.elapsed(now + 3), 3, 'running 3s'); eq(store.running(now + 3), true, 'running')
eq(store.elapsed(now + 30), 0, 'paused after gap, last action at start so 0')
store.touch(now + 2); eq(store.elapsed(now + 4), 4, 'extend')
eq(store.elapsed(now + 60), 2, 'paused shows up to last action')
store.touch(now + 100)  -- resume, idle time removed
eq(store.elapsed(now + 103), 2 + 3, 'resumed without the idle time')

-- formatting
eq(metrics.fmt_num(1234567), '1,234,567', 'commas'); eq(metrics.fmt_num(999), '999', 'small'); eq(metrics.fmt_num(1000), '1,000', '1000')
eq(metrics.fmt_time(3605), '1:00:05', 'long time'); eq(metrics.fmt_time(75), '1:15', 'short time')

-- hud
store.reset(); store.touch(now); run(melee)
hud.self_id = 1
hud.init({ visible = true, merge = false, top = 8, hud = {} })
now = now + 1; hud.update(store, roster, now)
print(boxes[#boxes].text)
print(fails == 0 and 'ALL PASS' or ('FAILS: ' .. fails))
