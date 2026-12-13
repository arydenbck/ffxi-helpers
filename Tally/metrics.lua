-- metrics.lua: derived numbers and the column definitions for the Damage view.

local metrics = {}

-- Display format for the HUD: 1,000,000 and up shown as 1.23M / 1.23B. Totals in the store stay exact.
function metrics.fmt_num(n)
    n = math.floor(n + 0.5)
    if n >= 1000000000 then return string.format('%.2fB', n / 1000000000) end
    if n >= 1000000 then return string.format('%.2fM', n / 1000000) end
    return metrics.fmt_full(n)
end

-- Exact value with thousands separators (for export and anywhere the true number is wanted).
function metrics.fmt_full(n)
    n = math.floor(n + 0.5)
    local out = tostring(n):reverse():gsub('(%d%d%d)', '%1,'):reverse()
    if out:sub(1, 1) == ',' then out = out:sub(2) end
    return out
end

function metrics.fmt_time(sec)
    sec = math.floor(sec)
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    if h > 0 then return string.format('%d:%02d:%02d', h, m, s) end
    return string.format('%d:%02d', m, s)
end

-- Fields summed when pets and trusts are merged into their owner.
local SUM = { 'total', 'melee', 'ranged', 'ws', 'spell', 'mb', 'ja', 'sc', 'add', 'spike',
              'counter', 'kick', 'dot_n', 'ws_n', 'mb_n', 'sc_n', 'wsgap_sum', 'wsgap_n', 'swings', 'hits', 'crits', 'misses',
              'taken', 'tk_n', 'tk_avoid', 'heal', 'heal_n' }

local function row_from(p)
    local r = {
        total = p.total, melee = p.melee_dmg, ranged = p.ranged_dmg, ws = p.ws_dmg,
        spell = p.lines.spell, mb = p.lines.mb, ja = p.lines.ja, sc = p.lines.sc,
        add = p.lines.add, spike = p.lines.spike, counter = p.lines.counter,
        kick = p.lines.kick, dot_n = p.dot_apps, ws_n = 0,
        swings = 0, hits = 0, crits = 0, misses = 0,
        max = p.ws_max or 0,
        taken = p.taken or 0, tk_n = p.tk_n or 0, tk_avoid = p.tk_avoid or 0, tk_max = p.tk_max or 0,
        heal = p.heal or 0, heal_n = p.heal_n or 0, heal_max = p.heal_max or 0,
        mb_max = (p.maxes and p.maxes.mb) or 0, sc_max = (p.maxes and p.maxes.sc) or 0, mb_n = 0, sc_n = 0,
        wsgap_sum = p.ws_gap_sum or 0, wsgap_n = p.ws_gap_n or 0,
    }
    for _, o in pairs(p.other) do
        if o.line == 'mb' then r.mb_n = r.mb_n + o.n elseif o.line == 'sc' then r.sc_n = r.sc_n + o.n end
    end
    for _, w in pairs(p.ws) do r.ws_n = r.ws_n + w.uses end
    for _, h in ipairs({ p.main, p.off, p.ranged }) do
        r.swings = r.swings + h.swings
        r.hits = r.hits + h.hits
        r.crits = r.crits + h.crits
        r.misses = r.misses + h.misses
    end
    return r
end

