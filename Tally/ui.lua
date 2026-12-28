-- ui.lua: the settings window opened from the gear icon. Pick which columns show, reorder them, save.
-- Everything is plain text in one Windower text box; clicks are matched against character cells
-- (fixed-width font), so the layout below is the only place that needs to know where things are.

local ui = {}
local Frame = require('frame')
local metrics = require('metrics')
local report = require('report')
local help = require('help')
local rewards = require('rewards')

local W = 30            -- characters per line, borders included
local CONTENT = 26      -- characters between the borders
local PER_PAGE = 10
ui.GAP = 10         -- pixels between the window's right edge and the panel's left edge
local frame, settings, hooks
local hframe, hkey        -- the column help tooltip and the column it is showing
local hline, hlineh      -- the settings line it is level with, and the line height
local place_help
local page = 1
local rpage = 1       -- page of the Rewards tab list
local pending = false     -- opened with no saved position and not yet placed
local drag               -- { dx, dy } while the window is being dragged
local is_open = false
local lines, zones = {}, {}

-- Column groups shown as chips (key into metrics.groups, label)
ui.CHIPS = { { 'accuracy', 'Accuracy' }, { 'multi', 'Multi' }, { 'taken', 'Taken' }, { 'healing', 'Healing' },
             { 'mbsc', 'MB/SC' }, { 'share', 'Share' }, { 'ttws', 'TTWS' }, { 'sources', 'Sources' }, { 'rewards', 'Rewards' } }

-- A group is on when every one of its columns is on.
function ui.group_on(s, name)
    local keys = metrics.groups[name]
    if not keys then return false end
    for _, k in ipairs(keys) do if not (s.cols or {})[k] then return false end end
    return true
end

