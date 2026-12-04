-- store.lua: running totals per player plus the fight clock.
-- Everything the HUD shows is read from these totals; nothing is rescanned.

local store = {}

store.gap = 5          -- seconds without an action before the clock pauses
local players = {}
local dirty = false
local clock = { active = false, acc = 0, seg = 0, last = 0 }

local function hand_rec()
    return { swings = 0, hits = 0, crits = 0, misses = 0, dmg = 0, min = nil, max = 0,
             rounds = {}, last_round = nil }
end

local function new_player(id, name, kind, owner)
    return {
        id = id, name = name, kind = kind, owner = owner or id,
        main = hand_rec(), off = hand_rec(), ranged = hand_rec(),
        ws = {},            -- id -> { name, uses, hits_hist = {n=count}, dmg }
        lines = { ja = 0, spell = 0, mb = 0, sc = 0, add = 0, spike = 0, counter = 0, kick = 0, dot = 0 },
        other = {},         -- "line:key" -> { line, key, dmg, n }
        melee_dmg = 0, ranged_dmg = 0, ws_dmg = 0, total = 0,
    }
end

function store.reset()
    players = {}
    clock = { active = false, acc = 0, seg = 0, last = 0 }
    dirty = true
end

function store.players() return players end
function store.is_dirty() return dirty end
function store.clear_dirty() dirty = false end
function store.mark_dirty() dirty = true end

function store.player(id, info)
    local p = players[id]
    if not p then
        p = new_player(id, info.name, info.kind, info.owner)
        players[id] = p
    end
    return p
end

function store.swing(p, hand, result, dmg)
    local h = p[hand]
    h.swings = h.swings + 1
    if result == 'hit' then h.hits = h.hits + 1
    elseif result == 'crit' then h.crits = h.crits + 1
    else h.misses = h.misses + 1 end
    if dmg > 0 then
        h.dmg = h.dmg + dmg
        if not h.min or dmg < h.min then h.min = dmg end
        if dmg > h.max then h.max = dmg end
        if hand == 'ranged' then p.ranged_dmg = p.ranged_dmg + dmg else p.melee_dmg = p.melee_dmg + dmg end
        p.total = p.total + dmg
    end
    dirty = true
end

function store.round(p, hand, n)
    local h = p[hand]
    local key = n > 4 and 4 or n
    h.rounds[key] = (h.rounds[key] or 0) + 1
    h.last_round = n   -- metrics can drop the final round of a fight
end

function store.ws(p, id, name, hits, dmg)
    local w = p.ws[id]
    if not w then
        w = { name = name, uses = 0, hits_hist = {}, dmg = 0 }
        p.ws[id] = w
    end
    w.uses = w.uses + 1
    w.hits_hist[hits] = (w.hits_hist[hits] or 0) + 1
    w.dmg = w.dmg + dmg
    p.ws_dmg = p.ws_dmg + dmg
    p.total = p.total + dmg
    dirty = true
end

function store.other(p, line, key, dmg)
    p.lines[line] = (p.lines[line] or 0) + dmg
    local k = line .. ':' .. key
    local o = p.other[k]
    if not o then o = { line = line, key = key, dmg = 0, n = 0 }; p.other[k] = o end
    o.dmg = o.dmg + dmg
    o.n = o.n + 1
    p.total = p.total + dmg
    dirty = true
end

-- ---- clock ----
-- Runs while actions keep arriving; after `gap` seconds of silence it freezes at the
-- last action, and the idle time is not counted.
function store.touch(now)
    if clock.active and now - clock.last <= store.gap then
        clock.last = now
        return
    end
    if clock.active then
        clock.acc = clock.acc + (clock.last - clock.seg)
    end
    clock.active = true
    clock.seg = now
    clock.last = now
    dirty = true
end

function store.running(now)
    return clock.active and now - clock.last <= store.gap
end

function store.elapsed(now)
    if not clock.active then return clock.acc end
    if now - clock.last <= store.gap then
        return clock.acc + (now - clock.seg)
    end
    return clock.acc + (clock.last - clock.seg)
end

function store.started()
    return clock.active
end

return store
