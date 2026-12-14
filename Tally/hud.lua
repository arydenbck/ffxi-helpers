-- hud.lua ("Compact" layout): a header line, then one row per player drawn on a job/kind-coloured bar.
-- Only rank, name, DPS and % are on the row (plus any columns switched on in the settings window); everything
-- else for a player is in a tooltip box that shows while the mouse is over that row.

local hud = {}
local texts = require('texts')
local metrics = require('metrics')

local Frame = require('frame')
local frame
local bars = {}       -- one translucent image per row, behind the text, width = share of the top player
local tip            -- tooltip Frame
local tip_key, tip_row  -- which player's tooltip is showing
local rowrecs = {}   -- per drawn row: { key, rec, color, share }
local images_ok, images = pcall(require, 'images')
local settings
local line_count = 0
local bar_sig = ''
local last_draw = 0
local last_text = nil
hud.self_id = nil
local on_move        -- called with the panel's new position whenever it moves (the settings window follows it)

local function pad(s, w, left)
    local n = w - #s
    if n <= 0 then return s end
    if left then return s .. string.rep(' ', n) end
    return string.rep(' ', n) .. s
end

function hud.init(s, moved)
    settings = s
    on_move = moved
    local look = {}
    for k, v in pairs(settings.hud or {}) do look[k] = v end
    settings.hud = settings.hud or {}
    settings.hud.pos = settings.hud.pos or { x = 0, y = 0 }
    frame = Frame.new(look, settings.hud.pos)
    if settings.visible then frame:show() else frame:hide() end
    local tl = {}
    for k, v in pairs(look) do tl[k] = v end
    tl.bg = { alpha = 235, red = 10, green = 12, blue = 16 }
    tip = Frame.new(tl, { x = 0, y = 0 })
    tip:hide()
    hud.set_alpha(look.bg and look.bg.alpha or 225)
    local sz = look.text and look.text.size
    if sz then frame:set_size(sz); tip:set_size(sz) end
end

-- ---- geometry: all measured from the text itself (see frame.lua) ----
-- Returns text origin x, y, line height, character width, or nil before the first draw.
local function metrics_of_text()
    if not frame or line_count <= 0 or not hud.max_chars then return nil end
    frame:fit()
    if frame.w <= 0 or frame.h <= 0 then return nil end
    local tx, ty = frame:origin()
    return tx, ty, frame.h / line_count, frame.w / hud.max_chars
end

-- ---- settings icon: a small gear image in the header, left of "Name" ----
local icon, icon_rect
hud.icon_file = 'icon.png'

function hud.update_icon()
    local tx, ty, lineh, charw = metrics_of_text()
    if not (settings and settings.visible and tx) then
        icon_rect = nil
        if icon then icon:hide() end
        return
    end
    local prefix = hud.name_prefix or 2
    local size = math.floor(math.min(lineh, prefix * charw)) - 1
    if size < 6 then icon_rect = nil; if icon then icon:hide() end return end
    local ix = tx + math.floor((prefix * charw - size) / 2)
    local iy = ty + (lineh - size) / 2                   -- header is the first line
    -- The clickable area is always the blank space in front of "Name", whichever way the gear is drawn.
    icon_rect = { x = tx, y = ty, w = prefix * charw, h = lineh }
    if (settings.icon or 'image') ~= 'image' or not images_ok then
        if icon then icon:hide() end
        return
    end
    if not icon then
        local okc, img = pcall(images.new, { color = { alpha = 255, red = 255, green = 255, blue = 255 },
            size = { width = size, height = size }, pos = { x = ix, y = iy }, draggable = false,
            texture = { path = (windower.addon_path or '') .. hud.icon_file, fit = true } })
        if not okc then images_ok = false; return end
        icon = img
    else
        icon:pos(ix, iy); icon:size(size, size)
    end
    icon:show()
end

-- Is the point on the gear icon? (the icon is only drawn while the panel is)
function hud.icon_hit(mx, my)
    local r = icon_rect
    if not r or not (settings and settings.visible) then return false end
    return mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h
