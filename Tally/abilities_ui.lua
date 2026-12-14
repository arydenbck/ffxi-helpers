-- abilities_ui.lua: the Abilities window (//tt abilities). Lowest / highest / average damage per use of each weapon skill and
-- spell, grouped by player. Plain text in one box like the settings window; clicks are matched against character cells.

local M = {}
local Frame = require('frame')
local abilities = require('abilities')
local store = require('store')
local metrics = require('metrics')
local gear = require('gear')
local g = gear.new()

local W = 54              -- characters per line, margins included
local CONTENT = 50
local frame, settings, hooks
local is_open, pending, drag = false, false, nil
local lines, zones = {}, {}
M.status = ''
M.page = 1
local PER_PAGE = 22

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
    local mini = s.abilities and s.abilities.collapsed and true or false
    add(fit(' Tally - Abilities', 43) .. (mini and '[+]' or '[-]') .. ' [X]', { { 47, 49, 'close' }, { 43, 45, 'min' }, { -2, -1, 'settings' } }, { 255, 255, 255 })
    if mini then return out, zs, cols end                            -- minimized: the title bar only
    add('Damage per use, not DPS', nil, { 150, 165, 200 })
    add('')
    add(fit('Ability', 20) .. rfit('Uses', 5) .. rfit('Low', 8) .. rfit('High', 8) .. rfit('Avg', 9), nil, { 150, 165, 200 })
    local pages = abilities.pages(abilities.lines(store.players()), PER_PAGE)
    if M.page > #pages then M.page = math.max(1, #pages) end
    if M.page < 1 then M.page = 1 end
    local shown = pages[M.page] or {}
    if #shown == 0 then add('no weapon skills or spells yet', nil, { 120, 126, 140 }) end
    for _, l in ipairs(shown) do
        if l.kind == 'player' then
            add(l.name, nil, { 255, 230, 120 })
        else
            local nm = fit(' ' .. l.name, 20)
            local col = (l.tag == 'mb' and { 140, 200, 255 }) or (l.tag == 'spell' and { 205, 190, 255 }) or { 225, 225, 225 }
            add(nm .. rfit(l.uses, 5) .. rfit(l.low and metrics.fmt_num(l.low) or '-', 8) .. rfit(l.high and metrics.fmt_num(l.high) or '-', 8) ..
                rfit(l.avg and metrics.fmt_num(l.avg) or '-', 9), nil, col)
        end
    end
    add('')
    add('[<] ' .. fit(M.page .. '/' .. math.max(1, #pages), 5) .. '[>]  [Refresh]', { { 0, 2, 'prev' }, { 9, 11, 'next' }, { 14, 22, 'refresh' } })
    add(M.status or '', nil, { 150, 165, 200 })
    return out, zs, cols
end

local function colour(l, c, line_no)
    if line_no == 1 then
        l = l:gsub('%[X%]', '\\cr\\cs(235,70,70)[X]\\cr', 1)
        l = l:gsub('%[[%-%+]%]', '\\cr\\cs(120,190,255)%0\\cr\\cs(255,255,255)', 1)
        return '\\cs(255,255,255)' .. l
    end
    l = l:gsub('%[Refresh%]', '\\cs(120,190,255)[Refresh]\\cr', 1):gsub('%[<%]', '\\cs(120,190,255)[<]\\cr', 1):gsub('%[>%]', '\\cs(120,190,255)[>]\\cr', 1)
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
    settings.abilities = settings.abilities or {}
    if b == nil then b = not settings.abilities.collapsed end
    settings.abilities.collapsed = b and true or false
    if hooks and hooks.persist then hooks.persist() end
    redraw()
end
function M.collapsed() return settings and settings.abilities and settings.abilities.collapsed and true or false end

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
    local rs = settings.abilities or {}
    if (rs.x or -1) >= 0 and (rs.y or -1) >= 0 then
        pending = false; frame:move(rs.x, rs.y); frame:show(); M.place_gear()
    else
        pending = true; frame:hide()        -- placed once its text has been measured (tick)
    end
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
    settings.abilities = settings.abilities or {}
    settings.abilities.x, settings.abilities.y = x, y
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
    if action == 'prev' then M.page = math.max(1, M.page - 1); redraw(); return true end
    if action == 'next' then M.page = M.page + 1; redraw(); return true end
    if action == 'refresh' then M.status = ''; redraw(); return true end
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
