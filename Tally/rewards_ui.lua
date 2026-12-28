-- rewards_ui.lua: the rewards window (//tt rewards). Plain text in one box like the settings window; clicks are matched
-- against character cells (fixed-width font). Shows the pinned items (settings > Rewards): gained this session and per hour.

local M = {}
local Frame = require('frame')
local rewards = require('rewards')
local metrics = require('metrics')
local gear = require('gear')
local g = gear.new()

-- Columns: Item | Gained | Spent | Rolling | /hour. Item is 16 wide so a 15-letter name ("Conquest Points") keeps a space before
-- the number even when Gained is at its widest ("+10,000,000" is 11).
local NW, GW, SW, RW, HW = 16, 11, 8, 9, 8
local CONTENT = NW + GW + SW + RW + HW      -- 52
local W = CONTENT + 4                       -- characters per line, margins included
local MINC = CONTENT - 7                    -- column of the [-] button; [X] is 4 columns after it
local frame, settings, hooks
local is_open, pending, drag = false, false, nil
local lines, zones = {}, {}
M.status = ''

local function fit(s, n)
    s = tostring(s)
    if #s > n then return s:sub(1, n) end
    return s .. string.rep(' ', n - #s)
end
local function rfit(s, n)
    s = tostring(s)
    if #s > n then return s:sub(1, n) end
    return string.rep(' ', n - #s) .. s
end
local function framed(c) return '  ' .. fit(c, CONTENT) .. '  ' end

-- Builds the window: returns plain lines, zones[line] = { { from, to, action } }, and colours[line] = r,g,b (or nil)
function M.layout(s)
    local out, zs, cols = {}, {}, {}
    local function add(c, z, col) out[#out + 1] = framed(c); zs[#out] = z or {}; cols[#out] = col; return #out end
    local rs = s.rewards or {}
    local btn = rewards.is_stopped() and '[Start]' or '[Stop]'          -- centred in the space between the title and [-]
    local from = 16 + math.floor((MINC - 16 - #btn) / 2)
    local mini = rs.collapsed and true or false
    add(fit(' Tally - Rewards', from) .. fit(btn, MINC - from) .. (mini and '[+]' or '[-]') .. ' [X]', { { MINC + 4, MINC + 6, 'close' }, { MINC, MINC + 2, 'min' }, { -2, -1, 'settings' }, { from, from + #btn - 1, 'run' } }, { 255, 255, 255 })
    if mini then return out, zs, cols end                            -- minimized: the title bar only
    add(string.format('since %s   %s%s', os.date('%H:%M', rewards.since()), metrics.fmt_time(rewards.elapsed()), rewards.is_stopped() and '   STOPPED' or ''), nil, rewards.is_stopped() and { 255, 190, 90 } or { 150, 165, 200 })
    add('')
    add(fit('Item', NW) .. rfit('Gained', GW) .. rfit('Spent', SW) .. rfit('Rolling', RW) .. rfit('/hour', HW), nil, { 150, 165, 200 })
    local rows = rewards.rows(rs.pins or rewards.DEFAULT_PINS)
    local missing = false
    if #rows == 0 then add('nothing pinned: settings > Rewards', nil, { 120, 126, 140 }) end
    for i, r in ipairs(rows) do
        local gained = r.known and rewards.fmt(r.value) or '-'
        local per = (r.known and (r.value or 0) > 0) and rewards.short(r.per_hour or 0) or ''
        local spent = (r.known and (r.spent or 0) > 0) and rewards.short(r.spent) or ''
        local roll = (r.known and (r.value or 0) > 0) and rewards.short(r.rolling or 0) or ''
        if not r.known and r.key ~= 'gil' then missing = true end
        local col = (not r.known and { 120, 126, 140 }) or ((r.value or 0) > 0 and { 120, 235, 120 }) or { 235, 235, 235 }
        add(fit(r.label, NW - 1) .. ' ' .. rfit(gained, GW) .. rfit(spent, SW) .. rfit(roll, RW) .. rfit(per, HW), nil, col)
    end
    add('')
    if missing and not rewards.has_snapshot() then
        add('Press [Refresh] to read the', nil, { 255, 190, 90 }); add('currency lists (sets the start).', nil, { 255, 190, 90 })
    elseif missing then
        add('- = not in the currency lists', nil, { 120, 126, 140 })
    end
    add('[Refresh] [Reset]', { { 0, 8, 'refresh' }, { 10, 16, 'reset' } })
    add('[Report]  [Save file]', { { 0, 7, 'report' }, { 10, 20, 'save' } })
    add(M.status or '', nil, { 150, 165, 200 })
    return out, zs, cols
end

local function colour(l, c, line_no)
    if line_no == 1 then
        l = l:gsub('%[X%]', '\\cr\\cs(235,70,70)[X]\\cr', 1)
        l = l:gsub('%[[%-%+]%]', '\\cr\\cs(120,190,255)%0\\cr\\cs(255,255,255)', 1)
        l = l:gsub('%[Start%]', '\\cr\\cs(80,220,80)[Start]\\cr\\cs(255,255,255)', 1)
        l = l:gsub('%[Stop%]', '\\cr\\cs(235,70,70)[Stop]\\cr\\cs(255,255,255)', 1)
        return '\\cs(255,255,255)' .. l
    end
    l = l:gsub('%[Refresh%]', '\\cs(120,190,255)[Refresh]\\cr', 1):gsub('%[Reset%]', '\\cs(235,70,70)[Reset]\\cr', 1)
         :gsub('%[Start%]', '\\cs(80,220,80)[Start]\\cr', 1):gsub('%[Stop%]', '\\cs(235,70,70)[Stop]\\cr', 1):gsub('%[Report%]', '\\cs(80,220,80)[Report]\\cr', 1):gsub('%[Save file%]', '\\cs(120,190,255)[Save file]\\cr', 1)
    if c then l = string.format('\\cs(%d,%d,%d)%s\\cr', c[1], c[2], c[3], l) end
    return l
end

function M.place_gear()
    gear.place(g, frame, #lines, W, is_open and not pending, settings)
end

local function redraw()
    if not frame then return end
    local cols
    lines, zones, cols = M.layout(settings)
    local shown = {}
    for i, l in ipairs(lines) do shown[i] = colour(i == 1 and gear.head(l, settings) or l, cols[i], i) end
    frame:update(table.concat(shown, '\n'))
    M.place_gear()
end

function M.init(s, h) settings, hooks = s, h end
function M.is_open() return is_open end
function M.refresh() if frame and is_open then redraw() end end
function M.contains(mx, my) return is_open and not pending and frame ~= nil and frame:contains(mx, my) end
function M.set_alpha(a) if frame then frame:set_alpha(a) end end
function M.set_size(n) if frame then frame:set_size(n); redraw() end end
function M.set_icon() if frame and is_open then redraw() end end
-- Minimize to the title bar (true) or expand (false); nil toggles. Kept with the settings.
function M.set_collapsed(b)
    settings.rewards = settings.rewards or {}
    if b == nil then b = not settings.rewards.collapsed end
    settings.rewards.collapsed = b and true or false
    if hooks and hooks.persist then hooks.persist() end
    redraw()
end
function M.collapsed() return settings and settings.rewards and settings.rewards.collapsed and true or false end

function M.open()
    if is_open then return end
    if not frame then
        local look = {}
        for k, v in pairs(settings.hud) do look[k] = v end
        frame = Frame.new(look, { x = 100, y = 100 })
        frame:set_alpha((settings.hud.bg and settings.hud.bg.alpha) or 225)
        frame:set_size((settings.hud.text and settings.hud.text.size) or 12)
    end
    is_open = true
    M.status = ''
    redraw()
    local rs = settings.rewards or {}
    if (rs.x or -1) >= 0 and (rs.y or -1) >= 0 then
        pending = false; frame:move(rs.x, rs.y); frame:show(); M.place_gear()
    else
        pending = true; frame:hide()        -- placed once its text has been measured (tick)
    end
    if hooks.opened then hooks.opened() end
end

function M.close()
    is_open = false; drag = nil; pending = false
    if frame then frame:hide() end
    gear.hide(g)
end
function M.toggle() if is_open then M.close() else M.open() end end

function M.destroy()
    gear.destroy(g)
    if frame then frame:destroy(); frame = nil end
    is_open = false
end

-- first placement: just right of the panel, tops aligned (left of it when there is no room)
local function default_place()
    frame:fit()
    local _, _, fw, fh = frame:rect()
    if fw <= 0 or fh <= 0 then return false end
    local px, py, pw = hooks.panel_rect()
    if not px then px, py, pw = 100, 100, 0 end
    local x = px + (pw or 0) + 10
    local sw = hooks.screen_width and hooks.screen_width()
    if sw and x + fw > sw - 4 then x = math.max(4, px - fw - 10) end
    local y = py
    local sh = hooks.screen_height and hooks.screen_height()
    if sh and y + fh > sh - 4 then y = math.max(4, sh - fh - 4) end
    frame:move(x, y); frame:show(); pending = false
    M.place_gear()
    return true
end

function M.tick()
    if not (frame and is_open) then return end
    if pending then default_place() elseif frame:fit() then M.place_gear() end
end

function M.drag(mx, my)
    if not drag or not frame then return false end
    frame:move(mx - drag.dx, my - drag.dy)
    M.place_gear()
    return true
end
function M.release()
    if not drag then return false end
    drag = nil
    local x, y = frame:rect()
    settings.rewards = settings.rewards or {}
    settings.rewards.x, settings.rewards.y = x, y
    return true
end

-- Which action is under (mx, my)? Pure geometry.
function M.hit(mx, my)
    if not is_open or not frame then return nil end
    frame:fit()
    if frame.w <= 0 or frame.h <= 0 or #lines == 0 then return nil end
    local tx, ty = frame:origin()
    local charw, lineh = frame.w / W, frame.h / #lines
    if mx < tx or my < ty then return nil end
    local line = math.floor((my - ty) / lineh) + 1
    local col = math.floor((mx - tx) / charw) - 2
    for _, z in ipairs(zones[line] or {}) do
        if col >= z[1] and col <= z[2] then return z[3] end
    end
    return nil
end

function M.click(mx, my)
    if not is_open then return false end
    local action = M.hit(mx, my)
    if action == 'close' then M.close(); return true end
    if action == 'min' then M.set_collapsed(); return true end
    if action then
        local fn = hooks[action]
        if fn then M.status = fn() or '' end
        redraw(); return true
    end
    if frame ~= nil and not pending and frame:contains(mx, my) then
        local x, y = frame:rect()
        drag = { dx = mx - x, dy = my - y }
        return true
    end
    return false
end

return M
