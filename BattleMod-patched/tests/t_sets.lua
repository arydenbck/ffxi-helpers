package.path = '/home/claude/bm/tests/?.lua;'..package.path
local H = require('harness')
local O = H.boot('/home/claude/bm/orig'); local P = H.boot('/home/claude/bm/patched')
local lists = {'non_block_messages','passed_messages','agg_messages','color_redundant','block_messages','block_modes','black_colors',
  'dmg_drain_msg','grammar_numb_msg','stat_ignore','enfeebling','female_races','male_races','log_form_messages'}
local checked, diffs = 0, {}
local function cmp(name, a, b)
    for v=-1,5000 do
        checked = checked + 1
        if (a:contains(v) and true or false) ~= (b:contains(v) and true or false) then diffs[#diffs+1] = name..' @ '..v end
    end
end
for _,n in ipairs(lists) do cmp(n, O[n], P[n]) end
for grp,t in pairs(O.replacements_map) do for k,l in pairs(t) do cmp('replacements_map.'..grp..'.'..k, l, P.replacements_map[grp][k]) end end
local nmap = 0
for k,l in pairs(O.message_map) do nmap = nmap + 1; cmp('message_map['..tostring(k)..']', l, P.message_map[k]) end
print(('lists compared: %d fixed lists + %d replacement lists + %d message_map entries; %d membership checks'):format(#lists, 0, nmap, checked))
print('differences:', #diffs == 0 and 'none' or table.concat(diffs, ', '))
-- the only intended difference: message_map[420] keeps 421 as well as 424
