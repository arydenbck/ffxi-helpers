-- hud.lua: the single panel. Redrawn at most twice a second.

local hud = {}
local texts = require('texts')
local metrics = require('metrics')

local box
local settings
local last_draw = 0
local last_text = nil
hud.self_id = nil
hud.views = { damage = true }          -- implemented views
hud.planned = { taken = 3, healing = 3, accuracy = 2, multi = 2 }

function hud.init(s)
    settings = s
    box = texts.new('${text}', settings.hud)
    if settings.visible then box:show() else box:hide() end
end

function hud.show() settings.visible = true; if box then box:show() end end
function hud.hide() settings.visible = false; if box then box:hide() end end
function hud.destroy() if box then box:destroy(); box = nil end end

local function build(store, roster, now)
    local rows = metrics.damage_rows(store.players(), settings.merge, store.elapsed(now), roster.info)
    local lines = {}
    local state = store.running(now) and '' or (store.started() and ' (paused)' or ' (waiting)')
    lines[1] = string.format('Tally - Damage  %s%s', metrics.fmt_time(store.elapsed(now)), state)
    local shown = 0
    for i, r in ipairs(rows) do
        if i > settings.top then break end
        local name = r.name or '?'
        if #name > 12 then name = name:sub(1, 12) end
        local line = string.format('%d %-12s %10s %5.1f%% %8s/s', i, name,
            metrics.fmt_num(r.total), r.pct, metrics.fmt_num(r.dps))
        if r.key == hud.self_id then line = '\\cs(255,255,0)' .. line .. '\\cr' end
        lines[#lines + 1] = line
        shown = shown + 1
    end
    if shown == 0 then lines[2] = 'no combat recorded yet' end
    return table.concat(lines, '\n')
end

-- Called from prerender. Only redraws if something changed (or the clock is running).
function hud.update(store, roster, now)
    if not box or not settings.visible then return end
    if now - last_draw < 0.5 then return end
    if not (store.is_dirty() or store.running(now)) then return end
    last_draw = now
    store.clear_dirty()
    local text = build(store, roster, now)
    if text ~= last_text then
        last_text = text
        box:update({ text = text })
    end
end

function hud.force() last_draw = 0; last_text = nil end

return hud
