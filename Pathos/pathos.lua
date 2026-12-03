--[[
Pathos - Windower 4 addon for Salvage / Salvage II
  * On-screen box listing the pathos you still have, and (Salvage) the cell that removes each one.
  * Toggle "auto-drop": when ON, cells for pathos you have already removed are passed in the
    treasure pool and discarded from your inventory.  The toggle state is shown in bright
    green (ON) / red (OFF) at the top of the box.

Commands (//pathos or //pth):
    help
    mode salvage|salvage2   which version's pathos list to show (Salvage II zones share ids with
                            Salvage, so this is manual)
    drop [on|off]           toggle auto-drop of cells you no longer need (no argument = toggle)
    timer start|stop|set <min>   the 100 minute zone timer; starts by itself when you zone into Salvage,
                            survives a reload.  'set 45' = 45 minutes remaining
    usecells                use one cell for each pathos still on you, in list order (runs once, only
                            when you send it; 'stop' aborts)
    remove <name>           mark a pathos as removed   (names as shown in the box, e.g. weapon, str)
    add <name>              put a pathos back on the list
    reset                   all pathos needed again
    hide | show             hide / show the box
    pos <x> <y>             move the box (you can also just drag it)
    debug                   toggle logging to pathos_debug.log in the addon folder

NOTE: the chat text for a pathos removal in Salvage is taken from the old Salvage2 addon and is
untested here; Salvage II's text is unknown.  With debug ON, anything that looks relevant is
written to pathos_debug.log so the matching can be corrected from real lines.
]]

_addon.name     = 'Pathos'
_addon.author   = 'Brandon'
_addon.version  = '0.1.0'
_addon.commands = {'pathos', 'pth'}

require('tables')
require('strings')
require('logger')
local config  = require('config')
local texts   = require('texts')
local packets = require('packets')
local res     = require('resources')

------------------------------------------------------------------------
-- Data
------------------------------------------------------------------------
-- Cell item ids verified against Windower resources (5365-5384). Removal chat lines are matched
-- by keywords (WORDS below); the one confirmed line is "Hands equipment restriction removed".
local PATHOS = {
    salvage = {
        {short = 'Weapon', cell = 5365}, -- Incus
        {short = 'Ranged', cell = 5371}, -- Undulatus
        {short = 'Head/Neck', cell = 5366}, -- Castellanus
        {short = 'Body', cell = 5367}, -- Cumulus
        {short = 'Hand', cell = 5368}, -- Radiatus
        {short = 'Earrings/Rings', cell = 5372}, -- Virga
        {short = 'Back/Waist', cell = 5370}, -- Cirrocumulus
        {short = 'Leg/Foot', cell = 5369}, -- Stratus
        {short = 'Support Job', cell = 5373}, -- Duplicatus
        {short = 'Job Abilities', cell = 5374}, -- Opacus
        {short = 'Spellcasting', cell = 5375}, -- Praecipitatio
        {short = 'MaxHP', cell = 5383}, -- Humilus
        {short = 'MaxMP', cell = 5384}, -- Spissatus
        {short = 'STR', cell = 5376}, -- Pannus
        {short = 'DEX', cell = 5377}, -- Fractus
        {short = 'AGI', cell = 5379}, -- Nimbus
        {short = 'MND', cell = 5381}, -- Pileus
        {short = 'INT', cell = 5380}, -- Velum
        {short = 'CHR', cell = 5382}, -- Mediocris
        {short = 'VIT', cell = 5378}, -- Congestus
    },
    -- PROVISIONAL: the five pathos categories from the wiki. Salvage II removes pathos through
    -- Runic Lamps (no cells), and the real removal chat lines are not known yet.
    salvage2 = {
        {short = 'Encumberment'},
        {short = 'Obliviscence'},
        {short = 'Impairment',   ident = 'impairment'},
        {short = 'Omerta',       ident = 'omerta'},
        {short = 'Debilitation'},
    },
}

