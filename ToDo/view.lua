-- view.lua: lays the list out as fixed-width text (pure, testable). Returns plain lines, click zones per line and colour spans.
local model = require('model')
local V = {}
V.W = 62            -- characters per line, margins included
V.CONTENT = 58
V.TITLE = ' ToDo'
local BTN = { { 47, '^', 'up' }, { 49, 'v', 'down' }, { 51, '<', 'out' }, { 53, '>', 'in' }, { 55, '+', 'sub' }, { 57, 'x', 'del' } }

local function fit(s, n) s = tostring(s); if #s > n then return s:sub(1, n) end return s .. string.rep(' ', n - #s) end

local function wrap(text, w)
    local out, cur = {}, ''
    for word in text:gmatch('%S+') do
        while #word > w do                                  -- a word longer than the line is cut
            if cur ~= '' then out[#out + 1] = cur; cur = '' end
            out[#out + 1] = word:sub(1, w); word = word:sub(w + 1)
        end
        if cur == '' then cur = word
        elseif #cur + 1 + #word <= w then cur = cur .. ' ' .. word
        else out[#out + 1] = cur; cur = word end
    end
    if cur ~= '' or #out == 0 then out[#out + 1] = cur end
    return out
end
V.wrap = wrap

local C = { head = { 150, 165, 200 }, text = { 235, 235, 235 }, done = { 120, 126, 140 }, num = { 150, 165, 200 },
            btn = { 120, 190, 255 }, add = { 80, 220, 80 }, del = { 235, 70, 70 }, warn = { 255, 190, 90 }, input = { 255, 230, 120 }, hi = { 245, 90, 90 }, med = { 245, 215, 70 }, low = { 120, 170, 235 } }
V.colors = C

-- m: model; st: { input = { mode, buf, path }, page, per_page, status }
-- returns lines, zones[line] = { { from, to, action, path } }, spans[line] = { { from, to, {r,g,b} } }, pages
function V.layout(m, st)
    local lines, zones, spans, decor, gaps = {}, {}, {}, {}, {}
    local function add(text, z, sp) lines[#lines + 1] = text; zones[#lines] = z or {}; spans[#lines] = sp or {}; return #lines end
    local total, done = model.counts(m)
    local function rfit(s, n) s = tostring(s); if #s > n then return s:sub(1, n) end return string.rep(' ', n - #s) .. s end
    local head = fit(V.TITLE, 7) .. fit('Updated: ' .. (st.updated or '-'), 36) .. rfit(done .. '/' .. total .. ' done', 11) .. ' [X]'
    add(head, { { 55, 57, 'close' } }, { { 0, 6, { 255, 255, 255 } }, { 7, 42, C.head }, { 43, 54, C.head }, { 55, 57, C.del } })
    -- tab row(s): a coloured block behind each tab like Tally's settings tabs (green = open); [+] adds one
    local tl, tz, tx = '', {}, 0
    local function flush_tabs() local ln = add(tl, tz); for _, d in ipairs(tz) do decor[#decor + 1] = { ln, d[1], d[2], 'chip', d[5] } end tl, tz, tx = '', {}, 0 end
    for i, nm in ipairs(st.tabnames or {}) do
        local lab = ' ' .. nm .. ' '
        if tx > 0 and tx + #lab > V.CONTENT then flush_tabs() end
        tl = tl .. lab .. ' '; tz[#tz + 1] = { tx, tx + #lab - 1, 'tab', i, i == st.active }; tx = tx + #lab + 1
    end
    if tx > 0 and tx + 3 > V.CONTENT then flush_tabs() end
    tl = tl .. ' + '; tz[#tz + 1] = { tx, tx + 2, 'newtab', nil, false }
    flush_tabs()
    local rule = add('')                                  -- a thin line between the tabs and the items
    decor[#decor + 1] = { rule, 0, V.CONTENT - 1, 'rule' }
    local function chips(prefix, items)          -- items: { label, action, on|'del'|'warn' }; each gets a block behind it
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
    chips('', { { 'Add item', 'add', false }, { 'Clear done', 'clear', false }, { 'Sort priority', 'sortpri', st.sorted and true or false }, { st.shared and 'All characters' or 'This character', 'share', st.shared and true or false } })
    local rows = model.flatten(m)
    local per = math.max(1, st.per_page or 15)
    local pages = math.max(1, math.ceil(#rows / per))
    local page = math.min(math.max(1, st.page or 1), pages)
    st.page = page
    if #rows == 0 then add('nothing to do yet', nil, { { 0, 20, C.done } }) end
    for i = (page - 1) * per + 1, math.min(#rows, page * per) do
        local r = rows[i]
        local n = r.node
        local indent = string.rep('  ', r.depth)
        local numw = 6
        local textcol = 2 + #indent + 6 + numw           -- priority letter + space come first
        local tw = 46 - textcol
        local parts = wrap(n.text, tw)
        local col = n.done and C.done or C.text
        local pri = n.pri or 'medium'
        local pcol = pri == 'high' and C.hi or (pri == 'low' and C.low) or C.med
        local pch = pri == 'high' and 'H' or (pri == 'low' and 'L' or 'M')
        local top = r.depth == 0                       -- priority is for top-level entries only (for now)
        if not top then pch = ' ' end
        for k, part in ipairs(parts) do
            local z, sp
            if k == 1 then
                if i > (page - 1) * per + 1 then decor[#decor + 1] = { #lines + 1, 0, V.CONTENT - 1, 'rule2' }; gaps[#lines + 1] = true end
                local prefix = pch .. ' ' .. indent .. (n.done and '[x]' or '[ ]') .. ' - ' .. fit(model.path_str(r.path), numw - 0)
                local line = fit(prefix .. part, 46)
                z = { top and { 0, 1, 'pri', r.path } or { 0, 0, 'none' }, { 2 + #indent, 2 + #indent + 2, 'toggle', r.path }, { textcol, 46, 'edit', r.path } }
                sp = { { 0, 0, top and pcol or C.done }, { 2 + #indent, 2 + #indent + 2, n.done and C.add or C.btn }, { 2 + #indent + 4, 2 + #indent + 4, C.done }, { 2 + #indent + 6, textcol - 1, C.num }, { textcol, 46, col } }
                line = fit(line, 47)                         -- column 46 stays empty; the buttons start at 47
                for bi, b in ipairs(BTN) do
                    line = line .. b[2] .. (bi < #BTN and ' ' or '')
                    z[#z + 1] = { b[1], b[1], b[3], r.path }
                    local bc = b[3] == 'del' and C.del or (b[3] == 'sub' and C.add or C.btn)
                    if b[3] == 'prihigh' or b[3] == 'primed' or b[3] == 'prilow' then      -- H red, M yellow, L blue; the current one is bright, the others dim
                        local key = b[3] == 'prihigh' and 'high' or (b[3] == 'primed' and 'medium' or 'low')
                        local base = key == 'high' and C.hi or (key == 'medium' and C.med or C.low)
                        bc = (n.pri or 'medium') == key and base or { math.floor(base[1] * 0.4), math.floor(base[2] * 0.4), math.floor(base[3] * 0.4) }
                    end
                    sp[#sp + 1] = { b[1], b[1], bc }
                end
                add(line, z, sp)
            else
                add(fit(string.rep(' ', textcol) .. part, 46), { { textcol, 46, 'edit', r.path } }, { { textcol, 46, col } })
            end
        end
    end
    add('')
    local inp = st.input
    if inp then
        local label = inp.mode == 'tab' and 'New tab name' or inp.mode == 'rename' and 'Rename this tab' or inp.mode == 'add' and 'New item' or (inp.mode == 'sub' and ('Sub-item of ' .. model.path_str(inp.path)) or ('Edit ' .. model.path_str(inp.path)))
        add(label .. '   (Enter = save, Esc = cancel)', nil, { { 0, 56, C.warn } })
        local room = V.CONTENT - 4
        local buf = inp.buf or ''
        local shown = #buf >= room and buf:sub(#buf - room + 2) or buf
        add('> ' .. shown .. '_', nil, { { 0, 57, C.input } })
    else
        chips('Tab: ', { { 'Rename', 'rename', false }, { '<-', 'tableft', false }, { '->', 'tabright', false },
                         { st.confirm == 'deltab' and 'Really delete?' or 'Delete', 'deltab', st.confirm == 'deltab' and 'warn' or 'del' } })
        if pages > 1 then chips('', { { '<', 'prev', false }, { page .. '/' .. pages, 'none', false }, { '>', 'next', false } }) end
    end
    add(st.status or '', nil, { { 0, 57, C.head } })
    return lines, zones, spans, pages, decor, gaps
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
