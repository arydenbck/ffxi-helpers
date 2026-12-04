-- dot.lua: remembers who applied a damage-over-time spell to which enemy, so that
-- a tick (which names no attacker) can be credited. If more than one caster has a
-- live DoT on the target, or none, the tick is NOT guessed (caller uses "unattributed").

local dot = {}
local applied = {}  -- target id -> { caster id -> { t=clock, spell=name } }
local TTL = 120

function dot.applied(target, caster, spell, now)
    local t = applied[target]
    if not t then t = {}; applied[target] = t end
    t[caster] = { t = now, spell = spell }
end

-- returns caster id, spell name  |  nil
function dot.credit(target, now)
    local t = applied[target]
    if not t then return nil end
    local who, count, name = nil, 0, nil
    for caster, rec in pairs(t) do
        if now - rec.t > TTL then
            t[caster] = nil
        else
            count = count + 1
            who, name = caster, rec.spell
        end
    end
    if count == 1 then return who, name end
    return nil
end

function dot.clear()
    applied = {}
end

return dot
