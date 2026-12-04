-- classify.lua: turns one action packet (or one action message) into plain events.
-- Pure function of its inputs plus the roster/dot modules: it never touches the store.
--
-- Event shapes:
--   { t='swing', actor=id, hand='main'|'off'|'ranged', result='hit'|'crit'|'miss', dmg=n }
--   { t='round', actor=id, hand=..., n=swings }
--   { t='ws',    actor=id, id=wsid, name=s, hits=entries, dmg=n }
--   { t='dmg',   actor=id, line='ja'|'spell'|'mb'|'sc'|'add'|'spike'|'counter'|'kick'|'dot', key=s, dmg=n }
-- Unknown message ids go through classify.on_unknown(cat, msg, param, text) for the debug log.

local classify = {}

local rok, res = pcall(require, 'resources')
if not rok then res = {} end

classify.on_unknown = nil

-- ---- message id tables (to be confirmed from the debug log) ----
local MELEE_HIT  = { [1] = true }
local MELEE_CRIT = { [67] = true }
local MISS       = { [15] = true, [63] = true }
local AVOID      = { [30] = true, [31] = true, [32] = true, [70] = true } -- anticipate, shadow, dodge, parry
local COUNTER    = { [33] = true }
local R_HIT      = { [352] = true, [576] = true, [577] = true, [157] = true }
local R_CRIT     = { [353] = true }
local R_MISS     = { [354] = true, [158] = true }
local WS_DMG     = { [185] = true, [187] = true, [197] = true }
local WS_MISS    = { [188] = true, [189] = true }
local SPELL_DMG  = { [2] = true, [227] = true, [264] = true }
local MB_DMG     = { [252] = true }
local JA_DMG     = { [110] = true, [317] = true, [522] = true, [802] = true }
local RESIST     = { [75] = true, [85] = true, [283] = true, [284] = true }
local KNOWN_OTHER = { [7] = true, [263] = true }   -- heals, handled in a later phase
local SC_MSG = {}
for i = 288, 302 do SC_MSG[i] = true end
for i = 385, 387 do SC_MSG[i] = true end
for i = 767, 770 do SC_MSG[i] = true end
local ADD_DMG   = { [163] = true, [164] = true }
local SPIKE_DMG = { [44] = true, [592] = true }
classify.DOT_TICK = { [264] = true } -- 0x029 action message ids treated as DoT ticks (verify)

local ANY_ABILITY = {}
for _, t in ipairs({ JA_DMG, SPELL_DMG, WS_DMG, MB_DMG }) do
    for k in pairs(t) do ANY_ABILITY[k] = true end
end

-- ---- name helpers (nil-safe) ----
local function name_of(tbl, id)
    local t = res[tbl]
    local r = t and t[id]
    return (r and r.en) or ('#' .. tostring(id))
end

local dot_cache = {}
local function is_dot_spell(id)
    local v = dot_cache[id]
    if v ~= nil then return v end
    local n = name_of('spells', id):lower()
    v = false
    if n:find('^dia') or n:find('^bio') or n:find('^poison') then
        v = true
    elseif n == 'burn' or n == 'choke' or n == 'shock' or n == 'rasp' or n == 'drown' or n == 'frost' or n == 'kaustra' then
        v = true
    elseif n:find('helix') then
        v = true
    end
    dot_cache[id] = v
    return v
end

local function unknown(cat, a)
    if classify.on_unknown then
        local m = res.action_messages and res.action_messages[a.message]
        classify.on_unknown(cat, a.message, a.param, m and m.en or '')
    end
end

