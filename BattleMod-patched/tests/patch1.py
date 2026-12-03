import re,sys
O='/home/claude/bm/orig/'; P='/home/claude/bm/patched/'
def rd(f): return open(O+f,encoding='utf-8',newline='').read()
def wr(f,s): open(P+f,'w',encoding='utf-8',newline='').write(s)
def rep(s,old,new,count=1):
    n=s.count(old)
    assert n==count, f"expected {count} got {n} for: {old[:70]!r}"
    return s.replace(old,new)

# ---------------- generic_helpers.lua ----------------
s=rd('generic_helpers.lua')
s=rep(s,"function nf(field,subfield)",
'''-- AB patch: FS{...} is a light O(1) membership set with the :contains/:add/:remove API the
-- rest of the code already uses. It replaces T{...} lists on hot paths (T:contains is a linear scan).
local fs_methods = {
    contains = function(s, k) return rawget(s, k) == true end,
    add      = function(s, k) rawset(s, k, true) return s end,
    remove   = function(s, k) rawset(s, k, nil) return s end,
}
local fs_mt = {__index = fs_methods}
function FS(list)
    local s = setmetatable({}, fs_mt)
    for _, v in ipairs(list) do s[v] = true end
    return s
end

function nf(field,subfield)''')
s=rep(s,'''function fieldsearch(message)
    local fieldarr = {}
    string.gsub(message,'{(.-)}', function(a) fieldarr[a] = true end)
    return fieldarr
end''','''-- AB patch: memoized. The returned table is shared and must be treated as read-only;
-- use fieldsearch_copy() when you need to modify it.
local fieldsearch_cache = {}
function fieldsearch(message)
    local cached = fieldsearch_cache[message]
    if cached then return cached end
    local fieldarr = {}
    string.gsub(message,'{(.-)}', function(a) fieldarr[a] = true end)
    fieldsearch_cache[message] = fieldarr
    return fieldarr
end

function fieldsearch_copy(message)
    local c = {}
    for k,v in pairs(fieldsearch(message)) do c[k] = v end
    return c
end''')
s=rep(s,'''    local filtertab = (filter[actor.filter] and filter[actor.filter][target.filter]) or filter[actor.filter]
''','''    local filtertab = (filter[actor.filter] and filter[actor.filter][target.filter]) or filter[actor.filter]
    if not filtertab then return true end -- AB patch: unknown filter name used to error on the next line
''')
wr('generic_helpers.lua',s)

# ---------------- statics.lua ----------------
s=rd('statics.lua')
# message_map[420] was assigned twice, the second assignment silently dropped 424
s=rep(s,"message_map[420]=T{424} -- Receives: Ability, Target, Status, Number","message_map[420]=T{424,421} -- Receives: Ability, Target, Status, Number (AB patch: merged with the later duplicate assignment)")
s=rep(s,"message_map[420] = T{421}\n","")
s=rep(s,"<? xml version=\"1.0\" ?>","<?xml version=\"1.0\" ?>")
keep={'no_effect_map = T{','receives_map = T{'}
out=[]
for line in s.split('\n'):
    if any(k in line for k in keep):
        out.append(line)
    else:
        out.append(line.replace('= T{','= FS{').replace('=T{','=FS{'))
s='\n'.join(out)
s=rep(s,"language = 'english'","-- AB patch: T{...} lists converted to FS{...} (O(1) :contains) except the positional no_effect_map/receives_map\nlanguage = 'english'")
wr('statics.lua',s)
print("statics T{ remaining:",[l for l in s.split('\n') if 'T{' in l and 'FS{' not in l][:5])

# ---------------- battlemod.lua ----------------
s=rd('battlemod.lua')
# colortest range: documented 509 colours, loop stopped at 262
s=rep(s,"            for n = 1, 262 do","            for n = 1, 508 do")
s=rep(s,"                        loc_col = string.char(0x1F, n)","                        loc_col = string.char(0x1F, n)")
s=rep(s,"if counter == 16 or n == 262 then","if counter == 16 or n == 508 then")
s=rep(s,"            local counter = 0\n            local line = ''\n","            local counter = 0\n            local line = ''\n            local loc_col\n")
# leaked globals
s=rep(s,"        a,z = string.find(original,'Equipment changed')","        local a = string.find(original,'Equipment changed')")
s=rep(s,'''        a,z = string.find(original,'You were unable to change your equipped items')
        b,z = string.find(original,'You cannot use that command while viewing the chat log')
        c,z = string.find(original,'You must close the currently open window to use that command')''','''        local a = string.find(original,'You were unable to change your equipped items')
        local b = string.find(original,'You cannot use that command while viewing the chat log')
        local c = string.find(original,'You must close the currently open window to use that command')''')
