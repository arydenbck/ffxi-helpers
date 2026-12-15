_addon.name     = 'ToDo'
_addon.author   = 'Aryden / Claude'
_addon.version  = '0.7.0'
_addon.commands = { 'todo', 'td' }

-- ToDo: a simple to-do list window. Items can be ticked off, deleted, reordered and nested (sub-items).
-- Add items from the console (//todo add ...) or the in-window text box. The list is kept per character or
-- shared by every character (//todo share).

require('luau')
config = require('config')
local Frame = require('frame')
local model = require('model')
local view  = require('view')

local defaults = {
    visible = true,
    shared = false,                    -- false: each character has its own list; true: one list for all characters
    rows = 15,                         -- items per page
    chip_pad = 0.1,                    -- buttons are drawn this fraction of a line shorter than the text (//todo chip)
    right_gap = 5,                     -- pixels between the entry text and the button area
    row_gap = 3,                       -- pixels of air between entries
    title_gap = 5,                     -- pixels of air between the title bar and the tab row
    chip_dy = 0,                       -- pixels to nudge the button blocks down (negative = up)
    alpha_v2 = false,                  -- false until the background has been made 10% more solid once
    pos = { x = 100, y = 300 },
    hud = {
        bg = { alpha = 250, red = 0, green = 0, blue = 0, visible = true },
        text = { font = 'Consolas', size = 12, stroke = { width = 1, alpha = 200, red = 0, green = 0, blue = 0 } },
        flags = { draggable = false },
        padding = 4,
    },
}
local settings = config.load(defaults)
if not settings.alpha_v2 then settings.alpha_v2 = true; settings.hud.bg.alpha = 250; config.save(settings) end   -- 225 -> 250 (10% more opaque)

local ws = model.new_ws()
local list = ws.tabs[1]          -- the open tab
local function use(i) ws.active = math.max(1, math.min(i, #ws.tabs)); list = ws.tabs[ws.active] end
local st = { input = nil, page = 1, per_page = settings.rows or 15, status = '', shared = settings.shared }
local frame, lines, zones, spans, decor, gaps = nil, {}, {}, {}, {}, {}
local shapes = {}
local images_ok, images = pcall(require, 'images')
local drag, shift, caps = nil, false, false
local who = '_unknown'

local function say(fmt, ...) windower.add_to_chat(207, '[ToDo] ' .. string.format(fmt, ...)) end

-- ---------------------------------------------------------------- storage
local function file_for(shared, name)
    local base = (windower.addon_path or './') .. 'data/'
    return base .. (shared and 'shared' or ((name or who):gsub('[^%w_%-]', '_'))) .. '.txt'
end
local function save()
    pcall(windower.create_dir, (windower.addon_path or './') .. 'data')
    local f = io.open(file_for(settings.shared), 'w')
    if not f then return false end
    f:write(model.serialize_ws(ws)); f:close(); return true
end
local function load_list(shared, name)
    local f = io.open(file_for(shared, name), 'r')
    if not f then return nil end
    local s = f:read('*a'); f:close()
    return model.deserialize_ws(s)
end
local function reload()
    ws = load_list(settings.shared) or model.new_ws()
    use(ws.active)
    st.page = 1; st.confirm = nil
end

-- ---------------------------------------------------------------- window
local W, CONTENT = view.W, view.CONTENT

local function stamp() return ws.updated and os.date('%m/%d %H:%M', ws.updated) or nil end

-- Coloured blocks behind the tabs and buttons, and the thin line under the tabs: small images created after the window's own
-- background, so they draw above it and below the text (the same way Tally's settings tabs are drawn).
local COL = { on = { 80, 170, 90, 210 }, off = { 60, 64, 76, 200 }, del = { 170, 60, 60, 210 }, warn = { 230, 150, 50, 225 }, rule = { 150, 165, 200, 150 }, rule2 = { 150, 165, 200, 75 } }
-- Geometry comes from the frame: frame.tops[k] is the top of line k's glyph cell, frame.l the line pitch.
local function line_y(k) return frame.tops[k] end
local function body_lineh() return frame.l end
local function hide_decor() for _, sh in ipairs(shapes) do sh:hide() end end
local function place_decor()
    if not (frame and images_ok) then return end
    if not frame.visible then hide_decor(); return end
    if frame.w <= 0 or frame.h <= 0 or #lines == 0 then return end
    local tx, ty = frame:origin()
    local charw, lineh = frame.w / W, body_lineh()
    local n = 0
    for _, d in ipairs(decor) do
        local line, c0, c1, kind, on = d[1], d[2], d[3], d[4], d[5]
        local col, x, y, w, h
        x, w = tx + (c0 + 2) * charw, (c1 - c0 + 1) * charw + ((kind == 'rule' or kind == 'rule2') and frame.shift or 0)
        if kind == 'chip' then
            col = COL[on == true and 'on' or (on == 'del' and 'del') or (on == 'warn' and 'warn') or 'off']
            local pad = settings.chip_pad or 0.1
            h = (lineh - 1) * (1 - pad); y = line_y(line) + ((lineh - 1) - h) / 2 + (settings.chip_dy or 0)
        elseif kind == 'rule' then
            col = COL.rule; h = 1; y = line_y(line) + lineh / 2
        elseif kind == 'rule2' then                        -- between entries: the same line, half as strong, on the boundary between two lines
            col = COL.rule2; h = 1; y = line_y(line) - (frame.extra[line] or 0) / 2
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

local function redraw()
    if not frame then return end
    st.per_page = settings.rows or 15; st.shared = settings.shared
    st.updated = stamp(); st.sorted = list.sorted
    st.tabnames = {}; for i, tb in ipairs(ws.tabs) do st.tabnames[i] = tb.name end
    st.active = ws.active
    local _pages
    lines, zones, spans, _pages, decor, gaps = view.layout(list, st)
    -- Rows: the entry text and the button area are two text objects, so the buttons can sit a few pixels further right.
    local shown, right = {}, {}
    local gapx = settings.right_gap or 5
    frame.cols, frame.fullcols, frame.shift = 2 + 55, W, gapx      -- the title bar's left text is its margin plus 55 characters
    for i, l in ipairs(lines) do
        local padded = l .. string.rep(' ', CONTENT - #l)
        local split
        if i == 1 then split = 55
        else for _, z in ipairs(zones[i] or {}) do if z[3] == 'up' then split = 47 end end end
        if split then
            local ls, rs = {}, {}
            for _, s in ipairs(spans[i] or {}) do
                if s[1] < split then ls[#ls + 1] = { s[1], math.min(s[2], split - 1), s[3] } end
                if s[2] >= split then rs[#rs + 1] = { math.max(s[1], split) - split, s[2] - split, s[3] } end
            end
            shown[i] = view.paint(padded:sub(1, split), ls, 2, 0)
            right[i] = { col = split, text = view.paint(padded:sub(split + 1), rs, 0, 2) }
        else
            shown[i] = view.paint(padded, spans[i], 2)
        end
    end
    local body, extra = {}, {}
    for i = 2, #shown do body[i - 1] = shown[i]; if gaps[i] then extra[i] = settings.row_gap or 3 end end
    frame:update(body, shown[1], extra, right)
    place_decor()
end

local function show_frame() if frame then frame:show(); redraw() end end

-- Minimized (title bar only) or expanded is the same on every character. Windower keeps settings per character, so the flag
-- lives in its own small file that all characters read: data/ui_state.txt.
local UI_STATE = (windower.addon_path or './') .. 'data/ui_state.txt'
local function ui_read()
    local f = io.open(UI_STATE, 'r'); if not f then return false end
    local s = f:read('*a'); f:close()
    st.collapsed = s:match('collapsed=(%d)') == '1'
    return true
end
local function ui_write()
    pcall(windower.create_dir, (windower.addon_path or './') .. 'data')
    local f = io.open(UI_STATE, 'w'); if not f then return end
    f:write('collapsed=' .. (st.collapsed and 1 or 0) .. '\n'); f:close()
end
local function set_collapsed(b)
    if b == nil then b = not st.collapsed end
    st.collapsed = b and true or false
    if st.collapsed then st.input = nil; st.confirm = nil end        -- nothing to type into while it is a title bar
    ui_write(); redraw()
end
local function set_visible(v)
    settings.visible = v; config.save(settings)
    if not v then st.input = nil end                       -- a hidden window must not keep swallowing the keyboard
    if frame then if v then show_frame() else frame:hide(); hide_decor() end end
end

-- every recorded change stamps the list; quiet = true for things that are not edits (opening a tab, switching lists)
local function changed(msg, quiet)
    st.status = msg or ''
    if not quiet then ws.updated = os.time() end
    save(); redraw()
end

local function fail(why) st.status = why or ''; redraw(); return false end

-- ---------------------------------------------------------------- actions (shared by the window and the console)
local actions = {}
function actions.toggle(p) local ok, e = model.toggle(list, p); if ok == nil then return fail(e) end changed(model.path_str(p) .. (ok and ' done' or ' reopened')) end
function actions.fold(p) local f, e = model.fold(list, p); if f == nil then return fail(e) end changed(nil, true) end   -- view only: no "Updated" change
function actions.del(p) local ok, e = model.remove(list, p); if not ok then return fail(e) end changed('deleted ' .. model.path_str(p)) end
local function locked(p) if list.sorted and #p == 1 then fail('top-level entries are in priority order: click Sort priority to turn it off before reordering'); return true end end
function actions.up(p) if locked(p) then return end local np, e = model.move(list, p, -1); if not np then return fail(e) end changed('moved to ' .. model.path_str(np)) end
function actions.down(p) if locked(p) then return end local np, e = model.move(list, p, 1); if not np then return fail(e) end changed('moved to ' .. model.path_str(np)) end
actions['in'] = function(p) if locked(p) then return end local np, e = model.indent(list, p); if not np then return fail(e) end changed('now ' .. model.path_str(np)) end
function actions.out(p) local np, e = model.outdent(list, p); if not np then return fail(e) end changed('now ' .. model.path_str(np)) end
function actions.sub(p) if not model.get(list, p) then return fail('no item') end st.input = { mode = 'sub', buf = '', path = p }; redraw() end
function actions.edit(p) local n = model.get(list, p); if not n then return fail('no item') end st.input = { mode = 'edit', buf = n.text, path = p }; redraw() end
function actions.add() st.input = { mode = 'add', buf = '' }; redraw() end
function actions.clear() local n = model.clear_done(list); changed(n .. ' done item' .. (n == 1 and '' or 's') .. ' cleared') end
function actions.prev() st.page = math.max(1, st.page - 1); redraw() end
function actions.next() st.page = st.page + 1; redraw() end
function actions.tab(i) if not ws.tabs[i] then return end use(i); st.page = 1; st.input = nil; changed(nil, true) end
function actions.newtab() st.input = { mode = 'tab', buf = '' }; redraw() end
function actions.rename() st.input = { mode = 'rename', buf = list.name }; redraw() end
function actions.tableft() local j, e = model.tab_move(ws, ws.active, -1); if not j then return fail(e) end use(ws.active); changed('tab moved left') end
function actions.tabright() local j, e = model.tab_move(ws, ws.active, 1); if not j then return fail(e) end use(ws.active); changed('tab moved right') end
function actions.deltab()
    if st.confirm ~= 'deltab' then st.confirm = 'deltab'; st.status = 'click Delete again to remove "' .. list.name .. '" and its items'; redraw(); return end
    st.confirm = nil
    local ok, e = model.tab_remove(ws, ws.active); if not ok then return fail(e) end
    use(ws.active); st.page = 1; changed('tab deleted')
end
function actions.none() end
function actions.sortpri() list.sorted = (not list.sorted) or nil; changed(list.sorted and 'sorted by priority (numbers unchanged; click Sort priority again for the original order)' or 'original order') end
function actions.pri(p) local v, e = model.cycle_priority(list, p); if not v then return fail(e) end changed(model.path_str(p) .. ': ' .. v .. ' priority') end
function actions.close() set_visible(false) end
function actions.min() set_collapsed() end

local function set_shared(on)
    if on == settings.shared then return end
    save()                                                         -- the old list stays in its file
    settings.shared = on
    local existing = load_list(on)
    if existing then ws = existing; use(ws.active) else save() end              -- nothing shared yet: the current list becomes it
    st.page = 1; config.save(settings)
    changed(on and 'one list for all characters' or 'a list per character', true)
end
function actions.share() set_shared(not settings.shared) end

local function commit_input()
    local inp = st.input; if not inp then return end
    local ok, e
    if inp.mode == 'tab' then
        ok, e = model.tab_add(ws, inp.buf); st.input = nil
        if not ok then return fail(e) end
        use(ok); st.page = 1; return changed('tab added')
    elseif inp.mode == 'rename' then
        ok, e = model.tab_rename(ws, ws.active, inp.buf); st.input = nil
        if not ok then return fail(e) end
        return changed('tab renamed')
    end
    if inp.mode == 'add' then ok, e = model.add(list, inp.buf)
    elseif inp.mode == 'sub' then ok, e = model.add(list, inp.buf, inp.path)
    else ok, e = model.edit(list, inp.path, inp.buf) end
    st.input = nil
    if not ok then return fail(e) end
    if inp.mode ~= 'edit' then st.page = math.huge end                  -- show the page the new entry is on (the layout clamps it)
    changed(inp.mode == 'edit' and 'saved' or ('added ' .. model.path_str(ok)))
end

-- ---------------------------------------------------------------- keyboard (only while the text box is open)
local KEYS = {}
do
    local function put(dik, lo, up) KEYS[dik] = { lo, up or lo:upper() } end
    local function row(str, first) for i = 1, #str do put(first + i - 1, str:sub(i, i)) end end
    row('qwertyuiop', 16); row('asdfghjkl', 30); row('zxcvbnm', 44)
    local nums, syms = '1234567890', '!@#$%^&*()'
    for i = 1, 10 do put(1 + i, nums:sub(i, i), syms:sub(i, i)) end
    put(12, '-', '_'); put(13, '=', '+'); put(26, '[', '{'); put(27, ']', '}'); put(39, ';', ':'); put(40, "'", '"')
    put(41, '`', '~'); put(43, '\\', '|'); put(51, ',', '<'); put(52, '.', '>'); put(53, '/', '?'); put(57, ' ', ' ')
end
local function is_letter(c) return c:match('%a') ~= nil end

local held = {}               -- keys whose press was swallowed
local function on_key(dik, pressed)
    if dik == 42 or dik == 54 then shift = pressed end
    if dik == 58 and pressed then caps = not caps end
    if not pressed and held[dik] then held[dik] = nil; return true end   -- the release of a key we took (Enter closes the box on press; its release must not reach the game)
    if not st.input or not (frame and frame.visible) then return false end
    if pressed then held[dik] = true end
    if pressed then
        if dik == 1 then st.input = nil; redraw()
        elseif dik == 28 or dik == 156 then commit_input()
        elseif dik == 14 then st.input.buf = st.input.buf:sub(1, -2); redraw()
        elseif KEYS[dik] then
            local k = KEYS[dik]
            local up = shift
            if is_letter(k[1]) and caps then up = not up end
            if #st.input.buf < 120 then st.input.buf = st.input.buf .. (up and k[2] or k[1]) end
            redraw()
        end
    end
    return true                                                    -- the game never sees keys typed into the box
end
-- If anything in the key handler ever fails, the key must still not reach the game while the text box is open (a handler that
-- errors returns nothing, and the game then moves the character with the letters you type).
local err_said = false
windower.register_event('keyboard', function(dik, pressed, flags, blocked)
    local was_open = st.input ~= nil
    local ok, r = pcall(on_key, dik, pressed)
    if not ok then
        if not err_said then err_said = true; say('key handler error: %s', tostring(r)) end
        if was_open then return true end
        return
    end
    if r then return true end
end)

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
    local r = frame.right[line]
    if r then                                                  -- the right-hand part sits frame.shift pixels further right, with a gap before it
        if col >= r.col then
            col = math.floor((mx - frame.shift - tx) / charw) - 2
            if col < r.col then return nil end
        end
    end
    for _, z in ipairs(zones[line] or {}) do
        if col >= z[1] and col <= z[2] then return z[3], z[4] end
    end
    return nil
end

local swallow = {}          -- buttons whose press we took, so their release (and the game's click) is taken too
windower.register_event('mouse', function(mtype, x, y, delta, blocked)
    if mtype == 0 then
        if drag and frame then frame:move(x - drag.dx, y - drag.dy); place_decor(); return true end
        return
    end
    local over = frame and frame:contains(x, y)
    if mtype == 1 then                                      -- left pressed
        if blocked or not over then return end
        swallow[1] = true
        local action, path = hit(x, y)
        if action and actions[action] then
            if action ~= 'deltab' then st.confirm = nil end
            actions[action](path); return true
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
    elseif mtype == 7 then                                  -- wheel over the window must not zoom the camera
        if over and not blocked then return true end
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

local function who_am_i()
    local p = windower.ffxi.get_player()
    return p and p.name or nil
end
local function switch_character(name)
    if not name or name == who then return end
    if who ~= '_unknown' then save() end
    who = name
    reload(); redraw()
end

windower.register_event('load', function()
    ensure_frame()
    if not ui_read() then ui_write() end
    who = who_am_i() or '_unknown'
    reload()
    if settings.visible then show_frame() else redraw() end
end)
windower.register_event('login', function(name)
    switch_character(who_am_i() or name)
    if ui_read() then redraw() end                    -- the shared minimized/expanded flag follows you to the next character
    if coroutine.schedule then coroutine.schedule(function() if ui_read() then redraw() end end, 3) end
end)
windower.register_event('logout', function() save() end)
windower.register_event('unload', function() save(); config.save(settings); for _, sh in ipairs(shapes) do sh:destroy() end shapes = {}; if frame then frame:destroy(); frame = nil end end)
windower.register_event('prerender', function() if frame and frame.visible and frame:fit() then redraw() end end)

-- ---------------------------------------------------------------- console
local HELP = {
    '//todo               show / hide the window',
    '//todo add <text>    add an item          //todo sub <n> <text>   add a sub-item (n like 2 or 2.1)',
    '//todo done <n>      tick / untick        //todo del <n>          delete',
    '//todo up|down <n>   reorder              //todo in|out <n>       nest under the item above / back out',
    '//todo edit <n> <text>   change the text  //todo clear            remove done items',
    '//todo tab [n|name]  list / open tabs;  //todo tab add|rename <name>, tab del, tab left|right',
    '//todo pri <n> high|medium|low   set the priority of an item (the H / M / L letter at the left of a row cycles it)',
    '//todo sort          show the open tab in priority order (numbers stay the same; again = original order)',
    '//todo list          print the list       //todo share [on|off]   one list for all characters / per character',
    '//todo min|max       shrink the window to its title bar / expand it (the [-] / [+] in the title bar)',
    '//todo show|hide|pos x y|size n|rows n',
}
local function path_arg(s)
    local p = model.parse_path(s)
    if not p then say('give an item number like 2 or 2.1'); return nil end
    if not model.get(list, p) then say('no item %s', s); return nil end
    return p
end
local function run(name, p) if actions[name] then actions[name](p); if st.status ~= '' then say('%s', st.status) end end end

windower.register_event('addon command', function(cmd, ...)
    local a = { ... }
    cmd = cmd and cmd:lower() or ''
    if cmd == '' or cmd == 'toggle' then set_visible(not settings.visible)
    elseif cmd == 'min' or cmd == 'minimize' or cmd == 'collapse' then set_collapsed(true); say('minimized ([+] or //todo max brings it back)')
    elseif cmd == 'max' or cmd == 'maximize' or cmd == 'expand' then set_collapsed(false); say('expanded')
    elseif cmd == 'show' then set_visible(true)
    elseif cmd == 'hide' then set_visible(false)
    elseif cmd == 'add' then
        local ok, e = model.add(list, table.concat(a, ' '))
        if not ok then say('%s', e or 'usage: //todo add <text>') else changed('added ' .. model.path_str(ok)); say('%s', st.status) end
    elseif cmd == 'sub' then
        local p = path_arg(a[1]); if not p then return end
        table.remove(a, 1)
        local ok, e = model.add(list, table.concat(a, ' '), p)
        if not ok then say('%s', e) else changed('added ' .. model.path_str(ok)); say('%s', st.status) end
    elseif cmd == 'edit' then
        local p = path_arg(a[1]); if not p then return end
        table.remove(a, 1)
        local ok, e = model.edit(list, p, table.concat(a, ' '))
        if not ok then say('%s', e) else changed('saved'); say('saved') end
    elseif cmd == 'done' or cmd == 'check' then local p = path_arg(a[1]); if p then run('toggle', p) end
    elseif cmd == 'pri' or cmd == 'priority' then
        local p = path_arg(a[1]); if not p then return end
        local v, e = model.set_priority(list, p, a[2]); if not v then say('%s', e) else changed(model.path_str(p) .. ': ' .. v .. ' priority'); say('%s', st.status) end
    elseif cmd == 'chip' then
        local pad, dy = tonumber(a[1]), tonumber(a[2])
        if not pad then say('usage: //todo chip <shrink 0-50 in percent> [nudge down in pixels]  (now %d %g)', (settings.chip_pad or 0.1) * 100, settings.chip_dy or 0); return end
        settings.chip_pad = math.max(0, math.min(50, pad)) / 100
        if dy then settings.chip_dy = dy end
        config.save(settings); redraw()
    elseif cmd == 'del' or cmd == 'delete' or cmd == 'rm' then local p = path_arg(a[1]); if p then run('del', p) end
    elseif cmd == 'up' or cmd == 'down' or cmd == 'in' or cmd == 'out' then local p = path_arg(a[1]); if p then run(cmd, p) end
    elseif cmd == 'clear' then run('clear')
    elseif cmd == 'sort' then
        local v = a[1] and a[1]:lower()
        if (v == 'on' and list.sorted) or (v == 'off' and not list.sorted) then say('already %s', v) else run('sortpri') end
    elseif cmd == 'tab' or cmd == 'tabs' then
        local sub = a[1] and a[1]:lower()
        local rest = table.concat(a, ' ', 2)
        if not sub then
            for i, tb in ipairs(ws.tabs) do say('%s %d %s', i == ws.active and '>' or ' ', i, tb.name) end
        elseif sub == 'add' or sub == 'new' then
            local ok, e = model.tab_add(ws, rest); if not ok then say('%s', e) else use(ok); st.page = 1; changed('tab added'); say('tab %d: %s', ok, list.name) end
        elseif sub == 'rename' then
            local ok, e = model.tab_rename(ws, ws.active, rest); if not ok then say('%s', e) else changed('tab renamed'); say('renamed') end
        elseif sub == 'del' or sub == 'delete' then
            local ok, e = model.tab_remove(ws, ws.active); if not ok then say('%s', e) else use(ws.active); st.page = 1; changed('tab deleted'); say('tab deleted') end
        elseif sub == 'left' or sub == 'right' then
            local j, e = model.tab_move(ws, ws.active, sub == 'left' and -1 or 1); if not j then say('%s', e) else use(ws.active); changed('tab moved'); say('tab moved') end
        else
            local i = model.tab_find(ws, table.concat(a, ' '))
            if not i then say('no tab "%s" (//todo tab lists them)', table.concat(a, ' ')) else use(i); st.page = 1; changed(nil, true); say('tab %d: %s', i, list.name) end
        end
    elseif cmd == 'list' then
        local rows = model.flatten(list)
        if #rows == 0 then say('nothing to do') end
        for _, r in ipairs(rows) do say('%s%s %s  %s', string.rep('  ', r.depth), r.node.done and '[x]' or '[ ]', model.path_str(r.path), r.node.text) end
    elseif cmd == 'share' then
        local v = a[1] and a[1]:lower()
        if v == 'on' then set_shared(true) elseif v == 'off' then set_shared(false) else set_shared(not settings.shared) end
        say('%s', settings.shared and 'one list for all characters' or 'a list per character')
    elseif cmd == 'pos' then
        local x, y = tonumber(a[1]), tonumber(a[2])
        if not (x and y) then say('usage: //todo pos <x> <y>'); return end
        settings.pos.x, settings.pos.y = x, y; if frame then frame:move(x, y) end; config.save(settings)
    elseif cmd == 'size' then
        local n = tonumber(a[1]); if not n then say('usage: //todo size <points> (default 12)'); return end
        settings.hud.text.size = math.floor(n); if frame then frame:set_size(settings.hud.text.size); redraw() end; config.save(settings)
    elseif cmd == 'rows' then
        local n = tonumber(a[1]); if not n then say('usage: //todo rows <items per page> (default 15)'); return end
        settings.rows = math.max(1, math.min(40, math.floor(n))); config.save(settings); redraw()
    else
        for _, l in ipairs(HELP) do say('%s', l) end
    end
end)
