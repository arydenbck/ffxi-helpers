_addon.name     = 'GeasFete'
_addon.author   = 'Aryden / Claude'
_addon.version  = '0.3.4'
_addon.commands = { 'geasfete', 'gf' }

-- GeasFete: tracks the Geas Fete NMs (Escha - Zi'Tah, Escha - Ru'Aun, Reisenjima) and what their pops need.
--   * tick off an NM when it is done (progress is kept per character)
--   * the Rollup / Shop tabs add up what the NMs still to do need, and compare it with what you hold
--   * what you hold = this character (live) + every other character it knows about (their GeasFete snapshots, or findall's files)
-- Key items (the Warder of Courage's nazar) belong to one character and cannot be traded, so only the character playing counts.

require('luau')
config = require('config')
local Frame = require('frame')
local core  = require('core')
local inv   = require('inv')
local view  = require('view')

local defaults = {
    visible = true,
    rows = 22,                         -- lines per page
    scan_secs = 5,                     -- how often the bags are looked at while the game is running
    wheel_invert = false,              -- true if the mouse wheel scrolls the wrong way (//gf wheel flips it)
    hide_done = false,                 -- zone tabs: leave ticked-off NMs out
    short_only = false,                -- Rollup / Shop tabs: only items you do not have enough of
    tab = 1,
    exclude = '',                      -- characters left out of the counts, comma separated (the Mules tab)
    chip_pad = 0.1,                    -- buttons are drawn this fraction of a line shorter than the text
    chip_dy = 0,                       -- pixels to nudge the button blocks down (negative = up)
    title_gap = 5,                     -- pixels of air between the title bar and the tab row
    pos = { x = 100, y = 300 },
    hud = {
        bg = { alpha = 250, red = 0, green = 0, blue = 0, visible = true },
        text = { font = 'Consolas', size = 12, stroke = { width = 1, alpha = 200, red = 0, green = 0, blue = 0 } },
        flags = { draggable = false },
        padding = 4,
    },
}
local settings = config.load(defaults)

-- ---------------------------------------------------------------- data
local ADDON = windower.addon_path or './'
local DATA_DIR = ADDON .. 'data/'
local FINDALL_DIR = ADDON .. '../findall/data/'

local function load_data()
    local f = loadfile(ADDON .. 'nms.lua')
    if not f then return nil end
    local ok, t = pcall(f)
    return ok and t or nil
end
local nm_data = load_data()
if not nm_data then
    windower.add_to_chat(167, '[GeasFete] nms.lua is missing or broken; the addon cannot start.')
    return
end
local list   = core.build(nm_data)
local wanted = core.wanted(list)
local kimap = {}
for name, w in pairs(wanted) do if w.ki then kimap[name] = true end end
local by_key = {}
for _, e in ipairs(list) do by_key[e.key] = e end

local function say(fmt, ...) windower.add_to_chat(207, '[GeasFete] ' .. string.format(fmt, ...)) end

-- ---------------------------------------------------------------- state
local me                                           -- the character playing
local state = core.new_state()
local index                                        -- item / key item ids for the names we care about
local live, kis = nil, {}                          -- this character's counts and key items
local snapshots, findall = {}, {}
local chars = {}
local exclude = {}
local last_snapshot, last_scan, last_findall = nil, -1000, -1000
local m = { list = list, zones = nm_data.zones, state = state, chars = chars, exclude = exclude, me = nil,
            plan = { need = {}, rows = {}, auto = {}, groups = {}, pending = 0 }, have = function() return 0 end, shop = {} }
local st = { tab = settings.tab or 1, page = 1, per_page = settings.rows or 22, status = '', folded = {}, hide_done = settings.hide_done,
             short_only = settings.short_only, picking = nil, collapsed = false, scroll = 0, confirm = nil }

local function parse_exclude()
    exclude = {}
    for n in tostring(settings.exclude or ''):gmatch('[^,]+') do exclude[n] = true end
    m.exclude = exclude
end
local function save_exclude()
    local t = {}
    for n in pairs(exclude) do t[#t + 1] = n end
    table.sort(t)
    settings.exclude = table.concat(t, ',')
    config.save(settings)
end
parse_exclude()

local function safe_name(n) return (tostring(n or '_unknown'):gsub('[^%w_%-]', '_')) end
local function progress_path(name) return DATA_DIR .. 'progress_' .. safe_name(name) .. '.lua' end
local function snapshot_path(name) return DATA_DIR .. 'inv_' .. safe_name(name) .. '.lua' end

local function save_state()
    if not me then return end
    pcall(windower.create_dir, DATA_DIR)
    local f = io.open(progress_path(me), 'w')
    if not f then return end
    f:write(core.serialize_state(state)); f:close()
end
local function load_state(name)
    local f = io.open(progress_path(name), 'r')
    local s
    if f then s = f:read('*a'); f:close() end
    state = core.deserialize_state(s)
    core.prune(state, list)
    m.state = state
end

local frame, lines, zones, spans, decor = nil, {}, {}, {}, {}
local shapes = {}
local images_ok, images = pcall(require, 'images')
local drag
local redraw

-- have / plan / shop from the current numbers
local function recompute()
    m.me = me
    m.chars = chars
    m.have, m.who = core.make_have(chars, kimap, kis, exclude)
    m.plan = core.plan(list, state, m.have)
    m.shop = core.shop(m.plan, m.have)
end

-- ---------------------------------------------------------------- bags
local function build_index()
    if index then return true end
    local ok, r = pcall(inv.index, wanted)
    if ok then index = r else index = nil end
    return index ~= nil
end

local function write_snapshot(counts)
    local text = inv.counts_text(counts)
    if text == last_snapshot then return end
    pcall(windower.create_dir, DATA_DIR)
    local f = io.open(snapshot_path(me), 'w')
    if not f then return end
    f:write(inv.snapshot_text(me, counts, os.time())); f:close()
    last_snapshot = text
end

local function rescan(with_findall)
    if not me or not build_index() then return end
    local counts = inv.scan_items(index)
    if counts then
        live = counts
        kis = inv.scan_kis(index)
        write_snapshot(counts)
    end
    snapshots = inv.read_snapshots(DATA_DIR)
    if with_findall or os.clock() - last_findall > 120 then
        findall = inv.read_findall(FINDALL_DIR, index)
        last_findall = os.clock()
    end
    chars = inv.collect(me, live, snapshots, findall)
    last_scan = os.clock()
    recompute()
end

-- ---------------------------------------------------------------- window
local W, CONTENT = view.W, view.CONTENT
local COL = { on = { 80, 170, 90, 210 }, off = { 60, 64, 76, 200 }, del = { 170, 60, 60, 210 }, warn = { 230, 150, 50, 225 }, rule = { 150, 165, 200, 150 } }
local function hide_decor() for _, sh in ipairs(shapes) do sh:hide() end end
local function place_decor()
    if not (frame and images_ok) then return end
    if not frame.visible then hide_decor(); return end
    if frame.w <= 0 or frame.h <= 0 or #lines == 0 then return end
    local tx = frame:origin()
    local charw, lineh = frame.w / W, frame.l
    local n = 0
    for _, d in ipairs(decor) do
        local line, c0, c1, kind, on = d[1], d[2], d[3], d[4], d[5]
        local col, x, y, w, h
        x, w = tx + (c0 + 2) * charw, (c1 - c0 + 1) * charw
        local top = frame.tops[line]
        if top then
            if kind == 'chip' then
                col = COL[on == true and 'on' or (on == 'del' and 'del') or (on == 'warn' and 'warn') or 'off']
                local pad = settings.chip_pad or 0.1
                h = (lineh - 1) * (1 - pad); y = top + ((lineh - 1) - h) / 2 + (settings.chip_dy or 0)
            elseif kind == 'rule' then
                col = COL.rule; h = 1; y = top + lineh / 2
            end
        end
        if col then
            n = n + 1
            local sh = shapes[n]
            if not sh then
                local ok, img = pcall(images.new, { color = { alpha = col[4], red = col[1], green = col[2], blue = col[3] },
                    size = { width = w, height = h }, pos = { x = x, y = y }, draggable = false })
                if not ok then images_ok = false; return end
                sh = img; shapes[n] = sh
            else
                sh:color(col[1], col[2], col[3]); sh:alpha(col[4]); sh:pos(x, y); sh:size(w, h)
            end
            sh:show()
        end
    end
    for i = n + 1, #shapes do shapes[i]:hide() end
end

redraw = function()
    if not frame then return end
    st.per_page = settings.rows or 22
    st.hide_done, st.short_only = settings.hide_done, settings.short_only
    local _pages
    lines, zones, spans, _pages, decor = view.layout(m, st)
    frame.cols, frame.fullcols, frame.shift = 2 + CONTENT, W, 0       -- the title bar ends in [X], so its text is the whole content wide
    local shown = {}
    for i, l in ipairs(lines) do
        shown[i] = view.paint(l .. string.rep(' ', CONTENT - #l), spans[i], 2, i == 1 and 0 or 2)
    end
    local body = {}
    for i = 2, #shown do body[i - 1] = shown[i] end
    frame:update(body, shown[1], {}, {})
    place_decor()
end

local function show_frame() if frame then frame:show(); redraw() end end
local function set_visible(v)
    settings.visible = v; config.save(settings)
    if frame then if v then show_frame() else frame:hide(); hide_decor() end end
end
local function set_collapsed(b)
    if b == nil then b = not st.collapsed end
    st.collapsed = b and true or false
    redraw()
end
local function note(msg) st.status = msg or ''; redraw() end

-- ---------------------------------------------------------------- actions (shared by the window and the console)
local actions = {}
local function mark_done(e, want)
    if (state.done[e.key] and true or false) == want then return false end
    core.toggle(state, e.key)
    save_state(); recompute()
    return true
end
function actions.toggle(key)
    local e = by_key[key]; if not e then return end
    local now = core.toggle(state, key)
    save_state(); recompute()
    note(e.name .. (now and ' done' or ' reopened'))
end
function actions.pick(key) st.picking = (st.picking ~= key) and key or nil; redraw() end
function actions.setpick(key, name)
    local e = by_key[key]; if not e then return end
    local ok, r = core.set_pick(state, e, (name ~= nil and name ~= '') and name or nil)
    st.picking = nil
    if not ok then note(r); return end
    save_state(); recompute()
    note(e.name .. ': ' .. (r == 'auto' and 'item chosen for you' or r))
end
function actions.fold(fk) st.folded[fk] = not st.folded[fk] or nil; redraw() end
local function fold_zone(on)
    local zone = m.zones[st.tab]; if not zone then return end
    for _, e in ipairs(list) do if e.zone == zone then st.folded[zone .. '|' .. e.tier .. '|' .. e.level] = on or nil end end
    redraw()
end
function actions.foldall() fold_zone(true) end
function actions.openall() fold_zone(false) end
function actions.hidedone() settings.hide_done = not settings.hide_done; config.save(settings); redraw() end
function actions.shortonly() settings.short_only = not settings.short_only; st.scroll = 0; config.save(settings); redraw() end
function actions.tab(i)
    st.tab = i; st.scroll = 0; st.picking = nil; st.confirm = nil; settings.tab = i; config.save(settings)
    if view.tab_kind(m, i) == 'mules' then rescan(true) end
    redraw()
end
function actions.mule(name)
    if exclude[name] then exclude[name] = nil else exclude[name] = true end
    save_exclude(); recompute(); redraw()
end
function actions.rescan() rescan(true); note('rescanned') end
function actions.prev() st.scroll = math.max(0, (st.scroll or 0) - (settings.rows or 22)); redraw() end
function actions.next() st.scroll = (st.scroll or 0) + (settings.rows or 22); redraw() end        -- the view clamps it to the end

-- ticking a whole group / clearing it / clearing everything (the destructive two need a second click)
local function group_of(fk)
    local out = {}
    for _, e in ipairs(list) do if e.zone .. '|' .. e.tier .. '|' .. e.level == fk then out[#out + 1] = e end end
    return out
end
function actions.completegroup(fk)
    local n = 0
    for _, e in ipairs(group_of(fk)) do if not state.done[e.key] then state.done[e.key] = true; n = n + 1 end end
    save_state(); recompute()
    note(n .. ' NM' .. (n == 1 and '' or 's') .. ' ticked off')
end
function actions.cleargroup(fk)
    if st.confirm ~= 'g:' .. fk then st.confirm = 'g:' .. fk; redraw(); return end
    st.confirm = nil
    local n = 0
    for _, e in ipairs(group_of(fk)) do if state.done[e.key] then state.done[e.key] = nil; n = n + 1 end end
    save_state(); recompute()
    note(n .. ' NM' .. (n == 1 and '' or 's') .. ' reopened')
end
function actions.clearall()
    if st.confirm ~= 'all' then st.confirm = 'all'; redraw(); return end
    st.confirm = nil
    local n = 0
    for _, e in ipairs(list) do if state.done[e.key] then state.done[e.key] = nil; n = n + 1 end end
    save_state(); recompute()
    note(n .. ' NM' .. (n == 1 and '' or 's') .. ' reopened (every zone)')
end
function actions.min() set_collapsed() end   -- the [-] / [+] button toggles
function actions.close() set_visible(false) end
actions['none'] = function() end

-- ---------------------------------------------------------------- mouse
local function hit(mx, my)
    if not (frame and frame.visible) then return nil end
    frame:fit()
    if frame.w <= 0 or frame.h <= 0 or #lines == 0 then return nil end
    local tx, ty = frame:origin()
    local charw, lineh = frame.w / W, frame.l
    if mx < tx or my < ty then return nil end
    local line
    for k = 1, #lines do
        local top = frame.tops[k]
        if top and my >= top and my < top + lineh then line = k; break end
    end
    if not line then return nil end
    local col = math.floor((mx - tx) / charw) - 2
    for _, z in ipairs(zones[line] or {}) do
        if col >= z[1] and col <= z[2] then return z[3], z[4], z[5] end
    end
    return nil
end

-- Every click on the window is ours: a press is swallowed along with its release, and right / middle clicks and the wheel over
-- the window never reach the game either.
local swallow = {}
windower.register_event('mouse', function(mtype, x, y, delta, blocked)
    if mtype == 0 then
        if drag and frame then frame:move(x - drag.dx, y - drag.dy); place_decor(); return true end
        return
    end
    local over = frame and frame:contains(x, y)
    if mtype == 1 then                                      -- left pressed
        if blocked or not over then return end
        swallow[1] = true
        local action, a1, a2 = hit(x, y)
        if action and actions[action] then
            st.status = ''
            if action ~= 'clearall' and action ~= 'cleargroup' then st.confirm = nil end
            local ok, err = pcall(actions[action], a1, a2)
            if not ok then st.status = 'error: ' .. tostring(err); redraw() end
            return true
        end
        local fx, fy = frame:rect()
        drag = { dx = x - fx, dy = y - fy }
        return true
    elseif mtype == 2 then                                  -- left released
        if drag then
            drag = nil
            local fx, fy = frame:rect(); settings.pos.x, settings.pos.y = fx, fy; config.save(settings)
        end
        if swallow[1] then swallow[1] = nil; return true end
    elseif mtype == 3 or mtype == 5 then                    -- right / middle pressed over the window: not for the game
        if over and not blocked then swallow[mtype] = true; return true end
    elseif mtype == 4 or mtype == 6 then                    -- ... and their releases
        local d = mtype - 1
        if swallow[d] then swallow[d] = nil; return true end
    elseif mtype == 7 then                                  -- wheel over the window scrolls it, and must not zoom the camera
        if over and not blocked then
            if not st.collapsed then
                st.scroll = math.max(0, (st.scroll or 0) - (tonumber(delta) or 0) * 3 * (settings.wheel_invert and -1 or 1))       -- up (positive) = earlier lines
                redraw()
            end
            return true
        end
    end
end)

-- ---------------------------------------------------------------- events
local function ensure_frame()
    if frame then return end
    local look = {}
    for k, v in pairs(settings.hud) do look[k] = v end
    frame = Frame.new(look, { x = settings.pos.x, y = settings.pos.y })
    frame:set_alpha((settings.hud.bg and settings.hud.bg.alpha) or 250)
    frame:set_size((settings.hud.text and settings.hud.text.size) or 12)
    frame:set_gap(settings.title_gap or 5)
end

local function player_name()
    local p = windower.ffxi.get_player()
    return p and p.name or nil
end
local function switch_character(name)
    if not name or name == me then return end
    if me then save_state() end
    me = name
    live, kis, last_snapshot = nil, {}, nil
    load_state(me)
    st.picking = nil; st.confirm = nil
    rescan(true)
    redraw()
end

windower.register_event('load', function()
    ensure_frame()
    parse_exclude()
    me = nil
    recompute()
    switch_character(player_name())
    if settings.visible then show_frame() else redraw() end
end)
windower.register_event('login', function(name)
    switch_character(player_name() or name)
    if coroutine.schedule then coroutine.schedule(function() rescan(true); redraw() end, 3) end
end)
windower.register_event('logout', function() save_state() end)
windower.register_event('unload', function()
    save_state(); config.save(settings)
    for _, sh in ipairs(shapes) do sh:destroy() end
    shapes = {}
    if frame then frame:destroy(); frame = nil end
end)
windower.register_event('prerender', function()
    if not frame then return end
    if frame.visible and frame:fit() then redraw() end
    if me and os.clock() - last_scan >= (settings.scan_secs or 5) then
        rescan(false)
        if frame.visible then redraw() end
    end
end)

-- ---------------------------------------------------------------- console
local function find_one(text)
    local hits = core.find(list, text)
    if #hits == 0 then say('no NM called "%s"', text); return nil end
    if #hits > 1 then
        local n = {}
        for i, e in ipairs(hits) do if i <= 8 then n[#n + 1] = e.name end end
        say('"%s" matches %d NMs (%s%s): be more specific', text, #hits, table.concat(n, ', '), #hits > 8 and ', ...' or '')
        return nil
    end
    return hits[1]
end

local function zone_for(text)
    local want = core.norm(text)
    for _, z in ipairs(m.zones) do
        if core.norm(z) == want or core.norm(view.short_zone(z)) == want or core.norm(z):find(want, 1, true) then return z end
    end
end

local function write_diag()
    pcall(windower.create_dir, DATA_DIR)
    local f = io.open(DATA_DIR .. 'geasfete_debug.log', 'w')
    if not f then say('could not write data/geasfete_debug.log'); return end
    local function w(fmt, ...) f:write(string.format(fmt, ...) .. '\n') end
    w('GeasFete %s debug log  %s', _addon.version, os.date('%Y-%m-%d %H:%M:%S'))
    w('character: %s', tostring(me))
    build_index()
    if index then
        local n_items, n_kis = 0, 0
        for _ in pairs(index.items) do n_items = n_items + 1 end
        for _ in pairs(index.kis) do n_kis = n_kis + 1 end
        w('names resolved: %d item ids, %d key item ids', n_items, n_kis)
        w('names NOT found in the game resources (%d): %s', #index.missing, table.concat(index.missing, ', '))
        if index.fuzzy and #index.fuzzy > 0 then w('matched by abbreviation (%d): %s', #index.fuzzy, table.concat(index.fuzzy, '; ')) end
    else
        w('item index could not be built')
    end
    w('')
    w('characters counted:')
    for name, c in pairs(chars) do
        local n = 0
        for _, q in pairs(c.counts) do n = n + q end
        w('  %-18s %-9s %d pop items %s', name, c.src, n, exclude[name] and '(left out)' or '')
    end
    w('')
    w('findall folder: %s', FINDALL_DIR)
    local ok, files = pcall(windower.get_dir, FINDALL_DIR)
    if ok and type(files) == 'table' then
        w('files: %s', table.concat(files, ', '))
        for _, fname in ipairs(files) do
            if type(fname) == 'string' and fname:match('%.lua$') then
                local fh = io.open(FINDALL_DIR .. fname, 'r')
                local s = fh and fh:read('*a'); if fh then fh:close() end
                local t = s and core.sandbox_load(s, { T = function(x) return x end, S = function(x) return x end })
                local counts, stacks = nil, 0
                if t and index then counts, stacks = inv.read_findall_file(FINDALL_DIR .. fname, index) end
                w('  %s: %s, %d item stacks found', fname, t and 'loads' or 'does NOT load as a Lua table', stacks or 0)
                if t and (stacks or 0) == 0 then
                    w('    shape of the file:')
                    for _, l in ipairs(inv.describe(t)) do w('      %s', l) end
                end
            end
        end
    else
        w('the findall data folder could not be listed (is the findall addon installed?)')
    end
    f:close()
    say('wrote data/geasfete_debug.log inside the GeasFete folder; send it to me if mule counts look wrong')
end

local pending_reset, pending_reset_time
local HELP = {
    '//gf                     show / hide the window',
    '//gf done <nm>           tick an NM off            //gf undo <nm>   reopen it',
    '//gf pick <nm>: <item>   choose a Tier I item (or "auto")   e.g. //gf pick Wepwawet: Silk Cloth',
    '//gf need                print what you are still short of',
    '//gf have <item>         who holds an item',
    '//gf mules               list the characters counted    //gf exclude|include <name>',
    '//gf scan                look at the bags and the mules now',
    '//gf reset <zone|all>    clear ticks (asks you to repeat it)',
    '//gf wheel               flip the mouse wheel\'s scroll direction',
    '//gf diag                write data/geasfete_debug.log',
    '//gf min|max|show|hide|pos x y|size n|rows n',
}

windower.register_event('addon command', function(cmd, ...)
    local a = { ... }
    cmd = cmd and cmd:lower() or ''
    local rest = table.concat(a, ' ')
    if cmd == '' or cmd == 'toggle' then set_visible(not settings.visible)
    elseif cmd == 'show' then set_visible(true)
    elseif cmd == 'hide' then set_visible(false)
    elseif cmd == 'min' then set_collapsed(true)
    elseif cmd == 'max' then set_collapsed(false)
    elseif cmd == 'done' or cmd == 'undo' then
        local e = find_one(rest); if not e then return end
        if mark_done(e, cmd == 'done') then say('%s %s', e.name, cmd == 'done' and 'done' or 'reopened') else say('%s was already %s', e.name, cmd == 'done' and 'done' or 'open') end
        redraw()
    elseif cmd == 'pick' then
        local nm, item = rest:match('^(.-)%s*[:=]%s*(.*)$')
        if not nm then say('usage: //gf pick <nm>: <item>   (or  <nm>: auto)'); return end
        local e = find_one(nm); if not e then return end
        local ok, r = core.set_pick(state, e, item)
        if not ok then say('%s', r); return end
        save_state(); recompute(); redraw()
        say('%s: %s', e.name, r == 'auto' and 'item chosen for you' or r)
    elseif cmd == 'need' or cmd == 'short' then
        local n = 0
        for _, r in ipairs(m.shop) do
            if r.short > 0 then n = n + 1; say('%-30s need %d  have %d  short %d', r.name, r.need, r.have, r.short) end
        end
        if n == 0 then say(#m.shop == 0 and 'nothing left to do' or 'you hold everything that is still needed') end
    elseif cmd == 'have' then
        local want, found = core.norm(rest), 0
        if want == '' then say('usage: //gf have <item>'); return end
        for name in pairs(wanted) do
            if core.norm(name):find(want, 1, true) then
                found = found + 1
                if kimap[name] then say('%s (key item): %s', name, kis[name] and 'yes' or 'no')
                else
                    local _, who = core.make_have(chars, kimap, kis, exclude)
                    local parts = {}
                    for _, w in ipairs(who(name)) do parts[#parts + 1] = string.format('%s %d%s', w.char, w.n, w.excluded and ' (left out)' or '') end
                    say('%s: %s', name, #parts > 0 and table.concat(parts, ', ') or 'nobody has any')
                end
            end
        end
        if found == 0 then say('no pop item matches "%s"', rest) end
    elseif cmd == 'mules' or cmd == 'chars' then
        local names = {}
        for name in pairs(chars) do names[#names + 1] = name end
        table.sort(names)
        if #names == 0 then say('no character data yet') end
        for _, name in ipairs(names) do say('%s  (%s)%s', name, chars[name].src, exclude[name] and '  left out' or '') end
    elseif cmd == 'exclude' or cmd == 'include' then
        local name
        for n in pairs(chars) do if core.norm(n) == core.norm(rest) then name = n end end
        if not name then say('no character called "%s" (//gf mules lists them)', rest); return end
        if cmd == 'exclude' then exclude[name] = true else exclude[name] = nil end
        save_exclude(); recompute(); redraw()
        say('%s %s', name, cmd == 'exclude' and 'left out of the counts' or 'counted again')
    elseif cmd == 'scan' then rescan(true); redraw(); say('scanned')
    elseif cmd == 'reset' then
        local target = rest:lower()
        if target == '' then say('usage: //gf reset <zone|all>'); return end
        local zone
        if target ~= 'all' then
            zone = zone_for(target)
            if not zone then say('no zone called "%s"', rest); return end
        end
        if pending_reset ~= target or not pending_reset_time or os.time() - pending_reset_time > 15 then
            pending_reset, pending_reset_time = target, os.time()
            say('this clears the ticks for %s on %s. Send the same command again within 15 seconds to do it.', zone or 'every zone', me or 'this character')
            return
        end
        pending_reset = nil
        local n = 0
        for _, e in ipairs(list) do
            if (not zone or e.zone == zone) and state.done[e.key] then state.done[e.key] = nil; n = n + 1 end
        end
        save_state(); recompute(); redraw()
        say('%d NM%s reopened', n, n == 1 and '' or 's')
    elseif cmd == 'wheel' then
        settings.wheel_invert = not settings.wheel_invert; config.save(settings)
        say('mouse wheel scroll direction %s', settings.wheel_invert and 'reversed' or 'normal')
    elseif cmd == 'diag' then write_diag()
    elseif cmd == 'pos' then
        local x, y = tonumber(a[1]), tonumber(a[2])
        if not (x and y) then say('usage: //gf pos <x> <y>'); return end
        settings.pos.x, settings.pos.y = x, y; if frame then frame:move(x, y) end; config.save(settings)
    elseif cmd == 'size' then
        local n = tonumber(a[1]); if not n then say('usage: //gf size <points> (default 12)'); return end
        settings.hud.text.size = math.floor(n); if frame then frame:set_size(settings.hud.text.size); redraw() end; config.save(settings)
    elseif cmd == 'rows' then
        local n = tonumber(a[1]); if not n then say('usage: //gf rows <lines per page> (default 22)'); return end
        settings.rows = math.max(5, math.min(60, math.floor(n))); config.save(settings); redraw()
    else
        for _, l in ipairs(HELP) do say('%s', l) end
    end
end)
