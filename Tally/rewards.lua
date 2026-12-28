-- rewards.lua: what your character gained since Tally loaded (or since the last reset): experience, capacity, job,
-- merit and exemplar points from the game's chat lines, and the game's currencies from the two currency packets
-- (0x113 "Currencies", 0x118 "Currencies 2"; the same ones the in-game menus show).
--
-- Nothing in here talks to the game: tally.lua feeds it chat lines and parsed packets, and asks it what to show.
-- That keeps it testable, and keeps every game-specific guess in one place (the NAMES below and parse_line).
--
-- Currency packets carry one number per currency under a field label, and the exact labels are not known from here,
-- so each currency is found by matching words in the label (see CURRENCIES). Labels that match nothing are listed
-- in the probe log, so a wrong or missing name can be fixed from that log.

local rewards = {}

-- ---- what can be tracked ----
-- Core points: counted from chat lines.
rewards.CORE = {
    { 'xp', 'Experience',        'XP' },
    { 'lp', 'Limit points',      'LP' },
    { 'mp', 'Merit points',      'MP' },
    { 'cp', 'Capacity points',   'CP' },
    { 'jp', 'Job points',        'JP' },
    { 'ep', 'Exemplar points',   'EP' },
}
-- Currencies: { key, name, words that must appear in the packet label (any one), multi = one row per matching label }
-- Order matters: the first definition whose words appear in a label owns that label, so the more specific ones are first.
-- Gil has no words: it is read from the inventory, not from the currency packets.
rewards.CURRENCIES = {
    { 'gil',     'Gil',                         {} },
    { 'isacc',   'Imperial Standing Accolades', { 'imperial standing accolade' } },
    { 'unity',   'Unity Accolades',             { 'unity accolade', 'accolade' } },
    { 'domain',  'Domain Points',               { 'domain point' } },
    { 'segments','Moogle Segments',             { 'moogle segment', 'segment' } },
    { 'conq',    'Conquest Points',             { 'conquest' }, true },
    { 'valor',   'Valor Points',                { 'valor' } },
    { 'assault_all',     'All assault areas',       {}, false, { 'assault_ilrusi', 'assault_lebros', 'assault_leujaoam', 'assault_mjtg', 'assault_periqia' } },
    { 'assault_ilrusi',  'Assault: Ilrusi Atoll',   { 'assault points ilrusi' } },
    { 'assault_lebros',  'Assault: Lebros Cavern',  { 'assault points lebros' } },
    { 'assault_leujaoam','Assault: Leujaoam Sanctum',{ 'assault points leujaoam' } },
    { 'assault_mjtg',    'Assault: M.J.T.G.',       { 'assault points m j t g' } },
    { 'assault_periqia', 'Assault: Periqia',        { 'assault points periqia' } },
    { 'choco_all',       'All chocobucks',          {}, false, { 'choco_bastok', 'choco_sandoria', 'choco_windurst' } },
    { 'choco_bastok',    'Chocobucks: Bastok',      { 'chocobucks bastok' } },
    { 'choco_sandoria',  "Chocobucks: San d'Oria",  { 'chocobucks san d oria' } },
    { 'choco_windurst',  'Chocobucks: Windurst',    { 'chocobucks windurst' } },
    { 'legion',  'Legion Points',               { 'legion point' } },
    { 'nyzul',   'Nyzul Tokens',                { 'nyzul token' } },
    { 'opcred',  'Op Credits',                  { 'op credit' } },
    { 'zeni',    'Zeni',                        { 'zeni' } },
    { 'scyld',   'Scyld',                       { 'scyld' } },
    { 'ballista','Ballista Points',             { 'ballista' } },
    { 'sparks',  'Sparks of Eminence',          { 'spark' } },
    { 'imperial','Imperial Standing',           { 'imperial standing' } },
    { 'therion', 'Therion Ichor',               { 'therion' } },
    { 'allied',  'Allied Notes',                { 'allied note' } },
    { 'cruor',   'Cruor',                       { 'cruor' } },
    { 'bayld',   'Bayld',                       { 'bayld' } },
    { 'obsidian','Obsidian Fragments',          { 'obsidian' } },
    { 'mweya',   'Mweya Plasm Corpuscles',      { 'mweya' } },
    { 'silt',    'Escha Silt',                  { 'escha silt' } },
    { 'beads',   'Escha Beads',                 { 'escha bead' } },
    { 'potpourri','Potpourri',                  { 'potpourri' } },
    { 'gallim',  'Gallimaufry',                 { 'gallimaufry' } },
    { 'hallmark','Hallmarks',                   { 'hallmark' } },
    { 'badges',  'Badges of Gallantry',         { 'badge' } },
    { 'temenos', 'Temenos Units',               { 'temenos' } },
    { 'apollyon','Apollyon Units',              { 'apollyon' } },
}
rewards.DEFAULT_PINS = 'xp,lp,mp,cp,jp,ep'
rewards.OLD_DEFAULT_PINS = 'xp,cp,jp,mp,ep'      -- 0.7.0's default; moved to the new one once
-- Conversion rates: 10,000 limit points make a merit point, 30,000 capacity points make a job point (whole points only).
rewards.LP_PER_MP, rewards.CP_PER_JP = 10000, 30000
-- Action-message ids that carry a gain in Param 1 (packets 0x029 and 0x02D), as PointWatch reads them.
-- 253 is the experience message while an EXP chain is running ("EXP chain #n! <you> gains <number> experience points"): during a mass
-- pull almost every kill is a chain kill, so leaving it out counted only the first kill of each chain.
rewards.MESSAGES = { [8] = 'xp', [105] = 'xp', [253] = 'xp', [371] = 'lp', [372] = 'lp', [718] = 'cp', [735] = 'cp', [809] = 'ep', [810] = 'ep' }

