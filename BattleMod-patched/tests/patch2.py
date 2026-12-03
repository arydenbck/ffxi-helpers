O='/home/claude/bm/orig/'; P='/home/claude/bm/patched/'
s=open(O+'parse_action_packet.lua',encoding='utf-8',newline='').read()
def rep(s,old,new,count=1):
    n=s.count(old); assert n==count, f"expected {count} got {n} for: {old[:80]!r}"
    return s.replace(old,new)

HEADER='''-- AB patch (BattleMod audit): constant lookup tables hoisted to module level. They used to be
-- rebuilt with T{}/S{} on every call (several per displayed line). FS is defined in generic_helpers.lua.
local SET_CRIT_KICK       = FS{1,67}
local SET_EFFECT_0_3      = FS{0,1,2,3}
local MAGIC_BURST_MSGS    = FS{252,265,268,269,271,272,274,275,379,650,747}
local MISS_MSGS           = FS{158,188,245,324,592,658}
local NOEFFECT_MSGS       = FS{75,114,156,189,248,283,312,323,336,355,408,422,423,425,659}
local TOOFAR_MSGS         = FS{78,198,328}
local COUNTER_MSGS        = FS{33,606}
local SIMPLIFY_SKIP       = FS{23,64,133,204,210,211,212,213,214,350,442,516,531,557,565,582}
local SIMPLIFY_STATUS     = FS{93,273,522,653,654,655,656,85,284,75,114,156,189,248,283,312,323,336,351,355,408,422,423,425,453,659,158,245,324,658}
local SIMPLIFY_ABILITY    = FS{129,152,161,162,163,165,229,384,453,603,652,798}
local STEAL_ITEM_MSGS     = FS{125,593,594,595,596,597,598,599}
local STEAL_MSGS          = FS{593,594,595,596,597,598,599}
local SIMPLIFY_ACTRTARG   = FS{129,152,153,160,161,162,163,164,165,166,167,168,229,244,652}
local DESPOIL_MSG = {[593] = 'Attack Down', [594] = 'Defense Down', [595] = 'Magic Atk. Down', [596] = 'Magic Def. Down', [597] = 'Evasion Down', [598] = 'Accuracy Down', [599] = 'Slow',}
local PREFIX_CATS_A       = FS{1,3,4,6,11,13,14,15}
local PREFIX_CATS_B       = FS{3,4,6,11,13,14,15}
local PREFIX_CATS_C       = FS{1,3,11}
local CAT_START_PARAM     = FS{7,8,9}
local CAT_ACT_PARAM       = FS{3,4,5,6,11,13,14,15}
local CAT_SPELL           = FS{4,8}
local CAT_JA              = FS{6,14,15}
local CAT_WS              = FS{3,7,11}
local CAT_ITEM            = FS{5,9}
local GREEK_MOB_IDS       = FS{3123,3124,3125,3126}

-- Read-only view over a resource row: writes (spell.name, spell.item, ...) land on the view, never on
-- the shared res.* table, while reads still fall through to the row (and any resources-library aliases).
local function rview(row)
    if row == nil then return nil end
    return setmetatable({}, {__index = row})
end

'''
s=rep(s,"function parse_action_packet(act)\n",HEADER+"function parse_action_packet(act)\n    player_info_flush() -- AB patch: one party snapshot per action packet\n")