-- Lowercase keywords (whole words) that identify each pathos in a removal chat line. The longest
-- matching keyword wins. Only the Hand wording has been confirmed from the game so far.
local WORDS = {
    ['Weapon']         = {'weapons', 'main weapon', 'sub-weapon', 'sub weapon'},
    ['Ranged']         = {'ranged', 'ammo'},
    ['Head/Neck']      = {'head', 'neck'},
    ['Body']           = {'body'},
    ['Hand']           = {'hand', 'hands'},
    ['Earrings/Rings'] = {'earring', 'earrings', 'ring', 'rings'},
    ['Back/Waist']     = {'back', 'waist'},
    ['Leg/Foot']       = {'leg', 'legs', 'foot', 'feet'},
    ['Support Job']    = {'support job', 'support jobs', 'sub job', 'subjob', 'support'},
    ['Job Abilities']  = {'job abilities', 'job ability', 'job and weaponskill', 'weapon skill',
                          'weapon skills', 'weaponskill', 'weaponskills', 'abilities', 'ability'},
    ['Spellcasting']   = {'spellcasting', 'spell', 'spells', 'magic'},
    ['MaxHP']          = {'max hp', 'maximum hp', 'hp'},
    ['MaxMP']          = {'max mp', 'maximum mp', 'mp'},
    ['STR']            = {'str', 'strength'},
    ['DEX']            = {'dex', 'dexterity'},
    ['AGI']            = {'agi', 'agility'},
    ['MND']            = {'mnd', 'mind'},
    ['INT']            = {'int', 'intelligence'},
    ['CHR']            = {'chr', 'charisma'},
    ['VIT']            = {'vit', 'vitality'},
    -- Salvage II (provisional)
    ['Encumberment']   = {'encumberment', 'encumbrance'},
    ['Obliviscence']   = {'obliviscence'},
    ['Impairment']     = {'impairment'},
    ['Omerta']         = {'omerta'},
    ['Debilitation']   = {'debilitation'},
}

local MODE_LABEL = {salvage = 'Salvage', salvage2 = 'Salvage II'}
local SALVAGE_ZONES = {[73] = true, [74] = true, [75] = true, [76] = true}

local GREEN, RED, YELLOW, RESET = '\\cs(0,255,0)', '\\cs(255,0,0)', '\\cs(255,255,0)', '\\cr'

------------------------------------------------------------------------
-- Settings / state
------------------------------------------------------------------------
local defaults = {
    pos      = {x = 1000, y = 150},
    bg       = {alpha = 200, red = 30, green = 30, blue = 30, visible = true},
    text     = {size = 12, font = 'Arial', red = 255, green = 255, blue = 255, alpha = 255},
    flags    = {draggable = true},
    mode     = 'salvage',
    autodrop = false,
    timer_end = 0,      -- os.time() when the 100 minute zone timer runs out (0 = no timer)
    debug    = true,
}
local settings = config.load(defaults)

local function truthy(v) return v == true or v == 'true' end

local removed = {}      -- short name -> true for pathos already removed this run
local pool    = {}      -- treasure pool index -> {item=, time=, passed=}
local box     = texts.new('', settings)
box:font('Consolas', 'Courier New')   -- monospace so columns line up
local manually_hidden = false
local debug_all = false   -- //pathos debug all : log EVERY chat line while in a salvage zone (not saved)

local function pathos_list()
    return PATHOS[settings.mode] or PATHOS.salvage
end

