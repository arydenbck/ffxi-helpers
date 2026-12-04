_addon.name     = 'Tally'
_addon.author   = 'Aryden / Claude'
_addon.version  = '0.1.0'
_addon.commands = { 'tally' }

-- Tally: combat parser for you, party, alliance, pets and trusts.
-- Phase 1: roster cache, action classifier, running totals, Damage view,
-- damage-over-time ticks, debug log. Parsing is automatic from load.

require('luau')
config = require('config')
local roster   = require('roster')
local classify = require('classify')
local store    = require('store')
local dot      = require('dot')
local metrics  = require('metrics')
local hud      = require('hud')

local defaults = {
    visible = true,
    merge = false,        -- combine pets and trusts under their owner
    top = 8,
    gap = 5,
    debug = false,        -- new and untested: off until asked for
    hud = {
        pos = { x = 100, y = 200 },
        bg = { alpha = 180, red = 0, green = 0, blue = 0, visible = true },
        text = { font = 'Consolas', size = 10, stroke = { width = 1, alpha = 200, red = 0, green = 0, blue = 0 } },
        flags = { draggable = true },
        padding = 4,
    },
}
local settings = config.load(defaults)
store.gap = settings.gap

local paused = false
local last_tick = 0

-- ---------------- debug log ----------------
local LOG_PATH = windower.addon_path .. 'data/tally_debug.log'
local LOG_MAX = 4000
local log_lines = 0
local samples = {}

local function log(fmt, ...)
    if not settings.debug or log_lines >= LOG_MAX then return end
    local ok, line = pcall(string.format, fmt, ...)
    if not ok then line = tostring(fmt) end
    local f = io.open(LOG_PATH, 'a')
    if f then
        f:write(os.date('%H:%M:%S '), line, '\n')
        f:close()
        log_lines = log_lines + 1
    end
end

-- up to 3 samples per key, so the log stays small
local function sample(key, fmt, ...)
    local n = samples[key] or 0
    if n >= 3 then return end
    samples[key] = n + 1
    log(fmt, ...)
end

classify.on_unknown = function(cat, msg, param, text)
    sample('u' .. tostring(cat) .. ':' .. tostring(msg), 'unknown cat=%s msg=%s param=%s text=%s',
        tostring(cat), tostring(msg), tostring(param), text or '')
end
roster.on_spawn_type = function(st, name)
    log('target spawn_type=%s name=%s (first seen of this type)', tostring(st), tostring(name))
end

-- ---------------- applying events ----------------
local UNATTRIBUTED = { name = 'Unattributed DoT', kind = 'other', owner = 0 }

local function player_for(id)
    if id == 0 then return store.player(0, UNATTRIBUTED) end
    local info = roster.info(id)
    if not info then return nil end
    return store.player(id, info)
end

local function apply(events)
    for i = 1, #events do
        local e = events[i]
        local p = player_for(e.actor)
        if p then
            if e.t == 'swing' then store.swing(p, e.hand, e.result, e.dmg)
            elseif e.t == 'round' then store.round(p, e.hand, e.n)
            elseif e.t == 'ws' then store.ws(p, e.id, e.name, e.hits, e.dmg)
            elseif e.t == 'dmg' then store.other(p, e.line, e.key, e.dmg) end
        end
    end
end

-- ---------------- packet events ----------------
windower.register_event('action', function(act)
    if paused then return end
    local now = os.clock()
    roster.update(now)
    local events, engaged = classify.action(act, roster, dot, now)
    if engaged then store.touch(now) end
    if #events > 0 then apply(events) end
end)

windower.register_event('action message', function(actor_id, target_id, actor_index, target_index, message_id, p1, p2, p3)
    if paused then return end
    local now = os.clock()
    if settings.debug and roster.is_enemy(target_id, now) then
        local ok, res = pcall(require, 'resources')
        local m = ok and res.action_messages and res.action_messages[message_id]
        local text = m and m.en or ''
        if text:find('damage') then
            sample('am' .. message_id, 'action message id=%s p1=%s text=%s', tostring(message_id), tostring(p1), text)
        end
    end
    roster.update(now)
    local e = classify.tick(message_id, target_id, p1, roster, dot, now)
    if e then apply({ e }) end
end)

