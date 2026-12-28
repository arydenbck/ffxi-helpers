-- tr_ui.lua: the Treasury window. A main panel (name, version, loaded profile, one button per profile) and a
-- dialog that lists the items of the selected profile grouped by lot / pass / drop, with scrolling.
-- Styled like the Tally settings window: plain text in one Windower text box on an image background, coloured
-- with \cs codes after the fact, chips and row stripes as small images, clicks matched against character cells.

local Frame = require('tr_frame')
local images_ok, images = pcall(require, 'images')

local ui = {}

local W = 40            -- characters per line, margins included
local CONTENT = 36      -- characters between the margins (two spaces each side)
local CHIP_W = 17       -- profile button width; two per line with a 2 character gap (17 + 2 + 17 = 36)
local PER_PAGE = 10     -- profile buttons per page of the main panel
local VISIBLE = 14      -- item rows visible in the dialog
local WHEEL_STEP = 3
ui.GAP = 10

local hooks, settings

-- Diagnostics go to ui_debug.log in the addon folder (errors while building a window, what the inventory returned).
local function dlog(msg)
    pcall(function()
        local f = io.open(windower.addon_path .. 'ui_debug.log', 'a')
        if f then f:write(os.date('%H:%M:%S ') .. tostring(msg) .. '\n'); f:close() end
    end)
end
ui.log = dlog
local selected = nil    -- profile shown in the dialog
local armed = nil     -- { target, name }: a [D] that has had its first click (drop needs a second one to confirm)
local page = 1
local naming = nil   -- name being typed for a new profile (nil = not naming)
local shift = false
ui.status = ''

local WHITE, LABEL, DIM = { 255, 255, 255 }, { 150, 165, 200 }, { 120, 126, 140 }
local GREEN, RED, BLUE, ORANGE = { 80, 220, 80 }, { 235, 70, 70 }, { 120, 190, 255 }, { 255, 160, 60 }
local CHIP = { on = { 80, 170, 90, 210 }, sel = { 96, 104, 130, 220 }, off = { 60, 64, 76, 200 } }
local YELLOW = { 255, 230, 60 }
local HEAD = { lot = GREEN, pass = ORANGE, drop = RED }

