buff_info = {h_spikes = false }

-- ---------------------------------------------------------------------------------------------------
-- Trust Indi handling (see res/Trust_Indi.lua).  Nothing about individual trusts is hard-coded here.
-- ---------------------------------------------------------------------------------------------------

-- effect names in the data files vs the keys that calculate_total_haste() sums
local effect_aliases = {Attack_perc = 'Attack perc'}
function normalize_effect(effect)
	return effect_aliases[effect] or effect
end

function member_is_trust(v)
	return (v.mob ~= nil and v.mob.is_npc and v.mob.charmed) and true or false
end

local trust_spell_by_key
function trust_spell_id(name)
	if not trust_spell_by_key then
		trust_spell_by_key = {}
		for trust_name, id in pairs(Trust_Indi.spells) do
			trust_spell_by_key[trust_key(trust_name)] = id
		end
	end
	return trust_spell_by_key[trust_key(name)]
end

local trust_default_warned = {}

-- effect -> value for the Indi spell `spell_id` cast by the trust `member_name`.
-- Priority per effect: your //gi trust values, then values measured from the game, then the fallback table.
function trust_indi_values(member_name, spell_id)
	local spell = Geo_Spells[spell_id]
	if not spell then return nil end
	local key = trust_key(member_name)
	local manual = settings.Trusts and settings.Trusts[key]
	local learned = settings.TrustsLearned and settings.TrustsLearned[key]
	local defaults = Trust_Indi.defaults[key]

	local effects, seen = {}, {}
	local function add(effect)
		effect = normalize_effect(effect)
		if not seen[effect] then
			seen[effect] = true
			effects[#effects + 1] = effect
		end
	end
	for _, effect in ipairs(spell.effect) do add(effect) end
	if Trust_Indi.fixed[spell_id] and defaults then
		-- the fixed trust spells carry their own effect list in the fallback table
		for effect in pairs(defaults) do add(effect) end
	end

	local values, used_default = {}, {}
	for _, effect in ipairs(effects) do
		local ek = effect_key(effect)
		local value = manual and tonumber(manual[ek])
		if value == nil then value = learned and tonumber(learned[ek]) end
		if value == nil and defaults then
			value = defaults[effect]
			if value ~= nil then used_default[#used_default + 1] = effect end
		end
		if value ~= nil then
			values[effect] = value
		end
	end

	if #used_default > 0 and not trust_default_warned[key] then
		trust_default_warned[key] = true
		notice(('Trust %s: using built-in default values for %s. If it has been upgraded, correct them with //gi trust %s <effect> <value>.'):format(
			member_name, table.concat(used_default, ', '), key))
	end
	return values
end

-- store (or with value == nil remove) a value in settings.Trusts / settings.TrustsLearned
function trust_store(store, name, effect, value)
	local key = trust_key(name)
	settings[store] = settings[store] or {}
	if value ~= nil then
		settings[store][key] = settings[store][key] or {}
		settings[store][key][effect_key(effect)] = value
	elseif settings[store][key] then
		if effect then
			settings[store][key][effect_key(effect)] = nil
		else
			settings[store][key] = nil
		end
	end
	trust_default_warned[key] = nil
	settings:save('all')
end

-- Learning from the game: when a trust's Indi buff appears and, at the same moment, exactly one stat in the
-- 'added stats' of the 0x061 packet rises, that rise is the trust's real potency for that stat.
recent_buff_gain = {}		-- buff id -> os.clock() when it appeared (filled by the 0x063 parser)
local last_stat_delta		-- {stat, delta, t}
local LEARN_WINDOW = 6		-- seconds

function trust_learn_check()
	if not last_stat_delta or not settings then return end
	local now = os.clock()
	if now - last_stat_delta.t > LEARN_WINDOW then
		last_stat_delta = nil
		return
	end
	local gained = {}
	for id, t in pairs(recent_buff_gain) do
		if now - t <= LEARN_WINDOW then
			gained[#gained + 1] = id
		else
			recent_buff_gain[id] = nil
		end
	end
	if #gained ~= 1 then return end
	for member_name, v in pairs(member_table) do
		local indi_id = v.indi and v.indi.id
		local spell = indi_id and Geo_Spells[indi_id]
		if spell and spell.buff.id == gained[1] and member_is_trust(v) then
			for _, effect in ipairs(spell.effect) do
				if effect == last_stat_delta.stat then
					trust_store('TrustsLearned', member_name, effect, last_stat_delta.delta)
					notice(('Trust %s: measured %s +%d from the game (saved).'):format(member_name, effect, last_stat_delta.delta))
					last_stat_delta = nil
					recent_buff_gain = {}
					return
				end
			end
		end
	end
end

function trust_note_stat_change(old_added, new_added)
	if not old_added or not new_added then return end
	local changed, stat, delta = 0, nil, 0
	for k, v in pairs(new_added) do
		local d = v - (old_added[k] or 0)
		if d ~= 0 then
			changed = changed + 1
			stat, delta = k, d
		end
	end
	if changed == 1 and delta > 0 then
		last_stat_delta = {stat = stat, delta = delta, t = os.clock()}
		trust_learn_check()
	end
end

function trust_note_buff_gain(id)
	recent_buff_gain[id] = os.clock()
	trust_learn_check()
end

-- name of the item in an equipment slot, lower case ('' when empty)
local function equipped_name(slot)
	local item = player.equipment and player.equipment[slot]
	return (item and item.en or ''):lower()
end

function check_buffs()
	
	-- check party members for pet (luopan) and if they have a geo bubble cast recently as they dont appear instantly
	for k, v in pairs(member_table) do
		if v.pet and v.pet.incoming then
			if v.mob.pet_index and v.geo and v.geo.id then
				--notice('pet found: '..v.mob.pet_index)
				member_table[k].pet['pet index'] = v.mob.pet_index
				member_table[k].pet.incoming = false
			end
		elseif v.pet and v.pet.incoming == false then
			if not v.mob.pet_index and v.geo and v.geo.id and v.pet['pet index'] then
				--notice('pet lost: '..v.name..' '..member_table[k].pet['pet index'])
				member_table[k].pet['pet index'] = nil
				member_table[k].geo = {}
			end
		end
	end
	
	local duplicate_id = {}
	local Ionis_zones = S{256,257,258,259,260,261,262,263,264,265,266,267,268,269,270,271,272,273,274,275,276,277,281,282,283,284,285,}
	local marches = {417, 419, 420}
	marches[417] = 126
	marches[419] = 107
	marches[420] = 163
	local total_haste = 0
	local song_found = false
	local song_found2 = false
	
	for index, buff in pairs(_ExtraData.player.buff_details) do
		--print(buff.name, buff['full_name'] or '')
		local this_buff = _ExtraData.player.buff_details[index]
		if buff.id == 1 then -- weakness
			this_buff['ma_haste'] = -1024
		end
		if buff.id == 13 then -- slow or slow2
			this_buff['ma_haste'] = -300
		end
		if buff.id == 565 then -- indi-slow or geo-slow
			this_buff['ma_haste'] = -204
		end
		if buff.id == 194 then -- elegy
			this_buff['ma_haste'] = -512
		end
		if buff.id == 58 then -- Aggressor
			this_buff['Accuracy'] = 25
			this_buff['Evasion'] = -25
			-- needs to be on activation in the action packet
			-- if player.main_job:lower() == 'war' then
				-- this_buff['Ranged Accuracy'] = player['merits']['aggressive_aim'] * 4
				-- local body_list = L{10670,26800,26801,23130,23465}
				-- if body_list:contains (player.equipment['body'].id) then
					-- if player.equipment['body']["augments"][3] == "Enhances \"Aggressive Aim\" effect" then
						-- this_buff['AGI'] = player['merits']['aggressive_aim'] * 3
						-- this_buff['Evasion'] = -15
					-- end
				-- end
			-- end
		end
		if buff.id == 419 then -- composure
			this_buff['Accuracy'] = math.floor(((24 * player.main_job_level) + 74) / 49 ) + player.job_points['rdm']['composure_effect']
		end
		if buff.id == 512 and Ionis_zones:contains(windower.ffxi.get_info().zone) then -- ionis
			this_buff['g_haste'] = 30
			this_buff['Accuracy'] = 20
			this_buff['Ranged Accuracy'] = 20
		end
		if buff.id == 64 then -- last resort
			if player.main_job:upper() == 'DRK' and player.main_job_level == 99 then
				this_buff['ja_haste'] = math.ceil(((player.merits.desperate_blows * 2) + 15)/100*1024)
			elseif player.main_job:upper() == 'DRK' and player.main_job_level < 99 and player.main_job_level > 75 then
				this_buff['ja_haste'] = math.ceil(((player.merits.desperate_blows * 2) + 5)/100*1024)
			elseif player.main_job:upper() == 'DRK' and player.main_job_level < 75 then
				this_buff['ja_haste'] = 52
			elseif player.sub_job and player.sub_job == 'DRK' then
				this_buff['ja_haste'] = 52
			end
		elseif buff.id == 353 then -- Hasso
			this_buff['ja_haste'] = 103
			this_buff['Accuracy'] = 10
			if player.main_job:upper() == 'SAM' then
				local str = math.floor(player.main_job_level / 7)
				if str > 14 then str =14 end
				this_buff['STR'] = str
			end
			if player.sub_job and player.sub_job:upper() == 'SAM' then
				local str = math.floor(player.sub_job_level / 7)
				if str > 14 then str =14 end
				this_buff['STR'] = str
			end
			if equipped_name('hands') == "wakido kote" then	
				this_buff['ja_haste'] = this_buff['ja_haste'] + 10
			elseif equipped_name('hands') == "wakido kote +1" then	
				this_buff['ja_haste'] = this_buff['ja_haste'] + 20
			elseif equipped_name('hands') == "wakido kote +2" then	
				this_buff['ja_haste'] = this_buff['ja_haste'] + 30
			elseif equipped_name('hands') == "wakido kote +3" then	
				this_buff['ja_haste'] = this_buff['ja_haste'] + 40
			end
			if equipped_name('legs') == "unkai haidate +1" then	
				this_buff['ja_haste'] = this_buff['ja_haste'] + 15
			elseif equipped_name('legs') == "unkai haidate +2" then	
				this_buff['ja_haste'] = this_buff['ja_haste'] + 25
			elseif equipped_name('legs') == "kasuga haidate" then	
				this_buff['ja_haste'] = this_buff['ja_haste'] + 25
			elseif equipped_name('legs') == "kasuga haidate +1" then	
				this_buff['ja_haste'] = this_buff['ja_haste'] + 30
			end
			if equipped_name('feet') == "wakido sune. +2" then	
				this_buff['ja_haste'] = this_buff['ja_haste'] + 10
			elseif equipped_name('feet') == "wakido sune. +3" then	
				this_buff['ja_haste'] = this_buff['ja_haste'] + 20
			end
		elseif buff.id == 604 then -- mighty guard
			this_buff['ma_haste'] = 150
		elseif buff.id == 228 then -- Embrava max 266 @ 500 Enhancing magic skill
			this_buff['ma_haste'] = 260
		elseif buff.id == 33 then -- haste 
			if buff.full_name == "Haste II" then
				this_buff['ma_haste'] = 307
			elseif buff.full_name == "Erratic Flutter" then
				this_buff['ma_haste'] = 307
			elseif buff.full_name == "Hastega II" then
				this_buff['ma_haste'] = 307
			elseif buff.full_name == 'Refueling' then
				this_buff['ma_haste'] = 102
			else
				this_buff['ma_haste'] = 150
			end
		elseif buff.id == 227 then -- ninja spell
			this_buff['Store TP'] = 10
		end
		
		for member_name, v in pairs(member_table) do
			if v.mob and v.mob.distance then
				local dist = v.mob.distance:sqrt()
				local indi_id = v.indi and v.indi.id
				local indi_spell = indi_id and Geo_Spells[indi_id]
				if indi_spell and indi_spell.buff.id == buff.id and not duplicate_id[indi_id] then
					if Trust_Indi.fixed[indi_id] then
						-- a trust's own fixed Indi (Cornelia, Sakura, ...): values come from settings / game / fallback table
						if dist < Trust_Indi.range.fixed then
							local values = trust_indi_values(member_name, indi_id)
							if values and next(values) then
								for effect, value in pairs(values) do
									this_buff[effect] = value
								end
								duplicate_id[indi_id] = true
							end
						end
					elseif dist < Trust_Indi.range.cast then
						local trust_values = member_is_trust(v) and trust_indi_values(member_name, indi_id) or nil
						if trust_values and next(trust_values) then
							-- a trust casting a normal Indi spell (Sylvie (UC)): its potency is not gear based
							for effect, value in pairs(trust_values) do
								this_buff[effect] = value
							end
							duplicate_id[indi_id] = true
						else
							local boost = 0
							-- check if caster is recipient to add gemancy + bonus, else its an entrust and no boost is applied
							if table.containskey(settings.Geos, member_name:lower()) and v.indi.caster == member_name then
								if settings.Geos[member_name:lower()] then 
									boost = settings.Geos[member_name:lower()]
								else 
									boost = manual_GEO_bonus
								end
								boost = boost * indi_spell['Geomancy x']
							end
							for i=1, 3 do
								if indi_spell.effect[i] then
									this_buff[normalize_effect(indi_spell.effect[i])] = math.floor((indi_spell["900 skill"] + boost) * v.indi.boost) -- and multiply by bolster
									duplicate_id[indi_id] = true
								end
							end
						end
					end
				end
				if v.geo and v.geo.id and v.mob.pet_index and Geo_Spells[v.geo.id] and Geo_Spells[v.geo.id].buff.id == buff.id then
					local pet = windower.ffxi.get_mob_by_index(v.mob.pet_index)
					if pet and pet.distance:sqrt() < 6 then
						local boost = 0
						if table.containskey(settings.Geos, member_name:lower()) then
							if settings.Geos[member_name:lower()] then 
								boost = settings.Geos[member_name:lower()]
							else 
								boost = manual_GEO_bonus
							end
							boost = boost * Geo_Spells[v.geo.id]['Geomancy x']
						end
						for i=1, 2 do
							if Geo_Spells[v.geo.id].effect[i] then
								this_buff[normalize_effect(Geo_Spells[v.geo.id].effect[i])] = math.floor((Geo_Spells[v.geo.id]["900 skill"] + boost) * v.geo.boost) -- and multiply by bolster / EA/ BoG
							end
						end
						break
					end
				end
			end
		end
		
		-- Cor Rolls
		for Job_abil_id, Roll_info in pairs(Cor_Rolls) do
			if buff['full_name'] and  Roll_info.en == buff['full_name']  then
				for i = 1, 2 do
					if this_buff.value and this_buff.value[i] then
						if Roll_info.en == "Companion's Roll" and i == 1 then
							this_buff["Pet: Regen"] = tonumber(this_buff.value[i])
						elseif Roll_info.en == "Companion's Roll" and i == 2 then
							this_buff["Pet: Regain"] = tonumber(this_buff.value[i])
						elseif Roll_info.en == "Hunter's Roll" and i == 1 then
							this_buff["Accuracy"] = tonumber(this_buff.value[i])
							this_buff["Ranged Accuracy"] = tonumber(this_buff.value[i])
						elseif Roll_info.en == "Chaos Roll" and i == 1 then
							this_buff["Attack perc"] = tonumber(this_buff.value[i])
						else
							this_buff[this_buff.effect] = tonumber(this_buff.value[i])
						end
					end
				end
			end
		end
			
		-- Bard Songs
		local temp = {}
		for Song_id, Song_table in pairs(Bard_Songs) do
			if buff['full_name'] and Song_table.en == buff['full_name']  then
				--if Song_table.en == buff['full_name'] then
					local potency = 0
					local All_songs = 0
					local bonus = 0
					local effects = ''
					local msg = ''
					local Minne = 0
					local	Minuet = 0
					local	Madrigal = 0
					local Empy_bonus = 0
					
					if table.containskey(settings.Bards, buff.Caster) then
						All_songs = settings.Bards[buff.Caster]['song_bonus']['all_songs']
					else
						All_songs = manual_bard_duration_bonus
					end

					if table.containskey(buff, 'Marcato') and buff.Marcato == true then 
						potency = 0.5
						msg = msg .. ' Marcato'
					end
					if table.containskey(buff, 'SV') and buff.SV == true then 
						potency = 1
						msg = msg .. ' SV'
					end
					if buff.full_name == "Honor March" then
						local int = 0
						 if settings.Bards[buff.Caster] and settings.Bards[buff.Caster]['gjallarhorn'] then 
							int =  4 
						else 
							int =  0 
						end 
						if settings.Bards[buff.Caster] then
							All_songs = settings.Bards[buff.Caster]['song_bonus']['all_songs']  + settings.Bards[buff.Caster]['song_bonus'][buff.name:lower()] - int
						end
						bonus = {}
						for i = 1, 4 do
							if Song_table.effect[i] and Song_table["Bard Bonus"][All_songs][i] then
								temp[Song_table.effect[i]] = Song_table["Bard Bonus"][All_songs][i] + (Song_table["Bard Bonus"][All_songs][i] * potency )
								bonus[i] = Song_table.effect[i] .. ' '.. string.format("%+d", Song_table["Bard Bonus"][All_songs][i] + (Song_table["Bard Bonus"][All_songs][i] * potency ) )
							end
						end
						bonus = table.concat(bonus, ", ")
						potency = potency + (All_songs / 10)+ 1
						temp['potency'] = potency
						temp['All_songs'] = All_songs
					else
						if settings.Bards[buff.Caster] then
							All_songs = settings.Bards[buff.Caster]['song_bonus']['all_songs']  + settings.Bards[buff.Caster]['song_bonus'][buff.name:lower()]
							if settings.Bards[buff.Caster]['merits'][buff.name:lower()] then
								if settings.Bards[buff.Caster]['jp'][buff.name:lower()] then
									temp[Song_table.effect[1]] = Song_table["Bard Bonus"][All_songs] + settings.Bards[buff.Caster]['merits'][buff.name:lower()] + settings.Bards[buff.Caster]['jp'][buff.name:lower()] + (Song_table["Bard Bonus"][All_songs] * potency )
								else
									temp[Song_table.effect[1]] = Song_table["Bard Bonus"][All_songs] + settings.Bards[buff.Caster]['merits'][buff.name:lower()] + (Song_table["Bard Bonus"][All_songs] * potency )
								end
							else
								temp[Song_table.effect[1]] = Song_table["Bard Bonus"][All_songs] + (Song_table["Bard Bonus"][All_songs] * potency )
							end
							if settings.Bards[buff.Caster]['merits'][buff.name:lower()] then
								if settings.Bards[buff.Caster]['jp'][buff.name:lower()] then
									bonus = string.format("%+d", Song_table["Bard Bonus"][All_songs] + settings.Bards[buff.Caster]['merits'][buff.name:lower()] + settings.Bards[buff.Caster]['jp'][buff.name:lower()] + (Song_table["Bard Bonus"][All_songs] * potency ))
								else
									bonus = string.format("%+d", Song_table["Bard Bonus"][All_songs] + settings.Bards[buff.Caster]['merits'][buff.name:lower()] + (Song_table["Bard Bonus"][All_songs] * potency ))
								end
							else
								bonus = string.format("%+d", Song_table["Bard Bonus"][All_songs] + (Song_table["Bard Bonus"][All_songs] * potency ))
							end
							potency = potency + (All_songs / 10)+ 1
							temp['potency'] = potency
							temp['All_songs'] = All_songs
							effects = Song_table.effect[1]
						else
							temp[Song_table.effect[1]] = Song_table["Bard Bonus"][All_songs] + (Song_table["Bard Bonus"][All_songs] * potency )
							bonus = string.format("%+d", Song_table["Bard Bonus"][All_songs] + (Song_table["Bard Bonus"][All_songs] * potency ))
							potency = potency + (All_songs / 10)+ 1
							temp['potency'] = potency
							temp['All_songs'] = All_songs
							effects = Song_table.effect[1]
						end
					end
					if Song_table.element == 7 then
						for i = 1, 7 do
							if temp[ele_to_stat[Song_table.element].en[i]] and settings.Bards[buff.Caster] then
								temp[ele_to_stat[Song_table.element].en[i]] = temp[ele_to_stat[Song_table.element].en[i]] + settings.Bards[buff.Caster]['emperean_armor_bonus']
							else
								temp[ele_to_stat[Song_table.element].en[i]] = 0
							end
						end
					else
						if temp[ele_to_stat[Song_table.element].en] and settings.Bards[buff.Caster] then
							if settings.Bards[buff.Caster]['emperean_armor_bonus'] > 2 then
								temp[ele_to_stat[Song_table.element].en] = temp[ele_to_stat[Song_table.element].en] + settings.Bards[buff.Caster]['emperean_armor_bonus'] -1
							else 
								temp[ele_to_stat[Song_table.element].en] = temp[ele_to_stat[Song_table.element].en] 
							end
						else
							if settings.Bards[buff.Caster] then
								if settings.Bards[buff.Caster]['emperean_armor_bonus'] > 2 then
									temp[ele_to_stat[Song_table.element].en] = settings.Bards[buff.Caster]['emperean_armor_bonus'] -1
								else
									temp[ele_to_stat[Song_table.element].en] = 0
								end
							else
								temp[ele_to_stat[Song_table.element].en] = 0
							end
						end
					end
					if not this_buff['reported'] then
						notice('① ' .. buff.Caster:ucfirst() .. ' → "'..buff.full_name ..'": '.. effects .. ' '..bonus..', '..ele_to_stat[Song_table.element].en..'+'..temp[ele_to_stat[Song_table.element].en]..', Potency = ' .. potency .. ', Song bonus +' .. temp['All_songs']  .. msg)
						this_buff['reported'] = true
					end
				break
				--end
			end
		end
		
		for k,v in pairs(temp) do
			this_buff[k] = v
		end
		
	end
	-- if check_it then
		-- table.vprint(_ExtraData.player.buff_details)
	-- end
end

function calculate_total_haste()
	Buffs_inform = {['delay'] = 0,['DEF'] = 0,['HP'] = 0,['MP'] = 0,['STR'] = 0,['DEX'] = 0,['VIT'] = 0,['AGI'] = 0,['INT'] = 0,['MND'] = 0,['CHR'] = 0,
								['Accuracy'] = 0,['Attack'] = 0, ['Attack perc'] = 0,
								['Ranged Accuracy'] = 0, 
								['Evasion'] = 0,
								['Magic Accuracy'] = 0, ['Magic Atk. Bonus'] = 0,
								['Magic Evasion'] = 0,['Magic Def. Bonus'] = 0,
								['g_haste']=0,['ma_haste'] = 0,['ja_haste'] = 0,
								['PDT'] = 0,['MDT'] = 0,['BDT'] = 0,['DT'] = 0,['MDT2'] = 0,['PDT2'] = 0,
								['Store TP'] = 0,['Dual Wield'] = 0 ,['Fast Cast'] = 0 ,['Martial Arts'] = 0,['damage'] = 0,
								["Double Attack"] = 0,["Triple Attack"] = 0,['Quadruple Attack'] = 0,["Critical hit rate"] = 0,["Critical hit damage"] = 0,["Subtle Blow"] = 0,
								}
	
	local DNC_main_in_party = false
	
	for k, v in pairs(member_table) do
		if v['Main job'] == 'DNC' then DNC_main_in_party = true end
	end
	
	if buff_info.h_spikes and windower.ffxi.get_player().status == 1 then
		if dancer_main then
			Buffs_inform.ja_haste = Buffs_inform.ja_haste + 101
		elseif DNC_main_in_party then
			Buffs_inform.ja_haste = Buffs_inform.ja_haste + 101
		else
			Buffs_inform.ja_haste = Buffs_inform.ja_haste + 51
		end
	else
		Buffs_inform.ja_haste = 0
		buff_info.h_spikes = false
	end
	
--	local temp_buffs = table.copy(_ExtraData.player.buff_details)

	for k, v in pairs(_ExtraData.player.buff_details) do
		for index, value in pairs(v) do
			if Buffs_inform[index] then
				Buffs_inform[index] = Buffs_inform[index] + value
			end
		end
	end
	
	return Buffs_inform
end