# set constants in condensation
s=s.replace("S{1,67}:contains","SET_CRIT_KICK:contains").replace("S{0,1,2,3}:contains","SET_EFFECT_0_3:contains")
# spike typo + spike filter message
s=rep(s,"if r.spike_effect_effect == r.spike_effect_effect and","if m.spike_effect_effect == r.spike_effect_effect and")
s=rep(s,"if m.spike_effect_message ~= 0 and not check_filter(v.target[1],act.actor,act.category,m.message) then","if m.spike_effect_message ~= 0 and not check_filter(v.target[1],act.actor,act.category,m.spike_effect_message) then")
s=rep(s,"if tempact.spike_effect_message ~= 0 and not check_filter(v.target[1],act.actor,act.category,tempact.message) then","if tempact.spike_effect_message ~= 0 and not check_filter(v.target[1],act.actor,act.category,tempact.spike_effect_message) then")
# target condensation
a=s.index("        if condensetargets and i > 1 then")
b=s.index("    for i,v in pairs(act.targets) do")
new_cond='''
        -- AB patch: only single-action targets are folded into an earlier target, and only when folding loses
        -- nothing: the add-effect/spike parts must be absent or identical. The old code blanked actions[1].message
        -- only, which left a target with target[1] == nil and still-live add-effect/extra actions, then indexed it.
        if condensetargets and i > 1 and #v.actions == 1 then
            local va = v.actions[1]
            for n=1,i-1 do
                local m = act.targets[n]
                local ma = m.actions[1]
                if m.target[1] and va.param == ma.param
                   and (va.add_effect_message == 0
                        or (va.add_effect_message == ma.add_effect_message and va.add_effect_param == ma.add_effect_param))
                   and (va.spike_effect_message == 0
                        or (va.spike_effect_message == ma.spike_effect_message and va.spike_effect_param == ma.spike_effect_param))
                   and (va.message == ma.message
                        or (message_map[ma.message] and message_map[ma.message]:contains(va.message))) then
                    m.target[#m.target+1] = v.target[1]
                    v.target[1] = nil
                    va.message = 0
                    va.add_effect_message = 0
                    va.spike_effect_message = 0
                    break
                end
            end
        end
    end
    
'''
s=s[:a]+new_cond+s[b:]
# print loop: ipairs + skip condensed targets
s=rep(s,"    for i,v in pairs(act.targets) do\n        for n,m in pairs(v.actions) do\n","    for i,v in ipairs(act.targets) do\n      if v.target[1] then -- AB patch: condensed targets were folded into an earlier one\n        for n,m in ipairs(v.actions) do\n")
s=rep(s,"        end\n    end\n    \n    return act\nend\n\nfunction pref_suf","        end\n      end\n    end\n    \n    return act\nend\n\nfunction pref_suf")
# dead branch
s=rep(s,"                elseif not act.action then\n                   m.simp_name = ''\n                   act.action = {}\n                else m.simp_name","                else m.simp_name")
s=rep(s,"T{252,265,268,269,271,272,274,275,379,650,747}:contains(m.message)","MAGIC_BURST_MSGS:contains(m.message)")
s=rep(s,"T{158,188,245,324,592,658}:contains(m.message)","MISS_MSGS:contains(m.message)")
s=rep(s,"T{75,114,156,189,248,283,312,323,336,355,408,422,423,425,659}:contains(m.message)","NOEFFECT_MSGS:contains(m.message)")
s=rep(s,"T{78,198,328}:contains(m.message)","TOOFAR_MSGS:contains(m.message)")
s=rep(s,"T{33,606}:contains(m.spike_effect_message)","COUNTER_MSGS:contains(m.spike_effect_message)")
s=rep(s,"if not simplify and log_form_messages:contains(m.message) then\n                    m.status = res.buffs[m.param].enl","if not simplify and log_form_messages:contains(m.message) and res.buffs[m.param] then\n                    m.status = res.buffs[m.param].enl")
s=rep(s,"if m.has_add_effect and m.add_effect_message ~= 0 and add_effect_valid[act.category] then","if m.has_add_effect and m.add_effect_message ~= 0 and add_effect_valid[act.category] and res.action_messages[m.add_effect_message] then")
s=rep(s,"if m.has_spike_effect and m.spike_effect_message ~= 0 and spike_effect_valid[act.category] then","if m.has_spike_effect and m.spike_effect_message ~= 0 and spike_effect_valid[act.category] and res.action_messages[m.spike_effect_message] then")

# ---- replace whole functions ----
def slice_fn(s,start,end_marker,new):
    a=s.index(start); b=s.index(end_marker) if end_marker else len(s)
    return s[:a]+new+s[b:]

