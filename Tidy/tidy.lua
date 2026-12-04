--[[
Tidy - Windower 4 addon
Consolidates split stacks of stackable items by moving them from other bags into
Inventory, where the game merges them into the existing stack.

Usage (in game):
    //tidy                      all bags (except Inventory)
    //tidy safe,satchel,sack    only the listed bags (comma separated)
    //tidy dry [bags]           preview only, moves nothing
    //tidy stop                 abort a run in progress
    //tidy bags                 list valid bag names
    //tidy dupes [gear|stackable] [name]
                                list items held by 2+ characters (reads findAll's saved data)
    //tidy gearcheck [here] [name]
                                gear (armor/weapons) on 2+ characters or in several copies;
                                "here" limits it to gear the current character carries
    //tidy exclude <item name>   hide an item from dupes / gearcheck / the box (saved in settings.xml)
    //tidy exclude               list the excluded items
    //tidy exclude remove <name> | clear      (//tidy unexclude <name> also works)
    //tidy box [on|off|gear|dupes|here|refresh|page <n|next|prev>|lines <n>|pos <x> <y>]
                                on-screen, paginated report box (see below)
    //tidy home [on|off]       toggle home-bag mode (see below); off = //tidy pulls split stacks into Inventory
    //tidy sort [bags]          have the game stack/sort the bags (default: all bags, Inventory included)
    //tidy sort dry [bags]      show which bags would be sorted
    //tidy auto [off|mog|all]   re-sort a bag about 1 s after items stop moving in it (mog = storage bags, see below)
    //tidy sortkey <key|off>    bind a key to //tidy sort (Windower key syntax, e.g. !s = Alt+S)
    //tidy xbag <bags>          never touch these bags (comma separated; saved in settings.xml)
    //tidy xbag                 list the excluded bags
    //tidy xbag remove <bags> | clear      (//tidy bagexclude does the same)
    //tidy debug                toggle debug logging to tidy_debug.log
    //tidy help

What counts as "duplicate" (consolidation):
    A stackable item (stack size > 1) that has an unfull stack in a selected bag AND
    either another unfull stack in a selected bag, or an unfull stack already in
    Inventory. Full stacks are never moved (nothing to gain). Equipped / bazaar items
    are never moved.

Space protection (Inventory is the destination):
    * Live re-check of Inventory free slots before EVERY move.
    * A move needing a new slot is skipped unless RESERVE_SLOTS slots would stay free.
    * A move that fully fits into an existing partial stack needs no slot and is allowed.
    * Skipped-for-space items are listed in the summary.

Cross-character duplicates (//tidy dupes):
    Windower can only read the bags of the character you are logged in as, so this reads the
    per-character files the findAll addon saves (addons/findAll/data/<Name>.lua). Those hold one
    total per item per bag (no stack split), and each file is only as fresh as that character's
    last findAll update (log in / zone / inventory change with findAll loaded).
    An item is listed when 2 or more characters hold it. gil, key items, storage slips and the
    temporary / recycle bags are ignored. Report only: nothing is moved.

//tidy gearcheck:
    Same data, but only armor and weapons. The character you are logged in as is read live from the game, so gear
    you just picked up is included before findAll has saved it. Lists gear on 2+ characters, then gear with several
    copies on one character. Full list goes to tidy_gearcheck.txt.

Home-bag mode (//tidy home on):
    Instead of pulling split stacks into Inventory, //tidy works inside the storage bags and never touches Inventory:
      1. every selected bag is sorted first, so stacks that can merge inside one bag do;
      2. for each stackable item that still has 2+ unfull stacks across the selected bags, the bag holding the
         largest total of that item becomes its "home" (ties: the bag that already has an unfull stack of it, then
         the lower bag id), and the unfull stacks in the other bags are moved straight into the home bag
         (windower.ffxi.move_item, bag to bag);
      3. the home bags are sorted again so the moved items merge.
    A move that needs a new slot is skipped if the home bag has none free. Excluded bags (//tidy xbag) are left
    out, so they are neither a source nor a home. Mog House bags are only used inside the Mog House.
    //tidy home off goes back to the original behaviour. //tidy dry shows the plan in either mode.

Sorting (//tidy sort):
    Asks the game to sort each selected bag (outgoing packet 0x3A, the same as the Sort button)
    in the item menu. Nothing is moved between bags. Mog House bags (safe, safe2, storage, locker) are only done
    inside the Mog House, and locked/unavailable bags are skipped. After each bag Tidy re-reads it and reports
    how many slots it freed.

Auto sort (//tidy auto):
    Watches the game's item packets. When items move in or out of a bag, Tidy waits until nothing has changed
    in it for AUTO_SORT_DELAY (1 s), then sorts that bag. Modes: off (default), mog (the storage bags: safe, safe2,
    storage, locker, satchel, sack, case), all (any bag, wardrobes and Inventory included). Excluded bags (//tidy xbag) are never auto-sorted. Tidy ignores
    the item packets caused by its own sorting and by //tidy consolidation, so it cannot loop. A chat line is only
    printed when a sort actually freed slots. The mode is saved for all characters.
    //tidy sortkey <key> binds a key to //tidy sort (Windower key syntax: ^ = Ctrl, ! = Alt, @ = Win, ~ = Shift).

Bag exclusion (//tidy xbag):
    Excluded bags are left alone by //tidy and //tidy sort: nothing is moved out of them, and they are skipped
    by "all" and "wardrobes". Naming an excluded bag outright (//tidy safe, //tidy sort safe) still works, so a
    one-off run does not need the list edited. The list is stored in data/settings.xml and is shared by every
    character. Excluding Inventory only affects //tidy sort; for consolidation Inventory is always the destination.

Exclusion list (//tidy exclude):
    Items on the list are left out of //tidy dupes, //tidy gearcheck and the on-screen box (chat and the .txt
    files). Add 'showall' to dupes / gearcheck to see them anyway. The list is stored as item ids in
    data/settings.xml, and is shared by every character.

On-screen box (//tidy box):
    A persistent, paginated box showing the gearcheck report (or the dupes report: //tidy box dupes). Its
    position, on/off state, mode and page size are saved for ALL characters, so it comes back where you left it
    on every login. It refreshes shortly after login / zoning and on //tidy box refresh.
    Mouse: left-click = next page, right-click = previous page, mouse wheel = pages, left-drag = move.
    Click the "(exc)" in front of an item to add it to the exclusion list.
]]

_addon.name     = 'Tidy'
_addon.author   = 'Aryden of Bismarck'
_addon.version  = '0.9.3'
_addon.commands = {'tidy'}

local res    = require('resources')
local config = require('config')
local texts  = require('texts')
local packets = require('packets')

------------------------------------------------------------------------
-- Tunables
------------------------------------------------------------------------
local RESERVE_SLOTS  = 1     -- Inventory slots that must remain free after a move
local MOVE_DELAY     = 0.6   -- seconds between moves
local AUTO_SORT_DELAY = 1.0  -- seconds without item changes in a bag before it is auto-sorted
local AUTO_IGNORE_AFTER = 3   -- seconds after our own sort during which item packets are ignored
local VERIFY_TIMEOUT = 4     -- seconds to wait for the server to confirm a move
local MAX_BAG_FAILS  = 3     -- unconfirmed moves before a bag is abandoned
local debug_enabled  = true  -- writes tidy_debug.log in the addon folder
local DUPES_CHAT_LINES = 25  -- //tidy dupes prints this many lines in chat; the full list goes to tidy_dupes.txt

------------------------------------------------------------------------
-- Bag definitions (mog = only reachable inside the Mog House)
------------------------------------------------------------------------
local BAGS = {
    {id = 0,  name = 'inventory'},
    {id = 1,  name = 'safe',      mog = true},
    {id = 2,  name = 'storage',   mog = true},
    {id = 4,  name = 'locker',    mog = true},
    {id = 5,  name = 'satchel'},
    {id = 6,  name = 'sack'},
    {id = 7,  name = 'case'},
    {id = 8,  name = 'wardrobe'},
    {id = 9,  name = 'safe2',     mog = true},
    {id = 10, name = 'wardrobe2'},
    {id = 11, name = 'wardrobe3'},
    {id = 12, name = 'wardrobe4'},
    {id = 13, name = 'wardrobe5'},
    {id = 14, name = 'wardrobe6'},
    {id = 15, name = 'wardrobe7'},
    {id = 16, name = 'wardrobe8'},
}

local BAG_BY_NAME = {}
for _, b in ipairs(BAGS) do BAG_BY_NAME[b.name] = b end
local INV = BAG_BY_NAME.inventory

local ALIASES = {
    inv = 'inventory', bag = 'inventory',
    safe1 = 'safe', mogsafe = 'safe', mogsafe2 = 'safe2',
    wardrobe1 = 'wardrobe',
}

------------------------------------------------------------------------
-- State
------------------------------------------------------------------------
local running        = false
local stop_requested = false

-- Item packets caused by Tidy's own moves/sorts must not trigger the auto sort.
local ignore_item_packets_until = 0
local function note_own_sort()
    ignore_item_packets_until = os.clock() + AUTO_IGNORE_AFTER
end

------------------------------------------------------------------------
-- Output helpers
------------------------------------------------------------------------
local function dlog(msg)
    if not debug_enabled then return end
    local f = io.open(windower.addon_path .. 'tidy_debug.log', 'a')
    if f then
        f:write(os.date('%Y-%m-%d %H:%M:%S ') .. msg .. '\n')
        f:close()
    end
end

local function say(msg)
    windower.add_to_chat(207, '[Tidy] ' .. msg)
    dlog(msg)
end

------------------------------------------------------------------------
-- Settings (data/settings.xml) and the exclusion list
------------------------------------------------------------------------
-- Everything is saved with config.save(settings, 'all') so it is shared by every character.
local defaults = {
    pos     = {x = 300, y = 200},
    visible = true,
    mode    = 'gear',    -- what the box shows: 'gear' (gearcheck) or 'dupes'
    here    = false,     -- box shows only gear the current character carries
    lines   = 18,        -- lines per page in the box
    exclude = '',        -- comma separated item ids hidden from the reports
    exclude_bags = '',   -- comma separated bag names Tidy never touches
    auto = 'off',        -- auto sort: 'off', 'mog' (Mog House bags only) or 'all'
    sort_key = '',       -- Windower key bound to //tidy sort ('' = none)
    home = false,        -- home-bag mode for //tidy: sort first, then merge split stacks into the bag holding the most
}
local settings = config.load(defaults)

local function truthy(v) return v == true or v == 'true' end
local function save_settings() config.save(settings, 'all') end

local function excluded_ids()
    local set = {}
    for id in tostring(settings.exclude or ''):gmatch('%d+') do set[tonumber(id)] = true end
    return set
end

local function save_excluded(set)
    local ids = {}
    for id in pairs(set) do ids[#ids + 1] = id end
    table.sort(ids)
    local strs = {}
    for _, id in ipairs(ids) do strs[#strs + 1] = tostring(id) end
    settings.exclude = table.concat(strs, ',')
    save_settings()
end

-- Bags Tidy must leave alone (set of bag names).
local function excluded_bag_set()
    local set = {}
    for name in tostring(settings.exclude_bags or ''):gmatch('[%w]+') do
        if BAG_BY_NAME[name] then set[name] = true end
    end
    return set
end

-- Excluded bag names in bag order, as a list.
local function excluded_bag_list()
    local set, out = excluded_bag_set(), {}
    for _, b in ipairs(BAGS) do
        if set[b.name] then out[#out + 1] = b.name end
    end
    return out
end

local function save_excluded_bags(set)
    local out = {}
    for _, b in ipairs(BAGS) do
        if set[b.name] then out[#out + 1] = b.name end
    end
    settings.exclude_bags = table.concat(out, ',')
    save_settings()
end

local function item_label(id)
    local info = res.items[id]
    return info and (info.enl or info.en) or ('item ' .. id)
end

-- Item name -> ids. Exact (full or short log name) match wins; otherwise a text match is accepted only when it
-- is all one item name. Returns ids, or nil + a list of candidate names.
local function find_item_ids(text)
    local want = (text:lower():gsub('^%s+', ''):gsub('%s+$', ''))
    if want == '' then return nil, {} end
    local exact, partial, pnames = {}, {}, {}
    for id, info in pairs(res.items) do
        local a = info.enl and info.enl:lower()
        local b = info.en and info.en:lower()
        if a == want or b == want then
            exact[#exact + 1] = id
        elseif (a and a:find(want, 1, true)) or (b and b:find(want, 1, true)) then
            partial[#partial + 1] = id
            local nm = a or b
            if nm:sub(1, 1) ~= '?' then pnames[nm] = true end   -- skip unreleased '???' placeholders
        end
    end
    if #exact > 0 then return exact end
    local n, only = 0, nil
    for nm in pairs(pnames) do n = n + 1; only = nm end
    if n == 1 then return partial end
    local cands = {}
    for nm in pairs(pnames) do cands[#cands + 1] = nm end
    table.sort(cands)
    return nil, cands
end

local function run_exclude(args)
    local sub = args[1] and args[1]:lower()
    if #args == 0 or sub == 'list' then
        local set, names = excluded_ids(), {}
        for id in pairs(set) do names[#names + 1] = item_label(id) end
        table.sort(names)
        if #names == 0 then
            say('Exclusion list is empty. //tidy exclude <item name> to add one.')
        else
            say(('Excluded items (%d): %s'):format(#names, table.concat(names, ', ')))
        end
        return
    end
    if sub == 'clear' and #args == 1 then
        save_excluded({})
        say('Exclusion list cleared.')
        return
    end
    local removing = false
    if sub == 'remove' or sub == 'del' or sub == 'delete' or sub == 'rm' then
        removing = true
        table.remove(args, 1)
    end
    local text = table.concat(args, ' ')
    local ids, cands = find_item_ids(text)
    if not ids then
        if #cands == 0 then
            say(('No item named "%s".'):format(text))
        else
            say(('"%s" matches %d items; be more specific:'):format(text, #cands))
            for i = 1, math.min(#cands, 8) do say('  ' .. cands[i]) end
            if #cands > 8 then say(('  ... and %d more'):format(#cands - 8)) end
        end
        return
    end
    local set, changed = excluded_ids(), 0
    for _, id in ipairs(ids) do
        if removing and set[id] then set[id] = nil; changed = changed + 1
        elseif not removing and not set[id] then set[id] = true; changed = changed + 1 end
    end
    if changed == 0 then
        say(('%s is %s.'):format(item_label(ids[1]), removing and 'not on the exclusion list' or 'already excluded'))
        return
    end
    save_excluded(set)
    say(removing and ('Removed %s from the exclusion list.'):format(item_label(ids[1]))
                  or ('Added %s to the exclusion list.'):format(item_label(ids[1])))
end

------------------------------------------------------------------------
-- Bag reading
------------------------------------------------------------------------
-- Returns {slots = {...}, max = n, count = n} or nil if the bag cannot be read.
local function scan(bag)
    local ok, items = pcall(windower.ffxi.get_items, bag.name)
    if not ok or type(items) ~= 'table' or not items.max or items.enabled == false then
        return nil
    end
    local slots = {}
    for i = 1, items.max do
        local it = items[i]
        if it and it.id and it.id ~= 0 and it.id ~= 65535 then
            local info = res.items[it.id]
            slots[#slots + 1] = {
                bag    = bag,
                slot   = i,
                id     = it.id,
                count  = it.count or 1,
                status = it.status or 0,
                stack  = info and info.stack or 1,
                name   = info and info.en or ('item ' .. it.id),
            }
        end
    end
    return {slots = slots, max = items.max, count = items.count or #slots}
end

-- Current contents of one slot, or nil if empty.
local function current_slot(bag, slot)
    local ok, items = pcall(windower.ffxi.get_items, bag.name)
    if not ok or type(items) ~= 'table' then return nil end
    local it = items[slot]
    if it and it.id and it.id ~= 0 and it.id ~= 65535 then
        return {id = it.id, count = it.count or 1}
    end
    return nil
end

-- Inventory free slots and the room left in partial stacks of `id`.
local function inventory_space(id)
    local inv = scan(INV)
    if not inv then return nil end
    local room = 0
    for _, s in ipairs(inv.slots) do
        if s.id == id and s.count < s.stack then
            room = room + (s.stack - s.count)
        end
    end
    return inv.max - inv.count, room
end

local function in_mog_house()
    local info = windower.ffxi.get_info()
    if info and info.mog_house ~= nil then return info.mog_house end
    return nil -- unknown; rely on move verification
end

------------------------------------------------------------------------
-- Argument parsing
------------------------------------------------------------------------
local function default_sources()
    local out, skip = {}, excluded_bag_set()
    for _, b in ipairs(BAGS) do
        if b ~= INV and not skip[b.name] then out[#out + 1] = b end
    end
    return out
end

-- Returns list of source bags, or nil + error message.
local function parse_bags(str)
    if not str or str:match('^%s*$') or str:lower():match('^%s*all%s*$') then
        local list = default_sources()
        if #list == 0 then
            return nil, 'Every bag is excluded. //tidy xbag to see the list, //tidy xbag clear to reset it.'
        end
        return list
    end
    local out, seen, bad, inv_only = {}, {}, {}, false
    local skip = excluded_bag_set()
    local function add(b)
        if b == INV then inv_only = true return end
        if not seen[b.name] then
            seen[b.name] = true
            out[#out + 1] = b
        end
    end
    for token in str:gmatch('[^,]+') do
        local key = (token:lower():gsub('%s+', ''))
        key = ALIASES[key] or key
        if key == 'wardrobes' then
            for _, b in ipairs(BAGS) do
                if b.name:match('^wardrobe') and not skip[b.name] then add(b) end
            end
        elseif BAG_BY_NAME[key] then
            add(BAG_BY_NAME[key])
        elseif key ~= '' then
            bad[#bad + 1] = token:gsub('%s+', '')
        end
    end
    if #bad > 0 then
        return nil, 'Unknown bag(s): ' .. table.concat(bad, ', ') .. '. Use //tidy bags for valid names.'
    end
    if #out == 0 then
        return nil, inv_only and 'Inventory is the destination; choose at least one other bag.'
                              or 'No bags selected (the wardrobes are all excluded: //tidy xbag).'
    end
    return out
end

------------------------------------------------------------------------
-- Planning
------------------------------------------------------------------------
-- Returns plan = {moves = {...}, skipped_bags = {name = reason}} or nil + error.
local function build_plan(sources)
    local inv = scan(INV)
    if not inv then return nil, 'Could not read Inventory.' end

    local partial_in_inv = {}
    for _, s in ipairs(inv.slots) do
        if s.count < s.stack then partial_in_inv[s.id] = true end
    end

    local mog = in_mog_house()
    local skipped_bags = {}
    local cand = {} -- item id -> list of movable unfull source slots

    for _, b in ipairs(sources) do
        if b.mog and mog == false then
            skipped_bags[b.name] = 'only reachable in the Mog House'
        else
            local sc = scan(b)
            if not sc then
                skipped_bags[b.name] = 'unavailable (locked or unreadable)'
            else
                for _, s in ipairs(sc.slots) do
                    if s.stack > 1 and s.count < s.stack and s.status == 0 then
                        cand[s.id] = cand[s.id] or {}
                        table.insert(cand[s.id], s)
                    end
                end
            end
        end
    end

    local moves = {}
    for id, list in pairs(cand) do
        if #list >= 2 or partial_in_inv[id] then
            for _, s in ipairs(list) do moves[#moves + 1] = s end
        end
    end
    table.sort(moves, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        if a.bag.id ~= b.bag.id then return a.bag.id < b.bag.id end
        return a.slot < b.slot
    end)

    return {moves = moves, skipped_bags = skipped_bags, inv = inv}
end

local function report_skipped_bags(skipped_bags)
    for name, why in pairs(skipped_bags) do
        say(('Skipping %s: %s.'):format(name, why))
    end
end

------------------------------------------------------------------------
-- Execution
------------------------------------------------------------------------
local function summarize_remaining_splits()
    local inv = scan(INV)
    if not inv then return end
    local partial = {}
    for _, s in ipairs(inv.slots) do
        if s.stack > 1 and s.count < s.stack then
            partial[s.id] = partial[s.id] or {name = s.name, n = 0}
            partial[s.id].n = partial[s.id].n + 1
        end
    end
    local names = {}
    for _, p in pairs(partial) do
        if p.n > 1 then names[#names + 1] = ('%s x%d'):format(p.name, p.n) end
    end
    if #names > 0 then
        table.sort(names)
        say('Split stacks still in Inventory (use the in-game Stack/Sort option): ' .. table.concat(names, ', '))
    end
end

local function execute(moves)
    local stats = {moved = 0, stacks = 0, failed = 0, nospace = {}, abandoned = {}}
    local fails = {}

    for _, m in ipairs(moves) do
        if stop_requested then break end

        if (fails[m.bag.name] or 0) >= MAX_BAG_FAILS then
            -- bag abandoned, skip silently (reported once below)
        else
            local cur = current_slot(m.bag, m.slot)
            if not cur or cur.id ~= m.id then
                dlog(('%s slot %d changed since planning, skipping'):format(m.bag.name, m.slot))
            else
                local free, room = inventory_space(m.id)
                if not free then
                    say('Cannot read Inventory; aborting.')
                    stop_requested = true
                    break
                end
                local need_slot = room < cur.count
                if need_slot and (free - 1) < RESERVE_SLOTS then
                    stats.nospace[m.name] = (stats.nospace[m.name] or 0) + cur.count
                    dlog(('NO SPACE: %s x%d from %s (free=%d room=%d reserve=%d)')
                        :format(m.name, cur.count, m.bag.name, free, room, RESERVE_SLOTS))
                else
                    dlog(('MOVE: %s x%d from %s slot %d (free=%d room=%d)')
                        :format(m.name, cur.count, m.bag.name, m.slot, free, room))
                    windower.ffxi.get_item(m.bag.id, m.slot, cur.count)

                    local waited, confirmed = 0, false
                    while waited < VERIFY_TIMEOUT do
                        coroutine.sleep(0.25)
                        waited = waited + 0.25
                        local now = current_slot(m.bag, m.slot)
                        if not now or now.id ~= m.id or now.count < cur.count then
                            confirmed = true
                            local left = (now and now.id == m.id) and now.count or 0
                            stats.moved = stats.moved + (cur.count - left)
                            stats.stacks = stats.stacks + 1
                            break
                        end
                    end

                    if not confirmed then
                        stats.failed = stats.failed + 1
                        fails[m.bag.name] = (fails[m.bag.name] or 0) + 1
                        dlog(('UNCONFIRMED: %s x%d from %s (fail %d)')
                            :format(m.name, cur.count, m.bag.name, fails[m.bag.name]))
                        if fails[m.bag.name] >= MAX_BAG_FAILS then
                            stats.abandoned[#stats.abandoned + 1] = m.bag.name
                        end
                    end
                    coroutine.sleep(MOVE_DELAY)
                end
            end
        end
    end
    return stats
end

local function layout_str(sc)
    if not sc then return '?' end
    local t = {}
    for i, sl in ipairs(sc.slots) do
        if i > 24 then t[#t + 1] = '...'; break end
        t[#t + 1] = sl.slot .. ':' .. sl.id
    end
    return table.concat(t, ' ')
end

-- Sorts one bag through the game. Returns true, slots_before, slots_after or false, reason.
-- Stackable items that sit in 2+ stacks of a bag, as text, for the debug log.
local function split_summary(sc)
    local per = {}
    for _, sl in ipairs(sc.slots) do
        if sl.stack > 1 then
            local e = per[sl.id] or {name = sl.name, stacks = 0, total = 0, unfull = 0}
            per[sl.id] = e
            e.stacks, e.total = e.stacks + 1, e.total + sl.count
            if sl.count < sl.stack then e.unfull = e.unfull + 1 end
        end
    end
    local out = {}
    for _, e in pairs(per) do
        if e.unfull >= 1 and e.stacks >= 2 then
            out[#out + 1] = ('%s: %d stacks (%d unfull), %d total'):format(e.name, e.stacks, e.unfull, e.total)
        end
    end
    table.sort(out)
    return #out > 0 and table.concat(out, '; ') or '(no item in 2+ stacks with an unfull one)'
end

-- Sorts one bag through the game. Returns true, slots_before, slots_after or false, reason.
local function sort_bag(b)
    local before = scan(b)
    if not before then
        dlog(('SORT %s: bag unreadable/unavailable'):format(b.name))
        return false, 'unavailable'
    end
    dlog(('SORT %s (id %d): before %d/%d slots. Splits: %s'):format(b.name, b.id, before.count, before.max, split_summary(before)))
    -- The game's Sort button sends outgoing packet 0x3A (Sort Item) with the bag id. That is what stacks AND
    -- compacts/reorders. windower.ffxi.stack_items only merges partial stacks, so it is just a fallback.
    local sent = false
    dlog(('SORT %s: layout before: %s'):format(b.name, layout_str(before)))
    local okp, perr = pcall(function()
        local pk = packets.new('outgoing', 0x3A, {Bag = b.id})
        local okb, raw = pcall(packets.build, pk)
        if okb and type(raw) == 'string' then
            dlog(('SORT %s: built 0x3A packet, %d bytes: %s'):format(b.name, #raw, (raw:gsub('.', function(c) return ('%02X '):format(c:byte()) end))))
        end
        packets.inject(pk)
    end)
    if okp then
        sent = true
        dlog(('SORT %s: injected packet 0x3A (Bag=%d)'):format(b.name, b.id))
    else
        dlog(('SORT %s: 0x3A injection failed (%s), falling back to stack_items'):format(b.name, tostring(perr)))
        local res_ = {pcall(windower.ffxi.stack_items, b.id)}
        if not res_[1] then
            dlog(('SORT %s: stack_items raised an error: %s'):format(b.name, tostring(res_[2])))
            return false, 'the game refused it'
        end
        sent = true
    end
    coroutine.sleep(MOVE_DELAY + 0.6)
    local after = scan(b)
    dlog(('SORT %s: layout after:  %s'):format(b.name, layout_str(after)))
    dlog(('SORT %s: after %s slots. Splits: %s'):format(b.name, after and after.count or '?', after and split_summary(after) or '?'))
    return true, before.count, after and after.count or before.count
end

local function print_dry_run(plan)
    if #plan.moves == 0 then
        say('Nothing to consolidate.')
        return
    end
    local free = plan.inv.max - plan.inv.count
    say(('Dry run: %d stack(s) would move into Inventory (free slots: %d, reserve: %d).')
        :format(#plan.moves, free, RESERVE_SLOTS))
    for _, m in ipairs(plan.moves) do
        say(('  %s x%d  <-  %s'):format(m.name, m.count, m.bag.name))
    end
end


------------------------------------------------------------------------
-- Home-bag mode (//tidy home)
------------------------------------------------------------------------
local function home_enabled() return truthy(settings.home) end

-- Plans merges between the selected bags (Inventory is never part of it).
-- Returns {moves = {...}, skipped_bags = {...}}.
local function build_home_plan(sources)
    local mog = in_mog_house()
    local skipped_bags, holders = {}, {}
    for _, b in ipairs(sources) do
        if b ~= INV then
            if b.mog and mog == false then
                skipped_bags[b.name] = 'only reachable in the Mog House'
            else
                local sc = scan(b)
                if not sc then
                    skipped_bags[b.name] = 'unavailable (locked or unreadable)'
                else
                    for _, sl in ipairs(sc.slots) do
                        if sl.stack > 1 and sl.status == 0 then
                            local h = holders[sl.id]
                            if not h then h = {name = sl.name, bags = {}, partials = 0}; holders[sl.id] = h end
                            local e = h.bags[b.name]
                            if not e then e = {bag = b, total = 0, parts = {}}; h.bags[b.name] = e end
                            e.total = e.total + sl.count
                            if sl.count < sl.stack then
                                e.parts[#e.parts + 1] = sl
                                h.partials = h.partials + 1
                            end
                        end
                    end
                end
            end
        end
    end

    local moves = {}
    for id, h in pairs(holders) do
        if h.partials >= 2 then
            local list = {}
            for _, e in pairs(h.bags) do list[#list + 1] = e end
            table.sort(list, function(x, y)
                if x.total ~= y.total then return x.total > y.total end
                if (#x.parts > 0) ~= (#y.parts > 0) then return #x.parts > 0 end
                return x.bag.id < y.bag.id
            end)
            local home = list[1]
            for i = 2, #list do
                for _, sl in ipairs(list[i].parts) do
                    moves[#moves + 1] = {bag = sl.bag, slot = sl.slot, id = id, name = h.name,
                                         count = sl.count, home = home.bag, stack = sl.stack}
                end
            end
        end
    end
    table.sort(moves, function(x, y)
        if x.name ~= y.name then return x.name < y.name end
        if x.home.id ~= y.home.id then return x.home.id < y.home.id end
        if x.bag.id ~= y.bag.id then return x.bag.id < y.bag.id end
        return x.slot < y.slot
    end)
    return {moves = moves, skipped_bags = skipped_bags}
end

-- Free slots in a bag and the room left in its unfull stacks of `id`.
local function bag_space(bag, id)
    local sc = scan(bag)
    if not sc then return nil end
    local room = 0
    for _, sl in ipairs(sc.slots) do
        if sl.id == id and sl.count < sl.stack then room = room + (sl.stack - sl.count) end
    end
    return sc.max - sc.count, room
end

local function execute_home(moves)
    local stats = {moved = 0, stacks = 0, failed = 0, nospace = {}, abandoned = {}, homes = {}}
    local fails = {}
    for _, m in ipairs(moves) do
        if stop_requested then break end
        if (fails[m.bag.name] or 0) < MAX_BAG_FAILS then
            local cur = current_slot(m.bag, m.slot)
            if not cur or cur.id ~= m.id then
                dlog(('%s slot %d changed since planning, skipping'):format(m.bag.name, m.slot))
            else
                local free, room = bag_space(m.home, m.id)
                if not free then
                    dlog('Cannot read ' .. m.home.name .. ', skipping move.')
                elseif room < cur.count and free < 1 then
                    local key = ('%s -> %s'):format(m.name, m.home.name)
                    stats.nospace[key] = (stats.nospace[key] or 0) + cur.count
                    dlog(('NO SPACE in %s for %s x%d from %s'):format(m.home.name, m.name, cur.count, m.bag.name))
                else
                    dlog(('HOME MOVE: %s x%d %s slot %d -> %s (free=%d room=%d)')
                        :format(m.name, cur.count, m.bag.name, m.slot, m.home.name, free, room))
                    windower.ffxi.move_item(m.bag.id, m.home.id, m.slot, cur.count)
                    local waited, confirmed = 0, false
                    while waited < VERIFY_TIMEOUT do
                        coroutine.sleep(0.25)
                        waited = waited + 0.25
                        local now = current_slot(m.bag, m.slot)
                        if not now or now.id ~= m.id or now.count < cur.count then
                            confirmed = true
                            local left = (now and now.id == m.id) and now.count or 0
                            stats.moved = stats.moved + (cur.count - left)
                            stats.stacks = stats.stacks + 1
                            stats.homes[m.home.name] = m.home
                            break
                        end
                    end
                    if not confirmed then
                        stats.failed = stats.failed + 1
                        fails[m.bag.name] = (fails[m.bag.name] or 0) + 1
                        if fails[m.bag.name] >= MAX_BAG_FAILS then
                            stats.abandoned[#stats.abandoned + 1] = m.bag.name
                        end
                    end
                    coroutine.sleep(MOVE_DELAY)
                end
            end
        end
    end
    return stats
end

local function print_home_dry_run(plan)
    if #plan.moves == 0 then
        say('Nothing to merge between bags.')
        return
    end
    say(('Dry run (home-bag mode): %d stack(s) would move. Bags are sorted first, so fewer moves may be needed.')
        :format(#plan.moves))
    for _, m in ipairs(plan.moves) do
        say(('  %s x%d  %s  ->  %s (home)'):format(m.name, m.count, m.bag.name, m.home.name))
    end
end

local function run_home(sources, dry)
    if running then say('Already running. //tidy stop to abort.') return end
    if not windower.ffxi.get_player() then say('Not logged in.') return end
    if not dry and type(windower.ffxi.move_item) ~= 'function' then
        say('This Windower build has no move_item (bag to bag moves). Update Windower, or //tidy home off.')
        return
    end
    if not dry and type(windower.ffxi.stack_items) ~= 'function' then
        say('This Windower build has no stack_items. Update Windower, or //tidy home off.')
        return
    end
    running, stop_requested = true, false
    coroutine.schedule(function()
        local function body()
            if not dry then
                say('Home-bag mode: sorting the selected bags first...')
                local mog = in_mog_house()
                for _, b in ipairs(sources) do
                    if stop_requested then return end
                    if b ~= INV and not (b.mog and mog == false) then sort_bag(b) end
                end
            end
            local plan = build_home_plan(sources)
            report_skipped_bags(plan.skipped_bags)
            if dry then print_home_dry_run(plan) return end
            if #plan.moves == 0 then
                say('Nothing to merge between bags.')
                return
            end
            say(('Merging %d stack(s) into their home bags (Inventory is not touched)...'):format(#plan.moves))
            local stats = execute_home(plan.moves)
            -- let the game merge what was moved
            for _, home in pairs(stats.homes) do
                if stop_requested then break end
                sort_bag(home)
            end
            say(('Done%s. Moved %d item(s) across %d stack(s).')
                :format(stop_requested and ' (stopped)' or '', stats.moved, stats.stacks))
            for key, qty in pairs(stats.nospace) do
                say(('  Skipped, no free slot: %s x%d'):format(key, qty))
            end
            if stats.failed > 0 then
                say(('  %d move(s) were not confirmed by the server.'):format(stats.failed))
            end
            for _, name in ipairs(stats.abandoned) do
                say(('  Gave up on %s (moves not confirmed).'):format(name))
            end
        end
        body()
        note_own_sort()
        running, stop_requested = false, false
    end, 0)
end

local function run_home_toggle(args)
    local sub = args[1] and args[1]:lower() or ''
    if sub == 'on' or sub == 'off' then
        settings.home = (sub == 'on')
        save_settings()
    elseif sub ~= '' then
        say('Use //tidy home on | off')
        return
    end
    if home_enabled() then
        say('Home-bag mode: ON. //tidy sorts the bags, then merges split stacks into the bag that holds the most of each item. Inventory is not touched.')
    else
        say('Home-bag mode: OFF. //tidy pulls split stacks into Inventory. //tidy home on to switch.')
    end
end

local function run(sources, dry)
    if home_enabled() then run_home(sources, dry) return end
    if running then say('Already running. //tidy stop to abort.') return end
    if not windower.ffxi.get_player() then say('Not logged in.') return end

    running, stop_requested = true, false
    -- NOTE: no pcall around this body. Lua 5.1 cannot yield (coroutine.sleep) across
    -- pcall. If it errors, Windower prints the error; use //tidy reset to clear state.
    coroutine.schedule(function()
        local function body()
            local plan, perr = build_plan(sources)
            if not plan then say(perr) return end
            report_skipped_bags(plan.skipped_bags)

            if dry then
                print_dry_run(plan)
                return
            end
            if #plan.moves == 0 then
                say('Nothing to consolidate.')
                summarize_remaining_splits()
                return
            end

            say(('Consolidating %d stack(s) into Inventory...'):format(#plan.moves))
            local stats = execute(plan.moves)

            say(('Done%s. Moved %d item(s) across %d stack(s).')
                :format(stop_requested and ' (stopped)' or '', stats.moved, stats.stacks))
            for name, qty in pairs(stats.nospace) do
                say(('  Skipped, Inventory full: %s x%d'):format(name, qty))
            end
            if stats.failed > 0 then
                say(('  %d move(s) were not confirmed by the server.'):format(stats.failed))
            end
            for _, name in ipairs(stats.abandoned) do
                say(('  Gave up on %s (moves not confirmed - are you able to reach it?).'):format(name))
            end
            summarize_remaining_splits()
        end
        body()
        note_own_sort()
        running, stop_requested = false, false
    end, 0)
end

------------------------------------------------------------------------
-- Cross-character duplicates (reads the findAll addon's saved data)
------------------------------------------------------------------------
-- findAll writes addons/findAll/data/<Name>.lua  =  return { [storage] = { ["item id"] = count } }
local FINDALL_DIR = windower.addon_path .. '..\\findAll\\data\\'
local SKIP_STORAGES = {gil = true, ['key items'] = true, temporary = true, recycle = true}

-- Returns chars = {Name = data} or nil + error message.
local function load_findall()
    local ok, files = pcall(windower.get_dir, FINDALL_DIR)
    if not ok or type(files) ~= 'table' then
        return nil, 'Cannot read ' .. FINDALL_DIR .. ' (is the findAll addon installed?)'
    end
    local chars, n = {}, 0
    for _, f in pairs(files) do
        if type(f) == 'string' and f:lower():sub(-4) == '.lua' then
            local okf, data = pcall(dofile, FINDALL_DIR .. f)
            if okf and type(data) == 'table' then
                chars[f:sub(1, -5)] = data
                n = n + 1
            else
                dlog('dupes: could not load findAll file ' .. f)
            end
        end
    end
    if n == 0 then
        return nil, 'No character data found in ' .. FINDALL_DIR .. ' (log in with findAll loaded first).'
    end
    return chars
end

-- items[id] = {nchars = n, chars = {CharName = {name, total, bags = {bag = count}}}} for every item in every character's bags.
local function aggregate(chars)
    local items = {}
    for cname, data in pairs(chars) do
        for storage, contents in pairs(data) do
            if type(contents) == 'table' and not SKIP_STORAGES[storage] and not tostring(storage):match('^slip') then
                for idstr, count in pairs(contents) do
                    local id = tonumber(idstr)
                    if id and type(count) == 'number' and count > 0 then
                        local it = items[id]
                        if not it then it = {chars = {}, nchars = 0}; items[id] = it end
                        local c = it.chars[cname]
                        if not c then
                            c = {name = cname, total = 0, bags = {}}
                            it.chars[cname] = c
                            it.nchars = it.nchars + 1
                        end
                        c.total = c.total + count
                        c.bags[storage] = (c.bags[storage] or 0) + count
                    end
                end
            end
        end
    end
    return items
end

-- Turns one item's per-character table into a sorted list with sorted bag lists.
local function chars_list(it)
    local clist = {}
    for _, c in pairs(it.chars) do
        local bl = {}
        for bag, cnt in pairs(c.bags) do bl[#bl + 1] = {bag = bag, count = cnt} end
        table.sort(bl, function(a, b) return a.bag < b.bag end)
        clist[#clist + 1] = {name = c.name, total = c.total, bags = bl}
    end
    table.sort(clist, function(a, b) return a.name < b.name end)
    return clist
end

local function item_name(id)
    local info = res.items[id]
    -- full log name; 'en' is abbreviated (Behem. Leather)
    return info and (info.enl or info.en) or ('item ' .. id), info and info.stack or 1, info
end

-- kind: nil (everything), 'gear' (non-stackable items) or 'stackable'; pattern: lowercase name text or nil.
-- Returns a sorted list of {id, name, stack, nchars, chars = {{name, total, bags = {{bag, count}}}}}.
local function find_dupes(chars, kind, pattern)
    local items = aggregate(chars)
    local out = {}
    for id, it in pairs(items) do
        if it.nchars >= 2 then
            local name, stack = item_name(id)
            local keep = true
            if kind == 'gear' and stack > 1 then keep = false end
            if kind == 'stackable' and stack <= 1 then keep = false end
            if keep and pattern and not name:lower():find(pattern, 1, true) then keep = false end
            if keep then
                out[#out + 1] = {id = id, name = name, stack = stack, nchars = it.nchars, chars = chars_list(it)}
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

local function dupe_line(d)
    local parts = {}
    for _, c in ipairs(d.chars) do
        local bl = {}
        for _, b in ipairs(c.bags) do bl[#bl + 1] = b.bag .. ' ' .. b.count end
        parts[#parts + 1] = ('%s x%d (%s)'):format(c.name, c.total, table.concat(bl, ', '))
    end
    return ('%s: %s'):format(d.name, table.concat(parts, '; '))
end

-- Shared by //tidy dupes and the box. Returns {names, list, hidden} or nil + error.
local function dupes_report(kind, pattern, showall)
    local chars, err = load_findall()
    if not chars then return nil, err end
    local names = {}
    for n in pairs(chars) do names[#names + 1] = n end
    table.sort(names)
    local all = find_dupes(chars, kind, pattern)
    local ex = showall and {} or excluded_ids()
    local list, hidden = {}, 0
    for _, d in ipairs(all) do
        if ex[d.id] then hidden = hidden + 1 else list[#list + 1] = d end
    end
    return {names = names, list = list, hidden = hidden}
end

local function run_dupes(args)
    local kind, words, showall = nil, {}, false
    for _, a in ipairs(args) do
        local l = a:lower()
        if l == 'gear' then kind = 'gear'
        elseif l == 'stackable' or l == 'stack' or l == 'stackables' then kind = 'stackable'
        elseif l == 'showall' then showall = true
        else words[#words + 1] = l end
    end
    local pattern = #words > 0 and table.concat(words, ' ') or nil

    local rep, err = dupes_report(kind, pattern, showall)
    if not rep then say(err) return end
    local names, list = rep.names, rep.list

    local label = (kind or 'all') .. (pattern and (' matching "' .. pattern .. '"') or '')
    say(('Characters read: %s'):format(table.concat(names, ', ')))
    local hidden_note = rep.hidden > 0 and (' (%d excluded; add showall to see them)'):format(rep.hidden) or ''
    if #list == 0 then
        say(('No items (%s) held by 2 or more characters.%s'):format(label, hidden_note))
        return
    end

    local lines = {}
    for _, d in ipairs(list) do lines[#lines + 1] = dupe_line(d) end

    local path = windower.addon_path .. 'tidy_dupes.txt'
    local f = io.open(path, 'w')
    if f then
        f:write(('Tidy duplicates across characters (%s) - %s\n'):format(label, os.date('%Y-%m-%d %H:%M:%S')))
        f:write('Characters read: ' .. table.concat(names, ', ') .. '\n')
        f:write('Data is from findAll: each character is only as current as their last findAll update.\n\n')
        for _, l in ipairs(lines) do f:write(l .. '\n') end
        f:close()
    end

    say(('%d item(s) (%s) held by 2 or more characters:%s'):format(#list, label, hidden_note))
    for i = 1, math.min(#lines, DUPES_CHAT_LINES) do say('  ' .. lines[i]) end
    if #lines > DUPES_CHAT_LINES then
        say(('  ... %d more. Narrow it with //tidy dupes gear|stackable <name>.'):format(#lines - DUPES_CHAT_LINES))
    end
    if f then say('Full list written to ' .. path) end
end

------------------------------------------------------------------------
-- //tidy gearcheck : gear (armor / weapons) held by more than one character, or in several copies
------------------------------------------------------------------------
-- The character you are logged in as is read LIVE from the game (so gear you just picked up counts even though
-- findAll has not saved it yet); bags the game will not let you read right now (Mog House bags while out
-- adventuring) fall back to findAll's last saved data for that bag.
local function apply_live(chars)
    local p = windower.ffxi.get_player()
    local me = p and p.name
    if not me then return nil end
    local data = chars[me] or {}
    local live = {}
    for k, v in pairs(data) do live[k] = v end       -- start from the saved copy
    local refreshed = 0
    for _, b in ipairs(BAGS) do
        local ok, items = pcall(windower.ffxi.get_items, b.name)
        if ok and type(items) == 'table' and items.max and items.enabled ~= false then
            local counts = {}
            for i = 1, items.max do
                local it = items[i]
                if it and it.id and it.id ~= 0 and it.id ~= 65535 then
                    local key = tostring(it.id)
                    counts[key] = (counts[key] or 0) + (it.count or 1)
                end
            end
            live[b.name] = counts
            refreshed = refreshed + 1
        end
    end
    chars[me] = live
    return me, refreshed
end

local function is_gear(id)
    local name, stack, info = item_name(id)
    return info ~= nil and stack <= 1 and (info.category == 'Armor' or info.category == 'Weapon')
end

-- Shared by //tidy gearcheck and the box. Returns {names, me, refreshed, multi, same, hidden} or nil + error.
local function gear_report(here, pattern, showall)
    local chars, err = load_findall()
    if not chars then return nil, err end
    local me, refreshed = apply_live(chars)

    local names = {}
    for n in pairs(chars) do names[#names + 1] = n end
    table.sort(names)

    local ex = showall and {} or excluded_ids()
    local items = aggregate(chars)
    local multi, same, hidden = {}, {}, 0
    for id, it in pairs(items) do
        if is_gear(id) and (not here or (me and it.chars[me])) then
            local name = item_name(id)
            if not pattern or name:lower():find(pattern, 1, true) then
                local entry = {id = id, name = name, nchars = it.nchars, chars = chars_list(it)}
                local c = entry.chars[1]
                if it.nchars >= 2 or (c and c.total >= 2) then
                    if ex[id] then
                        hidden = hidden + 1
                    elseif it.nchars >= 2 then
                        multi[#multi + 1] = entry
                    else
                        same[#same + 1] = entry
                    end
                end
            end
        end
    end
    local function byname(a, b) return a.name < b.name end
    table.sort(multi, byname)
    table.sort(same, byname)
    return {names = names, me = me, refreshed = refreshed, multi = multi, same = same, hidden = hidden}
end

local function run_gearcheck(args)
    local here, showall, words = false, false, {}
    for _, a in ipairs(args) do
        local l = a:lower()
        if l == 'here' or l == 'mine' then here = true
        elseif l == 'showall' then showall = true
        else words[#words + 1] = l end
    end
    local pattern = #words > 0 and table.concat(words, ' ') or nil

    local rep, err = gear_report(here, pattern, showall)
    if not rep then say(err) return end
    local names, me, refreshed, multi, same = rep.names, rep.me, rep.refreshed, rep.multi, rep.same

    local label = 'gear' .. (here and ' you carry' or '') .. (pattern and (' matching "' .. pattern .. '"') or '')
    say(('Characters read: %s%s'):format(table.concat(names, ', '),
        me and ('  (' .. me .. ' read live from ' .. refreshed .. ' bags)') or ''))
    local hidden_note = rep.hidden > 0 and (' (%d excluded; add showall to see them)'):format(rep.hidden) or ''
    if #multi == 0 and #same == 0 then
        say(('No duplicate %s found.%s'):format(label, hidden_note))
        return
    end

    local lines = {}
    if #multi > 0 then
        lines[#lines + 1] = ('== On 2 or more characters (%d) =='):format(#multi)
        for _, d in ipairs(multi) do lines[#lines + 1] = dupe_line(d) end
    end
    if #same > 0 then
        lines[#lines + 1] = ('== Several copies on one character (%d) - augments are not recorded, so these may be intentional =='):format(#same)
        for _, d in ipairs(same) do lines[#lines + 1] = dupe_line(d) end
    end

    local path = windower.addon_path .. 'tidy_gearcheck.txt'
    local f = io.open(path, 'w')
    if f then
        f:write(('Tidy gearcheck (%s) - %s\n'):format(label, os.date('%Y-%m-%d %H:%M:%S')))
        f:write('Characters read: ' .. table.concat(names, ', ') .. '\n')
        f:write('Other characters are as current as their last findAll update.\n\n')
        for _, l in ipairs(lines) do f:write(l .. '\n') end
        f:close()
    end

    say(('Duplicate %s: %d on 2+ characters, %d with several copies on one character.%s'):format(label, #multi, #same, hidden_note))
    for i = 1, math.min(#lines, DUPES_CHAT_LINES) do say('  ' .. lines[i]) end
    if #lines > DUPES_CHAT_LINES then
        say(('  ... %d more lines. Narrow it with //tidy gearcheck here|<name>.'):format(#lines - DUPES_CHAT_LINES))
    end
    if f then say('Full list written to ' .. path) end
end

------------------------------------------------------------------------
-- On-screen box: paginated, persistent across characters (position/state saved with config.save 'all')
------------------------------------------------------------------------
local BAG_ABBR = {
    inventory = 'inv', safe = 'safe', storage = 'sto', locker = 'lkr', satchel = 'sat', sack = 'sack',
    case = 'case', wardrobe = 'w1', safe2 = 'safe2',
}
local function bag_abbr(b)
    return BAG_ABBR[b] or (b:gsub('^wardrobe', 'w'))
end

local YEL, CYA, GRY, RED, GRN, RST =
    '\\cs(255,255,0)', '\\cs(120,220,255)', '\\cs(150,150,150)', '\\cs(255,60,60)', '\\cs(0,255,0)', '\\cr'

local function box_entry(d)
    local parts = {}
    for _, c in ipairs(d.chars) do
        local bl = {}
        for _, b in ipairs(c.bags) do bl[#bl + 1] = bag_abbr(b.bag) .. (b.count > 1 and ('x' .. b.count) or '') end
        parts[#parts + 1] = ('%s%s%s:%s'):format(GRN, c.name, RST, table.concat(bl, ','))
    end
    return ('%s(exc)%s %s%s%s  %s'):format(GRY, RST, RED, d.name, RST, table.concat(parts, '  '))
end


local box = texts.new('', {
    pos     = {x = tonumber(settings.pos.x) or 300, y = tonumber(settings.pos.y) or 200},
    text    = {font = 'Consolas', size = 11, stroke = {width = 1, alpha = 180, red = 0, green = 0, blue = 0}},
    bg      = {alpha = 200, red = 14, green = 14, blue = 24, visible = true},
    padding = 6,   -- keep in step with BOX_PAD
    flags   = {draggable = false},   -- dragging is handled below so the position is saved for all characters
})
local box_lines, box_ids, box_title, box_page = {}, {}, 'Tidy', 1
local vis_ids, vis_maxlen, vis_rows = {}, 1, 1     -- item id per displayed row (title row = 1), longest visible line
local BOX_PAD = 6
local EXC_CHARS = 5                    -- width of the clickable "(exc)" text
local box_drag = nil
local last_refresh = 0

local function box_lines_per_page()
    local n = math.floor(tonumber(settings.lines) or 18)
    return math.max(5, math.min(n, 60))
end

local function box_render()
    local logged_in = windower.ffxi.get_info and windower.ffxi.get_info().logged_in
    if not truthy(settings.visible) or not logged_in then
        box:hide()
        return
    end
    local per = box_lines_per_page()
    local pages = math.max(1, math.ceil(#box_lines / per))
    box_page = math.max(1, math.min(box_page, pages))
    local out = {('%s%s%s  %sp%d/%d%s'):format(YEL, box_title, RST, GRY, box_page, pages, RST)}
    vis_ids = {}
    for i = (box_page - 1) * per + 1, math.min(#box_lines, box_page * per) do
        out[#out + 1] = box_lines[i]
        vis_ids[#out] = box_ids[i]
    end
    out[#out + 1] = GRY .. (pages > 1 and 'click: next  right-click: back  wheel: pages  ' or '') .. '(exc) = exclude item' .. RST
    vis_maxlen, vis_rows = 1, #out
    for _, l in ipairs(out) do
        local plain = l:gsub('\\cs%(%d+,%d+,%d+%)', ''):gsub('\\cr', '')
        if #plain > vis_maxlen then vis_maxlen = #plain end
    end
    box:text(table.concat(out, '\n'))
    box:show()
end

-- Rebuilds the box contents from findAll data (+ the current character read live) and redraws it.
local function box_refresh()
    last_refresh = os.time()
    if not truthy(settings.visible) then box:hide() return end
    local lines, ids = {}, {}
    if settings.mode == 'dupes' then
        local rep, err = dupes_report(nil, nil, false)
        if not rep then
            box_title, lines = 'Tidy dupes', {err}
        else
            box_title = ('Tidy dupes (%d)'):format(#rep.list)
            for _, d in ipairs(rep.list) do lines[#lines + 1] = box_entry(d); ids[#lines] = d.id end
            if #rep.list == 0 then lines[1] = 'No duplicates across characters.' end
            if rep.hidden > 0 then lines[#lines + 1] = GRY .. rep.hidden .. ' excluded' .. RST end
        end
    else
        local here = truthy(settings.here)
        local rep, err = gear_report(here, nil, false)
        if not rep then
            box_title, lines = 'Tidy gearcheck', {err}
        else
            box_title = 'Tidy gear' .. (here and ' (carried)' or '') .. (rep.me and (' - ' .. rep.me) or '')
            if #rep.multi > 0 then
                lines[#lines + 1] = ('%sOn 2+ characters (%d)%s'):format(CYA, #rep.multi, RST)
                for _, d in ipairs(rep.multi) do lines[#lines + 1] = box_entry(d); ids[#lines] = d.id end
            end
            if #rep.same > 0 then
                lines[#lines + 1] = ('%sSeveral copies on one character (%d)%s'):format(CYA, #rep.same, RST)
                for _, d in ipairs(rep.same) do lines[#lines + 1] = box_entry(d); ids[#lines] = d.id end
            end
            if #lines == 0 then lines[1] = 'No duplicate gear.' end
            if rep.hidden > 0 then lines[#lines + 1] = GRY .. rep.hidden .. ' excluded' .. RST end
        end
    end
    box_lines, box_ids = lines, ids
    box_page = math.min(box_page, math.max(1, math.ceil(#lines / box_lines_per_page())))
    box_render()
end

local function box_step(delta)
    local per = box_lines_per_page()
    local pages = math.max(1, math.ceil(#box_lines / per))
    box_page = box_page + delta
    if box_page > pages then box_page = 1 elseif box_page < 1 then box_page = pages end
    box_render()
end

local function box_refresh_later(delay)
    coroutine.schedule(box_refresh, delay or 5)
end

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- Which displayed row (title = 1) is at screen y, or nil.
local function box_row_at(y)
    local _, py = box:pos()
    local _, h = box:extents()
    if not h or h <= 0 then return nil end
    local rows = vis_rows
    local row_h = (h - 2 * BOX_PAD) / rows
    if row_h <= 0 then return nil end
    local idx = math.floor((y - py - BOX_PAD) / row_h) + 1
    if idx < 1 or idx > rows then return nil end
    return idx
end

-- True if (x, y) is on the "(exc)" text of an entry row; returns that row's item id.
local function exc_hit(x, y)
    local idx = box_row_at(y)
    local id = idx and vis_ids[idx]
    if not id then return nil end
    local px = box:pos()
    local w = box:extents()
    local cw = (w - 2 * BOX_PAD) / vis_maxlen
    if x >= px + BOX_PAD and x <= px + BOX_PAD + EXC_CHARS * cw then return id end
end

local function exclude_by_click(id)
    local set = excluded_ids()
    if not set[id] then
        set[id] = true
        save_excluded(set)
        say(('Added %s to the exclusion list.'):format(item_label(id)))
    end
    box_refresh()
end

local function run_box(args)
    local sub = args[1] and args[1]:lower()
    if not sub then
        settings.visible = not truthy(settings.visible)
        save_settings()
        if truthy(settings.visible) then box_refresh() else box:hide() end
        say('Box: ' .. (truthy(settings.visible) and 'ON' or 'OFF'))
    elseif sub == 'on' or sub == 'show' then
        settings.visible = true; save_settings(); box_refresh()
    elseif sub == 'off' or sub == 'hide' then
        settings.visible = false; save_settings(); box:hide()
    elseif sub == 'gear' or sub == 'gearcheck' or sub == 'dupes' then
        settings.mode = (sub == 'dupes') and 'dupes' or 'gear'
        settings.visible = true
        save_settings(); box_page = 1; box_refresh()
        say('Box shows: ' .. settings.mode)
    elseif sub == 'here' or sub == 'mine' then
        local v = args[2] and args[2]:lower()
        if v == 'on' then settings.here = true elseif v == 'off' then settings.here = false
        else settings.here = not truthy(settings.here) end
        save_settings(); box_page = 1; box_refresh()
        say('Box shows only gear this character carries: ' .. (truthy(settings.here) and 'ON' or 'OFF'))
    elseif sub == 'refresh' then
        box_refresh()
    elseif sub == 'page' then
        local v = args[2] and args[2]:lower()
        if v == 'next' or v == nil then box_step(1)
        elseif v == 'prev' or v == 'back' then box_step(-1)
        elseif tonumber(v) then box_page = math.floor(tonumber(v)); box_render()
        else say('Usage: //tidy box page <n|next|prev>') end
    elseif sub == 'lines' then
        local n = tonumber(args[2])
        if n then settings.lines = clamp(math.floor(n), 5, 60); save_settings(); box_render()
        else say('Usage: //tidy box lines <5-60>') end
    elseif sub == 'pos' then
        local x, y = tonumber(args[2]), tonumber(args[3])
        if x and y then
            settings.pos.x, settings.pos.y = x, y
            box:pos(x, y)
            save_settings()
        else say('Usage: //tidy box pos <x> <y>') end
    else
        say('//tidy box [on|off|gear|dupes|here|refresh|page <n|next|prev>|lines <n>|pos <x> <y>]')
    end
end

windower.register_event('mouse', function(mtype, x, y, delta, blocked)
    if blocked or not box:visible() then return end

    if mtype == 0 then                       -- move
        if box_drag then
            if not box_drag.moved and (math.abs(x - box_drag.sx) > 3 or math.abs(y - box_drag.sy) > 3) then
                box_drag.moved = true
            end
            if box_drag.moved then
                local sw = windower.get_windower_settings()
                local nx, ny = x - box_drag.dx, y - box_drag.dy
                if sw then
                    nx = clamp(nx, 0, math.max(0, sw.x_res - 100))
                    ny = clamp(ny, 0, math.max(0, sw.y_res - 60))
                end
                box:pos(nx, ny)
            end
            return true
        end
        return
    end

    if mtype == 2 then                       -- left up: end of a drag, or a click
        if box_drag then
            local d = box_drag
            box_drag = nil
            if d.moved then
                local px, py = box:pos()
                settings.pos.x, settings.pos.y = px, py
                save_settings()
            else
                box_step(1)
            end
            return true
        end
        return box:hover(x, y) or nil
    elseif mtype == 4 then                   -- right up
        return box:hover(x, y) or nil
    end

    if not box:hover(x, y) then return end
    if mtype == 1 then                       -- left down: (exc) link, else start drag / click
        local exc_id = exc_hit(x, y)
        if exc_id then
            exclude_by_click(exc_id)
            return true
        end
        local px, py = box:pos()
        box_drag = {dx = x - px, dy = y - py, sx = x, sy = y}
        return true
    elseif mtype == 3 then                   -- right down: previous page
        box_step(-1)
        return true
    elseif mtype == 10 then                  -- wheel
        box_step((delta or 0) > 0 and -1 or 1)
        return true
    end
end)

------------------------------------------------------------------------
-- Bag exclusion (//tidy xbag)
------------------------------------------------------------------------
-- Turns "safe, wardrobes" into a list of bags. Returns list, or nil + error. Inventory is rejected.
local function bags_from_text(str)
    local out, seen, bad = {}, {}, {}
    local function add(b)
        if not seen[b.name] then seen[b.name] = true out[#out + 1] = b end
    end
    for token in tostring(str or ''):gmatch('[^,%s]+') do
        local key = token:lower()
        key = ALIASES[key] or key
        if key == 'wardrobes' then
            for _, b in ipairs(BAGS) do
                if b.name:match('^wardrobe') then add(b) end
            end
        elseif BAG_BY_NAME[key] then
            add(BAG_BY_NAME[key])
        else
            bad[#bad + 1] = token
        end
    end
    if #bad > 0 then
        return nil, 'Unknown bag(s): ' .. table.concat(bad, ', ') .. '. Use //tidy bags for valid names.'
    end
    if #out == 0 then return nil, 'Name at least one bag, e.g. //tidy xbag safe,satchel' end
    return out
end

-- Bags for //tidy sort: no text / "all" = every bag that is not excluded (Inventory included);
-- bags named outright are always used, even when excluded.
local function sort_sources(text)
    if not text or text:match('^%s*$') or text:lower():match('^%s*all%s*$') then
        local out, skip = {}, excluded_bag_set()
        for _, b in ipairs(BAGS) do
            if not skip[b.name] then out[#out + 1] = b end
        end
        if #out == 0 then
            return nil, 'Every bag is excluded. //tidy xbag to see the list, //tidy xbag clear to reset it.'
        end
        return out
    end
    local list, err = bags_from_text(text)
    if not list then return nil, err end
    local skip = excluded_bag_set()
    local out = {}
    for _, b in ipairs(list) do
        -- "wardrobes" is a group: leave out excluded members; a single named bag is always honoured
        if not (text:lower():find('wardrobes', 1, true) and b.name:match('^wardrobe') and skip[b.name]
                and not text:lower():find(b.name, 1, true)) then
            out[#out + 1] = b
        end
    end
    if #out == 0 then return nil, 'No bags selected (the wardrobes are all excluded: //tidy xbag).' end
    return out
end


-- //tidy diag: writes what Tidy can see to tidy_debug.log so a failing sort can be diagnosed.
local function run_diag()
    debug_enabled = true
    local info = windower.ffxi.get_info and windower.ffxi.get_info() or {}
    dlog('===== DIAG Tidy ' .. tostring(_addon.version) .. ' =====')
    dlog(('windower.ffxi.stack_items: %s, move_item: %s, get_item: %s'):format(
        type(windower.ffxi.stack_items), type(windower.ffxi.move_item), type(windower.ffxi.get_item)))
    dlog(('zone %s, mog_house=%s, logged_in=%s'):format(tostring(info.zone), tostring(info.mog_house), tostring(info.logged_in)))
    dlog(('settings: auto=%s home=%s sort_key=%s exclude_bags=%s'):format(
        tostring(settings.auto), tostring(settings.home), tostring(settings.sort_key), tostring(settings.exclude_bags)))
    for _, b in ipairs(BAGS) do
        local ok, items = pcall(windower.ffxi.get_items, b.name)
        if ok and type(items) == 'table' then
            local sc = scan(b)
            dlog(('bag %-10s id %2d enabled=%s count=%s/%s  %s'):format(b.name, b.id, tostring(items.enabled),
                tostring(items.count), tostring(items.max), sc and split_summary(sc) or '(not readable by Tidy)'))
        else
            dlog(('bag %-10s id %2d get_items failed'):format(b.name, b.id))
        end
    end
    say('Diagnostics written to tidy_debug.log in addons/tidy. Now run //tidy sort <bag> (e.g. //tidy sort satchel) and send me the log file.')
end

local function run_sort(args)
    if running then say('Already running. //tidy stop to abort.') return end
    if not windower.ffxi.get_player() then say('Not logged in.') return end
    local dry = false
    if args[1] and (args[1]:lower() == 'dry' or args[1]:lower() == 'preview') then
        dry = true
        table.remove(args, 1)
    end
    local text = table.concat(args, ' ')
    local bags, err = sort_sources(text)
    if not bags then say(err) return end
    if not dry and type(windower.ffxi.stack_items) ~= 'function' then
        say('This Windower build has no stack_items. Update Windower and try again.')
        return
    end
    local implicit = text:match('^%s*$') or text:lower():match('^%s*all%s*$')
    local ex = excluded_bag_list()
    if #ex > 0 and implicit then
        say('Leaving excluded bags alone: ' .. table.concat(ex, ', ') .. ' (//tidy xbag to change).')
    end

    running, stop_requested = true, false
    coroutine.schedule(function()
        local mog = in_mog_house()
        local done, freed_total, skipped = 0, 0, {}
        for _, b in ipairs(bags) do
            if stop_requested then break end
            if b.mog and mog == false then
                skipped[#skipped + 1] = b.name .. ' (only reachable in the Mog House)'
            elseif dry then
                local sc = scan(b)
                if sc then
                    say(('Would sort %s (%d/%d slots used).'):format(b.name, sc.count, sc.max))
                    done = done + 1
                elseif not implicit then
                    skipped[#skipped + 1] = b.name .. ' (unavailable)'
                end
            else
                local ok, before, after = sort_bag(b)
                if ok then
                    local freed = before - after
                    freed_total = freed_total + math.max(freed, 0)
                    say(('Sorted %s: %d -> %d slots used%s.'):format(b.name, before, after,
                        freed > 0 and (' (freed ' .. freed .. ')') or ''))
                    done = done + 1
                elseif before == 'the game refused it' or not implicit then
                    -- bags a character does not have (locked wardrobes etc.) are only worth mentioning when asked for by name
                    skipped[#skipped + 1] = b.name .. ' (' .. tostring(before) .. ')'
                end
            end
        end
        note_own_sort()
        if #skipped > 0 then say('Skipped: ' .. table.concat(skipped, ', ') .. '.') end
        if dry then
            say(('Dry run: %d bag(s) would be sorted.'):format(done))
        else
            say(('Done%s. Sorted %d bag(s), freed %d slot(s).'):format(stop_requested and ' (stopped)' or '', done, freed_total))
        end
        running, stop_requested = false, false
    end, 0)
end

------------------------------------------------------------------------
-- Auto sort (//tidy auto) and the sort key (//tidy sortkey)
------------------------------------------------------------------------
local BAG_BY_ID = {}
for _, b in ipairs(BAGS) do BAG_BY_ID[b.id] = b end

-- Bags covered by //tidy auto mog: the Mog House bags plus the portable satchel / sack / case.
local AUTO_MOG_EXTRA = {satchel = true, sack = true, case = true}
local function in_auto_mog(b) return b.mog or AUTO_MOG_EXTRA[b.name] or false end

local auto_pending = {}     -- bag id -> true
local auto_last    = 0      -- os.clock() of the last relevant item change
local auto_waiting = false  -- a waiter coroutine is scheduled

local function auto_mode()
    local m = tostring(settings.auto or 'off'):lower()
    if m == 'mog' or m == 'all' then return m end
    return 'off'
end

local function auto_flush()
    local ids = {}
    for id in pairs(auto_pending) do ids[#ids + 1] = id end
    table.sort(ids)
    auto_pending = {}
    local skip, mog = excluded_bag_set(), in_mog_house()
    for _, id in ipairs(ids) do
        local b = BAG_BY_ID[id]
        if not b or skip[b.name] or (b.mog and mog == false) or running then
            dlog(('AUTO: skipped bag id %s (excluded, Mog House-only outside it, or Tidy running)'):format(tostring(id)))
        else
            local ok, before, after = sort_bag(b)
            if ok and before - after > 0 then
                say(('Auto-sorted %s: %d -> %d slots used (freed %d).'):format(b.name, before, after, before - after))
            end
        end
    end
    note_own_sort()
end

local function auto_wait()
    if auto_waiting then return end
    auto_waiting = true
    coroutine.schedule(function()
        while true do
            local left = AUTO_SORT_DELAY - (os.clock() - auto_last)
            if left <= 0 then break end
            coroutine.sleep(left)
        end
        auto_waiting = false
        if auto_mode() ~= 'off' and next(auto_pending) then auto_flush() end
    end, 0)
end

-- 0x01E item quantity, 0x01F item assign, 0x020 item update: all carry the bag the change happened in.
windower.register_event('incoming chunk', function(id, data)
    if (id ~= 0x1E and id ~= 0x1F and id ~= 0x20) or auto_mode() == 'off' then return end
    if running or os.clock() < ignore_item_packets_until then
        dlog(('AUTO: item packet 0x%02X ignored (%s)'):format(id, running and 'Tidy is running' or 'own-sort window'))
        return
    end
    local ok, p = pcall(packets.parse, 'incoming', data)
    local b = ok and p and BAG_BY_ID[p.Bag]
    if not b then
        dlog(('AUTO: item packet 0x%02X, bag not recognised (parse ok=%s, Bag=%s)'):format(id, tostring(ok), tostring(ok and p and p.Bag)))
        return
    end
    if auto_mode() == 'mog' and not in_auto_mog(b) then
        dlog(('AUTO: item packet 0x%02X in %s ignored (not a storage bag)'):format(id, b.name))
        return
    end
    dlog(('AUTO: item packet 0x%02X in %s queued'):format(id, b.name))
    auto_pending[b.id] = true
    auto_last = os.clock()
    auto_wait()
end)

local function run_auto(args)
    local sub = args[1] and args[1]:lower() or ''
    if sub == 'on' then sub = 'mog' end
    if sub == 'mog' or sub == 'all' or sub == 'off' then
        settings.auto = sub
        save_settings()
        auto_pending = {}
    elseif sub ~= '' then
        say('Use //tidy auto off | mog | all')
        return
    end
    local m = auto_mode()
    if m == 'off' then
        say('Auto sort: OFF.')
    else
        say(('Auto sort: %s. A bag is sorted %.1f s after items stop moving in it%s.')
            :format(m:upper(), AUTO_SORT_DELAY, m == 'mog' and ' (safe, safe2, storage, locker, satchel, sack, case)' or ''))
    end
end

local function bind_sort_key(key)
    if key and key ~= '' then windower.send_command('bind ' .. key .. ' tidy sort') end
end

local function unbind_sort_key(key)
    if key and key ~= '' then windower.send_command('unbind ' .. key) end
end

local function run_sortkey(args)
    local key = args[1]
    if not key or key == '' then
        local k = tostring(settings.sort_key or '')
        say(k == '' and 'No sort key set. //tidy sortkey <key>, e.g. //tidy sortkey !s (Alt+S).'
                     or ('Sort key: ' .. k .. '. //tidy sortkey off to remove it.'))
        return
    end
    unbind_sort_key(settings.sort_key)
    if key:lower() == 'off' or key:lower() == 'none' then
        settings.sort_key = ''
        save_settings()
        say('Sort key removed.')
        return
    end
    settings.sort_key = key
    save_settings()
    bind_sort_key(key)
    say(('%s now runs //tidy sort. (^ = Ctrl, ! = Alt, @ = Win, ~ = Shift.)'):format(key))
end

local function show_excluded_bags()
    local list = excluded_bag_list()
    if #list == 0 then
        say('No bags are excluded. //tidy xbag <bags> to add some (e.g. //tidy xbag safe2,case).')
    else
        say('Excluded bags (Tidy leaves these alone): ' .. table.concat(list, ', '))
    end
end

local function run_bag_exclude(args)
    local sub = args[1] and args[1]:lower() or ''
    if sub == '' or sub == 'list' then
        show_excluded_bags()
        return
    end
    if sub == 'clear' or sub == 'reset' then
        save_excluded_bags({})
        say('Bag exclusion list cleared.')
        return
    end
    local removing = (sub == 'remove' or sub == 'rm' or sub == 'del' or sub == 'delete')
    local rest = {}
    for i = (removing or sub == 'add') and 2 or 1, #args do rest[#rest + 1] = args[i] end
    local bags, err = bags_from_text(table.concat(rest, ' '))
    if not bags then say(err) return end

    local set, changed = excluded_bag_set(), {}
    for _, b in ipairs(bags) do
        if removing and set[b.name] then
            set[b.name] = nil
            changed[#changed + 1] = b.name
        elseif not removing and not set[b.name] then
            set[b.name] = true
            changed[#changed + 1] = b.name
        end
    end
    if #changed == 0 then
        say(removing and 'None of those bags were excluded.' or 'Those bags were already excluded.')
    else
        save_excluded_bags(set)
        say((removing and 'No longer excluded: ' or 'Excluded: ') .. table.concat(changed, ', '))
    end
    show_excluded_bags()
end

------------------------------------------------------------------------
-- Commands / events
------------------------------------------------------------------------
local function show_help()
    say('//tidy [bags]        consolidate duplicate stacks into Inventory (default: all bags)')
    say('//tidy dry [bags]    preview only')
    say('//tidy dupes [gear|stackable] [name]   items held by 2+ characters (reads findAll data)')
    say('//tidy gearcheck [here] [name]   gear on 2+ characters or in several copies ("here" = only gear you carry)')
    say('//tidy exclude [remove|clear] <item name>   hide items from dupes / gearcheck / the box')
    say('//tidy home [on|off]   home-bag mode: sort, then merge split stacks into the bag holding the most (Inventory untouched)')
    say('//tidy sort [dry] [bags]   have the game stack/sort the bags (default: all bags, Inventory included)')
    say('//tidy auto [off|mog|all]   re-sort a bag 1 s after items stop moving in it (mog = Mog House bags only)')
    say('//tidy sortkey <key|off>   bind a key to //tidy sort (e.g. !s = Alt+S)')
    say('//tidy xbag [remove|clear] <bags>   never touch these bags (no argument lists them)')
    say('//tidy box [on|off|gear|dupes|here|refresh|page <n>|lines <n>|pos <x> <y>]   on-screen report box')
    say('//tidy diag   write diagnostics to tidy_debug.log (for troubleshooting sort)')
    say('//tidy stop | bags | debug | help')
    say('Bags are comma separated, e.g. //tidy safe,satchel,wardrobes')
end

windower.register_event('addon command', function(cmd, ...)
    local args = {...}
    cmd = cmd and cmd:lower() or ''

    if cmd == 'help' then
        show_help()
    elseif cmd == 'dupes' or cmd == 'dupe' then
        run_dupes(args)
    elseif cmd == 'gearcheck' or cmd == 'gear' then
        run_gearcheck(args)
    elseif cmd == 'exclude' or cmd == 'ignore' then
        run_exclude(args)
        box_refresh()
    elseif cmd == 'unexclude' then
        table.insert(args, 1, 'remove')
        run_exclude(args)
        box_refresh()
    elseif cmd == 'sort' or cmd == 'stack' then
        run_sort(args)
    elseif cmd == 'diag' then
        run_diag()
    elseif cmd == 'auto' then
        run_auto(args)
    elseif cmd == 'home' then
        run_home_toggle(args)
    elseif cmd == 'sortkey' then
        run_sortkey(args)
    elseif cmd == 'xbag' or cmd == 'bagexclude' or cmd == 'xbags' then
        run_bag_exclude(args)
    elseif cmd == 'box' then
        run_box(args)
    elseif cmd == 'stop' then
        if running then stop_requested = true say('Stopping after the current move.')
        else say('Nothing running.') end
    elseif cmd == 'reset' then
        running, stop_requested = false, false
        say('State reset.')
    elseif cmd == 'bags' then
        local names = {}
        for _, b in ipairs(BAGS) do names[#names + 1] = b.name end
        say('Bags: ' .. table.concat(names, ', ') .. ', wardrobes (all wardrobes), all')
        local ex = excluded_bag_list()
        if #ex > 0 then say('Excluded (//tidy xbag): ' .. table.concat(ex, ', ')) end
    elseif cmd == 'debug' then
        debug_enabled = not debug_enabled
        say('Debug logging: ' .. (debug_enabled and 'ON' or 'OFF'))
    else
        local dry = false
        local parts = {}
        if cmd == 'dry' or cmd == 'preview' then
            dry = true
        elseif cmd ~= '' then
            parts[#parts + 1] = cmd
        end
        for _, a in ipairs(args) do parts[#parts + 1] = a end

        local text = table.concat(parts, ' ')
        local sources, err = parse_bags(text)
        if not sources then say(err) return end
        local ex = excluded_bag_list()
        if #ex > 0 then
            local implicit = text:match('^%s*$') or text:lower():match('^%s*all%s*$')
            if implicit or text:lower():find('wardrobes', 1, true) then
                say('Leaving excluded bags alone: ' .. table.concat(ex, ', ') .. ' (//tidy xbag to change).')
            end
        end
        run(sources, dry)
    end
end)

bind_sort_key(settings.sort_key)
windower.register_event('unload', function()
    unbind_sort_key(settings.sort_key)
end)

windower.register_event('zone change', function()
    if running then
        stop_requested = true
        dlog('Zone change: stopping run.')
    end
end)

windower.register_event('logout', function()
    stop_requested = true
    box:hide()
end)

windower.register_event('login', function()
    box_refresh_later(6)
end)

-- findAll refreshes its saved data when you zone; wait for it, and don't redo the work more than every 30 s.
windower.register_event('zone change', function()
    if truthy(settings.visible) and os.time() - last_refresh >= 30 then
        box_refresh_later(8)
    end
end)

local info = windower.ffxi.get_info and windower.ffxi.get_info()
if info and info.logged_in then box_refresh_later(2) end

-- Diagnostics: shows what the game itself sends when you click Sort, so it can be compared with Tidy's packet.
windower.register_event('outgoing chunk', function(id, data, modified, injected)
    if id == 0x3A then
        dlog(('OUTGOING 0x3A (%s), %d bytes: %s'):format(injected and 'injected' or 'from game', #data,
            (data:gsub('.', function(c) return ('%02X '):format(c:byte()) end))))
    end
end)