windower.register_event('prerender', function()
    local now = os.clock()
    if now - last_tick < 0.5 then return end
    last_tick = now
    hud.self_id = hud.self_id or (windower.ffxi.get_player() or {}).id
    hud.update(store, roster, now)
end)

local function reload_roster()
    roster.clear_enemy_cache()
    roster.refresh(os.clock())
    local p = windower.ffxi.get_player()
    hud.self_id = p and p.id or nil
end

windower.register_event('zone change', function() reload_roster(); dot.clear() end)
windower.register_event('login', reload_roster)
windower.register_event('logout', function() hud.self_id = nil end)
windower.register_event('load', function()
    reload_roster()
    log('Tally %s loaded', _addon.version)
end)
windower.register_event('unload', function()
    config.save(settings)
    hud.destroy()
end)

-- ---------------- commands ----------------
local function say(fmt, ...)
    windower.add_to_chat(207, '[Tally] ' .. string.format(fmt, ...))
end

local function onoff(arg, current)
    if arg == 'on' then return true end
    if arg == 'off' then return false end
    return not current
end

local function help()
    say('//tally view damage        (taken, healing, accuracy, multi are planned)')
    say('//tally merge pets on|off  combine pets and trusts under their owner')
    say('//tally gap <seconds>      idle time before the clock pauses (now %d)', settings.gap)
    say('//tally top <n>            rows shown (now %d)', settings.top)
    say('//tally pos <x> <y>   //tally show   //tally hide')
    say('//tally reset   //tally pause   //tally debug on|off')
end

windower.register_event('addon command', function(cmd, ...)
    local args = { ... }
    cmd = cmd and cmd:lower() or 'help'
    if cmd == 'view' then
        local v = args[1] and args[1]:lower()
        if v and hud.views[v] then say('view: %s', v)
        elseif v and hud.planned[v] then say('%s view is not built yet (phase %d)', v, hud.planned[v])
        else say('views: damage') end
    elseif cmd == 'merge' then
        local which = args[1] and args[1]:lower()
        local arg = args[2] and args[2]:lower()
        if which == 'pets' or which == 'on' or which == 'off' then
            if which == 'on' or which == 'off' then arg = which end
            settings.merge = onoff(arg, settings.merge)
            store.mark_dirty(); hud.force()
            say('pets and trusts %s', settings.merge and 'merged under their owner' or 'on their own rows')
        else say('//tally merge pets on|off') end
    elseif cmd == 'gap' then
        local n = tonumber(args[1])
        if n and n >= 1 and n <= 120 then
            settings.gap = n; store.gap = n; say('clock pauses after %d s idle', n)
        else say('gap must be 1 to 120 seconds') end
    elseif cmd == 'top' then
        local n = tonumber(args[1])
        if n and n >= 1 and n <= 24 then
            settings.top = math.floor(n); store.mark_dirty(); hud.force(); say('showing %d rows', settings.top)
        else say('top must be 1 to 24') end
    elseif cmd == 'pos' then
        local x, y = tonumber(args[1]), tonumber(args[2])
        if x and y then settings.hud.pos.x = x; settings.hud.pos.y = y; say('position saved; reload the addon to apply')
        else say('//tally pos <x> <y>') end
    elseif cmd == 'show' then hud.show(); store.mark_dirty(); hud.force()
    elseif cmd == 'hide' then hud.hide()
    elseif cmd == 'reset' then
        store.reset(); dot.clear(); hud.force(); say('cleared')
    elseif cmd == 'pause' then
        paused = not paused
        say(paused and 'paused (recording stopped)' or 'resumed')
    elseif cmd == 'debug' then
        settings.debug = onoff(args[1] and args[1]:lower(), settings.debug)
        if settings.debug then
            windower.create_dir(windower.addon_path .. 'data')
            log('--- debug on ---'); say('debug log on: addons/Tally/data/tally_debug.log')
        else say('debug log off') end
    elseif cmd == 'export' then
        say('export is not built yet (phase 4)')
    else
        help()
    end
end)