SIMPLIFY='''function simplify_message(msg_ID)
    local msg = res.action_messages[msg_ID][language]
    local fields = fieldsearch_copy(msg) -- AB patch: memoized scan, private copy because we modify it below

    if simplify and not SIMPLIFY_SKIP:contains(msg_ID) then
        if SIMPLIFY_STATUS:contains(msg_ID) then
            fields.status = true
        end
        if msg_ID == 31 or msg_ID == 798 or msg_ID == 799 then
            fields.actor = true
        end
        if (msg_ID > 287 and msg_ID < 303) or (msg_ID > 384 and msg_ID < 399) or (msg_ID > 766 and msg_ID < 771) or
            SIMPLIFY_ABILITY:contains(msg_ID) then
                fields.ability = true
        end
        
        if STEAL_ITEM_MSGS:contains(msg_ID) then
            fields.ability = true
            fields.item = true
        end
        
        if SIMPLIFY_ACTRTARG:contains(msg_ID) then
            fields.actor  = true
            fields.target = true
        end
        
        if msg_ID == 139 then
            fields.number = true
        end

        if line_full and fields.number and fields.target and fields.actor then
            msg = line_full
        elseif line_aoebuff and fields.status and fields.target then
            msg = line_aoebuff
        elseif line_item and fields.item2 then
            if fields.number then
                msg = line_itemnum
            else
                msg = line_item
            end
        elseif line_steal and fields.item and fields.ability then
            if STEAL_MSGS:contains(msg_ID) then
                msg = line_steal..''..string.char(0x07)..'AE: '..color_it(DESPOIL_MSG[msg_ID],color_arr['statuscol'])
            else
                msg = line_steal
            end
        elseif line_nonumber and not fields.number then
            msg = line_nonumber
        elseif line_aoe and msg_ID == 264 then
            msg = line_aoe
        elseif line_noactor and not fields.actor and (fields.spell or fields.ability or fields.item or fields.weapon_skill) then
            msg = line_noactor
        elseif line_noability and not fields.actor then
            msg = line_noability
        elseif line_notarget and fields.actor and fields.number then
            if msg_ID == 798 then --Maneuver message
                msg = line_notarget..'%'
            elseif msg_ID == 799 then --Maneuver message with overload
                msg = line_notarget..'% (${actor} overloaded)'
            else
                msg = line_notarget
            end
        end
    end
    return msg
end

'''
s=slice_fn(s,"function simplify_message(msg_ID)","function assemble_targets(actor,targs,category,msg,add_effect)",SIMPLIFY)

PREFIX='''function get_prefix(category, effect, message, unknown, reaction_lookup)
    local prefix = PREFIX_CATS_A:contains(category) and (bit.band(unknown,1)==1 and 'Cover! ' or '')
                    ..(bit.band(unknown,2)==2 and (message==85 or message==284) and not simplify and 'Resist! ' or '')
                    ..(bit.band(unknown,4)==4 and 'Magic Burst! ' or '') --Used on Swipe/Lunge MB
                    ..(bit.band(unknown,8)==8 and 'Immunobreak! ' or '') --Unused? Displayed directly on message
                    ..(showcritws and bit.band(effect,2)==2 and PREFIX_CATS_C:contains(category) and message~=67 and 'Critical Hit! ' or '') --Unused? Crits have their own message
                    ..(showblocks and reaction_lookup == 4 and 'Blocked! ' or '')
                    ..(showguards and reaction_lookup == 2 and 'Guarded! ' or '')
                    ..(reaction_lookup == 3 and PREFIX_CATS_B:contains(category) and 'Parried! ' or '') --Unused? They are send the same as missed
    return prefix
end

'''
s=slice_fn(s,"function get_prefix(category, effect, message, unknown, reaction_lookup)","function condense_actions(action_array)",PREFIX)
# drop dead helpers
s=s[:s.index("function condense_actions(action_array)")].rstrip('\n')+'\n'

