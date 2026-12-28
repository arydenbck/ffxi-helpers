_addon.name = 'Treasury'
_addon.author = 'Ihina'
_addon.version = '1.6.0.0'
_addon.commands = {'treasury', 'tr'}

res = require('resources')
config = require('config')
packets = require('packets')
require('logger')

local MIN_TREASURE_SLOT_INDEX = 0
local MAX_TREASURE_SLOT_INDEX = 9

defaults = {}
defaults.Pass = S{}
defaults.Lot = S{}
defaults.Drop = S{}
defaults.AutoDrop = false
defaults.AutoStack = true
defaults.Delay = 0
defaults.Verbose = false
defaults.UiX = -1
defaults.UiY = -1
defaults.DlgX = -1
defaults.DlgY = -1
defaults.InvX = -1
defaults.InvY = -1

settings = config.load(defaults)

all_ids = T{}
for item in res.items:it() do
    local name = item.name:lower()
    if not all_ids[name] then
        all_ids[name] = S{}
    end
    local name_log = item.name_log:lower()
    if not all_ids[name_log] then
        all_ids[name_log] = S{}
    end
    all_ids[name]:add(item.id)
    all_ids[name_log]:add(item.id)
end

-- Item ids per action come from three places, merged into `code`:
--   base  = this character's lists in settings.xml
--   extra = the 'global' profile plus the currently loaded profile (profiles.lua)
base = {pass = S{}, lot = S{}, drop = S{}}
extra = {pass = S{}, lot = S{}, drop = S{}}
code = {pass = S{}, lot = S{}, drop = S{}}
active_profile = nil

local actions = {'lot', 'pass', 'drop'}

function rebuild_code()
    for _, a in ipairs(actions) do
        code[a] = base[a] + extra[a]
    end
end

local flatten = function(s)
    return s:reduce(function(s1, s2)
        return s1 + s2
    end, S{})
end

local extract_ids = function(settings_table, key)
    local valid = settings_table[key]:filter(function(name)
        local found = all_ids[name:lower()] ~= nil
        if not found then
            print('Treasury: Item "%s" not found in %s list.':format(name, key))
        end
        return found
    end)
    return flatten(valid:map(table.get+{all_ids} .. string.lower))
end

config.register(settings, function(settings_table)
    base.pass = extract_ids(settings_table, 'Pass')
    base.lot = extract_ids(settings_table, 'Lot')
    base.drop = extract_ids(settings_table, 'Drop')
    rebuild_code()
end)

lotpassdrop_commands = T{
    lot = 'Lot',
    l = 'Lot',
    pass = 'Pass',
    p = 'Pass',
    drop = 'Drop',
    d = 'Drop',
}

addremove_commands = T{
    add = 'add',
    a = 'add',
    ['+'] = 'add',
    remove = 'remove',
    r = 'remove',
    ['-'] = 'remove',
}

bool_values = T{
    ['on'] = true,
    ['1'] = true,
    ['true'] = true,
    ['off'] = false,
    ['0'] = false,
    ['false'] = false,
}

inventory_id = res.bags:with('english', 'Inventory').id

function lotpassdrop(command1, command2, ids)
    local action = command1:lower()
    local names = ids:map(table.get-{'name'} .. table.get+{res.items})
    if command2 == 'add' then
        log('Adding to ' .. action .. ' list:', names)
        base[action] = base[action] + ids
        settings[command1] = settings[command1] + names
    else
        log('Removing from ' .. action .. ' list:', names)
        base[action] = base[action] - ids
        settings[command1] = settings[command1] - names
    end

    rebuild_code()
    settings:save()
    force_check()
end

function act(action, output, id, ...)
    if settings.Verbose then
        log('%s %s':format(output, res.items[id].name:color(258)))
    end
    windower.ffxi[action]:prepare(...):schedule((math.random() + 1) / 2 * settings.Delay)
end

pass = act+{'pass_item', 'Passing'}
lot = act+{'lot_item', 'Lotting'}
drop = act+{'drop_item', 'Dropping'}

-- Protected items (see Protected items below, including Linkpearls and Pearlsacks) are never dropped, even when a
-- drop list or the pool keyword matches them.
local raw_drop = drop
function drop(id, ...)
    local item = res.items[id]
    if item and is_protected(item.name) then
        if settings.Verbose then
            log('Not dropping %s (protected)':format(item.name))
        end
        return
    end
    return raw_drop(id, ...)
end