local function add(ev, e) ev[#ev + 1] = e end

-- Additional effects (skillchain / additional damage) and spikes on one action entry.
local function side_effects(ev, act, target, a, actor_ally, target_ally)
    if actor_ally and a.has_add_effect then
        local m, p = a.add_effect_message, a.add_effect_param or 0
        if SC_MSG[m] then
            add(ev, { t = 'dmg', actor = act.actor_id, line = 'sc', key = 'Skillchain', dmg = p })
        elseif ADD_DMG[m] then
            add(ev, { t = 'dmg', actor = act.actor_id, line = 'add', key = 'Additional effect', dmg = p })
        elseif m and m ~= 0 then
            unknown('add', { message = m, param = p })
        end
    end
    -- Spikes: the damage is dealt by the target (an ally) to the attacking enemy.
    if target_ally and not actor_ally and a.has_spike_effect then
        local m, p = a.spike_effect_message, a.spike_effect_param or 0
        if SPIKE_DMG[m] then
            add(ev, { t = 'dmg', actor = target.id, line = 'spike', key = 'Spikes', dmg = p })
        elseif m and m ~= 0 then
            unknown('spike', { message = m, param = p })
        end
    end
end

-- Returns events, engaged
--   engaged = our side acted against at least one enemy (starts/continues the clock)
function classify.action(act, roster, dot, now)
    local ev = {}
    local actor = act.actor_id
    local actor_ally = roster.is_ally(actor)
    local cat = act.category
    local targets = act.targets
    if not targets then return ev, false end

    if not actor_ally then
        -- Only enemy melee matters here, for spikes returning damage.
        if cat == 1 then
            for i = 1, #targets do
                local tg = targets[i]
                if roster.is_ally(tg.id) and tg.actions then
                    for j = 1, #tg.actions do
                        side_effects(ev, act, tg, tg.actions[j], false, true)
                    end
                end
            end
        end
        return ev, false
    end

    local engaged = false
    for i = 1, #targets do
        local tg = targets[i]
        local acts = tg.actions
        local enemy = roster.is_enemy(tg.id, now)
        if enemy and acts then
            engaged = true
            local tally_ok = true
            if cat == 1 then
                local n = { main = 0, off = 0 }
                for j = 1, #acts do
                    local a = acts[j]
                    local m = a.message
                    local hand = (a.animation == 1) and 'off' or ((a.animation == 0 or a.animation == nil) and 'main' or nil)
                    if COUNTER[m] then
                        add(ev, { t = 'dmg', actor = actor, line = 'counter', key = 'Counter', dmg = a.param or 0 })
                    elseif not hand then
                        if MELEE_HIT[m] or MELEE_CRIT[m] then
                            add(ev, { t = 'dmg', actor = actor, line = 'kick', key = 'Kick', dmg = a.param or 0 })
                        end
                        unknown('kick', a)
                    elseif MELEE_HIT[m] then
                        n[hand] = n[hand] + 1
                        add(ev, { t = 'swing', actor = actor, hand = hand, result = 'hit', dmg = a.param or 0 })
                    elseif MELEE_CRIT[m] then
                        n[hand] = n[hand] + 1
                        add(ev, { t = 'swing', actor = actor, hand = hand, result = 'crit', dmg = a.param or 0 })
                    elseif MISS[m] or AVOID[m] then
                        n[hand] = n[hand] + 1
                        add(ev, { t = 'swing', actor = actor, hand = hand, result = 'miss', dmg = 0 })
                    else
                        unknown(cat, a)
                    end
                    side_effects(ev, act, tg, a, true, false)
                end
                if n.main > 0 then add(ev, { t = 'round', actor = actor, hand = 'main', n = n.main }) end
                if n.off > 0 then add(ev, { t = 'round', actor = actor, hand = 'off', n = n.off }) end

            elseif cat == 2 then
                local count = 0
                for j = 1, #acts do
                    local a = acts[j]
                    local m = a.message
                    if R_HIT[m] then
                        count = count + 1
                        add(ev, { t = 'swing', actor = actor, hand = 'ranged', result = 'hit', dmg = a.param or 0 })
                    elseif R_CRIT[m] then
                        count = count + 1
                        add(ev, { t = 'swing', actor = actor, hand = 'ranged', result = 'crit', dmg = a.param or 0 })
                    elseif R_MISS[m] then
                        count = count + 1
                        add(ev, { t = 'swing', actor = actor, hand = 'ranged', result = 'miss', dmg = 0 })
                    else
                        unknown(cat, a)
                    end
                    side_effects(ev, act, tg, a, true, false)
                end
                if count > 0 then add(ev, { t = 'round', actor = actor, hand = 'ranged', n = count }) end

            elseif cat == 3 then
                local hits, dmg = 0, 0
                for j = 1, #acts do
                    local a = acts[j]
                    local m = a.message
                    if WS_DMG[m] then
                        hits = hits + 1
                        dmg = dmg + (a.param or 0)
                    elseif WS_MISS[m] then
                        hits = hits + 1
                    else
                        unknown(cat, a)
                    end
                    side_effects(ev, act, tg, a, true, false)
                end
                add(ev, { t = 'ws', actor = actor, id = act.param, name = name_of('weapon_skills', act.param), hits = hits, dmg = dmg })

            elseif cat == 4 then
                local sid = act.param
                local sname = name_of('spells', sid)
                local landed = false
                for j = 1, #acts do
                    local a = acts[j]
                    local m = a.message
                    if SPELL_DMG[m] then
                        landed = true
                        add(ev, { t = 'dmg', actor = actor, line = 'spell', key = sname, dmg = a.param or 0 })
                    elseif MB_DMG[m] then
                        landed = true
                        add(ev, { t = 'dmg', actor = actor, line = 'mb', key = sname, dmg = a.param or 0 })
                    elseif RESIST[m] then
                        -- resisted: still engages, never counts as applied
                    elseif KNOWN_OTHER[m] then
                        -- heal on an enemy (undead): ignored
                    else
                        landed = true
                        unknown(cat, a)
                    end
                    side_effects(ev, act, tg, a, true, false)
                end
                if landed and dot and is_dot_spell(sid) then
                    dot.applied(tg.id, actor, sname, now)
                end

            else
                -- job abilities and similar: 5 item, 6 JA, 11 TP move, 13 blood pact, 14 DNC, 15 RUN
                local key
                if cat == 11 then key = name_of('monster_abilities', act.param)
                elseif cat == 5 then key = name_of('items', act.param)
                else key = name_of('job_abilities', act.param) end
                for j = 1, #acts do
                    local a = acts[j]
                    local m = a.message
                    if ANY_ABILITY[m] then
                        add(ev, { t = 'dmg', actor = actor, line = 'ja', key = key, dmg = a.param or 0 })
                    elseif not RESIST[m] and not KNOWN_OTHER[m] then
                        unknown(cat, a)
                    end
                    side_effects(ev, act, tg, a, true, false)
                end
            end
        end
    end
    return ev, engaged
end

-- One 0x029 action message. Returns an event or nil.
function classify.tick(message_id, target_id, damage, roster, dot, now)
    if not classify.DOT_TICK[message_id] then return nil end
    if not damage or damage <= 0 then return nil end
    if not roster.is_enemy(target_id, now) then return nil end
    local caster, spell = dot.credit(target_id, now)
    if caster then
        return { t = 'dmg', actor = caster, line = 'dot', key = spell or 'DoT', dmg = damage }
    end
    return { t = 'dmg', actor = 0, line = 'dot', key = 'DoT', dmg = damage }
end

return classify