local function fit(s, n)
    s = tostring(s)
    if #s > n then return s:sub(1, n) end
    return s .. string.rep(' ', n - #s)
end

-- A line as drawn: two spaces of margin each side.
local function framed(content) return '  ' .. fit(content, CONTENT) .. '  ' end

-- Wraps the spans of one plain line ({ from, to (1-based, whole line), {r, g, b} }) in colour codes.
local function colorize(line, spans)
    if not spans or #spans == 0 then return line end
    table.sort(spans, function(a, b) return a[1] < b[1] end)
    local out, pos = {}, 1
    for _, sp in ipairs(spans) do
        if sp[1] > pos then out[#out + 1] = line:sub(pos, sp[1] - 1) end
        local c = sp[3]
        out[#out + 1] = string.format('\\cs(%d,%d,%d)', c[1], c[2], c[3]) .. line:sub(sp[1], sp[2]) .. '\\cr'
        pos = sp[2] + 1
    end
    if pos <= #line then out[#out + 1] = line:sub(pos) end
    return table.concat(out)
end

-- ---- builder helper: collects lines, zones, decor and colour spans ----
local function builder()
    local b = { lines = {}, zones = {}, decor = {}, spans = {} }
    -- text is the content of the line; zs = { { from, to, action, key } } (0-based inside the content)
    function b.add(text, zs)
        b.lines[#b.lines + 1] = framed(text)
        b.zones[#b.lines] = zs
        return #b.lines
    end
    -- colour content columns c0..c1 (0-based) of a line
    function b.color(line, c0, c1, rgb)
        b.spans[line] = b.spans[line] or {}
        table.insert(b.spans[line], { c0 + 3, c1 + 3, rgb })
    end
    function b.shape(line, c0, c1, kind, state)
        b.decor[#b.decor + 1] = { line, c0, c1, kind, state }
    end
    return b
end

local function sorted_names(profs)
    local names = {}
    for n in pairs(profs) do names[#names + 1] = n end
    table.sort(names, function(a, b)
        if a == 'global' or b == 'global' then return a == 'global' and b ~= 'global' end
        return a < b
    end)
    return names
end

-- ---- windows ----
local Win = {}
Win.__index = Win

local function new_window(name, build)
    return setmetatable({ name = name, build = build, shapes = {}, lines = {}, zones = {}, decor = {}, spans = {},
        is_open = false, pending = false, drag = nil, scroll = 0 }, Win)
end

local main = new_window('main')
local dlg = new_window('dialog')      -- the selected profile's entries
local inv = new_window('inventory')  -- the inventory, with add buttons

function Win:ensure_frame()
    if self.frame then return end
    local look = {
        text = { font = 'Consolas', size = 12, stroke = { width = 1, alpha = 200, red = 0, green = 0, blue = 0 } },
        bg = { alpha = 225, red = 0, green = 0, blue = 0, visible = true },
        flags = { draggable = false },
        padding = 4,
    }
    self.frame = Frame.new(look, { x = 100, y = 100 })
    self.frame:set_alpha(225)
end

function Win:place_decor()
    if not (self.frame and images_ok) then return end
    local f = self.frame
    local tx, ty = f:origin()
    if f.w <= 0 or f.h <= 0 or #self.lines == 0 then return end
    local charw, lineh = f.w / W, f.h / #self.lines
    local n = 0
    for _, d in ipairs(self.decor) do
        local line, c0, c1, kind, state = d[1], d[2], d[3], d[4], d[5]
        local col
        if kind == 'chip' then col = CHIP[state] or CHIP.off
        elseif kind == 'stripe' then col = { 255, 255, 255, state and 18 or 8 } end
        if col then
            n = n + 1
            local x, y = tx + (c0 + 2) * charw, ty + (line - 1) * lineh
            local w, h = (c1 - c0 + 1) * charw, lineh - 1
            local sh = self.shapes[n]
            if not sh then
                local ok, img = pcall(images.new, { color = { alpha = col[4], red = col[1], green = col[2], blue = col[3] },
                    size = { width = w, height = h }, pos = { x = x, y = y }, draggable = false })
                if not ok then images_ok = false; return end
                sh = img; self.shapes[n] = sh
            else
                sh:color(col[1], col[2], col[3]); sh:alpha(col[4]); sh:pos(x, y); sh:size(w, h)
            end
            if self.is_open and not self.pending then sh:show() else sh:hide() end
        end
    end
    for i = n + 1, #self.shapes do self.shapes[i]:hide() end
end

function Win:hide_decor()
    for _, sh in ipairs(self.shapes) do sh:hide() end
end

function Win:redraw()
    if not (self.frame and hooks) then return end
    local okb, b = xpcall(self.build, function(e) return tostring(e) .. '\n' .. (debug and debug.traceback and debug.traceback() or '') end)
    if not okb then
        dlog(self.name .. ' build failed: ' .. tostring(b))
        windower.add_to_chat(123, 'Treasury: window error (see ui_debug.log in the Treasury folder)')
        b = builder()
        b.add('Error building this window.')
        b.add('See ui_debug.log in the')
        b.add('Treasury folder.')
    end
    self.lines, self.zones, self.decor, self.spans = b.lines, b.zones, b.decor, b.spans
    local shown = {}
    for i, l in ipairs(self.lines) do shown[i] = colorize(l, self.spans[i]) end
    self.frame:update(table.concat(shown, '\n'))
    self:place_decor()
end

function Win:hit(mx, my)
    local f = self.frame
    if not (self.is_open and not self.pending and f and f:contains(mx, my)) then return nil end
    f:fit()
    if f.w <= 0 or f.h <= 0 or #self.lines == 0 then return nil end
    local tx, ty = f:origin()
    local charw, lineh = f.w / W, f.h / #self.lines
    local line = math.floor((my - ty) / lineh) + 1
    local col = math.floor((mx - tx) / charw) - 2
    for _, z in ipairs(self.zones[line] or {}) do
        if col >= z[1] and col <= z[2] then return z[3], z[4] end
    end
    return nil
end

function Win:contains(mx, my)
    return self.is_open and not self.pending and self.frame ~= nil and self.frame:contains(mx, my)
end

-- ---- main panel ----
local function build_main()
    local b = builder()
    local profs = hooks.profiles() or {}
    local active = hooks.active()
    local names = sorted_names(profs)

    -- title: name, version, loaded profile
    local head = 'Treasury v' .. tostring(hooks.version)
    local avail = CONTENT - 4 - #head - 3      -- ' [', name, ']'
    local pname = active or 'none'
    if #pname > avail then pname = pname:sub(1, math.max(1, avail - 1)) .. '~' end
    local title = head .. ' [' .. pname .. ']'
    local ln = b.add(fit(title, CONTENT - 4) .. ' [X]', { { CONTENT - 3, CONTENT - 1, 'close' } })
    b.color(ln, #head + 1, #title - 1, active and GREEN or DIM)
    b.color(ln, CONTENT - 3, CONTENT - 1, RED)
    b.add('')

    ln = b.add('Profiles (click one to view it)')
    b.color(ln, 0, CONTENT - 1, LABEL)

    local pages = math.max(1, math.ceil(#names / PER_PAGE))
    if page > pages then page = pages end
    if page < 1 then page = 1 end
    local first = (page - 1) * PER_PAGE + 1
    local items = {}
    for i = first, math.min(#names, page * PER_PAGE) do items[#items + 1] = names[i] end
    if #items == 0 then
        ln = b.add('(no profiles)')
        b.color(ln, 0, CONTENT - 1, DIM)
    end
    for i = 1, #items, 2 do
        local a, c = items[i], items[i + 1]
        local zs = { { 0, CHIP_W - 1, 'select', a } }
        local text = fit(' ' .. a, CHIP_W)
        local line = b.add('', zs)
        local function state(n) return (n == active) and 'on' or (n == selected and 'sel' or 'off') end
        b.shape(line, 0, CHIP_W - 1, 'chip', state(a))
        if c then
            text = text .. '  ' .. fit(' ' .. c, CHIP_W)
            zs[2] = { CHIP_W + 2, CONTENT - 1, 'select', c }
            b.shape(line, CHIP_W + 2, CONTENT - 1, 'chip', state(c))
        end
        b.lines[line] = framed(text)
    end
    if pages > 1 then
        b.add('[<] ' .. page .. '/' .. pages .. ' [>]', { { 0, 2, 'prev' }, { 6 + #tostring(page) + #tostring(pages), 8 + #tostring(page) + #tostring(pages), 'next' } })
    end
    b.add('')
    ln = b.add('green = loaded, global is always on')
    b.color(ln, 0, CONTENT - 1, LABEL)
    b.add('')
    if naming then
        ln = b.add(fit('New: ' .. naming .. '_', 26) .. '  [Cancel]', { { 28, 35, 'cancel' } })
        b.color(ln, 0, 4, LABEL)
        b.color(ln, 5, 5 + #naming, WHITE)
        b.color(ln, 28, 35, RED)
        ln = b.add('type a name, Enter = create, Esc = cancel')
        b.color(ln, 0, CONTENT - 1, DIM)
    else
        ln = b.add('[+ New profile]', { { 0, 14, 'new' } })
        b.color(ln, 0, 14, BLUE)
    end
    b.add('')
    ln = b.add('[Unload] [Reload file] [Inventory]', { { 0, 7, 'unload' }, { 9, 21, 'reload' }, { 23, 33, 'inv' } })
    b.color(ln, 0, 7, active and BLUE or DIM)
    b.color(ln, 9, 21, BLUE)
    b.color(ln, 23, 33, inv.is_open and GREEN or BLUE)
    if ui.status ~= '' then
        ln = b.add(ui.status)
        b.color(ln, 0, CONTENT - 1, LABEL)
    end
    return b
end
main.build = build_main

-- ---- dialog: the selected profile's items ----
local function dialog_rows(p)
    local rows = {}
    for _, a in ipairs({ 'lot', 'pass', 'drop' }) do
        local list = {}
        for _, e in ipairs(p[a] or {}) do list[#list + 1] = e end
        table.sort(list, function(x, y) return x:lower() < y:lower() end)
        rows[#rows + 1] = { 'head', a:upper() .. '  (' .. #list .. ')', a }
        if #list == 0 then
            rows[#rows + 1] = { 'none', '(none)' }
        else
            for _, e in ipairs(list) do rows[#rows + 1] = { 'item', e, a } end
        end
        rows[#rows + 1] = { 'gap', '' }
    end
    rows[#rows] = nil
    return rows
end

local function max_scroll(rows) return math.max(0, #rows - VISIBLE) end

-- Where the inventory buttons add to: the profile being viewed, otherwise the global profile.
local function target() return selected or 'global' end

-- Inventory rows: { 'inv', name, count, in_lot, in_pass, in_drop }
local function inventory_rows()
    local profs = hooks.profiles() or {}
    local p = profs[target()]
    local have = { lot = {}, pass = {}, drop = {} }
    if p then
        for _, a in ipairs({ 'lot', 'pass', 'drop' }) do
            for _, e in ipairs(p[a] or {}) do have[a][e:lower()] = true end
        end
    end
    local rows = {}
    for _, it in ipairs(hooks.inventory() or {}) do
        local k = it.name:lower()
        rows[#rows + 1] = { 'inv', it.name, it.count, have.lot[k], have.pass[k], have.drop[k], hooks.protected(it.name) }
    end
    return rows
end

local function build_inventory()
    local b = builder()
    local rows = inventory_rows()
    if inv.scroll > max_scroll(rows) then inv.scroll = max_scroll(rows) end
    if inv.scroll < 0 then inv.scroll = 0 end

    local ln = b.add(fit('Inventory > ' .. target(), CONTENT - 4) .. ' [X]', { { CONTENT - 3, CONTENT - 1, 'iclose' } })
    b.color(ln, CONTENT - 3, CONTENT - 1, RED)
    ln = b.add('[Refresh]', { { 0, 8, 'refresh' } })
    b.color(ln, 0, 8, BLUE)
    ln = b.add('!=protect L P D (D: click twice)')
    b.color(ln, 0, CONTENT - 1, LABEL)

    local n = 0
    for i = 1, VISIBLE do
        local r = rows[inv.scroll + i]
        if not r then
            b.add('')
        else
            n = n + 1
            local cnt = fit('x' .. r[3], 4)
            local zs = { { 24, 26, 'protect', { 'protect', r[2] } }, { 27, 29, 'tog', { 'lot', r[2] } }, { 30, 32, 'tog', { 'pass', r[2] } }, { 33, 35, 'tog', { 'drop', r[2] } } }
            ln = b.add(fit(r[2], 19) .. cnt .. ' [!][L][P][D]', zs)
            b.shape(ln, 0, CONTENT - 1, 'stripe', n % 2 == 0)
            local arm = armed and not armed.move and armed.name == r[2] and armed.target == target()
            if arm then b.color(ln, 0, 18, YELLOW) elseif r[7] then b.color(ln, 0, 18, BLUE) end
            b.color(ln, 19, 22, DIM)
            b.color(ln, 24, 26, r[7] and BLUE or DIM)
            b.color(ln, 27, 29, r[4] and GREEN or DIM)
            b.color(ln, 30, 32, r[5] and ORANGE or DIM)
            b.color(ln, 33, 35, r[7] and DIM or (arm and YELLOW or (r[6] and RED or DIM)))
        end
    end
    if #rows == 0 then
        ln = b.add('(inventory is empty or not available)')
        b.color(ln, 0, CONTENT - 1, DIM)
    else
        b.add('')
    end
    local last = math.min(#rows, inv.scroll + VISIBLE)
    local info = #rows <= VISIBLE and 'all items shown' or ('items ' .. (inv.scroll + 1) .. '-' .. last .. ' of ' .. #rows)
    ln = b.add('[^] [v]  ' .. info, { { 0, 2, 'up', 'inv' }, { 4, 6, 'down', 'inv' } })
    b.color(ln, 0, 2, BLUE)
    b.color(ln, 4, 6, BLUE)
    b.color(ln, 9, CONTENT - 1, LABEL)
    return b
end

local function build_dialog()
    local b = builder()
    local profs = hooks.profiles() or {}
    local p = selected and profs[selected]
    if not p then
        b.add('(no profile selected)')
        return b
    end
    local active = hooks.active()
    local rows = dialog_rows(p)
    if dlg.scroll > max_scroll(rows) then dlg.scroll = max_scroll(rows) end
    if dlg.scroll < 0 then dlg.scroll = 0 end

    local title = 'Profile: ' .. selected
    local ln = b.add(fit(title, CONTENT - 4) .. ' [X]', { { CONTENT - 3, CONTENT - 1, 'dclose' } })
    b.color(ln, CONTENT - 3, CONTENT - 1, RED)

    if selected == 'global' then
        ln = b.add('Always on')
        b.color(ln, 0, 8, GREEN)
    elseif selected == active then
        ln = b.add('Loaded   [Unload]', { { 9, 16, 'unload' } })
        b.color(ln, 0, 5, GREEN)
        b.color(ln, 9, 16, RED)
    else
        ln = b.add('[Load]', { { 0, 5, 'load' } })
        b.color(ln, 0, 5, GREEN)
    end
    b.add('')

    local stripe_n = 0
    for i = 1, VISIBLE do
        local r = rows[dlg.scroll + i]
        if not r then
            b.add('')
        elseif r[1] == 'head' then
            ln = b.add(r[2])
            b.color(ln, 0, CONTENT - 1, HEAD[r[3]])
        elseif r[1] == 'none' then
            ln = b.add('  ' .. r[2])
            b.color(ln, 0, CONTENT - 1, DIM)
        elseif r[1] == 'item' then
            stripe_n = stripe_n + 1
            local from, nm = r[3], r[2]
            local zs = {}
            local cols = { lot = 24, pass = 27, drop = 30 }
            for _, g in ipairs({ 'lot', 'pass', 'drop' }) do
                if g ~= from then zs[#zs + 1] = { cols[g], cols[g] + 2, 'move', { from, g, nm } } end
            end
            zs[#zs + 1] = { 33, 35, 'rm', { from, nm } }
            ln = b.add(fit('  ' .. nm, 24) .. '[L][P][D][x]', zs)
            b.shape(ln, 0, CONTENT - 1, 'stripe', stripe_n % 2 == 0)
            local arm = armed and armed.move and armed.name == nm and armed.target == selected
            if arm then b.color(ln, 2, 21, YELLOW) end
            for _, g in ipairs({ 'lot', 'pass', 'drop' }) do
                local col = (g == from) and HEAD[g] or BLUE
                if g == 'drop' and arm then col = YELLOW end
                b.color(ln, cols[g], cols[g] + 2, col)
            end
            b.color(ln, 33, 35, RED)
        else
            b.add('')
        end
    end
    b.add('')
    local last = math.min(#rows, dlg.scroll + VISIBLE)
    local info = #rows <= VISIBLE and 'all rows shown' or ('rows ' .. (dlg.scroll + 1) .. '-' .. last .. ' of ' .. #rows)
    ln = b.add('[^] [v]  ' .. info, { { 0, 2, 'up', 'dlg' }, { 4, 6, 'down', 'dlg' } })
    b.color(ln, 0, 2, BLUE)
    b.color(ln, 4, 6, BLUE)
    b.color(ln, 9, CONTENT - 1, LABEL)
    return b
end
dlg.build = build_dialog
inv.build = build_inventory

-- ---- placement ----
local function move_to(win, x, y)
    win.frame:move(x, y)
    win:place_decor()
end

-- The dialogs are as wide as the main panel (same font, same character count), so their spots are known without measuring:
-- the profile dialog beside the panel (left of it when there is no room on the right), the inventory below the panel,
-- or wherever the player last dragged them (settings DlgX/DlgY, InvX/InvY).
local function screen()
    local okw, ws = pcall(windower.get_windower_settings)
    if okw and ws then return ws.ui_x_res or 0, ws.ui_y_res or 0 end
    return 0, 0
end

local function place_window(w)
    local f = w.frame
    local kx, ky = (w == inv) and 'InvX' or 'DlgX', (w == inv) and 'InvY' or 'DlgY'
    local sx, sy = settings[kx] or -1, settings[ky] or -1
    if sx >= 0 and sy >= 0 then
        f:move(sx, sy)
        return
    end
    local mx, my, mw, mh = 120, 160, 330, 300
    if main.frame then mx, my, mw, mh = main.frame:rect() end
    if not mw or mw <= 0 then mw = 330 end
    if not mh or mh <= 0 then mh = 300 end
    local xres, yres = screen()
    if w == inv then
        local ny = my + mh + ui.GAP
        if yres > 0 and ny + 320 > yres then
            -- no room below: beside the panel, further out when the profile dialog is already there
            local nx = mx + mw + ui.GAP
            if dlg.is_open then nx = nx + mw + ui.GAP end
            if xres > 0 and nx + mw > xres then nx = math.max(0, mx - ui.GAP - mw) end
            f:move(nx, my)
        else
            f:move(mx, ny)
        end
    else
        local nx = mx + mw + ui.GAP
        if xres > 0 and nx + mw > xres then nx = math.max(0, mx - ui.GAP - mw) end
        f:move(nx, my)
    end
end

local function open_window(w)
    w:ensure_frame()
    w.is_open = true
    w.pending = false
    w:redraw()
    place_window(w)
    w.frame:show()
    w:place_decor()
    dlog(w.name .. ' shown at ' .. tostring(w.frame.x) .. ',' .. tostring(w.frame.y))
end

local function close_window(w)
    w.is_open = false; w.pending = false; w.drag = nil
    if w.frame then w.frame:hide() end
    w:hide_decor()
end

-- ---- public API ----
function ui.init(h)
    hooks = h
    settings = h.settings
end

function ui.is_open() return main.is_open end

function ui.open()
    if main.is_open then return end
    main:ensure_frame()
    main.is_open = true
    main:redraw()
    local sx, sy = settings.UiX or -1, settings.UiY or -1
    if not (sx >= 0 and sy >= 0) then sx, sy = 120, 160 end
    main.frame:move(sx, sy)
    main.frame:show()
    main:place_decor()
    if selected then open_window(dlg) end
end

function ui.close()
    naming = nil
    main.is_open = false; main.drag = nil
    if main.frame then main.frame:hide() end
    main:hide_decor()
    close_window(dlg)
    close_window(inv)
end

function ui.toggle() if main.is_open then ui.close() else ui.open() end end

function ui.refresh()
    if not hooks then return end
    if main.is_open then main:redraw() end
    if dlg.is_open then dlg:redraw() end
    if inv.is_open then inv:redraw() end
end

function ui.select(name)
    if selected ~= name then dlg.scroll = 0 end
    selected = name
    armed = nil
    if dlg.is_open then dlg:redraw() else open_window(dlg) end
    if inv.is_open then inv:redraw() end      -- the inventory's add buttons now target this profile
    main:redraw()
end

local inv_due = nil
-- The game's inventory changed (items moved, picked up, used): the inventory list is redrawn shortly after, once the
-- game's own copy has caught up with the packet.
function ui.inventory_changed()
    if inv.is_open and not inv_due then inv_due = os.clock() + 0.5 end
end

-- Per frame: keep the backgrounds sized to their text (the engine reports a text's size a frame late).
function ui.tick()
    for _, w in ipairs({ main, dlg, inv }) do
        if w.is_open and w.frame and w.frame:fit() then w:place_decor() end
    end
    if inv_due and os.clock() >= inv_due then
        inv_due = nil
        if inv.is_open then inv:redraw() end
    end
end

function ui.contains(mx, my) return main:contains(mx, my) or dlg:contains(mx, my) or inv:contains(mx, my) end

local function do_action(action, key)
    -- Dropping needs two clicks on the same [D]: the first arms it (yellow), the second confirms. Anything else disarms.
    if action == 'protect' then
        armed = nil
        hooks.protect(key[2])
        ui.refresh()
        return
    end
    if action == 'rm' then
        armed = nil
        hooks.toggle(selected, key[1], key[2])
        ui.refresh()
        return
    end
    if action == 'move' then
        local to, name = key[2], key[3]
        if to == 'drop' then
            if hooks.protected(name) then
                armed = nil
                hooks.say(name .. ' is protected: unlock it with [!] in the inventory view before moving it to a drop list.')
                dlg:redraw()
                return
            end
            if not (armed and armed.move and armed.name == name and armed.target == selected) then
                armed = { target = selected, name = name, move = true }
                dlg:redraw()
                return
            end
        end
        armed = nil
        hooks.toggle(selected, to, name)
        ui.refresh()
        return
    end
    if action == 'tog' and key[1] == 'drop' and hooks.protected(key[2]) then
        armed = nil
        local listed = false
        for _, r in ipairs(inventory_rows()) do if r[2] == key[2] and r[6] then listed = true end end
        if not listed then
            hooks.say(key[2] .. ' is protected: unlock it with [!] before adding it to a drop list.')
            inv:redraw()
            return
        end
    end
    if action == 'tog' and key[1] == 'drop' then
        local rows = inventory_rows()
        local listed = false
        for _, r in ipairs(rows) do if r[2] == key[2] and r[6] then listed = true end end
        if not listed then
            if not (armed and armed.name == key[2] and armed.target == target()) then
                armed = { target = target(), name = key[2] }
                inv:redraw()
                return
            end
        end
        armed = nil
    else
        armed = nil
    end
    if action == 'new' then naming = ''; ui.status = ''; main:redraw(); return end
    if action == 'cancel' then naming = nil; main:redraw(); return end
    if action == 'close' then ui.close(); return end
    if action == 'dclose' then close_window(dlg); selected = nil; main:redraw(); if inv.is_open then inv:redraw() end; return end
    if action == 'iclose' then close_window(inv); main:redraw(); return end
    if action == 'inv' then
        if inv.is_open then
            close_window(inv)
        else
            inv.scroll = 0
            open_window(inv)
        end
        main:redraw()
        return
    end
    if action == 'refresh' then inv:redraw(); return end
    if action == 'tog' then
        hooks.toggle(target(), key[1], key[2])
        ui.refresh()
        return
    end
    if action == 'select' then ui.status = ''; ui.select(key); return end
    if action == 'prev' then page = page - 1; main:redraw(); return end
    if action == 'next' then page = page + 1; main:redraw(); return end
    if action == 'load' then
        if selected and hooks.load(selected) then ui.status = 'Loaded ' .. selected else ui.status = '' end
    elseif action == 'unload' then
        hooks.unload()
        ui.status = 'Unloaded'
    elseif action == 'reload' then
        hooks.reload()
        ui.status = 'Reloaded profiles.lua'
    elseif action == 'up' then
        local w = (key == 'inv') and inv or dlg
        w.scroll = math.max(0, w.scroll - WHEEL_STEP)
    elseif action == 'down' then
        local w = (key == 'inv') and inv or dlg
        w.scroll = w.scroll + WHEEL_STEP
    end
    ui.refresh()
end

-- Click: buttons first, anywhere else on a window starts dragging it.
function ui.click(mx, my)
    for _, w in ipairs({ inv, dlg, main }) do
        if w:contains(mx, my) then
            local action, key = w:hit(mx, my)
            if action then do_action(action, key); return true end
            local x, y = w.frame:rect()
            w.drag = { dx = mx - x, dy = my - y }
            return true
        end
    end
    return false
end

function ui.drag(mx, my)
    for _, w in ipairs({ main, dlg, inv }) do
        if w.drag and w.frame then
            move_to(w, mx - w.drag.dx, my - w.drag.dy)
            return true
        end
    end
    return false
end

-- Returns true when a drag ended (the caller saves the settings).
function ui.release()
    local ended = false
    if main.drag then
        main.drag = nil
        settings.UiX, settings.UiY = main.frame:rect()
        ended = true
    end
    if dlg.drag then
        dlg.drag = nil
        settings.DlgX, settings.DlgY = dlg.frame:rect()
        ended = true
    end
    if inv.drag then
        inv.drag = nil
        settings.InvX, settings.InvY = inv.frame:rect()
        ended = true
    end
    return ended
end

-- Wheel over a dialog scrolls its list (delta > 0 = wheel up).
function ui.wheel(mx, my, delta)
    for _, w in ipairs({ inv, dlg }) do
        if w:contains(mx, my) then
            local rows
            if w == inv then
                rows = inventory_rows()
            else
                local p = selected and (hooks.profiles() or {})[selected]
                rows = p and dialog_rows(p) or {}
            end
            w.scroll = w.scroll - (delta > 0 and WHEEL_STEP or -WHEEL_STEP)
            w.scroll = math.max(0, math.min(w.scroll, max_scroll(rows)))
            w:redraw()
            return true
        end
    end
    return main:contains(mx, my)
end

-- Keyboard while a new profile name is being typed. Returns true when the key is swallowed (every key, so typing
-- never reaches the game). Names: letters (stored lower case), digits, - and _ (shift + minus), at most 20 characters.
local DIK = {}
do
    local rows = { { 0x10, 'qwertyuiop' }, { 0x1E, 'asdfghjkl' }, { 0x2C, 'zxcvbnm' }, { 0x02, '1234567890' } }
    for _, r in ipairs(rows) do
        for i = 1, #r[2] do DIK[r[1] + i - 1] = r[2]:sub(i, i) end
    end
    DIK[0x0C] = '-'
    local pad = { [0x52] = '0', [0x4F] = '1', [0x50] = '2', [0x51] = '3', [0x4B] = '4', [0x4C] = '5', [0x4D] = '6', [0x47] = '7', [0x48] = '8', [0x49] = '9' }
    for k, v in pairs(pad) do DIK[k] = v end
end

function ui.key(dik, down)
    if dik == 0x2A or dik == 0x36 then shift = down and true or false end
    if not naming or not main.is_open then return false end
    if not down then return true end
    if dik == 0x01 then
        naming = nil
    elseif dik == 0x1C or dik == 0x9C then
        local name = naming
        if name == '' then
            ui.status = 'Type a name first'
        elseif (hooks.profiles() or {})[name] then
            ui.status = '"' .. name .. '" already exists'
        else
            local ok, err = hooks.create(name)
            if ok then
                naming = nil
                ui.status = 'Created ' .. name
                ui.select(name)
                return true
            end
            ui.status = tostring(err or 'Could not create it')
        end
    elseif dik == 0x0E then
        naming = naming:sub(1, -2)
    else
        local ch = DIK[dik]
        if ch == '-' and shift then ch = '_' end
        if ch and #naming < 20 then naming = naming .. ch end
    end
    main:redraw()
    return true
end

function ui.destroy()
    for _, w in ipairs({ main, dlg, inv }) do
        for _, sh in ipairs(w.shapes) do sh:destroy() end
        w.shapes = {}
        if w.frame then w.frame:destroy(); w.frame = nil end
    end
end

ui._W, ui._CONTENT, ui._VISIBLE = W, CONTENT, VISIBLE
return ui