function force_check()
    local items = windower.ffxi.get_items()

    -- Check treasure pool
    for index, item in pairs(items.treasure) do
        check(index, item.item_id)
    end

    -- Check inventory for unwanted items
    if settings.AutoDrop then
        for index, item in pairs(items.inventory) do
            if type(item) == 'table' and code.drop:contains(item.id) and item.status == 0 and not is_protected(res.items[item.id].name) then
                drop(item.id, index, item.count)
            end
        end
    end
end

function check(slot_index, item_id)
    if (code.drop:contains(item_id) or code.pass:contains(item_id)) and not code.lot:contains(item_id) then
        pass(item_id, slot_index)
    elseif code.lot:contains(item_id) then
        local inventory = windower.ffxi.get_items(inventory_id)
        if inventory.max - inventory.count > 1 then
            lot(item_id, slot_index)
        end
    end
end

function find_id(name)
    if name == 'pool' then
        return pool_ids()

    elseif name == 'seals' then
        return S{1126, 1127, 2955, 2956, 2957}

    elseif name == 'currency' then
        return S{1449, 1450, 1451, 1452, 1453, 1454, 1455, 1456, 1457}

    elseif name == 'geodes' then
        return S{3297, 3298, 3299, 3300, 3301, 3302, 3303, 3304}

    elseif name == 'avatarites' then
        return S{3520, 3521, 3522, 3523, 3524, 3525, 3526, 3527}

    elseif name == 'crystals' then
        return S{4096, 4097, 4098, 4099, 4100, 4101, 4102, 4103}

    elseif name == 'detritus' then
        return S{9875, 9876}

    elseif name == 'heroism' then
        return S{9877, 9878}

    elseif name == 'moldy' then
        return S{9773, 9830, 9831, 9832, 9833, 9834, 9835, 9836, 9837, 9838, 9839, 9840, 9841, 9843, 9868, 9869, 9870, 9871, 9872, 9873, 9874}

    elseif name == 'dynad' then
        return S{9538, 9539, 9540, 9541, 9542, 9543, 9844, 9845}

    elseif name == 'papers' then
        return S{9544, 9545, 9546, 9547, 9548, 9549, 9550, 9551, 9552, 9553, 9554, 9555, 9556, 9557, 9558, 9559, 9560, 9561, 9562, 9563, 9564, 9565, 9566, 9567, 9568, 9569, 9570, 9571, 9572, 9573, 9574, 9575, 9576, 9577, 9578, 9579, 9580, 9581, 9582, 9583, 9584, 9585, 9586, 9587, 9588, 9589, 9590, 9591, 9592, 9593, 9594, 9595, 9596, 9597, 9598, 9599, 9600, 9601, 9602, 9603, 9604, 9605, 9606, 9607, 9608, 9609, 9610, 9611, 9612, 9613, 9614, 9615, 9616, 9617, 9618, 9619, 9620, 9621, 9622, 9623, 9624, 9625, 9626, 9627, 9628, 9629, 9630, 9631, 9632, 9633, 9634, 9635, 9636, 9637, 9638, 9639, 9640, 9641, 9642, 9643, 9644, 9645, 9646, 9647, 9648, 9649, 9650, 9651, 9652, 9653, 9654, 9655, 9656, 9657, 9658, 9659, 9660, 9661, 9662, 9663, 9664, 9665, 9666, 9667, 9668, 9669, 9670, 9671, 9672, 9673, 9674, 9675, 9676, 9677, 9678, 9679, 9680, 9681, 9682, 9683, 9684, 9685, 9686, 9687, 9688, 9689, 9690, 9691, 9692, 9693, 9694, 9695, 9696, 9697, 9698, 9699, 9700, 9701, 9702, 9703, 9704, 9705, 9706, 9707, 9708, 9709, 9710, 9711, 9712, 9713, 9714, 9715, 9716, 9717, 9718, 9719, 9720, 9721, 9722, 9723, 9724, 9725, 9726, 9727, 9728, 9729, 9730, 9731, 9732, 9733, 9734, 9735, 9736, 9737, 9738, 9739, 9740, 9741, 9742, 9743, 9744, 9745, 9746, 9747, 9748, 9749, 9750, 9751, 9752, 9753, 9754, 9755, 9756, 9757, 9758, 9759, 9760, 9761, 9762, 9763}

    else
        return flatten(S(all_ids:key_filter(windower.wc_match-{name})))

    end
end

