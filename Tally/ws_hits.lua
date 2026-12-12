-- ws_hits.lua : base number of hits per weapon skill, grouped by weapon type.
-- hits defaults to 1 (single-hit). Only change the skills that hit more than once.
-- ids/names/skills come from Windower resources weapon_skills.lua (extracted; ids 241-255 were NPC TP moves and Tachi: Suikawari is an event joke skill, all excluded).
-- Lookup by id (same id as res.weapon_skills): ws_hits.by_id[id].hits

local ws_hits = {}

ws_hits.groups = {

    -- ===== Hand-to-Hand (18 weapon skills) =====
    [1] = { name = "Hand-to-Hand", skills = {
        { id = 1, en = "Combo", hits = 1 },
        { id = 2, en = "Shoulder Tackle", hits = 1 },
        { id = 3, en = "One Inch Punch", hits = 1 },
        { id = 4, en = "Backhand Blow", hits = 1 },
        { id = 5, en = "Raging Fists", hits = 1 },
        { id = 6, en = "Spinning Attack", hits = 1 },
        { id = 7, en = "Howling Fist", hits = 1 },
        { id = 8, en = "Dragon Kick", hits = 1 },
        { id = 9, en = "Asuran Fists", hits = 1 },
        { id = 10, en = "Final Heaven", hits = 1 },
        { id = 11, en = "Ascetic's Fury", hits = 1 },
        { id = 12, en = "Stringing Pummel", hits = 1 },
        { id = 13, en = "Tornado Kick", hits = 1 },
        { id = 14, en = "Victory Smite", hits = 1 },
        { id = 15, en = "Shijin Spiral", hits = 1 },
        { id = 228, en = "Final Paradise", hits = 1 },
        { id = 230, en = "Dragon Blow", hits = 1 },
        { id = 231, en = "Maru Kala", hits = 1 },
    } },

    -- ===== Dagger (18 weapon skills) =====
    [2] = { name = "Dagger", skills = {
        { id = 16, en = "Wasp Sting", hits = 1 },
        { id = 17, en = "Viper Bite", hits = 1 },
        { id = 18, en = "Shadowstitch", hits = 1 },
        { id = 19, en = "Gust Slash", hits = 1 },
        { id = 20, en = "Cyclone", hits = 1 },
        { id = 21, en = "Energy Steal", hits = 1 },
        { id = 22, en = "Energy Drain", hits = 1 },
        { id = 23, en = "Dancing Edge", hits = 1 },
        { id = 24, en = "Shark Bite", hits = 1 },
        { id = 25, en = "Evisceration", hits = 1 },
        { id = 26, en = "Mercy Stroke", hits = 1 },
        { id = 27, en = "Mandalic Stab", hits = 1 },
        { id = 28, en = "Mordant Rime", hits = 1 },
        { id = 29, en = "Pyrrhic Kleos", hits = 1 },
        { id = 30, en = "Aeolian Edge", hits = 1 },
        { id = 31, en = "Rudra's Storm", hits = 1 },
        { id = 224, en = "Exenterator", hits = 1 },
        { id = 232, en = "Ruthless Stroke", hits = 1 },
    } },

    -- ===== Sword (23 weapon skills) =====
    [3] = { name = "Sword", skills = {
        { id = 32, en = "Fast Blade", hits = 1 },
        { id = 33, en = "Burning Blade", hits = 1 },
        { id = 34, en = "Red Lotus Blade", hits = 1 },
        { id = 35, en = "Flat Blade", hits = 1 },
        { id = 36, en = "Shining Blade", hits = 1 },
        { id = 37, en = "Seraph Blade", hits = 1 },
        { id = 38, en = "Circle Blade", hits = 1 },
        { id = 39, en = "Spirits Within", hits = 1 },
        { id = 40, en = "Vorpal Blade", hits = 1 },
        { id = 41, en = "Swift Blade", hits = 1 },
        { id = 42, en = "Savage Blade", hits = 1 },
        { id = 43, en = "Knights of Round", hits = 1 },
        { id = 44, en = "Death Blossom", hits = 1 },
        { id = 45, en = "Atonement", hits = 1 },
        { id = 46, en = "Expiacion", hits = 1 },
        { id = 47, en = "Sanguine Blade", hits = 1 },
        { id = 225, en = "Chant du Cygne", hits = 1 },
        { id = 226, en = "Requiescat", hits = 1 },
        { id = 227, en = "Knights of Rotund", hits = 1 },
        { id = 229, en = "Fast Blade II", hits = 1 },
        { id = 233, en = "Imperator", hits = 1 },
        { id = 238, en = "Uriel Blade", hits = 1 },
        { id = 239, en = "Glory Slash", hits = 1 },
    } },

    -- ===== Great Sword (15 weapon skills) =====
    [4] = { name = "Great Sword", skills = {
        { id = 48, en = "Hard Slash", hits = 1 },
        { id = 49, en = "Power Slash", hits = 1 },
        { id = 50, en = "Frostbite", hits = 1 },
        { id = 51, en = "Freezebite", hits = 1 },
        { id = 52, en = "Shockwave", hits = 1 },
        { id = 53, en = "Crescent Moon", hits = 1 },
        { id = 54, en = "Sickle Moon", hits = 1 },
        { id = 55, en = "Spinning Slash", hits = 1 },
        { id = 56, en = "Ground Strike", hits = 1 },
        { id = 57, en = "Scourge", hits = 1 },
        { id = 58, en = "Herculean Slash", hits = 1 },
        { id = 59, en = "Torcleaver", hits = 1 },
        { id = 60, en = "Resolution", hits = 1 },
        { id = 61, en = "Dimidiation", hits = 1 },
        { id = 62, en = "Fimbulvetr", hits = 1 },
    } },

    -- ===== Axe (15 weapon skills) =====
    [5] = { name = "Axe", skills = {
        { id = 64, en = "Raging Axe", hits = 1 },
        { id = 65, en = "Smash Axe", hits = 1 },
        { id = 66, en = "Gale Axe", hits = 1 },
        { id = 67, en = "Avalanche Axe", hits = 1 },
        { id = 68, en = "Spinning Axe", hits = 1 },
        { id = 69, en = "Rampage", hits = 1 },
        { id = 70, en = "Calamity", hits = 1 },
        { id = 71, en = "Mistral Axe", hits = 1 },
        { id = 72, en = "Decimation", hits = 1 },
        { id = 73, en = "Onslaught", hits = 1 },
        { id = 74, en = "Primal Rend", hits = 1 },
        { id = 75, en = "Bora Axe", hits = 1 },
        { id = 76, en = "Cloudsplitter", hits = 1 },
        { id = 77, en = "Ruinator", hits = 1 },
        { id = 78, en = "Blitz", hits = 1 },
    } },

    -- ===== Great Axe (15 weapon skills) =====
    [6] = { name = "Great Axe", skills = {
        { id = 80, en = "Shield Break", hits = 1 },
        { id = 81, en = "Iron Tempest", hits = 1 },
        { id = 82, en = "Sturmwind", hits = 1 },
        { id = 83, en = "Armor Break", hits = 1 },
        { id = 84, en = "Keen Edge", hits = 1 },
        { id = 85, en = "Weapon Break", hits = 1 },
        { id = 86, en = "Raging Rush", hits = 1 },
        { id = 87, en = "Full Break", hits = 1 },
        { id = 88, en = "Steel Cyclone", hits = 1 },
        { id = 89, en = "Metatron Torment", hits = 1 },
        { id = 90, en = "King's Justice", hits = 1 },
        { id = 91, en = "Fell Cleave", hits = 1 },
        { id = 92, en = "Ukko's Fury", hits = 1 },
        { id = 93, en = "Upheaval", hits = 1 },
        { id = 94, en = "Disaster", hits = 1 },
    } },

    -- ===== Scythe (15 weapon skills) =====
    [7] = { name = "Scythe", skills = {
        { id = 96, en = "Slice", hits = 1 },
        { id = 97, en = "Dark Harvest", hits = 1 },
        { id = 98, en = "Shadow of Death", hits = 1 },
        { id = 99, en = "Nightmare Scythe", hits = 1 },
        { id = 100, en = "Spinning Scythe", hits = 1 },
        { id = 101, en = "Vorpal Scythe", hits = 1 },
        { id = 102, en = "Guillotine", hits = 1 },
        { id = 103, en = "Cross Reaper", hits = 1 },
        { id = 104, en = "Spiral Hell", hits = 1 },
        { id = 105, en = "Catastrophe", hits = 1 },
        { id = 106, en = "Insurgency", hits = 1 },
        { id = 107, en = "Infernal Scythe", hits = 1 },
        { id = 108, en = "Quietus", hits = 1 },
        { id = 109, en = "Entropy", hits = 1 },
        { id = 110, en = "Origin", hits = 1 },
    } },

    -- ===== Polearm (15 weapon skills) =====
    [8] = { name = "Polearm", skills = {
        { id = 112, en = "Double Thrust", hits = 1 },
        { id = 113, en = "Thunder Thrust", hits = 1 },
        { id = 114, en = "Raiden Thrust", hits = 1 },
        { id = 115, en = "Leg Sweep", hits = 1 },
        { id = 116, en = "Penta Thrust", hits = 1 },
        { id = 117, en = "Vorpal Thrust", hits = 1 },
        { id = 118, en = "Skewer", hits = 1 },
        { id = 119, en = "Wheeling Thrust", hits = 1 },
        { id = 120, en = "Impulse Drive", hits = 1 },
        { id = 121, en = "Geirskogul", hits = 1 },
        { id = 122, en = "Drakesbane", hits = 1 },
        { id = 123, en = "Sonic Thrust", hits = 1 },
        { id = 124, en = "Camlann's Torment", hits = 1 },
        { id = 125, en = "Stardiver", hits = 1 },
        { id = 126, en = "Diarmuid", hits = 1 },
    } },

    -- ===== Katana (15 weapon skills) =====
    [9] = { name = "Katana", skills = {
        { id = 128, en = "Blade: Rin", hits = 1 },
        { id = 129, en = "Blade: Retsu", hits = 1 },
        { id = 130, en = "Blade: Teki", hits = 1 },
        { id = 131, en = "Blade: To", hits = 1 },
        { id = 132, en = "Blade: Chi", hits = 1 },
        { id = 133, en = "Blade: Ei", hits = 1 },
        { id = 134, en = "Blade: Jin", hits = 1 },
        { id = 135, en = "Blade: Ten", hits = 1 },
        { id = 136, en = "Blade: Ku", hits = 1 },
        { id = 137, en = "Blade: Metsu", hits = 1 },
        { id = 138, en = "Blade: Kamu", hits = 1 },
        { id = 139, en = "Blade: Yu", hits = 1 },
        { id = 140, en = "Blade: Hi", hits = 1 },
        { id = 141, en = "Blade: Shun", hits = 1 },
        { id = 142, en = "Zesho Meppo", hits = 1 },
    } },

    -- ===== Great Katana (16 weapon skills) =====
    [10] = { name = "Great Katana", skills = {
        { id = 144, en = "Tachi: Enpi", hits = 1 },
        { id = 145, en = "Tachi: Hobaku", hits = 1 },
        { id = 146, en = "Tachi: Goten", hits = 1 },
        { id = 147, en = "Tachi: Kagero", hits = 1 },
        { id = 148, en = "Tachi: Jinpu", hits = 1 },
        { id = 149, en = "Tachi: Koki", hits = 1 },
        { id = 150, en = "Tachi: Yukikaze", hits = 1 },
        { id = 151, en = "Tachi: Gekko", hits = 1 },
        { id = 152, en = "Tachi: Kasha", hits = 1 },
        { id = 153, en = "Tachi: Kaiten", hits = 1 },
        { id = 154, en = "Tachi: Rana", hits = 1 },
        { id = 155, en = "Tachi: Ageha", hits = 1 },
        { id = 156, en = "Tachi: Fudo", hits = 1 },
        { id = 157, en = "Tachi: Shoha", hits = 1 },
        { id = 159, en = "Tachi: Mumei", hits = 1 },
    } },

    -- ===== Club (17 weapon skills) =====
    [11] = { name = "Club", skills = {
        { id = 160, en = "Shining Strike", hits = 1 },
        { id = 161, en = "Seraph Strike", hits = 1 },
        { id = 162, en = "Brainshaker", hits = 1 },
        { id = 163, en = "Starlight", hits = 1 },
        { id = 164, en = "Moonlight", hits = 1 },
        { id = 165, en = "Skullbreaker", hits = 1 },
        { id = 166, en = "True Strike", hits = 1 },
        { id = 167, en = "Judgment", hits = 1 },
        { id = 168, en = "Hexa Strike", hits = 1 },
        { id = 169, en = "Black Halo", hits = 1 },
        { id = 170, en = "Randgrith", hits = 1 },
        { id = 171, en = "Mystic Boon", hits = 1 },
        { id = 172, en = "Flash Nova", hits = 1 },
        { id = 173, en = "Dagan", hits = 1 },
        { id = 174, en = "Realmrazer", hits = 1 },
        { id = 175, en = "Exudation", hits = 1 },
        { id = 234, en = "Dagda", hits = 1 },
    } },

    -- ===== Staff (18 weapon skills) =====
    [12] = { name = "Staff", skills = {
        { id = 176, en = "Heavy Swing", hits = 1 },
        { id = 177, en = "Rock Crusher", hits = 1 },
        { id = 178, en = "Earth Crusher", hits = 1 },
        { id = 179, en = "Starburst", hits = 1 },
        { id = 180, en = "Sunburst", hits = 1 },
        { id = 181, en = "Shell Crusher", hits = 1 },
        { id = 182, en = "Full Swing", hits = 1 },
        { id = 183, en = "Spirit Taker", hits = 1 },
        { id = 184, en = "Retribution", hits = 1 },
        { id = 185, en = "Gate of Tartarus", hits = 1 },
        { id = 186, en = "Vidohunir", hits = 1 },
        { id = 187, en = "Garland of Bliss", hits = 1 },
        { id = 188, en = "Omniscience", hits = 1 },
        { id = 189, en = "Cataclysm", hits = 1 },
        { id = 190, en = "Myrkr", hits = 1 },
        { id = 191, en = "Shattersoul", hits = 1 },
        { id = 235, en = "Oshala", hits = 1 },
        { id = 240, en = "Tartarus Torpor", hits = 1 },
    } },

    -- ===== Archery (12 weapon skills) =====
    [25] = { name = "Archery", skills = {
        { id = 192, en = "Flaming Arrow", hits = 1 },
        { id = 193, en = "Piercing Arrow", hits = 1 },
        { id = 194, en = "Dulling Arrow", hits = 1 },
        { id = 196, en = "Sidewinder", hits = 1 },
        { id = 197, en = "Blast Arrow", hits = 1 },
        { id = 198, en = "Arching Arrow", hits = 1 },
        { id = 199, en = "Empyreal Arrow", hits = 1 },
        { id = 200, en = "Namas Arrow", hits = 1 },
        { id = 201, en = "Refulgent Arrow", hits = 1 },
        { id = 202, en = "Jishnu's Radiance", hits = 1 },
        { id = 203, en = "Apex Arrow", hits = 1 },
        { id = 204, en = "Sarv", hits = 1 },
    } },

    -- ===== Marksmanship (14 weapon skills) =====
    [26] = { name = "Marksmanship", skills = {
        { id = 208, en = "Hot Shot", hits = 1 },
        { id = 209, en = "Split Shot", hits = 1 },
        { id = 210, en = "Sniper Shot", hits = 1 },
        { id = 212, en = "Slug Shot", hits = 1 },
        { id = 213, en = "Blast Shot", hits = 1 },
        { id = 214, en = "Heavy Shot", hits = 1 },
        { id = 215, en = "Detonator", hits = 1 },
        { id = 216, en = "Coronach", hits = 1 },
        { id = 217, en = "Trueflight", hits = 1 },
        { id = 218, en = "Leaden Salute", hits = 1 },
        { id = 219, en = "Numbing Shot", hits = 1 },
        { id = 220, en = "Wildfire", hits = 1 },
        { id = 221, en = "Last Stand", hits = 1 },
        { id = 222, en = "Terminus", hits = 1 },
    } },

}

ws_hits.by_id = {}
for _, grp in pairs(ws_hits.groups) do
    for _, ws in ipairs(grp.skills) do ws_hits.by_id[ws.id] = ws end
end

return ws_hits
