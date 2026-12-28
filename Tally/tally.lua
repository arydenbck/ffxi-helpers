_addon.name     = 'Tally'
_addon.author   = 'Aryden / Claude'
_addon.version  = '0.9.6'
_addon.commands = { 'tally', 'tt' }

-- Tally: live combat parser for you, party, alliance, pets and trusts, with the "Compact" UI (bar rows, hover tooltip,
-- grouped settings, reports, rewards and abilities windows). Parsing is automatic from load.

require('luau')
config = require('config')
local roster   = require('roster')
local classify = require('classify')
local store    = require('store')
local metrics  = require('metrics')
local hud      = require('hud')
local snapshot = require('snapshot')
local ui       = require('ui')
local report   = require('report')
local rewards  = require('rewards')
local rewards_ui = require('rewards_ui')
local abilities_ui = require('abilities_ui')
local hitlog   = require('hitlog')

local defaults = {
    visible = true,
    collapsed = false,    -- panel minimized to its title bar ([-] / [+] in the header, //tt min)
    merge = false,        -- combine pets and trusts under their owner
    top = 8,
    bar_dx = 0, bar_dy = 0,   -- nudge for the row highlight rectangle (pixels), see //tt barnudge
    bar_dh = 0,               -- height change for the row highlight (pixels), see //tt barsize
    ui_x = -1, ui_y = -1,     -- settings window position; -1 = not placed yet (opens left of the panel)
    size_v3 = false,          -- false until the text size (and the <global> section of settings.xml) has been set to 12 once
    size_v2 = false,          -- false until the text size has been moved to the larger default once
    bg_v2 = false,            -- false until the background opacity has been moved to the solid default once
    bar_calibrated = false,   -- false until the nudge values have been reset once for the 0.5 panel layout
    report = { channel = 'me', top = 5, values = 'dps,pct' },   -- what the Report tab and //tt report use
    jobs = '',            -- jobs seen before, name:MAIN/SUB|... (kept so colours survive a reload)
    templates = '',       -- saved report templates (//tt report save <name>), as name:values|name:values
    group = false,        -- true: players listed under their party (Party 1, 2, 3) with party totals; false: one ranked list
    mark = 'color',       -- your own row: color (yellow name) or none
    cols = {},            -- column name -> false to hide; all columns shown by default while testing
    icon = 'image',       -- gear in the header: 'image' (icon.png) or 'text' (a * in the header; use if the image shows behind the panel)
    order = '',           -- comma-separated column keys in the order to show them (set from the settings window)
    gap = 5,
    rewards = { pins = 'xp,lp,mp,cp,jp,ep', auto = false, probe = false, onload = true, collapsed = false, x = -1, y = -1 },   -- //tt rewards: pinned list, automatic currency reads, probe log, window position
    abilities = { collapsed = false, x = -1, y = -1 },                                                                          -- //tt abilities: window position
    debug = false,        -- new and untested: off until asked for
    hud = {
        pos = { x = 100, y = 200 },
        bg = { alpha = 225, red = 0, green = 0, blue = 0, visible = true },
        text = { font = 'Consolas', size = 12, stroke = { width = 1, alpha = 200, red = 0, green = 0, blue = 0 } },
        flags = { draggable = true },
        padding = 4,
    },
}
local settings = config.load(defaults)
-- The highlight is measured from the text itself now (0.5), so nudges tuned against the older layout no longer apply.
if not settings.bar_calibrated then
    settings.bar_dx, settings.bar_dy, settings.bar_dh = 0, 0, 0
    settings.bar_calibrated = true
end
-- the first Compact-UI builds saved a see-through background (150); move those to the more solid default once
if not settings.bg_v2 then settings.hud.bg.alpha = 225; settings.bg_v2 = true end
-- text size: the first builds saved 10; move those to 12 once
if not settings.size_v2 then settings.hud.text.size = 12; settings.size_v2 = true end
-- The <global> section of settings.xml is what every character starts from, and an older install left size 10 there.
-- Rewriting it ('all') also drops per-character differences, so only do that when the file has no character sections.
if not settings.size_v3 then
    settings.hud.text.size = 12; settings.size_v3 = true
    local others = require('cfgutil').has_character_sections(windower.addon_path .. 'data/settings.xml')
    if others == false then config.save(settings, 'all')
    else
        config.save(settings)
        if others then windower.add_to_chat(207, '[Tally] text size set to 12 for this character. To make 12 the global default for every character, run //tt size 12 all') end
    end
end
-- Minimized or expanded (main panel, Rewards, Abilities) is the same on every character. Windower keeps settings per
-- character, so these three flags live in their own small file that all characters read: data/ui_state.txt.
local UI_STATE = windower.addon_path .. 'data/ui_state.txt'
local function ui_state_read()
    local f = io.open(UI_STATE, 'r')
    if not f then return false end
    local got = {}
    for line in f:lines() do local k, v = line:match('^(%a+)=(%d)'); if k then got[k] = (v == '1') end end
    f:close()
    if got.panel ~= nil then settings.collapsed = got.panel end
    if got.rewards ~= nil then settings.rewards.collapsed = got.rewards end
    if got.abilities ~= nil then settings.abilities.collapsed = got.abilities end
    return true
end
local function ui_state_write()
    windower.create_dir(windower.addon_path .. 'data')
    local f = io.open(UI_STATE, 'w')
    if not f then return end
    f:write(string.format('panel=%d\nrewards=%d\nabilities=%d\n', settings.collapsed and 1 or 0, settings.rewards.collapsed and 1 or 0, settings.abilities.collapsed and 1 or 0))
    f:close()
end
if not ui_state_read() then ui_state_write() end        -- first run with this file: start from this character's saved flags
store.gap = settings.gap
roster.load_jobs(settings.jobs)
hud.init(settings, function() end)
hud.screen_height = function() local s = windower.get_windower_settings and windower.get_windower_settings(); return s and s.ui_y_res end
-- ---- reporting: post a ranked summary to chat, or save a file ----
settings.report = settings.report or {}
settings.report.channel = report.channel(settings.report.channel) or 'me'
settings.report.top = tonumber(settings.report.top) or 5
settings.report.values = settings.report.values or 'dps,pct'

local function report_title() return 'Tally Damage ' .. metrics.fmt_time(store.elapsed(os.clock())) end
local function report_rows() return report.rows(store, roster, os.clock(), settings.merge) end
local function report_keys(str)
    local keys = report.parse_values(str or settings.report.values)
    if #keys == 0 then keys = { 'dps', 'pct' } end
    return keys
end

local report_why = function() return 'nothing has been recorded yet' end     -- replaced below, once the stopped state exists

-- Post the report. `o` overrides the saved profile: { channel =, tell =, top =, keys = }. Returns a short status.
local function hud_report_send(o)
    o = o or {}
    local ch = o.channel or settings.report.channel
    local top = o.top or settings.report.top
    local keys = o.keys or report_keys()
    local rows = report_rows()
    if #rows == 0 then
        windower.add_to_chat(207, '[Tally] nothing to report: ' .. report_why())
    end
    local lines = report.chat_lines(rows, keys, top, report_title())
    local n = report.post(ch, lines, o.tell)
    local where = o.tell and ('tell ' .. o.tell) or report.CHANNELS[ch][2]
    return string.format('%s %d line%s to %s', report.CHANNELS[ch][1] and 'queued' or 'showed', n, n == 1 and '' or 's', where)
end

local function hud_report_save(name, fmt, keys)
    local path, err = report.save(report_rows(), keys or report_keys(), report_title(), name, fmt, settings.group and roster.party_of or nil)
    if not path then return err or 'could not save' end
    local short = path:match('([^/\\]+)$') or path
    return 'saved ' .. short, path
end

local apply_probe          -- set in the rewards section below
local paused = false      -- true = stopped: nothing is recorded and both timers stand still (zone change, //tt stop)
local function reset_parse() store.reset(); hud.force(); abilities_ui.refresh() end        -- combat data only; the rewards are separate
local resume_on_combat = false     -- stopped by a zone change: the next combat starts everything again (a manual stop stays until //tt start)
local function set_stopped(flag, why, auto)
    if (flag and true or false) == paused then return end
    paused = flag and true or false
    resume_on_combat = paused and auto and true or false
    if paused then store.stop(os.clock()); rewards.stop() else rewards.start() end
    hud.set_stopped(paused); store.mark_dirty(); hud.force(); rewards_ui.refresh(); ui.refresh()
    windower.add_to_chat(207, '[Tally] ' .. (paused and ('STOPPED' .. (why and (': ' .. why) or '') .. '. Timers stand still until combat starts (or //tt start); your data is kept.')
        or ('started: recording and timers running again' .. (why and (' (' .. why .. ')') or ''))))
end
ui.init(settings, {
    template_run = function(name)
        local keys, limit = report.template_keys(settings.templates, name)
        if not keys then return 'no template ' .. tostring(name) end
        return hud_report_send({ keys = keys, top = limit })
    end,
    template_delete = function(name)
        local str, found = report.template_delete(settings.templates, name)
        if not found then return 'no template ' .. tostring(name) end
        settings.templates = str; config.save(settings)
        return 'deleted ' .. name
    end,
    report_send = function() return hud_report_send() end,
    report_save = function() return hud_report_save() end,
    panel_rect = hud.panel_rect,
    refresh = function() store.mark_dirty(); hud.force() end,
    rewards_changed = function() store.mark_dirty() end,
    rewards_probe = function() apply_probe() end,
    rewards_open = function() rewards_ui.open() end,
    abilities_open = function() abilities_ui.toggle() end,
    abilities_shown = function() return abilities_ui.is_open() end,
    run = function() set_stopped(not paused) end,
    reset_parse = function() reset_parse(); windower.add_to_chat(207, '[Tally] combat data cleared; the rewards are kept') end,
    stopped = function() return paused end,
    save = function() config.save(settings); windower.add_to_chat(207, '[Tally] settings saved') end,
    screen_height = function() local s = windower.get_windower_settings and windower.get_windower_settings(); return s and s.ui_y_res end,
    screen_width = function() local s = windower.get_windower_settings and windower.get_windower_settings(); return s and s.ui_x_res end,
})
store.mark_dirty()   -- draw the empty panel on the first frame

local last_tick = 0
local last_gil = -10
local cnt = { actions = 0, engaged = 0, dropped = 0, dlog = 0 }   -- dropped: action packets ignored while stopped
report_why = function()
    if not paused then return 'nothing has been recorded yet' end
    return 'Tally is STOPPED (' .. (resume_on_combat and 'you zoned and it has not seen combat since; //tt start begins now' or '//tt start resumes it') .. '), ' .. cnt.dropped .. ' action packets were ignored'
end
local last_beat, last_beat_sig = 0, ''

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
local hits_write
local UNATTRIBUTED = { name = 'Unattributed DoT', kind = 'other', owner = 0 }

local function player_for(id)
    if id == 0 then return store.player(0, UNATTRIBUTED) end
    local info = roster.info(id)
    if not info then return nil end
    return store.player(id, info)
end

local function apply(events, now)
    for i = 1, #events do
        local e = events[i]
        local p = player_for(e.actor)
        if p then
            if e.t == 'swing' then store.act(p, now); store.swing(p, e.hand, e.result, e.dmg)
            elseif e.t == 'round' then store.round(p, e.hand, e.n, e.target)
            elseif e.t == 'ws' then store.act(p, now); store.ws(p, e.id, e.name, e.hits, e.dmg, now)
            elseif e.t == 'dotapp' then store.dot_app(p, e.key)
            elseif e.t == 'taken' then store.taken(p, e.dmg)
            elseif e.t == 'avoid' then store.avoid(p)
            elseif e.t == 'heal' then store.heal(p, e.dmg)
            elseif e.t == 'dmg' then store.act(p, now); store.other(p, e.line, e.key, e.dmg) end
        end
    end
end

-- ---------------- raw hit log (//tt hits) ----------------
local HITS_PATH = windower.addon_path .. 'data/tally_hits.log'
local HITS_MAX = 30000
local hits_on, hits_n, hits_seq = false, 0, 0
local rok_res, res_all = pcall(require, 'resources')
local function hits_ctx()
    return {
        name = function(id)
            local i = roster.info(id)
            if i and i.name then return i.name end
            local m = windower.ffxi.get_mob_by_id and windower.ffxi.get_mob_by_id(id)
            return (m and m.name) or '?'
        end,
        ally = function(id) return roster.is_ally(id) and true or false end,
        text = function(id)
            local m = rok_res and res_all.action_messages and id and res_all.action_messages[id]
            return m and m.en or nil
        end,
    }
end
local function hits_append(lines)
    if #lines == 0 then return end
    local f = io.open(HITS_PATH, 'a')
    if not f then return end
    f:write(table.concat(lines, '\n'), '\n'); f:close()
    hits_n = hits_n + #lines
end
hits_write = function(act, events)
    if hits_n >= HITS_MAX then hits_on = false; windower.add_to_chat(207, '[Tally] hit log is full (' .. HITS_MAX .. ' lines): off. //tt hits clear to start again'); return end
    hits_seq = hits_seq + 1
    local lines = hitlog.lines(act, events, hits_ctx(), hits_seq)
    if #lines == 0 then hits_seq = hits_seq - 1; return end
    lines[1] = os.date('%H:%M:%S ', os.time()) .. lines[1]
    hits_append(lines)
end

-- ---------------- packet events ----------------
windower.register_event('action', function(act)
    if paused and not resume_on_combat then cnt.dropped = cnt.dropped + 1; return end
    local now = os.clock()
    roster.update(now)
    local events, engaged = classify.action(act, roster, now)
    if paused then
        -- stopped by a zone change: the first sign of combat (we act against an enemy, or an enemy acts on us) starts it all again
        local combat = engaged
        for i = 1, #events do if events[i].t == 'taken' or events[i].t == 'avoid' then combat = true end end
        if not combat then
            cnt.dropped = cnt.dropped + 1
            if cnt.dlog < 25 then cnt.dlog = cnt.dlog + 1; log('stopped after zoning: ignored action packet (category %s, actor %s, %d events, not combat)', tostring(act.category), tostring(act.actor_id), #events) end
            return
        end
        log('stopped after zoning: combat seen (category %s, actor %s), starting again', tostring(act.category), tostring(act.actor_id))
        set_stopped(false, 'combat started')
    end
    if hits_on then hits_write(act, events) end
    cnt.actions = cnt.actions + 1
    if engaged then cnt.engaged = cnt.engaged + 1 end
    if engaged then store.touch(now) end
    if #events > 0 then apply(events, now) end
end)

-- Enemy deaths (0x029 messages 6 "defeats" and 20 "falls to the ground"): take the round that finished the
-- target out of the multi-attack counts. Read from the raw packet because the 'action message' event does
-- not fire in this setup (see the debug logs).
local packets_ok, packets = pcall(require, 'packets')
local recent_packets = {}      -- the last party packets (0x0DD, 0x0C8), kept for //tt dump
local function remember_packet(id, fields)
    recent_packets[#recent_packets + 1] = { time = os.date('%H:%M:%S'), id = id, fields = fields }
    if #recent_packets > 40 then table.remove(recent_packets, 1) end
end
local JOB_IDS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG', 'SMN', 'BLU',
    'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' }      -- game job ids 1..22 (0 = none)
-- 0x0DD gives full names ("Warrior"); 0x0DF gives the numeric id (3 = WHM)
local function job_name(v)
    if type(v) == 'number' then return JOB_IDS[v] end
    return v
end

-- ---- rewards (//tt rewards) ----
settings.rewards = settings.rewards or {}
settings.rewards.pins = settings.rewards.pins or rewards.DEFAULT_PINS
if settings.rewards.pins == rewards.OLD_DEFAULT_PINS then settings.rewards.pins = rewards.DEFAULT_PINS end   -- 0.7.0 default gained LP
local PROBE_FILE = windower.addon_path .. 'data/tally_rewards_probe.log'
local function probe_sink(line)
    local f = io.open(PROBE_FILE, 'a')
    if f then f:write(line .. '\n'); f:close() end
end
apply_probe = function()
    if settings.rewards.probe then windower.create_dir(windower.addon_path .. 'data'); rewards.set_sink(probe_sink) else rewards.set_sink(nil) end
end
apply_probe()
-- Ask the game for the two currency lists (what the Currencies and Currencies 2 menus send); the answers arrive as 0x113 and 0x118.
local function rewards_request()
    if not packets_ok then return false end
    local ok = pcall(function()
        packets.inject(packets.new('outgoing', 0x10F))
        packets.inject(packets.new('outgoing', 0x115))
    end)
    rewards.note('request', ok and 'asked the game for the currency lists (0x10F, 0x115)' or 'could not send the request')
    return ok
end
local function rewards_title() return 'Tally Rewards ' .. metrics.fmt_time(rewards.elapsed()) end
local function rewards_report(o)
    o = o or {}
    local ch = o.channel or settings.report.channel
    if not report.CHANNELS[ch] then ch = 'me' end
    local lines = rewards.chat_lines(settings.rewards.pins, rewards_title(), report.MAX_LINE)
    local n = report.post(ch, lines, o.tell)
    return string.format('%s %d line%s to %s', report.CHANNELS[ch][1] and 'queued' or 'showed', n, n == 1 and '' or 's', o.tell and ('tell ' .. o.tell) or report.CHANNELS[ch][2])
end
local function rewards_save(name)
    windower.create_dir(windower.addon_path .. 'data'); windower.create_dir(windower.addon_path .. 'data/export')
    name = (name and name:match('^[%w_%-]+$')) and name or os.date('%Y%m%d_%H%M%S')
    local n, err = rewards.csv(windower.addon_path .. 'data/export/rewards_' .. name .. '.csv', _addon.version)
    if not n then return 'save failed: ' .. tostring(err) end
    return 'saved rewards_' .. name .. '.csv (' .. n .. ' items)'
end
local function rewards_refresh()
    if rewards.manual_due(os.clock()) then return rewards_request() and 'asked the game for the currency lists' or 'could not ask the game' end
    return 'wait a second, then try again'
end
abilities_ui.init(settings, {
    persist = function() config.save(settings); ui_state_write() end,
    settings = function() ui.show_tab('cols') end,
    panel_rect = hud.panel_rect,
    screen_height = function() local s = windower.get_windower_settings and windower.get_windower_settings(); return s and s.ui_y_res end,
    screen_width = function() local s = windower.get_windower_settings and windower.get_windower_settings(); return s and s.ui_x_res end,
})
rewards_ui.init(settings, {
    persist = function() config.save(settings); ui_state_write() end,
    run = function() set_stopped(not paused); return paused and 'stopped' or 'started' end,
    settings = function() ui.show_tab('rewards') end,
    panel_rect = hud.panel_rect,
    screen_height = function() local s = windower.get_windower_settings and windower.get_windower_settings(); return s and s.ui_y_res end,
    screen_width = function() local s = windower.get_windower_settings and windower.get_windower_settings(); return s and s.ui_x_res end,
    refresh = rewards_refresh,
    reset = function() rewards.reset(); return 'rewards cleared' end,
    report = function() return rewards_report() end,
    save = function() return rewards_save() end,
    opened = function() if settings.rewards.auto then rewards.trigger(os.clock(), 'window opened') end end,
})

windower.register_event('incoming text', function(original)
    if rewards.chat(original) then rewards_ui.refresh() end
    if settings.rewards.auto and rewards.looks_like_reward(original) then rewards.trigger(os.clock(), 'chat line') end
end)

windower.register_event('incoming chunk', function(id, data)
    if id == 0x0DD and packets_ok then           -- party member update: carries main and sub job
        local ok, p = pcall(packets.parse, 'incoming', data)
        if ok and p then remember_packet(0x0DD, p) end
        if ok and p and roster.set_job(p['ID'], job_name(p['Main job']), job_name(p['Sub job'])) then
            store.mark_dirty()
            if roster.jobs_dirty then roster.jobs_dirty = false; settings.jobs = roster.jobs_string(); config.save(settings) end
        end
        return
    end
    if id == 0x0DF and packets_ok then            -- char update: carries jobs too, and comes more often than 0x0DD
        local pid
        if type(data) == 'string' then local ok, v = pcall(function() return data:unpack('I', 5) end); pid = ok and v or nil
        elseif type(data) == 'table' then pid = data.ID end
        -- only for allies whose job we do not know yet (0x0DD covers job changes), so the busy packet stays cheap
        if pid and roster.is_ally(pid) and not roster.job_of(pid) then
            local ok, p = pcall(packets.parse, 'incoming', data)
            if ok and p then
                remember_packet(0x0DF, p)
                if roster.set_job(p['ID'], job_name(p['Main job']), job_name(p['Sub job'])) then
                    store.mark_dirty()
                    if roster.jobs_dirty then roster.jobs_dirty = false; settings.jobs = roster.jobs_string(); config.save(settings) end
                end
            end
        end
        return
    end
    if (id == 0x113 or id == 0x118) and packets_ok then   -- the currency lists (Currencies, Currencies 2)
        local ok, p = pcall(packets.parse, 'incoming', data)
        if ok and p then
            rewards.snapshot(p, id)
            rewards_ui.refresh()
        end
        return
    end
    if id == 0x0C8 and packets_ok then            -- alliance update: kept for //tt dump
        local ok, p = pcall(packets.parse, 'incoming', data)
        if ok and p then remember_packet(0x0C8, p) end
        return
    end
    if id == 0x02D and packets_ok then            -- kill messages: experience, limit, capacity and exemplar points (as PointWatch reads them)
        local ok, p = pcall(packets.parse, 'incoming', data)
        if ok and p and rewards.exp_msg(p['Param 1'], p['Message'], '0x02D', p['Param 2']) then rewards_ui.refresh() end
        return
    end
    if id == 0x061 and packets_ok then            -- character stats: Unity points, current exemplar points
        local ok, p = pcall(packets.parse, 'incoming', data)
        if ok and p then rewards.stats_packet(p) end
        return
    end
    if id == 0x063 and packets_ok then            -- merit points, limit points, job and capacity points
        local ok, p = pcall(packets.parse, 'incoming', data)
        if ok and p then rewards.points_packet(p) end
        return
    end
    if id == 0x110 and packets_ok then            -- sparks of eminence
        local ok, p = pcall(packets.parse, 'incoming', data)
        if ok and p then rewards.sparks_packet(p) end
        return
    end
    if id ~= 0x029 or not packets_ok then return end
    local ok, p = pcall(packets.parse, 'incoming', data)
    if not ok or not p then return end
    local m = p['Message']
    if rewards.MESSAGES[m] then rewards.exp_msg(p['Param 1'], m, '0x029', p['Param 2']) end
    if paused then return end
    if m == 6 or m == 20 then
        local target = p['Target']
        if target and target ~= 0 then store.kill(target) end
    end
end)

windower.register_event('prerender', function()
    hud.frame_tick(); ui.tick(); rewards_ui.tick(); abilities_ui.tick()
    local now = os.clock()
    report.pump(now)
    if settings.rewards.auto and rewards.due(now) then rewards_request() end
    if now - last_tick < 0.5 then return end
    last_tick = now
    local me = windower.ffxi.get_player() or {}
    hud.self_id = hud.self_id or me.id
    rewards.set_self(me.name, me.id, me.main_job_full, me.nation)
    if now - last_gil >= 2 then                        -- gil: read from the inventory every couple of seconds
        last_gil = now
        local ok, items = pcall(windower.ffxi.get_items)
        if ok and type(items) == 'table' and type(items.gil) == 'number' then rewards.gil(items.gil) end
    end
    rewards_ui.refresh()
    if store.is_dirty() then abilities_ui.refresh() end
    if me.id and roster.set_job(me.id, me.main_job, me.sub_job) then
        store.mark_dirty()
        if roster.jobs_dirty then roster.jobs_dirty = false; settings.jobs = roster.jobs_string(); config.save(settings) end
    end
    hud.update(store, roster, now)
    hud.track()
    -- Debug heartbeat: proves the log is alive and shows packet counts, every 30 s when something changed.
    if settings.debug and now - last_beat >= 30 then
        last_beat = now
        local sig = string.format('%d/%d', cnt.actions, cnt.engaged)
        if sig ~= last_beat_sig then
            last_beat_sig = sig
            log('heartbeat v%s action packets=%d (against enemies=%d)', _addon.version, cnt.actions, cnt.engaged)
        end
    end
end)

local function reload_roster()
    roster.clear_enemy_cache()
    roster.refresh(os.clock())
    local p = windower.ffxi.get_player()
    hud.self_id = p and p.id or nil
end

windower.register_event('zone change', function()
    cnt.dlog = 0
    log('zone change: stopped, waiting for combat (ignored so far: %d)', cnt.dropped)
    set_stopped(true, 'you changed zone', true)
    reload_roster()
    if settings.rewards.auto then rewards.trigger(os.clock(), 'zone change') end
end)
-- Another character logged in: take the shared minimized/expanded flags back (Windower swaps in that character's own
-- settings, so apply once now and once more after it has finished).
local function apply_ui_state()
    ui_state_read()
    hud.set_collapsed(settings.collapsed and true or false); store.mark_dirty()
    rewards_ui.set_collapsed(settings.rewards.collapsed and true or false)
    abilities_ui.set_collapsed(settings.abilities.collapsed and true or false)
end
windower.register_event('login', function()
    reload_roster()
    apply_ui_state()
    if coroutine.schedule then coroutine.schedule(apply_ui_state, 3) end
end)
windower.register_event('logout', function() hud.self_id = nil end)
windower.register_event('load', function()
    reload_roster()
    if settings.rewards.onload ~= false then rewards_ui.open() end      -- the Rewards window shows whenever Tally is loaded or reloaded
    log('Tally %s loaded', _addon.version)
end)
-- Mouse: the gear, the settings window, and dragging the panel. The panel is dragged here (not by the texts
-- library) so that the background, the highlight, the gear and the settings window all move in the same event,
-- the way GearInfo does it. Nothing waits for a timer, so nothing lags behind.
local drag
local swallow = {}       -- buttons whose press we used: their release is swallowed too, so the game never sees half a click
windower.register_event('mouse', function(mtype, x, y, delta, blocked)
    if mtype == 0 then                                      -- moved
        if drag then hud.move(x - drag.dx, y - drag.dy); return true end
        if ui.drag(x, y) then return true end
        if rewards_ui.drag(x, y) then return true end
        if abilities_ui.drag(x, y) then return true end
        hud.hover(x, y)
        ui.hover(x, y)
        return
    end
    local over = (settings.visible and (hud.contains(x, y) or ui.contains(x, y))) or rewards_ui.contains(x, y) or abilities_ui.contains(x, y)
    if mtype == 1 then                                      -- left button pressed
        if blocked then return end
        if hud.icon_hit(x, y) then ui.toggle(); swallow[1] = true; return true end
        if hud.min_hit(x, y) then hud.set_collapsed(); store.mark_dirty(); config.save(settings); ui_state_write(); swallow[1] = true; return true end
        if hud.close_hit(x, y) then hud.hide(); windower.add_to_chat(207, '[Tally] panel hidden (//tt show or the Panel block in the settings window brings it back)'); swallow[1] = true; return true end
        if ui.is_open() and ui.click(x, y) then swallow[1] = true; return true end
        if rewards_ui.is_open() and rewards_ui.click(x, y) then swallow[1] = true; return true end
        if abilities_ui.is_open() and abilities_ui.click(x, y) then swallow[1] = true; return true end
        if settings.visible and hud.contains(x, y) then
            local px, py = hud.panel_rect()
            drag = { dx = x - px, dy = y - py }
            swallow[1] = true
            return true
        end
    elseif mtype == 2 then                                  -- left button released
        if drag then drag = nil; config.save(settings) end
        if ui.release() then config.save(settings); swallow[1] = nil; return true end
        if rewards_ui.release() then config.save(settings); swallow[1] = nil; return true end
        if abilities_ui.release() then config.save(settings); swallow[1] = nil; return true end
        if swallow[1] then swallow[1] = nil; return true end
    elseif mtype == 3 or mtype == 5 then                    -- right / middle pressed over the panel or window: not for the game
        if over and not blocked then swallow[mtype] = true; return true end
    elseif mtype == 4 or mtype == 6 then                    -- ... and their releases
        local d = mtype - 1
        if swallow[d] then swallow[d] = nil; return true end
    elseif mtype == 7 then                                  -- wheel over the panel or window must not zoom the camera
        if over and not blocked then return true end
    end
end)

windower.register_event('unload', function()
    config.save(settings)
    ui.destroy()
    rewards_ui.destroy()
    abilities_ui.destroy()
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

-- file names for export/import: letters, numbers, _ and - only; a default name is a timestamp
local function export_name(name, required)
    if not name then
        if required then return nil end
        return os.date('%Y%m%d_%H%M%S')
    end
    if name:match('^[%w_%-]+$') then return name end
    return nil
end

local function help()
    say('//tt accuracy [on|off]   //tt multi [on|off]   add those columns to the Damage view')
    say('//tt taken [on|off]   //tt healing [on|off]   damage taken and HP healed columns')
    say('//tt mbsc [on|off]   max and average magic burst / skillchain   //tt share [on|off]   %% of own damage by source')
    say('//tt icon image|text   gear picture or a * in the header')
    say('//tt config   open the settings window (also the gear icon in the panel header)')
    say('//tt ttws [on|off]   average seconds in melee between your weapon skills')
    say('//tt merge pets on|off  combine pets and trusts under their owner')
    say('//tt gap <seconds>      idle time before the clock pauses (now %d)', settings.gap)
    say('//tt top <n>            rows shown (now %d)', settings.top)
    say('//tt mark color|none   your own name in yellow (now %s)', settings.mark)
    say('//tt barnudge <dx> <dy>   move the bar highlight (pixels)   //tt barsize <dh>   make it taller or shorter')
    say('//tt report [channel] [n] [values]   post a ranked report to chat;  //tt report save <name> / <name> <where>: templates;  //tt report help')
    say('//tt group [on|off]        list players under their party, with party totals (now %s)', settings.group and 'on' or 'off')
    say('//tt dump   write everything known about the party/alliance to data/tally_party_dump.log (for testing)')
    say('//tt job <name> <MAIN>[/<SUB>]|clear|list   set a player\'s job by hand (kept between sessions)')
    say('//tt size <6-32> [all]     text size (now %d); all = also the global default for every character', settings.hud.text.size or 12)
    say('//tt alpha <0-255>         background opacity (now %d)', settings.hud.bg.alpha or 225)
    say('//tt cols on|off <names>   //tt pos <x> <y>   //tt show   //tt hide')
    say('//tt export [name] csv   //tt import <name>   (full-precision test data)')
    say('//tt rewards   gains this session (XP, CP, JP, MP, EP and currencies): //tt rewards help')
    say('//tt abilities [open|close|min|max]   low / high / average damage per weapon skill and spell, by player')
    say('//tt hits on|off|mark <note>|clear   raw action log for checking added effects and other hits')
    say('//tt stop / //tt start   stop or start both timers and all counting (data kept); a zone change stops them until combat starts')
    say('//tt reset [parse|rewards|all]   clear the combat data, the rewards, or both (default)   //tt pause (toggles stop/start)   //tt debug on|off')
end

windower.register_event('addon command', function(cmd, ...)
    local args = { ... }
    cmd = cmd and cmd:lower() or 'help'
    if cmd == 'view' then
        local v = args[1] and args[1]:lower()
        if v == 'accuracy' or v == 'multi' or v == 'taken' or v == 'healing' or v == 'mbsc' or v == 'share' or v == 'ttws' then
            say('%s is now a set of columns in the Damage view: //tt %s on|off', v, v)
        else say('one Damage view; add columns with //tt accuracy, multi, taken, healing, mbsc, share, ttws, or //tt cols') end
    elseif cmd == 'merge' then
        local which = args[1] and args[1]:lower()
        local arg = args[2] and args[2]:lower()
        if which == 'pets' or which == 'on' or which == 'off' then
            if which == 'on' or which == 'off' then arg = which end
            settings.merge = onoff(arg, settings.merge)
            store.mark_dirty(); hud.force()
            say('pets and trusts %s', settings.merge and 'merged under their owner' or 'on their own rows')
        else say('//tt merge pets on|off') end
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
        if x and y then hud.move(x, y); say('moved to %d %d', x, y)
        else say('//tt pos <x> <y>') end
    elseif cmd == 'job' or cmd == 'jobs' then
        local name, spec = args[1], args[2]
        if not name or name:lower() == 'list' then
            local n = 0
            for k, j in pairs(roster.cached_jobs()) do say('%s  %s/%s', k, j.main, j.sub or '-'); n = n + 1 end
            if n == 0 then say('no jobs known yet. //tt job <name> <MAIN>[/<SUB>] sets one by hand, e.g. //tt job Bolvanger WHM/SCH') end
        elseif not spec then say('//tt job <name> <MAIN>[/<SUB>]   or   //tt job <name> clear   or   //tt job list')
        elseif spec:lower() == 'clear' then
            roster.set_job_by_name(name, nil); settings.jobs = roster.jobs_string(); config.save(settings); store.mark_dirty(); say('%s: job forgotten', name)
        else
            local main, sub = spec:upper():match('^(%u%u%u)/?(%u?%u?%u?)$')
            if not main or not roster.is_job(main) or (sub ~= '' and not roster.is_job(sub)) then say('use three-letter jobs, e.g. WHM/SCH')
            else
                roster.set_job_by_name(name, main, sub ~= '' and sub or nil)
                settings.jobs = roster.jobs_string(); config.save(settings); store.mark_dirty(); say('%s is %s/%s', name, main, sub ~= '' and sub or '-')
            end
        end
    elseif cmd == 'dump' or cmd == 'partydump' then
        windower.create_dir(windower.addon_path .. 'data')
        local path = windower.addon_path .. 'data/tally_party_dump.log'
        local n, err = require('dump').write(path, { version = _addon.version, roster = roster, store = store, hud = hud, recent = recent_packets })
        if n then say('wrote %d lines to addons/Tally/data/tally_party_dump.log', n) else say('could not write the dump: %s', tostring(err)) end
    elseif cmd == 'colors' or cmd == 'colours' then
        local rows = hud.color_report(roster.job_of, roster.party_of)
        windower.create_dir(windower.addon_path .. 'data')
        local f = io.open(windower.addon_path .. 'data/tally_colors.log', 'w')
        if f then f:write('Tally ' .. _addon.version .. ' bar colours ' .. os.date('%Y-%m-%d %H:%M:%S') .. '\n') end
        say('bar colours (%d rows):', #rows)
        for _, l in ipairs(rows) do say('%s', l); if f then f:write(l .. '\n') end end
        if f then f:close(); say('also written to addons/Tally/data/tally_colors.log') end
    elseif cmd == 'mark' then
        local m = args[1] and args[1]:lower()
        if m == 'color' or m == 'none' then
            settings.mark = m; store.mark_dirty(); hud.force()
            say('your row is marked with: %s', m)
        else say('//tt mark color|none   (now %s)', settings.mark) end
    elseif cmd == 'barnudge' then
        local dx, dy = tonumber(args[1]), tonumber(args[2])
        if dx and dy then
            settings.bar_dx, settings.bar_dy = dx, dy; hud.force(); hud.update_bar()
            say('row highlight nudged to dx=%d dy=%d', dx, dy)
        else say('//tt barnudge <dx> <dy>   pixels, negative moves left/up (now %d %d)', settings.bar_dx, settings.bar_dy) end
    elseif cmd == 'config' or cmd == 'settings' then
        ui.toggle()
    elseif cmd == 'report' then
        local sub = args[1] and args[1]:lower()
        local function note(msg) windower.add_to_chat(207, '[Tally] ' .. msg) end
        if sub == 'file' then
            local fmt = (args[3] and args[3]:lower() == 'csv' or (args[2] and args[2]:lower() == 'csv')) and 'csv' or 'txt'
            local name = (args[2] and args[2]:lower() ~= 'csv') and args[2] or nil
            local msg, full = hud_report_save(name, fmt)
            note(full and ('saved ' .. full) or msg)
        elseif sub == 'save' then
            -- save what the panel shows now (DPS, %, and every column switched on, in panel order) as a template
            local name = report.valid_name(args[2])
            local limit, badlimit = report.parse_limit(args[3])
            if badlimit then
                note('limit must be a whole number from 1 to 18 (default 6): //tt report save <name> [limit]')
            elseif not name then
                note('//tt report save <name> [limit]   name: letters, numbers and _, starting with a letter, up to 16, not a channel or command word')
            else
                local keys = { 'dps', 'pct' }
                for _, c in ipairs(metrics.ordered(settings.order)) do
                    if metrics.col_on(settings.cols, c) then keys[#keys + 1] = c[1] end
                end
                local str, replaced = report.template_set(settings.templates, name, keys, limit)
                settings.templates = str; config.save(settings)
                local labels = {}
                for _, k in ipairs(keys) do labels[#labels + 1] = report.label(k) end
                note(string.format('%s template "%s": top %d by %s   (run it: //tt report %s [party|ls|ls2|say|alliance|me|file|csv] [n])', replaced and 'updated' or 'saved', name, limit, table.concat(labels, ', '), name))
            end
        elseif sub == 'templates' or sub == 'list' then
            local list = report.templates(settings.templates)
            if #list == 0 then note('no templates yet: set up the panel columns you want, then //tt report save <name>') end
            for _, tpl in ipairs(list) do
                local labels = {}
                for _, k in ipairs(report.parse_values(tpl.values)) do labels[#labels + 1] = report.label(k) end
                note(string.format('%s: top %d by %s', tpl.name, tpl.limit, table.concat(labels, ', ')))
            end
        elseif sub == 'delete' then
            local str, found = report.template_delete(settings.templates, (args[2] or ''):lower())
            if found then settings.templates = str; config.save(settings); note('deleted template ' .. args[2]:lower()) else note('no template named ' .. tostring(args[2])) end
        elseif sub == 'set' then
            local what, val = args[2] and args[2]:lower(), args[3]
            if what == 'channel' and report.channel(val) then settings.report.channel = report.channel(val); note('reports go to: ' .. report.CHANNELS[settings.report.channel][2])
            elseif what == 'top' and tonumber(val) and tonumber(val) >= 1 and tonumber(val) <= 24 then settings.report.top = math.floor(tonumber(val)); note('reports list the top ' .. settings.report.top)
            elseif what == 'values' and val then
                local keys, bad = report.parse_values(table.concat(args, ' ', 3))
                if #keys == 0 then note('no known value names there (//tt report values lists them)')
                else settings.report.values = report.values_string(keys); note('reports show: ' .. settings.report.values .. ' (ranked by the first)') end
                if #bad > 0 then note('not a value: ' .. table.concat(bad, ' ')) end
            else note('//tt report set channel <party|ls|ls2|say|alliance|me>  |  top <1-24>  |  values <names>') end
            ui.refresh()
        elseif sub == 'values' then
            local names = { 'total', 'dps', '%' }
            for _, c in ipairs(metrics.columns) do names[#names + 1] = c[2] end
            note('values: ' .. table.concat(names, ' '))
            note('now: ' .. settings.report.values .. '   channel: ' .. settings.report.channel .. '   top: ' .. settings.report.top)
        elseif sub == 'cancel' then
            note('dropped ' .. report.cancel() .. ' queued lines')
        elseif sub == 'help' then
            note('//tt report [channel|tell <name>] [n] [values...]   post a ranked report (default: your saved settings, "me" = your own chat only)')
            note('//tt report save <name> [limit 1-18, default 6]   keep the panel columns and a row limit as a template   |  //tt report <name> [where] [n]   run it   |  templates  |  delete <name>')
            note('//tt report file [name] [csv]   everyone, to data/reports/   |  set ...  |  values  |  cancel')
        elseif report.template_keys(settings.templates, args[1]) then
            -- //tt report <template> [where] [n]: where = party|ls|ls2|say|alliance|me|tell <name>|file|csv
            local keys, tlimit = report.template_keys(settings.templates, args[1])
            local o, to_file, i = { keys = keys, top = tlimit }, nil, 2
            while i <= #args do
                local a, al = args[i], args[i]:lower()
                if al == 'file' or al == 'csv' then to_file = al
                elseif (al == 'tell' or al == 't') and args[i + 1] then o.tell = args[i + 1]; i = i + 1
                elseif report.channel(al) then o.channel = report.channel(al)
                elseif tonumber(a) then o.top = math.max(1, math.min(24, math.floor(tonumber(a))))
                else note('not a destination: ' .. a .. '  (party ls ls2 say alliance me tell <name> file csv)'); return end
                i = i + 1
            end
            if to_file then
                local msg, full = hud_report_save(args[1]:lower() .. os.date('_%Y%m%d_%H%M%S'), to_file == 'csv' and 'csv' or 'txt', keys)
                note(full and ('saved ' .. full) or msg)
            else
                note(hud_report_send(o))
            end
        else
            local o, vals, i = {}, {}, 1
            while i <= #args do
                local a = args[i]
                local ch = report.channel(a)
                if (a:lower() == 'tell' or a:lower() == 't') and args[i + 1] then o.tell = args[i + 1]; i = i + 1
                elseif ch and not o.channel and #vals == 0 then o.channel = ch
                elseif tonumber(a) then o.top = math.max(1, math.min(24, math.floor(tonumber(a))))
                else vals[#vals + 1] = a end
                i = i + 1
            end
            if #vals > 0 then
                local keys, bad = report.parse_values(table.concat(vals, ' '))
                if #bad > 0 then note('not a value: ' .. table.concat(bad, ' ') .. '  (//tt report values lists them)') end
                if #keys > 0 then o.keys = keys end
            end
            note(hud_report_send(o))
        end
    elseif cmd == 'group' or cmd == 'parties' then
        settings.group = onoff(args[1] and args[1]:lower(), not settings.group)
        store.mark_dirty(); hud.force(); hud.hide_tip(); ui.refresh()
        say('grouped by party: %s', settings.group and 'on' or 'off')
    elseif cmd == 'size' or cmd == 'textsize' then
        local n = tonumber(args[1])
        if n and n >= 6 and n <= 32 then
            n = math.floor(n); settings.hud.text.size = n; hud.set_size(n); ui.set_size(n); rewards_ui.set_size(n); abilities_ui.set_size(n)
            if (args[2] or ''):lower() == 'all' then config.save(settings, 'all'); say('text size %d (global default; per-character differences cleared)', n)
            else config.save(settings); say('text size %d', n) end
        else say('//tt size <6-32>   text size (now %d)', settings.hud.text.size or 12) end
    elseif cmd == 'alpha' or cmd == 'opacity' then
        local n = tonumber(args[1])
        if n and n >= 0 and n <= 255 then
            n = math.floor(n); settings.hud.bg.alpha = n; hud.set_alpha(n); ui.set_alpha(n); rewards_ui.set_alpha(n); abilities_ui.set_alpha(n); config.save(settings)
            say('background opacity %d (0 clear, 255 solid)', n)
        else say('//tt alpha <0-255>   background opacity (now %d)', settings.hud.bg.alpha or 225) end
    elseif cmd == 'icon' then
        local m = args[1] and args[1]:lower()
        if m == 'image' or m == 'text' then
            settings.icon = m; store.mark_dirty(); hud.force(); hud.update_icon(); ui.refresh(); rewards_ui.set_icon(); abilities_ui.set_icon()
            say('settings icon: %s', m)
        else say('//tt icon image|text   (now %s)', settings.icon or 'image') end
    elseif cmd == 'barsize' then
        local dh = tonumber(args[1])
        if dh and dh >= -20 and dh <= 20 then
            settings.bar_dh = dh; hud.force(); hud.update_bar()
            say('row highlight height changed by %d pixels', dh)
        else say('//tt barsize <pixels>   negative makes the highlight shorter (now %d)', settings.bar_dh or 0) end
    elseif cmd == 'accuracy' or cmd == 'multi' or cmd == 'taken' or cmd == 'healing' or cmd == 'mbsc' or cmd == 'share' or cmd == 'ttws' then
        local keys = metrics.groups[cmd]
        local arg = args[1] and args[1]:lower()
        local all_on = true
        for _, c in ipairs(metrics.columns) do
            for _, k in ipairs(keys) do
                if c[1] == k and not metrics.col_on(settings.cols, c) then all_on = false end
            end
        end
        local turn_on
        if arg == 'on' then turn_on = true elseif arg == 'off' then turn_on = false else turn_on = not all_on end
        for _, k in ipairs(keys) do settings.cols[k] = turn_on end
        store.mark_dirty(); hud.force()
        say('%s columns %s', cmd, turn_on and 'on' or 'off')
    elseif cmd == 'cols' then
        local mode = args[1] and args[1]:lower()
        local names = {}
        for _, c in ipairs(metrics.columns) do
            local h = c[2]:lower():gsub('[%s%%#/]', '')
            names[#names + 1] = (h == c[1]) and c[1] or (c[1] .. '(' .. c[2] .. ')')
        end
        if mode == 'on' or mode == 'off' then
            -- A name matches a column's key or its header as shown on the panel, ignoring case, spaces, % and #
            -- (so Spikes, spike, WS#, wsn, hit% and hit all work).
            local function norm(x) return (tostring(x):lower():gsub('[%s%%#/]', '')) end
            local want, unknown = {}, {}
            for i = 2, #args do
                local a = norm(args[i])
                if a == 'all' then want.all = true
                elseif metrics.groups[a] then
                    for _, k in ipairs(metrics.groups[a]) do want[k] = true end
                else
                    local hit = false
                    local exact = tostring(args[i]):lower()       -- an exact key or header wins ("ae" is AE, "ae%" is AE%)
                    for _, c in ipairs(metrics.columns) do
                        if c[1] == exact or c[2]:lower() == exact then want[c[1]] = true; hit = true end
                    end
                    if not hit then
                        for _, c in ipairs(metrics.columns) do
                            if norm(c[1]) == a or norm(c[2]) == a then want[c[1]] = true; hit = true end
                        end
                    end
                    if not hit then unknown[#unknown + 1] = args[i] end
                end
            end
            for _, c in ipairs(metrics.columns) do
                if want.all or want[c[1]] then settings.cols[c[1]] = (mode == 'on') end
            end
            if #unknown > 0 then say('not a column or group: %s (//tt cols lists them)', table.concat(unknown, ' ')) end
            store.mark_dirty(); hud.force()
        elseif mode == 'default' then
            settings.cols = {}; store.mark_dirty(); hud.force()
        end
        local shown = {}
        for _, c in ipairs(metrics.columns) do
            if metrics.col_on(settings.cols, c) then shown[#shown + 1] = c[1] end
        end
        say('columns on: %s', table.concat(shown, ' '))
        say('all columns: %s', table.concat(names, ' '))
        say('groups: sources accuracy multi taken healing mbsc share ttws rewards')
        say('//tt cols on|off <names or groups or all>   //tt cols default')
    elseif cmd == 'rewards' or cmd == 'reward' then
        local sub = args[1] and args[1]:lower()
        if not sub or sub == 'open' or sub == 'toggle' or sub == 'show' then
            if sub == 'open' or sub == 'show' then rewards_ui.open() else rewards_ui.toggle() end
        elseif sub == 'close' or sub == 'hide' then rewards_ui.close()
        elseif sub == 'min' or sub == 'minimize' or sub == 'max' or sub == 'maximize' then rewards_ui.set_collapsed(sub == 'min' or sub == 'minimize'); say('Rewards window %s', rewards_ui.collapsed() and 'minimized' or 'expanded')
        elseif sub == 'reset' then rewards.reset(); rewards_ui.refresh(); say('rewards cleared (combat data kept; //tt reset clears both)')
        elseif sub == 'refresh' then say('%s', rewards_refresh())
        elseif sub == 'report' then
            local ch = args[2] and report.channel(args[2]:lower())
            if args[2] and not ch then say('report to: %s', table.concat(report.CHANNEL_ORDER, ' ')) else say('%s', rewards_report({ channel = ch })) end
        elseif sub == 'labels' then
            local lines = rewards.labels_report()
            if #lines == 0 then say('%s', rewards_refresh()); say('no currency list read yet: run //tt rewards labels again in a second')
            else
                windower.create_dir(windower.addon_path .. 'data')
                local f = io.open(windower.addon_path .. 'data/tally_currencies.log', 'w')
                if f then
                    f:write('Tally ' .. _addon.version .. ' currency labels, ' .. os.date('%Y-%m-%d %H:%M:%S') .. '\n')
                    for _, l in ipairs(lines) do f:write(l .. '\n') end
                    f:close(); say('wrote %d lines to addons/Tally/data/tally_currencies.log', #lines)
                else say('could not write the file') end
            end
        elseif sub == 'save' or sub == 'export' then say('%s', rewards_save(args[2]))
        elseif sub == 'auto' then
            settings.rewards.auto = onoff(args[2] and args[2]:lower(), settings.rewards.auto); config.save(settings)
            say('automatic currency reads %s (asks the game for the currency lists after reward lines and zoning, at most every 10 s)', settings.rewards.auto and 'on' or 'off')
        elseif sub == 'probe' then
            settings.rewards.probe = onoff(args[2] and args[2]:lower(), settings.rewards.probe); config.save(settings); apply_probe()
            if settings.rewards.probe then
                for _, l in ipairs(rewards.summary()) do rewards.note('state', l) end
                say('probe log on: addons/Tally/data/tally_rewards_probe.log (chat lines that look like rewards, currency packets, requests)')
            else say('probe log off') end
        elseif sub == 'pin' or sub == 'unpin' then
            local key = args[2] and args[2]:lower()
            if not (key and rewards.def(key)) then
                local ks = {}; for _, d in ipairs(rewards.all()) do ks[#ks + 1] = d[1] end
                say('//tt rewards pin <item>: %s', table.concat(ks, ' '))
            else
                local on = rewards.is_pinned(settings.rewards.pins, key)
                if (sub == 'pin') == on then say('%s is already %s', key, on and 'pinned' or 'not pinned')
                else settings.rewards.pins = rewards.toggle_pin(settings.rewards.pins, key); config.save(settings); rewards_ui.refresh(); say('%s %s', key, on and 'unpinned' or 'pinned') end
            end
        elseif sub == 'list' or sub == 'status' then
            say('pinned: %s', settings.rewards.pins ~= '' and settings.rewards.pins or '(none)')
            for _, l in ipairs(rewards.summary()) do say('%s', l) end
        else
            say('//tt rewards [open|close|min|max|reset|refresh|report [channel]|save [name]|auto on|off|probe on|off|labels|pin <item>|unpin <item>|list]')
        end
    elseif cmd == 'min' or cmd == 'minimize' or cmd == 'max' or cmd == 'maximize' or cmd == 'collapse' or cmd == 'expand' then
        local want = (cmd == 'min' or cmd == 'minimize' or cmd == 'collapse') and true or ((cmd == 'max' or cmd == 'maximize' or cmd == 'expand') and false or nil)
        local v = args[1] and args[1]:lower()
        if cmd == 'min' and (v == 'off' or v == 'no') then want = false end
        hud.set_collapsed(want); store.mark_dirty(); config.save(settings); ui_state_write()
        say(hud.collapsed() and 'panel minimized to its title bar ([+] or //tt max brings it back)' or 'panel expanded')
    elseif cmd == 'show' then hud.show(); store.mark_dirty(); hud.force()
    elseif cmd == 'hide' then hud.hide()
    elseif cmd == 'reset' then
        local what = args[1] and args[1]:lower() or 'all'
        local n = 0
        for _ in pairs(store.players()) do n = n + 1 end
        if what == 'parse' or what == 'damage' or what == 'dps' then
            reset_parse(); say('cleared the combat data (%d players); the rewards are kept (//tt reset rewards clears those)', n)
        elseif what == 'rewards' then
            rewards.reset(); rewards_ui.refresh(); say('rewards cleared; the combat data is kept (//tt reset parse clears that)')
        elseif what == 'all' or what == 'both' then
            reset_parse(); rewards.reset(); rewards_ui.refresh()
            say('cleared %d players and the rewards (//tt reset parse = combat data only, //tt reset rewards = rewards only)', n)
        else
            say('//tt reset [parse|rewards|all]   combat data only, rewards only, or both (the default)')
            return
        end
        log('reset %s: %d players', what, n)
    elseif cmd == 'pause' then
        set_stopped(not paused)
    elseif cmd == 'stop' then
        if paused then say('already stopped (//tt start to resume)') else set_stopped(true, '//tt stop') end
    elseif cmd == 'start' then
        if not paused then say('already running') else set_stopped(false) end
    elseif cmd == 'abilities' or cmd == 'skills' then
        local sub = args[1] and args[1]:lower()
        if sub == 'open' or sub == 'show' then abilities_ui.open()
        elseif sub == 'close' or sub == 'hide' then abilities_ui.close()
        elseif sub == 'min' or sub == 'minimize' or sub == 'max' or sub == 'maximize' then abilities_ui.set_collapsed(sub == 'min' or sub == 'minimize'); say('Abilities window %s', abilities_ui.collapsed() and 'minimized' or 'expanded')
        else abilities_ui.toggle() end
    elseif cmd == 'version' or cmd == 'ver' then
        say('Tally version %s', _addon.version)
    elseif cmd == 'status' then
        local players = 0
        for _ in pairs(store.players()) do players = players + 1 end
        say('v%s: %s%s | clock %s | %d players recorded | action packets seen %d (against enemies %d), ignored while stopped %d | panel %s',
            _addon.version, paused and 'STOPPED' or 'recording', paused and (resume_on_combat and ' (zoned, waits for combat; //tt start to begin now)' or ' (//tt start to resume)') or '',
            metrics.fmt_time(store.elapsed(os.clock())), players, cnt.actions, cnt.engaged, cnt.dropped,
            not settings.visible and 'hidden' or (settings.collapsed and 'minimized' or 'expanded'))
    elseif cmd == 'hits' then
        local sub = args[1] and args[1]:lower()
        if sub == 'on' then
            windower.create_dir(windower.addon_path .. 'data')
            hits_on = true; hits_append({ '---- hit log on, Tally v' .. _addon.version .. ' ' .. os.date('%Y-%m-%d %H:%M:%S') .. ' ----' })
            say('hit log ON: every action is written to addons/Tally/data/tally_hits.log (//tt hits mark <note> to flag a moment)')
        elseif sub == 'off' then
            hits_on = false; say('hit log off (%d lines in the file)', hits_n)
        elseif sub == 'mark' then
            local note = table.concat(args, ' ', 2)
            hits_append({ os.date('%H:%M:%S ') .. '**** MARK ' .. (note ~= '' and note or '') .. ' ****' })
            say('marked: %s', note ~= '' and note or '(no note)')
        elseif sub == 'clear' then
            local f = io.open(HITS_PATH, 'w'); if f then f:close() end
            hits_n, hits_seq = 0, 0; say('hit log emptied')
        else
            say('//tt hits on|off|mark <note>|clear   raw log of every action with its message ids (now %s, %d lines)', hits_on and 'ON' or 'off', hits_n)
        end
    elseif cmd == 'debug' then
        settings.debug = onoff(args[1] and args[1]:lower(), settings.debug)
        if settings.debug then
            windower.create_dir(windower.addon_path .. 'data')
            log('--- debug on --- Tally v%s', _addon.version); say('debug log on: addons/Tally/data/tally_debug.log')
        else say('debug log off') end
    elseif cmd == 'export' then
        local name, fmt
        for _, a in ipairs(args) do
            if a:lower() == 'csv' or a:lower() == 'text' then fmt = a:lower() else name = a end
        end
        if fmt ~= 'csv' then
            say('only the csv export is built so far: //tt export [name] csv')
        else
            name = export_name(name)
            if not name then say('name may only use letters, numbers, _ and -') else
                windower.create_dir(windower.addon_path .. 'data')
                windower.create_dir(windower.addon_path .. 'data/export')
                local path = windower.addon_path .. 'data/export/' .. name .. '.csv'
                local n, err = snapshot.write(path, store.players(), store.elapsed(os.clock()), _addon.version)
                if n then say('exported %d players to addons/Tally/data/export/%s.csv', n, name)
                else say('export failed: %s', tostring(err)) end
            end
        end
    elseif cmd == 'import' then
        local name = export_name(args[1], true)
        if not args[1] then
            local files = windower.get_dir and windower.get_dir(windower.addon_path .. 'data/export') or {}
            local list = {}
            for _, f in ipairs(files) do if f:lower():match('%.csv$') then list[#list + 1] = f:gsub('%.csv$', '') end end
            say('usage: //tt import <name>   files: %s', #list > 0 and table.concat(list, ' ') or '(none yet)')
        elseif not name then say('name may only use letters, numbers, _ and -')
        else
            local players, elapsed = snapshot.read(windower.addon_path .. 'data/export/' .. name .. '.csv')
            if not players then say('import failed: %s', tostring(elapsed))
            else
                local n = 0; for _ in pairs(players) do n = n + 1 end
                roster.refresh(os.clock())
                local moved
                players, moved = snapshot.remap(players, roster.find_by_name)
                store.load(players, elapsed); hud.force()
                say('imported %d players (%d attached to the live character), clock %s (paused). //tt reset clears it', n, moved, metrics.fmt_time(elapsed))
            end
        end
    else
        help()
    end
end)
