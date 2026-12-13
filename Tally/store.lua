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
        lines = { ja = 0, spell = 0, mb = 0, sc = 0, add = 0, spike = 0, counter = 0, kick = 0 },
        ws_gap_sum = 0, ws_gap_n = 0,   -- time in melee between this player's weapon skills (see store.ws)
        maxes = {},         -- line -> biggest single hit of that line (mb, sc, ...)
        dot_apps = 0, dot_by = {},   -- DoT spells that landed (count only: the game sends no tick damage)
        other = {},         -- "line:key" -> { line, key, dmg, n }
        melee_dmg = 0, ranged_dmg = 0, ws_dmg = 0, ws_max = 0, total = 0,
        taken = 0, tk_n = 0, tk_avoid = 0, tk_max = 0,   -- damage taken from enemies
        heal = 0, heal_n = 0, heal_max = 0,              -- HP restored to allies (as reported by the game)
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

-- Round-size counts feed the multi-attack view. The latest round per enemy is remembered, because a round that
-- kills its target is cut short (the hits after the kill are never sent); store.kill() takes it back out.
function store.round(p, hand, n, target)
    local h = p[hand]
    local key = n > 4 and 4 or n
    h.rounds[key] = (h.rounds[key] or 0) + 1
    h.last_round = n
    if target then
        local lt = h.last_t
        if not lt then lt = { n = 0 }; h.last_t = lt end
        if lt[target] == nil then
            lt.n = lt.n + 1
            if lt.n > 300 then h.last_t = { n = 0 }; lt = h.last_t; lt.n = 1 end   -- bounded: dead mobs we never heard about
        end
        lt[target] = key
    end
    dirty = true
end

-- An enemy died: drop the round that finished it from every player's histogram.
function store.kill(target)
    for _, p in pairs(players) do
        for _, hand in ipairs({ 'main', 'off', 'ranged' }) do
            local h = p[hand]
            local lt = h.last_t
            local key = lt and lt[target]
            if key then
                if (h.rounds[key] or 0) > 0 then
                    h.rounds[key] = h.rounds[key] - 1
                    h.cut = (h.cut or 0) + 1
                end
                lt[target] = nil
                lt.n = lt.n - 1
                dirty = true
            end
        end
    end
end

-- Called for every offensive action by a player (swing, weapon skill, spell/JA damage). A stretch of more than
-- `gap` seconds without one is a break (waiting, running, resting) and is later taken out of the time between
-- weaponskills.
function store.act(p, now)
    if not now then return end
    if p.last_act and now - p.last_act > store.gap then p.brk = (p.brk or 0) + (now - p.last_act) end
    p.last_act = now
end

function store.ws(p, id, name, hits, dmg, now)
    if now then
        -- Time to weaponskill: seconds from this player's previous weapon skill to this one, minus any breaks
        -- (stretches longer than `gap` with no action). The first weapon skill only starts the timer. Two weapon
        -- skill events within half a second are one use hitting several targets, not a new interval.
        if p.ws_prev and now - p.ws_prev >= 0.5 then
            local net = (now - p.ws_prev) - (p.brk or 0)
            if net > 0 then p.ws_gap_sum = p.ws_gap_sum + net; p.ws_gap_n = p.ws_gap_n + 1 end
        end
        if not p.ws_prev or now - p.ws_prev >= 0.5 then p.ws_prev = now; p.brk = 0 end
    end
    local w = p.ws[id]
    if not w then
        w = { name = name, uses = 0, hits_hist = {}, dmg = 0 }
        p.ws[id] = w
    end
    w.uses = w.uses + 1
    if not w.min or dmg < w.min then w.min = dmg end
    if dmg > (w.max or 0) then w.max = dmg end
    w.hits_hist[hits] = (w.hits_hist[hits] or 0) + 1
    w.dmg = w.dmg + dmg
    p.ws_dmg = p.ws_dmg + dmg
    if dmg > p.ws_max then p.ws_max = dmg end
    p.total = p.total + dmg
    dirty = true
end

function store.taken(p, dmg)
    p.taken = p.taken + dmg
    p.tk_n = p.tk_n + 1
    if dmg > p.tk_max then p.tk_max = dmg end
    dirty = true
end

function store.avoid(p)
    p.tk_avoid = p.tk_avoid + 1
    dirty = true
end

function store.heal(p, amount)
    p.heal = p.heal + amount
    p.heal_n = p.heal_n + 1
    if amount > p.heal_max then p.heal_max = amount end
    dirty = true
end

function store.dot_app(p, key)
    p.dot_apps = p.dot_apps + 1
    p.dot_by[key] = (p.dot_by[key] or 0) + 1
    dirty = true
end

function store.other(p, line, key, dmg)
    p.lines[line] = (p.lines[line] or 0) + dmg
    if dmg > (p.maxes[line] or 0) then p.maxes[line] = dmg end
    local k = line .. ':' .. key
    local o = p.other[k]
    if not o then o = { line = line, key = key, dmg = 0, n = 0 }; p.other[k] = o end
    o.dmg = o.dmg + dmg
    o.n = o.n + 1
    if not o.min or dmg < o.min then o.min = dmg end
    if dmg > (o.max or 0) then o.max = dmg end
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

-- Freeze the clock now (zone change, //tt stop). The next action starts a new segment, so elapsed time resumes from here.
function store.stop(now)
    if clock.active then
        local to = (now - clock.last <= store.gap) and now or clock.last
        clock.acc = clock.acc + (to - clock.seg)
        clock.active = false
    end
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
    return clock.active or clock.acc > 0
end

-- Replace everything with imported data (see snapshot.lua). The clock is left paused at `elapsed`.
function store.load(new_players, elapsed)
    players = new_players
    clock = { active = false, acc = elapsed or 0, seg = 0, last = 0 }
    dirty = true
end

return store
