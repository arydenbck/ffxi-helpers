--[[
BuffList - shows your current status effects by name in an on-screen box.
Works for every effect on you, whoever cast it (the game reports them all).
Commands: //bufflist or //bl   (//bl help)
Remaining time is NOT shown (see README).
]]

_addon.name     = 'BuffList'
_addon.author   = 'Brandon / Claude'
_addon.version  = '1.0.0'
_addon.commands = {'bufflist', 'bl'}

config = require('config')
texts  = require('texts')
res    = require('resources')

------------------------------------------------------------------------
-- Settings
------------------------------------------------------------------------
local defaults = {
    visible = true,
    sort    = 'bad',    -- bad (debuffs first, then A-Z), name (A-Z), id (buff id)
    showids = false,    -- append (#id) after each name
    title   = true,     -- "Status effects (N)" header line
    bad     = '',       -- extra debuff names (comma separated), added to the built-in rule
    hide    = '',       -- names never shown (comma separated)
    display = {
        pos     = {x = 10, y = 300},
        bg      = {alpha = 150, red = 0, green = 0, blue = 0, visible = true},
        flags   = {draggable = true, bold = false, right = false, bottom = false},
        padding = 4,
        text    = {size = 11, font = 'Consolas', alpha = 255, red = 255, green = 255, blue = 255,
                   stroke = {width = 1, alpha = 200, red = 0, green = 0, blue = 0}},
    },
}

settings = config.load(defaults)

local GOOD_COLOR = '120,230,120'
local BAD_COLOR  = '255,110,110'
local DIM_COLOR  = '170,170,170'
local EMPTY_SLOT = 255          -- unused slot marker in player.buffs (same as GearSwap)

-- Names treated as harmful in addition to anything ending in " Down".
local BAD_NAMES = {
    ['weakness'] = true, ['sleep'] = true, ['poison'] = true, ['paralysis'] = true,
    ['blindness'] = true, ['silence'] = true, ['petrification'] = true, ['disease'] = true,
    ['curse'] = true, ['stun'] = true, ['bind'] = true, ['weight'] = true, ['slow'] = true,
    ['charm'] = true, ['doom'] = true, ['amnesia'] = true, ['plague'] = true, ['terror'] = true,
    ['mute'] = true, ['bane'] = true, ['lullaby'] = true, ['gravity'] = true, ['addle'] = true,
    ['burn'] = true, ['frost'] = true, ['choke'] = true, ['rasp'] = true, ['shock'] = true,
    ['drown'] = true, ['dia'] = true, ['bio'] = true, ['inhibit tp'] = true, ['flash'] = true,
    ['elegy'] = true, ['requiem'] = true, ['nocturne'] = true, ['threnody'] = true,
}

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------
local box
local last_sig = nil
local last_clock = 0
local dirty = true

local function say(msg)
    windower.add_to_chat(207, 'BuffList: ' .. msg)
end

local function lower(s) return (tostring(s or '')):lower() end

local function split_list(str)
    local out = {}
    for item in tostring(str or ''):gmatch('[^,]+') do
        item = item:gsub('^%s+', ''):gsub('%s+$', '')
        if item ~= '' then out[lower(item)] = item end
    end
    return out
end

local function join_list(set)
    local names = {}
    for _, original in pairs(set) do names[#names + 1] = original end
    table.sort(names, function(a, b) return lower(a) < lower(b) end)
    return table.concat(names, ',')
end

local function is_bad(name, extra_bad)
    local n = lower(name)
    if BAD_NAMES[n] or extra_bad[n] then return true end
    if n:sub(-5) == ' down' then return true end
    return false
end

local function buff_name(id)
    local row = res.buffs[id]
    if row and row.en and row.en ~= '' then return row.en end
    return 'Unknown effect #' .. tostring(id)
end

-- Returns an array of {id, name, count, bad} for the current effects, or nil when not logged in.
local function current_buffs()
    local player = windower.ffxi.get_player()
    if not player or not player.buffs then return nil end
    local hidden = split_list(settings.hide)
    local extra_bad = split_list(settings.bad)
    local seen, list = {}, {}
    for _, id in pairs(player.buffs) do
        if type(id) == 'number' and id ~= EMPTY_SLOT and id >= 0 then
            local name = buff_name(id)
            if not hidden[lower(name)] then
                local entry = seen[id]
                if entry then
                    entry.count = entry.count + 1
                else
                    entry = {id = id, name = name, count = 1, bad = is_bad(name, extra_bad)}
                    seen[id] = entry
                    list[#list + 1] = entry
                end
            end
        end
    end
    local mode = lower(settings.sort)
    table.sort(list, function(a, b)
        if mode == 'id' then
            return a.id < b.id
        end
        if mode == 'bad' and a.bad ~= b.bad then
            return a.bad
        end
        local an, bn = lower(a.name), lower(b.name)
        if an ~= bn then return an < bn end
        return a.id < b.id
    end)
    return list
end

local function line_for(entry)
    local text = entry.name
    if entry.count > 1 then text = text .. ' x' .. entry.count end
    if settings.showids then text = text .. ' (#' .. entry.id .. ')' end
    local color = entry.bad and BAD_COLOR or GOOD_COLOR
    return '\\cs(' .. color .. ')' .. text .. '\\cr'
end

local function signature(list)
    local parts = {settings.sort, tostring(settings.showids), tostring(settings.title)}
    for _, e in ipairs(list) do parts[#parts + 1] = e.id .. 'x' .. e.count end
    return table.concat(parts, ',')
end

local function refresh(force)
    if not box then return end
    local info = windower.ffxi.get_info()
    if not info or not info.logged_in then
        box:hide()
        last_sig = nil
        return
    end
    local list = current_buffs()
    if not list then return end

    local sig = signature(list)
    if not force and not dirty and sig == last_sig then return end
    last_sig, dirty = sig, false

    local lines = {}
    if settings.title then
        lines[#lines + 1] = '\\cs(' .. DIM_COLOR .. ')Status effects (' .. #list .. ')\\cr'
    end
    if #list == 0 then
        lines[#lines + 1] = '\\cs(' .. DIM_COLOR .. ')none\\cr'
    end
    for _, e in ipairs(list) do lines[#lines + 1] = line_for(e) end
    box:text(table.concat(lines, '\n'))

    if settings.visible then box:show() else box:hide() end
end

local function save_and_refresh()
    config.save(settings)
    dirty = true
    refresh(true)
end

------------------------------------------------------------------------
-- Box
------------------------------------------------------------------------
box = texts.new('${list}', settings.display, settings)
box:hide()

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
windower.register_event('prerender', function()
    local now = os.clock()
    if now - last_clock < 0.5 then return end
    last_clock = now
    refresh(false)
end)

windower.register_event('gain buff', function() dirty = true end)
windower.register_event('lose buff', function() dirty = true end)
windower.register_event('zone change', function() dirty = true end)
windower.register_event('login', function() dirty = true; last_sig = nil end)
windower.register_event('logout', function() if box then box:hide() end; last_sig = nil end)

------------------------------------------------------------------------
-- Commands
------------------------------------------------------------------------
local function onoff(word)
    word = lower(word)
    if word == 'on' or word == 'true' or word == 'yes' then return true end
    if word == 'off' or word == 'false' or word == 'no' then return false end
    return nil
end

local function name_from(args, first)
    local parts = {}
    for i = first, #args do parts[#parts + 1] = args[i] end
    return (table.concat(parts, ' '):gsub('^%s+', ''):gsub('%s+$', ''))
end

local function list_command(key, label, args)
    local sub = lower(args[2])
    local set = split_list(settings[key])
    if sub == 'add' or sub == 'remove' then
        local name = name_from(args, 3)
        if name == '' then say('Give a buff name: //bl ' .. label .. ' ' .. sub .. ' <name>'); return end
        if sub == 'add' then set[lower(name)] = name else set[lower(name)] = nil end
        settings[key] = join_list(set)
        save_and_refresh()
        say(('%s list %s "%s".'):format(label, sub == 'add' and 'now includes' or 'no longer includes', name))
    elseif sub == 'list' or sub == '' then
        local text = join_list(set)
        say(label .. ' list: ' .. (text ~= '' and text or '(empty)'))
    else
        say('Usage: //bl ' .. label .. ' add|remove <name>  or  //bl ' .. label .. ' list')
    end
end

windower.register_event('addon command', function(command, ...)
    local args = {command and lower(command) or 'toggle', ...}
    local cmd = args[1]

    if cmd == 'toggle' then
        settings.visible = not settings.visible
        save_and_refresh()
    elseif cmd == 'show' then
        settings.visible = true; save_and_refresh()
    elseif cmd == 'hide' and args[2] == nil then
        settings.visible = false; save_and_refresh()
    elseif cmd == 'pos' then
        local x, y = tonumber(args[2]), tonumber(args[3])
        if not x or not y then say('Usage: //bl pos <x> <y>'); return end
        settings.display.pos.x, settings.display.pos.y = x, y
        box:pos(x, y)
        config.save(settings)
    elseif cmd == 'size' then
        local n = tonumber(args[2])
        if not n or n < 6 or n > 40 then say('Usage: //bl size <6-40>'); return end
        settings.display.text.size = n
        box:size(n)
        config.save(settings)
    elseif cmd == 'sort' then
        local mode = lower(args[2])
        if mode ~= 'bad' and mode ~= 'name' and mode ~= 'id' then
            say('Usage: //bl sort bad|name|id (now: ' .. tostring(settings.sort) .. ')'); return
        end
        settings.sort = mode; save_and_refresh()
    elseif cmd == 'ids' or cmd == 'title' then
        local value = onoff(args[2])
        if value == nil then say('Usage: //bl ' .. cmd .. ' on|off'); return end
        settings[cmd == 'ids' and 'showids' or 'title'] = value
        save_and_refresh()
    elseif cmd == 'bad' then
        list_command('bad', 'bad', args)
    elseif cmd == 'hide' then
        list_command('hide', 'hide', args)
    elseif cmd == 'list' then
        local list = current_buffs()
        if not list then say('Not logged in.'); return end
        if #list == 0 then say('No status effects.'); return end
        for _, e in ipairs(list) do
            say(('%s%s%s (#%d)'):format(e.name, e.count > 1 and (' x' .. e.count) or '', e.bad and ' [bad]' or '', e.id))
        end
    elseif cmd == 'help' then
        say('//bl [toggle|show|hide]   //bl pos <x> <y>   //bl size <n>   //bl sort bad|name|id')
        say('//bl ids on|off   //bl title on|off   //bl list   (prints your effects in chat)')
        say('//bl bad add|remove|list <name>   //bl hide add|remove|list <name>')
        say('Red = harmful (known debuffs, anything ending in "Down", plus your bad list). Drag the box to move it.')
    else
        say('Unknown command. //bl help')
    end
end)

dirty = true
refresh(true)