end

-- Is the point on the [-] / [+] in the header? (minimizes the panel to its title bar, or expands it again)
function hud.min_hit(mx, my)
    if not (settings and settings.visible and hud.min_col) then return false end
    local tx, ty, lineh, charw = metrics_of_text()
    if not tx then return false end
    local x0 = tx + hud.min_col * charw
    return mx >= x0 and mx <= x0 + 3 * charw and my >= ty and my <= ty + lineh
end

-- Is the point on the [X] at the right end of the header? (hides the panel)
function hud.close_hit(mx, my)
    if not (settings and settings.visible and hud.close_col) then return false end
    local tx, ty, lineh, charw = metrics_of_text()
    if not tx then return false end
    local x0 = tx + hud.close_col * charw
    return mx >= x0 and mx <= x0 + 3 * charw and my >= ty and my <= ty + lineh
end

-- The panel: x, y, width, height (background included), or nil while hidden.
function hud.panel_rect()
    if not frame or not settings or not settings.visible then return nil end
    frame:fit()
    return frame:rect()
end

-- Minimize to the title bar (true) or expand (false); nil toggles.
function hud.set_collapsed(b)
    if not settings then return end
    if b == nil then b = not settings.collapsed end
    settings.collapsed = b and true or false
    hud.hide_tip(); hud.force(); hud.redraw = true
end
function hud.collapsed() return settings and settings.collapsed and true or false end
function hud.set_stopped(b) hud.stopped = b and true or false end
function hud.contains(mx, my) return frame ~= nil and frame:contains(mx, my) end

-- Move the panel and everything that belongs to it, all in the same call (so a drag never lags).
function hud.move(x, y)
    if not frame then return end
    frame:move(x, y)
    settings.hud.pos.x, settings.hud.pos.y = x, y
    hud.update_bars(); hud.update_icon(); hud.hide_tip()
    if on_move then on_move(x, y) end
end

-- ---- row bars: one translucent image per row, sized from the text geometry ----
-- Job colours and the colours for players whose job is not known (trusts, members not yet seen). All 34 were picked to
-- be as far apart from each other as possible, so no two rows look alike and a name colour never matches a job colour.
local JOB = {
    WAR = {220,65,55}, MNK = {230,140,45}, WHM = {235,235,235}, BLM = {65,105,230},
    RDM = {230,70,150}, THF = {75,185,90}, PLD = {235,210,70}, DRK = {125,55,175},
    BST = {132,96,120}, BRD = {60,190,185}, RNG = {72,156,216}, SAM = {144,108,60},
    NIN = {228,156,228}, DRG = {60,228,60}, SMN = {228,132,132}, BLU = {228,60,228},
    COR = {228,204,144}, PUP = {180,228,60}, DNC = {120,144,60}, SCH = {72,120,132},
    GEO = {108,96,168}, RUN = {180,156,144} }
local PAL = {
    {60,228,180}, {180,228,144}, {180,168,204}, {156,72,144},
    {144,204,228}, {228,108,216}, {192,156,60}, {216,60,96},
    {228,156,108}, {156,60,228}, {168,120,228}, {168,84,60} }