# options_load nil mob
s=rep(s,"elseif windower.ffxi.get_mob_by_id(tempplayer.id)['race'] == 0 then","elseif (windower.ffxi.get_mob_by_id(tempplayer.id) or {}).race == 0 then")
# 0x00E
old=s[s.index("    elseif id == 0x00E then"):s.index("    elseif id == 0x00B then")]
new='''    elseif id == 0x00E then
        -- AB patch: read the mask first and bail out; common_nouns/plural_entities are sets now
        local mask = original:unpack('C',0x0B)
        if bit.band(mask,4) == 4 then
            local mob_id = original:unpack('I',0x05)
            local chat_info = original:unpack('C',0x28)
            if bit.band(chat_info,32) == 0 and not common_nouns:contains(mob_id) then
                common_nouns:add(mob_id)
            elseif bit.band(chat_info,64) == 64 and not plural_entities:contains(mob_id) then
                plural_entities:add(mob_id)
            elseif bit.band(chat_info,64) == 0 and plural_entities:contains(mob_id) then --Gears can change their grammatical number when they lose 2 gear?
                plural_entities:remove(mob_id)
            end
        end
'''
s=s.replace(old,new)
s=rep(s,"        common_nouns = T{}\n        plural_entities = T{}\n","        common_nouns = FS{}\n        plural_entities = FS{}\n        player_info_flush()\n")
# 0x029 handler: fresh party snapshot per packet
s=rep(s,"        local actor = player_info(am.actor_id)\n        local target = player_info(am.target_id)\n        local actor_article","        player_info_flush()\n        local actor = player_info(am.actor_id)\n        local target = player_info(am.target_id)\n        local actor_article")
# spirit bond
s=rep(s,"            local status = color_it(res.buffs[am.param_1][language],color_arr.statuscol)\n            local targ = color_it(target.name or '',color_arr[target.owner or target.type])",
          "            local status = color_it((res.buffs[am.param_1] or {})[language] or '',color_arr.statuscol)\n            local targ = color_it(target.name or '',color_arr[target.owner or target.type])")
# 206/204
s=rep(s,'''            if enfeebling:contains(am.param_1) and res.buffs[am.param_1] then
                status = color_it(res.buffs[am.param_1][lang],color_arr.enfeebcol)
            elseif color_arr.statuscol == rcol then
                status = color_it(res.buffs[am.param_1][lang],string.char(0x1F,191))
            else
                status = color_it(res.buffs[am.param_1][lang],color_arr.statuscol)
            end''','''            -- AB patch: unknown buff ids no longer throw
            local buff = res.buffs[am.param_1]
            local bname = buff and buff[lang] or ('buff '..tostring(am.param_1))
            if enfeebling:contains(am.param_1) and buff then
                status = color_it(bname,color_arr.enfeebcol)
            elseif color_arr.statuscol == rcol then
                status = color_it(bname,string.char(0x1F,191))
            else
                status = color_it(bname,color_arr.statuscol)
            end''')
s=rep(s,"                    status = res.buffs[am.param_1].english_log\n","                    status = (res.buffs[am.param_1] or {}).english_log or ''\n")
s=rep(s,"ratings_arr[am.param_2-63]..')'\n                else\n                    skill = 'to be level '..am.param_1..' ('..ratings_arr[am.param_2-63]..')'",
          "(ratings_arr[am.param_2-63] or '?')..')'\n                else\n                    skill = 'to be level '..am.param_1..' ('..(ratings_arr[am.param_2-63] or '?')..')'") if False else s
s=rep(s,"skill = 'to be level -1 ('..ratings_arr[am.param_2-63]..')'","skill = 'to be level -1 ('..(ratings_arr[am.param_2-63] or '?')..')'")
s=rep(s,"skill = 'to be level '..am.param_1..' ('..ratings_arr[am.param_2-63]..')'","skill = 'to be level '..am.param_1..' ('..(ratings_arr[am.param_2-63] or '?')..')'")
# job info
s=rep(s,"        filterload(res.jobs[original:byte(9)][language..'_short'])","        local job = res.jobs[original:byte(9)]\n        if job then filterload(job[language..'_short']) end")
# antideduplication
s=rep(s,'''    local status = res.buffs[data.param_1].en
    local actor = player_info(data.actor_id)
    local target = player_info(data.target_id)
    local target_article = common_nouns:contains(data.target_id) and 'The ' or \'\'''','''    local buff = res.buffs[data.param_1]
    if not buff then return end -- AB patch: unknown buff id
    local status = buff.en
    local actor = player_info(data.actor_id)
    local target = player_info(data.target_id)
    if not target.name then return end
    local target_article = common_nouns:contains(data.target_id) and 'The ' or \'\'''')
s=rep(s,"_addon.version = '3.34'","_addon.version = '3.34-ab1'")
s=rep(s,"5. showonernames         - Shows the name of the owner","5. showownernames        - Shows the name of the owner")
wr('battlemod.lua',s)
print('ok')
