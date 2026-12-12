-- hitlog.lua: a raw log of every action packet (//tt hits). One line per action entry, with the game's own message ids
-- and numbers, and after each packet a line saying what Tally counted from it. Meant to be sent to the developer to
-- check what a hit really was (added effects, spikes, unknown messages).
local hitlog = {}

local function yn(b) return b and 'y' or 'n' end

-- ctx: { name = function(id), ally = function(id), text = function(msg_id) -> string or nil }
-- Returns a list of lines, or {} when no one on our side is involved.
function hitlog.lines(act, events, ctx, seq)
    local out = {}
    if not (act and act.targets) then return out end
    local actor = act.actor_id
    local involved = ctx.ally(actor)
    if not involved then
        for _, t in ipairs(act.targets) do if ctx.ally(t.id) then involved = true; break end end
    end
    if not involved then return out end
    local head = string.format('#%d cat=%s id=%s actor=%s(%s%s)', seq, tostring(act.category), tostring(act.param),
        tostring(ctx.name(actor)), tostring(actor), ctx.ally(actor) and ',ally' or '')
    out[#out + 1] = head
    for _, t in ipairs(act.targets) do
        for j, a in ipairs(t.actions or {}) do
            local s = string.format('   > %s(%s%s) a%d msg=%s p=%s anim=%s',
                tostring(ctx.name(t.id)), tostring(t.id), ctx.ally(t.id) and ',ally' or '', j,
                tostring(a.message), tostring(a.param), tostring(a.animation))
            local txt = ctx.text and ctx.text(a.message)
            if txt then s = s .. ' [' .. txt .. ']' end
            if a.has_add_effect then
                s = s .. string.format(' | ADD msg=%s p=%s', tostring(a.add_effect_message), tostring(a.add_effect_param))
                local at = ctx.text and ctx.text(a.add_effect_message)
                if at then s = s .. ' [' .. at .. ']' end
            end
            if a.has_spike_effect then
                s = s .. string.format(' | SPIKE msg=%s p=%s', tostring(a.spike_effect_message), tostring(a.spike_effect_param))
                local st = ctx.text and ctx.text(a.spike_effect_message)
                if st then s = s .. ' [' .. st .. ']' end
            end
            out[#out + 1] = s
        end
    end
    local c = {}
    for _, e in ipairs(events or {}) do
        if e.t == 'swing' then c[#c + 1] = string.format('swing:%s:%s', tostring(e.hand), tostring(e.dmg))
        elseif e.t == 'ws' then c[#c + 1] = string.format('ws:%s:%s', tostring(e.name), tostring(e.dmg))
        elseif e.t == 'dmg' then c[#c + 1] = string.format('%s:%s', tostring(e.line), tostring(e.dmg))
        elseif e.t == 'taken' then c[#c + 1] = 'taken:' .. tostring(e.dmg)
        elseif e.t == 'heal' then c[#c + 1] = 'heal:' .. tostring(e.dmg)
        elseif e.t == 'avoid' then c[#c + 1] = 'avoid'
        elseif e.t == 'round' then c[#c + 1] = 'round:' .. tostring(e.n) end
    end
    out[#out + 1] = '   => counted: ' .. (#c > 0 and table.concat(c, ' ') or 'nothing')
    return out
end

return hitlog