local function fit(s, n)
    s = tostring(s)
    if #s > n then return s:sub(1, n) end
    return s .. string.rep(' ', n - #s)
end

-- Two spaces of margin each side (the window has no drawn border; its background image and edge are the frame).
local function framed(content) return '  ' .. fit(content, CONTENT) .. '  ' end

local function num_pages()
    return math.max(1, math.ceil(#metrics.columns / PER_PAGE))
end

-- Which tab is showing: 'cols' (settings) or 'report'.
local tab = 'cols'
local confirm_parse = false   -- the Reset parse data block has been clicked once (a second click wipes the combat data)
local confirm            -- name of the template whose [Del] has been clicked once (a second click deletes it)
ui.MAX_TEMPLATES = 6
ui.status = ''           -- one line of feedback on the Report tab ("queued 3 lines to Party")
function ui.tab() return tab end

-- Builds the window text. Returns lines, zones, page, decor.
--   zones[line] = list of { from, to, action, key }, from/to 0-based character positions inside the content area
--   decor = list of { line, from, to, kind, on }: rectangles drawn behind the text (chips, row stripes), and 'dim' lines
function ui.layout(s, pg, mode)
    mode = mode or tab
    local out, zs, decor = {}, {}, {}
    local function add(content, z) out[#out + 1] = framed(content); zs[#out] = z or {}; return #out end
    local function label(text) local ln = add(text); decor[#decor + 1] = { ln, 0, CONTENT - 1, 'label' }; return ln end
    -- chips: two per line, a coloured block behind each (green = on). items: { text, on, action, key }
    local function chip_rows(items)
        for k = 1, #items, 2 do
            local a, b = items[k], items[k + 1]
            local text = ' ' .. fit(a[1], 10)
            local z = { { 0, 11, a[3], a[4] } }
            local line = #out + 1
            decor[#decor + 1] = { line, 0, 11, 'chip', a[2] }
            if b then
                text = fit(text, 12) .. ' ' .. ' ' .. fit(b[1], 10)     -- chip 1 is columns 0-11, a gap, chip 2 is 13-24; both start with one space
                z[2] = { 13, 24, b[3], b[4] }
                decor[#decor + 1] = { line, 13, 24, 'chip', b[2] }
            end
            add(text, z)
        end
    end
    local pages = num_pages()
    if pg > pages then pg = pages end
    if pg < 1 then pg = 1 end
    add(fit(' Tally ' .. ((_addon and _addon.version) and (_addon.version .. ' ') or '') .. '- Settings', 23) .. '[X]', { { 23, 25, 'close' } })
    add('')
    chip_rows({ { 'Columns', mode == 'cols', 'tab', 'cols' }, { 'Report', mode == 'report', 'tab', 'report' }, { 'Rewards', mode == 'rewards', 'tab', 'rewards' } })
    add('')
    if mode == 'report' then
        local rp = s.report or {}
        label('Send to')
        local items = {}
        for _, k in ipairs(report.CHANNEL_ORDER) do items[#items + 1] = { report.CHANNELS[k][2], rp.channel == k, 'rchan', k } end
        chip_rows(items)
        add('')
        add(fit('Report rows', 12) .. '[-] ' .. fit(tostring(rp.top or 5), 3) .. '[+]', { { 12, 14, 'rtop', '-' }, { 19, 21, 'rtop', '+' } })
        add('')
        label('Values')
        local keys = report.parse_values(rp.values or report.DEFAULT_VALUES)
        local on = {}
        for _, k in ipairs(keys) do on[k] = true end
        items = {}
        for _, k in ipairs(report.CHIP_VALUES) do items[#items + 1] = { report.label(k), on[k] or false, 'rval', k } end
        chip_rows(items)
        label('Ranked by: ' .. (keys[1] and report.label(keys[1]) or 'DPS'))
        add('')
        add('[Send] [Save file]', { { 0, 5, 'rsend' }, { 7, 17, 'rsave' } })
        label(ui.status or '')
        add('')
        label('Templates')
        local tl = report.templates(s.templates)
        if #tl == 0 then
            label('none saved yet')
            label('//tt report save <name>')
        end
        for i, tpl in ipairs(tl) do
            if i > ui.MAX_TEMPLATES then label(string.format('+%d more: //tt report list', #tl - ui.MAX_TEMPLATES)); break end
            local line = add(fit(tpl.name, 7) .. ' ' .. fit(tostring(tpl.limit), 2) .. ' [Run] ' .. (confirm == tpl.name and '[Sure?]' or '[Del]'),
                { { 0, 9, 'tload', tpl.name }, { 11, 15, 'trun', tpl.name }, { 17, 23, 'tdel', tpl.name } })
            decor[#decor + 1] = { line, 0, CONTENT - 1, 'stripe', i % 2 == 0 }
        end
        return out, zs, pg, decor
    end
    if mode == 'rewards' then
        local rs = s.rewards or {}
        local all = rewards.all()
        local per = ui.PER_PAGE
        local pgs = math.max(1, math.ceil(#all / per))
        if rpage > pgs then rpage = pgs end
        if rpage < 1 then rpage = 1 end
        add(fit('[Open window]', 14), { { 0, 12, 'ropen' } })
        add('')
        add(fit('Auto-read currencies', 21) .. (rs.auto and '[x]' or '[ ]'), { { 0, 24, 'rauto' } })
        add(fit('Probe log', 21) .. (rs.probe and '[x]' or '[ ]'), { { 0, 24, 'rprobe' } })
        add(fit('Open window on load', 21) .. (rs.onload ~= false and '[x]' or '[ ]'), { { 0, 24, 'ronload' } })
        add('')
        local ln = add(fit('Pinned items', 14) .. fit(string.format('[<] %d/%d [>]', rpage, pgs), 12), { { 14, 16, 'rprev' }, { 22, 24, 'rnext' } })
        decor[#decor + 1] = { ln, 0, 13, 'label' }
        local n = 0
        for i = (rpage - 1) * per + 1, math.min(#all, rpage * per) do
            local d = all[i]
            local on = rewards.is_pinned(rs.pins, d[1])
            n = n + 1
            local line = add(fit(d[2], 22) .. (on and '[x]' or '[ ]'), { { 0, 25, 'rpin', d[1] } })
            decor[#decor + 1] = { line, 0, CONTENT - 1, 'stripe', n % 2 == 0 }
            if not on then decor[#decor + 1] = { line, 0, 0, 'dim' } end
        end
        add('')
        label('x = shown in the')
        label('Rewards window')
        label('//tt rewards for the')
        label('commands')
        return out, zs, pg, decor
    end
    local halted = hooks and hooks.stopped and hooks.stopped() or false
    local shown_panel = not (hooks and hooks.panel_shown) or hooks.panel_shown()
    add(halted and ' Timers: STOPPED  ' or ' Timers: running  ', { { 0, 17, 'run' } })
    decor[#decor + 1] = { #out, 0, 17, 'chip', not halted }
    add(shown_panel and ' Panel: shown     ' or ' Panel: hidden    ', { { 0, 17, 'panel' } })
    decor[#decor + 1] = { #out, 0, 17, 'chip', shown_panel }
    local abil = hooks and hooks.abilities_shown and hooks.abilities_shown() or false
    add(abil and ' Abilities: open   ' or ' Abilities: closed ', { { 0, 17, 'abilities' } })
    decor[#decor + 1] = { #out, 0, 17, 'chip', abil }
    add(confirm_parse and ' Click again: WIPE ' or ' Reset parse data  ', { { 0, 18, 'rparse' } })
    decor[#decor + 1] = { #out, 0, 18, 'chip', false }
    add('')
    add(' Group by party   ', { { 0, 17, 'party' } })
    decor[#decor + 1] = { #out, 0, 17, 'chip', s.group and true or false }
    add('')
    add(fit('Panel rows', 12) .. '[-] ' .. fit(tostring(s.top or 8), 3) .. '[+]', { { 12, 14, 'ptop', '-' }, { 19, 21, 'ptop', '+' } })
    add('')
    label('Column groups')
    local items = {}
    for _, c in ipairs(ui.CHIPS) do items[#items + 1] = { c[2], ui.group_on(s, c[1]), 'group', c[1] } end
    chip_rows(items)
    add('')
    local ln = add(fit('Columns', 8) .. fit(string.format('[<] %d/%d [>]', pg, pages), 18), { { 8, 10, 'prev' }, { 16, 18, 'next' } })
    decor[#decor + 1] = { ln, 0, 7, 'label' }
    local list = metrics.ordered(s.order)
    local n = 0
    for i = (pg - 1) * PER_PAGE + 1, math.min(#list, pg * PER_PAGE) do
        local c = list[i]
        local on = metrics.col_on(s.cols or {}, c)
        n = n + 1
        local line = add(fit(c[2], 12) .. ' [^] [v]  ' .. (on and '[x]' or '[ ]'),
            { { 0, 12, 'toggle', c[1] }, { 13, 15, 'up', c[1] }, { 17, 19, 'down', c[1] }, { 22, 25, 'toggle', c[1] } })
        decor[#decor + 1] = { line, 0, CONTENT - 1, 'stripe', n % 2 == 0 }
        if not on then decor[#decor + 1] = { line, 0, 0, 'dim' } end
    end
    add('')
    add('[Save] [Reset]', { { 0, 5, 'save' }, { 7, 13, 'reset' } })
    label('x = shown on the row')
    return out, zs, pg, decor
end

-- Background rectangles (chips, row stripes): small images, created after the window's own background so they draw
-- above it and below the text. Positions come from the window's measured text size, like everything else here.
local gear = require('gear')
local g = gear.new()
local images_ok, images = pcall(require, 'images')
local decor, shapes = {}, {}
local CHIP_ON, CHIP_OFF = { 80, 170, 90, 210 }, { 60, 64, 76, 200 }

local function place_decor()
    gear.place(g, frame, #lines, W, is_open and not pending, settings)
    if not (frame and images_ok) then return end
    local tx, ty = frame:origin()
    if frame.w <= 0 or frame.h <= 0 or #lines == 0 then return end
    local charw, lineh = frame.w / W, frame.h / #lines
    local n = 0
    for _, d in ipairs(decor) do
        local line, c0, c1, kind, on = d[1], d[2], d[3], d[4], d[5]
        local col
        if kind == 'chip' then col = on and CHIP_ON or CHIP_OFF
        elseif kind == 'stripe' then col = { 255, 255, 255, on and 18 or 8 } end
        if col then
            n = n + 1
            local x, y = tx + (c0 + 2) * charw, ty + (line - 1) * lineh
            local w, h = (c1 - c0 + 1) * charw, lineh - 1
            local sh = shapes[n]
            if not sh then
                local ok, img = pcall(images.new, { color = { alpha = col[4], red = col[1], green = col[2], blue = col[3] },
                    size = { width = w, height = h }, pos = { x = x, y = y }, draggable = false })
                if not ok then images_ok = false; return end
                sh = img; shapes[n] = sh
            else
                sh:color(col[1], col[2], col[3]); sh:alpha(col[4]); sh:pos(x, y); sh:size(w, h)
            end
            if is_open and not pending then sh:show() else sh:hide() end
        end
    end
    for i = n + 1, #shapes do shapes[i]:hide() end
end
function ui.hide_decor() gear.hide(g); for _, sh in ipairs(shapes) do sh:hide() end end

local function redraw()
    if not frame then return end
    lines, zones, page, decor = ui.layout(settings, page)
    -- colour only the drawn text; clicks are matched against the plain lines, so nothing shifts
    local dim, label = {}, {}
    for _, d in ipairs(decor) do if d[4] == 'dim' then dim[d[1]] = true elseif d[4] == 'label' then label[d[1]] = true end end
    local shown = {}
    for i, l in ipairs(lines) do
        if i == 1 then
            l = gear.head(l, settings)
            l = l:gsub('%[X%]', '\\cs(235,70,70)[X]\\cr', 1)
            l = '\\cs(255,255,255)' .. l:gsub('(\\cs%(235)', '\\cr%1', 1)
        elseif dim[i] then l = '\\cs(120,126,140)' .. l .. '\\cr'
        elseif label[i] then l = '\\cs(150,165,200)' .. l .. '\\cr'
        else
            l = l:gsub('%[Save%]', '\\cs(80,220,80)[Save]\\cr', 1):gsub('%[Reset%]', '\\cs(235,70,70)[Reset]\\cr', 1):gsub('%[Open window%]', '\\cs(120,190,255)[Open window]\\cr', 1):gsub('%[Run%]', '\\cs(80,220,80)[Run]\\cr', 1):gsub('%[Del%]', '\\cs(235,70,70)[Del]\\cr', 1):gsub('%[Sure%?%]', '\\cs(255,160,60)[Sure?]\\cr', 1):gsub('%[Send%]', '\\cs(80,220,80)[Send]\\cr', 1):gsub('%[Save file%]', '\\cs(120,190,255)[Save file]\\cr', 1)
        end
        shown[i] = l
    end
    frame:update(table.concat(shown, '\n'))
    place_decor()
end

function ui.init(s, h)
    settings, hooks = s, h
end

function ui.is_open() return is_open end
function ui.refresh() if frame and is_open then redraw() end end
function ui.set_alpha(a) if frame then frame:set_alpha(a) end if hframe then hframe:set_alpha(math.min(255, math.max(a, 235))) end end
function ui.set_size(n) if hframe then hframe:set_size(n) end if frame then frame:set_size(n); redraw() end end
function ui.contains(mx, my) return is_open and not pending and frame ~= nil and frame:contains(mx, my) end

function ui.open()
    if is_open then return end
    if not frame then
        local look = {}
        for k, v in pairs(settings.hud) do look[k] = v end
        frame = Frame.new(look, { x = 100, y = 100 })
        frame:set_alpha((settings.hud.bg and settings.hud.bg.alpha) or 225)
        frame:set_size((settings.hud.text and settings.hud.text.size) or 12)   -- same size as the panel, set explicitly
    end
    is_open = true; pending = true      -- stays hidden (decor included) until it has a position
    redraw()
    local sx, sy = settings.ui_x or -1, settings.ui_y or -1
    if sx >= 0 and sy >= 0 then
        pending = false
        frame:move(sx, sy)
        frame:show()
        place_decor()
    else
        -- first time: wait until the window's text has been measured, then put it left of the panel once. Stays hidden
        -- until then, so it never flashes over the panel. After that it is the player's to drag.
        pending = true
        frame:hide()
    end
end

-- Default spot, used once: right edge GAP pixels left of the panel, tops aligned (right of it when there is no room).
local function default_place()
    frame:fit()
    local _, _, fw, fh = frame:rect()
    if fw <= 0 or fh <= 0 then return false end
    local px, py, pw = hooks.panel_rect()
    if not px then px, py, pw = 400, 100, 0 end
    local x = px - fw - ui.GAP
    if x < 4 then x = px + (pw or 0) + ui.GAP end
    local y = py
    local ys = hooks.screen_height and hooks.screen_height()
    if ys and y + fh > ys - 4 then y = math.max(4, ys - fh - 4) end
    frame:move(x, y)
    frame:show()
    pending = false
    place_decor()
    return true
end

function ui.close()
    is_open = false; drag = nil; pending = false
    ui.hide_help()
    if frame then frame:hide() end
    ui.hide_decor()
end

function ui.toggle() if is_open then ui.close() else ui.open() end end
-- open the window on a given tab ('cols', 'report' or 'rewards')
function ui.show_tab(k) tab = k; ui.status = ''; if is_open then redraw() else ui.open() end end

function ui.destroy()
    for _, sh in ipairs(shapes) do sh:destroy() end
    shapes = {}
    gear.destroy(g)
    if frame then frame:destroy(); frame = nil end
    if hframe then hframe:destroy(); hframe = nil end
    is_open = false
end

-- The window is its own box: it does not follow the panel. Per frame it only keeps its background sized to its text
-- (and does the one-time default placement).
function ui.tick()
    if hframe and hframe.visible and hframe:fit() then place_help() end     -- the engine reports a text's size a frame late
    if not (frame and is_open) then return end
    if pending then
        if default_place() then pending = false end
    elseif frame:fit() then
        place_decor()
    end
end

-- Dragging: press anywhere on the window that is not a button, move, release. Position is saved with the settings.
function ui.drag(mx, my)
    if not drag or not frame then return false end
    frame:move(mx - drag.dx, my - drag.dy)
    place_decor()
    return true
end
function ui.release()
    if not drag then return false end
    drag = nil
    local x, y = frame:rect()
    settings.ui_x, settings.ui_y = x, y
    return true
end

local function changed() if hooks.refresh then hooks.refresh() end redraw() end

local function do_action(action, key)
    if action ~= 'rparse' then confirm_parse = false end
    if action == 'close' then ui.close(); return end
    if action == 'prev' then page = page - 1; redraw(); return end
    if action == 'next' then page = page + 1; redraw(); return end
    if action == 'save' then if hooks.save then hooks.save() end return end
    if action == 'reset' then settings.cols = {}; settings.order = ''; page = 1; changed(); return end
    if action ~= 'tdel' then confirm = nil end
    if action == 'tab' then tab = key; ui.status = ''; redraw(); return end
    if action == 'tload' then
        for _, t in ipairs(report.templates(settings.templates)) do
            if t.name == key then settings.report.values = t.values; settings.report.top = t.limit; ui.status = 'loaded ' .. key end
        end
        redraw(); return
    end
    if action == 'trun' then ui.status = hooks.template_run and hooks.template_run(key) or ''; redraw(); return end
    if action == 'tdel' then
        if confirm == key then
            confirm = nil
            ui.status = hooks.template_delete and hooks.template_delete(key) or ''
        else confirm = key end
        redraw(); return
    end
    if action == 'rchan' then settings.report.channel = key; redraw(); return end
    if action == 'abilities' then if hooks.abilities_open then hooks.abilities_open() end redraw(); return end
    if action == 'panel' then if hooks.panel then hooks.panel() end redraw(); return end
    if action == 'rparse' then
        if confirm_parse then confirm_parse = false; if hooks.reset_parse then hooks.reset_parse() end
        else confirm_parse = true end
        redraw(); return
    end
    if action == 'run' then if hooks.run then hooks.run() end redraw(); return end
    if action == 'ptop' then
        local n = (settings.top or 8) + (key == '+' and 1 or -1)
        settings.top = math.max(1, math.min(24, n)); changed(); return
    end
    if action == 'rtop' then
        local n = (settings.report.top or 5) + (key == '+' and 1 or -1)
        settings.report.top = math.max(1, math.min(24, n)); redraw(); return
    end
    if action == 'rval' then
        local keys = report.parse_values(settings.report.values or report.DEFAULT_VALUES)
        local at
        for i, k in ipairs(keys) do if k == key then at = i end end
        if at then table.remove(keys, at) else keys[#keys + 1] = key end
        if #keys == 0 then keys = { key } end                    -- never an empty report
        settings.report.values = report.values_string(keys); redraw(); return
    end
    if action == 'rprev' then rpage = rpage - 1; redraw(); return end
    if action == 'rnext' then rpage = rpage + 1; redraw(); return end
    if action == 'rpin' then
        settings.rewards = settings.rewards or {}
        settings.rewards.pins = rewards.toggle_pin(settings.rewards.pins or rewards.DEFAULT_PINS, key)
        if hooks.rewards_changed then hooks.rewards_changed() end
        redraw(); return
    end
    if action == 'ronload' then settings.rewards.onload = (settings.rewards.onload == false); redraw(); return end
    if action == 'rauto' then settings.rewards.auto = not settings.rewards.auto; redraw(); return end
    if action == 'rprobe' then settings.rewards.probe = not settings.rewards.probe; if hooks.rewards_probe then hooks.rewards_probe() end redraw(); return end
    if action == 'ropen' then if hooks.rewards_open then hooks.rewards_open() end return end
    if action == 'rsend' then ui.status = hooks.report_send and hooks.report_send() or ''; redraw(); return end
    if action == 'rsave' then ui.status = hooks.report_save and hooks.report_save() or ''; redraw(); return end
    if action == 'party' then
        settings.group = not settings.group
        changed(); return
    end
    if action == 'group' then
        settings.cols = settings.cols or {}
        local turn_on = not ui.group_on(settings, key)
        for _, k in ipairs(metrics.groups[key] or {}) do settings.cols[k] = turn_on end
        changed(); return
    end
    if action == 'toggle' then
        for _, c in ipairs(metrics.columns) do
            if c[1] == key then
                settings.cols = settings.cols or {}
                settings.cols[key] = not metrics.col_on(settings.cols, c)
            end
        end
        changed(); return
    end
    if action == 'up' or action == 'down' then
        settings.order = metrics.move(settings.order, key, action == 'up' and -1 or 1)
        for i, c in ipairs(metrics.ordered(settings.order)) do   -- follow the column to its new page
            if c[1] == key then page = math.ceil(i / PER_PAGE) end
        end
        changed(); return
    end
end

-- Which action is under the point (mx, my)? Returns action, key | nil. Pure geometry, no side effects.
function ui.hit(mx, my)
    if not is_open or not frame then return nil end
    frame:fit()
    if frame.w <= 0 or frame.h <= 0 or #lines == 0 then return nil end
    local tx, ty = frame:origin()
    local charw, lineh = frame.w / W, frame.h / #lines
    if mx < tx or my < ty then return nil end
    local line = math.floor((my - ty) / lineh) + 1
    local col = math.floor((mx - tx) / charw) - 2     -- 2 characters of border and space
    local zs = zones[line]
    if not zs then return nil end
    for _, z in ipairs(zs) do
        if col >= z[1] and col <= z[2] then return z[3], z[4] end
    end
    return nil
end

-- ---- column help: hover a column in the list to see what it means ----
function ui.hide_help()
    hkey = nil
    if hframe then hframe:hide() end
end

-- The column whose line is under (mx, my), as key and header; nil elsewhere in the window.
local function column_at(mx, my)
    if not is_open or pending or not frame or not frame:contains(mx, my) then return nil end
    frame:fit()
    if frame.w <= 0 or frame.h <= 0 or #lines == 0 then return nil end
    local _, ty = frame:origin()
    local lineh = frame.h / #lines
    local line = math.floor((my - ty) / lineh) + 1
    for _, z in ipairs(zones[line] or {}) do
        if z[3] == 'toggle' and help.entries[z[4]] then
            for _, c in ipairs(metrics.columns) do if c[1] == z[4] then return z[4], c[2], line, lineh end end
        end
    end
    return nil
end

-- Beside the window, level with the hovered line (hline); called again whenever the box's measured size changes.
function place_help()
    if not (hframe and frame and hline) then return end
    local fx, fy, fw = frame:rect()
    local _, _, hw, hh = hframe:rect()
    local x = fx + fw + 8
    local sw = hooks.screen_width and hooks.screen_width()
    if sw and x + hw > sw - 4 then x = math.max(4, fx - hw - 8) end        -- no room on the right: to the left
    local y = fy + (hline - 1) * hlineh
    local sh = hooks.screen_height and hooks.screen_height()
    if sh and y + hh > sh - 4 then y = math.max(4, sh - hh - 4) end
    hframe:move(x, y)
end

-- Mouse moved to (mx, my). Shows the help box beside the window, level with the hovered column.
function ui.hover(mx, my)
    local key, header, line, lineh = column_at(mx, my)
    if not key then ui.hide_help(); return end
    if hkey == key and hframe and hframe.visible then return end
    if not hframe then
        local look = {}
        for k, v in pairs(settings.hud) do look[k] = v end
        look.bg = { alpha = 235, red = 10, green = 12, blue = 16 }
        hframe = Frame.new(look, { x = 0, y = 0 })
        hframe:set_size((settings.hud.text and settings.hud.text.size) or 12)
    end
    hkey = key
    hline, hlineh = line, lineh
    hframe:set_size((settings.hud.text and settings.hud.text.size) or 12)     -- same size as everything else, set explicitly
    hframe:update(help.render(key, header))
    place_help()
    hframe:show()
end

-- Mouse press at (mx, my). Returns true when the window used it (so the game does not also get the click).
function ui.click(mx, my)
    if not is_open then return false end
    ui.hide_help()
    local action, key = ui.hit(mx, my)
    if action then do_action(action, key); return true end
    -- anywhere else on the window starts a drag (and keeps the click from reaching the game)
    if frame ~= nil and not pending and frame:contains(mx, my) then
        local x, y = frame:rect()
        drag = { dx = mx - x, dy = my - y }
        return true
    end
    return false
end

ui.PER_PAGE, ui.W = PER_PAGE, W
return ui