-- Rows sorted by total. With merge on, pets and trusts are added to their owner.
-- info_of(id) -> roster info (used for the owner's name when the owner has no row of its own)
function metrics.damage_rows(players, merge, elapsed, info_of)
    local rows, by_key = {}, {}
    for id, p in pairs(players) do
        local key, name = id, p.name
        if merge and (p.kind == 'pet' or p.kind == 'trust') and p.owner ~= id then
            key = p.owner
            local op = players[p.owner]
            local oi = info_of and info_of(p.owner)
            name = (op and op.name) or (oi and oi.name) or p.name
        end
        local src = row_from(p)
        local r = by_key[key]
        if not r then
            r = src
            r.key, r.name, r.kind = key, name, (key == id) and p.kind or 'pc'
            by_key[key] = r
            rows[#rows + 1] = r
        else
            for _, f in ipairs(SUM) do r[f] = r[f] + src[f] end
            if src.max > r.max then r.max = src.max end
            if src.tk_max > r.tk_max then r.tk_max = src.tk_max end
            if src.heal_max > r.heal_max then r.heal_max = src.heal_max end
            if src.mb_max > r.mb_max then r.mb_max = src.mb_max end
            if src.sc_max > r.sc_max then r.sc_max = src.sc_max end
        end
    end
    local sum = 0
    for _, r in ipairs(rows) do sum = sum + r.total end
    local secs = elapsed > 1 and elapsed or 1
    for _, r in ipairs(rows) do
        r.pct = sum > 0 and (r.total / sum * 100) or 0
        r.dps = r.total / secs
        r.tkps = r.taken / secs
        r.hps = r.heal / secs
    end
    table.sort(rows, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return tostring(a.name) < tostring(b.name)
    end)
    return rows, sum
end


-- ---- Accuracy and Multi-attack ----

-- Rows with per-hand totals and round counts, sorted by total damage (same order as the Damage view).
-- With merge on, pets and trusts are added to their owner.
function metrics.hand_rows(players, merge, info_of)
    local rows, by_key = {}, {}
    local function empty() return { swings = 0, hits = 0, crits = 0, misses = 0, rounds = { 0, 0, 0, 0 }, cut = 0 } end
    for id, p in pairs(players) do
        local key, name = id, p.name
        if merge and (p.kind == 'pet' or p.kind == 'trust') and p.owner ~= id then
            key = p.owner
            local op = players[p.owner]
            local oi = info_of and info_of(p.owner)
            name = (op and op.name) or (oi and oi.name) or p.name
        end
        local r = by_key[key]
        if not r then
            r = { key = key, name = name, total = 0, main = empty(), off = empty(), ranged = empty() }
            by_key[key] = r
            rows[#rows + 1] = r
        end
        r.total = r.total + p.total
        for _, hand in ipairs({ 'main', 'off', 'ranged' }) do
            local h, d = p[hand], r[hand]
            d.swings = d.swings + h.swings
            d.hits = d.hits + h.hits
            d.crits = d.crits + h.crits
            d.misses = d.misses + h.misses
            d.cut = d.cut + (h.cut or 0)
            for k = 1, 4 do d.rounds[k] = d.rounds[k] + (h.rounds[k] or 0) end
        end
    end
    table.sort(rows, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return tostring(a.name) < tostring(b.name)
    end)
    return rows
end

-- Hit rate = (hits + crits) / swings, or nil with no swings.
function metrics.hit_rate(d)
    if d.swings <= 0 then return nil end
    return (d.hits + d.crits) / d.swings * 100
end

function metrics.crit_rate(d)
    if d.swings <= 0 then return nil end
    return d.crits / d.swings * 100
end

-- Combined accuracy across the hands given: all hits over all swings (not an average of percentages).
function metrics.combined(r)
    local d = { swings = 0, hits = 0, crits = 0 }
    for _, hand in ipairs({ 'main', 'off', 'ranged' }) do
        d.swings = d.swings + r[hand].swings
        d.hits = d.hits + r[hand].hits
        d.crits = d.crits + r[hand].crits
    end
    return d
end

-- Multi-attack rates from round-size counts {n1, n2, n3, n4}. Quad is tried first, then triple, then double:
--   quad = P4,  triple = P3 / (1 - quad),  double = P2 / ((1 - quad) x (1 - triple)).
-- Returns { rounds, quad, triple, double, avg } with rates in percent (nil when they cannot be worked out).
function metrics.multi_rates(counts)
    local total = 0
    for k = 1, 4 do total = total + (counts[k] or 0) end
    if total <= 0 then return nil end
    local p = {}
    for k = 1, 4 do p[k] = (counts[k] or 0) / total end
    local out = { rounds = total }
    out.avg = (p[1] + 2 * p[2] + 3 * p[3] + 4 * p[4])     -- a round of 4 or more counts as 4
    out.quad = p[4] * 100
    local d3 = 1 - p[4]
    if d3 > 1e-9 then
        local triple = p[3] / d3
        out.triple = triple * 100
        local d2 = d3 * (1 - triple)
        if d2 > 1e-9 then out.double = p[2] / d2 * 100 end
    end
    return out
end

function metrics.pct(v) return v and string.format('%.1f%%', v) or '-' end

local function money(field)
    return function(r) return r[field] > 0 and metrics.fmt_num(r[field]) or '-' end
end
local function rate(num)
    return function(r)
        if r.swings == 0 then return '-' end
        local n = (num == 'hit') and (r.hits + r.crits) or r[num == 'crit' and 'crits' or 'misses']
        return string.format('%.1f%%', n / r.swings * 100)
    end
end

-- Columns after rank/name/total/%/DPS (those three are always shown).
-- { key, header, width, getter }
metrics.columns = {
    { 'melee',   'Melee',  9, money('melee') },
    { 'ranged',  'Rngd',   9, money('ranged') },
    { 'ws',      'WS',     9, money('ws') },
    { 'spell',   'Spell',  9, money('spell') },
    { 'mb',      'MB',     8, money('mb') },
    { 'ja',      'JA',     8, money('ja') },
    { 'sc',      'SC',     8, money('sc') },
    { 'add',     'AE',     7, money('add') },
    { 'spike',   'Spikes', 7, money('spike') },
    { 'counter', 'Ctr',    7, money('counter') },
    { 'kick',    'Kick',   7, money('kick') },
    { 'dot',     'DoT#',   5, function(r) return r.dot_n > 0 and tostring(r.dot_n) or '-' end },
    { 'wsn',     'WS#',    5, function(r) return r.ws_n > 0 and tostring(r.ws_n) or '-' end },
    { 'wsavg',   'WSavg',  8, function(r) return r.ws_n > 0 and metrics.fmt_num(r.ws / r.ws_n) or '-' end },
    { 'max',     'WSMax',  7, function(r) return r.max > 0 and metrics.fmt_num(r.max) or '-' end },
    { 'hit',     'Hit%',   7, rate('hit') },
    { 'crit',    'Crit%',  7, rate('crit') },
    { 'miss',    'Miss%',  7, rate('miss') },
    { 'swings',  'Swings', 7, function(r) return r.swings > 0 and tostring(r.swings) or '-' end },
}

-- ---- Accuracy and Multi-attack columns (hidden by default; //tally accuracy, //tally multi) ----
-- These read r.h, the per-hand row for the same player (see metrics.hand_rows).
local function acc_rate(hand, fn)
    return function(r)
        local d = r.h and r.h[hand]
        if not d or d.swings <= 0 then return '-' end
        return metrics.pct(fn(d))
    end
end
local function acc_n(hand)
    return function(r)
        local d = r.h and r.h[hand]
        return (d and d.swings > 0) and tostring(d.swings) or '-'
    end
end
local function multi_cell(hand, field)
    return function(r)
        local d = r.h and r.h[hand]
        local x = d and metrics.multi_rates(d.rounds)
        if not x then return '-' end
        if field == 'rounds' then return tostring(x.rounds) end
        if field == 'avg' then return string.format('%.2f', x.avg) end
        return metrics.pct(x[field])
    end
end
local extra = {
    { 'acc_main',  'Main%',  6, acc_rate('main', metrics.hit_rate), true },
    { 'acc_mcrit', 'MCrit%', 6, acc_rate('main', metrics.crit_rate), true },
    { 'acc_mn',    'Main#',  5, acc_n('main'), true },
    { 'acc_off',   'Off%',   6, acc_rate('off', metrics.hit_rate), true },
    { 'acc_on',    'Off#',   5, acc_n('off'), true },
    { 'acc_rng',   'Rngd%',  6, acc_rate('ranged', metrics.hit_rate), true },
    { 'acc_rn',    'Rngd#',  5, acc_n('ranged'), true },
    { 'm_rnds',    'M Rnds', 6, multi_cell('main', 'rounds'), true },
    { 'm_da',      'M DA%',  6, multi_cell('main', 'double'), true },
    { 'm_ta',      'M TA%',  6, multi_cell('main', 'triple'), true },
    { 'm_qa',      'M QA%',  6, multi_cell('main', 'quad'), true },
    { 'm_avg',     'M Avg',  5, multi_cell('main', 'avg'), true },
    { 'o_rnds',    'O Rnds', 6, multi_cell('off', 'rounds'), true },
    { 'o_da',      'O DA%',  6, multi_cell('off', 'double'), true },
    { 'o_ta',      'O TA%',  6, multi_cell('off', 'triple'), true },
    { 'o_qa',      'O QA%',  6, multi_cell('off', 'quad'), true },
    { 'o_avg',     'O Avg',  5, multi_cell('off', 'avg'), true },
}
for _, c in ipairs(extra) do metrics.columns[#metrics.columns + 1] = c end

-- ---- Taken and Healing columns (hidden by default; //tally taken, //tally healing) ----
local function cnt(field) return function(r) return r[field] > 0 and tostring(r[field]) or '-' end end
local function per(field) return function(r) return r[field] > 0 and metrics.fmt_num(r[field]) or '-' end end
local extra2 = {
    { 'taken',    'Taken',   9, money('taken'), true },
    { 'tkps',     'Tk/s',    7, per('tkps'), true },
    { 'tkn',      'Tk#',     5, cnt('tk_n'), true },
    { 'tkmax',    'TkMax',   7, money('tk_max'), true },
    { 'evade',    'Evade%',  7, function(r)
        local n = r.tk_n + r.tk_avoid
        return n > 0 and string.format('%.1f%%', r.tk_avoid / n * 100) or '-' end, true },
    { 'heal',     'Healed',  9, money('heal'), true },
    { 'hps',      'HPS',     7, per('hps'), true },
    { 'healn',    'Heal#',   5, cnt('heal_n'), true },
    { 'healavg',  'HealAvg', 8, function(r) return r.heal_n > 0 and metrics.fmt_num(r.heal / r.heal_n) or '-' end, true },
    { 'healmax',  'HealMax', 8, money('heal_max'), true },
}
for _, c in ipairs(extra2) do metrics.columns[#metrics.columns + 1] = c end

-- ---- Burst / skillchain peaks and damage shares (hidden by default; //tally mbsc, //tally share) ----
-- Max and average per magic burst / skillchain, and each source's share of that player's own total damage.
-- Shares: Mel% = melee (main + off hand, ranged not included), WSk% = weapon skills, SCh% = skillchains,
-- Spl% = spell damage that was not a burst, Mag% = all magic (Spl + magic bursts), AE% = additional effects (enspells, weapon procs).
local function avg_of(sum, n) return function(r) return r[n] > 0 and metrics.fmt_num(r[sum] / r[n]) or '-' end end
local function share(fn)
    return function(r)
        if r.total <= 0 then return '-' end
        local v = fn(r)
        return v > 0 and string.format('%.1f%%', v / r.total * 100) or '-'
    end
end
local extra3 = {
    { 'mbmax',   'MBmax',  7, money('mb_max'), true },
    { 'mbavg',   'MBavg',  7, avg_of('mb', 'mb_n'), true },
    { 'scmax',   'SCmax',  7, money('sc_max'), true },
    { 'scavg',   'SCavg',  7, avg_of('sc', 'sc_n'), true },
    { 'ttws',    'TTWS',   6, function(r) return r.wsgap_n > 0 and string.format('%.1fs', r.wsgap_sum / r.wsgap_n) or '-' end, true },
    { 'pmelee',  'Mel%',   6, share(function(r) return r.melee end), true },
    { 'pws',     'WSk%',   6, share(function(r) return r.ws end), true },
    { 'psc',     'SCh%',   6, share(function(r) return r.sc end), true },
    { 'pspell',  'Spl%',   6, share(function(r) return r.spell end), true },
    { 'pmagic',  'Mag%',   6, share(function(r) return r.spell + r.mb end), true },
    { 'padd',    'AE%',    6, share(function(r) return r.add end), true },
}
for _, c in ipairs(extra3) do metrics.columns[#metrics.columns + 1] = c end

-- ---- Rewards columns (hidden by default): what you gained this session, shown on your own row only ----
local rewards = require('rewards')
local function reward_col(key) return function(r) return rewards.cell(key, r.key) end end
local extra4 = {
    { 'rxp', 'XP',  7, reward_col('xp'), true },
    { 'rlp', 'LP',  7, reward_col('lp'), true },
    { 'rmp', 'MP',  5, reward_col('mp'), true },
    { 'rcp', 'CP',  7, reward_col('cp'), true },
    { 'rjp', 'JP',  6, reward_col('jp'), true },
    { 'rep', 'EP',  7, reward_col('ep'), true },
}
for _, c in ipairs(extra4) do metrics.columns[#metrics.columns + 1] = c end

-- Named groups for //tally cols, //tally accuracy and //tally multi.
metrics.groups = {
    sources  = { 'melee', 'ranged', 'ws', 'spell', 'mb', 'ja', 'sc', 'add', 'spike', 'counter', 'kick' },
    accuracy = { 'acc_main', 'acc_mcrit', 'acc_mn', 'acc_off', 'acc_on', 'acc_rng', 'acc_rn' },
    taken    = { 'taken', 'tkps', 'tkn', 'tkmax', 'evade' },
    healing  = { 'heal', 'hps', 'healn', 'healavg', 'healmax' },
    mbsc     = { 'mbmax', 'mbavg', 'scmax', 'scavg' },
    ttws     = { 'ttws' },
    share    = { 'pmelee', 'pws', 'psc', 'pspell', 'pmagic', 'padd' },
    rewards  = { 'rxp', 'rlp', 'rmp', 'rcp', 'rjp', 'rep' },
    multi    = { 'm_rnds', 'm_da', 'm_ta', 'm_qa', 'm_avg', 'o_rnds', 'o_da', 'o_ta', 'o_qa', 'o_avg' },
}

-- ---- column order (settings.order is a comma-separated list of column keys, saved with the settings) ----
-- Columns named in the list come first, in that order; every other column follows in its default order, so a
-- column added by a new version appears at the end instead of vanishing.
function metrics.ordered(order)
    local by_key = {}
    for _, c in ipairs(metrics.columns) do by_key[c[1]] = c end
    local out, used = {}, {}
    if type(order) == 'string' then
        for k in order:gmatch('[^,%s]+') do
            if by_key[k] and not used[k] then used[k] = true; out[#out + 1] = by_key[k] end
        end
    end
    for _, c in ipairs(metrics.columns) do
        if not used[c[1]] then out[#out + 1] = c end
    end
    return out
end

function metrics.order_string(list)
    local ks = {}
    for i, c in ipairs(list) do ks[i] = c[1] end
    return table.concat(ks, ',')
end

-- Move a column up (-1) or down (+1) one place. Returns the new order string (unchanged at either end).
function metrics.move(order, key, dir)
    local list = metrics.ordered(order)
    for i, c in ipairs(list) do
        if c[1] == key then
            local j = i + dir
            if j >= 1 and j <= #list then list[i], list[j] = list[j], list[i] end
            break
        end
    end
    return metrics.order_string(list)
end

-- Is this column shown? settings.cols[key] = true/false is an explicit choice; otherwise the column's default.
function metrics.col_on(cols, c)
    -- Compact UI: the row shows only rank, name, DPS and % until a column is switched on; the tooltip has the rest
    return cols[c[1]] == true
end

return metrics
