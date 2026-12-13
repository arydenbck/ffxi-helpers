-- help.lua: a plain-words explanation of every column, shown as a tooltip when you hover a column title on the panel
-- or a column in the settings window. Each entry is { full name, description }.
local help = {}

help.entries = {
    dps      = { 'Damage per second', 'Total damage divided by the fight clock. Time when nothing was happening (longer than the pause gap) is not counted.' },
    pct      = { 'Share of damage', "This player's total damage as a share of everyone's damage on the panel." },
    -- damage by source
    melee    = { 'Melee damage', 'Damage from normal melee hits, main and off hand together. Ranged, weapon skills and kicks are separate.' },
    ranged   = { 'Ranged damage', 'Damage from ranged attacks (bow, gun, throwing). Ranged weapon skills count under WS.' },
    ws       = { 'Weapon skill damage', 'Damage from weapon skills, every hit included.' },
    spell    = { 'Spell damage', 'Damage from damage spells. Magic bursts are counted under MB instead.' },
    mb       = { 'Magic burst damage', 'Damage from magic bursts, the burst hit itself.' },
    ja       = { 'Job ability damage', 'Damage from job abilities and pet commands that deal damage.' },
    sc       = { 'Skillchain damage', 'Damage from skillchains, credited to whoever closed the chain.' },
    add      = { 'Additional effect', 'Damage from additional effects: enspells and weapon procs.' },
    spike    = { 'Spikes damage', 'Damage dealt by spikes (Blaze Spikes and the like) when something hit the player.' },
    counter  = { 'Counterattack damage', 'Damage from counterattacks.' },
    kick     = { 'Kick damage', 'Damage from kick attacks.' },
    -- counts and weapon skills
    dot      = { 'DoT applications', 'How many damage-over-time spells landed. The game does not send the ticks, so only the landings are counted.' },
    wsn      = { 'Weapon skills used', 'Number of weapon skills used.' },
    wsavg    = { 'Average weapon skill', 'Weapon skill damage divided by weapon skills used.' },
    max      = { 'Biggest weapon skill', 'The highest damage from a single weapon skill.' },
    ttws     = { 'Time to weaponskill', 'Average seconds between one weapon skill and the next. Breaks (a stretch longer than the pause gap with no action) are taken out. The first weapon skill only starts the timer.' },
    -- overall hit rates
    hit      = { 'Hit rate', 'Swings that hit (crits included), melee and ranged together, out of all swings.' },
    crit     = { 'Critical hit rate', 'Swings that were critical hits, out of all swings.' },
    miss     = { 'Miss rate', 'Swings that missed, out of all swings.' },
    swings   = { 'Swings', 'Number of melee and ranged swings counted, hits and misses.' },
    -- accuracy by hand
    acc_main = { 'Main hand accuracy', 'Main hand swings that hit (crits included), out of all main hand swings.' },
    acc_mcrit= { 'Main hand crit rate', 'Main hand swings that were critical hits.' },
    acc_mn   = { 'Main hand swings', 'Number of main hand swings counted.' },
    acc_off  = { 'Off hand accuracy', 'Off hand swings that hit (crits included), out of all off hand swings.' },
    acc_on   = { 'Off hand swings', 'Number of off hand swings counted.' },
    acc_rng  = { 'Ranged accuracy', 'Ranged attacks that hit (crits included), out of all ranged attacks.' },
    acc_rn   = { 'Ranged attacks', 'Number of ranged attacks counted.' },
    -- rewards (your own row only)
    rxp      = { 'Experience gained', 'Experience points you gained below level 99 since Tally loaded or the last reset. Only your own row has a number; see //tt rewards for the full list.' },
    rlp      = { 'Limit points gained', 'Limit points you gained at level 99 since Tally loaded or the last reset. Every 10,000 become a merit point. Your own row only.' },
    rcp      = { 'Capacity points gained', 'Capacity points you gained since Tally loaded or the last reset. Your own row only.' },
    rjp      = { 'Job points gained', 'Whole job points you gained since Tally loaded or the last reset (30,000 capacity points each). Your own row only.' },
    rmp      = { 'Merit points gained', 'Whole merit points you gained since Tally loaded or the last reset (10,000 limit points each). Your own row only.' },
    rep      = { 'Exemplar points gained', 'Exemplar points you gained since Tally loaded or the last reset. Your own row only.' },
    -- multi-attack, main hand
    m_rnds   = { 'Main hand rounds', 'Attack rounds counted for the multi-attack rates. Weapon skill rounds and the round that killed the enemy are left out.' },
    m_da     = { 'Main hand double attack', 'How often a main hand round became a double attack, among rounds that were not already a triple or quad.' },
    m_ta     = { 'Main hand triple attack', 'How often a main hand round became a triple attack, among rounds that were not a quad.' },
    m_qa     = { 'Main hand quad attack', 'How often a main hand round became a quadruple attack.' },
    m_avg    = { 'Main hand swings per round', 'Average number of main hand swings in one attack round. 1.00 means no multi-attack.' },
    -- multi-attack, off hand
    o_rnds   = { 'Off hand rounds', 'Off hand attack rounds counted for the multi-attack rates.' },
    o_da     = { 'Off hand double attack', 'How often an off hand round became a double attack, among rounds that were not already a triple or quad.' },
    o_ta     = { 'Off hand triple attack', 'How often an off hand round became a triple attack, among rounds that were not a quad.' },
    o_qa     = { 'Off hand quad attack', 'How often an off hand round became a quadruple attack.' },
    o_avg    = { 'Off hand swings per round', 'Average number of off hand swings in one attack round.' },
    -- taken
    taken    = { 'Damage taken', 'Damage this player took from enemies.' },
    tkps     = { 'Damage taken per second', 'Damage taken divided by the fight clock.' },
    tkn      = { 'Hits taken', 'Number of enemy hits this player took.' },
    tkmax    = { 'Biggest hit taken', 'The highest single hit this player took.' },
    evade    = { 'Avoided attacks', 'Enemy attacks that were evaded, parried or blocked, out of all attacks aimed at this player.' },
    -- healing
    heal     = { 'Healing done', 'HP restored to allies, credited to the healer.' },
    hps      = { 'Healing per second', 'Healing done divided by the fight clock.' },
    healn    = { 'Heals', 'Number of healing actions that restored HP.' },
    healavg  = { 'Average heal', 'Healing done divided by the number of heals.' },
    healmax  = { 'Biggest heal', 'The largest single heal.' },
    -- magic burst and skillchain peaks
    mbmax    = { 'Biggest magic burst', 'The highest damage from a single magic burst.' },
    mbavg    = { 'Average magic burst', 'Magic burst damage divided by the number of bursts.' },
    scmax    = { 'Biggest skillchain', 'The highest damage from a single skillchain.' },
    scavg    = { 'Average skillchain', 'Skillchain damage divided by the number of skillchains.' },
    -- shares of the player's own damage
    pmelee   = { 'Melee share', "Melee damage (main and off hand) as a share of this player's own total damage." },
    pws      = { 'Weapon skill share', "Weapon skill damage as a share of this player's own total damage." },
    psc      = { 'Skillchain share', "Skillchain damage as a share of this player's own total damage." },
    pspell   = { 'Spell share', "Spell damage (magic bursts not included) as a share of this player's own total damage." },
    padd     = { 'Additional effect share', "Additional effect damage (enspells, weapon procs) as a share of this player's own total damage. The AE column has the damage itself." },
    pmagic   = { 'Magic share', "All magic, spells plus magic bursts, as a share of this player's own total damage." },
}

-- Break text into lines of at most `width` characters, on spaces.
function help.wrap(s, width)
    local out, line = {}, ''
    for word in s:gmatch('%S+') do
        if line == '' then line = word
        elseif #line + 1 + #word <= width then line = line .. ' ' .. word
        else out[#out + 1] = line; line = word end
    end
    if line ~= '' then out[#out + 1] = line end
    return out
end

help.WIDTH = 40

-- The tooltip text for a column key; header is the short title shown on the panel (Hit%, WSMax ...).
-- Returns nil for a key with no entry.
function help.render(key, header, color)
    local e = help.entries[key]
    if not e then return nil end
    local c = color or { 255, 230, 120 }
    local title = string.format('\\cs(%d,%d,%d)%s\\cr  %s', c[1], c[2], c[3], header or key, e[1])
    local out = { title }
    for _, l in ipairs(help.wrap(e[2], help.WIDTH)) do out[#out + 1] = l end
    return table.concat(out, '\n')
end

return help