-- Returns the pathos (from the current mode's list) a removal line refers to, or nil.
local function match_pathos(lower)
    local best, best_len
    for _, p in ipairs(pathos_list()) do
        for _, w in ipairs(WORDS[p.short] or {}) do
            local pat = '%f[%w]' .. w:gsub('%p', '%%%0') .. '%f[%W]'
            if lower:find(pat) and (not best_len or #w > best_len) then
                best, best_len = p, #w
            end
        end
    end
    return best
end

local function in_salvage()
    local info = windower.ffxi.get_info()
    return info and info.zone and SALVAGE_ZONES[info.zone] or false
end

local function my_name()
    local p = windower.ffxi.get_player()
    return p and p.name or nil
end

------------------------------------------------------------------------
-- Output helpers
------------------------------------------------------------------------
local function dlog(msg)
    if not truthy(settings.debug) then return end
    local f = io.open(windower.addon_path .. 'pathos_debug.log', 'a')
    if f then
        f:write(os.date('%Y-%m-%d %H:%M:%S ') .. msg .. '\n')
        f:close()
    end
end

local function say(msg)
    windower.add_to_chat(207, '[Pathos] ' .. msg)
    dlog(msg)
end

------------------------------------------------------------------------
-- Cells
------------------------------------------------------------------------
-- Item ids of cells whose pathos has already been removed.
local function removed_cell_ids()
    local ids = {}
    if settings.mode ~= 'salvage' then return ids end
    for _, p in ipairs(PATHOS.salvage) do
        if removed[p.short] and p.cell then ids[p.cell] = true end
    end
    return ids
end

local function cells_held()
    local held = {}
    local inv = windower.ffxi.get_items(0)
    if type(inv) ~= 'table' or not inv.max then return held end
    for i = 1, inv.max do
        local it = inv[i]
        if it and it.id and it.id ~= 0 and it.id ~= 65535 then
            held[it.id] = (held[it.id] or 0) + (it.count or 1)
        end
    end
    return held
end

------------------------------------------------------------------------
-- Display
------------------------------------------------------------------------
local ZONE_TIME = 6000   -- 100 minutes

local function time_line()
    local t_end = tonumber(settings.timer_end) or 0
    if t_end <= 0 then
        return ' Time Remaining: --:-- '
    end
    local left = t_end - os.time()
    if left <= 0 then
        return ' Time Remaining: ' .. RED .. 'EXPIRED' .. RESET .. ' '
    end
    local color = (left > 1800 and GREEN) or (left > 600 and YELLOW) or RED
    return (' Time Remaining: %s%d:%02d%s '):format(color, math.floor(left / 60), left % 60, RESET)
end

local function render()
    local list = pathos_list()
    local held = settings.mode == 'salvage' and cells_held() or {}
    local on = truthy(settings.autodrop)

    local width = 0
    for _, p in ipairs(list) do width = math.max(width, #p.short) end

    local lines = {}
    lines[#lines + 1] = time_line()
    lines[#lines + 1] = (' Pathos - %s '):format(MODE_LABEL[settings.mode] or settings.mode)
    lines[#lines + 1] = ' Auto-drop cells:  ' .. (on and (GREEN .. 'ON' .. RESET) or (RED .. 'OFF' .. RESET)) .. ' '
    lines[#lines + 1] = ' '

    local remaining = 0
    for _, p in ipairs(list) do
        local done = removed[p.short]
        if not done then remaining = remaining + 1 end

        -- Monospace font (set below) so the padding lines the cell column up.
        local row = ' ' .. p.short .. string.rep(' ', width - #p.short)
        if p.cell then
            local name = res.items[p.cell] and res.items[p.cell].en or ('item ' .. p.cell)
            local n = held[p.cell]
            row = row .. '   ' .. name .. (n and ('  x' .. n) or '')
        end
        lines[#lines + 1] = (done and GREEN or RED) .. row .. ' ' .. RESET
    end

    lines[#lines + 1] = ' '
    lines[#lines + 1] = (' Remaining: %d / %d '):format(remaining, #list)

    box:text(table.concat(lines, '\n'))
end

local function refresh()
    if in_salvage() then
        render()
        if not manually_hidden then box:show() end
    else
        box:hide()
    end
end

------------------------------------------------------------------------
-- Auto-drop: pass in treasure pool, discard from inventory
------------------------------------------------------------------------
local function pass_pool_item(index)
    local ok, err = pcall(function()
        packets.inject(packets.new('outgoing', 0x042, {Slot = index}))
    end)
    dlog(('PASS pool slot %d: %s'):format(index, ok and 'sent' or ('error ' .. tostring(err))))
    return ok
end

local function sweep_pool()
    if not truthy(settings.autodrop) or not in_salvage() then return end
    local ids = removed_cell_ids()
    local now = os.time()
    for index, e in pairs(pool) do
        if not e.passed and ids[e.item] and (now - e.time) < 300 then
            if pass_pool_item(index) then e.passed = true end
        end
    end
end

local dropping = false
local function drop_held_cells()
    if dropping then return end
    dropping = true
    local ids = removed_cell_ids()
    local inv = windower.ffxi.get_items(0)
    if type(inv) == 'table' and inv.max then
        for i = 1, inv.max do
            local it = inv[i]
            if it and it.id and ids[it.id] and (it.status or 0) == 0 then
                local name = res.items[it.id] and res.items[it.id].en or tostring(it.id)
                local ok, err = pcall(function()
                    packets.inject(packets.new('outgoing', 0x028, {
                        Count = it.count or 1,
                        Bag = 0,
                        ['Inventory Index'] = i,
                    }))
                end)
                dlog(('DROP %s x%d from inventory slot %d: %s')
                    :format(name, it.count or 1, i, ok and 'sent' or ('error ' .. tostring(err))))
                coroutine.sleep(0.6)
            end
        end
    end
    dropping = false
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
windower.register_event('incoming text', function(original)
    if not in_salvage() then return end
    local line  = original:strip_format()
    local lower = line:lower()

    if truthy(settings.debug) and (debug_all or lower:find('removed', 1, true) or lower:find('pathos', 1, true)
        or lower:find('restriction', 1, true) or lower:find(' cell', 1, true)
        or lower:find('lamp', 1, true) or lower:find('debilitation', 1, true)) then
        dlog('CHAT: ' .. line)
    end

    -- Own removals read e.g. "Hands equipment restriction removed"; a "removed for <name>" suffix
    -- is only counted when the name is yours.
    if lower:find('removed', 1, true) then
        local who = lower:match('removed for (%w+)')
        local me = my_name()
        if me and (not who or who == me:lower()) then
            local p = match_pathos(lower)
            if p then
                if not removed[p.short] then
                    removed[p.short] = true
                    dlog('REMOVED: ' .. p.short .. '   <- ' .. line)
                    refresh()
                    sweep_pool()
                end
            else
                dlog('UNMATCHED removal line: ' .. line)
            end
        end
    end
end)

windower.register_event('incoming chunk', function(id, data)
    if id == 0x0D2 then
        local p = packets.parse('incoming', data)
        if p and p.Index then
            pool[p.Index] = {item = p.Item, time = os.time(), passed = false}
            if truthy(settings.autodrop) and in_salvage() and removed_cell_ids()[p.Item] then
                if pass_pool_item(p.Index) then pool[p.Index].passed = true end
            end
        end
    elseif id == 0x0D3 then
        local p = packets.parse('incoming', data)
        if p and p.Index and p.Drop and p.Drop ~= 0 then
            pool[p.Index] = nil
        end
    end
end)

windower.register_event('zone change', function(new_id, old_id)
    pool = {}
    if SALVAGE_ZONES[new_id] and not SALVAGE_ZONES[old_id] then
        removed = {}
        settings.timer_end = os.time() + ZONE_TIME
        config.save(settings)
        dlog(('Entered salvage zone %d; pathos list reset, 100 minute timer started.'):format(new_id))
    elseif not SALVAGE_ZONES[new_id] and (tonumber(settings.timer_end) or 0) > 0 then
        settings.timer_end = 0
        config.save(settings)
    end
    coroutine.schedule(refresh, 3)
end)

windower.register_event('load', function()
    coroutine.schedule(refresh, 1)
end)

windower.register_event('unload', function()
    box:destroy()
end)

-- Periodic: refresh the box (cell counts) and discard cells no longer needed.
coroutine.schedule(function()
    local tick = 0
    while true do
        coroutine.sleep(1)
        tick = tick + 1
        if in_salvage() then
            refresh()   -- once a second so the timer counts down smoothly
            if tick % 2 == 0 and truthy(settings.autodrop) then
                sweep_pool()
                drop_held_cells()
            end
        end
    end
end, 2)

------------------------------------------------------------------------
-- //pathos usecells : use one cell for each pathos that is still on you (runs only when asked)
------------------------------------------------------------------------
local using_cells, stop_using = false, false

local function use_cells()
    if using_cells then say('Already using cells. //pathos stop to abort.') return end
    if settings.mode ~= 'salvage' then say('Cells only exist in Salvage. Use //pathos mode salvage.') return end
    if not in_salvage() then say('Not in a Salvage zone.') return end

    using_cells, stop_using = true, false
    coroutine.schedule(function()
        local used, confirmed, nocell = 0, 0, 0
        for _, p in ipairs(PATHOS.salvage) do
            if stop_using then break end
            if not removed[p.short] then
                if (cells_held()[p.cell] or 0) > 0 then
                    local name = res.items[p.cell] and res.items[p.cell].en or tostring(p.cell)
                    dlog('USE CELL: ' .. name .. ' (for ' .. p.short .. ')')
                    windower.send_command('input /item "' .. name .. '" <me>')
                    used = used + 1

                    -- wait for the removal chat line to register this pathos (max 8s), then move on
                    local waited = 0
                    while waited < 8 and not removed[p.short] and not stop_using do
                        coroutine.sleep(0.5)
                        waited = waited + 0.5
                    end
                    if removed[p.short] then
                        confirmed = confirmed + 1
                        say(p.short .. ': ' .. name .. ' used, pathos removed.')
                        coroutine.sleep(1)
                    elseif not stop_using then
                        say(p.short .. ': ' .. name .. ' did not register (already used?), moving on.')
                    end
                else
                    nocell = nocell + 1
                    say(p.short .. ': no ' .. (res.items[p.cell] and res.items[p.cell].en or 'cell') .. ' in inventory, moving on.')
                end
            else
                say(p.short .. ': already removed, moving on.')
            end
        end
        say(('Cells used: %d (%d confirmed). Still on you with no cell held: %d.%s')
            :format(used, confirmed, nocell, stop_using and ' (stopped)' or ''))
        using_cells = false
    end, 0)
end

------------------------------------------------------------------------
-- Commands
------------------------------------------------------------------------
local function find_pathos(name)
    name = name:lower()
    for _, p in ipairs(pathos_list()) do
        if p.short:lower() == name then return p end
    end
    for _, p in ipairs(pathos_list()) do
        if p.short:lower():find(name, 1, true) then return p end
    end
end

local function show_help()
    say('//pathos mode salvage|salvage2   choose the pathos list')
    say('//pathos drop [on|off]           auto-drop cells for pathos already removed')
    say('//pathos usecells                use a cell for each pathos still on you (one run; //pathos stop aborts)')
    say('//pathos remove|add <name>       edit the list by hand;  reset  = all needed again')
    say('//pathos timer start|stop|set <min>   the 100 minute zone timer (starts automatically on entry)')
    say('//pathos hide | show | pos <x> <y> | debug')
end

windower.register_event('addon command', function(cmd, ...)
    local args = {...}
    cmd = cmd and cmd:lower() or 'help'

    if cmd == 'help' then
        show_help()
    elseif cmd == 'mode' then
        local m = args[1] and args[1]:lower()
        if m == 'salvage' or m == 'salvage2' then
            settings.mode = m
            config.save(settings)
            removed = {}
            say('Mode: ' .. MODE_LABEL[m])
            refresh()
        else
            say('Usage: //pathos mode salvage|salvage2')
        end
    elseif cmd == 'drop' then
        local a = args[1] and args[1]:lower()
        if a == 'on' then settings.autodrop = true
        elseif a == 'off' then settings.autodrop = false
        else settings.autodrop = not truthy(settings.autodrop) end
        config.save(settings)
        say('Auto-drop cells: ' .. (truthy(settings.autodrop) and 'ON' or 'OFF'))
        refresh()
        sweep_pool()
    elseif cmd == 'remove' or cmd == 'add' then
        local p = args[1] and find_pathos(table.concat(args, ' '))
        if not p then say('No such pathos. Names are as shown in the box.') return end
        removed[p.short] = (cmd == 'remove') or nil
        refresh()
        if cmd == 'remove' then sweep_pool() end
    elseif cmd == 'timer' then
        local a = args[1] and args[1]:lower()
        if a == 'start' then
            settings.timer_end = os.time() + ZONE_TIME
            say('Timer started: 100:00')
        elseif a == 'stop' then
            settings.timer_end = 0
            say('Timer cleared.')
        elseif a == 'set' and tonumber(args[2]) then
            settings.timer_end = os.time() + math.floor(tonumber(args[2]) * 60)
            say(('Timer set: %s minutes remaining.'):format(args[2]))
        else
            say('Usage: //pathos timer start | stop | set <minutes remaining>')
        end
        config.save(settings)
        refresh()
    elseif cmd == 'usecells' then
        use_cells()
    elseif cmd == 'stop' then
        if using_cells then stop_using = true say('Stopping after the current cell.')
        else say('Nothing running.') end
    elseif cmd == 'reset' then
        removed = {}
        refresh()
    elseif cmd == 'hide' then
        manually_hidden = true
        box:hide()
    elseif cmd == 'show' then
        manually_hidden = false
        refresh()
    elseif cmd == 'pos' then
        local x, y = tonumber(args[1]), tonumber(args[2])
        if x and y then box:pos(x, y) config.save(settings) else say('Usage: //pathos pos <x> <y>') end
    elseif cmd == 'debug' and args[1] and args[1]:lower() == 'all' then
        debug_all = not debug_all
        settings.debug = true
        say('Logging EVERY chat line in Salvage: ' .. (debug_all and 'ON' or 'OFF'))
    elseif cmd == 'debug' then
        settings.debug = not truthy(settings.debug)
        config.save(settings)
        say('Debug logging: ' .. (truthy(settings.debug) and 'ON' or 'OFF'))
    else
        show_help()
    end
end)
