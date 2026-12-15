-- model.lua: the to-do tree (pure data, no windows). An item is { text, done, subs = { items... } }.
-- Paths address items: {2} is the second item, {2,1} is its first sub-item (shown and typed as "2.1").
local M = {}
M.MAXD = 3          -- deepest nesting: item > sub-item > sub-sub-item

function M.new() return { items = {} } end

function M.parse_path(s)
    if type(s) ~= 'string' or not s:match('^%d+[%.%d]*$') then return nil end
    local p = {}
    for n in s:gmatch('%d+') do n = tonumber(n); if n < 1 then return nil end; p[#p + 1] = n end
    return #p > 0 and p or nil
end
function M.path_str(p) return table.concat(p, '.') end

-- the sibling list holding the item and its index, or nil
local function locate(m, path)
    if not path or #path == 0 then return nil end
    local list = m.items
    for i = 1, #path - 1 do
        local n = list[path[i]]
        if not n then return nil end
        list = n.subs
    end
    local idx = path[#path]
    if not list[idx] then return nil end
    return list, idx
end
function M.get(m, path) local l, i = locate(m, path); return l and l[i] or nil end

local function clean(s) return (tostring(s or ''):gsub('[%c]', ' '):gsub('^%s+', ''):gsub('%s+$', '')) end
local function height(n) local h = 0; for _, c in ipairs(n.subs) do h = math.max(h, height(c)) end return h + 1 end

-- add under `path` (a sub-item) or at the top level when path is nil; returns the new path, or nil and why
function M.add(m, text, path)
    text = clean(text)
    if text == '' then return nil, 'nothing to add' end
    local list, base = m.items, {}
    if path then
        local n = M.get(m, path)
        if not n then return nil, 'no item ' .. M.path_str(path) end
        if #path >= M.MAXD then return nil, 'items go at most ' .. M.MAXD .. ' levels deep' end
        n.folded = nil                                        -- a new sub-item is never added out of sight
        list = n.subs; for i, v in ipairs(path) do base[i] = v end
    end
    list[#list + 1] = { text = text, done = false, subs = {}, pri = 'medium' }
    base[#base + 1] = #list
    return base
end

function M.edit(m, path, text)
    local n = M.get(m, path); text = clean(text)
    if not n then return nil, 'no item ' .. M.path_str(path or {}) end
    if text == '' then return nil, 'text is empty' end
    n.text = text; return true
end

local function set_all(n, v) n.done = v; for _, c in ipairs(n.subs) do set_all(c, v) end end
function M.toggle(m, path)
    local n = M.get(m, path); if not n then return nil, 'no item ' .. M.path_str(path or {}) end
    set_all(n, not n.done)            -- finishing an item finishes its sub-items; reopening it reopens them
    return n.done
end

function M.remove(m, path)
    local l, i = locate(m, path); if not l then return nil, 'no item ' .. M.path_str(path or {}) end
    table.remove(l, i); return true
end

-- dir -1 = up, +1 = down (among the same level); returns the new path
function M.move(m, path, dir)
    local l, i = locate(m, path); if not l then return nil, 'no item ' .. M.path_str(path or {}) end
    local j = i + dir
    if j < 1 or j > #l then return nil, dir < 0 and 'already first' or 'already last' end
    l[i], l[j] = l[j], l[i]
    local np = {}; for k, v in ipairs(path) do np[k] = v end; np[#np] = j
    return np
end

-- make the item a sub-item of the item above it
function M.indent(m, path)
    local l, i = locate(m, path); if not l then return nil, 'no item ' .. M.path_str(path or {}) end
    if i == 1 then return nil, 'nothing above to nest under' end
    local n = l[i]
    if #path + height(n) > M.MAXD then return nil, 'too deep (' .. M.MAXD .. ' levels at most)' end
    table.remove(l, i)
    local prev = l[i - 1]; prev.subs[#prev.subs + 1] = n; prev.folded = nil
    local np = {}; for k = 1, #path - 1 do np[k] = path[k] end
    np[#np + 1] = i - 1; np[#np + 1] = #prev.subs
    return np
end

-- move a sub-item out to sit right after its parent
function M.outdent(m, path)
    if not path or #path < 2 then return nil, 'already at the top level' end
    local l, i = locate(m, path); if not l then return nil, 'no item ' .. M.path_str(path) end
    local ppath = {}; for k = 1, #path - 1 do ppath[k] = path[k] end
    local pl, pi = locate(m, ppath)
    local n = table.remove(l, i)
    table.insert(pl, pi + 1, n)
    ppath[#ppath] = pi + 1
    return ppath
end

local function strip_done(list)
    local removed = 0
    for i = #list, 1, -1 do
        if list[i].done then removed = removed + 1 + #list[i].subs; table.remove(list, i)
        else removed = removed + strip_done(list[i].subs) end
    end
    return removed
end
function M.clear_done(m) return strip_done(m.items) end

-- every visible item in order: { path, node, depth } (raw = true: the real order, whatever the sort setting). With m.sorted the top-level entries are shown High, Medium, Low (equal priorities
-- keep their order); their numbers (paths) are always the real ones, so turning the sort off gives the original order back.
local RANK = { high = 1, medium = 2, low = 3 }
function M.flatten(m, raw)
    local out = {}
    local function walk(list, base, sorted)
        local order = {}
        for i = 1, #list do order[i] = i end
        if sorted then table.sort(order, function(a, b)
            local ra, rb = RANK[list[a].pri or 'medium'] or 2, RANK[list[b].pri or 'medium'] or 2
            if ra ~= rb then return ra < rb end
            return a < b
        end) end
        for _, i in ipairs(order) do
            local n = list[i]
            local p = {}; for k, v in ipairs(base) do p[k] = v end; p[#p + 1] = i
            out[#out + 1] = { path = p, node = n, depth = #p - 1 }
            if raw or not n.folded then walk(n.subs, p, false) end      -- a folded item hides its sub-items (they still count and are saved)
        end
    end
    walk(m.items, {}, m.sorted and not raw)
    return out
end

-- fold / unfold an item's sub-items; returns the new state (true = folded), or nil and why
function M.fold(m, path)
    local n = M.get(m, path); if not n then return nil, 'no item ' .. M.path_str(path or {}) end
    if #n.subs == 0 then return nil, 'no sub-items to fold' end
    n.folded = (not n.folded) or nil
    return n.folded and true or false
end

function M.counts(m)
    local total, done = 0, 0
    for _, r in ipairs(M.flatten(m, true)) do total = total + 1; if r.node.done then done = done + 1 end end
    return total, done
end

-- priority: 'high', 'medium' or 'low'
local NEXT = { medium = 'high', high = 'low', low = 'medium' }
function M.set_priority(m, path, p)
    local n = M.get(m, path); if not n then return nil, 'no item ' .. M.path_str(path or {}) end
    if #path > 1 then return nil, 'priority is for top-level entries only' end
    p = tostring(p or ''):lower()
    if p == 'h' then p = 'high' elseif p == 'm' or p == 'n' or p == 'normal' then p = 'medium' elseif p == 'l' then p = 'low' end
    if p ~= 'high' and p ~= 'medium' and p ~= 'low' then return nil, 'priority is high, medium or low' end
    n.pri = p; return p
end
function M.cycle_priority(m, path)
    local n = M.get(m, path); if not n then return nil, 'no item ' .. M.path_str(path or {}) end
    if #path > 1 then return nil, 'priority is for top-level entries only' end
    n.pri = NEXT[n.pri or 'medium']; return n.pri
end

-- ---- tabs: a workspace holds several lists ({ name, items })
function M.new_ws() return { tabs = { { name = 'Main', items = {} } }, active = 1 } end
local function tname(s) s = clean(s):sub(1, 14); return s end
function M.tab_add(ws, name)
    name = tname(name); if name == '' then return nil, 'give the tab a name' end
    if #ws.tabs >= 12 then return nil, 'twelve tabs at most' end
    ws.tabs[#ws.tabs + 1] = { name = name, items = {} }; return #ws.tabs
end
function M.tab_rename(ws, i, name)
    name = tname(name); if name == '' then return nil, 'give the tab a name' end
    if not ws.tabs[i] then return nil, 'no such tab' end
    ws.tabs[i].name = name; return true
end
function M.tab_remove(ws, i)
    if not ws.tabs[i] then return nil, 'no such tab' end
    if #ws.tabs == 1 then return nil, 'the last tab cannot be deleted' end
    table.remove(ws.tabs, i)
    if ws.active > #ws.tabs then ws.active = #ws.tabs elseif ws.active > i then ws.active = ws.active - 1 end
    return true
end
-- the tab at i swaps with its neighbour; the active tab follows if it was the one moved
function M.tab_move(ws, i, dir)
    local j = i + dir
    if not ws.tabs[i] then return nil, 'no such tab' end
    if j < 1 or j > #ws.tabs then return nil, dir < 0 and 'already the first tab' or 'already the last tab' end
    ws.tabs[i], ws.tabs[j] = ws.tabs[j], ws.tabs[i]
    if ws.active == i then ws.active = j elseif ws.active == j then ws.active = i end
    return j
end
-- a tab by number or (part of) its name
function M.tab_find(ws, key)
    local n = tonumber(key)
    if n and ws.tabs[n] then return n end
    key = tostring(key or ''):lower()
    for i, t in ipairs(ws.tabs) do if t.name:lower() == key then return i end end
    for i, t in ipairs(ws.tabs) do if t.name:lower():find(key, 1, true) then return i end end
    return nil
end

-- file: "T <TAB> name" starts a tab, "A <TAB> n" says which tab is open, then one line per item:  depth <TAB> 0|1 <TAB> text
function M.serialize_ws(ws)
    local out = { 'A\t' .. ws.active }
    if ws.updated then out[#out + 1] = 'U\t' .. ws.updated end
    for _, t in ipairs(ws.tabs) do out[#out + 1] = 'T\t' .. t.name .. (t.sorted and '\tS' or ''); out[#out + 1] = (M.serialize(t):gsub('\n$', '')) end
    return (table.concat(out, '\n'):gsub('\n\n+', '\n')) .. '\n'
end
function M.deserialize_ws(str)
    local ws = { tabs = {}, active = 1 }
    local body, cur = {}, nil
    local function flush() if cur then cur.items = M.deserialize(table.concat(body, '\n')).items; ws.tabs[#ws.tabs + 1] = cur end body = {} end
    for line in tostring(str or ''):gmatch('[^\r\n]+') do
        local a = line:match('^A\t(%d+)$')
        local u = line:match('^U\t(%d+)$')
        local t, sflag = line:match('^T\t(.-)\t(S)$')
        if not t then t = line:match('^T\t(.*)$') end
        if a then ws.active = tonumber(a)
        elseif u then ws.updated = tonumber(u)
        elseif t then flush(); cur = { name = tname(t) ~= '' and tname(t) or 'Main', items = {}, sorted = sflag == 'S' or nil }
        else
            if not cur then cur = { name = 'Main', items = {} } end      -- a file from before tabs existed
            body[#body + 1] = line
        end
    end
    flush()
    if #ws.tabs == 0 then return M.new_ws() end
    if ws.active < 1 or ws.active > #ws.tabs then ws.active = 1 end
    return ws
end

-- one line per item:  depth <TAB> 0|1 <TAB> text
function M.serialize(m)
    local out = {}
    for _, r in ipairs(M.flatten(m, true)) do out[#out + 1] = r.depth .. '\t' .. (r.node.done and 1 or 0) .. (r.node.pri == 'high' and 'H' or r.node.pri == 'low' and 'L' or '') .. (r.node.folded and #r.node.subs > 0 and 'F' or '') .. '\t' .. r.node.text end
    return table.concat(out, '\n') .. (#out > 0 and '\n' or '')
end

function M.deserialize(str)
    local m = M.new()
    local stack = {}               -- stack[d+1] = the list items of depth d go into
    stack[1] = m.items
    for line in tostring(str or ''):gmatch('[^\r\n]+') do
        local d, done, pri, fold, text = line:match('^(%d+)\t([01])([HL]?)(F?)\t(.*)$')
        text = text and clean(text)
        if d and text ~= '' then
            d = math.min(tonumber(d), #stack - 1, M.MAXD - 1)
            local n = { text = text, done = done == '1', subs = {}, pri = pri == 'H' and 'high' or pri == 'L' and 'low' or 'medium', folded = fold == 'F' or nil }
            local list = stack[d + 1]; list[#list + 1] = n
            for k = #stack, d + 2, -1 do stack[k] = nil end
            stack[d + 2] = n.subs
        end
    end
    return m
end

return M