-- Every player on screen gets a colour of their own, whatever their job (the colours are there to tell the rows apart).
-- A known job asks for its job colour, anyone else for a colour taken from the name; if that colour is already worn by
-- someone on screen, the free colour that is farthest from all the colours in use is taken instead. A player keeps their
-- colour while they stay; a colour is free again once its owner is off the list.
local ALL = {}
for _, k in ipairs({ 'WAR','MNK','WHM','BLM','RDM','THF','PLD','DRK','BST','BRD','RNG','SAM','NIN','DRG','SMN','BLU','COR','PUP','DNC','SCH','GEO','RUN' }) do ALL[#ALL + 1] = JOB[k] end
for _, c in ipairs(PAL) do ALL[#ALL + 1] = c end
local assigned, used, active = {}, {}, {}      -- name -> ALL index; ALL index -> name; names on the list right now
function hud.set_active(names) active = {}; for _, n in ipairs(names) do active[n] = true end end
local function taken(idx) local o = used[idx]; return o ~= nil and active[o] == true end
local function dist2(a, b) return (a[1]-b[1])^2 + (a[2]-b[2])^2 + (a[3]-b[3])^2 end
local function farthest_free()
    local best, bd
    for i, c in ipairs(ALL) do
        if not taken(i) then
            local m = math.huge
            for j, o in pairs(used) do if active[o] and j ~= i then m = math.min(m, dist2(c, ALL[j])) end end
            if not bd or m > bd then best, bd = i, m end
        end
    end
    return best
end
local function color_of(r, job)
    if r.kind == 'pet' then return { 120, 170, 140 } end
    local nm = r.name or '?'
    active[nm] = true
    local idx = assigned[nm]
    if idx and used[idx] ~= nm then idx = nil end          -- someone else took the colour while this name was away
    if not idx then
        local want
        if job and JOB[job.main] then
            for i = 1, 22 do if ALL[i] == JOB[job.main] then want = i end end
        else
            local h = 0
            for i = 1, #nm do h = (h * 31 + nm:byte(i)) % 997 end
            want = 22 + h % #PAL + 1
        end
        idx = (want and not taken(want)) and want or farthest_free() or want or 1
        assigned[nm] = idx
        used[idx] = nm
    end
    return ALL[idx]
end
hud.color_of = color_of
hud.JOB, hud.PAL = JOB, PAL

-- One line per drawn row, for //tt colors: name, kind, party, job and the colour the bar was given.
function hud.color_report(job_of, party_of)
    local out = {}
    for i, r in ipairs(rowrecs) do
        if r.rec then
            local j = job_of and job_of(r.key)
            out[#out + 1] = string.format('%d %s kind=%s party=%s job=%s/%s bar=%d,%d,%d img=%s', i, r.rec.name or '?', tostring(r.rec.kind),
                tostring(party_of and party_of(r.key)), j and j.main or '-', j and j.sub or '-', r.color[1], r.color[2], r.color[3],
                bars[i] and string.format('%s,%s,%s', tostring(bars[i].r or '?'), tostring(bars[i].g or '?'), tostring(bars[i].b or '?')) or 'none')
        end
    end
    return out
end

function hud.update_bars()
    local tx, ty, lineh = metrics_of_text()
    local show = settings and settings.visible and images_ok and tx
    if not show then
        for _, b in ipairs(bars) do b:hide() end
        bar_sig = ''
        return
    end
    local fx, _, fw = frame:rect()
    local sig = { fx, ty, fw, lineh, line_count, #rowrecs }
    for i, r in ipairs(rowrecs) do sig[#sig + 1] = r.share; sig[#sig + 1] = r.line; sig[#sig + 1] = r.color[1] + r.color[2] + r.color[3] end
    sig = table.concat(sig, ':')
    if sig == bar_sig then return end
    bar_sig = sig
    for i, r in ipairs(rowrecs) do
        local b = bars[i]
        local w = math.max(2, math.floor((fw - 8) * r.share))
        local by = ty + (r.line - 1) * lineh
        if not b then
            local ok, img = pcall(images.new, { color = { alpha = 120, red = r.color[1], green = r.color[2], blue = r.color[3] },
                size = { width = w, height = lineh - 2 }, pos = { x = fx + 4, y = by + 1 }, draggable = false })
            if not ok then images_ok = false; return end
            b = img; bars[i] = b
        else
            b:color(r.color[1], r.color[2], r.color[3]); b:alpha(120)
            b:pos(fx + 4, by + 1); b:size(w, lineh - 2)
        end
        b:show()
    end
    for i = #rowrecs + 1, #bars do bars[i]:hide() end
end
function hud.update_bar() hud.update_bars() end    -- old name

function hud.show() if not settings then return end settings.visible = true; if frame then frame:show() end hud.update_bars(); hud.update_icon() end
function hud.hide() if not settings then return end settings.visible = false; if frame then frame:hide() end hud.hide_tip(); hud.update_bars(); hud.update_icon() end
function hud.destroy()
    if icon then icon:destroy(); icon = nil end
    for _, b in ipairs(bars) do b:destroy() end
    bars = {}
    if tip then tip:destroy(); tip = nil end
    if frame then frame:destroy(); frame = nil end
end

-- Called every frame: keeps the background sized to the text (the engine can report a stale size for a frame).
function hud.frame_tick()
    if frame and frame:fit() then hud.update_bars(); hud.update_icon() end
    if tip and tip.visible and tip:fit() then hud.place_tip() end
end

-- ---- tooltip: every column for the player under the mouse ----
-- Which drawn row (1-based) is under the point? nil if none.
function hud.row_at(mx, my)
    local tx, ty, lineh = metrics_of_text()
    if not tx or not (settings and settings.visible) or #rowrecs == 0 then return nil end
    local fx, _, fw = frame:rect()
    if mx < fx or mx > fx + fw or my < ty then return nil end
    local line = math.floor((my - ty) / lineh) + 1
    for i, r in ipairs(rowrecs) do if r.line == line and r.rec then return i end end
    return nil
end

local help = require('help')
local label_info, hover_x, hover_y        -- the column-title line (set by build), and the last mouse position
local TIP_COLS, TIP_W = 3, 15
local function tip_text(rec, color, job)
    local title = (rec.name or '?') .. (job and ('  ' .. job.main .. (job.sub and ('/' .. job.sub) or '')) or '')
    local out = { string.format('\\cs(%d,%d,%d)%s\\cr', color[1], color[2], color[3], title) }
    local items = {}
    items[#items + 1] = 'Total ' .. metrics.fmt_num(rec.total)
    items[#items + 1] = 'DPS ' .. metrics.fmt_num(rec.dps)
    items[#items + 1] = string.format('%.1f%%', rec.pct or 0)
    for _, c in ipairs(metrics.ordered(settings.order)) do
        local ok, v = pcall(c[4], rec)
        if ok and v and v ~= '-' and v ~= '' then items[#items + 1] = c[2] .. ' ' .. v end
    end
    local line = {}
    for i, it in ipairs(items) do
        line[#line + 1] = pad(it, TIP_W, true)
        if #line == TIP_COLS or i == #items then
            out[#out + 1] = (table.concat(line, ' '):gsub('%s+$', '')); line = {}
        end
    end
    return table.concat(out, '\n')
end

-- Background opacity for the panel; the tooltip is always a little more solid than the panel.
function hud.set_alpha(a)
    if frame then frame:set_alpha(a) end
    if tip then tip:set_alpha(math.min(255, math.max(a, 235))) end
end

-- Text size for the panel and its tooltip.
function hud.set_size(n)
    if frame then frame:set_size(n) end
    if tip then tip:set_size(n) end
    bar_sig = ''
    hud.update_bars(); hud.update_icon()
end

function hud.hide_tip()
    tip_key, tip_row = nil, nil
    if tip then tip:hide() end
end

local function show_tip(i)
    local r = rowrecs[i]
    if not (r and tip and r.rec) then hud.hide_tip(); return end
    tip_key, tip_row = r.key, i
    tip:update(tip_text(r.rec, r.color, r.job))
    hud.place_tip()
end

-- Put the tooltip under the panel, or above it when there is no room.
function hud.place_tip()
    local px, py, _, ph = frame:rect()
    local _, _, _, th = tip:rect()
    local x, y = px, py + ph + 8
    local sh = hud.screen_height and hud.screen_height()
    if sh and y + th > sh - 4 then y = math.max(4, py - th - 8) end     -- no room below: above the panel
    tip:move(x, y)
    tip:show()
end

-- Which column title (a key such as 'hit' or 'dps') is under the point on the label line? nil if none.
function hud.label_at(mx, my)
    if not label_info then return nil end
    local tx, ty, lineh, cw = metrics_of_text()
    if not tx or not (settings and settings.visible) then return nil end
    local fx, _, fw = frame:rect()
    if mx < fx or mx > fx + fw then return nil end
    if math.floor((my - ty) / lineh) + 1 ~= label_info.line then return nil end
    local col = math.floor((mx - tx) / cw)
    for _, c in ipairs(label_info.cols) do
        if col >= c[2] and col <= c[3] then return c[1], c[4] end
    end
    return nil
end

local function show_help(key, header)
    local text = help.render(key, header)
    if not (tip and text) then hud.hide_tip(); return end
    tip_key, tip_row = 'col:' .. key, nil
    tip:update(text)
    hud.place_tip()
end

-- Mouse moved to (mx, my): show, move or hide the tooltip (a player's numbers over a row, a column's meaning over its title).
function hud.hover(mx, my)
    hover_x, hover_y = mx, my
    local i = hud.row_at(mx, my)
    if i then
        if rowrecs[i] and rowrecs[i].key == tip_key and tip and tip.visible then return end
        show_tip(i)
        return
    end
    local key, header = hud.label_at(mx, my)
    if key then
        if tip_key == 'col:' .. key and tip and tip.visible then return end
        show_help(key, header)
        return
    end
    if tip_key then hud.hide_tip() end
end

-- ---- views: each returns title, head (without the name cell), and rows { key, name, cells } ----
local function damage_view(store, roster, now)
    local rows = metrics.damage_rows(store.players(), settings.merge, store.elapsed(now), roster.info)
    local on = {}
    for _, c in ipairs(metrics.ordered(settings.order)) do
        if metrics.col_on(settings.cols, c) then on[#on + 1] = c end
    end
    local hmap = {}
    for _, hr in ipairs(metrics.hand_rows(store.players(), settings.merge, roster.info)) do hmap[hr.key] = hr end
    local head, hkeys = { 'DPS', '%' }, { 'dps', 'pct' }
    for _, c in ipairs(on) do head[#head + 1] = c[2]; hkeys[#hkeys + 1] = c[1] end
    local out = {}
    for _, r in ipairs(rows) do
        r.h = hmap[r.key]
        local cells = { metrics.fmt_num(r.dps), string.format('%.1f%%', r.pct) }
        for _, c in ipairs(on) do cells[#cells + 1] = c[4](r) end
        out[#out + 1] = { key = r.key, name = r.name, cells = cells, rec = r }
    end
    return 'Tally', head, out, hkeys
end

hud.views = { damage = damage_view }

-- Layout: header line (gear, title, clock, party DPS), then one line per player: rank, name, DPS, %, extras.
local PARTY_NAMES = { [0] = 'Other', 'Party 1', 'Party 2', 'Party 3' }

local function build(store, roster, now)
    local view = hud.views[settings.view] or damage_view
    local title, vhead, rows, hkeys = view(store, roster, now)
    hud.name_prefix = 2
    local lead = string.rep(' ', hud.name_prefix)
    if settings.icon == 'text' then lead = '* ' end
    local top_total, all_total, party_dps = 0, 0, 0
    for _, r in ipairs(rows) do
        if r.rec then
            if r.rec.total > top_total then top_total = r.rec.total end
            all_total = all_total + r.rec.total
            party_dps = party_dps + (r.rec.dps or 0)
        end
    end
    -- sections: one flat list, or one per party when grouping is on (each party's rows keep their overall order)
    local sections = {}
    if settings.group then
        local by = {}
        for _, r in ipairs(rows) do
            local p = (roster and roster.party_of and roster.party_of(r.key)) or 0
            by[p] = by[p] or {}
            by[p][#by[p] + 1] = r
        end
        for _, p in ipairs({ 1, 2, 3, 0 }) do
            if by[p] then sections[#sections + 1] = { party = p, rows = by[p] } end
        end
    else
        sections[1] = { rows = rows }
    end
    local ncols = #vhead
    -- entries: { kind = 'party'|'row', ... } in the order they are drawn
    local entries, maxrank = {}, 1
    for _, sec in ipairs(sections) do
        if sec.party then
            local tot, dps = 0, 0
            for _, r in ipairs(sec.rows) do if r.rec then tot = tot + r.rec.total; dps = dps + (r.rec.dps or 0) end end
            sec.total, sec.dps = tot, dps
            local cells = { metrics.fmt_num(dps), string.format('%.1f%%', all_total > 0 and (tot * 100 / all_total) or 0) }
            for j = 3, ncols do cells[j] = '' end
            entries[#entries + 1] = { kind = 'party', party = sec.party, cells = cells, total = tot, n = #sec.rows }
        end
        for i, r in ipairs(sec.rows) do
            if i > settings.top then break end
            local name = r.name or '?'
            if #name > 11 then name = name:sub(1, 11) end
            if i > maxrank then maxrank = i end
            entries[#entries + 1] = { kind = 'row', rank = i, name = name, cells = r.cells, self = (r.key == hud.self_id), r = r }
        end
    end
    local nrows = 0
    for _, e in ipairs(entries) do if e.kind == 'row' then nrows = nrows + 1 end end
    local widths = {}
    for j = 1, ncols do widths[j] = #vhead[j] end
    for _, e in ipairs(entries) do for j = 1, ncols do if #(e.cells[j] or '') > widths[j] then widths[j] = #e.cells[j] end end end
    local function cellstr(cells)
        local parts = {}
        for j = 1, ncols do parts[j] = pad(cells[j] or '', widths[j], false) end
        return table.concat(parts, '  ')
    end
    local rankw = (maxrank >= 10) and 2 or 1
    local body, plain_w = {}, 0
    for i, e in ipairs(entries) do
        local pre = string.rep(' ', rankw + 1)
        local namecell
        if e.kind == 'party' then
            local label = (PARTY_NAMES[e.party] or 'Party') .. (e.n and (' (' .. e.n .. ')') or '')
            if #label > 11 then label = PARTY_NAMES[e.party] or label:sub(1, 11) end
            namecell = '\\cs(150,165,200)' .. label .. '\\cr' .. string.rep(' ', math.max(0, 11 - #label))
        else
            pre = pad(tostring(e.rank), rankw, false) .. ' '
            namecell = pad(e.name, 11, true)
            if e.self and settings.mark ~= 'none' then namecell = '\\cs(255,255,0)' .. e.name .. '\\cr' .. string.rep(' ', 11 - #e.name) end
        end
        local rest = cellstr(e.cells)
        body[i] = pre .. namecell .. '  ' .. rest
        local plain = rankw + 1 + 11 + 2 + #rest
        if plain > plain_w then plain_w = plain end
    end
    local state = hud.stopped and ' (stopped)' or store.running(now) and '' or ((store.started() or next(store.players()) ~= nil) and ' (paused)' or ' (waiting)')
    local head_left = string.format('%s%s  %s%s', lead, title, metrics.fmt_time(store.elapsed(now)), state)
    local head_right = (party_dps > 0) and (metrics.fmt_num(party_dps) .. '/s') or ''
    local mini = settings.collapsed and true or false
    local tail = (head_right ~= '' and (head_right .. ' ') or '') .. '[-] [X]'        -- party DPS, then minimize and hide at the far right
    if mini then tail = (head_right ~= '' and (head_right .. ' ') or '') .. '[+] [X]' end
    plain_w = math.max(plain_w, #head_left + 2 + #tail, 30)
    if mini then plain_w = math.max(hud.full_w or 0, #head_left + 2 + #tail, 30)       -- minimized: same width, title bar only
    else hud.full_w = plain_w end
    hud.close_col = plain_w - 3
    hud.min_col = plain_w - 7
    local lines, recs = {}, {}
    local label_cols
    lines[1] = head_left .. string.rep(' ', math.max(1, plain_w - #head_left - #tail)) ..
        (head_right ~= '' and ('\\cs(255,230,120)' .. head_right .. '\\cr ') or '') ..
        '\\cs(120,190,255)' .. (mini and '[+]' or '[-]') .. '\\cr \\cs(235,70,70)[X]\\cr'
    if mini then
        label_info = nil; rowrecs = {}; line_count = 1; hud.max_chars = plain_w
        hud.set_active({})
        return lines[1]
    end
    -- column labels, only when extra columns are switched on (rank/name/DPS/% are self-explanatory)
    if ncols > 2 and #entries > 0 then
        local labels = {}
        for j = 1, ncols do labels[j] = pad(vhead[j], widths[j], false) end
        local l = string.rep(' ', rankw + 1 + 11 + 2) .. table.concat(labels, '  ')
        lines[#lines + 1] = '\\cs(160,170,190)' .. l .. '\\cr'
        if #l > plain_w then plain_w = #l end
        label_cols = { line = #lines, cols = {} }
        local x = rankw + 1 + 11 + 2
        for j = 1, ncols do
            label_cols.cols[j] = { hkeys and hkeys[j] or '', x, x + widths[j] - 1, vhead[j] }
            x = x + widths[j] + 2
        end
    end
    local max_party = 0
    for _, e in ipairs(entries) do if e.kind == 'party' and e.total > max_party then max_party = e.total end end
    do local names = {}
        for _, e in ipairs(entries) do if e.kind ~= 'party' and e.r and e.r.rec and e.r.rec.kind ~= 'pet' then names[#names + 1] = e.r.rec.name or '?' end end
        hud.set_active(names) end
    for i, e in ipairs(entries) do
        lines[#lines + 1] = body[i]
        if e.kind == 'party' then
            recs[#recs + 1] = { key = 'party' .. e.party, line = #lines, color = { 90, 100, 130 },
                                share = max_party > 0 and (e.total / max_party) or 0, party = true }
        else
            local r = e.r
            local job = roster and roster.job_of and roster.job_of(r.key)
            recs[#recs + 1] = { key = r.key, rec = r.rec, job = job, line = #lines,
                                color = r.rec and color_of(r.rec, job) or { 150, 150, 150 },
                                share = (top_total > 0 and r.rec) and (r.rec.total / top_total) or 0 }
        end
    end
    if nrows == 0 and #entries == 0 then lines[2] = '  no combat recorded yet' end
    label_info = label_cols
    rowrecs = recs
    line_count = #lines
    hud.max_chars = plain_w
    return table.concat(lines, '\n')
end

-- Called from prerender. Only redraws if something changed (or the clock is running).
function hud.update(store, roster, now)
    if not frame or not settings or not settings.visible then return end
    if now - last_draw < 0.5 then return end
    if not (store.is_dirty() or store.running(now) or hud.redraw) then return end
    hud.redraw = false
    last_draw = now
    store.clear_dirty()
    local text = build(store, roster, now)
    if text ~= last_text then
        last_text = text
        frame:update(text)
        bar_sig = ''
    end
    hud.update_bars()
    hud.update_icon()
    if tip_key and tip and tip.visible then      -- keep an open tooltip current
        local i = tip_row
        if not i then                                   -- a column's help text: only check it is still under the mouse
            local key = hud.label_at(hover_x or -1, hover_y or -1)
            if not (key and tip_key == 'col:' .. key) then hud.hide_tip() end
        elseif rowrecs[i] and rowrecs[i].key == tip_key then show_tip(i) else hud.hide_tip() end
    end
end

function hud.force() last_draw = 0; last_text = nil; bar_sig = '' end

-- called every tick: follows the text box if it was dragged
function hud.track() hud.update_bars(); hud.update_icon() end

return hud