-- every definition in the order the settings list shows them: { key, name, kind }
function rewards.all()
    local out = {}
    for _, c in ipairs(rewards.CORE) do out[#out + 1] = { c[1], c[2], 'core', c[3] } end
    for _, c in ipairs(rewards.CURRENCIES) do out[#out + 1] = { c[1], c[2], 'currency' } end
    return out
end
local by_key = {}
for _, d in ipairs(rewards.all()) do by_key[d[1]] = d end
function rewards.def(key) return by_key[key] end
-- A "pin" that stands for several items (all assault areas, all nations' chocobucks); the members can also be pinned one by one.
local GROUPS = {}
for _, c in ipairs(rewards.CURRENCIES) do if c[5] then GROUPS[c[1]] = c[5] end end
local PIN_ALIAS = { assault = 'assault_all', choco = 'choco_all' }      -- the names 0.7.4 used

-- ---- pinned list (settings.rewards.pins): 'xp,cp,jp,...' ----
function rewards.parse_pins(str)
    local out, seen = {}, {}
    for k in tostring(str or ''):gmatch('[^,%s]+') do
        k = PIN_ALIAS[k] or k
        if by_key[k] and not seen[k] then seen[k] = true; out[#out + 1] = k end
    end
    return out
end
function rewards.pins_string(list) return table.concat(list, ',') end
function rewards.is_pinned(str, key)
    for _, k in ipairs(rewards.parse_pins(str)) do if k == key then return true end end
    return false
end
function rewards.toggle_pin(str, key)
    local list, out, found = rewards.parse_pins(str), {}, false
    for _, k in ipairs(list) do if k == key then found = true else out[#out + 1] = k end end
    if not found and by_key[key] then out[#out + 1] = key end
    -- keep the settings order, not the click order
    local order, have = {}, {}
    for _, k in ipairs(out) do have[k] = true end
    for _, d in ipairs(rewards.all()) do if have[d[1]] then order[#order + 1] = d[1] end end
    return rewards.pins_string(order)
end

-- ---- state ----
local st
local sink = nil                     -- a function that writes each note to the probe file (//tt rewards probe)
local self_name, self_id, self_job, self_nation
local NATIONS = { [0] = "san d'oria", [1] = 'bastok', [2] = 'windurst' }      -- windower.ffxi.get_player().nation
local function clock() return os.clock() end      -- looked up each time, so the tests can move time

local function norm(s) return (tostring(s):lower():gsub('[^%w]+', ' '):gsub('^%s+', ''):gsub('%s+$', '')) end
rewards.norm = norm

local function new_state()
    return { core = { xp = 0, lp = 0, cp = 0, ep = 0 }, counts = {}, since = os.time(), acc = 0, seg = clock(), reg = {},
             base = {}, now = {}, gain = {}, spent = {}, names = {}, def_of = {}, order = {}, snapshots = 0, last_snapshot = nil,
             unmatched = {}, labels = {}, merit = { base = nil, now = nil, gain = 0, max = 75 }, seen_labels = {}, lpv = { base = nil, now = nil },
             jobpts = {}, jp_gain = 0, capv = {}, cp_base = nil }
end
st = new_state()

function rewards.set_self(name, id, job_full, nation)
    self_name = name and name:lower() or nil; self_id = id; self_job = job_full and norm(job_full) or nil
    self_nation = NATIONS[nation] and norm(NATIONS[nation]) or nil
end
function rewards.set_sink(f) sink = f end

local function note(kind, text)
    local line = string.format('[%s] %-10s %s', os.date('%H:%M:%S'), kind, text)
    if sink then sink(line) end
end
rewards.note = note

-- Start over. Currency, merit and job point baselines become what the game last said, so gains start again from zero.
function rewards.reset()
    local old = st
    st = new_state()
    st.names, st.def_of, st.order, st.snapshots, st.last_snapshot, st.unmatched = old.names, old.def_of, old.order, old.snapshots, old.last_snapshot, old.unmatched
    st.seen_labels = old.seen_labels; st.merit.max = old.merit.max; st.labels = old.labels
    for k, v in pairs(old.now) do st.now[k] = v; st.base[k] = v; st.gain[k] = 0; st.spent[k] = 0 end
    if old.merit.now then st.merit.base, st.merit.now = old.merit.now, old.merit.now end
    if old.lpv.now then st.lpv.base, st.lpv.now = old.lpv.now, old.lpv.now end
    for k, v in pairs(old.jobpts) do st.jobpts[k] = v end
    for k, v in pairs(old.capv) do st.capv[k] = v end
    st.cp_base, st.cp_cur = old.cp_cur, old.cp_cur
    if old.seg == nil then st.seg = nil end          -- a stopped timer stays stopped through a reset
    note('reset', 'session cleared')
end

-- Forget everything, including the baselines (used by the tests; a normal reset keeps the game's last numbers as the new start).
function rewards.wipe() st = new_state() end

function rewards.since() return st.since end
-- Active time: the clock runs between start and stop; stopped time is not counted (zone changes stop it).
function rewards.elapsed() return st.acc + (st.seg and (clock() - st.seg) or 0) end
function rewards.is_stopped() return st.seg == nil end
function rewards.stop()
    if st.seg then st.acc = st.acc + (clock() - st.seg); st.seg = nil; note('stop', 'timer stopped; nothing is counted until it is started') end
end
function rewards.start()
    if not st.seg then st.seg = clock(); note('start', 'timer started') end
end

-- Rolling rate, PointWatch's way: only the last 10 minutes of gains are kept; the rate is their total over the age of the
-- oldest one (never less than 29 seconds; 0 while the oldest is that young), per hour, rounded down. It runs on active
-- time, so it holds still while the timer is stopped.
local ROLL_WINDOW, ROLL_FLOOR = 600, 29
local function roll_add(key, amount)
    local list = st.reg[key]
    if not list then list = {}; st.reg[key] = list end
    list[#list + 1] = { rewards.elapsed(), amount }
end
local function roll_rate(key)
    local list = st.reg[key]
    if not list then return 0 end
    local now_t, total, oldest, kept = rewards.elapsed(), 0, 0, {}
    for _, e in ipairs(list) do
        local age = now_t - e[1]
        if age <= ROLL_WINDOW then
            kept[#kept + 1] = e; total = total + e[2]
            if age > oldest then oldest = age end
        end
    end
    st.reg[key] = kept
    if oldest <= ROLL_FLOOR then return 0 end
    return math.floor(total / oldest * 3600)
end
-- merit and job points are not gained one at a time, so their rolling rate comes from the limit and capacity points
function rewards.rolling(key)
    if key == 'mp' then return math.floor(roll_rate('lp') / rewards.LP_PER_MP) end
    if key == 'jp' then return math.floor(roll_rate('cp') / rewards.CP_PER_JP) end
    return roll_rate(key)
end
function rewards.has_snapshot() return st.snapshots > 0 end

-- Currencies that exist once, however the game labels them; everything else gets one row per packet label (so two labels
-- that match the same name can never overwrite each other).
local FIXED = { gil = true, unity = true, sparks = true }

-- one currency-like value changed: gained when it went up, spent when it went down
local function observe(defkey, label, v, multi)
    local key = multi and (defkey .. ':' .. norm(label)) or defkey
    local d = by_key[defkey]
    local first = st.now[key] == nil
    local diff = 0
    st.names[key] = multi and label or d[2]
    st.def_of[key] = defkey
    if first then st.order[#st.order + 1] = key; st.base[key] = v; st.gain[key] = 0; st.spent[key] = 0 end
    if not first and st.now[key] ~= v then
        diff = v - st.now[key]
        if st.seg == nil then                      -- stopped: the change is not counted, the net stays where it was
            st.base[key] = st.base[key] + diff
            note('stopped', string.format('%s %+d not counted', st.names[key], diff))
            st.now[key] = v
            return false
        end
        if diff > 0 then st.gain[key] = st.gain[key] + diff; roll_add(key, diff) else st.spent[key] = st.spent[key] - diff end
        note('currency', string.format('%s %s -> %s (%+d)', st.names[key], tostring(st.now[key]), v, diff))
    end
    st.now[key] = v
    return not first and diff ~= 0
end

-- ---- chat lines: not counted (the packets are), but reward-looking ones are logged and can trigger a currency read ----
local VERBS = { 'gain', 'obtain', 'earn', 'receive', 'attain', 'acquire' }
local function has_verb(s)
    for _, v in ipairs(VERBS) do
        if s:find('%f[%a]' .. v) then return true end
    end
    return false
end

-- A chat line with the game's colour codes and unprintable bytes taken out.
function rewards.clean(text)
    local s = tostring(text or '')
    s = s:gsub('[\30\31].', ''):gsub('\127.', ''):gsub('%c', '')
    return (s:gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', ''))
end

-- Whose line is it? 'you' / own name at the start. Returns the rest of the line (lower case), or nil.
local function mine(s)
    local l = s:lower()
    if self_name and l:sub(1, #self_name + 1) == self_name .. ' ' then return l:sub(#self_name + 2) end
    if l:sub(1, 4) == 'you ' then return l:sub(5) end
    return nil
end

local HINTS = { 'point', 'accolade', 'segment', 'bayld', 'cruor', 'spark', 'scyld', 'allied note', 'ichor', 'plasm', 'silt',
                'bead', 'potpourri', 'gallimaufry', 'hallmark', 'badge', 'unit', 'fragment', 'standing', 'gil' }
function rewards.looks_like_reward(text)
    local rest = mine(rewards.clean(text))
    if not rest or not has_verb(rest) or not rest:find('%d') then return false end       -- a reward line has an amount or a total
    if rest:find('do not', 1, true) or rest:find('already', 1, true) then return false end
    for _, h in ipairs(HINTS) do if rest:find(h, 1, true) then return true end end
    return false
end

-- Many currency messages carry the new balance: "gains potpourri for a total of 93839!", "You receive 100 sparks of eminence,
-- and now possess a total of 99999." The balance is exact, so it is taken as a read of that currency (no request needed).
local function currency_in(text)
    for _, d in ipairs(rewards.CURRENCIES) do
        if not d[4] then
            for _, w in ipairs(d[3]) do if w ~= '' and text:find(w, 1, true) then return d end end
        end
    end
    return nil
end
function rewards.chat(text)
    local clean = rewards.clean(text)
    local rest = mine(clean)
    if not rest then return false end
    local total = rest:match('total of ([%d,]+)')
    if total and has_verb(rest) then
        local d = currency_in(norm(rest:gsub('total of.*$', '')))
        local v = tonumber((total:gsub(',', '')))
        if d and v then
            observe(d[1], d[2], v, not FIXED[d[1]])
            note('chat', clean .. '   => ' .. d[2] .. ' = ' .. v)
            return true
        end
    end
    if rewards.looks_like_reward(text) then note('chat', clean); return false end
    return false
end

-- ---- points from the action messages (packets 0x029 and 0x02D) ----
-- Returns the item key it counted, or nil.
function rewards.exp_msg(amount, message, how, p2)
    local key = rewards.MESSAGES[message]
    if not key or type(amount) ~= 'number' or amount <= 0 then return nil end
    if st.seg == nil then                          -- stopped: not counted, but the start point moves so merit / job point rollover stays right
        if key == 'lp' and st.lpv.base then st.lpv.base = st.lpv.base + amount end
        if key == 'cp' and st.cp_base then st.cp_base = st.cp_base + amount end
        note('stopped', string.format('+%d %s not counted', amount, key))
        return nil
    end
    st.core[key] = st.core[key] + amount
    roll_add(key, amount)
    -- keep the running position toward the next merit / job point, so a later reset starts from the right place
    if key == 'lp' and st.lpv.now then st.lpv.now = (st.lpv.now + amount) % rewards.LP_PER_MP end
    if key == 'cp' and st.cp_cur then st.cp_cur = (st.cp_cur + amount) % rewards.CP_PER_JP end
    st.counts[key] = (st.counts[key] or 0) + 1
    note('message', string.format('+%d %s (message %d, %s%s)', amount, key, message, how or '?', p2 and (', param2 ' .. tostring(p2)) or ''))
    return key
end

-- ---- merit points, job points, current totals: packets 0x061 and 0x063 (matched by label, so no field numbers are assumed) ----
local function numfields(fields)
    local out = {}
    for label, v in pairs(fields) do
        if type(label) == 'string' and type(v) == 'number' and label:sub(1, 1) ~= '_' then out[#out + 1] = { label, norm(label), v } end
    end
    table.sort(out, function(a, b) return a[1] < b[1] end)
    return out
end

-- 0x063: limit points and merit points; each job's capacity points and job points
function rewards.points_packet(fields)
    if type(fields) ~= 'table' then return end
    local seen = {}
    for _, f in ipairs(numfields(fields)) do
        local n, v = f[2], f[3]
        if n == 'limit points' then
            if st.lpv.base == nil then st.lpv.base = v end
            st.lpv.now = v; seen[#seen + 1] = 'LP=' .. v
        elseif n == 'max merit points' or n == 'maximum merit points' then st.merit.max = v
        elseif n == 'merit points' then
            if st.merit.base == nil then st.merit.base = v
            elseif v > st.merit.now and st.seg then st.merit.gain = st.merit.gain + (v - st.merit.now) end
            st.merit.now = v; seen[#seen + 1] = 'merits=' .. v
        elseif n:find('job points', 1, true) and not n:find('max', 1, true) and not n:find('spent', 1, true) then
            local old = st.jobpts[n]
            if old and v > old and st.seg then st.jp_gain = st.jp_gain + (v - old) end
            st.jobpts[n] = v
            if v > 0 then seen[#seen + 1] = n .. '=' .. v end
        elseif n:find('capacity points', 1, true) then
            st.capv[n] = v
            if self_job and n:find(self_job, 1, true) then st.cp_cur = v; if st.cp_base == nil then st.cp_base = v end end
        end
    end
    note('0x063', #seen > 0 and table.concat(seen, ' ') or 'no known fields')
end

-- 0x061: current totals (logged), Unity points as a currency
function rewards.stats_packet(fields)
    if type(fields) ~= 'table' then return end
    local seen = {}
    for _, f in ipairs(numfields(fields)) do
        local label, n, v = f[1], f[2], f[3]
        if n == 'unity points' then observe('unity', label, v, false); seen[#seen + 1] = 'unity=' .. v
        elseif n == 'current exemplar points' or n == 'current exp' or n == 'required exp' or n == 'required exemplar points' then
            seen[#seen + 1] = n .. '=' .. v
        end
    end
    note('0x061', #seen > 0 and table.concat(seen, ' ') or 'no known fields')
end

-- 0x110: sparks of eminence
function rewards.sparks_packet(fields)
    if type(fields) ~= 'table' then return end
    local v = fields['Sparks Total']
    if type(v) == 'number' then observe('sparks', 'Sparks of Eminence', v, false); note('0x110', 'sparks=' .. v) end
end

-- gil, read from the inventory now and then
function rewards.gil(v)
    if type(v) ~= 'number' then return end
    if st.now.gil == nil then note('gil', 'first read: ' .. v) end
    observe('gil', 'Gil', v, false)
end

-- A parsed 0x113 / 0x118 packet (label -> value). Returns the number of currencies that changed.
local function owner_of(label)
    local n = norm(label)
    for _, d in ipairs(rewards.CURRENCIES) do
        for _, w in ipairs(d[3]) do
            if n:find(w, 1, true) then return d end
        end
    end
    return nil
end

function rewards.snapshot(fields, packet_id)
    if type(fields) ~= 'table' then return 0 end
    local changed, seen = 0, 0
    for _, f in ipairs(numfields(fields)) do
        local label, v = f[1], f[3]
        local d = owner_of(label)
        st.labels[label] = { packet_id or 0, v, d and d[2] or nil }
        if d then
            seen = seen + 1
            if not st.seen_labels[label] then st.seen_labels[label] = true; note('matched', string.format('"%s" -> %s', label, d[2])) end
            if observe(d[1], label, v, not FIXED[d[1]]) then changed = changed + 1 end
        elseif not label:find('^[Uu]nknown') and not st.unmatched[label] then
            st.unmatched[label] = packet_id or true      -- listed once in the probe so a missing name can be added
            note('unmatched', string.format('0x%X label "%s" = %s', packet_id or 0, label, tostring(v)))
        end
    end
    st.snapshots = st.snapshots + 1
    st.last_snapshot = os.time()
    note('packet', string.format('0x%X read: %d currencies matched, %d changed', packet_id or 0, seen, changed))
    return changed
end

-- Every label the game sent in the two currency lists, with its value and the item it was matched to (for //tt rewards labels).
function rewards.labels_report()
    local names = {}
    for l in pairs(st.labels) do names[#names + 1] = l end
    table.sort(names, function(a, b)
        local pa, pb = st.labels[a][1], st.labels[b][1]
        if pa ~= pb then return pa < pb end
        return a < b
    end)
    local out, cur = {}, nil
    for _, l in ipairs(names) do
        local e = st.labels[l]
        if e[1] ~= cur then cur = e[1]; out[#out + 1] = ''; out[#out + 1] = string.format('=== packet 0x%X ===', cur) end
        out[#out + 1] = string.format('%-44s %10s   %s', l, tostring(e[2]), e[3] and ('-> ' .. e[3]) or '(not tracked)')
    end
    return out
end

-- ---- when to ask the game for the currency lists ----
local MIN_GAP = 10            -- seconds between automatic requests, however many reward lines arrive
local DELAY = 3               -- seconds to wait after a reward line, so a burst of lines costs one request
local pending_at, last_req = nil, -1000
function rewards.trigger(now, why)
    if not pending_at then pending_at = now + DELAY; note('trigger', 'request scheduled (' .. tostring(why) .. ')') end
end
function rewards.due(now)
    if pending_at and now >= pending_at and now - last_req >= MIN_GAP then
        pending_at = nil; last_req = now; return true
    end
    return false
end
function rewards.manual_due(now)
    if now - last_req < 2 then return false end
    last_req = now; pending_at = nil; return true
end

-- ---- values ----
-- Whole points only. Merit points: the larger of the real increase seen in the game's merit packet and the points implied by the
-- limit points gained (10,000 each, counting from where the limit points started when that is known). Job points: the same, 30,000.
local function whole(gain, start, per)
    start = start or 0
    return math.floor((start + gain) / per) - math.floor(start / per)
end
rewards.JP_MAX = 500          -- most job points one job can hold
function rewards.value(key)
    if key == 'mp' then
        -- at the merit cap the limit points keep rolling over but no merit point is gained, so the implied points are capped
        local room = st.merit.now and math.max(0, st.merit.max - (st.merit.base or st.merit.now)) or math.huge
        return math.max(st.merit.gain, math.min(whole(st.core.lp, st.lpv.base, rewards.LP_PER_MP), room))
    end
    if key == 'jp' then
        local cur = self_job and st.jobpts[self_job .. ' job points']
        local room = cur and math.max(0, rewards.JP_MAX - cur) or math.huge
        return math.max(st.jp_gain, math.min(whole(st.core.cp, st.cp_base, rewards.CP_PER_JP), room))
    end
    return st.core[key] or 0
end
function rewards.core(key) return rewards.value(key) end      -- (the tests read it by this name)
function rewards.core_count(key) return st.counts[key] or 0 end

-- rows for the pinned list: { key, label, value (gained), spent, net, start, now, per_hour, known, currency }
function rewards.rows(pins)
    local out, emitted = {}, {}
    local hours = math.max(rewards.elapsed(), 1) / 3600
    local function add(r)
        if emitted[r.key] then return end
        emitted[r.key] = true
        r.per_hour = r.value and math.floor(r.value / hours) or nil; out[#out + 1] = r
    end
    local function item(k)
        local d = by_key[k]
        if d[3] == 'core' then
            local v = rewards.value(k)
            add({ key = k, label = d[2], value = v, spent = 0, net = v, known = true, rolling = rewards.rolling(k) })
            return
        end
        local any = false
        for _, key in ipairs(st.order) do
            local mine = true
            if k == 'conq' and self_nation then mine = norm(st.names[key]):find(self_nation, 1, true) ~= nil end   -- you can only earn conquest points for your own nation
            if st.def_of[key] == k and mine then
                any = true
                add({ key = key, label = st.names[key], value = st.gain[key], spent = st.spent[key], net = st.now[key] - st.base[key],
                      start = st.base[key], now = st.now[key], known = true, currency = true, rolling = roll_rate(key) })
            end
        end
        if not any then add({ key = k, label = d[2], known = false, currency = true }) end
    end
    for _, k in ipairs(rewards.parse_pins(pins)) do
        if GROUPS[k] then for _, m in ipairs(GROUPS[k]) do item(m) end else item(k) end
    end
    return out
end

-- what a panel column shows for this player; only your own row has numbers
local function commas(n)
    n = math.floor(math.abs(n) + 0.5)
    return (tostring(n):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', ''))
end
function rewards.cell(key, player_id)
    if not self_id or player_id ~= self_id then return '-' end
    local v = rewards.value(key)
    if v <= 0 then return '-' end
    if v >= 1000000 then return string.format('%.2fM', v / 1000000) end
    return commas(v)
end
function rewards.fmt(v)
    if v == nil then return '-' end
    local s = commas(v)
    if v < 0 then s = '-' .. s elseif v > 0 then s = '+' .. s end
    return s
end
function rewards.short(v)
    v = math.floor(v + 0.5)
    if math.abs(v) >= 1000000 then return string.format('%.1fM', v / 1000000) end
    if math.abs(v) >= 10000 then return string.format('%.1fk', v / 1000) end
    return tostring(v)
end

-- chat report lines: "Tally Rewards 1:12:03: Experience +12,345 | Cruor +400 (spent 100) | ..." wrapped to the chat line length
function rewards.chat_lines(pins, title, max_len)
    max_len = max_len or 100
    local parts = {}
    for _, r in ipairs(rewards.rows(pins)) do
        if r.known and ((r.value or 0) ~= 0 or (r.spent or 0) ~= 0) then
            local p = string.format('%s %s', r.label, rewards.fmt(r.value or 0))
            if (r.spent or 0) > 0 then p = p .. string.format(' (spent %s)', commas(r.spent)) end
            parts[#parts + 1] = p
        end
    end
    if #parts == 0 then return { title .. ': nothing gained yet' } end
    local lines, head = {}, title .. ': '
    local cur = head
    for _, p in ipairs(parts) do
        if cur == head then cur = head .. p
        elseif #cur + 3 + #p > max_len then lines[#lines + 1] = cur; cur = p
        else cur = cur .. ' | ' .. p end
    end
    lines[#lines + 1] = cur
    return lines
end

-- csv: item,gained,spent,net,per_hour,start,now,rolling  (every tracked item, not only the pinned ones)
function rewards.csv(path, version)
    local f, err = io.open(path, 'w')
    if not f then return nil, err end
    f:write(string.format('# Tally %s rewards, %s, elapsed %d s\n', tostring(version or ''), os.date('%Y-%m-%d %H:%M:%S'), math.floor(rewards.elapsed())))
    f:write('item,gained,spent,net,per_hour,start,now,rolling\n')
    local n = 0
    local all = {}
    for _, d in ipairs(rewards.all()) do all[#all + 1] = d[1] end
    for _, r in ipairs(rewards.rows(rewards.pins_string(all))) do
        if r.known then
            n = n + 1
            local nm = r.label:find('[,"]') and ('"' .. r.label:gsub('"', '""') .. '"') or r.label
            f:write(string.format('%s,%d,%d,%d,%d,%s,%s,%d\n', nm, r.value or 0, r.spent or 0, r.net or 0, r.per_hour or 0,
                r.start and tostring(r.start) or '', r.now and tostring(r.now) or '', r.rolling or 0))
        end
    end
    f:close()
    return n
end

-- the state, for the probe file's header and //tt rewards list
function rewards.summary()
    local n = 0; for _ in pairs(st.unmatched) do n = n + 1 end
    local out = { string.format('currency reads=%d  matched=%d  unmatched labels=%d  merits seen=%s  limit points seen=%s',
        st.snapshots, #st.order, n, tostring(st.merit.now), tostring(st.lpv.now)) }
    for _, k in ipairs(st.order) do out[#out + 1] = string.format('  %s: start %s now %s gained %d spent %d', st.names[k], tostring(st.base[k]), tostring(st.now[k]), st.gain[k], st.spent[k]) end
    return out
end

return rewards
