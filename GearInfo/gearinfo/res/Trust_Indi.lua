-- Trust Indi effects.
--
-- The game does not tell an addon how strong a trust's Indi effect is (it is not in the packets or in the
-- Windower resources), so GearInfo looks the values up in this order, per effect:
--   1. settings.Trusts       values you typed:   //gi trust <name> <effect> <value>
--   2. settings.TrustsLearned values GearInfo measured from the game (only possible for the stat effects
--      STR/DEX/VIT/AGI/INT/MND/CHR, which show up in the 'added stats' of the 0x061 packet)
--   3. the `defaults` table below  <- built-in FALLBACK numbers.  Trusts can be upgraded, so these may be
--      out of date; correct them with //gi trust (no need to edit this file).
-- Nothing is hard-coded in the addon code any more.
--
-- Units are the same as res/Geo_Spells.lua: ma_haste in 1/1024 (204 = ~20%), 'Attack perc' in 1/1024.
return {
	-- Trust name (as it shows in the party list) -> its fixed Indi 'spell' id in res/Geo_Spells.lua
	spells = {
		Cornelia       = 817,
		Kupofried      = 818,
		Brygid         = 819,
		KuyinHathdenna = 820,
		Moogle         = 821,
		Sakura         = 822,
		StarSibyl      = 823,
	},

	-- the fixed trust Indi spell ids above
	fixed = {[817] = true, [818] = true, [819] = true, [820] = true, [821] = true, [822] = true, [823] = true},

	-- radius (yalms) in which the effect reaches you
	range = {
		fixed = 12.5,	-- the fixed trust Indi spells above
		cast = 6.5,		-- a trust casting a normal Indi- spell (e.g. Sylvie (UC))
	},

	-- Fallback values.  Key = trust name, lower case, letters and digits only.
	defaults = {
		cornelia       = {ma_haste = 204, Accuracy = 30, ['Ranged Accuracy'] = 30},
		kupofried      = {['Experience Bonus'] = 10},
		brygid         = {DEF = 99, ['Magic Def. Bonus'] = 5},
		kuyinhathdenna = {Accuracy = 25, ['Ranged Accuracy'] = 25},
		moogle         = {Refresh = 3},
		sakura         = {Regen = 6},
		starsibyl      = {['Magic Atk. Bonus'] = 19},
		-- casts normal Indi- spells at a fixed potency; the effect name picks the value for the spell she cast
		sylvieuc       = {['Attack perc'] = 384, Accuracy = 56, ['Ranged Accuracy'] = 56, ma_haste = 294, Refresh = 5,
		                  Regen = 30, ['Magic Atk. Bonus'] = 41, ['Magic Accuracy'] = 55},
	},
}