-------------------------------------------------------------------------------------------------------------------
-- Profiles (profiles.lua)
--   The 'global' profile is always applied; a second profile can be loaded on top of it: //tr load dynamis
--   Each profile has lot / pass / drop lists of item names, wildcards (* ? |) or the keywords above (crystals, currency ...).
--   Lot wins over pass/drop when an item is in both. Lists in settings.xml (per character) are applied as well.
-------------------------------------------------------------------------------------------------------------------

PROFILES_FILE = windower.addon_path .. 'profiles.lua'
profiles = {}
profiles_ok = false
profiles_backed_up = false

local keyword_names = S{'seals', 'currency', 'geodes', 'avatarites', 'crystals', 'detritus', 'heroism', 'moldy', 'dynad', 'papers'}

local function empty_profile()
    return {lot = {}, pass = {}, drop = {}}
end

local function default_profiles()
    return {
        global = {lot = {}, pass = {}, drop = {'2Leaf Mandra Bud'}},
        dynamis = {lot = {'currency'}, pass = {}, drop = {}},
    }
end

local function normalize_profiles(raw)
    local out = {}
    for name, p in pairs(raw) do
        if type(name) == 'string' and type(p) == 'table' then
            local q = empty_profile()
            for _, a in ipairs(actions) do
                if type(p[a]) == 'table' then
                    for _, e in ipairs(p[a]) do
                        if type(e) == 'string' and e ~= '' then
                            q[a][#q[a] + 1] = e
                        end
                    end
                end
            end
            out[name:lower()] = q
        end
    end
    if not out.global then
        out.global = empty_profile()
    end
    return out
end

local function serialize_profiles(profs)
    local names = {}
    for name in pairs(profs) do
        names[#names + 1] = name
    end
    table.sort(names, function(a, b)
        if a == 'global' or b == 'global' then
            return a == 'global' and b ~= 'global'
        end
        return a < b
    end)

    local out = {
        '-- Treasury profiles. Edit in game with //tr lot|pass|drop add|remove global|profile <name> <item>, or by hand.',
        '-- Entries are item names, wildcards (* ? |) or keywords (crystals, currency, seals, geodes, avatarites, detritus,',
        '-- heroism, moldy, dynad, papers). "global" is always applied; //tr load <name> adds one more profile on top.',
        '-- Note: the in-game commands rewrite this file (comments are not kept); the previous version is saved as profiles.lua.bak.',
        'return {',
    }
    for _, name in ipairs(names) do
        out[#out + 1] = '    [%q] = {':format(name)
        for _, a in ipairs(actions) do
            local list = profs[name][a]
            table.sort(list, function(x, y) return x:lower() < y:lower() end)
            if #list == 0 then
                out[#out + 1] = '        %s = {},':format(a)
            else
                out[#out + 1] = '        %s = {':format(a)
                for _, e in ipairs(list) do
                    out[#out + 1] = '            %q,':format(e)
                end
                out[#out + 1] = '        },'
            end
        end
        out[#out + 1] = '    },'
    end
    out[#out + 1] = '}'
    return table.concat(out, '\n') .. '\n'
end

local function read_profile_file()
    local f, err = loadfile(PROFILES_FILE)
    if not f then
        return nil, err
    end
    local ok, t = pcall(f)
    if not ok or type(t) ~= 'table' then
        return nil, ok and 'file does not return a table' or tostring(t)
    end
    return t
end

local function save_profiles()
    if not profiles_ok then
        error('profiles.lua could not be read, not overwriting it.')
        return false
    end
    if not profiles_backed_up then
        local old = io.open(PROFILES_FILE, 'rb')
        if old then
            local content = old:read('*a')
            old:close()
            local bak = io.open(PROFILES_FILE .. '.bak', 'wb')
            if bak then
                bak:write(content)
                bak:close()
            end
        end
        profiles_backed_up = true
    end
    local f = io.open(PROFILES_FILE, 'wb')
    if not f then
        error('Could not write ' .. PROFILES_FILE)
        return false
    end
    f:write(serialize_profiles(profiles))
    f:close()
    return true
end

-- (Re)reads profiles.lua. Creates it with defaults when it does not exist.
-- A file that exists but cannot be read is never overwritten.
function load_profiles()
    local probe = io.open(PROFILES_FILE, 'rb')
    if not probe then
        profiles = default_profiles()
        profiles_ok = true
        if save_profiles() then
            log('Created profiles.lua with a global and a dynamis profile.')
        end
        return true
    end
    probe:close()

    local raw, err = read_profile_file()
    if not raw then
        profiles_ok = false
        error('profiles.lua: ' .. tostring(err))
        return false
    end
    profiles = normalize_profiles(raw)
    profiles_ok = true
    return true
end

-- Item ids for one profile entry (an exact name is looked up directly, anything else goes through find_id).
local function entry_ids(entry)
    local key = entry:lower()
    if all_ids[key] and not keyword_names:contains(key) then
        return all_ids[key]
    end
    return find_id(key)
end

function rebuild_extra()
    extra = {pass = S{}, lot = S{}, drop = S{}}
    local names = {'global'}
    if active_profile then
        names[2] = active_profile
    end
    for _, pname in ipairs(names) do
        local p = profiles[pname]
        if p then
            for _, a in ipairs(actions) do
                for _, e in ipairs(p[a]) do
                    local ids = entry_ids(e)
                    if ids:empty() then
                        warning('Profile "%s": item "%s" not found in %s list.':format(pname, e, a))
                    else
                        extra[a] = extra[a] + ids
                    end
                end
            end
        end
    end
    rebuild_code()
end

function echo_profile()
    if active_profile then
        log('Profile: %s (global profile also applied)':format(active_profile))
    else
        log('Profile: none (global profile only)')
    end
    if ui then ui.refresh() end
end

local function valid_profile_name(name)
    return name and name:match('^[%w_%-]+$') ~= nil
end

-- //tr lot|pass|drop add|remove global|profile <pname> <item>
function profile_edit(pname, action, op, name)
    if not load_profiles() then
        return
    end
    local p = profiles[pname]
    if not p then
        error('No profile named "%s". Create it with //tr profile new %s':format(pname, pname))
        return
    end
    local list = p[action:lower()]
    local key = name:lower()
    local special = keyword_names:contains(key) or key:find('[%*%?|]') ~= nil

    -- What gets stored: keywords and wildcards as typed, everything else as the real item names.
    local entries = {}
    if key == 'pool' then
        for id in pool_ids():it() do
            entries[#entries + 1] = res.items[id].name
        end
    elseif special then
        entries[1] = key
    else
        local ids = find_id(key)
        if ids:empty() then
            error('No items found that match: %s':format(name))
            return
        end
        for id in ids:it() do
            entries[#entries + 1] = res.items[id].name
        end
    end
    if #entries == 0 then
        error('Nothing to %s.':format(op))
        return
    end

    local present = {}
    for i, e in ipairs(list) do
        present[e:lower()] = i
    end

    local changed = {}
    if op == 'add' then
        for _, e in ipairs(entries) do
            if not present[e:lower()] then
                list[#list + 1] = e
                present[e:lower()] = #list
                changed[#changed + 1] = e
            end
        end
    else
        local kill = {}
        for _, e in ipairs(entries) do
            kill[e:lower()] = true
        end
        local kept = {}
        for _, e in ipairs(list) do
            if kill[e:lower()] then
                changed[#changed + 1] = e
            else
                kept[#kept + 1] = e
            end
        end
        p[action:lower()] = kept
    end

    if #changed == 0 then
        log('Nothing changed in the %s list of "%s" (%s).':format(action:lower(), pname, op == 'add' and 'already there' or 'not in the list'))
        return
    end
    if not save_profiles() then
        return
    end
    log('%s %s list of "%s": %s':format(op == 'add' and 'Added to' or 'Removed from', action:lower(), pname, table.concat(changed, ', ')))
    if pname == 'global' or pname == active_profile then
        rebuild_extra()
        force_check()
    end
end

-- ---- Protected items (protected.lua) ----
-- Items that the window will never add to a drop list, for every profile and character. Locked/unlocked with the [!] button.
PROTECTED_FILE = windower.addon_path .. 'protected.lua'
protected = {}      -- lower-case item name -> real name

function load_protected()
    protected = {}
    local f = loadfile(PROTECTED_FILE)
    if not f then
        return
    end
    local ok, t = pcall(f)
    if ok and type(t) == 'table' then
        for _, name in ipairs(t) do
            if type(name) == 'string' then
                protected[name:lower()] = name
            end
        end
    end
end

local function save_protected()
    local names = {}
    for _, name in pairs(protected) do
        names[#names + 1] = name
    end
    table.sort(names, function(a, b) return a:lower() < b:lower() end)
    local f = io.open(PROTECTED_FILE, 'wb')
    if not f then
        error('Could not write ' .. PROTECTED_FILE)
        return false
    end
    f:write('-- Items that can never be added to a drop list from the Treasury window. Edit in game with the [!] button.\nreturn {\n')
    for _, name in ipairs(names) do
        f:write(string.format('    %q,\n', name))
    end
    f:write('}\n')
    f:close()
    return true
end

-- Always protected, cannot be unlocked: Linkpearls and Pearlsacks.
builtin_protected = {linkpearl = true, pearlsack = true}

function is_protected(name)
    local key = name:lower()
    return builtin_protected[key] == true or protected[key] ~= nil
end

function protect_toggle(name)
    local key = name:lower()
    if builtin_protected[key] then
        log('%s is always protected (it can never be dropped by Treasury).':format(name))
        return true
    end
    if protected[key] then
        protected[key] = nil
        log('Unprotected: %s':format(name))
    else
        protected[key] = name
        log('Protected (cannot be added to a drop list from the window): %s':format(name))
    end
    return save_protected()
end

-- One click in the window: toggles an exact item name in one group of a profile. Adding it to a group takes it out of
-- the profile's other groups (an item cannot be lotted and dropped at once).
function profile_toggle(pname, action, name)
    if not load_profiles() then
        return false
    end
    local p = profiles[pname]
    if not p then
        error('No profile named "%s".':format(pname))
        return false
    end
    local key = name:lower()
    local list = p[action]
    local at
    for i, e in ipairs(list) do
        if e:lower() == key then
            at = i
            break
        end
    end
    local moved
    if action == 'drop' and not at and is_protected(name) then
        warning('%s is protected and cannot be added to a drop list. Unlock it with the [!] button first.':format(name))
        return false
    end
    if at then
        table.remove(list, at)
    else
        for _, a in ipairs(actions) do
            if a ~= action then
                for i, e in ipairs(p[a]) do
                    if e:lower() == key then
                        table.remove(p[a], i)
                        moved = a
                        break
                    end
                end
            end
        end
        list[#list + 1] = name
    end
    if not save_profiles() then
        return false
    end
    if at then
        log('Removed from %s list of "%s": %s':format(action, pname, name))
    elseif moved then
        log('Moved from %s to %s list of "%s": %s':format(moved, action, pname, name))
    else
        log('Added to %s list of "%s": %s':format(action, pname, name))
    end
    if pname == 'global' or pname == active_profile then
        rebuild_extra()
        force_check()
    end
    return true
end

function profile_command(sub, name)
    if sub == 'list' or sub == nil then
        if not load_profiles() then
            return
        end
        if name then
            local p = profiles[name]
            if not p then
                error('No profile named "%s".':format(name))
                return
            end
            log('Profile %s:':format(name))
            for _, a in ipairs(actions) do
                log('    %s: %s':format(a, #p[a] > 0 and table.concat(p[a], ', ') or '-'))
            end
        else
            local names = {}
            for pname in pairs(profiles) do
                names[#names + 1] = pname
            end
            table.sort(names)
            log('Profiles (load one with //tr load <name>):')
            for _, pname in ipairs(names) do
                local p = profiles[pname]
                log('    %s%s - %d lot, %d pass, %d drop':format(pname, pname == active_profile and ' [loaded]' or (pname == 'global' and ' [always on]' or ''), #p.lot, #p.pass, #p.drop))
            end
        end

    elseif sub == 'new' then
        if not valid_profile_name(name) then
            error('Profile names may only contain letters, numbers, _ and -.')
            return
        end
        if not load_profiles() then
            return
        end
        if profiles[name] then
            error('Profile "%s" already exists.':format(name))
            return
        end
        profiles[name] = empty_profile()
        if save_profiles() then
            log('Created profile "%s".':format(name))
        end

    elseif sub == 'delete' then
        if not name or not load_profiles() then
            return
        end
        if name == 'global' then
            error('The global profile cannot be deleted (clear its lists instead).')
            return
        end
        if not profiles[name] then
            error('No profile named "%s".':format(name))
            return
        end
        profiles[name] = nil
        if save_profiles() then
            log('Deleted profile "%s".':format(name))
        end
        if active_profile == name then
            active_profile = nil
            rebuild_extra()
            echo_profile()
        end

    else
        error('//tr profile list [name] | new <name> | delete <name>')
    end
end

function pool_ids()
    return S(T(windower.ffxi.get_items('treasure')):map(table.get-{'item_id'}))
end

stack = function()
    local wait_time = 0

    return function()
        if os.clock() - last_stack_time > 2 then
            packets.inject(packets.new('outgoing', 0x03A))
            last_stack_time = os.clock()
            wait_time = 0
        elseif os.clock() - last_stack_time > wait_time then
            wait_time = wait_time + 0.45
            stack:schedule(0.5)
        end
    end:cond(function()
        return settings.AutoStack
    end)
end()

stack_ids = S{0x01F, 0x020}
last_stack_time = 0
windower.register_event('incoming chunk', function(id, data)
    if id == 0x0D2 then
        local treasure = packets.parse('incoming', data)
        check(treasure.Index, treasure.Item)

    elseif stack_ids:contains(id) then
        local chunk = packets.parse('incoming', data)

        -- Ignore items in other bags
        if chunk.Bag ~= inventory_id then
            return
        end

        if id == 0x020 and settings.AutoDrop and code.drop:contains(chunk.Item) and chunk.Status == 0 then
            drop(chunk.Item, chunk.Index, chunk.Count)
        else
            -- Don't need to stack in the other case, as a new inventory packet will come in after the drop anyway
            stack()
        end
    end
end)

windower.register_event('load', function()
    load_protected()
    if load_profiles() then
        rebuild_extra()
    end
    if windower.ffxi.get_info().logged_in then
        force_check()
    end
end)

-- Say which profile is in effect after zoning and after a job change.
windower.register_event('zone change', echo_profile)
windower.register_event('job change', echo_profile)

-- ---- Window (//tr ui) ----
-- Main panel: name, version and loaded profile in the title, one button per profile (loaded one in green).
-- Clicking a profile opens a scrollable dialog listing its lot / pass / drop entries.
ui = nil
do
    local ok, mod = pcall(require, 'tr_ui')
    if ok then
        ui = mod
        ui.init({
            settings = settings,
            version = _addon.version,
            profiles = function() return profiles or {} end,
            active = function() return active_profile end,
            load = function(name)
                if not load_profiles() or not profiles[name] then return false end
                active_profile = name
                rebuild_extra()
                force_check()
                echo_profile()
                return true
            end,
            unload = function()
                active_profile = nil
                if load_profiles() then rebuild_extra() end
                force_check()
                echo_profile()
            end,
            inventory = function()
                local bag = windower.ffxi.get_items(0)
                if type(bag) ~= 'table' then
                    bag = windower.ffxi.get_items('inventory')
                end
                local sums, out = {}, {}
                if type(bag) == 'table' then
                    for i = 1, (bag.max or 80) do
                        local slot = bag[i]
                        if slot and slot.id and slot.id > 0 and slot.id ~= 65535 and res.items[slot.id] then
                            local name = res.items[slot.id].name
                            if builtin_protected[name:lower()] then
                                name = nil   -- Linkpearls and Pearlsacks are left out of the inventory window entirely
                            end
                            if name then
                                if not sums[name] then
                                    sums[name] = {name = name, count = 0}
                                    out[#out + 1] = sums[name]
                                end
                                sums[name].count = sums[name].count + (slot.count or 1)
                            end
                        end
                    end
                end
                table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
                if ui then ui.log('inventory read: bag=%s max=%s items=%d':format(type(bag), type(bag) == 'table' and tostring(bag.max) or '-', #out)) end
                return out
            end,
            say = function(msg)
                warning(msg)
            end,
            protected = function(name)
                return is_protected(name)
            end,
            protect = function(name)
                return protect_toggle(name)
            end,
            create = function(name)
                if not valid_profile_name(name) then
                    return false, 'Use letters, numbers, _ and -'
                end
                if not load_profiles() then return false, 'Could not read profiles.lua' end
                if profiles[name] then return false, '"' .. name .. '" already exists' end
                profiles[name] = empty_profile()
                if not save_profiles() then return false, 'Could not save profiles.lua' end
                log('Created profile "%s".':format(name))
                return true
            end,
            toggle = function(pname, group, name)
                return profile_toggle(pname, group, name)
            end,
            reload = function()
                if load_profiles() then
                    if active_profile and not profiles[active_profile] then active_profile = nil end
                    rebuild_extra()
                    force_check()
                end
            end,
        })
    else
        windower.add_to_chat(123, 'Treasury: the window is unavailable (' .. tostring(mod) .. ')')
    end
end

-- Item changes (add / remove / move / update of an inventory slot): keep the inventory list in step.
inventory_packets = S{0x01D, 0x01E, 0x01F, 0x020}
windower.register_event('incoming chunk', function(id)
    if ui and inventory_packets:contains(id) then
        ui.inventory_changed()
    end
end)

windower.register_event('prerender', function()
    if ui then ui.tick() end
end)

-- Every mouse event on the windows is swallowed (press, release, right/middle buttons and the wheel), so nothing
-- reaches the game: a press that is swallowed sets a flag so its release is swallowed too, even when the click closed the window.
local swallow = {}
windower.register_event('mouse', function(mtype, x, y, delta, blocked)
    if not ui then return end
    if mtype == 0 then
        if ui.is_open() and ui.drag(x, y) then return true end
        return
    end
    local over = ui.is_open() and ui.contains(x, y)
    if mtype == 1 then
        if blocked then return end
        if ui.is_open() and ui.click(x, y) then
            swallow[1] = true
            return true
        end
    elseif mtype == 2 then
        if ui.is_open() and ui.release() then
            config.save(settings)
            swallow[1] = nil
            return true
        end
        if swallow[1] then
            swallow[1] = nil
            return true
        end
    elseif mtype == 3 or mtype == 5 then
        if over and not blocked then
            swallow[mtype] = true
            return true
        end
    elseif mtype == 4 or mtype == 6 then
        local d = mtype - 1
        if swallow[d] then
            swallow[d] = nil
            return true
        end
    elseif mtype == 10 then                                 -- mouse wheel
        if ui.is_open() and ui.wheel(x, y, delta) then return true end
        if over and not blocked then return true end
    elseif mtype >= 7 and mtype <= 9 then                   -- extra mouse buttons
        if over and not blocked then return true end
    end
end)

-- While a new profile name is being typed in the window, keys go to it and not to the game.
windower.register_event('keyboard', function(dik, down, flags, blocked)
    if ui and ui.key and not blocked and ui.key(dik, down) then return true end
end)

windower.register_event('unload', function()
    if ui then ui.destroy() end
end)

windower.register_event('addon command', function(command1, command2, ...)
    local args = L{...}
    command1 = command1 and command1:lower() or 'help'
    command2 = command2 and command2:lower() or nil

    -- For lot|pass|drop add|remove: nil = this character's list in settings.xml, otherwise the profile that gets edited
    local target = nil
    if lotpassdrop_commands:containskey(command1) then
        if args[1] == 'global' then
            target = 'global'
            args:remove(1)
        elseif args[1] == 'profile' then
            target = args[2] and args[2]:lower() or false
            args:remove(1)
            args:remove(1)
            if not target then
                error('Please give a profile name: //tr %s %s profile <name> <item>':format(command1, command2 or ''))
                return
            end
        end
    end

    local name = args:concat(' ')
    if lotpassdrop_commands:containskey(command1) then
        command1 = lotpassdrop_commands[command1]

        if addremove_commands:containskey(command2) then
            command2 = addremove_commands[command2]

            if target then
                profile_edit(target, command1, command2, name)
                return
            end

            local ids = find_id(name)
            if ids:empty() then
                error('No items found that match: %s':format(name))
                return
            end
            lotpassdrop(command1, command2, ids)

        elseif command2 == 'clear' then
            base[command1:lower()]:clear()
            rebuild_code()
            settings[command1]:clear()
            config.save(settings)

        elseif command2 == 'list' then
            log(command1 .. ':')
            for item in settings[command1]:it() do
                log('    ' .. item)
            end

        end

    elseif command1 == 'done' then
        local lots     = windower.ffxi.get_party().p0.lots
        local treasure = windower.ffxi.get_items('treasure')
        for idx=MIN_TREASURE_SLOT_INDEX, MAX_TREASURE_SLOT_INDEX do
            -- Pass if we haven't lotted or passed.
            if treasure[idx] and lots[idx] == nil then
                windower.ffxi.pass_item(idx)
            end
        end

    elseif command1 == 'passall' then
        local lots     = windower.ffxi.get_party().p0.lots
        local treasure = windower.ffxi.get_items('treasure')
        for idx=MIN_TREASURE_SLOT_INDEX, MAX_TREASURE_SLOT_INDEX do
            -- Pass if we haven't passed (will pass if lotted).
            if treasure[idx] and (lots[idx] == nil or type(lots[idx]) == 'number') then
                windower.ffxi.pass_item(idx)
            end
        end

    elseif command1 == 'lotall' then
        local lots     = windower.ffxi.get_party().p0.lots
        local treasure = windower.ffxi.get_items('treasure')
        for idx=MIN_TREASURE_SLOT_INDEX, MAX_TREASURE_SLOT_INDEX do
            -- Lot if we haven't lotted or passed.
            if treasure[idx] and lots[idx] == nil then
                windower.ffxi.lot_item(idx)
            end
        end

    elseif command1 == 'load' then
        if not load_profiles() then
            return
        end
        if not command2 then
            profile_command('list')
            return
        end
        if command2 == 'global' then
            log('The global profile is always on.')
            return
        end
        if not profiles[command2] then
            error('No profile named "%s". //tr profile list shows the available ones.':format(command2))
            return
        end
        active_profile = command2
        rebuild_extra()
        force_check()
        echo_profile()

    elseif command1 == 'unload' then
        active_profile = nil
        if load_profiles() then
            rebuild_extra()
        end
        force_check()
        echo_profile()

    elseif command1 == 'profile' or command1 == 'profiles' then
        profile_command(command1 == 'profiles' and 'list' or command2, args[1] and args[1]:lower())

    elseif command1 == 'clearall' then
        base.pass:clear()
        base.lot:clear()
        base.drop:clear()
        rebuild_code()
        settings.Pass:clear()
        settings.Lot:clear()
        settings.Drop:clear()
        config.save(settings)

    elseif command1 == 'autodrop' then
        if command2 then
            settings.AutoDrop = bool_values[command2:lower()]
        else
            settings.AutoDrop = not settings.AutoDrop
        end

        config.save(settings)
        log('AutoDrop %s':format(settings.AutoDrop and 'enabled' or 'disabled'))

    elseif command1 == 'autostack' then
        if command2 then
            settings.AutoStack = bool_values[command2:lower()]
        else
            settings.AutoStack = not settings.AutoStack
        end

        config.save(settings)
        log('AutoStack %s':format(settings.AutoStack and 'enabled' or 'disabled'))

    elseif command1 == 'delay' then
        if not (command2 and tonumber(command2)) then
            error('Please specify a value in seconds for the new delay')
            return
        end

        settings.Delay = tonumber(command2)
        config.save(settings)
        log('Delay set to %f seconds':format(settings.Delay))

    elseif command1 == 'verbose' then
        if command2 then
            settings.Verbose = bool_values[command2:lower()]
        else
            settings.Verbose = not settings.Verbose
        end

        config.save(settings)
        log('Verbose output %s':format(settings.Verbose and 'enabled' or 'disabled'))

    elseif command1 == 'save' then
        config.save(settings, 'all')

    elseif command1 == 'help' then
        print('%s v%s':format(_addon.name, _addon.version))
        print('    \\cs(255,255,255)lot|pass|drop add|remove [global|profile <p>] <name>\\cr - Adds or removes all items matching <name> to the specified list (this character, the global profile, or a profile)')
        print('    \\cs(255,255,255)load <profile>\\cr / \\cs(255,255,255)unload\\cr - Loads a profile on top of the global profile / unloads it')
        print('    \\cs(255,255,255)profile list [name]|new <name>|delete <name>\\cr - Manages profiles (profiles.lua)')
        print('    \\cs(255,255,255)lot|pass|drop clear\\cr - Clears the specified list for the current character')
        print('    \\cs(255,255,255)lot|pass list\\cr - Lists all items on the specified list for the current character')
        print('    \\cs(255,255,255)lotall|passall\\cr - Lots/Passes all items currently in the pool')
        print('    \\cs(255,255,255)done\\cr - Passes all items currently in the pool that have not been lotted on by the current character')
        print('    \\cs(255,255,255)ui\\cr - Opens/closes the window (profiles as buttons, items of the selected profile in a dialog)')
        print('    \\cs(255,255,255)clearall\\cr - Removes lotting/passing/dropping settings for this character')
        print('    \\cs(255,255,255)autodrop [on|off]\\cr - Enables/disables (or toggles) the auto-drop setting')
        print('    \\cs(255,255,255)verbose [on|off]\\cr - Enables/disables (or toggles) the verbose setting')
        print('    \\cs(255,255,255)autostack [on|off]\\cr - Enables/disables (or toggles) the autostack feature')
        print('    \\cs(255,255,255)delay <value>\\cr - Allows you to change the delay of actions (default: 0)')

    end
end)

-- Runs after the main command handler: opens/closes the window and keeps it in step with any profile change.
windower.register_event('addon command', function(command1)
    command1 = command1 and command1:lower() or ''
    if not ui then return end
    if command1 == 'ui' or command1 == 'gui' then
        ui.toggle()
    else
        ui.refresh()
    end
end)

--[[
Copyright © 2014-2018, Windower
All rights reserved.

Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.
    * Neither the name of Windower nor the names of its contributors may be used to endorse or promote products derived from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL Windower BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
]]