# ---- player_info ----
PI='''-- AB patch: the party is snapshotted once per action packet / 0x029 message (player_info_flush() is called
-- at the start of each) instead of calling windower.ffxi.get_party() 1-4 times per entity. The snapshot
-- also carries the *current* Domain/Reive/Besieged state; the old code read Self.buffs, which was only
-- captured at load/login and so went stale. A short TTL covers callers that do not flush explicitly.
local party_snapshot = nil
local party_snapshot_t = 0
local PARTY_TTL = 0.25

function player_info_flush()
    party_snapshot = nil
end

local function get_party_snapshot()
    local now = os.clock()
    if party_snapshot and (now - party_snapshot_t) < PARTY_TTL then
        return party_snapshot
    end
    local snap = {slot = {}, member = {}, pet = {}, fellow = {}, domain = false}
    local me = windower.ffxi.get_player()
    if me then
        Self = me
        if me.buffs then
            for _,b in pairs(me.buffs) do
                if domain_buffs:contains(b) then snap.domain = true break end
            end
        end
    end
    for key,v in pairs(windower.ffxi.get_party()) do
        if type(v) == 'table' and v.mob then
            local mob = v.mob
            snap.slot[mob.id] = key
            snap.member[mob.id] = true
            if mob.pet_index then snap.pet[mob.pet_index] = {key = key, name = mob.name} end
            if mob.fellow_index then snap.fellow[mob.fellow_index] = {key = key, name = mob.name} end
        end
    end
    party_snapshot = snap
    party_snapshot_t = now
    return snap
end

function player_info(id)
    local player_table = windower.ffxi.get_mob_by_id(id)
    local typ,dmg,owner,filt,owner_name
    
    if player_table == nil then
        return {name=nil,id=nil,index=nil,is_npc=nil,type='debug',damage=nil,owner=nil, owner_name=nil,race=nil}
    end
    
    local snap = get_party_snapshot()
    local key = snap.slot[player_table.id]
    if key then
        typ = key
        if key == 'p0' then
            filt = 'me'
            dmg = 'mydmg'
        elseif key:sub(1,1) == 'p' then
            filt = 'party'
            dmg = 'partydmg'
        else
            filt = 'alliance'
            dmg = 'allydmg'
        end
    end
    
    if not filt then
        if player_table.is_npc then
            if player_table.index>1791 or player_table.charmed then
                typ = 'other_pets'
                filt = 'other_pets'
                owner = 'other'
                dmg = 'otherdmg'
                local own = snap.pet[player_table.index]
                if own then
                    if own.key == 'p0' then
                        typ = 'my_pet'
                        filt = 'my_pet'
                        dmg = 'mydmg'
                    end
                    owner = own.key
                    owner_name = showownernames and ' ('..color_it(own.name, color_arr[owner or typ])..')'
                else
                    own = snap.fellow[player_table.index]
                    if own then
                        if own.key == 'p0' then
                            typ = 'my_fellow'
                            filt = 'my_fellow'
                            dmg = 'mydmg'
                        end
                        owner = own.key
                        owner_name = showownernames and ' ('..color_it(own.name, color_arr[owner or typ])..')'
                    end
                end
            else
                typ = 'mob'
                filt = 'monsters'
                dmg = 'mobdmg'
                
                if filter.enemies then
                    if snap.domain then
                        -- If you are in Domain Invasion, or a Reive, or various other places
                        -- then all monsters should be considered enemies.
                        filt = 'enemies'
                    elseif snap.member[player_table.claim_id] then
                        filt = 'enemies'
                    end
                end
            end
        else
            typ = 'other'
            filt = 'others'
            dmg = 'otherdmg'
        end
    end
    if not typ then typ = 'debug' end
    return {name=player_table.monstrosity_name or player_table.name,id=player_table.id,index=player_table.index,is_npc=player_table.is_npc,type=typ,damage=dmg,filter=filt,owner=(owner or nil),owner_name=(owner_name or ''),race=player_table.race}
end

'''
s=slice_fn(s,"function player_info(id)","function get_spell(act)",PI)

