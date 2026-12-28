-- view.lua (GeasFete): lays the window out as fixed-width text (pure, testable). Returns plain lines, click zones per line, colour
-- spans per line and the shapes (tab / button blocks, rules) to draw behind the text.
--   m  = { list, zones, state, plan, have, shop, chars, exclude, me }   (what the addon knows)
--   st = { tab, page, per_page, status, folded, hide_done, short_only, picking, collapsed }
local core = require('core')

local V = {}
V.W = 74            -- characters per line, margins included
V.CONTENT = 70
V.TITLE = 'GeasFete'

local C = { head = { 150, 165, 200 }, text = { 235, 235, 235 }, dim = { 120, 126, 140 }, btn = { 120, 190, 255 }, ok = { 80, 220, 80 },
            part = { 255, 190, 90 }, none = { 235, 70, 70 }, del = { 235, 70, 70 }, white = { 255, 255, 255 } }
V.colors = C

local function fit(s, n) s = tostring(s); if #s > n then return s:sub(1, n) end return s .. string.rep(' ', n - #s) end
local function rfit(s, n) s = tostring(s); if #s > n then return s:sub(1, n) end return string.rep(' ', n - #s) .. s end
V.fit, V.rfit = fit, rfit

-- "Scarletite Ingot (Aruthacondoin, Katanya)", cut to width: as many characters as fit, then "+N"
local function with_mules(name, mules, width)
    name = tostring(name)
    if #name > width then name = name:sub(1, width) end
    if not mules or #mules == 0 then return name end
    local shown, i = {}, 0
    while i < #mules do
        local try = table.concat(shown, ', ') .. (#shown > 0 and ', ' or '') .. mules[i + 1]
        local rest = #mules - (i + 1)
        if #name + 2 + #try + (rest > 0 and 4 or 0) + 1 > width and i > 0 then break end
        shown[#shown + 1] = mules[i + 1]; i = i + 1
        if #name + 3 + #table.concat(shown, ', ') > width then break end
    end
    local left = #mules - #shown
    local inner = table.concat(shown, ', ')
    if left > 0 then inner = inner .. (#shown > 0 and ', ' or '') .. '+' .. left end
    local out = name .. ' (' .. inner .. ')'
    if #out > width then out = out:sub(1, width) end
    return out
end
V.with_mules = with_mules

local function short_zone(z) return (z:gsub('^Escha %- ', '')) end
V.short_zone = short_zone

local COVER = { ok = C.ok, part = C.part, none = C.none }

function V.tab_names(m)
    local t = {}
    for i, z in ipairs(m.zones) do t[i] = short_zone(z) end
    t[#t + 1] = 'Rollup'; t[#t + 1] = 'Shop'; t[#t + 1] = 'Mules'
    return t
end

function V.tab_kind(m, tab)
    if tab <= #m.zones then return 'zone' end
    return ({ 'rollup', 'shop', 'mules' })[tab - #m.zones] or 'zone'
end

function V.layout(m, st)
    local lines, zones, spans, decor = {}, {}, {}, {}
    local function add(text, z, sp) lines[#lines + 1] = text; zones[#lines] = z or {}; spans[#lines] = sp or {}; return #lines end

    local total, done = #m.list, 0
    for _, e in ipairs(m.list) do if m.state.done[e.key] then done = done + 1 end end
    local head = fit(V.TITLE, 10) .. fit(m.me or '-', 22) .. rfit(done .. '/' .. total .. ' NMs done', 30) .. ' ' .. (st.collapsed and '[+]' or '[-]') .. ' [X]'
    add(head, { { 63, 65, 'min' }, { 67, 69, 'close' } },
        { { 0, 7, C.white }, { 10, 31, C.head }, { 32, 61, done == total and C.ok or C.head }, { 63, 65, C.btn }, { 67, 69, C.del } })
    if st.collapsed then return lines, zones, spans, 1, decor end

    -- tabs
    local names = V.tab_names(m)
    local tl, tz, tx = '', {}, 0
    for i, nm in ipairs(names) do
        local lab = ' ' .. nm .. ' '
        tl = tl .. lab .. ' '; tz[#tz + 1] = { tx, tx + #lab - 1, 'tab', i }
        decor[#decor + 1] = { #lines + 1, tx, tx + #lab - 1, 'chip', i == st.tab }
        tx = tx + #lab + 1
    end
    add(tl, tz)
    decor[#decor + 1] = { add(''), 0, V.CONTENT - 1, 'rule' }

    local function chips(prefix, items)          -- items: { label, action, on }
        local text, z, x = prefix, {}, #prefix
        local ln = #lines + 1
        for _, it in ipairs(items) do
            local lab = ' ' .. it[1] .. ' '
            text = text .. lab .. ' '; z[#z + 1] = { x, x + #lab - 1, it[2] }
            decor[#decor + 1] = { ln, x, x + #lab - 1, 'chip', it[3] }
            x = x + #lab + 1
        end
        add(text, z)
    end

    local kind = V.tab_kind(m, st.tab)
    local body = {}
    local function B(text, z, sp) body[#body + 1] = { text = text, z = z or {}, sp = sp or {} } end

    -- ------------------------------------------------------------ one tab per zone
    if kind == 'zone' then
        local zone = m.zones[st.tab]
        chips('', { { 'Hide done', 'hidedone', st.hide_done and true or false }, { 'Fold all', 'foldall', false }, { 'Open all', 'openall', false },
                    { st.confirm == 'all' and 'Sure? clears every zone' or 'Clear all', 'clearall', st.confirm == 'all' and 'warn' or 'del' } })
        add('    NM                        Pop item                         Have', nil, { { 0, 69, C.dim } })
        local counts = {}
        for _, e in ipairs(m.list) do
            if e.zone == zone then
                local gk = e.tier .. '|' .. e.level
                local c = counts[gk] or { total = 0, done = 0 }
                c.total = c.total + 1
                if m.state.done[e.key] then c.done = c.done + 1 end
                counts[gk] = c
            end
        end
        local lastk
        for _, e in ipairs(m.list) do
            if e.zone == zone then
                local gk = e.tier .. '|' .. e.level
                local fk = zone .. '|' .. gk
                local folded = st.folded[fk]
                if gk ~= lastk then
                    lastk = gk
                    local c = counts[gk]
                    local label = string.format('%s %s  Lv%d  ', folded and '>' or 'v', e.tier, e.level)
                    local count = c.done .. '/' .. c.total .. ' done'
                    local sure = st.confirm == 'g:' .. fk
                    local line = fit(label .. count, 48) .. ' ' .. fit('[Complete]', 10) .. ' ' .. (sure and '[Sure?]' or '[Clear]  ')
                    B(line, { { 0, 47, 'fold', fk }, { 49, 58, 'completegroup', fk }, { 60, 66, 'cleargroup', fk } },
                      { { 0, #label - 1, C.head }, { #label, #label + #count - 1, c.done == c.total and C.ok or C.part },
                        { 49, 58, C.ok }, { 60, 66, sure and C.part or C.del } })
                end
                local isdone = m.state.done[e.key] and true or false
                if not folded and not (st.hide_done and isdone) then
                    local rows = m.plan.rows[e.key]
                    local n = math.max(1, rows and #rows or 1)
                    for k = 1, n do
                        local it = rows and rows[k]
                        local text, z, sp = '', {}, {}
                        if k == 1 then
                            text = (isdone and '[x]' or '[ ]') .. ' ' .. fit(e.name, 25) .. ' '
                            z[#z + 1] = { 0, 2, 'toggle', e.key }
                            sp[#sp + 1] = { 0, 2, isdone and C.ok or C.btn }
                            sp[#sp + 1] = { 4, 28, isdone and C.dim or C.text }
                        else
                            text = string.rep(' ', 30)
                        end
                        if it then
                            local mark = (k == 1 and e.pool and m.plan.auto[e.key]) and '*' or ' '
                            text = text:sub(1, 29) .. mark .. fit(it.name .. ' x' .. it.qty, 31) .. ' '
                            if isdone then
                                sp[#sp + 1] = { 30, 60, C.dim }
                            else
                                local nd = m.plan.need[it.name] or it.qty
                                local h = m.have(it.name)
                                local col = COVER[core.cover(nd, h)]
                                sp[#sp + 1] = { 29, 29, C.part }
                                sp[#sp + 1] = { 30, 60, C.text }
                                text = text .. rfit(h, 8)
                                sp[#sp + 1] = { 62, 69, col }
                                if e.pool and k == 1 then z[#z + 1] = { 29, 60, 'pick', e.key } end
                            end
                        else
                            text = text:sub(1, 30) .. fit('(any one Tier I item)', 31)
                            sp[#sp + 1] = { 30, 60, C.dim }
                        end
                        B(text, z, sp)
                    end
                    if e.note then B('      ' .. e.note, nil, { { 0, 69, C.dim } }) end
                    if st.picking == e.key and e.pool and not isdone then
                        local cur = m.state.pick[e.key]
                        local o = ' ' .. (cur == nil and '*' or ' ') .. ' Auto (the item you hold the most of)'
                        B('    ' .. o, { { 4, 60, 'setpick', e.key, '' } }, { { 4, 60, cur == nil and C.ok or C.btn } })
                        for _, p in ipairs(e.pool) do
                            local h = m.have(p.name)
                            local line = ' ' .. (cur == p.name and '*' or ' ') .. ' ' .. fit(p.name .. ' x' .. p.qty, 31) .. rfit(h, 8)
                            B('    ' .. fit(line, 52), { { 4, 60, 'setpick', e.key, p.name } },
                              { { 4, 37, cur == p.name and C.ok or C.btn }, { 38, 45, COVER[core.cover(p.qty, h)] } })
                        end
                    end
                end
            end
        end
        if #body == 0 then B('nothing here', nil, { { 0, 20, C.dim } }) end

    -- ------------------------------------------------------------ rollup: what is still needed, grouped zone / tier / level
    elseif kind == 'rollup' then
        chips('', { { 'Short only', 'shortonly', st.short_only and true or false } })
        add(fit('  Item', 50) .. rfit('Need', 5) .. '  ' .. rfit('Have', 5) .. '  ' .. rfit('Short', 6), nil, { { 0, 69, C.dim } })
        local lastzone, any = nil, false
        for _, g in ipairs(m.plan.groups) do
            if g.pending > 0 and #g.items > 0 then
                local lines_g = {}
                for _, it in ipairs(g.items) do
                    local h = m.have(it.name)
                    local short = math.max(0, it.need - h)
                    if not st.short_only or short > 0 then lines_g[#lines_g + 1] = { it = it, h = h, short = short } end
                end
                if #lines_g > 0 then
                    any = true
                    if g.zone ~= lastzone then
                        lastzone = g.zone
                        B(short_zone(g.zone), nil, { { 0, 69, C.white } })
                    end
                    B(string.format('  %s  Lv%d    %d of %d NMs left', g.tier, g.level, g.pending, g.total), nil, { { 0, 69, C.head } })
                    for _, l in ipairs(lines_g) do
                        local col = COVER[core.cover(l.it.need, l.h)]
                        local others = {}
                        if m.who then
                            for _, w in ipairs(m.who(l.it.name)) do
                                if w.char ~= m.me and not w.excluded then others[#others + 1] = w.char end
                            end
                        end
                        local label = with_mules(l.it.name, others, 44)
                        local nl = math.min(#l.it.name, #label)
                        B('    ' .. fit(label, 44) .. '  ' .. rfit(l.it.need, 5) .. '  ' .. rfit(l.h, 5) .. '  ' .. rfit(l.short > 0 and l.short or '-', 6),
                          nil, { { 4, 3 + nl, C.text }, { 4 + nl, 47, C.dim }, { 50, 54, C.text }, { 57, 61, col }, { 64, 69, l.short > 0 and C.none or C.dim } })
                    end
                end
            end
        end
        if not any then B(st.short_only and 'nothing short: you hold everything that is still needed' or 'nothing left: every NM is ticked off', nil, { { 0, 69, C.ok } }) end
        B('Have = what every included character holds. (Names) = the other', nil, { { 0, 69, C.dim } })
        B('characters holding it. Key items count for this character only.', nil, { { 0, 69, C.dim } })

    -- ------------------------------------------------------------ shop: one line per item, all zones together
    elseif kind == 'shop' then
        chips('', { { 'Short only', 'shortonly', st.short_only and true or false } })
        add('  Item                                  Need   Have   Short', nil, { { 0, 69, C.dim } })
        local n_short = 0
        for _, r in ipairs(m.shop) do
            if r.short > 0 then n_short = n_short + 1 end
            if not st.short_only or r.short > 0 then
                local col = COVER[core.cover(r.need, r.have)]
                B('  ' .. fit(r.name, 34) .. '  ' .. rfit(r.need, 5) .. '  ' .. rfit(r.have, 5) .. '  ' .. rfit(r.short > 0 and r.short or '-', 6),
                  nil, { { 2, 35, C.text }, { 38, 42, C.text }, { 45, 49, col }, { 52, 57, r.short > 0 and C.none or C.dim } })
            end
        end
        if #m.shop == 0 then B('nothing left: every NM is ticked off', nil, { { 0, 69, C.ok } }) end
        B(n_short .. ' of ' .. #m.shop .. ' items short', nil, { { 0, 69, C.dim } })

    -- ------------------------------------------------------------ mules: who is counted
    else
        chips('', { { 'Rescan', 'rescan', false } })
        add('    Character           Source      Items   Updated', nil, { { 0, 69, C.dim } })
        local names_c = {}
        for name in pairs(m.chars) do names_c[#names_c + 1] = name end
        table.sort(names_c)
        for _, name in ipairs(names_c) do
            local c = m.chars[name]
            local n = 0
            for _, q in pairs(c.counts) do n = n + q end
            local on = not m.exclude[name]
            local when = c.src == 'live' and 'now' or (c.time and c.time > 0 and os.date('%m/%d %H:%M', c.time)) or '-'
            B((on and '[x]' or '[ ]') .. ' ' .. fit(name, 18) .. '  ' .. fit(c.src, 10) .. '  ' .. rfit(n, 5) .. '   ' .. when,
              { { 0, 2, 'mule', name } }, { { 0, 2, on and C.ok or C.btn }, { 4, 21, on and C.text or C.dim }, { 24, 33, C.head }, { 36, 40, on and C.text or C.dim }, { 44, 60, C.dim } })
        end
        if #names_c == 0 then B('no character data yet', nil, { { 0, 30, C.dim } }) end
        B('[x] = counted towards what you have. Click to leave a character out.', nil, { { 0, 69, C.dim } })
        B('Characters that run GeasFete are counted from the game; others from', nil, { { 0, 69, C.dim } })
        B('the findall addon\'s files (//findall on the mule keeps them current).', nil, { { 0, 69, C.dim } })
    end

    -- ------------------------------------------------------------ scrolling (mouse wheel, or the < > buttons)
    local per = math.max(5, st.per_page or 22)
    local pages = math.max(1, math.ceil(#body / per))
    local scroll = math.min(math.max(0, st.scroll or 0), math.max(0, #body - per))
    st.scroll = scroll
    for i = scroll + 1, math.min(#body, scroll + per) do add(body[i].text, body[i].z, body[i].sp) end
    add('')
    if kind == 'zone' then add('* = chosen for you; click a Tier I item to change it. Wheel scrolls.', nil, { { 0, 69, C.dim } }) end
    if #body > per then
        chips('', { { '<', 'prev', false }, { (scroll + 1) .. '-' .. math.min(#body, scroll + per) .. ' of ' .. #body, 'none', false }, { '>', 'next', false } })
    end
    add(st.status or '', nil, { { 0, 69, C.head } })
    return lines, zones, spans, pages, decor
end

-- plain line + spans -> text with Windower colour escapes (columns are positions in the content, i.e. after the 2-space margin)
function V.paint(line, spans, margin, rmargin)
    local pts = {}
    for _, s in ipairs(spans or {}) do pts[#pts + 1] = s end
    table.sort(pts, function(a, b) return a[1] < b[1] end)
    local out, pos = { string.rep(' ', margin) }, 0
    for _, s in ipairs(pts) do
        local from, to, c = s[1], math.min(s[2], #line - 1), s[3]
        if from > pos then out[#out + 1] = line:sub(pos + 1, from) end
        if to >= from and from >= pos then
            out[#out + 1] = string.format('\\cs(%d,%d,%d)%s\\cr', c[1], c[2], c[3], line:sub(from + 1, to + 1)); pos = to + 1
        end
    end
    if pos < #line then out[#out + 1] = line:sub(pos + 1) end
    out[#out + 1] = string.rep(' ', rmargin or margin)
    return table.concat(out)
end

return V