# ---- get_spell ----
GS='''function get_spell(act)
    local spell, abil_ID, effect_val = {}
    local msg_ID = act.targets[1].actions[1].message

    if CAT_START_PARAM:contains(act['category']) then
        abil_ID = act.targets[1].actions[1].param
    elseif CAT_ACT_PARAM:contains(act.category) then
        abil_ID = act.param
        effect_val = act.targets[1].actions[1].param
    end
    
    if act.category == 1 then
        spell.english = 'hit'
        spell.german = spell.english
        spell.japanese = spell.english
        spell.french = spell.english
    elseif act.category == 2 or act.category == 12 then -- AB patch: was "== 2 and == 12", never true
        if msg_ID == 77 then
            spell = rview(res.job_abilities[171]) -- Sange
            if spell then
                spell.name = color_it(spell[language],color_arr.abilcol)
            end
        elseif msg_ID == 157 then
            spell = rview(res.job_abilities[60]) -- Barrage
            if spell then
                spell.name = color_it(spell[language],color_arr.abilcol)
            end
        else
            spell.english = 'Ranged Attack'
            spell.german = spell.english
            spell.japanese = spell.english
            spell.french = spell.english
        end
    elseif msg_ID == 673 then
        spell.english = 'Mweya Plasm'
        spell.german = spell.english
        spell.japanese = spell.english
        spell.french = spell.english
    elseif msg_ID == 105 then
        spell.english = 'Experience Points'
        spell.german = spell.english
        spell.japanese = spell.english
        spell.french = spell.english
    else
        if not res.action_messages[msg_ID] then
            if CAT_SPELL:contains(act['category']) then
                spell = res.spells[abil_ID]
            elseif CAT_JA:contains(act['category']) then
                spell = res.job_abilities[abil_ID] -- May have to correct for charmed pets some day, but I'm not sure there are any monsters with TP moves that give no message.
            elseif CAT_WS:contains(act['category']) then
                if abil_ID < 256 then
                    spell = res.weapon_skills[abil_ID] -- May have to correct for charmed pets some day, but I'm not sure there are any monsters with TP moves that give no message.
                else
                    spell = res.monster_abilities[abil_ID]
                end
            elseif CAT_ITEM:contains(act['category']) then
                spell = res.items[abil_ID]
            else
                spell = {none=tostring(msg_ID)} -- Debugging
            end
            return spell
        end
        
        local fields = fieldsearch(res.action_messages[msg_ID][language])
        
        if fields.spell then
            spell = rview(res.spells[abil_ID])
            if spell then
                spell.name = color_it(spell[language],act.actor.type == 'mob' and color_arr.mobspellcol or color_arr.spellcol)
                spell.spell = color_it(spell[language],act.actor.type == 'mob' and color_arr.mobspellcol or color_arr.spellcol)
            end
        elseif fields.ability then
            spell = rview(res.job_abilities[abil_ID])
            if spell then
                spell.name = color_it(spell[language],color_arr.abilcol)
                spell.ability = color_it(spell[language],color_arr.abilcol)
                if msg_ID == 139 then
                    spell.number = 'Nothing'
                end
            end
        elseif fields.weapon_skill then
            if abil_ID > 256 then -- WZ_RECOVER_ALL is used by chests in Limbus
                spell = rview(res.monster_abilities[abil_ID])
                if not spell then
                    spell = {english = 'Special Attack'}
                elseif GREEK_MOB_IDS:contains(abil_ID) then
                    -- AB patch: reads the pristine row name (the old code wrote back into the shared row, so a
                    -- coloured name was re-coloured on every later use)
                    spell[language] = (string.gsub(spell.name or spell[language], greek_replacement[abil_ID].ori, greek_replacement[abil_ID].rep))
                end
            elseif abil_ID <= 256 then
                spell = rview(res.weapon_skills[abil_ID])
            end
            if spell then
                spell.name = color_it(spell[language],act.actor.type == 'mob' and color_arr.mobwscol or color_arr.wscol)
                spell.weapon_skill = color_it(spell[language],act.actor.type == 'mob' and color_arr.mobwscol or color_arr.wscol)
            end
        elseif msg_ID == 303 then
            spell = rview(res.job_abilities[74]) -- Divine Seal
            if spell then
                spell.name = color_it(spell[language],color_arr.abilcol)
                spell.ability = color_it(spell[language],color_arr.abilcol)
            end
        elseif msg_ID == 304 then
            spell = rview(res.job_abilities[75]) -- 'Elemental Seal'
            if spell then
                spell.name = color_it(spell[language],color_arr.abilcol)
                spell.ability = color_it(spell[language],color_arr.abilcol)
            end
        elseif msg_ID == 305 then
            spell = rview(res.job_abilities[76]) -- 'Trick Attack'
            if spell then
                spell.name = color_it(spell[language],color_arr.abilcol)
                spell.ability = color_it(spell[language],color_arr.abilcol)
            end
        elseif msg_ID == 311 or msg_ID == 312 then
            spell = rview(res.job_abilities[79]) -- 'Cover'
            if spell then
                spell.name = color_it(spell[language],color_arr.abilcol)
                spell.ability = color_it(spell[language],color_arr.abilcol)
            end
        elseif msg_ID == 240 or msg_ID == 241 then
            spell = rview(res.job_abilities[43]) -- 'Hide'
            if spell then
                spell.name = color_it(spell[language],color_arr.abilcol)
                spell.ability = color_it(spell[language],color_arr.abilcol)
            end
        end

        if fields.item then
            if STEAL_ITEM_MSGS:contains(msg_ID) then
                local itm = res.items[effect_val]
                if itm and spell then -- AB patch: unknown item ids / missing ability no longer throw
                    local item_article = not simplify and add_item_article(effect_val) or ''
                    spell.item = color_it(item_article..itm['english_log'], color_arr.itemcol)
                    spell.item_id = itm.id
                end
            else
                spell = rview(res.items[abil_ID])
                if spell then
                    local item_article = not simplify and add_item_article(spell.id) or ''
                    spell.name = color_it(item_article..spell['english_log'],color_arr.itemcol)
                    spell.item = color_it(item_article..spell['english_log'],color_arr.itemcol)
                    spell.item_id = abil_ID
                end
            end
        end
        
        if fields.item2 and spell then
            local item_article = not simplify and add_item_article(effect_val) or ''
            local grammar = res.items_grammar[effect_val]
            local itm = res.items[effect_val]
            local tempspell = (msg_ID == 377 or msg_ID == 674) and grammar and grammar.plural or (itm and (item_article..itm.english_log)) or ''
            spell.item2 = color_it(tempspell,color_arr.itemcol)
            spell.item2_id = effect_val
            if fields.number then
                spell.number = act.targets[1].actions[1].add_effect_param
            end
        end
    end
    
    if spell and not spell.name then spell.name = spell[language] end
    return spell
end


'''
s=slice_fn(s,"function get_spell(act)","function color_filt(col,is_me)",GS)
s=rep(s,"    local targets_list = T{}\n","    local targets_list = FS{} -- AB patch: set + running count instead of a T{} list scanned linearly\n    local targets_count = 0\n")
s=rep(s,"                table.insert(targets_list, v.index)\n","                targets_list:add(v.index)\n                targets_count = targets_count + 1\n")
s=rep(s,"if targetnumber and #targets_list > 1 then\n        out_str = '{'..#targets_list..'}: '","if targetnumber and targets_count > 1 then\n        out_str = '{'..targets_count..'}: '")
open(P+'parse_action_packet.lua','w',encoding='utf-8',newline='').write(s)
print('ok', s.count('T{'), s.count('S{'))
