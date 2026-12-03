_addon.name = 'SkillUp'
_addon.author = 'Aryden'
_addon.version = '0.0.4.0'
_addon.commands = {'skillup', 'su'}

packets = require('packets')
res = require 'resources'
texts = require('texts')
images = require('images')

-- Generic utilities and FFXI/Windower player-state helpers, extracted
-- out of this file since they carry no SkillUp-specific logic and could
-- be reused by any addon. Loaded here (not lazily, unlike
-- libs/spell_library.lua) since buffactive and other globals from
-- skillup_helpers.lua are referenced immediately below.
dofile(windower.addon_path..'libs/utils.lua')
dofile(windower.addon_path..'libs/skillup_helpers.lua')

-- Player-configurable options (spell whitelists, MP-WS threshold, etc.)
-- now live per-character at data/<character>/settings.lua, loaded via
-- load_user_settings() at 'load' time (see get_sets()) rather than
-- require()'d here -- require() resolves at parse time, before the
-- character name is known, so it can't build a per-character path.

-- Everything this addon prints to chat is also appended to
-- data/<character>/Saves/skillup_debug.log (the chat window can't be copied
-- out, the file can). The guard stops log_debug_line's own error messages from
-- recursing back into this wrapper.
do
    local real_add_to_chat = windower.add_to_chat
    local in_log = false
    windower.add_to_chat = function(mode, msg, ...)
        if not in_log then
            in_log = true
            pcall(function()
                local text = tostring(msg):gsub('\\cs%b()', ''):gsub('\\cr', ''):gsub('\30.', '')
                log_debug_line('chat: '..text)
            end)
            in_log = false
        end
        return real_add_to_chat(mode, msg, ...)
    end
end

-- Same for every command this addon sends to the game (/ma, /item, //cancel ...).
do
    local real_send_command = windower.send_command
    windower.send_command = function(cmd, ...)
        pcall(function() log_debug_line('send: '..tostring(cmd)) end)
        return real_send_command(cmd, ...)
    end
end

language = 'en'
skill_packet_log_count = 0
last_decide_and_act_time = nil

-- Blue Magic shield spells skill up via their linked job ability
-- (Convergence/Diffusion) rather than being cast directly. 
BLUE_SHIELD_SPELL_JA = {['Harden Shell']=737,['Pyric Bulwark']=741,['Carcharian Verve']=745}

-- Item IDs used for the "Use Skill Up Item" toggle. Also relocated
-- unchanged from the original file.
SKILL_UP_ITEM_IDS = T{5889,5890,5891,5892}

-- ============================================================
-- Menu (built into the Main tab of the always-on settings UI)
-- ============================================================

-- The 11 skill-up categories, as plain button data.
CATEGORY_BUTTON_DEFS = {
    {id='HEL', category='Healing',    label="Healing Magic"},
    {id='ENH', category='Enhancing',  label="Enhancing Magic"},
    {id='NIN', category='Ninjutsu',   label="Ninjutsu"},
    {id='SIN', category='Singing',    label="Singing"},
    {id='BLU', category='Blue',       label="Blue Magic"},
    {id='SMN', category='Summoning',  label="Summoning Magic"},
    {id='GEO', category='Geomancy',   label="Geomancy"},
    {id='ELE', category='Elemental',  label="Elemental Magic"},
    {id='DRK', category='Dark',       label="Dark Magic"},
    {id='DIV', category='Divine',     label="Divine Magic"},
    {id='ENF', category='Enfeebling', label="Enfeebling Magic"},
}

TOGGLE_BUTTON_DEFS = {
    {id='STARTQ',     label="Start",                     command='startqueue'},
    {id='STOP',       label="Stop Skillups",            command='skillstop'},
    {id='TESTMODE',   label="Test Mode (Ignore Cap)",   command='settestmode'},
}

-- Function: find_toggle_def
-- Description: Looks up a toggle-button definition (Start/Stop/Test
--   Mode) from TOGGLE_BUTTON_DEFS by its short ID.
-- Parameters:
--   id (string) - the toggle button's ID, e.g. 'STOP' or 'TESTMODE'
-- Returns: table or nil - the matching {id, label, command} def, or nil
--   if no toggle button has that ID
function find_toggle_def(id)
    for _, def in ipairs(TOGGLE_BUTTON_DEFS) do
        if def.id == id then return def end
    end
end

-- Function: main_menu_layout
-- Description: Builds the Main tab's left-column menu as an ordered
--   list: every skill-up category checkbox. (Start/Stop live in the panel
--   header; Test Mode is the //su testmode command.)
--   `false` entries are non-interactive divider rows.
-- Parameters: none
-- Returns: table (L{} list) - ordered list of button/category defs and
--   `false` divider markers, ready for rendering and click-hit-testing
function main_menu_layout()
    local layout = L{}
    for _, def in ipairs(CATEGORY_BUTTON_DEFS) do
        layout:append(def)
    end
    return layout
end

-- get_own_mob, get_player_status_string, get_pet_mob, pet_is_valid,
-- rebuild_buffactive, get_current_weather_element, has_item_name, and
-- trust_already_present all now live in libs/skillup_helpers.lua (loaded
-- below) -- reusable FFXI/Windower state readers, not SkillUp-specific
-- logic.
windower.register_event('gain buff', function(buff_id)
    local name = res.buffs[buff_id] and res.buffs[buff_id].english
    buffactive[buff_id] = true
    if name then buffactive[name] = true end
end)
windower.register_event('lose buff', function(buff_id)
    local name = res.buffs[buff_id] and res.buffs[buff_id].english
    buffactive[buff_id] = nil
    if name then buffactive[name] = nil end
end)

-- Function: get_sets
-- Description: The addon's main initialization routine, run once when
--   the 'load' event fires. Loads this character's settings, resets
--   the skill-up rotation state, initializes every toggle from saved
--   settings (falling back to sensible defaults for fields that didn't
--   exist in older settings.lua files), loads the spell library,
--   centers the settings panel on screen (or restores a saved
--   position), and builds the settings UI.
-- Parameters: none
-- Returns: none
function get_sets()
    load_user_settings()
    load_ui_prefs()
    skilluprun = false
    rotation_state = {skillup_table = {"Healing","Geomancy","Enhancing","Ninjutsu","Singing","Blue","Summoning","Elemental","Dark","Divine","Enfeebling"},skillup_type = 'None',skillup_spells = T{},skillup_target = T{},skillup_party_ok = T{},
        skillup_count=1,party_cycle_index=0,last_cast_target=nil,skillup_queue={},queue_index=0}
    local init_use_trust = (user_settings.use_trust ~= nil) and user_settings.use_trust or false
    local init_use_geo = (user_settings.use_geo ~= nil) and user_settings.use_geo or false
    local init_use_item = (user_settings.use_item ~= nil) and user_settings.use_item or false
    local init_use_mp_ws = (user_settings.use_mp_ws ~= nil) and user_settings.use_mp_ws or false
    local init_use_offensive = (user_settings.use_offensive ~= nil) and user_settings.use_offensive or false
    local init_require_engaged = (user_settings.require_engaged ~= nil) and user_settings.require_engaged or (user_settings.require_engaged == nil)
    local init_track_wind = (user_settings.track_wind_instrument ~= nil) and user_settings.track_wind_instrument or (user_settings.track_wind_instrument == nil)
    local init_track_string = (user_settings.track_string_instrument ~= nil) and user_settings.track_string_instrument or (user_settings.track_string_instrument == nil)
    local init_auto_refresh = (user_settings.auto_refresh == nil) or user_settings.auto_refresh   -- default ON (previous behavior)
    local init_auto_haste = (user_settings.auto_haste == nil) or user_settings.auto_haste         -- default ON (previous behavior)
    local init_use_sublimation = (user_settings.use_sublimation ~= nil) and user_settings.use_sublimation or false
    local init_use_convert = (user_settings.use_convert ~= nil) and user_settings.use_convert or false
    local init_use_toolbags = (user_settings.use_toolbags ~= nil) and user_settings.use_toolbags or false
    local init_periodic_ui_refresh = (user_settings.periodic_ui_refresh ~= nil) and user_settings.periodic_ui_refresh or false
    addon_state = {color={GEO=true,HEL=true,ENH=true,NIN=true,SIN=true,BLU=true,SMN=true,STOP=true,ELE=true,DRK=true,DIV=true,ENF=true,TESTMODE=true,STARTQ=true},
                queue_selected={},
                skill_ups={},total_skill_ups=0,skill={},use_trust=init_use_trust,use_item=init_use_item,use_geo=init_use_geo,use_mp_ws=init_use_mp_ws,use_offensive=init_use_offensive,require_engaged=init_require_engaged,track_wind_instrument=init_track_wind,track_string_instrument=init_track_string,use_sublimation=init_use_sublimation,use_convert=init_use_convert,auto_refresh=init_auto_refresh,auto_haste=init_auto_haste,use_toolbags=init_use_toolbags,periodic_ui_refresh=init_periodic_ui_refresh,test_mode=false,skipped_spells=T{},debug_action_msg=false,debug_action_capture=false,skill_ph_cache=0,skill_ph_last_update=0,last_missing_msg_time=0,resting_recovery_sent=false,last_trust_summon_time=nil}

    ensure_spell_library_loaded()
    init_settings_selection()
    settings_state.active_main = SETTINGS_MAIN_TABS[1]  -- "Main"

    local screen = windower.get_windower_settings()
    if screen then
        settings_origin_x = math.max(20, (screen.x_res - 750) / 2)
        settings_origin_y = math.max(20, (screen.y_res - 400) / 2)
    end

    pcall(dofile, windower.addon_path..'data/'..windower.ffxi.get_player().name..'/Saves/skillup_data.lua')

    create_settings_ui()
end
-- Function: file_unload
-- Description: Cleanup run when the addon is unloaded. Saves the panel
--   position to disk if that option is enabled, and destroys every
--   settings UI object.
-- Parameters: none
-- Returns: none
function file_unload()
    destroy_help_window()
    if user_settings.save_settings then
        file_write()
    end
    destroy_settings_ui()
end
windower.register_event('load', function()
    get_sets()
    rebuild_buffactive()
    log_debug_line('=== SkillUp '..tostring(_addon.version)..' loaded ===')
end)

windower.register_event('unload', function()
    file_unload()
end)

windower.register_event('addon command', function(...)
    local command = table.concat({...}, ' ')
    self_command(command)
end)

pending_cast = {
    active = false,
    cast_type = nil,   -- 'spell' | 'ja' | 'ws' | 'item'
    name = nil,
    target = nil,
    sent_time = nil,
    timeout = 8,        -- seconds after sent_time before the prerender safety net treats this cast as resolved
    saw_start = false,  -- category-8 'starts casting' seen for this cast (spells only, confirmed empirically)
}

-- Function: begin_pending_cast
-- Description: Records that an action was just sent to the server, so
--   the 'action' event handler can later match the server's response
--   back to what this addon actually did (as opposed to a manual cast
--   the player made themselves, which this addon never tracks).
-- Parameters:
--   cast_type (string) - one of 'spell', 'ja', 'ws', or 'item'
--   name (string) - the localized name of the spell/ability/item sent
--   target (string) - the target string sent with the action, e.g.
--     '<me>', '<t>', or '<p2>'
--   wait_time (number or nil) - the 'wait N;' delay the command was
--     queued with. The safety-net timeout has to cover that wait PLUS
--     the spell's own cast time, otherwise a long cast (songs are 8s
--     base) is declared finished while still casting: the next song
--     then gets queued early, the real completion is handled a second
--     time (skipping a rotation entry), and the early command is
--     rejected with "Unable to cast spells at this time".
-- Returns: none (mutates the global pending_cast table)
function begin_pending_cast(cast_type, name, target, wait_time)
    local cast_time = 0
    if cast_type == 'spell' then
        local spell_res = get_spell_by_name(name)
        cast_time = (spell_res and spell_res.cast_time) or 0
    end
    pending_cast.timeout = math.max(wait_time or 0, MIN_ACTION_DELAY) + cast_time + 8
    pending_cast.active = true
    pending_cast.cast_type = cast_type
    pending_cast.name = name
    pending_cast.target = target
    pending_cast.sent_time = os.clock()
    pending_cast.wait = wait_time or 0
    pending_cast.saw_start = false
end

-- Function: clear_pending_cast
-- Description: Resets pending_cast back to its empty/inactive state,
--   once its outcome (success, interruption, or timeout) has been
--   handled.
-- Parameters: none
-- Returns: none (mutates the global pending_cast table)
function clear_pending_cast()
    pending_cast.active = false
    pending_cast.cast_type = nil
    pending_cast.name = nil
    pending_cast.target = nil
    pending_cast.sent_time = nil
    pending_cast.saw_start = false
    pending_cast.retry_same = nil
end

-- Function: dump_action_event
-- Description: Debug helper that logs the full contents of a Windower
--   'action' event (actor, category, targets, and each target's
--   individual action messages/params) to skillup_debug.log, in enough
--   detail to read off the real category and message IDs this
--   particular server uses for cast success/interruption.
-- Parameters:
--   act (table) - the raw 'action' event table Windower passed in
-- Returns: none (writes to the debug log file)
function dump_action_event(act)
    log_debug_line('=== action event ===')
    log_debug_line('actor_id='..tostring(act.actor_id)..' category='..tostring(act.category)..' param='..tostring(act.param))
    log_debug_line('pending_cast: active='..tostring(pending_cast.active)..' type='..tostring(pending_cast.cast_type)..' name='..tostring(pending_cast.name))
    for ti, t in ipairs(act.targets or {}) do
        log_debug_line('  target['..ti..'] id='..tostring(t.id))
        for ai, a in ipairs(t.actions or {}) do
            log_debug_line('    action['..ai..'] message='..tostring(a.message)..' param='..tostring(a.param)..
                ' add_effect_message='..tostring(a.add_effect_message)..' has_add_effect='..tostring(a.has_add_effect))
        end
    end
end

-- Function: post_cast_delay
-- Description: Seconds to wait before the next action after a cast ends.
--   Songs (Singing-skill spells, which is how both the string and wind
--   instrument skills are trained) need a longer gap -- the client was
--   answering the next song with "Unable to cast spells at this time".
--   Every other kind of magic keeps the normal 3.0s.
-- Parameters:
--   spell_name (string or nil) - name of the spell that just finished
-- Returns: number - delay in seconds
SINGING_SKILL_ID = 40
SINGING_POST_CAST_DELAY = 4.0
-- Delay after a successful Release before the next summon is sent.
RELEASE_POST_DELAY = 1.5
function post_cast_delay(spell_name)
    local spell_res = spell_name and get_spell_by_name(spell_name)
    if spell_res and spell_res.skill == SINGING_SKILL_ID then
        return SINGING_POST_CAST_DELAY
    end
    return 3.0
end

-- Function: handle_cast_success
-- Description: Called when the 'action' event confirms a tracked spell
--   resolved successfully (category 4 following category 8). Handles
--   several special cases (pet-capped-skill upkeep, category fully
--   capped, Summoning Pact follow-up, Avatar's Favor/Elemental Siphon
--   follow-up) before falling through to the normal case: advance the
--   rotation to the next spell and re-run the full decision pipeline.
--   Advancing here (rather than just recasting the same spell) is what
--   actually moves the rotation forward -- without it, the same spell
--   would repeat forever.
-- Parameters: none (reads/clears the global pending_cast state)
-- Returns: none
function handle_cast_success()
    local was_name = pending_cast.name
    local was_type = pending_cast.cast_type
    local was_retry = pending_cast.retry_same
    clear_pending_cast()
    local ok, err = pcall(function()
        if not skilluprun then return end
        if was_retry then
            -- A toolbag was just opened: the tool is in inventory now, so run the
            -- decision again for the same spell (short pause for the bag update).
            decide_and_act(1.0)
            return
        end
        if pet_is_valid() and check_skill_cap() then
            if get_pet_mob() and get_pet_mob().name == "Luopan" then
                cast_ja(345, 1.0)
            else
                cast_ja(90, 1.0)
            end
            return
        end
        if check_skill_cap() then
            shutdown_logoff()
            return
        end
        local spell_res = was_type == 'spell' and get_spell_by_name(was_name)
        if spell_res and spell_res.type == "SummonerPact" then
            local spell_element = (type(spell_res.element)=='number' and res.elements[spell_res.element] and res.elements[spell_res.element][language] or spell_res.element)
            if was_name:contains('Spirit') and spell_element == get_current_weather_element() then
                cast_ja(232, 4.0)
            elseif not was_name:contains('Spirit') then
                cast_ja(250, 4.0)
            else
                cast_ja(90, 3.0)
            end
            return
        end
        if was_name == "Avatar's Favor" or was_name == "Elemental Siphon" then
            cast_ja(90, 1.0)
            return
        end
        advance_skillup_count()
        local after = (was_name == 'Release' and RELEASE_POST_DELAY or post_cast_delay(was_name))
        if rotation_state.skillup_type == 'Ninjutsu' then
            -- Ninjutsu decisions depend on state that updates a moment AFTER the cast
            -- (the new Copy Image buff, the consumed tool in inventory). Deciding right
            -- away saw the old state, so decide once it has settled instead of just
            -- queueing the next command with a wait in front of it.
            coroutine.schedule(function()
                local ok2, err2 = pcall(decide_and_act, 0.2)
                if not ok2 then log_debug_line('decide_and_act error: '..tostring(err2)) end
            end, after)
        else
            decide_and_act(after)
        end
    end)
    if not ok then
        windower.add_to_chat(167, 'SkillUp: error handling a successful cast ('..tostring(err)..') -- recovering instead of stalling.')
        log_debug_line('handle_cast_success error: '..tostring(err))
        if skilluprun then
            decide_and_act(3.0)
        end
    end
end

-- Function: handle_cast_interrupted
-- Description: Called when the 'action' event shows a tracked spell was
--   interrupted (two consecutive category-8 events). Checks the skill
--   cap first, then decides whether to skip the current spell (target
--   died or is no longer valid) or re-run the full decision pipeline
--   for a fresh attempt -- re-running the pipeline (rather than blindly
--   retrying the exact same spell) is what lets an interrupted-for-
--   insufficient-MP cast trigger the auto-heal fallback on retry.
-- Parameters: none (reads/clears the global pending_cast state)
-- Returns: none
function handle_cast_interrupted()
    local was_name = pending_cast.name
    clear_pending_cast()
    local ok, err = pcall(function()
        if not skilluprun then return end
        if check_skill_cap() then
            shutdown_logoff()
            return
        end
        if was_name == "Release" then
            cast_ja(90, 0.5)
            return
        elseif skillup_cast_target(was_name) == '<t>' and not offensive_spell_castable() then
            -- Needed a target we no longer have (died mid-cast, offensive
            -- toggle turned off mid-run) -- don't retry it, advance instead.
            advance_and_cast_skillup_spell(3.0)
            return
        elseif party_index_of_target(rotation_state.last_cast_target) and not is_party_member_targetable(party_index_of_target(rotation_state.last_cast_target)) then
            advance_and_cast_skillup_spell(3.0)
            return
        else
            -- Re-run the full decision pipeline instead of blindly retrying
            -- the same spell verbatim. This matters most for MP: GearSwap's
            -- precast() automatically re-ran before every cast attempt,
            -- including retries, so a spell interrupted for insufficient MP
            -- always got another chance to trigger the auto-heal fallback.
            -- Going straight back to cast_named_skillup_spell here skipped
            -- that check entirely, which is why auto-heal stopped happening.
            decide_and_act(post_cast_delay(was_name))
            return
        end
    end)
    if not ok then
        windower.add_to_chat(167, 'SkillUp: error handling an interrupted cast ('..tostring(err)..') -- recovering instead of stalling.')
        log_debug_line('handle_cast_interrupted error: '..tostring(err))
        if skilluprun then
            decide_and_act(3.0)
        end
    end
end

windower.register_event('action', function(act)
    local me = windower.ffxi.get_player()
    if not me or act.actor_id ~= me.id then return end
    if addon_state.debug_action_capture then
        windower.add_to_chat(167, 'actioncapture: action event fired, category='..tostring(act.category)..' -- logging to Saves/skillup_debug.log')
        dump_action_event(act)
    end
    if pending_cast.active then
        log_debug_line('action: category='..tostring(act.category)..' param='..tostring(act.param)..' | pending '..tostring(pending_cast.cast_type)..' '..tostring(pending_cast.name))
    end
    if not pending_cast.active or not skilluprun then return end
    if pending_cast.cast_type == 'ws' then
        -- Confirmed via actioncapture: category=3 with message=225 is
        -- the weapon skill's actual damage resolution. Without this,
        -- a pending 'ws' cast was only ever cleared by the 8-second
        -- safety-net timeout in prerender, even when the weapon skill
        -- itself resolved in a couple of seconds -- blocking the whole
        -- decision loop for the rest of that timeout on every single
        -- MP Regain WS use.
        if act.category == 3 then
            handle_cast_success()
        end
        return
    end
    if pending_cast.cast_type == 'ja' then
        -- Job ability resolution (category 6, param = ability id). Without
        -- this a pending 'ja' was only cleared by the 8+ second safety-net
        -- timeout, which is what made the rotation sit idle after every
        -- Release / Avatar's Favor / Elemental Siphon.
        local ja = act.category == 6 and res.job_abilities[act.param]
        -- Release is resolved by the prerender pet-gone check instead: its
        -- event arrives while the pet is still valid, so deciding here would
        -- see a live pet.
        if ja and ja[language] == pending_cast.name and pending_cast.name ~= 'Release' then
            handle_cast_success()
        end
        return
    end
    if pending_cast.cast_type == 'item' and pending_cast.retry_same then
        -- Category 5 = item use finished (toolbag opened).
        if act.category == 5 then handle_cast_success() end
        return
    end
    if pending_cast.cast_type ~= 'spell' then
        return
    end
    if act.category == 8 then
        if not pending_cast.saw_start then
            pending_cast.saw_start = true
            return
        end
        handle_cast_interrupted()
        return
    elseif act.category == 4 then
        handle_cast_success()
        return
    end
end)

-- Function: spell_allowed_by_user_list
-- Description: Checks whether a spell resource table passes the
--   relevant user whitelist. Enemy-targeted (offensive) spells check
--   against user_settings.user_spells.Offensive, which applies across
--   every category and is opt-in (an empty list allows nothing, even
--   with the offensive-spells toggle on). Self/party-targeted spells
--   check against the current category's own whitelist, where an empty
--   list means "allow anything" instead.
-- Parameters:
--   v (table) - a res.spells entry (or equivalent) with .targets and
--     .name fields
-- Returns: boolean - true if this spell passes the relevant whitelist
function spell_allowed_by_user_list(v)
    local is_offensive = not v.targets:contains('Self')
    if is_offensive then
        -- The Settings menu files enemy-targeted spells (e.g. the
        -- Singing > Offensive page) under that category's own list, NOT
        -- under user_spells.Offensive, so a checked offensive song was
        -- never allowed. Accept either list; still opt-in (an empty
        -- result allows nothing).
        local offensive_list = user_settings.user_spells.Offensive
        local category_list = user_settings.user_spells[rotation_state.skillup_type]
        return (offensive_list ~= nil and offensive_list:contains(v.name))
            or (category_list ~= nil and category_list:contains(v.name))
    end
    local list = user_settings.user_spells[rotation_state.skillup_type]
    return #list == 0 or list:contains(v.name)
end

-- Function: register_skillup_spell
-- Description: Adds a spell to the active rotation (rotation_state.skillup_spells)
--   and records its default target string and whether it can be cast on
--   party members, based on the spell's own targets field.
-- Parameters:
--   v (table) - a res.spells entry with .targets and a localized name
--     field (v[language])
-- Returns: none (mutates rotation_state.skillup_spells/skillup_target/
--   skillup_party_ok)
function register_skillup_spell(v)
    local name = v[language]
    rotation_state.skillup_spells:append(name)
    rotation_state.skillup_target[name] = v.targets:contains('Self') and '<me>' or '<t>'
    rotation_state.skillup_party_ok[name] = v.targets:contains('Party')
end
-- Function: self_command
-- Description: The addon's central command dispatcher, called for
--   every //skillup/su command. Splits multi-word commands (e.g.
--   "start Healing", "setthreshold 50") into a table when needed, then
--   handles category starting/queue building, every toggle (Trust,
--   Geo, Item, MP Regain WS, Offensive, Engaged, instrument tracking,
--   toolbags, test mode, periodic UI refresh, show/hide), and every
--   debug command (mpwsdebug, partydebug, skilldebug, actionmsgdebug,
--   actioncapture). Finishes by marking settings as unsaved if the
--   command changed something save_settings_file() persists, then
--   refreshes the display.
-- Parameters:
--   command (string) - the raw command string, e.g. "start Healing",
--     "skillstop", or "setthreshold 50"
-- Returns: none
-- Function: explain_unregistered_spells
-- Description: For every spell on the current category's saved whitelist that did
--   not end up in the rotation, writes the reason to skillup_debug.log: not in the
--   game data, not learned, not valid for the job/level (with the numbers), or
--   filtered by the whitelist/offensive rules. Log file only -- no chat output.
function explain_unregistered_spells()
    local cat = rotation_state.skillup_type
    local registered = {}
    for _, n in ipairs(rotation_state.skillup_spells) do registered[n] = true end
    local me = windower.ffxi.get_player()
    local have = windower.ffxi.get_spells()
    local list = (user_settings.user_spells and user_settings.user_spells[cat]) or {}
    log_debug_line('rotation for '..cat..': whitelist = '..table.concat(list, ', ')..' | in rotation = '..(#rotation_state.skillup_spells > 0 and table.concat(rotation_state.skillup_spells, ', ') or '(none)'))
    for _, n in ipairs(list) do
        if not registered[n] then
            local r = get_spell_by_name(n)
            local why
            if not r then
                why = 'not found in game resources'
            elseif not have[r.id] then
                why = 'spell not learned (id '..tostring(r.id)..')'
            elseif not spell_valid(r) then
                local lv = r.levels or {}
                why = 'not valid for current job/level: spell levels main-job-slot='..tostring(lv[me.main_job_id])
                    ..' sub-job-slot='..tostring(lv[me.sub_job_id])..' | you: main_job_id='..tostring(me.main_job_id)
                    ..' lv'..tostring(me.main_job_level)..', sub_job_id='..tostring(me.sub_job_id)
                    ..' | targets Self='..tostring(r.targets and r.targets:contains('Self'))..' Enemy='..tostring(r.targets and r.targets:contains('Enemy'))
                    ..' use_offensive='..tostring(addon_state.use_offensive)
            else
                why = 'valid and learned, but rejected by the whitelist rules'
            end
            log_debug_line('  not in rotation: '..n..' -- '..why)
        end
    end
end

function self_command(command)
    local commandArgs = command
    if #commandArgs:split(' ') >= 2 then
        commandArgs = T(commandArgs:split(' '))
    end
    if type(commandArgs) == 'table' and commandArgs[1] == 'start' then
        for i,v in ipairs(rotation_state.skillup_table) do
            if v:lower() == commandArgs[2]:lower() then
                rotation_state.skillup_type = v
                skilluprun = true
                if #rotation_state.skillup_spells > 0 then
                    rotation_state.skillup_spells:clear()
                end
                rotation_state.skillup_target = T{}
                rotation_state.skillup_party_ok = T{}
                rotation_state.party_cycle_index = 0
                rotation_state.skillup_count = 1
                local skill_id = {["Divine"]=32,["Healing"]=33,["Enhancing"]=34,["Enfeebling"]=35,["Elemental"]=36,["Dark"]=37,["Summoning"]=38,["Ninjutsu"]=39,["Singing"]=40,["Blue"]=43,["Geomancy"]=44}
                local spells_have = windower.ffxi.get_spells()
                local missing_spells = T{}
                for i,v in pairs(res.spells) do
                    if v.skill == skill_id[rotation_state.skillup_type] and spell_valid(v) and spell_allowed_by_user_list(v) then
                        if spells_have[v.id] then
                            register_skillup_spell(v)
                        else
                            missing_spells:append(v[language])
                        end
                    end
                end
                -- Log (file only) why any whitelisted spell did not make it into the rotation.
                pcall(explain_unregistered_spells)
                if not (#rotation_state.skillup_spells > 0) then
                    if os.clock() - (addon_state.last_missing_msg_time or 0) > 2 then
                        addon_state.last_missing_msg_time = os.clock()
                        if #missing_spells > 0 then
                            windower.add_to_chat(123, "You do not have the following "..rotation_state.skillup_type.." spell(s): "..missing_spells:concat(', '))
                        end
                        if #user_settings.user_spells[rotation_state.skillup_type] == 0 then
                            windower.add_to_chat(123, "Note: your "..rotation_state.skillup_type.." whitelist (user_spells."..rotation_state.skillup_type..") is empty.")
                        end
                        if #user_settings.user_spells.Offensive == 0 and not addon_state.use_offensive then
                            windower.add_to_chat(123, "Note: 'Use Offensive Spells' is off, so enemy-targeted spells checked on the Offensive page are skipped.")
                        end
                        if #missing_spells == 0 then
                            windower.add_to_chat(123,"Current Job Can Not Use Spells From "..rotation_state.skillup_type)
                        end
                    end
                    skilluprun = false
                    return
                end
                su_note('starting '..rotation_state.skillup_type..' with '..#rotation_state.skillup_spells..' spell(s): '..table.concat(rotation_state.skillup_spells, ', '))
                decide_and_act()
            end
        end
    end
    if type(commandArgs) == 'table' and commandArgs[1] == 'setthreshold' then
        local n = tonumber(commandArgs[2])
        if n then
            user_settings.mp_ws_threshold = math.floor(n)
            windower.add_to_chat(123, 'MP Regain WS threshold set to '..tostring(user_settings.mp_ws_threshold))
        end
    end
    if command == "skillstop" then
        skilluprun = false
    elseif command == 'settrust' then
        addon_state.use_trust = not addon_state.use_trust
    elseif command == 'setitem' then
        addon_state.use_item = not addon_state.use_item
    elseif command == 'setgeo' then
        addon_state.use_geo = not addon_state.use_geo
    elseif command == 'setmpws' then
        addon_state.use_mp_ws = not addon_state.use_mp_ws
    elseif command == 'setoffensive' then
        addon_state.use_offensive = not addon_state.use_offensive
    elseif command == 'setsublimation' then
        addon_state.use_sublimation = not addon_state.use_sublimation
    elseif command == 'setconvert' then
        addon_state.use_convert = not addon_state.use_convert
    elseif command == 'setautorefresh' then
        addon_state.auto_refresh = not addon_state.auto_refresh
    elseif command == 'setautohaste' then
        addon_state.auto_haste = not addon_state.auto_haste
    elseif command == 'setengaged' then
        addon_state.require_engaged = not addon_state.require_engaged
    elseif command == 'settrackwind' then
        addon_state.track_wind_instrument = not addon_state.track_wind_instrument
    elseif command == 'settrackstring' then
        addon_state.track_string_instrument = not addon_state.track_string_instrument
    elseif command == 'settoolbags' then
        addon_state.use_toolbags = not addon_state.use_toolbags
    elseif command == 'settestmode' or command == 'testmode' then
        addon_state.test_mode = not addon_state.test_mode
        windower.add_to_chat(123, 'Test mode (ignore skill cap): '..tostring(addon_state.test_mode))
        -- If skillup already auto-stopped from hitting the cap, turning
        -- test mode on wouldn't otherwise do anything visible until the
        -- category was manually restarted -- resume it automatically.
        if addon_state.test_mode and not skilluprun and rotation_state.skillup_type ~= 'None' then
            self_command('start '..rotation_state.skillup_type)
        end
    elseif command == 'startqueue' then
        start_or_resume_queue()
    elseif command == 'diag' then
        skillup_diag()
    elseif command == 'zfix' then
        addon_state.periodic_ui_refresh = not addon_state.periodic_ui_refresh
        if addon_state.periodic_ui_refresh then
            windower.add_to_chat(123, 'Periodic UI refresh ON -- the panel will rebuild itself every '..UI_REFRESH_INTERVAL..'s to reclaim top render priority if another addon draws over it (Windower has no real z-index control). This causes a brief visible flash each time.')
            last_ui_refresh_time = os.clock()
        else
            windower.add_to_chat(123, 'Periodic UI refresh OFF.')
        end
    elseif type(command) == 'string' and command:lower():match('^rows') then
        local v = tonumber(command:match('^%S+%s+(%S+)'))
        if not v then
            windower.add_to_chat(123, 'Visible rows is '..UI_ROWS..'. Usage: //su rows <'..UI_ROWS_MIN..'-'..UI_ROWS_MAX..'>')
        else
            UI_ROWS = math.floor(math.min(UI_ROWS_MAX, math.max(UI_ROWS_MIN, v)))
            settings_state.scroll_row = 0
            save_ui_prefs()
            rebuild_settings_grid()
            windower.add_to_chat(123, 'Visible rows set to '..UI_ROWS)
        end
    elseif command == 'compact' then
        UI_COMPACT = not UI_COMPACT
        settings_state.scroll_row = 0
        save_ui_prefs()
        rebuild_settings_grid()
        windower.add_to_chat(123, 'Compact rows: '..tostring(UI_COMPACT))
    elseif command == 'show' then
        show_settings_panel()
    elseif command == 'hide' then
        hide_settings_panel()
    elseif command == 'mpwsdebug' then
        log_debug_line('=== mpwsdebug ===')
        local line1 = 'use_mp_ws: '..tostring(addon_state.use_mp_ws)
        local line2 = 'windower.ffxi.get_player().vitals.mpp: '..tostring(windower.ffxi.get_player().vitals.mpp)..' (threshold='..tostring(user_settings.mp_ws_threshold)..')'
        local line3 = 'has_valid_enemy_target: '..tostring(has_valid_enemy_target())..' (status='..tostring(get_player_status_string())..', target.valid_target='..tostring(windower.ffxi.get_mob_by_target('t') and windower.ffxi.get_mob_by_target('t').valid_target)..')'
        local line4 = 'windower.ffxi.get_player().vitals.tp: '..tostring(windower.ffxi.get_player().vitals.tp)..' (need >= 1000)'
        local line5 = 'main_weapon_skill_type: '..tostring(main_weapon_skill_type())..' | Dagger='..tostring(get_skill_id_by_name('Dagger'))..' Club='..tostring(get_skill_id_by_name('Club'))..' Staff='..tostring(get_skill_id_by_name('Staff'))
        windower.add_to_chat(123, line1)
        windower.add_to_chat(123, line2)
        windower.add_to_chat(123, line3)
        windower.add_to_chat(123, line4)
        windower.add_to_chat(123, line5)
        log_debug_line(line1)
        log_debug_line(line2)
        log_debug_line(line3)
        log_debug_line(line4)
        log_debug_line(line5)
        for _, candidate in ipairs(mp_regain_ws_candidates()) do
            local line = 'weapon_skill_available('..candidate.name..'): '..tostring(weapon_skill_available(candidate.name))..' (target='..candidate.target..', requires_enemy='..tostring(candidate.requires_enemy)..')'
            windower.add_to_chat(123, line)
            log_debug_line(line)
        end
        local ready_name, ready_target = get_ready_mp_ws()
        local line6 = 'get_ready_mp_ws(): '..tostring(ready_name)..' '..tostring(ready_target)
        windower.add_to_chat(123, line6)
        log_debug_line(line6)
        windower.add_to_chat(123, 'mpwsdebug also logged to Saves/skillup_debug.log')
    elseif command == 'pendingdebug' then
        local elapsed = pending_cast.sent_time and (os.clock() - pending_cast.sent_time) or nil
        local decide_elapsed = last_decide_and_act_time and (os.clock() - last_decide_and_act_time) or nil
        local line1 = 'skilluprun: '..tostring(skilluprun)
        local line2 = 'pending_cast: active='..tostring(pending_cast.active)..' cast_type='..tostring(pending_cast.cast_type)..
            ' name='..tostring(pending_cast.name)..' target='..tostring(pending_cast.target)
        local line3 = 'pending_cast.saw_start='..tostring(pending_cast.saw_start)..' elapsed_since_sent='..tostring(elapsed)..
            ' (8s timeout clears any type once active)'
        local line4 = 'seconds since decide_and_act last ran: '..tostring(decide_elapsed)..
            ' (if this keeps growing across repeated checks, decide_and_act has stopped being called at all)'
        windower.add_to_chat(123, line1)
        windower.add_to_chat(123, line2)
        windower.add_to_chat(123, line3)
        windower.add_to_chat(123, line4)
        log_debug_line('=== pendingdebug ===')
        log_debug_line(line1)
        log_debug_line(line2)
        log_debug_line(line3)
        log_debug_line(line4)
        windower.add_to_chat(123, 'pendingdebug also logged to Saves/skillup_debug.log')
    elseif command == 'trustdebug' then
        local usable = spell_usable(res.spells[931])
        local known = windower.ffxi.get_spells()[931]
        local recast = windower.ffxi.get_spell_recasts()[res.spells[931].recast_id]
        local present = trust_already_present("Moogle")
        local status = get_player_status_string()
        local upcoming = rotation_state.skillup_spells[rotation_state.skillup_count]
        local grace_elapsed = addon_state.last_trust_summon_time and (os.clock() - addon_state.last_trust_summon_time) or nil
        windower.add_to_chat(123, 'use_trust: '..tostring(addon_state.use_trust))
        windower.add_to_chat(123, 'spell_usable(Moogle): '..tostring(usable)..' (known='..tostring(known)..', recast='..tostring(recast)..')')
        windower.add_to_chat(123, 'upcoming: '..tostring(upcoming)..' (skips Trust check if =="Moogle")')
        windower.add_to_chat(123, 'trust_already_present("Moogle"): '..tostring(present))
        windower.add_to_chat(123, 'player status: '..tostring(status)..' (skips Trust check if =="Engaged")')
        windower.add_to_chat(123, 'last_trust_summon_time: '..tostring(addon_state.last_trust_summon_time)..' (elapsed='..tostring(grace_elapsed)..', grace window is 5s)')
        windower.add_to_chat(123, 'would summon now: '..tostring(addon_state.use_trust and usable and upcoming ~= "Moogle" and not present and status ~= 'Engaged' and (not grace_elapsed or grace_elapsed > 5)))
    elseif command == 'partydebug' then
        log_debug_line('=== partydebug ===')
        local pt = windower.ffxi.get_party()
        log_debug_line('windower.ffxi.get_party() exists: '..tostring(pt ~= nil))
        for i = 1, 5 do
            local member = pt and pt['p'..i]
            if member then
                local mob = member.mob
                log_debug_line('p'..i..': name='..tostring(member.name)..' party_hp='..tostring(member.hp)..
                    ' | mob_present='..tostring(mob ~= nil)..' mob_hpp='..tostring(mob and mob.hpp)..' mob_valid_target='..tostring(mob and mob.valid_target)..
                    ' | targetable='..tostring(is_party_member_targetable(i)))
            else
                log_debug_line('p'..i..': (empty slot)')
            end
        end
        local live = get_live_party_targets()
        log_debug_line('get_live_party_targets(): '..tostring(#live)..' found: '..table.concat(live, ', '))
        log_debug_line('party_cycle_index: '..tostring(rotation_state.party_cycle_index))
        local cur_name = rotation_state.skillup_spells[rotation_state.skillup_count]
        log_debug_line('current spell: '..tostring(cur_name)..' | party_ok='..tostring(rotation_state.skillup_party_ok[cur_name])..' | base_target='..tostring(rotation_state.skillup_target[cur_name]))
        log_debug_line('skillup_cast_target(current): '..tostring(skillup_cast_target(cur_name)))
        windower.add_to_chat(123, 'Party debug logged to Saves/skillup_debug.log')
    elseif command == 'skilldebug' then
        log_debug_line('=== skilldebug ===')
        log_debug_line('addon_state.skill is nil: '..tostring(addon_state.skill == nil))
        if addon_state.skill then
            local keys = {}
            for k, v in pairs(addon_state.skill) do
                table.insert(keys, tostring(k)..' = '..tostring(v))
            end
            table.sort(keys)
            for _, line in ipairs(keys) do
                log_debug_line(line)
            end
        end
        log_debug_line('current category: '..tostring(rotation_state.skillup_type))
        local expected_key = tostring(rotation_state.skillup_type)..' Magic Level'
        log_debug_line('key this addon looks up: "'..expected_key..'" -> '..tostring(addon_state.skill and addon_state.skill[expected_key]))
        windower.add_to_chat(123, 'Skill packet dumped to Saves/skillup_debug.log -- compare the field list there against what this addon looks up.')
    elseif command == 'actionmsgdebug' then
        addon_state.debug_action_msg = not addon_state.debug_action_msg
        windower.add_to_chat(123, 'Action message debug: '..tostring(addon_state.debug_action_msg)..'. Logging to Saves/skillup_debug.log -- skill up a spell now, then check that file.')
    elseif command == 'actioncapture' then
        addon_state.debug_action_capture = not addon_state.debug_action_capture
        windower.add_to_chat(123, 'Action event capture: '..tostring(addon_state.debug_action_capture)..'. Logging to Saves/skillup_debug.log -- start a skill-up category, let it cast once (or interrupt one, e.g. by moving), then check that file.')
    end
    local base_command = (type(commandArgs) == 'table' and commandArgs[1]) or command
    if SETTINGS_DIRTYING_COMMANDS:contains(base_command) then
        settings_state.unsaved_changes = true
        refresh_unsaved_indicator()
    end
    updatedisplay()
end
-- Function: spell_usable
-- Description: Checks whether a spell is currently castable: known
--   (the player actually has it) and off recast.
-- Parameters:
--   spell (table) - a res.spells entry with .id and .recast_id
-- Returns: boolean or nil - true if usable, nil/falsy otherwise
function spell_usable(spell)
    if windower.ffxi.get_spells()[spell.id] and windower.ffxi.get_spell_recasts()[spell.recast_id] == 0 then
        return true
    end
end
-- has_rdm_sub, has_haste_sub now live in libs/skillup_helpers.lua

-- Function: get_spell_by_name
-- Description: Looks up a spell's full resource table by its English
--   name, scanning res.spells.
-- Parameters:
--   name (string) - the spell's English name, e.g. "Cure II"
-- Returns: table or nil - the matching res.spells entry, or nil if no
--   spell has that name
function get_spell_by_name(name)
    for id,v in pairs(res.spells) do
        if v.en == name then
            return v
        end
    end
end

-- Function: get_skill_id_by_name
-- Description: Looks up a combat/magic skill's numeric resource ID by
--   its English name, scanning res.skills.
-- Parameters:
--   name (string) - the skill's English name, e.g. "Dagger"
-- Returns: number or nil - the matching skill ID, or nil if not found
function get_skill_id_by_name(name)
    for id,v in pairs(res.skills) do
        if v.en == name then
            return id
        end
    end
end

-- Function: main_weapon_skill_type
-- Description: Gets the combat skill (Dagger, Club, Staff, etc.) of
--   whatever weapon is currently equipped in the main hand.
-- Parameters: none
-- Returns: number or nil - the equipped main weapon's skill ID, or nil
--   if nothing is equipped or item data isn't available
function main_weapon_skill_type()
    local equipment = windower.ffxi.get_items().equipment
    local main_index = equipment.main
    if not main_index or main_index == 0 then return nil end
    local item = windower.ffxi.get_items(equipment.main_bag or 0, main_index)
    if not item or item.id == 0 then return nil end
    local item_res = res.items[item.id]
    return item_res and item_res.skill
end

-- Function: weapon_skill_available
-- Description: Checks whether a named weapon skill is currently usable
--   with the equipped weapon (correct weapon type, sufficient combat
--   skill/level, job has it unlocked).
-- Parameters:
--   name (string) - the weapon skill's English name, e.g. "Energy Drain"
-- Returns: boolean - true if that weapon skill is currently available
function weapon_skill_available(name)
    local ws_list = windower.ffxi.get_abilities().weapon_skills
    if not ws_list then return false end
    for id,v in pairs(res.weapon_skills) do
        if v.en == name then
            for i,available_id in pairs(ws_list) do
                if available_id == id then
                    return true
                end
            end
        end
    end
    return false
end

-- Function: use_weapon_skill
-- Description: Fires a weapon skill at a target, provided there's
--   enough TP (1000+). Tracks it as a pending 'ws' cast so its outcome
--   can be matched back by the 'action' event handler.
-- Parameters:
--   name (string) - the weapon skill's English name to use
--   target (string or nil) - the target string, e.g. '<t>'; defaults to
--     '<t>' if not given
-- Returns: none
function use_weapon_skill(name, target)
    if windower.ffxi.get_player().vitals.tp < 1000 then
        return
    end
    rotation_state.skillup_target[name] = target or '<t>'
    begin_pending_cast('ws', name, target or '<t>')
    windower.send_command(action_prefix()..' /ws "'..name..'" '..(target or '<t>'))
end

-- Function: mp_regain_ws_candidates
-- Description: Lists the MP-restoring weapon skills available for
--   whatever weapon type is currently equipped, in priority order
--   (e.g. Dagger prefers Energy Drain, falling back to Energy Steal).
--   Each entry records its own correct target and whether it actually
--   needs a valid enemy target -- confirmed via bg-wiki: Starlight and
--   Moonlight are explicitly self-targeted ("/ws "Starlight" <me>")
--   and restore MP directly rather than by dealing damage, so unlike
--   Energy Drain/Steal, Mystic Boon, and Spirit Taker (which drain MP
--   by damaging a target), they need no enemy at all and can be used
--   even unclaimed. Sending the wrong target for a given WS (e.g.
--   <t> for a self-targeted one) gets rejected by the server with
--   "You cannot attack that target."
-- Parameters: none
-- Returns: table - an ordered list of {name, target, requires_enemy}
--   entries to try, or an empty table if the equipped weapon type has
--   none
function mp_regain_ws_candidates()
    local skill_type = main_weapon_skill_type()
    if skill_type == get_skill_id_by_name('Dagger') then
        return {
            {name='Energy Drain', target='<t>', requires_enemy=true},
            {name='Energy Steal', target='<t>', requires_enemy=true},
        }
    elseif skill_type == get_skill_id_by_name('Club') then
        return {
            {name='Mystic Boon', target='<t>', requires_enemy=true},
            {name='Starlight', target='<me>', requires_enemy=false},
            {name='Moonlight', target='<me>', requires_enemy=false},
        }
    elseif skill_type == get_skill_id_by_name('Staff') then
        return {
            {name='Spirit Taker', target='<t>', requires_enemy=true},
        }
    end
    return {}
end

-- Whether the player has the job ability (by resource id) available right
-- now: the job/level has unlocked it AND its recast is 0.
function job_ability_ready(id)
    local abil = windower.ffxi.get_abilities()
    if not abil or not abil.job_abilities then return false end
    local known = false
    for _, ja_id in pairs(abil.job_abilities) do
        if ja_id == id then known = true break end
    end
    if not known then return false end
    local ja = res.job_abilities[id]
    local recast = ja and windower.ffxi.get_ability_recasts()[ja.recast_id]
    return recast ~= nil and recast == 0
end

-- Sublimation / Convert (MP recovery job abilities), each behind its own
-- Globals toggle. Returns the job ability resource id to use right now, or nil.
--   Sublimation (233): start charging whenever it is ready and not already
--     active; once "Sublimation: Complete" and MP% is at/below the MP
--     threshold (the same threshold the MP Regain WS uses), use it again to
--     release the stored MP.
--   Convert (83): swaps HP and MP, so only when MP% is at/below the
--     threshold, HP% is at least 70, and current HP is well above current MP.
function get_ready_mp_ja()
    local vitals = windower.ffxi.get_player().vitals
    local threshold = user_settings.mp_ws_threshold or 50
    if addon_state.use_sublimation and job_ability_ready(233) then
        if buffactive['Sublimation: Complete'] then
            if vitals.mpp <= threshold then return 233 end
        elseif not buffactive['Sublimation: Activated'] then
            return 233
        end
    end
    if addon_state.use_convert and vitals.mpp <= threshold and vitals.hpp >= 70
        and vitals.hp > vitals.mp * 1.5 and job_ability_ready(83) then
        return 83
    end
    return nil
end

-- Function: get_ready_mp_ws
-- Description: Decides whether an MP-regain weapon skill should fire
--   right now: the "Use MP Regain WS" toggle must be on, current MP%
--   must be at or below the configured threshold, TP must be at least
--   1000, and at least one candidate weapon skill for the equipped
--   weapon must actually be available -- a valid enemy target is only
--   required for candidates that actually need one (see
--   mp_regain_ws_candidates), not universally.
-- Parameters: none
-- Returns: name (string or nil), target (string or nil) - the English
--   name and correct target string of the weapon skill to use, or nil
--   for both if none of the conditions are met
function get_ready_mp_ws()
    if not addon_state.use_mp_ws then return nil, nil end
    if windower.ffxi.get_player().vitals.mpp > user_settings.mp_ws_threshold then return nil, nil end
    if windower.ffxi.get_player().vitals.tp < 1000 then return nil, nil end
    local has_enemy = has_valid_enemy_target()
    for _, candidate in ipairs(mp_regain_ws_candidates()) do
        if (not candidate.requires_enemy or has_enemy) and weapon_skill_available(candidate.name) then
            return candidate.name, candidate.target
        end
    end
    return nil, nil
end

-- Function: skill_is_genuinely_capped
-- Description: Checks whether a skill is genuinely capped, correcting
--   for a server quirk where the skill packet marks Capped=true even
--   for skills sitting at Level=0 (untouched/inactive for the current
--   job setup) -- confirmed via a live packet dump where Blue Magic,
--   Geomancy, Singing, Handbell, and both instrument skills all showed
--   Capped=true at Level=0. Trusting Capped alone previously made
--   check_skill_cap() stop a freshly-started category immediately,
--   before ever attempting a single cast.
-- Parameters:
--   skill_name (string) - the skill's name as it appears in the skill
--     packet, e.g. "Healing Magic" or "Ninjutsu"
-- Returns: boolean - true only if Capped is true AND Level is above 0
function skill_is_genuinely_capped(skill_name)
    local capped = addon_state.skill[skill_name..' Capped']
    local level = addon_state.skill[skill_name..' Level'] or 0
    return capped and level > 0
end

-- Function: build_queue_from_checkboxes
-- Description: Builds the list of categories currently checked on the
--   Main tab, in CATEGORY_BUTTON_DEFS order (a fixed, predictable order
--   regardless of the order boxes were actually clicked).
-- Parameters: none
-- Returns: table - an ordered list of category name strings, e.g.
--   {"Healing", "Enhancing"}
function build_queue_from_checkboxes()
    local queue = {}
    for _, def in ipairs(CATEGORY_BUTTON_DEFS) do
        if addon_state.queue_selected[def.category] then
            table.insert(queue, def.category)
        end
    end
    return queue
end

-- queues_equal now lives in libs/utils.lua

-- Function: start_or_resume_queue
-- Description: The Start button's logic. If there's a paused queue
--   (stopped mid-way, not exhausted) and the currently checked boxes
--   still match it exactly, resumes it from where it left off.
--   Otherwise builds a fresh queue from whatever's currently checked
--   and starts the first category in it.
-- Parameters: none
-- Returns: none
function start_or_resume_queue()
    local checked_queue = build_queue_from_checkboxes()
    -- Only resume the existing paused queue if the checkboxes still match
    -- it exactly -- otherwise (e.g. you checked something new after
    -- stopping) this would keep silently ignoring the change and just
    -- replaying the old queue forever.
    local mid_queue = (not skilluprun) and rotation_state.skillup_queue and #rotation_state.skillup_queue > 0
        and rotation_state.queue_index > 0 and rotation_state.queue_index <= #rotation_state.skillup_queue
        and queues_equal(checked_queue, rotation_state.skillup_queue)
    if mid_queue then
        self_command('start '..rotation_state.skillup_queue[rotation_state.queue_index])
        return
    end
    if #checked_queue == 0 then
        windower.add_to_chat(123, 'No categories checked -- check at least one before starting.')
        return
    end
    rotation_state.skillup_queue = checked_queue
    rotation_state.queue_index = 1
    self_command('start '..checked_queue[1])
end

-- Function: check_skill_cap
-- Description: Checks whether the active category is genuinely capped
--   (see skill_is_genuinely_capped), and if so, either chains to the
--   next category in the queue (rebuilding its spell list and
--   continuing, reporting "not capped" to the caller) or reports
--   genuinely capped and stops the rotation if the queue is exhausted.
--   Test Mode bypasses every branch, so a capped skill never stops the
--   rotation while it's on.
-- Parameters: none
-- Returns: boolean - true if the whole queue (not just this category)
--   is now capped and skillup has stopped; false otherwise (including
--   when it just silently chained to the next queued category)
function check_skill_cap()
    local capped = false
    if S{'Healing','Enhancing','Blue','Summoning','Elemental','Dark','Divine','Enfeebling'}:contains(rotation_state.skillup_type) then
        capped = skill_is_genuinely_capped(rotation_state.skillup_type..' Magic') and not addon_state.test_mode
    elseif rotation_state.skillup_type == "Ninjutsu" then
        capped = skill_is_genuinely_capped(rotation_state.skillup_type) and not addon_state.test_mode
    elseif rotation_state.skillup_type == "Geomancy" then
        capped = skill_is_genuinely_capped('Geomancy') and skill_is_genuinely_capped('Handbell') and not addon_state.test_mode
    elseif rotation_state.skillup_type == "Singing" then
        local wind_ok = not addon_state.track_wind_instrument or skill_is_genuinely_capped('Wind Instrument')
        local string_ok = not addon_state.track_string_instrument or skill_is_genuinely_capped('Stringed Instrument')
        capped = skill_is_genuinely_capped('Singing') and wind_ok and string_ok and not addon_state.test_mode
    else
        return false
    end

    if not capped then
        return false
    end

    -- Capped -- chain to the next queued category instead of stopping,
    -- if there is one.
    if rotation_state.skillup_queue and rotation_state.queue_index < #rotation_state.skillup_queue then
        rotation_state.queue_index = rotation_state.queue_index + 1
        local next_category = rotation_state.skillup_queue[rotation_state.queue_index]
        windower.add_to_chat(123, rotation_state.skillup_type..' capped -- moving on to '..next_category..'.')
        self_command('start '..next_category)
        return false
    end

    skilluprun = false
    return true
end
-- Function: spell_valid
-- Description: Checks whether a spell resource table is a legitimate
--   skill-up candidate: the player's current job (main or sub) can
--   actually cast it at their current level, its target type matches
--   what's allowed (self-targeted always, enemy-targeted only if
--   Offensive Spells is on), and it's not one of the excluded
--   utility/exclusive spells (Teleport, Warp, Escape, Geo-buffs, etc.).
-- Parameters:
--   tab (table) - a res.spells entry with .levels, .targets, and .en
-- Returns: boolean or nil - true if valid, nil/falsy otherwise
function spell_valid(tab)
    local valid_target = tab.targets:contains('Self') or (addon_state.use_offensive and tab.targets:contains('Enemy'))
    local me = windower.ffxi.get_player()
    -- Main job: the spell's level must be <= your level. Spells listed at level 100
    -- (e.g. Utsusemi: San) are Job Point gifts: castable at 99 once learned AND the
    -- job has Job Points spent (get_player().job_points.<job>.jp_spent).
    local main_req = tab.levels[me.main_job_id]
    local main_ok = false
    if main_req then
        if main_req <= me.main_job_level then
            main_ok = true
        elseif main_req == 100 and me.main_job_level >= 99 and windower.ffxi.get_spells()[tab.id] then
            local jp = me.job_points and me.main_job and me.job_points[me.main_job:lower()]
            main_ok = (jp == nil) or ((jp.jp_spent or 0) > 0)   -- no job point data: trust "learned"
        end
    end
    -- Sub job: compared against the SUB job's own level (this used to compare against
    -- the main job level, admitting sub-job spells the sub job is too low to cast).
    local sub_req = tab.levels[me.sub_job_id]
    local sub_ok = sub_req and sub_req <= (me.sub_job_level or me.main_job_level)
    if (main_ok or sub_ok) and valid_target and
        not tab.en:wmatch('Teleport-*|Warp*|Tractor*|Retrace|Escape|Geo-*|Sacrifice|Odin|Alexander|Recall-*') then
        return true
    end
end

-- Function: party_index_of_target
-- Description: Parses a target string like "<p3>" to extract which
--   party slot number it refers to.
-- Parameters:
--   target (string or nil) - a target string, e.g. '<p2>', '<t>', or nil
-- Returns: number or nil - the party slot (1-5) if target matched the
--   "<pN>" pattern, nil otherwise
function party_index_of_target(target)
    local idx = target and target:match('^<p(%d)>$')
    return idx and tonumber(idx)
end

-- Function: is_party_member_targetable
-- Description: Checks whether a given party slot currently holds a
--   live, valid, targetable member (present, has an embedded mob
--   object, is a valid target, and isn't at 0 HP).
-- Parameters:
--   i (number) - the party slot number to check (1-5)
-- Returns: boolean - true if that slot is currently targetable
function is_party_member_targetable(i)
    local pt = windower.ffxi.get_party()
    local member = pt and pt['p'..i]
    if not member or not member.mob then
        return false
    end
    local mob = member.mob
    if not mob.valid_target then
        return false
    end
    return (mob.hpp == nil) or (mob.hpp > 0)
end

-- Function: get_live_party_targets
-- Description: Lists every currently-targetable party slot (including
--   trusts, which occupy regular party slots once summoned) as target
--   strings ready to use in a /ma or /ws command.
-- Parameters: none
-- Returns: table (T{} list) - target strings like {'<p1>', '<p3>'} for
--   every currently-live, targetable party member
function get_live_party_targets()
    local live = T{}
    for i = 1, 5 do
        if is_party_member_targetable(i) then
            live:append('<p'..i..'>')
        end
    end
    return live
end

-- Function: skillup_cast_target
-- Description: Determines the actual target string to use for a given
--   spell right now. Self-only spells always target '<me>'. Spells that
--   can also hit party members cycle through the live party (including
--   the player themselves, via the modulo including one extra slot)
--   using a dedicated rotation counter, so self-only spells interspersed
--   in the rotation don't skew the party round-robin.
-- Parameters:
--   name (string) - the spell's localized name, used to look up its
--     base target and party-eligibility from rotation_state.skillup_target/
--     skillup_party_ok
-- Returns: string - the target string to actually cast with, e.g.
--   '<me>', '<t>', or '<p2>'
function skillup_cast_target(name)
    local base = rotation_state.skillup_target[name] or '<me>'
    if base == '<me>' and rotation_state.skillup_party_ok[name] then
        local party_targets = get_live_party_targets()
        if #party_targets > 0 then
            -- +1 slot in the modulus reserves one turn in the cycle for
            -- self. party_cycle_index is guaranteed by
            -- advance_skillup_count() to already point at a
            -- non-excluded slot (or self), so no walk-forward is needed
            -- here -- doing it at read time instead of write time was
            -- the bug: it found a valid target by skipping an excluded
            -- slot, but never advanced the stored counter to reflect
            -- that skip, so the very next +1 increment could land
            -- directly back on the same slot, casting on it twice in a
            -- row.
            local idx = (rotation_state.party_cycle_index or 0) % (#party_targets + 1)
            if idx > 0 then
                return party_targets[idx]
            end
        end
    end
    return base
end

-- Function: has_valid_enemy_target
-- Description: Checks whether there's a valid enemy target selected,
--   and (if the "Require Engaged Target" toggle is on) that the player
--   is actually engaged in combat.
-- Parameters: none
-- Returns: boolean - true if an enemy-targeted action could be used
--   right now
function has_valid_enemy_target()
    local mob = windower.ffxi.get_mob_by_target('t')
    if mob == nil or not mob.valid_target then
        return false
    end
    return (not addon_state.require_engaged) or get_player_status_string() == 'Engaged'
end

-- Function: offensive_spell_castable
-- Description: Checks whether an offensive (enemy-targeted) spell can
--   actually be cast right now: the "Use Offensive Spells" toggle must
--   be on AND there must be a valid enemy target. Checking the toggle
--   here (not just when the rotation was first built) means turning it
--   off mid-run stops offensive spells immediately.
-- Parameters: none
-- Returns: boolean - true if an offensive spell could be cast right now
function offensive_spell_castable()
    return addon_state.use_offensive and has_valid_enemy_target()
end

-- Function: party_target_is_excluded_trust
-- Description: Checks whether a resolved party target string (e.g.
--   '<p2>') currently holds a Trust/party member named in
--   TRUST_EXCLUSION_LIST (libs/spell_library.lua). Non-party target
--   strings (e.g. '<me>', '<t>') are never excluded this way. Used by
--   skillup_cast_target() to walk forward past an excluded Trust when
--   choosing who to target, so one can never actually be selected.
-- Parameters:
--   target (string or nil) - a resolved target string, e.g. '<p2>'
-- Returns: boolean - true if that party slot's mob name is excluded
function party_target_is_excluded_trust(target)
    local idx = party_index_of_target(target)
    if not idx then return false end
    local pt = windower.ffxi.get_party()
    local member = pt and pt['p'..idx]
    local name = member and member.mob and member.mob.name
    return name ~= nil and TRUST_EXCLUSION_LIST:contains(name)
end

-- Function: skip_to_valid_target_spell
-- Description: Advances the rotation index past any spell that needs an
--   enemy target ('<t>') when no valid target is currently available,
--   so the rotation doesn't get stuck retrying an uncastable spell.
--   Bounded by the rotation's own length so it can't loop forever if
--   every spell needs an unavailable target. Doesn't need to check for
--   excluded Trusts separately -- skillup_cast_target() already
--   guarantees it never resolves to one, walking forward to the next
--   valid candidate instead.
-- Parameters: none
-- Returns: none (mutates rotation_state.skillup_count)
function skip_to_valid_target_spell()
    local attempts = 0
    while skillup_cast_target(rotation_state.skillup_spells[rotation_state.skillup_count]) == '<t>'
        and not offensive_spell_castable()
        and attempts < #rotation_state.skillup_spells do
        rotation_state.skillup_count = (rotation_state.skillup_count % #rotation_state.skillup_spells) + 1
        attempts = attempts + 1
    end
end
MIN_ACTION_DELAY = 0.2

-- Function: action_prefix
-- Description: Builds the "wait N;input" command prefix used before
--   every /ma, /ja, /ws, or /item command. Enforces a minimum delay
--   after cancel_spell()-equivalent moments, since the FFXI client can
--   reject a new action with "Unable to cast spells at this time" if it
--   arrives before an in-flight cancellation has registered server-side.
-- Parameters:
--   wait_time (number or nil) - desired wait in seconds; floored to
--     MIN_ACTION_DELAY if lower (or nil)
-- Returns: string - the command prefix, e.g. "wait 3.0;input"
function action_prefix(wait_time)
    wait_time = math.max(wait_time or 0, MIN_ACTION_DELAY)
    return 'wait '..wait_time..';input'
end

-- Function: cast_ja
-- Description: Uses a job ability on self by its resource ID, tracked
--   as a pending 'ja' cast.
-- Parameters:
--   id (number) - the job ability's resource ID (res.job_abilities key)
--   wait_time (number or nil) - delay before sending, see action_prefix
-- Returns: none
function cast_ja(id, wait_time)
    local name = res.job_abilities[id][language]
    begin_pending_cast('ja', name, '<me>', wait_time)
    windower.send_command(action_prefix(wait_time)..' /ja "'..name..'" <me>')
end

-- Function: cast_self_spell
-- Description: Casts a spell resource table on self (used for
--   maintenance casts like Moogle Trust, Geo-Refresh, Indi-Refresh, and
--   RDM sub Refresh/Haste, which are always self-targeted).
-- Parameters:
--   spell_tab (table) - a res.spells entry (or equivalent) to cast
-- Returns: none
function cast_self_spell(spell_tab)
    local name = spell_tab[language]
    begin_pending_cast('spell', name, '<me>')
    windower.send_command(action_prefix()..' /ma "'..name..'" <me>')
end

-- Function: use_self_item
-- Description: Uses an item on self by its localized name (used for
--   skill-up items and opening Ninjutsu toolbags).
-- Parameters:
--   name (string) - the item's localized name
-- Returns: none
function use_self_item(name)
    begin_pending_cast('item', name, '<me>')
    windower.send_command(action_prefix()..' /item "'..name..'" <me>')
end

-- Function: decide_and_act
-- Description: The core pre-send decision pipeline -- this is
-- everything GearSwap's precast() used to do automatically before
-- every cast, now run explicitly. Checks skill cap, skips past
-- unreachable-target spells, then in priority order: Summoning pet
-- upkeep, MP Regain WS, skip-if-unaffordable (with an auto-heal
-- fallback once every remaining spell has been tried), Moogle Trust,
-- Skill Up Item / Geo's Refresh (mutually exclusive, item wins), RDM
-- sub auto-Refresh/Haste, and finally the actual upcoming rotation
-- spell. Called at the start of every rotation, after every successful
-- or interrupted cast, and whenever a maintenance condition needs
-- re-checking, so nothing ever gets sent without this full validation
-- running first.
-- Parameters:
--   wait_time (number or nil) - delay before sending the next action
-- Returns: none
-- Prints a short status line to chat, at most once per 2s per distinct message, so
-- paths that used to stop silently (nothing in chat, nothing cast) now say why.
su_note_last = {}
function su_note(msg)
    local now = os.clock()
    if su_note_last[msg] and now - su_note_last[msg] < 2 then return end
    su_note_last[msg] = now
    windower.add_to_chat(123, 'SkillUp: '..msg)
end

-- //su diag -- dumps the state that decides whether a run casts anything.
function skillup_diag()
    local me = windower.ffxi.get_player()
    local function add(m) windower.add_to_chat(123, 'SkillUp diag: '..m) end
    add('version '..tostring(_addon.version)..' | running='..tostring(skilluprun)..' | type='..tostring(rotation_state.skillup_type)
        ..' | testmode='..tostring(addon_state.test_mode)..' | toolbags='..tostring(addon_state.use_toolbags))
    add('rotation: '..(#rotation_state.skillup_spells > 0 and table.concat(rotation_state.skillup_spells, ', ') or '(empty)')
        ..' | index='..tostring(rotation_state.skillup_count))
    add('queue: '..table.concat(rotation_state.skillup_queue or {}, ' > ')..' (at '..tostring(rotation_state.queue_index)..')')
    add('pending_cast: active='..tostring(pending_cast.active)..' type='..tostring(pending_cast.cast_type)..' name='..tostring(pending_cast.name))
    add('player: status='..tostring(get_player_status_string())..' mp='..tostring(me and me.vitals.mp)..'/'..tostring(me and me.vitals.max_mp))
    -- Full dump of get_player() (log file only) to see which level / job point /
    -- master level fields this Windower install exposes.
    local function dump(t, indent, depth)
        local keys = {}
        for k in pairs(t) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for i, k in ipairs(keys) do
            if i > 60 then log_debug_line(indent..'... ('..(#keys - 60)..' more)') break end
            local v = t[k]
            if type(v) == 'table' then
                log_debug_line(indent..tostring(k)..' = {')
                if depth < 3 then dump(v, indent..'    ', depth + 1) else log_debug_line(indent..'    ...') end
                log_debug_line(indent..'}')
            else
                log_debug_line(indent..tostring(k)..' = '..tostring(v))
            end
        end
    end
    log_debug_line('--- get_player() dump ---')
    if me then dump(me, '  ', 1) end
    log_debug_line('--- end get_player() dump ---')
    add('full get_player() field dump written to the log file')
    local up = rotation_state.skillup_spells[rotation_state.skillup_count]
    if up then
        local r = get_spell_by_name(up)
        add('next spell: '..up..' | mp_cost='..tostring(r and r.mp_cost)..' | skill='..tostring(r and r.skill)
            ..' | usable='..tostring(r and spell_usable(r) and true or false))
        if r and (r.skill == 39 or r.skill == 'Ninjutsu') then
            local st, bag = nin_tool_status(up)
            add('tools: '..tostring(st)..(bag and (' ('..bag..')') or '')..' | buffs to cancel: '..#active_ninjutsu_buff_ids(up))
        end
    end
end

function decide_and_act(wait_time)
    last_decide_and_act_time = os.clock()
    if not skilluprun then return end
    if check_skill_cap() then shutdown_logoff() return end

    skip_to_valid_target_spell()
    local upcoming = rotation_state.skillup_spells[rotation_state.skillup_count]

    
    if rotation_state.skillup_type == "Summoning" then
        -- The rotation spells ARE the summons (avatars/spirits), so a missing
        -- pet must not stop the rotation: fall through and cast the next one.
        -- Avatar's Favor upkeep only applies while a pet is out.
        if pet_is_valid() then
            -- Look Avatar's Favor up by name: this used to hardcode ability 90,
            -- which is Release, so a low-MP check with a pet out sent Release.
            local favor_id, favor_res
            for id, ja in pairs(res.job_abilities) do
                if ja.en == "Avatar's Favor" then favor_id, favor_res = id, ja break end
            end
            if favor_id then
                local favor_recast = windower.ffxi.get_ability_recasts()[favor_res.recast_id or favor_id]
                local favor_ready = (not favor_recast or favor_recast == 0) and not buffactive["Avatar's Favor"]
                if favor_ready and windower.ffxi.get_player().vitals.mpp <= 75 then
                    cast_ja(favor_id, wait_time)
                    return
                end
            end
        end
    end

    -- MP Regain WS: fire if ready, instead of the next rotation spell.
    local ready_ws, ready_ws_target = get_ready_mp_ws()
    if ready_ws then
        use_weapon_skill(ready_ws, ready_ws_target)
        return
    end

    -- Sublimation / Convert (toggles on the Globals tab).
    local mp_ja = get_ready_mp_ja()
    if mp_ja then
        cast_ja(mp_ja, wait_time)
        return
    end

    -- Skip the upcoming rotation spell if we can't afford it, with a
    -- skip-tracking flag so this can't loop forever if every remaining
    -- spell is also too expensive.
    local upcoming_res = upcoming and get_spell_by_name(upcoming)
    if upcoming_res and upcoming_res.mp_cost and upcoming_res.mp_cost > windower.ffxi.get_player().vitals.mp then
        if addon_state.skipped_spells:contains(upcoming) then
            addon_state.skipped_spells:clear()
            su_note('not enough MP for '..tostring(upcoming)..' (needs '..tostring(upcoming_res.mp_cost)..', have '..tostring(windower.ffxi.get_player().vitals.mp)..')')
            if get_player_status_string() ~= 'Engaged' then
                windower.send_command('input /heal on')
            else
                -- Engaged with nothing affordable and can't rest --
                -- keep re-checking periodically (e.g. for TP to reach
                -- 1000 so an MP-Regain WS becomes ready) instead of
                -- giving up permanently. Without this, nothing would
                -- ever call decide_and_act() again once every spell
                -- had been tried once, even though TP keeps building
                -- from normal combat -- only a manual restart would
                -- ever notice TP had become ready.
                coroutine.schedule(function() decide_and_act(3.0) end, 3.0)
            end
            return
        end
        addon_state.skipped_spells:append(upcoming)
        advance_and_cast_skillup_spell(wait_time)
        return
    end

    -- Moogle Trust: summon it if enabled, usable, not already the spell
    -- being cast, not already present in the party, not summoned
    -- moments ago, and not currently engaged -- you can't summon a
    -- Trust while holding enmity/engaged in combat, so without this
    -- check the addon would just keep retrying the summon every
    -- decision cycle for as long as combat lasts, instead of skipping
    -- it and moving on to normal spellcasting.
    -- trust_already_present() reads live party data, which doesn't
    -- update instantly after the summon succeeds. Without the grace
    -- period below, decide_and_act() (called synchronously right after
    -- a successful cast) could decide to summon Moogle again before the
    -- party list catches up, queuing a redundant cast that the server
    -- then rejects a few seconds later with "Unable to cast spells at
    -- this time" once it does have Moogle and refuses a duplicate.
    if addon_state.use_trust and spell_usable(res.spells[931]) and upcoming ~= "Moogle" and not trust_already_present("Moogle")
        and get_player_status_string() ~= 'Engaged'
        and (not addon_state.last_trust_summon_time or os.clock() - addon_state.last_trust_summon_time > 5) then
        addon_state.last_trust_summon_time = os.clock()
        cast_self_spell(res.spells[931])
        return
    end

    -- Skill-up item and Geo's Refresh are mutually exclusive (item takes
    -- priority), matching the original file.
    if addon_state.use_item and not buffactive[251] then
        for _, item_id in ipairs(SKILL_UP_ITEM_IDS) do
            local res_item = res.items[item_id]
            local item_name = res_item and (res_item[language] or res_item.en or res_item.english)
            if item_name and has_item_name(item_name) then
                use_self_item(item_name)
                return
            end
        end
    elseif addon_state.use_geo then
        if windower.ffxi.get_player().main_job == "GEO" and spell_usable(res.spells[800]) and not pet_is_valid() and upcoming ~= "Geo-Refresh" then
            cast_self_spell(res.spells[800])
            return
        elseif windower.ffxi.get_player().sub_job == "GEO" and spell_usable(res.spells[770])
            and buffactive[541] ~= (addon_state.use_trust and 2 or 1) and upcoming ~= "Indi-Refresh" then
            cast_self_spell(res.spells[770])
            return
        end
    end

    -- RDM sub auto-Refresh/Haste.
    if addon_state.auto_refresh and has_rdm_sub() then
        local refresh = get_spell_by_name('Refresh')
        if refresh and upcoming ~= 'Refresh' and spell_usable(refresh) and not buffactive['Refresh'] then
            cast_self_spell(refresh)
            return
        end
    end
    if addon_state.auto_haste and has_haste_sub() then
        local haste = get_spell_by_name('Haste')
        if haste and upcoming ~= 'Haste' and spell_usable(haste) and not buffactive['Haste'] then
            cast_self_spell(haste)
            return
        end
    end

    cast_upcoming_rotation_spell(wait_time)
end

-- Actually casts the current rotation entry, routing Blue Magic shield
-- spells and Ninjutsu through their special handling first 
-- Function: cast_upcoming_rotation_spell
-- Description: Casts whatever the rotation currently points at, routing
--   two special cases first: Blue Magic shield spells (which skill up
--   via their linked job ability, Convergence/Diffusion, rather than
--   being cast directly) and Ninjutsu (which needs a tool check/unpack
--   before it can be cast -- see nin_tool_status). Falls through to a
--   normal cast for everything else.
-- Parameters:
--   wait_time (number or nil) - delay before sending the action
-- Returns: none
function cast_upcoming_rotation_spell(wait_time)
    skip_to_valid_target_spell()
    local name = rotation_state.skillup_spells[rotation_state.skillup_count]
    if not name then
        cast_current_skillup_spell(wait_time)
        return
    end
    if BLUE_SHIELD_SPELL_JA[name] then
        if windower.ffxi.get_ability_recasts()[81] and windower.ffxi.get_ability_recasts()[81] == 0 then
            cast_ja(298, wait_time)
        elseif windower.ffxi.get_ability_recasts()[254] and windower.ffxi.get_ability_recasts()[254] == 0 then
            cast_ja(338, wait_time)
        else
            advance_and_cast_skillup_spell(wait_time)
        end
        return
    end
    local spell_res = get_spell_by_name(name)
    -- res.spells[].skill is the numeric skill id (39 = Ninjutsu, same as the table
    -- in self_command 'start'); comparing it to the string "Ninjutsu" was never true,
    -- so the tool/toolbag check below never ran and every spell was sent as-is.
    if spell_res and (spell_res.skill == 39 or spell_res.skill == "Ninjutsu") then
        local status, bag_name = nin_tool_status(name)
        if status == 'cast' then
            -- The game refuses to recast some self-buffs while the effect is still up
            -- (e.g. Utsusemi with shadows remaining), so drop the old effect first.
            local ids = (skillup_cast_target(name) == '<me>') and active_ninjutsu_buff_ids(name) or {}
            do
                local names = {}
                for _, id in ipairs((windower.ffxi.get_player().buffs) or {}) do
                    names[#names + 1] = id..'='..tostring(res.buffs[id] and res.buffs[id].en)
                end
                log_debug_line('ninjutsu check: '..name..' -> cast | player buffs: '..table.concat(names, ', ')..' | cancelling '..#ids)
            end
            if #ids > 0 then
                local remaining = (windower.ffxi.get_spell_recasts() or {})[spell_res.recast_id] or 0
                if remaining > 0 then
                    -- Still on recast: cancelling now would drop the shadows and the cast
                    -- would be refused anyway. Wait and look again.
                    local secs = math.min(5, math.max(1, remaining / 60))
                    log_debug_line('ninjutsu: '..name..' on recast ('..tostring(remaining)..') -- not cancelling, rechecking in '..secs..'s')
                    su_recast_token = (su_recast_token or 0) + 1
                    local token = su_recast_token
                    coroutine.schedule(function()
                        if token == su_recast_token then
                            local ok2, err2 = pcall(decide_and_act, 0.2)
                            if not ok2 then log_debug_line('decide_and_act error: '..tostring(err2)) end
                        end
                    end, secs)
                    return
                end
                for _, buff_id in ipairs(ids) do
                    windower.send_command('cancel '..buff_id)
                end
                windower.add_to_chat(123, 'Canceling active effect before casting '..name)
                wait_time = math.max(wait_time or 0, NIN_CANCEL_SETTLE_DELAY)
            end
            cast_current_skillup_spell(wait_time)
        elseif status == 'unpack' then
            windower.add_to_chat(123, 'Opening '..bag_name..' for '..name)
            use_self_item(bag_name)
            -- Opening a toolbag is not a cast: don't advance the rotation when it
            -- resolves (retry the SAME spell, now that the tool is loose), and don't
            -- sit out the full 8s+ generic timeout if the item event isn't seen.
            pending_cast.retry_same = true
            pending_cast.timeout = 3
        else
            windower.add_to_chat(123, 'No tool available for '..name..' -- skipping')
            advance_and_cast_skillup_spell(wait_time)
        end
        return
    end
    cast_current_skillup_spell(wait_time)
end

-- Function: cast_current_skillup_spell
-- Description: Sends the actual /ma command for whatever spell the
--   rotation currently points at, skipping past any target-requiring
--   spell first if there's no valid target. Stops the rotation if the
--   spell list is empty, and defensively resets to index 1 if the
--   current index is somehow out of bounds.
-- Parameters:
--   wait_time (number or nil) - delay before sending the action
-- Returns: none
function cast_current_skillup_spell(wait_time)
    skip_to_valid_target_spell()
    if #rotation_state.skillup_spells == 0 then
        skilluprun = false
        return
    end
    if not rotation_state.skillup_spells[rotation_state.skillup_count] then
        rotation_state.skillup_count = 1
    end
    local target = skillup_cast_target(rotation_state.skillup_spells[rotation_state.skillup_count])
    rotation_state.last_cast_target = target
    begin_pending_cast('spell', rotation_state.skillup_spells[rotation_state.skillup_count], target, wait_time)
    windower.send_command(action_prefix(wait_time)..' /ma "'..rotation_state.skillup_spells[rotation_state.skillup_count]..'" '..target)
end

-- Function: advance_skillup_count
-- Description: Advances the rotation index to the next spell
--   (circularly), and advances the dedicated party-cycling counter too,
--   but only if the newly-reached spell can actually use it -- this is
--   the single place both counters move, so a retry of the same attempt
--   (which never calls this) can't accidentally skew the party
--   round-robin. When advancing the party counter, also skips forward
--   past any slot currently held by an excluded Trust (see
--   TRUST_EXCLUSION_LIST), so the counter always settles on a genuinely
--   usable slot (or self) before skillup_cast_target() ever reads it --
--   doing that skip at read time instead caused the same target to get
--   cast on twice in a row (the walk-forward found a valid target by
--   skipping the excluded slot, but never advanced the stored counter
--   to reflect it, so the next naive +1 landed right back on it).
--   Bounded so it can't loop forever if every party member happens to
--   be excluded.
-- Parameters: none
-- Returns: none (mutates rotation_state.skillup_count/party_cycle_index)
function advance_skillup_count()
    rotation_state.skillup_count = (rotation_state.skillup_count % #rotation_state.skillup_spells) + 1
    local name = rotation_state.skillup_spells[rotation_state.skillup_count]
    if rotation_state.skillup_party_ok[name] then
        rotation_state.party_cycle_index = (rotation_state.party_cycle_index or 0) + 1
        local party_targets = get_live_party_targets()
        local total = #party_targets + 1
        local attempts = 0
        while attempts < total do
            local idx = rotation_state.party_cycle_index % total
            if idx == 0 or not party_target_is_excluded_trust(party_targets[idx]) then
                break
            end
            rotation_state.party_cycle_index = rotation_state.party_cycle_index + 1
            attempts = attempts + 1
        end
    end
end

-- Function: advance_and_cast_skillup_spell
-- Description: Advances the rotation to the next spell, then re-runs
--   the full decision pipeline for it (rather than casting directly),
--   so the newly-reached spell still gets fully validated (MP check,
--   maintenance buffs, etc.) before anything is sent.
-- Parameters:
--   wait_time (number or nil) - delay before sending the next action
-- Returns: none
function advance_and_cast_skillup_spell(wait_time)
    advance_skillup_count()
    decide_and_act(wait_time)
end

-- Function: shutdown_logoff
-- Description: Announces that skillup has stopped (the category is
--   fully capped, with no more queued categories to chain to) and
--   refreshes the display. Despite the name, no actual shutdown/logoff
--   happens here -- that option was removed; skillup just stops.
-- Parameters: none
-- Returns: none
function shutdown_logoff()
    windower.add_to_chat(123,"Stopping skillup")
    updatedisplay()
end

-- Function: nin_tool_status
-- Description: Checks whether a Ninjutsu spell is castable right now,
--   and if not, whether opening a Toolbag would make it so. Ninjutsu
--   tools are consumable and get used automatically as part of the
--   /ma cast itself -- no separate /item step is needed for a loose
--   tool, only for unpacking a toolbag into loose tools first.
-- Parameters:
--   name (string) - the Ninjutsu spell's localized name
-- Returns: status (string), bag_name (string or nil) - status is one of
--   'cast' (a loose tool is on hand, cast directly), 'unpack' (no loose
--   tool, but a toolbag is available and toolbag use is enabled --
--   bag_name is the toolbag to open), or 'none' (nothing usable)
-- Ninjutsu self-buffs whose effect has to be cancelled before the spell can be
-- cast again. The key is the spell name before the ':'; the value lists the buff
-- name(s) it applies (res.buffs English names). A spell whose stem is also a buff
-- name (e.g. Migawari) is matched by name even without an entry. Names that don't
-- exist in res.buffs are ignored, so a wrong entry here can never cancel anything.
NINJUTSU_SELF_BUFF_NAMES = {
    ['Utsusemi'] = {'Copy Image*'},   -- '*' = prefix match: also 'Copy Image (2)', '(3)', '(4+)' ...
    ['Migawari'] = {'Migawari'},
    ['Monomi']   = {'Sneak'},
    ['Tonko']    = {'Invisible'},
    ['Myoshu']   = {'Subtle Blow Plus'},
    ['Gekka']    = {'Enmity Boost'},
    ['Yain']     = {'Enmity Douse'},
    ['Kakka']    = {'Store TP'},
}
NIN_CANCEL_SETTLE_DELAY = 1.5   -- seconds between sending //cancel and the cast, so the server has dropped the buff

-- Function: active_ninjutsu_buff_ids
-- Description: Returns the ids of the currently active buffs that the given
--   Ninjutsu self-buff spell would apply (see NINJUTSU_SELF_BUFF_NAMES).
-- Parameters:
--   spell_name (string) - e.g. "Utsusemi: Ni"
-- Returns: table - list of buff ids to cancel (empty when nothing is active)
function active_ninjutsu_buff_ids(spell_name)
    local ids = {}
    if not spell_name then return ids end
    local stem = spell_name:match('^([^:]+)') or spell_name
    local wanted, prefixes = {}, {}
    for _, n in ipairs(NINJUTSU_SELF_BUFF_NAMES[stem] or {}) do
        if n:sub(-1) == '*' then prefixes[#prefixes + 1] = n:sub(1, -2) else wanted[n] = true end
    end
    wanted[stem] = true
    local function is_wanted(n)
        if wanted[n] then return true end
        for _, pre in ipairs(prefixes) do
            if n:sub(1, #pre) == pre then return true end
        end
        return false
    end
    -- Read the live buff list (not buffactive, which is event-driven and can lag or
    -- miss the Copy Image (n) swaps), and match each id by its resource name.
    local me = windower.ffxi.get_player()
    local seen = {}
    for _, id in ipairs((me and me.buffs) or {}) do
        local b = res.buffs[id]
        local n = b and (b[language] or b.en)
        if n and is_wanted(n) and not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    table.sort(ids)
    return ids
end

function nin_tool_status(name)
    local tools = NINJUTSU_TOOL_MAP[name]
    if not tools then
        windower.add_to_chat(123, 'nin_tool_status: no tool data for '..tostring(name)..' -- add a verified entry to NINJUTSU_TOOL_MAP before whitelisting it')
        return 'none'
    end
    -- Loose tools are looked up by NAME (tools.primary / tools.universal ARE the items' English names).
    -- NINJUTSU_TOOL_ITEM_IDS looks like toolbag item ids (5308-5319, 5417, 5734, 5863-5869), so resolving
    -- them as loose tools made a toolbag in the bag count as a loose tool: status came back 'cast', the spell was
    -- sent with no tools, and the 'unpack' branch below was never reached.
    if has_item_name(tools.primary) or has_item_name(tools.universal) then
        return 'cast'
    end
    if not addon_state.use_toolbags then
        return 'none'
    end
    local primary_bag = TOOLBAG_MAP[tools.primary]
    local universal_bag = TOOLBAG_MAP[tools.universal]
    if primary_bag and has_item_name(primary_bag) then
        return 'unpack', primary_bag
    elseif universal_bag and has_item_name(universal_bag) then
        return 'unpack', universal_bag
    end
    return 'none'
end
-- Function: build_output_status_text
-- Description: Builds the full plain-text status string shown in the
--   Main tab's output panel: active toggles, current mode, the
--   skill-up queue (with done/current/upcoming coloring, or a plain
--   preview of checked-but-not-started categories), the active
--   category's skill level(s), started/stopped state, and the
--   skillups-per-hour/total-skillups counters.
-- Parameters: none
-- Returns: string - the full multi-line status text, ready to display
function build_output_status_text()
    local lines = L{}
    if addon_state.test_mode then
        lines:append('--TEST MODE--')
    end
    lines:append('--Skill Up--')
    if addon_state.use_trust then lines:append('Using Moogle Trust') end
    if addon_state.use_geo then lines:append("Using Geo's Refresh") end
    if addon_state.use_item then lines:append('Using Skill Up Item') end
    if addon_state.use_mp_ws then lines:append('Using MP Regain WS') end
    if addon_state.use_sublimation then lines:append('Using Sublimation') end
    if addon_state.use_convert then lines:append('Using Convert') end
    if addon_state.use_offensive then lines:append('Using Offensive Spells') end
    if not addon_state.require_engaged then lines:append('Not Requiring Engaged Target') end
    if not addon_state.auto_refresh then lines:append('Auto Refresh OFF') end
    if not addon_state.auto_haste then lines:append('Auto Haste OFF') end
    if addon_state.test_mode then lines:append('TEST MODE: Skill Cap Ignored') end
    lines:append('')
    lines:append('Mode: '..(rotation_state.skillup_type or 'None'))
    local checked_queue = build_queue_from_checkboxes()
    local showing_active_queue = rotation_state.skillup_queue and #rotation_state.skillup_queue > 0
        and queues_equal(checked_queue, rotation_state.skillup_queue)
    if showing_active_queue then
        local queue_parts = {}
        for i, cat in ipairs(rotation_state.skillup_queue) do
            if i < rotation_state.queue_index then
                table.insert(queue_parts, '\\cs(46,204,113)'..cat..'\\cr')
            elseif i == rotation_state.queue_index then
                table.insert(queue_parts, '\\cs(94,160,255)['..cat..']\\cr')
            else
                table.insert(queue_parts, cat)
            end
        end
        lines:append('Queue: '..table.concat(queue_parts, ' -> '))
    elseif #checked_queue > 0 then
        lines:append('Queue (not started): '..table.concat(checked_queue, ' -> '))
    end

    local skill = {
        Healing = (skill_is_genuinely_capped('Healing Magic') and "Capped" or addon_state.skill['Healing Magic Level']) or 0,
        Enhancing = (skill_is_genuinely_capped('Enhancing Magic') and "Capped" or addon_state.skill['Enhancing Magic Level']) or 0,
        Summoning = (skill_is_genuinely_capped('Summoning Magic') and "Capped" or addon_state.skill['Summoning Magic Level']) or 0,
        Ninjutsu = (skill_is_genuinely_capped('Ninjutsu') and "Capped" or addon_state.skill['Ninjutsu Level']) or 0,
        Blue = (skill_is_genuinely_capped('Blue Magic') and "Capped" or addon_state.skill['Blue Magic Level']) or 0,
        Elemental = (skill_is_genuinely_capped('Elemental Magic') and "Capped" or addon_state.skill['Elemental Magic Level']) or 0,
        Dark = (skill_is_genuinely_capped('Dark Magic') and "Capped" or addon_state.skill['Dark Magic Level']) or 0,
        Divine = (skill_is_genuinely_capped('Divine Magic') and "Capped" or addon_state.skill['Divine Magic Level']) or 0,
        Enfeebling = (skill_is_genuinely_capped('Enfeebling Magic') and "Capped" or addon_state.skill['Enfeebling Magic Level']) or 0,
    }

    if rotation_state.skillup_type == 'Singing' then
        lines:append('Singing Skill LVL: '..tostring(skill_is_genuinely_capped('Singing') and "Capped" or (addon_state.skill['Singing Level'] or 0)))
        lines:append('String Skill LVL: '..tostring(skill_is_genuinely_capped('Stringed Instrument') and "Capped" or (addon_state.skill['Stringed Instrument Level'] or 0)))
        lines:append('Wind Skill LVL: '..tostring(skill_is_genuinely_capped('Wind Instrument') and "Capped" or (addon_state.skill['Wind Instrument Level'] or 0)))
    elseif rotation_state.skillup_type == 'Geomancy' then
        lines:append('Geomancy Skill LVL: '..tostring(skill_is_genuinely_capped('Geomancy') and "Capped" or (addon_state.skill['Geomancy Level'] or 0)))
        lines:append('Handbell Skill LVL: '..tostring(skill_is_genuinely_capped('Handbell') and "Capped" or (addon_state.skill['Handbell Level'] or 0)))
    else
        lines:append('Skilling LVL: '..tostring(skill[rotation_state.skillup_type] or 0))
    end
    lines:append('')
    lines:append('Will Stop When Skillup Done')
    lines:append('Skillup '..(skilluprun and '\\cs(46,204,113)Started\\cr' or '\\cs(231,76,60)Stopped\\cr'))
    if os.clock() - addon_state.skill_ph_last_update >= 30 then
        addon_state.skill_ph_cache = get_rate(addon_state.skill_ups) or 0
        addon_state.skill_ph_last_update = os.clock()
    end
    lines:append('Skillups Per Hour \\cs(241,196,15)'..string.format('%.1f', addon_state.skill_ph_cache)..'\\cr')
    lines:append('Total Skillups \\cs(241,196,15)'..string.format('%.1f', addon_state.total_skill_ups or 0)..'\\cr')
    return lines:concat('\n')
end

-- Function: updatedisplay
-- Description: Refreshes the Main tab's output panel, if it's currently
--   the visible tab and the settings UI actually exists yet. Called
--   periodically and after any command that might change something the
--   status text shows.
-- Parameters: none
-- Returns: none
function updatedisplay()
    if not settings_state.hidden and settings_state.active_main == "Main" and settings_ui.backdrop and settings_ui.output_window then
        settings_ui.output_window:text(build_output_status_text())
    end
end
-- ensure_dir_path, file_exists, copy_file now live in libs/utils.lua

-- Function: load_user_settings
-- Description: Loads this character's own settings.lua from
--   data/<character>/settings.lua (creating it by copying this addon's
--   root settings.lua as a starting template, the first time this
--   character ever runs the addon). Sets the global user_settings
--   table, same as require('settings') used to before settings became
--   per-character.
-- Parameters: none
-- Returns: none
function load_user_settings()
    local char_name = windower.ffxi.get_player() and windower.ffxi.get_player().name
    local dir = windower.addon_path..'data/'..tostring(char_name)
    local path = dir..'/settings.lua'
    ensure_dir_path(dir)
    if not file_exists(path) then
        if not copy_file(windower.addon_path..'settings.lua', path) then
            windower.add_to_chat(167, 'load_user_settings: failed to seed '..path..' from the template -- check file permissions')
        end
    end
    dofile(path)
end

-- Function: file_write
-- Description: Saves the panel's current position to
--   data/<character>/Saves/skillup_data.lua, so it can be restored on
--   next load (only happens if user_settings.save_settings is true).
-- Parameters: none
-- Returns: none
function file_write()
    ensure_dir_path(windower.addon_path..'data/'..windower.ffxi.get_player().name..'/Saves')
    local file = io.open(windower.addon_path..'data/'..windower.ffxi.get_player().name..'/Saves/skillup_data.lua',"w")
    file:write(
        'settings_origin_x = '..tostring(settings_origin_x)..
        '\nsettings_origin_y = '..tostring(settings_origin_y)..
        '')
    file:close() 
end
-- point_in_padded_bounds now lives in libs/utils.lua

-- Function: set_color
-- Description: Sets the hover-highlight state for every menu/toggle
--   button: the one matching `name` is marked hovered (false), every
--   other one is marked not-hovered (true). Passing "none" (or any ID
--   that matches nothing) clears all highlighting.
-- Parameters:
--   name (string) - the ID of the currently-hovered button, or "none"
-- Returns: none (mutates addon_state.color)
function set_color(name)
    for i, v in pairs(addon_state.color) do
        if i == name then
            addon_state.color[i] = false
        else
            addon_state.color[i] = true
        end
    end
end

-- Function: show_footer_notice
-- Description: Shows a brief confirmation message next to Save/Cancel
--   (e.g. "Saved!" or "Canceled"), auto-hidden after 2.5 seconds by the
--   prerender check that watches footer_notice_expire.
-- Parameters:
--   text (string) - the message to display
--   r (number) - red component of the text color (0-255)
--   g (number) - green component of the text color (0-255)
--   b (number) - blue component of the text color (0-255)
-- Returns: none
function show_footer_notice(text, r, g, b)
    if not settings_ui.footer_notice then return end
    settings_ui.footer_notice:text('\\cs('..r..','..g..','..b..')'..text..'\\cr')
    settings_ui.footer_notice:show()
    settings_ui.footer_notice_expire = os.clock() + 2.5
end

-- Function: refresh_unsaved_indicator
-- Description: Shows a persistent "Unsaved Changes" warning in the
--   footer whenever settings have been modified but not yet saved.
--   Yields to a currently-active transient notice (e.g. right after
--   clicking Save/Cancel) rather than fighting it for the same text
--   object -- if a transient message is showing, this does nothing
--   until it expires.
-- Parameters: none
-- Returns: none
function refresh_unsaved_indicator()
    if not settings_ui.footer_notice then return end
    if settings_ui.footer_notice_expire then return end
    if settings_state.unsaved_changes then
        settings_ui.footer_notice:text('\\cs(230,180,40)Unsaved Changes\\cr')
        settings_ui.footer_notice:show()
    else
        settings_ui.footer_notice:hide()
    end
end
-- get_rate now lives in libs/utils.lua
windower.register_event('incoming chunk', function(id, data, modified, injected, blocked)
    if id == 0x062 then
        local ok, packet = pcall(packets.parse, 'incoming', data)
        if not ok then
            log_debug_line('0x062 packets.parse ERROR: '..tostring(packet))
            return
        end
        -- Logs the first several 0x062 packets in full (field names and
        -- values), then stops -- confirms both that the packet actually
        -- arrives and exactly what field names this server's version of
        -- it produces, without spamming the log indefinitely.
        if skill_packet_log_count < 5 then
            skill_packet_log_count = skill_packet_log_count + 1
            local count = 0
            for _ in pairs(packet or {}) do count = count + 1 end
            log_debug_line('0x062 received (#'..skill_packet_log_count..'): parsed '..tostring(count)..' fields')
            local keys = {}
            for k, v in pairs(packet or {}) do
                table.insert(keys, tostring(k)..' = '..tostring(v))
            end
            table.sort(keys)
            for _, line in ipairs(keys) do
                log_debug_line('  '..line)
            end
        end
        addon_state.skill = packet
        updatedisplay()
    end
end)
-- ============================================================
-- Settings window (spell picker)
-- ============================================================
-- Loads libs/spell_library.lua 
SETTINGS_MAIN_TABS = {"Main","Globals","Healing","Geomancy","Enhancing","Ninjutsu","Singing","Blue","Summoning","Elemental","Dark","Divine","Enfeebling","Help"}
SETTINGS_TAB_GAP = 20   -- gap between tabs (uniform width = largest tab)
SETTINGS_COL_GAP = 24   -- gap between grid columns, laid out by estimated width

-- UI size controls (persisted per character in data/<name>/Saves/skillup_ui.lua)
--   //su rows <3-30>   how many rows the lists show at once (default 10)
--   //su compact       toggle the blank spacer line between rows
-- Text is never resized (resizing makes Windower text blurry); the lists
-- are windowed instead.
UI_ROWS = 10
UI_COMPACT = true
UI_ROWS_MIN, UI_ROWS_MAX = 3, 30
UI_MIN_W = 900   -- panel width in px (default 900); the corner grip changes it, the text can still force it wider
UI_HELP_W = 700   -- width of the Help window (resizable)
UI_HELP_ROWS = 22   -- lines shown per column in the Help window (resizable)
UI_RIGHT_PAD = 25   -- empty space to the right of the widest text
UI_SCROLL_MODE = 'wheel'   -- 'wheel' = mouse wheel over the panel, 'paging' = Prev/Next buttons
function ui_prefs_path()
    local p = windower.ffxi.get_player()
    return windower.addon_path..'data/'..tostring(p and p.name)..'/Saves/skillup_ui.lua'
end
function load_ui_prefs()
    local f = loadfile(ui_prefs_path())
    if f then
        local env = {}
        setfenv(f, env)
        if pcall(f) then
            if tonumber(env.UI_ROWS) then
                UI_ROWS = math.floor(math.min(UI_ROWS_MAX, math.max(UI_ROWS_MIN, tonumber(env.UI_ROWS))))
            end
            if env.UI_COMPACT ~= nil then UI_COMPACT = env.UI_COMPACT and true or false end
            if tonumber(env.UI_HELP_W) then UI_HELP_W = math.max(360, tonumber(env.UI_HELP_W)) end
            if tonumber(env.UI_HELP_ROWS) then UI_HELP_ROWS = math.max(4, math.floor(tonumber(env.UI_HELP_ROWS))) end
            if tonumber(env.UI_MIN_W) then UI_MIN_W = math.max(0, tonumber(env.UI_MIN_W)) end
        end
    end
end
function save_ui_prefs()
    ensure_dir_path(windower.addon_path..'data/'..windower.ffxi.get_player().name..'/Saves')
    local file = io.open(ui_prefs_path(), 'w')
    if file then
        file:write('UI_ROWS = '..tostring(UI_ROWS)..'\nUI_COMPACT = '..tostring(UI_COMPACT)..'\nUI_MIN_W = '..tostring(math.floor(UI_MIN_W))..'\nUI_HELP_W = '..tostring(math.floor(UI_HELP_W))..'\nUI_HELP_ROWS = '..tostring(math.floor(UI_HELP_ROWS))..'\n')
        file:close()
    end
end

-- Windowing: a list tab is built in full, then only UI_ROWS rows of it are
-- shown, starting at settings_state.scroll_row (0-based).
-- settings_scroll_begin(total_lines, step) must be called before slicing:
--   total_lines = lines in the tallest column, step = text lines per row
--   (2 for spaced rows, 1 for compact rows / Help).
function settings_scroll_begin(total_lines, step)
    step = step or 1
    local vis = UI_ROWS * step
    local total_rows = math.ceil(total_lines / step)
    local maxoff = math.max(0, total_rows - UI_ROWS)
    local off = math.min(maxoff, math.max(0, settings_state.scroll_row or 0))
    settings_state.scroll_row = off
    settings_ui.scroll = {step = step, vis = vis, off = off, maxoff = maxoff, total_rows = total_rows, active = maxoff > 0}
end
-- Returns the visible slice of a column's lines (and its parallel entries).
function settings_scroll_slice(lines, entries)
    local sc = settings_ui.scroll
    if not sc or not sc.active then return lines, entries end
    local first = sc.off * sc.step + 1
    local last = math.min(#lines, first + sc.vis - 1)
    local new_lines, new_entries = L{}, entries and {} or nil
    for i = first, last do
        new_lines:append(lines[i])
        if entries then new_entries[#new_entries + 1] = entries[i] end
    end
    return new_lines, new_entries
end
function settings_scroll_by(rows)
    local sc = settings_ui.scroll
    if not sc or not sc.active then return false end
    local new_off = math.min(sc.maxoff, math.max(0, sc.off + rows))
    if new_off == sc.off then return true end
    settings_state.scroll_row = new_off
    rebuild_settings_grid()
    return true
end
-- Adds the scroll hint / paging buttons under the grid. Returns the height used.
function add_scroll_controls(x, y)
    local sc = settings_ui.scroll
    if not sc or not sc.active then return 0 end
    local first_row = sc.off + 1
    local last_row = math.min(sc.total_rows, sc.off + UI_ROWS)
    local function add(str, px, entry)
        local t = texts.new({pos = {x = px, y = y}, text = {font='Segoe UI Symbol', size=10}, bg = {alpha=0}, flags = {draggable=false}})
        t:text(str)
        t:show()
        table.insert(settings_ui.columns, t)
        table.insert(settings_ui.column_data, entry and {entry} or {})
        local w, h = estimate_text_size(str, 10)
        return w, h
    end
    local info = '\\cs(150,155,165)Rows '..first_row..'-'..last_row..' of '..sc.total_rows..'\\cr'
    local height = 0
    local w, h = add(info..'  \\cs(150,155,165)- mouse wheel to scroll\\cr', x)
    height = h
    settings_ui.content_right = math.max(settings_ui.content_right, x + 260)
    return height + 4
end

-- Globals tab: simple boolean toggles 
-- Commands that change something save_settings_file() actually persists
-- (as opposed to test_mode, show/hide, zfix's own display, debug
-- toggles, etc., which aren't part of settings.lua at all).
SETTINGS_DIRTYING_COMMANDS = S{'settrust','setgeo','setitem','setmpws','setoffensive','setengaged','setautorefresh','setautohaste','setsublimation','setconvert','setthreshold','settrackwind','settrackstring','settoolbags','zfix'}

GLOBAL_TOGGLE_DEFS = {
    {id='TRUST', label="Use Moogle Trust",          command='settrust',      field='use_trust'},
    {id='REF',   label="Use Geo's Refresh",         command='setgeo',        field='use_geo'},
    {id='ITEM',  label="Use Skill Up Item",         command='setitem',       field='use_item'},
    {id='MPWS',  label="Use MP Regain WS",          command='setmpws',       field='use_mp_ws'},
    {id='OFF',   label="Use Offensive Spells",      command='setoffensive',  field='use_offensive'},
    {id='ENG',   label="Require Engaged Target",    command='setengaged',    field='require_engaged'},
    {id='AREF',  label="Auto Refresh (RDM sub)",    command='setautorefresh', field='auto_refresh'},
    {id='AHASTE',label="Auto Haste (RDM/WHM sub)",  command='setautohaste',  field='auto_haste'},
    {id='SUBL',  label="Use Sublimation (SCH)",     command='setsublimation', field='use_sublimation'},
    {id='CONV',  label="Use Convert (RDM)",         command='setconvert',    field='use_convert'},
}
-- Radio-button style options for MP Regain WS threshold: 5, then 10-100
-- by 10s. Selecting one calls 'setthreshold <value>' directly.
MP_WS_THRESHOLD_OPTIONS = {5, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100}
-- Windower has no z-index/render-priority API -- render order across
-- ALL addons is purely "whoever created their primitives most recently
-- draws on top", global and out of any single addon's control. Rebuilding
-- our own UI periodically is the only way to reclaim top priority if
-- another addon draws over it later. Opt-in (see 'zfix' command) since
-- it causes a brief visible flash each time it runs.
UI_REFRESH_INTERVAL = 45
-- Which instrument skill(s) gate Singing's stop condition. Both default
-- true (matches the original always-require-all-3 behavior). Unchecking
-- one means check_skill_cap() no longer waits on that instrument.
SINGING_TRACK_DEFS = {
    {id='TRACKWIND',   label="Track Wind Instrument",   command='settrackwind',   field='track_wind_instrument'},
    {id='TRACKSTRING', label="Track String Instrument", command='settrackstring', field='track_string_instrument'},
}

-- Help tab content -- covers every entry in the menu. {title, text} pairs,
-- rendered as two lines each (title in gold, description plain).
HELP_ENTRIES = {
    {title="-- Main tab --", text=""},
    {title="Category checkboxes", text="Check one or more categories, then"},
    {title="", text="press Start. With multiple checked, skillup"},
    {title="", text="works through them in order, moving to the"},
    {title="", text="next one automatically once each caps."},
    {title="Start (header)", text="Begins (or resumes) the checked queue."},
    {title="", text="While a queue is paused, Start resumes it as-"},
    {title="", text="is -- checkbox changes only apply once you"},
    {title="", text="start a new queue (current one fully done)."},
    {title="Stop (header)", text="Pauses the queue -- press Start again to"},
    {title="", text="resume from where it left off."},
    {title="Output panel", text="Shows the active category plus the full"},
    {title="", text="queue -- done (green), current [bracketed,"},
    {title="", text="blue], and upcoming (plain)."},

    {title="-- Globals tab --", text=""},
    {title="Use Moogle Trust", text="Summons Moogle to assist."},
    {title="Use Geo's Refresh", text="Casts Geo-Refresh (main GEO) or"},
    {title="", text="Indi-Refresh (sub GEO) to help with MP."},
    {title="Use Skill Up Item", text="Uses a configured skill-up item if"},
    {title="", text="in inventory and not already active."},
    {title="Use MP Regain WS", text="Fires an MP-restoring weapon skill"},
    {title="", text="(Energy Drain, Spirit Taker, etc.) once"},
    {title="", text="MP drops to the threshold below."},
    {title="MP Regain WS Threshold", text="MP% at/below which the WS fires."},
    {title="", text="Only shown when MP Regain WS is on."},
    {title="Use Offensive Spells", text="Allows enemy-targeted spells from your"},
    {title="", text="Offensive whitelist (in settings.lua)."},
    {title="Require Engaged Target", text="Requires combat before offensive"},
    {title="", text="spells/weapon skills are used."},
    {title="Use Sublimation (SCH)", text="Starts Sublimation when ready, and"},
    {title="", text="releases it when Complete and MP is low."},
    {title="Use Convert (RDM)", text="Uses Convert when MP is low, HP is high"},
    {title="", text="(HP% 70+), and it is off recast."},
    {title="Auto Refresh (RDM sub)", text="Casts Refresh when it is off (RDM sub"},
    {title="", text="lvl 41+). On by default."},
    {title="Auto Haste (RDM/WHM sub)", text="Casts Haste when it is off (RDM or"},
    {title="", text="WHM sub). On by default."},

    {title="-- Ninjutsu tab --", text=""},
    {title="Allow Ninja Tool Toolbag Use", text="If the tool isn't in your"},
    {title="", text="inventory, allows opening a Toolbag to"},
    {title="", text="unpack it instead, when one's available. Primary tools"},
    {title="", text="are tried first, then MLVL universal tools"},

    {title="-- Singing tab --", text=""},
    {title="Track Wind/String Instrument", text="Which instrument skill(s) must cap"},
    {title="", text="before Singing stops. Skillup does NOT"},
    {title="", text="auto-swap instruments -- equip the one"},
    {title="", text="you're tracking yourself."},

    {title="-- Every category tab --", text=""},
    {title="Checkboxes", text="Check any spells you want in the"},
    {title="", text="rotation. Saved per character."},
    {title="Save", text="Writes ALL tabs' selections to"},
    {title="", text="settings.lua. Restarts skillup with the"},
    {title="", text="new list if it was already running."},
    {title="Cancel", text="Discards unsaved changes on this visit"},
    {title="", text="and reloads the last-saved selections."},

    {title="-- Panel --", text=""},
    {title="[X] button", text="Hides the whole panel."},
    {title="//skillup show", text="Shows the panel again if hidden."},
    {title="//skillup hide", text="Hides the panel (same as [X])."},
    {title="//su rows <3-30>", text="How many rows the lists show at once."},
    {title="Corner grip (bottom-right)", text="Drag up/down to change rows shown,"},
    {title="", text="left/right to widen the panel."},
    {title="Help window", text="Two columns, mouse wheel scrolls; its grip"},
    {title="", text="resizes width and rows shown."},
    {title="//su compact", text="Removes the blank line between rows."},
    {title="//su testmode", text="Toggles Test Mode (ignores the skill cap;"},
    {title="", text="for testing only). No longer in the menu."},
    {title="//skillup zfix", text="Windower has no real z-index control."},
    {title="", text="Toggles periodically rebuilding the panel so"},
    {title="", text="it reclaims top priority if another addon"},
    {title="", text="draws over it. Off by default -- causes a"},
    {title="", text="brief visible flash each time it runs."},
}
-- Halved from the original 22 -- blank-line padding between rows roughly
-- doubles each column's actual rendered height, so this keeps total
-- column height in the same ballpark as before the padding was added.
SETTINGS_MAX_ROWS = 12
SETTINGS_MAX_COLS = 2   -- spell/help lists use at most this many columns; extra rows scroll

-- Left-hand tab menu: content (sub-tabs, lists, buttons) starts to the right of it.
function gx()
    return settings_origin_x + (settings_ui.menu_w or 0)
end
SETTINGS_PAD = 18
-- This is now the ONE persistent panel's position -- always visible,
-- draggable via the title bar, and saved/restored across sessions like
-- the old window position was.
settings_origin_x = 20
settings_origin_y = 20

settings_state = {
    library = nil,       
    selection = {},       -- selection[category][spell_name] = true
    active_main = SETTINGS_MAIN_TABS[1],
    active_sub = nil,
    hidden = false,
    unsaved_changes = false,
}
settings_ui = {
    content_right = 0,  -- real default so rebuild_settings_grid() never sees nil, even if called before create_settings_ui() has run
    border = nil,
    backdrop = nil,
    header_panel = nil,
    sep_tabs = nil,
    sep_subtabs = nil,
    sep_footer = nil,
    title = nil,
    output_window = nil,  -- persistent Main-tab status display, updated in place (not rebuilt) to avoid flicker
    hide_button = nil,
    footer_notice = nil,
    footer_notice_expire = nil,
    main_tabs = {},      -- category -> texts object
    main_tab_highlight = nil,  -- single image, moved behind whichever main tab is active
    main_tab_highlight_w = 0,
    main_tab_highlight_h = 0,
    sub_tabs = {},        -- sub_name -> texts object (rebuilt per active_main)
    sub_tab_highlight = nil,  -- single image, moved/resized behind whichever sub-tab is active
    sub_tab_width = 0,
    sub_tab_height = 0,
    singing_options = nil, -- {wind=, string=, note=} texts objects, only when Singing is active
    ninjutsu_options = nil, -- {toolbags=, note=} texts objects, only when Ninjutsu is active
    columns = {},          -- list of texts objects (rebuilt per active_main/active_sub)
    column_data = {},      -- parallel list of spell-entry-lists, for hit-testing
    save_button = nil,
    cancel_button = nil,
}

-- estimate_text_size, clamp_panel_position now live in libs/utils.lua

-- Function: ensure_spell_library_loaded
-- Description: Lazily loads libs/spell_library.lua (only the first time
--   it's needed, unlike libs/utils.lua and libs/skillup_helpers.lua
--   which load unconditionally at parse time) and builds the spell
--   library from res.spells if it hasn't been built yet.
-- Parameters: none
-- Returns: none (sets the global build_spell_library function and
--   settings_state.library)
function ensure_spell_library_loaded()
    if not build_spell_library then
        dofile(windower.addon_path..'libs/spell_library.lua')
    end
    if not settings_state.library then
        settings_state.library = build_spell_library()
    end
end

-- Function: init_settings_selection
-- Description: Rebuilds settings_state.selection (the working, not-yet-
--   saved spell checkbox state) from whatever's currently persisted in
--   user_settings.user_spells. Called on load and whenever Cancel is
--   clicked, to discard any unsaved spell-selection changes.
-- Parameters: none
-- Returns: none (mutates settings_state.selection)
function init_settings_selection()
    settings_state.selection = {}
    for _, category in ipairs(SETTINGS_MAIN_TABS) do
        if category ~= "Globals" and category ~= "Main" and category ~= "Help" then
            settings_state.selection[category] = {}
            local list = user_settings.user_spells[category]
            if list then
                for _, name in ipairs(list) do
                    settings_state.selection[category][name] = true
                end
            end
        end
    end
end

-- Function: destroy_settings_ui
-- Description: Destroys every settings UI object (backdrop, border,
--   tabs, columns, buttons, etc.) and resets settings_ui back to its
--   empty starting shape. Called on addon unload.
-- Parameters: none
-- Returns: none (mutates/replaces the global settings_ui table)
function destroy_settings_ui()
    -- The drag cache holds references to these objects; drop it so the next
    -- frame can't call :pos() on a destroyed texts object (texts.lua 'm' nil).
    drag_offsets_cache = nil
    if settings_ui.border then settings_ui.border:destroy() end
    if settings_ui.backdrop then settings_ui.backdrop:destroy() end
    if settings_ui.header_panel then settings_ui.header_panel:destroy() end
    if settings_ui.sep_tabs then settings_ui.sep_tabs:destroy() end
    if settings_ui.sep_subtabs then settings_ui.sep_subtabs:destroy() end
    if settings_ui.sep_footer then settings_ui.sep_footer:destroy() end
    if settings_ui.title then settings_ui.title:destroy() end
    if settings_ui.output_window then settings_ui.output_window:destroy() end
    if settings_ui.hide_button then settings_ui.hide_button:destroy() end
    if settings_ui.grip then settings_ui.grip:destroy() end
    if settings_ui.start_button then settings_ui.start_button:destroy() end
    if settings_ui.stop_button then settings_ui.stop_button:destroy() end
    for _, t in pairs(settings_ui.main_tabs) do t:destroy() end
    if settings_ui.main_tab_highlight then settings_ui.main_tab_highlight:destroy() end
    for _, t in pairs(settings_ui.sub_tabs) do t:destroy() end
    if settings_ui.sub_tab_highlight then settings_ui.sub_tab_highlight:destroy() end
    if settings_ui.singing_options then
        for _, t in pairs(settings_ui.singing_options) do t:destroy() end
    end
    if settings_ui.ninjutsu_options then
        for _, t in pairs(settings_ui.ninjutsu_options) do t:destroy() end
    end
    for _, t in ipairs(settings_ui.columns) do t:destroy() end
    if settings_ui.save_button then settings_ui.save_button:destroy() end
    if settings_ui.footer_notice then settings_ui.footer_notice:destroy() end
    if settings_ui.cancel_button then settings_ui.cancel_button:destroy() end
    settings_ui = {content_right=0, border=nil, backdrop=nil, header_panel=nil, sep_tabs=nil, sep_subtabs=nil, sep_footer=nil, title=nil, output_window=nil, hide_button=nil, grip=nil, start_button=nil, stop_button=nil, main_tabs={}, main_tab_highlight=nil, sub_tabs={}, sub_tab_highlight=nil, singing_options=nil, ninjutsu_options=nil, columns={}, column_data={}, save_button=nil, cancel_button=nil}
end

-- Function: sorted_sub_tab_names
-- Description: Lists a category's sub-tab names in alphabetical order,
--   except "Other" is always sorted last regardless of alphabetical
--   position.
-- Parameters:
--   category (string) - a spell category name, e.g. "Healing"
-- Returns: table - an ordered list of sub-tab name strings
function sorted_sub_tab_names(category)
    local names = {}
    for sub_name, _ in pairs(settings_state.library[category]) do
        table.insert(names, sub_name)
    end
    table.sort(names, function(a, b)
        if a == "Other" then return false end
        if b == "Other" then return true end
        return a < b
    end)
    return names
end

-- Function: resize_settings_backdrop
-- Description: Resizes and repositions the backdrop, border, header
--   panel, separator lines, and hide button to contain whatever's
--   currently on screen (main tabs, sub-tabs, and however many grid
--   columns there are), based on the tracked content_right/
--   footer_bottom_y bounds accumulated while building the current tab.
-- Parameters: none
-- Returns: none
function resize_settings_backdrop(measured)
    local bx = settings_origin_x - SETTINGS_PAD
    local by = settings_origin_y - SETTINGS_PAD
    local natural_w = (settings_ui.content_right - settings_origin_x) + SETTINGS_PAD + UI_RIGHT_PAD
    settings_ui.natural_w = natural_w
    local width = math.max(natural_w, UI_MIN_W or 0)
    local height = (settings_ui.footer_bottom_y - settings_origin_y) + SETTINGS_PAD*2

    settings_ui.border:pos(bx - 3, by - 3)
    settings_ui.border:size(width + 6, height + 6)

    settings_ui.backdrop:pos(bx, by)
    settings_ui.backdrop:size(width, height)

    -- Header shading covers title + tab rows, stopping just before the
    -- first separator line -- a lighter band across the top of the panel.
    local header_h = (settings_ui.tabs_y + settings_ui.tab_row_h) - settings_origin_y + SETTINGS_PAD   -- tab_row_h is -9: header band = title only
    settings_ui.header_panel:pos(bx, by)
    settings_ui.header_panel:size(width, header_h)

    settings_ui.sep_tabs:pos(bx, settings_ui.tabs_y + settings_ui.tab_row_h + 3)
    settings_ui.sep_tabs:size(width, 2)

    -- Sub-tab and footer separators only span the content area (right of the left menu).
    local cx = gx() - SETTINGS_PAD
    settings_ui.sep_subtabs:pos(cx, settings_ui.subtabs_bottom_y - 6)
    settings_ui.sep_subtabs:size(width - (cx - bx), 2)

    settings_ui.sep_footer:pos(cx, settings_ui.grid_bottom_y + 14)
    settings_ui.sep_footer:size(width - (cx - bx), 2)

    -- Hide button, top-right corner, aligned with the title's row.
    if settings_ui.hide_button then
        local hide_w = estimate_text_size('[X]', 13)
        settings_ui.hide_button:pos(bx + width - hide_w - 4, settings_origin_y)
    end
    settings_ui.panel_w, settings_ui.panel_h = width, height
    if settings_ui.grip then
        settings_ui.grip:pos(bx + width - 16, by + height - 20)
        settings_ui.grip:show()
    end
    -- The width above is built from estimates; once Windower has actually
    -- rendered the text, replace them with the real extents (one pass).
    if not measured and settings_ui.backdrop then
        settings_ui.fit_token = (settings_ui.fit_token or 0) + 1
        local token = settings_ui.fit_token
        coroutine.schedule(function()
            if settings_ui.fit_token == token then fit_backdrop_to_text() end
        end, 0.25)
    end
end

-- Shrinks the panel to the real rendered width of its widest text (+ UI_RIGHT_PAD).
function fit_backdrop_to_text()
    if not settings_ui.backdrop or settings_state.hidden then return end
    local right = 0
    local function consider(t)
        if t and t:visible() then
            local x = t:pos()
            local w = texts.extents(t)
            if w and w > 0 then right = math.max(right, x + w) end
        end
    end
    consider(settings_ui.title)
    consider(settings_ui.output_window)
    consider(settings_ui.save_button)
    consider(settings_ui.cancel_button)
    for _, t in pairs(settings_ui.main_tabs) do consider(t) end
    for _, t in pairs(settings_ui.sub_tabs) do consider(t) end
    for _, t in ipairs(settings_ui.columns) do consider(t) end
    if settings_ui.singing_options then for _, t in pairs(settings_ui.singing_options) do consider(t) end end
    if settings_ui.ninjutsu_options then for _, t in pairs(settings_ui.ninjutsu_options) do consider(t) end end
    if settings_ui.footer_notice then
        local fx = settings_ui.footer_notice:pos()
        right = math.max(right, fx + 125)   -- room for "Unsaved Changes"
    end
    if right > 0 then
        settings_ui.content_right = right
        resize_settings_backdrop(true)
    end
end

-- Positions Save/Cancel just below the grid's bottom edge, and records
-- where the content ends for resize_settings_backdrop.
-- Function: position_settings_footer
-- Description: Positions the Save button, Cancel button, and footer
--   notice slot just below the grid's bottom edge, and records the
--   overall content bounds (content_right, footer_bottom_y) used by
--   resize_settings_backdrop().
-- Parameters: none
-- Returns: none
function position_settings_footer()
    settings_ui.grid_bottom_y = math.max(settings_ui.grid_bottom_y or 0, settings_ui.menu_bottom_y or 0)
    local footer_y = settings_ui.grid_bottom_y + 28
    local save_w, save_h = estimate_text_size('[ Save ]', 13)
    settings_ui.save_button:pos(gx(), footer_y)
    local cancel_x = gx() + save_w + 30
    local cancel_w, cancel_h = estimate_text_size('[ Cancel ]', 13)
    settings_ui.cancel_button:pos(cancel_x, footer_y)
    local notice_x = cancel_x + cancel_w + 20
    settings_ui.footer_notice:pos(notice_x, footer_y)
    settings_ui.content_right = math.max(settings_ui.content_right, notice_x + 100, cancel_x + cancel_w)
    settings_ui.footer_bottom_y = footer_y + math.max(save_h, cancel_h)
end

-- Function: rebuild_settings_grid
-- Description: Destroys and rebuilds the grid content area for
--   whichever tab is currently active. Special-cases "Main" (menu
--   checkboxes on the left, live status output on the right), "Globals"
--   (toggle checkboxes plus the MP Regain WS threshold radio options),
--   and "Help" (a multi-column reference list); every other tab renders
--   its spell checkboxes, auto-split into columns of SETTINGS_MAX_ROWS
--   each. Finishes by repositioning the footer and resizing the
--   backdrop to fit whatever was just built.
-- Parameters: none
-- Returns: none
function rebuild_settings_grid()
    -- The drag cache holds references to these objects; drop it so the next
    -- frame can't call :pos() on a destroyed texts object (texts.lua 'm' nil).
    drag_offsets_cache = nil
    for _, t in ipairs(settings_ui.columns) do t:destroy() end
    settings_ui.columns = {}
    settings_ui.column_data = {}
    settings_ui.scroll = nil
    local grid_y = settings_ui.subtabs_bottom_y
    if settings_ui.output_window then settings_ui.output_window:hide() end

    if settings_state.active_main == "Main" then
        -- Left column: the category checkboxes, clickable.
        local menu_lines = L{}
        local menu_entries = {}
        for _, entry in ipairs(main_menu_layout()) do
            if entry then
                local label
                if entry.category then
                    local checked = addon_state.queue_selected[entry.category]
                    local base = (checked and '[✓] ' or '[ ] ')..entry.label
                    if not addon_state.color[entry.id] then
                        label = '\\cs(94,160,255)'..base..'\\cr'
                    elseif checked then
                        label = '\\cs(46,204,113)'..base..'\\cr'
                    else
                        label = base
                    end
                else
                    label = (addon_state.color[entry.id] and entry.label) or ('\\cs(94,160,255)'..entry.label..'\\cr')
                end
                menu_lines:append(label)
                menu_entries[#menu_entries+1] = entry
            else
                menu_lines:append('\\cs(100,100,100)------------------------\\cr')
                menu_entries[#menu_entries+1] = {command=nil}
            end
            menu_lines:append('')
            menu_entries[#menu_entries+1] = {command=nil}
        end
        local menu_text = menu_lines:concat('\n')
        local menu_t = texts.new({
            pos = {x = gx(), y = grid_y},
            text = {font='Segoe UI Symbol', size=11},
            bg = {alpha=0},
            flags = {draggable=false},
        })
        menu_t:text(menu_text)
        menu_t:show()
        table.insert(settings_ui.columns, menu_t)
        table.insert(settings_ui.column_data, menu_entries)
        local menu_w, menu_h = estimate_text_size(menu_text, 11)

        -- Right side: read-only status output. Persistent object, updated
        -- via :text() only 
        local output_text = build_output_status_text()
        local output_x = gx() + menu_w + SETTINGS_COL_GAP
        settings_ui.output_window:pos(output_x, grid_y)
        settings_ui.output_window:text(output_text)
        settings_ui.output_window:show()
        local output_w, output_h = estimate_text_size(output_text, 11)

        settings_ui.content_right = math.max(settings_ui.content_right, output_x + output_w)
        settings_ui.grid_bottom_y = grid_y + math.max(menu_h, output_h)
        position_settings_footer()
        resize_settings_backdrop()
        return
    end

    if settings_state.active_main == "Help" then
        local num_cols = 1   -- Help is always a single column; scroll for the rest
        local rows_per_col = math.ceil(#HELP_ENTRIES / num_cols)
        local col_x = gx()
        local max_col_h = 0
        settings_scroll_begin(math.min(#HELP_ENTRIES, rows_per_col), 1)
        for col = 1, num_cols do
            local lines = L{}
            local has_content = false
            for row = 1, rows_per_col do
                local idx = (col-1)*rows_per_col + row
                local entry = HELP_ENTRIES[idx]
                if entry then
                    has_content = true
                    if entry.title ~= "" and entry.text ~= "" then
                        lines:append('\\cs(220,180,80)'..entry.title..'\\cr: '..entry.text)
                    elseif entry.title ~= "" then
                        lines:append('\\cs(94,160,255)'..entry.title..'\\cr')
                    else
                        lines:append('   '..entry.text)
                    end
                end
            end
            if has_content then
                lines = settings_scroll_slice(lines)
                local text_str = lines:concat('\n')
                local t = texts.new({
                    pos = {x = col_x, y = grid_y},
                    text = {font='Segoe UI Symbol', size=10},
                    bg = {alpha=0},
                    flags = {draggable=false},
                })
                t:text(text_str)
                t:show()
                table.insert(settings_ui.columns, t)
                table.insert(settings_ui.column_data, {})  -- not clickable
                local w, h = estimate_text_size(text_str, 10)
                max_col_h = math.max(max_col_h, h)
                col_x = col_x + w + SETTINGS_COL_GAP
            end
        end
        max_col_h = max_col_h + add_scroll_controls(gx(), grid_y + max_col_h + 4)
        settings_ui.content_right = math.max(settings_ui.content_right, col_x - SETTINGS_COL_GAP)
        settings_ui.grid_bottom_y = grid_y + max_col_h
        position_settings_footer()
        resize_settings_backdrop()
        return
    end

    if settings_state.active_main == "Globals" then
        local lines = L{}
        local entries = {}
        for _, def in ipairs(GLOBAL_TOGGLE_DEFS) do
            local checked = addon_state[def.field]
            lines:append(checked and ('\\cs(46,204,113)[✓] '..def.label..'\\cr') or ('[ ] '..def.label))
            table.insert(entries, def)
            if not UI_COMPACT then
                lines:append('')
                table.insert(entries, {command=nil})
            end
        end
        if addon_state.use_mp_ws or addon_state.use_sublimation or addon_state.use_convert then
            lines:append('')
            table.insert(entries, {command=nil})
            lines:append('\\cs(150,155,165)MP Threshold -- MP Regain WS, Sublimation release and Convert trigger once your MP% drops to or below this value:\\cr')
            table.insert(entries, {command=nil})
            for _, val in ipairs(MP_WS_THRESHOLD_OPTIONS) do
                local selected = (user_settings.mp_ws_threshold == val)
                lines:append(selected and ('\\cs(46,204,113)(o) '..tostring(val)..'\\cr') or ('( ) '..tostring(val)))
                table.insert(entries, {command='setthreshold '..tostring(val)})
                if not UI_COMPACT then
                    lines:append('')
                    table.insert(entries, {command=nil})
                end
            end
        end
        settings_scroll_begin(#lines, UI_COMPACT and 1 or 2)
        lines, entries = settings_scroll_slice(lines, entries)
        local text_str = lines:concat('\n')
        local t = texts.new({
            pos = {x = gx(), y = grid_y},
            text = {font='Segoe UI Symbol', size=11},
            bg = {alpha=0},
            flags = {draggable=false},
        })
        t:text(text_str)
        t:show()
        table.insert(settings_ui.columns, t)
        table.insert(settings_ui.column_data, entries)
        local w, h = estimate_text_size(text_str, 11)
        h = h + add_scroll_controls(gx(), grid_y + h + 4)
        settings_ui.content_right = math.max(settings_ui.content_right, gx() + w)
        settings_ui.grid_bottom_y = grid_y + h
        position_settings_footer()
        resize_settings_backdrop()
        return
    end

    local spells = settings_state.library[settings_state.active_main][settings_state.active_sub] or {}
    local num_cols = math.max(1, math.min(SETTINGS_MAX_COLS, math.ceil(#spells / UI_ROWS)))
    local per_col = math.max(1, math.ceil(#spells / num_cols))
    local col_x = gx()
    local max_col_h = 0

    -- Select All / Deselect All for this page only, in a button row
    -- above the spell columns.
    local btn_x = gx()
    local btn_h = 0
    for _, def in ipairs({{label='[ Select All ]', action='select_all'}, {label='[ Deselect All ]', action='deselect_all'}}) do
        local bt = texts.new({
            pos = {x = btn_x, y = grid_y},
            text = {font='Segoe UI Symbol', size=11},
            bg = {alpha=0},
            flags = {draggable=false},
        })
        bt:text('\\cs(94,160,255)'..def.label..'\\cr')
        bt:show()
        table.insert(settings_ui.columns, bt)
        table.insert(settings_ui.column_data, {{action=def.action}})
        local bw, bh = estimate_text_size(def.label, 11)
        btn_x = btn_x + bw + SETTINGS_COL_GAP
        btn_h = math.max(btn_h, bh)
    end
    settings_ui.content_right = math.max(settings_ui.content_right, btn_x - SETTINGS_COL_GAP)
    grid_y = grid_y + btn_h + 8
    settings_scroll_begin(per_col * (UI_COMPACT and 1 or 2), UI_COMPACT and 1 or 2)
    for col = 1, num_cols do
        local col_spells = {}
        local lines = L{}
        for row = 1, per_col do
            local idx = (col-1)*per_col + row
            local entry = spells[idx]
            if entry then
                local checked = settings_state.selection[settings_state.active_main][entry.name]
                lines:append(checked and ('\\cs(46,204,113)[✓] '..entry.name..'\\cr') or ('[ ] '..entry.name))
                table.insert(col_spells, entry)
                if not UI_COMPACT then
                    lines:append('')
                    table.insert(col_spells, {name=nil})
                end
            end
        end
        lines, col_spells = settings_scroll_slice(lines, col_spells)
        local text_str = lines:concat('\n')
        local t = texts.new({
            pos = {x = col_x, y = grid_y},
            text = {font='Segoe UI Symbol', size=11},
            bg = {alpha=0},
            flags = {draggable=false},
        })
        t:text(text_str)
        t:show()
        table.insert(settings_ui.columns, t)
        table.insert(settings_ui.column_data, col_spells)
        local w, h = estimate_text_size(text_str, 11)
        max_col_h = math.max(max_col_h, h)
        col_x = col_x + w + SETTINGS_COL_GAP
    end
    max_col_h = max_col_h + add_scroll_controls(gx(), grid_y + max_col_h + 4)
    settings_ui.content_right = math.max(settings_ui.content_right, col_x - SETTINGS_COL_GAP)
    settings_ui.grid_bottom_y = grid_y + max_col_h
    position_settings_footer()
    resize_settings_backdrop()
end

-- Function: rebuild_settings_sub_tabs
-- Description: Destroys and rebuilds the sub-tab row for whichever main
--   tab is currently active. Special-cases Ninjutsu (renders the
--   toolbag-use checkbox above the sub-tabs) and Singing (renders the
--   instrument-tracking checkboxes above the sub-tabs); "Globals",
--   "Main", and "Help" have no sub-tabs at all. Selects the
--   alphabetically-first sub-tab as active, then cascades into
--   rebuild_settings_grid() to render its content.
-- Parameters: none
-- Returns: none
-- Word-wraps a note to at most max_chars per line so a long sentence can't
-- stretch the whole panel's width.
function wrap_note(str, max_chars)
    local lines, line = {}, ''
    for word in str:gmatch('%S+') do
        if #line > 0 and #line + 1 + #word > max_chars then
            lines[#lines + 1] = line
            line = word
        else
            line = (#line > 0) and (line..' '..word) or word
        end
    end
    if #line > 0 then lines[#lines + 1] = line end
    return table.concat(lines, '\n')
end
NOTE_WRAP_CHARS = 52

function rebuild_settings_sub_tabs()
    -- The drag cache holds references to these objects; drop it so the next
    -- frame can't call :pos() on a destroyed texts object (texts.lua 'm' nil).
    drag_offsets_cache = nil
    for _, t in pairs(settings_ui.sub_tabs) do t:destroy() end
    settings_ui.sub_tabs = {}
    if settings_ui.singing_options then
        for _, t in pairs(settings_ui.singing_options) do t:destroy() end
        settings_ui.singing_options = nil
    end
    if settings_ui.ninjutsu_options then
        for _, t in pairs(settings_ui.ninjutsu_options) do t:destroy() end
        settings_ui.ninjutsu_options = nil
    end
    local sub_y = settings_ui.tabs_y + settings_ui.tab_row_h + 10

    if settings_state.active_main == "Ninjutsu" then
        settings_ui.ninjutsu_options = {}
        local checked = addon_state.use_toolbags
        local display = (checked and '\\cs(46,204,113)[✓] Allow Ninja Tool Toolbag Use\\cr' or '[ ] Allow Ninja Tool Toolbag Use')
        local check_t = texts.new({pos={x=gx(), y=sub_y}, text={font='Segoe UI Symbol', size=11}, bg={alpha=0}, flags={draggable=false}})
        check_t:text(display)
        check_t:show()
        local check_w, check_h = estimate_text_size(display, 11)
        settings_ui.ninjutsu_options.toolbags = check_t

        local note_str = wrap_note("Checking this allows skillup to open a Toolbag to unpack the needed tool when you don't have the loose ninja tool in your inventory.", NOTE_WRAP_CHARS)
        local note_y = sub_y + check_h + 4
        local note_t = texts.new({pos={x=gx(), y=note_y}, text={font='Segoe UI Symbol', size=9}, bg={alpha=0}, flags={draggable=false}})
        note_t:text('\\cs(150,155,165)'..note_str..'\\cr')
        note_t:show()
        local note_w, note_h = estimate_text_size(note_str, 9)
        settings_ui.ninjutsu_options.note = note_t

        settings_ui.content_right = math.max(settings_ui.content_right, gx() + check_w, gx() + note_w)
        sub_y = note_y + note_h + 10
    end

    if settings_state.active_main == "Singing" then
        settings_ui.singing_options = {}
        local wind_checked = addon_state.track_wind_instrument
        local string_checked = addon_state.track_string_instrument
        local wind_display = (wind_checked and '\\cs(46,204,113)[✓] Track Wind Instrument\\cr' or '[ ] Track Wind Instrument')
        local string_display = (string_checked and '\\cs(46,204,113)[✓] Track String Instrument\\cr' or '[ ] Track String Instrument')
        local wind_t = texts.new({pos={x=gx(), y=sub_y}, text={font='Segoe UI Symbol', size=11}, bg={alpha=0}, flags={draggable=false}})
        wind_t:text(wind_display)
        wind_t:show()
        local wind_w = estimate_text_size(wind_display, 11)
        local string_t = texts.new({pos={x=gx() + wind_w + 20, y=sub_y}, text={font='Segoe UI Symbol', size=11}, bg={alpha=0}, flags={draggable=false}})
        string_t:text(string_display)
        string_t:show()
        local string_w, opt_h = estimate_text_size(string_display, 11)
        settings_ui.singing_options.wind = wind_t
        settings_ui.singing_options.string = string_t

        local note_str = wrap_note("Skillup no longer auto-swaps instruments -- equip the matching instrument yourself, or a checked skill here will never cap.", NOTE_WRAP_CHARS)
        local note_y = sub_y + opt_h + 4
        local note_t = texts.new({pos={x=gx(), y=note_y}, text={font='Segoe UI Symbol', size=9}, bg={alpha=0}, flags={draggable=false}})
        note_t:text('\\cs(150,155,165)'..note_str..'\\cr')
        note_t:show()
        local note_w, note_h = estimate_text_size(note_str, 9)
        settings_ui.singing_options.note = note_t

        settings_ui.content_right = math.max(settings_ui.content_right, gx() + wind_w + 20 + string_w, gx() + note_w)
        sub_y = note_y + note_h + 10
    end

    if settings_state.active_main == "Globals" or settings_state.active_main == "Main" or settings_state.active_main == "Help" then
        settings_state.active_sub = nil
        settings_ui.sub_names = nil
        settings_ui.subtabs_bottom_y = sub_y
        layout_left_menu()
        rebuild_settings_grid()
        return
    end
    local sub_names = sorted_sub_tab_names(settings_state.active_main)
    settings_state.active_sub = sub_names[1]
    -- Sub-categories are sub-menu items under the active main tab in the left
    -- menu (positioned by layout_left_menu), not a row above the list.
    settings_ui.sub_tab_width = settings_ui.menu_w - SETTINGS_TAB_GAP - settings_ui.sub_indent + 8
    settings_ui.sub_tab_height = math.floor(settings_ui.tab_pitch)
    for i, sub_name in ipairs(sub_names) do
        local display = sub_name == settings_state.active_sub and ('\\cs(94,160,255)'..sub_name..'\\cr') or sub_name
        local t = texts.new({
            pos = {x = settings_origin_x, y = settings_origin_y},
            text = {font='Segoe UI Symbol', size=13},
            bg = {alpha=0},
            flags = {draggable=false},
        })
        t:text(display)
        t:show()
        settings_ui.sub_tabs[sub_name] = t
    end
    settings_ui.sub_names = sub_names
    settings_ui.subtabs_bottom_y = sub_y
    layout_left_menu()
    rebuild_settings_grid()
end

-- Function: layout_left_menu
-- Description: Positions the left-hand menu: every main tab in one column,
--   with the active tab's sub-categories listed (indented) directly beneath
--   it, plus both highlight rectangles. Records menu_bottom_y so the panel
--   is at least as tall as the menu.
function layout_left_menu()
    local pitch = settings_ui.tab_pitch
    local y = settings_ui.tabs_y
    local has_subs = settings_state.active_main ~= "Main" and settings_state.active_main ~= "Globals" and settings_state.active_main ~= "Help"
    settings_ui.sub_tab_highlight:hide()
    for _, category in ipairs(SETTINGS_MAIN_TABS) do
        local t = settings_ui.main_tabs[category]
        t:pos(settings_origin_x, y)
        if category == settings_state.active_main then
            settings_ui.main_tab_highlight:pos(settings_origin_x - 4, y - 2)
        end
        y = y + pitch
        if category == settings_state.active_main and has_subs and settings_ui.sub_names then
            for _, sub_name in ipairs(settings_ui.sub_names) do
                local st = settings_ui.sub_tabs[sub_name]
                if st then
                    local sx = settings_origin_x + settings_ui.sub_indent
                    st:pos(sx, y)
                    if sub_name == settings_state.active_sub then
                        settings_ui.sub_tab_highlight:pos(sx - 4, y - 2)
                        settings_ui.sub_tab_highlight:size(settings_ui.sub_tab_width, settings_ui.sub_tab_height)
                        settings_ui.sub_tab_highlight:show()
                    end
                end
                y = y + pitch
            end
        end
    end
    settings_ui.menu_bottom_y = y
end

-- Function: select_settings_main_tab
-- Description: Switches the active main tab, recoloring the newly-
--   active tab's text and moving the single main-tab highlight
--   rectangle to sit behind it, then cascades into
--   rebuild_settings_sub_tabs() to rebuild everything below.
-- Parameters:
--   category (string) - the tab name to switch to, e.g. "Healing" or
--     "Globals"
-- Returns: none
function select_settings_main_tab(category)
    if category == "Help" then
        show_help_window()   -- Help is a separate closable window, not a tab
        return
    end
    settings_state.active_main = category
    settings_state.scroll_row = 0
    for cat, t in pairs(settings_ui.main_tabs) do
        t:text(cat == category and ('\\cs(94,160,255)'..cat..'\\cr') or cat)
        if cat == category then
            local tx, ty = t:pos()
            settings_ui.main_tab_highlight:pos(tx - 4, ty - 2)
        end
    end
    rebuild_settings_sub_tabs()
end

-- Function: select_settings_sub_tab
-- Description: Switches the active sub-tab within the current category,
--   recoloring it and moving the sub-tab highlight rectangle, then
--   cascades into rebuild_settings_grid() to rebuild the spell checkbox
--   columns for it.
-- Parameters:
--   sub_name (string) - the sub-tab name to switch to, e.g. "Cure" or
--     "Offensive"
-- Returns: none
function select_settings_sub_tab(sub_name)
    settings_state.active_sub = sub_name
    settings_state.scroll_row = 0
    for name, t in pairs(settings_ui.sub_tabs) do
        t:text(name == sub_name and ('\\cs(94,160,255)'..name..'\\cr') or name)
        if name == sub_name then
            local tx, ty = t:pos()
            settings_ui.sub_tab_highlight:pos(tx - 4, ty - 2)
        end
    end
    rebuild_settings_grid()
end

-- Function: toggle_settings_spell
-- Description: Toggles whether a spell is checked in the active
--   category's working selection, marks settings as unsaved, and
--   refreshes both the unsaved indicator and the grid display.
-- Parameters:
--   spell_name (string) - the localized spell name to toggle
-- Returns: none (mutates settings_state.selection)
function toggle_settings_spell(spell_name)
    local sel = settings_state.selection[settings_state.active_main]
    sel[spell_name] = not sel[spell_name] or nil
    settings_state.unsaved_changes = true
    refresh_unsaved_indicator()
    rebuild_settings_grid()
end

-- Function: set_page_spells
-- Description: Checks or unchecks every spell on the currently shown
--   page (active main tab + active sub-tab) only -- other pages and
--   categories are untouched.
-- Parameters:
--   checked (boolean) - true to select all, false to deselect all
-- Returns: none (mutates settings_state.selection)
function set_page_spells(checked)
    local sel = settings_state.selection[settings_state.active_main]
    local lib = settings_state.library and settings_state.library[settings_state.active_main]
    local spells = (lib and lib[settings_state.active_sub]) or {}
    if not sel then return end
    for _, entry in ipairs(spells) do
        sel[entry.name] = checked or nil
    end
    settings_state.unsaved_changes = true
    refresh_unsaved_indicator()
    rebuild_settings_grid()
end

-- Function: create_settings_ui
-- Description: Builds the entire settings panel from scratch: border,
--   backdrop, header shading, separator lines, title, output window,
--   hide button, main tabs and their highlight, and the Save/Cancel/
--   footer-notice row. Called once on addon load, and again by the
--   periodic UI refresh (see UI_REFRESH_INTERVAL) if that's enabled.
--   Cascades into rebuild_settings_sub_tabs() at the end to build
--   everything below the tab row for whichever tab is active.
-- Parameters: none
-- Returns: none
function create_settings_ui()
    settings_ui.content_right = settings_origin_x

    
    settings_ui.border = images.new({
        pos = {x = settings_origin_x - SETTINGS_PAD - 3, y = settings_origin_y - SETTINGS_PAD - 3},
        size = {width = 400, height = 300},
        draggable = false,
    })
    settings_ui.border:color(88, 101, 242)
    settings_ui.border:alpha(255)
    settings_ui.border:show()

    
    settings_ui.backdrop = images.new({
        pos = {x = settings_origin_x - SETTINGS_PAD, y = settings_origin_y - SETTINGS_PAD},
        size = {width = 400, height = 300},
        draggable = true,
    })
    settings_ui.backdrop:color(26, 28, 34)
    settings_ui.backdrop:alpha(255)
    settings_ui.backdrop:show()

    
    settings_ui.header_panel = images.new({
        pos = {x = settings_origin_x - SETTINGS_PAD, y = settings_origin_y - SETTINGS_PAD},
        size = {width = 400, height = 60},
        draggable = false,
    })
    settings_ui.header_panel:color(40, 44, 54)
    settings_ui.header_panel:alpha(255)
    settings_ui.header_panel:show()

    -- Separator lines between sections (tabs/sub-tabs/grid/footer).
    -- Created now so they render on top of the backdrop; positioned and
    -- sized later in resize_settings_backdrop() once section boundaries
    -- are known. Muted slate instead of the old gold.
    settings_ui.sep_tabs = images.new({pos={x=0,y=0}, size={width=10,height=2}, draggable=false})
    settings_ui.sep_tabs:color(70, 75, 90)
    settings_ui.sep_tabs:show()
    settings_ui.sep_subtabs = images.new({pos={x=0,y=0}, size={width=10,height=2}, draggable=false})
    settings_ui.sep_subtabs:color(70, 75, 90)
    settings_ui.sep_subtabs:show()
    settings_ui.sep_footer = images.new({pos={x=0,y=0}, size={width=10,height=2}, draggable=false})
    settings_ui.sep_footer:color(70, 75, 90)
    settings_ui.sep_footer:show()

    local title_str = 'Skill-Up Spell Settings'
    settings_ui.title = texts.new({
        pos = {x = settings_origin_x, y = settings_origin_y},
        text = {font='Segoe UI Symbol', size=14},
        bg = {alpha=0},
        flags = {draggable=false},
    })
    settings_ui.title:text(title_str)
    settings_ui.title:show()
    local title_w, title_h = estimate_text_size(title_str, 14)
    settings_ui.content_right = math.max(settings_ui.content_right, settings_origin_x + title_w)

    -- Start / Stop live in the header, right after the title.
    local start_str, stop_str = '[ Start ]', '[ Stop ]'
    settings_ui.start_button = texts.new({pos = {x = settings_origin_x + title_w + 24, y = settings_origin_y + 1}, text = {font='Segoe UI Symbol', size=13}, bg = {alpha=0}, flags = {draggable=false}})
    settings_ui.start_button:text('\\cs(46,204,113)'..start_str..'\\cr')
    settings_ui.start_button:show()
    local start_w = estimate_text_size(start_str, 13)
    settings_ui.stop_button = texts.new({pos = {x = settings_origin_x + title_w + 24 + start_w + 12, y = settings_origin_y + 1}, text = {font='Segoe UI Symbol', size=13}, bg = {alpha=0}, flags = {draggable=false}})
    settings_ui.stop_button:text('\\cs(231,76,60)'..stop_str..'\\cr')
    settings_ui.stop_button:show()
    local stop_w = estimate_text_size(stop_str, 13)
    settings_ui.content_right = math.max(settings_ui.content_right, settings_origin_x + title_w + 24 + start_w + 12 + stop_w + 90)

    -- Persistent output status display (Main tab's right side). Created
    -- once and updated via :text() only -- never destroyed/recreated on
    -- refresh -- to avoid flicker on the periodic status update.
    settings_ui.output_window = texts.new({
        pos = {x = 0, y = 0},
        text = {font='Segoe UI Symbol', size=11},
        bg = {alpha=0},
        flags = {draggable=false},
    })
    settings_ui.output_window:hide()

    -- Hide/minimize button, top-right corner. Positioned in
    -- resize_settings_backdrop() once the panel's actual width is known.
    settings_ui.hide_button = texts.new({
        pos = {x = 0, y = 0},
        text = {font='Segoe UI Symbol', size=13},
        bg = {alpha=0},
        flags = {draggable=false},
    })
    settings_ui.hide_button:text('\\cs(231,76,60)[X]\\cr')
    settings_ui.hide_button:show()

    -- Resize grip, bottom-right corner (positioned by resize_settings_backdrop).
    -- Drag up/down = rows shown, left/right = minimum width.
    settings_ui.grip = texts.new({
        pos = {x = 0, y = 0},
        text = {font='Segoe UI Symbol', size=13},
        bg = {alpha=0},
        flags = {draggable=false},
    })
    settings_ui.grip:text('\\cs(150,155,165)◢\\cr')
    settings_ui.grip:show()

    settings_ui.tabs_y = settings_origin_y + title_h + 8
    settings_ui.main_tabs = {}
    -- All tabs use the width of the longest name, so they line up evenly
    -- instead of each being sized to its own text.
    local max_tab_w, max_tab_h = 0, 0
    for _, category in ipairs(SETTINGS_MAIN_TABS) do
        local w, h = estimate_text_size(category, 13)
        max_tab_w = math.max(max_tab_w, w)
        max_tab_h = math.max(max_tab_h, h)
    end
    -- One highlight rectangle, moved behind whichever tab is active,
    -- instead of one background image per tab (13 static images for
    -- something only one of which is ever visually "on" at a time --
    -- also meaningfully fewer objects to reposition while dragging).
    settings_ui.main_tab_highlight_w = max_tab_w + 8
    settings_ui.main_tab_highlight_h = max_tab_h + 4
    settings_ui.main_tab_highlight = images.new({
        pos = {x = settings_origin_x - 4, y = settings_origin_y - 2},
        size = {width = settings_ui.main_tab_highlight_w, height = settings_ui.main_tab_highlight_h},
        draggable = false,
    })
    settings_ui.main_tab_highlight:color(26, 28, 34)
    settings_ui.main_tab_highlight:alpha(255)
    settings_ui.main_tab_highlight:show()
    -- Sub-tab highlight, same idea -- one persistent image, resized and
    -- repositioned as needed since sub-tab widths vary by category.
    settings_ui.sub_tab_highlight = images.new({
        pos = {x = settings_origin_x - 4, y = settings_origin_y - 2},
        size = {width = 60, height = 20},
        draggable = false,
    })
    settings_ui.sub_tab_highlight:color(26, 28, 34)
    settings_ui.sub_tab_highlight:alpha(255)
    settings_ui.sub_tab_highlight:hide()
    -- Main tabs: one vertical menu on the left; everything else sits to its right.
    local row_gap = 2
    local tab_pitch = max_tab_h * 0.85 + row_gap   -- tighter than the estimate; text is ~20px tall
    settings_ui.tab_pitch = tab_pitch
    settings_ui.sub_indent = 14
    local max_menu_w = max_tab_w
    for _, category in ipairs(SETTINGS_MAIN_TABS) do
        if category ~= "Main" and category ~= "Globals" and category ~= "Help"
            and settings_state.library and settings_state.library[category] then
            for _, sub_name in ipairs(sorted_sub_tab_names(category)) do
                max_menu_w = math.max(max_menu_w, settings_ui.sub_indent + (estimate_text_size(sub_name, 13)))
            end
        end
    end
    settings_ui.menu_w = max_menu_w + SETTINGS_TAB_GAP
    settings_ui.main_tab_highlight_h = math.floor(tab_pitch)
    settings_ui.main_tab_highlight:size(settings_ui.main_tab_highlight_w, settings_ui.main_tab_highlight_h)
    local tab_x = settings_origin_x
    local tab_y = settings_ui.tabs_y
    for i, category in ipairs(SETTINGS_MAIN_TABS) do
        if category == settings_state.active_main then
            settings_ui.main_tab_highlight:pos(tab_x - 4, tab_y - 2)
        end
        local display = category == settings_state.active_main and ('\\cs(94,160,255)'..category..'\\cr') or category
        local t = texts.new({
            pos = {x = tab_x, y = tab_y},
            text = {font='Segoe UI Symbol', size=13},
            bg = {alpha=0},
            flags = {draggable=false},
        })
        t:text(display)
        t:show()
        settings_ui.main_tabs[category] = t
        tab_y = tab_y + tab_pitch
    end
    settings_ui.menu_bottom_y = tab_y
    settings_ui.content_right = math.max(settings_ui.content_right, gx() + 200)
    -- The tabs no longer form a row above the sub-tabs, so the header band
    -- ends just above the first tab (-9) and sub-tabs start level with it.
    settings_ui.tab_row_h = -9

    settings_ui.save_button = texts.new({pos={x=0,y=0}, text={font='Segoe UI Symbol', size=13}, bg={alpha=0}, flags={draggable=false}})
    settings_ui.save_button:text('\\cs(46,204,113)[ Save ]\\cr')
    settings_ui.save_button:show()

    settings_ui.cancel_button = texts.new({pos={x=0,y=0}, text={font='Segoe UI Symbol', size=13}, bg={alpha=0}, flags={draggable=false}})
    settings_ui.cancel_button:text('\\cs(231,76,60)[ Cancel ]\\cr')
    settings_ui.cancel_button:show()

    settings_ui.footer_notice = texts.new({pos={x=0,y=0}, text={font='Segoe UI Symbol', size=13}, bg={alpha=0}, flags={draggable=false}})
    settings_ui.footer_notice:hide()

    rebuild_settings_sub_tabs()  -- cascades: sub-tabs -> grid -> footer -> backdrop resize
end

-- Function: serialize_spell_names
-- Description: Converts a list of spell names into a sorted, escaped
--   Lua T{...} literal string, ready to write directly into
--   settings.lua.
-- Parameters:
--   names (table) - a list of spell name strings
-- Returns: string - a Lua source literal, e.g. "T{'Cure','Cure II'}"
function serialize_spell_names(names)
    local sorted = {}
    for _, n in ipairs(names) do table.insert(sorted, n) end
    table.sort(sorted)
    local parts = {}
    for _, name in ipairs(sorted) do
        table.insert(parts, "'"..name:gsub("'", "\\'").."'")
    end
    return 'T{'..table.concat(parts, ',')..'}'
end

-- Function: save_settings_file
-- Description: Commits the working spell selections into the live
--   in-memory user_settings (so the change takes effect immediately,
--   no reload needed) and rewrites this character's settings.lua so it
--   persists across restarts. This regenerates the whole file -- any
--   hand-added comments beyond the standard header won't survive a
--   save from this UI. If skillup was running when Save was clicked,
--   stops it first and restarts the same category afterward so it
--   picks up the freshly-saved spell list.
-- Parameters: none
-- Returns: boolean - true if the file was written successfully, false
--   if it couldn't be opened for writing
function save_settings_file()
    local was_running = skilluprun
    local running_category = rotation_state.skillup_type
    if was_running then
        self_command('skillstop')
    end
    for _, category in ipairs(SETTINGS_MAIN_TABS) do
        if category ~= "Globals" and category ~= "Main" and category ~= "Help" then
            local names = {}
            for name, checked in pairs(settings_state.selection[category]) do
                if checked then table.insert(names, name) end
            end
            table.sort(names)
            local list = T{}
            for _, name in ipairs(names) do list:append(name) end
            user_settings.user_spells[category] = list
        end
    end

    local lines = {}
    table.insert(lines, "-- ============================================================")
    table.insert(lines, "-- SkillUp addon -- player settings")
    table.insert(lines, "-- ============================================================")
    table.insert(lines, "-- Regenerated by the in-game Settings menu (Toggle Menu -> Settings).")
    table.insert(lines, "-- Hand-editing this file still works too -- //lua reload skillup")
    table.insert(lines, "-- after changing it. Saving from the in-game menu will overwrite")
    table.insert(lines, "-- any comments you've added here, beyond this header.")
    table.insert(lines, "")
    table.insert(lines, "user_settings = {")
    table.insert(lines, "    user_spells = {")
    for _, category in ipairs(SETTINGS_MAIN_TABS) do
        if category ~= "Globals" and category ~= "Main" and category ~= "Help" then
            local names = {}
            for _, n in ipairs(user_settings.user_spells[category]) do table.insert(names, n) end
            table.insert(lines, "        "..category.." = "..serialize_spell_names(names)..",")
        end
    end
    local offensive_names = {}
    for _, n in ipairs(user_settings.user_spells.Offensive or T{}) do table.insert(offensive_names, n) end
    table.insert(lines, "        Offensive = "..serialize_spell_names(offensive_names)..",")
    table.insert(lines, "    },")
    table.insert(lines, "    save_settings = "..tostring(user_settings.save_settings)..",")
    table.insert(lines, "    mp_ws_threshold = "..tostring(user_settings.mp_ws_threshold)..",")
    for _, def in ipairs(GLOBAL_TOGGLE_DEFS) do
        table.insert(lines, "    "..def.field.." = "..tostring(addon_state[def.field])..",")
    end
    for _, def in ipairs(SINGING_TRACK_DEFS) do
        table.insert(lines, "    "..def.field.." = "..tostring(addon_state[def.field])..",")
    end
    table.insert(lines, "    use_toolbags = "..tostring(addon_state.use_toolbags)..",")
    table.insert(lines, "    periodic_ui_refresh = "..tostring(addon_state.periodic_ui_refresh)..",")
    table.insert(lines, "}")

    local dir = windower.addon_path..'data/'..tostring(windower.ffxi.get_player() and windower.ffxi.get_player().name)
    ensure_dir_path(dir)
    local path = dir..'/settings.lua'
    local file, err = io.open(path, 'w')
    if not file then
        windower.add_to_chat(167, 'save_settings_file: failed to open '..path..' for writing -- '..tostring(err))
        return false
    end
    file:write(table.concat(lines, '\n')..'\n')
    file:close()
    windower.add_to_chat(123, 'Settings saved to '..path)
    if was_running then
        -- Restart the same category so the rotation rebuilds from the
        -- spell list we just saved -- otherwise it'd keep running with
        -- whatever list was active before Save was clicked.
        windower.add_to_chat(123, 'Restarting '..running_category..' skill-up with the updated spell list.')
        self_command('start '..running_category)
    end
    rebuild_settings_grid()
    return true
end

-- Function: handle_settings_click
-- Description: The full click dispatcher for the settings panel.
--   Checks, in order: the hide button, main tabs, sub-tabs, Singing/
--   Ninjutsu inline option checkboxes, grid column entries (category
--   checkboxes and toggle buttons on Main/Globals/Help, spell
--   checkboxes on every other tab), and finally Save/Cancel.
-- Parameters:
--   x (number) - the click's screen X coordinate
--   y (number) - the click's screen Y coordinate
-- Returns: none
function handle_settings_click(x, y)
    if settings_state.hidden then return end
    if settings_ui.hide_button and settings_ui.hide_button:hover(x, y) then
        hide_settings_panel()
        return
    end
    if settings_ui.start_button and settings_ui.start_button:hover(x, y) then
        self_command('startqueue')
        updatedisplay()
        if settings_state.active_main == "Main" then rebuild_settings_grid() end
        return
    end
    if settings_ui.stop_button and settings_ui.stop_button:hover(x, y) then
        self_command('skillstop')
        updatedisplay()
        if settings_state.active_main == "Main" then rebuild_settings_grid() end
        return
    end
    for category, t in pairs(settings_ui.main_tabs) do
        if point_in_padded_bounds(t, x, y, settings_ui.main_tab_highlight_w, settings_ui.main_tab_highlight_h) then
            select_settings_main_tab(category)
            return
        end
    end
    for sub_name, t in pairs(settings_ui.sub_tabs) do
        if point_in_padded_bounds(t, x, y, settings_ui.sub_tab_width, settings_ui.sub_tab_height) then
            select_settings_sub_tab(sub_name)
            return
        end
    end
    if settings_ui.singing_options then
        if settings_ui.singing_options.wind:hover(x, y) then
            self_command('settrackwind')
            rebuild_settings_sub_tabs()
            return
        end
        if settings_ui.singing_options.string:hover(x, y) then
            self_command('settrackstring')
            rebuild_settings_sub_tabs()
            return
        end
    end
    if settings_ui.ninjutsu_options then
        if settings_ui.ninjutsu_options.toolbags:hover(x, y) then
            self_command('settoolbags')
            rebuild_settings_sub_tabs()
            return
        end
    end
    for col_idx, t in ipairs(settings_ui.columns) do
        if t:hover(x, y) then
            local entries = settings_ui.column_data[col_idx]
            local tw, th = texts.extents(t)
            local col_x, col_y = t:pos()
            if th > 0 and #entries > 0 then
                local line_h = th / #entries
                local row = math.floor((y - col_y) / line_h) + 1
                local entry = entries[row]
                if entry then
                    if entry.action == 'page_prev' then
                        settings_scroll_by(-UI_ROWS)
                    elseif entry.action == 'page_next' then
                        settings_scroll_by(UI_ROWS)
                    elseif settings_state.active_main == "Globals" or settings_state.active_main == "Main" or settings_state.active_main == "Help" then
                        if entry.category then
                            addon_state.queue_selected[entry.category] = not addon_state.queue_selected[entry.category] or nil
                            rebuild_settings_grid()
                        elseif entry.command then
                            self_command(entry.command)
                            updatedisplay()
                            rebuild_settings_grid()
                        end
                    else
                        if entry.action == 'select_all' then
                            set_page_spells(true)
                        elseif entry.action == 'deselect_all' then
                            set_page_spells(false)
                        elseif entry.name then
                            toggle_settings_spell(entry.name)
                        end
                    end
                end
            end
            return
        end
    end
    if settings_ui.save_button:hover(x, y) then
        save_settings_file()
        settings_state.unsaved_changes = false
        show_footer_notice('Saved!', 46, 204, 113)
        return
    end
    if settings_ui.cancel_button:hover(x, y) then
        -- Discard unsaved spell-selection changes by reloading from
        -- whatever's currently persisted, and refresh the visible tab.
        init_settings_selection()
        rebuild_settings_grid()
        settings_state.unsaved_changes = false
        show_footer_notice('Canceled', 231, 76, 60)
        return
    end
end

-- Moves every settings UI element by the same delta -- used when the
-- title (the drag handle) is dragged, so the whole panel moves as one
-- unit even though each piece is a separate Windower primitive.
-- Hides the whole panel (not destroyed -- just hidden, so showing it
-- again doesn't need a full rebuild). //skillup hide, or the [X] button.
-- Function: hide_settings_panel
-- Description: Hides every settings UI object without destroying any of
--   them, so showing the panel again is instant with no rebuild needed.
--   Triggered by the [X] button or //skillup hide.
-- Parameters: none
-- Returns: none
function hide_settings_panel()
    local function hide(obj) if obj then obj:hide() end end
    hide(settings_ui.border)
    hide(settings_ui.backdrop)
    hide(settings_ui.header_panel)
    hide(settings_ui.sep_tabs)
    hide(settings_ui.sep_subtabs)
    hide(settings_ui.sep_footer)
    hide(settings_ui.title)
    hide(settings_ui.output_window)
    hide(settings_ui.hide_button)
    hide(settings_ui.grip)
    hide(settings_ui.start_button)
    hide(settings_ui.stop_button)
    for _, t in pairs(settings_ui.main_tabs) do hide(t) end
    hide(settings_ui.main_tab_highlight)
    for _, t in pairs(settings_ui.sub_tabs) do hide(t) end
    hide(settings_ui.sub_tab_highlight)
    if settings_ui.singing_options then
        for _, t in pairs(settings_ui.singing_options) do hide(t) end
    end
    if settings_ui.ninjutsu_options then
        for _, t in pairs(settings_ui.ninjutsu_options) do hide(t) end
    end
    for _, t in ipairs(settings_ui.columns) do hide(t) end
    hide(settings_ui.save_button)
    hide(settings_ui.footer_notice)
    hide(settings_ui.cancel_button)
    settings_state.hidden = true
end

-- Function: show_settings_panel
-- Description: Shows the panel again after being hidden. Re-shows the
--   persistent pieces directly, then lets rebuild_settings_sub_tabs()
--   re-derive which tab-specific elements (sub-tabs, columns, output
--   window) should be visible for whichever tab is currently active,
--   rather than tracking that separately. Triggered by //skillup show.
-- Parameters: none
-- Returns: none
function show_settings_panel()
    local function show(obj) if obj then obj:show() end end
    show(settings_ui.border)
    show(settings_ui.backdrop)
    show(settings_ui.header_panel)
    show(settings_ui.sep_tabs)
    show(settings_ui.sep_subtabs)
    show(settings_ui.sep_footer)
    show(settings_ui.title)
    show(settings_ui.hide_button)
    show(settings_ui.grip)
    show(settings_ui.start_button)
    show(settings_ui.stop_button)
    for _, t in pairs(settings_ui.main_tabs) do show(t) end
    show(settings_ui.main_tab_highlight)
    show(settings_ui.save_button)
    show(settings_ui.cancel_button)
    settings_state.hidden = false
    rebuild_settings_sub_tabs()
end

-- Function: build_drag_offsets_cache
-- Description: Captures every settings UI element's offset from the
--   current origin, once at the start of a drag session, so every
--   subsequent frame of that same drag can reposition everything with a
--   single setter call (no getter) per element instead of a getter+
--   setter round trip -- this was the fix for text objects visibly
--   lagging behind the backdrop during a drag.
-- Parameters: none
-- Returns: table - a cache of {key = {obj, dx, dy}} entries for every
--   trackable element, ready to pass to apply_drag_offsets_cache()
function build_drag_offsets_cache()
    local cache = {}
    local function record(key, obj)
        if not obj then return end
        local x, y = obj:pos()
        cache[key] = {obj=obj, dx=x-settings_origin_x, dy=y-settings_origin_y}
    end
    record('border', settings_ui.border)
    -- backdrop is the drag driver -- already moved by the OS-level drag,
    -- don't reposition it again.
    record('header_panel', settings_ui.header_panel)
    record('sep_tabs', settings_ui.sep_tabs)
    record('sep_subtabs', settings_ui.sep_subtabs)
    record('sep_footer', settings_ui.sep_footer)
    record('title', settings_ui.title)
    record('hide_button', settings_ui.hide_button)
    record('grip', settings_ui.grip)
    record('start_button', settings_ui.start_button)
    record('stop_button', settings_ui.stop_button)
    record('main_tab_highlight', settings_ui.main_tab_highlight)
    record('sub_tab_highlight', settings_ui.sub_tab_highlight)
    for id, t in pairs(settings_ui.main_tabs) do record('mt_'..id, t) end
    for id, t in pairs(settings_ui.sub_tabs) do record('st_'..id, t) end
    if settings_ui.singing_options then
        for id, t in pairs(settings_ui.singing_options) do record('sing_'..id, t) end
    end
    if settings_ui.ninjutsu_options then
        for id, t in pairs(settings_ui.ninjutsu_options) do record('nin_'..id, t) end
    end
    for i, t in ipairs(settings_ui.columns) do record('col_'..i, t) end
    record('save_button', settings_ui.save_button)
    record('footer_notice', settings_ui.footer_notice)
    record('cancel_button', settings_ui.cancel_button)
    record('output_window', settings_ui.output_window)
    return cache
end

-- Function: apply_drag_offsets_cache
-- Description: Repositions every cached element via a single setter
--   call each (no getters), and shifts the stored ABSOLUTE coordinates
--   (content_right, tabs_y, etc. -- bookkeeping numbers, not positioned
--   objects) by the same delta. Skipping that second part would leave
--   them stale, so any rebuild triggered mid-drag (e.g. hovering a tab)
--   would recompute sizes against the new origin combined with old
--   values, visibly separating the title/tabs from the rest of the panel.
-- Parameters:
--   cache (table) - the cache built by build_drag_offsets_cache()
--   dx (number) - how far the origin moved on the X axis this frame
--   dy (number) - how far the origin moved on the Y axis this frame
-- Returns: none
function apply_drag_offsets_cache(cache, dx, dy)
    for _, entry in pairs(cache) do
        -- Safety net: if an object was destroyed behind our back, discard the
        -- cache (it is rebuilt next frame) instead of raising a Lua error.
        local ok = pcall(entry.obj.pos, entry.obj, settings_origin_x + entry.dx, settings_origin_y + entry.dy)
        if not ok then
            drag_offsets_cache = nil
            break
        end
    end
    settings_ui.content_right = settings_ui.content_right + dx
    if settings_ui.tabs_y then settings_ui.tabs_y = settings_ui.tabs_y + dy end
    if settings_ui.subtabs_bottom_y then settings_ui.subtabs_bottom_y = settings_ui.subtabs_bottom_y + dy end
    if settings_ui.grid_bottom_y then settings_ui.grid_bottom_y = settings_ui.grid_bottom_y + dy end
    if settings_ui.footer_bottom_y then settings_ui.footer_bottom_y = settings_ui.footer_bottom_y + dy end
end

-- Function: handle_settings_hover
-- Description: Handles mouse-move events over the settings panel,
--   determining which (if any) clickable row is currently hovered and
--   updating the hover-highlight color. Only rebuilds the visible tab
--   when the hovered target actually changes (not on every mouse-move
--   pixel), since a rebuild recreates texts objects rather than cheaply
--   updating an existing one.
-- Parameters:
--   x (number) - the cursor's current screen X coordinate
--   y (number) - the cursor's current screen Y coordinate
-- Returns: none
last_hovered_settings_id = nil
function handle_settings_hover(x, y)
    if settings_state.hidden then return end
    local hovered_id = nil
    for col_idx, t in ipairs(settings_ui.columns) do
        if t:hover(x, y) then
            local entries = settings_ui.column_data[col_idx]
            local tw, th = texts.extents(t)
            local col_x, col_y = t:pos()
            if th > 0 and #entries > 0 then
                local line_h = th / #entries
                local row = math.floor((y - col_y) / line_h) + 1
                local entry = entries[row]
                if entry and entry.id and type(entry.id) == 'string' then
                    hovered_id = entry.id
                end
            end
            break
        end
    end
    if hovered_id ~= last_hovered_settings_id then
        set_color(hovered_id or "none")
        last_hovered_settings_id = hovered_id
        if settings_state.active_main == "Main" or settings_state.active_main == "Globals" then
            rebuild_settings_grid()
        end
    end
end


-- ============================================================
-- Help window: separate, closable, draggable, two columns, mouse-wheel
-- scrollable and resizable. The grip changes the width (left/right) and
-- how many lines show per column (up/down).
-- ============================================================
help_ui = nil
help_resize = nil
HELP_LINE_SIZE = 10
HELP_COL_GAP = 30
HELP_MIN_W = 360
HELP_MIN_ROWS = 4
HELP_HEADER_H = 44
HELP_FOOTER_H = 22

function help_format_lines()
    local out = {}
    for _, entry in ipairs(HELP_ENTRIES) do
        if entry.title ~= "" and entry.text ~= "" then
            out[#out + 1] = '\\cs(220,180,80)'..entry.title..'\\cr: '..entry.text
        elseif entry.title ~= "" then
            out[#out + 1] = '\\cs(94,160,255)'..entry.title..'\\cr'
        else
            out[#out + 1] = '   '..entry.text
        end
    end
    return out
end

function help_new_image(r, g, b, draggable)
    local img = images.new({
        pos = {x = 0, y = 0},
        size = {width = 100, height = 100},
        draggable = draggable,
    })
    img:color(r, g, b)
    img:alpha(255)
    img:show()
    return img
end

function help_new_text(size)
    local t = texts.new({pos = {x = 0, y = 0}, text = {font='Segoe UI Symbol', size=size}, bg = {alpha=0}, flags = {draggable=false}})
    t:show()
    return t
end

-- Sets the two columns' visible text (rows starting at help_ui.off) and the hint.
function help_refresh_text()
    local h = help_ui
    h.rows = math.min(h.per, math.max(HELP_MIN_ROWS, h.rows))
    local maxoff = math.max(0, h.per - h.rows)
    h.off = math.min(maxoff, math.max(0, h.off))
    for c = 1, 2 do
        local src, chunk = h.data[c], {}
        for i = h.off + 1, math.min(#src, h.off + h.rows) do chunk[#chunk + 1] = src[i] end
        h.cols[c]:text(table.concat(chunk, '\n'))
    end
    if maxoff > 0 then
        h.hint:text('\\cs(150,155,165)Rows '..(h.off + 1)..'-'..math.min(h.per, h.off + h.rows)..' of '..h.per..' - mouse wheel to scroll\\cr')
    else
        h.hint:text(' ')
    end
    h.h = h.rows * h.line_h + HELP_HEADER_H + HELP_FOOTER_H + SETTINGS_PAD
    help_schedule_fit()
end

-- Positions every piece of the window from help_ui.x/y/w/h.
function place_help()
    local h = help_ui
    local pad = SETTINGS_PAD
    h.border:pos(h.x - 3, h.y - 3)
    h.border:size(h.w + 6, h.h + 6)
    h.backdrop:pos(h.x, h.y)
    h.backdrop:size(h.w, h.h)
    h.title:pos(h.x + pad, h.y + 10)
    h.close:pos(h.x + h.w - 34, h.y + 10)
    h.grip:pos(h.x + h.w - 16, h.y + h.h - 20)
    h.cols[1]:pos(h.x + pad, h.y + HELP_HEADER_H)
    h.cols[2]:pos(h.x + pad + h.col_w[1] + HELP_COL_GAP, h.y + HELP_HEADER_H)
    h.hint:pos(h.x + pad, h.y + h.h - HELP_FOOTER_H - 2)
end

function help_min_w()
    return math.max(HELP_MIN_W, h_total_cols_w())
end
function h_total_cols_w()
    local h = help_ui
    return h.col_w[1] + h.col_w[2] + HELP_COL_GAP + 2 * SETTINGS_PAD
end

function show_help_window()
    if help_ui then destroy_help_window() return end   -- clicking Help again closes it
    local lines = help_format_lines()
    local per = math.ceil(#lines / 2)
    local d1, d2 = {}, {}
    for i, l in ipairs(lines) do
        if i <= per then d1[#d1 + 1] = l else d2[#d2 + 1] = l end
    end
    local est1, est2 = 0, 0
    for _, l in ipairs(d1) do est1 = math.max(est1, (estimate_text_size(l, HELP_LINE_SIZE))) end
    for _, l in ipairs(d2) do est2 = math.max(est2, (estimate_text_size(l, HELP_LINE_SIZE))) end
    local sw = windower.get_windower_settings()
    local w = math.max(HELP_MIN_W, UI_HELP_W)
    local x = settings_origin_x + (settings_ui.panel_w or 900) + 30
    local y = settings_origin_y - SETTINGS_PAD
    if sw and x + w > sw.x_res then x = math.max(20, sw.x_res - w - 20) end
    help_ui = {x = x, y = y, w = w, h = 300, data = {d1, d2}, per = per, off = 0, rows = UI_HELP_ROWS,
               line_h = HELP_LINE_SIZE * 1.7, col_w = {est1 * 0.7, est2 * 0.7}, cols = {}}
    help_ui.border = help_new_image(88, 101, 242, false)
    help_ui.backdrop = help_new_image(26, 28, 34, true)
    help_ui.title = help_new_text(14)
    help_ui.title:text('SkillUp Help')
    help_ui.close = help_new_text(13)
    help_ui.close:text('\\cs(231,76,60)[X]\\cr')
    help_ui.grip = help_new_text(13)
    help_ui.grip:text('\\cs(150,155,165)◢\\cr')
    help_ui.hint = help_new_text(9)
    help_ui.cols[1] = help_new_text(HELP_LINE_SIZE)
    help_ui.cols[2] = help_new_text(HELP_LINE_SIZE)
    -- First render the FULL columns once to measure their real width and line
    -- height (so the columns don't shift while scrolling), then show the window.
    help_ui.cols[1]:text(table.concat(d1, '\n'))
    help_ui.cols[2]:text(table.concat(d2, '\n'))
    help_refresh_text()
    place_help()
    -- Measure the real width/height of the full columns once Windower has
    -- rendered them (extents are 0 until then, so retry a few times).
    local function measure(tries)
        if not help_ui then return end
        local w1, th1 = texts.extents(help_ui.cols[1])
        local w2 = texts.extents(help_ui.cols[2])
        if w1 and w1 > 0 and w2 and w2 > 0 and th1 and th1 > 0 then
            help_ui.col_w = {w1, w2}
            help_ui.line_h = th1 / #help_ui.data[1]
            help_ui.w = math.max(help_ui.w, h_total_cols_w())
            help_refresh_text()
            place_help()
        elseif tries > 0 then
            coroutine.schedule(function() measure(tries - 1) end, 0.15)
        end
    end
    coroutine.schedule(function() measure(10) end, 0.25)
end

-- Sizes the background to the text actually shown. line_h is only an
-- estimate, so after every change re-measure the visible columns and fit
-- the height to them (debounced; retries while Windower hasn't rendered yet).
function help_schedule_fit(tries)
    if not help_ui then return end
    help_ui.fit_token = (help_ui.fit_token or 0) + 1
    local token = help_ui.fit_token
    local function fit(n)
        if not help_ui or help_ui.fit_token ~= token then return end
        local th = 0
        for c = 1, 2 do
            local _, hh = texts.extents(help_ui.cols[c])
            if hh then th = math.max(th, hh) end
        end
        if th > 0 then
            local shown = math.min(help_ui.per, help_ui.rows)
            if shown > 0 then help_ui.line_h = th / shown end
            help_ui.h = th + HELP_HEADER_H + HELP_FOOTER_H + SETTINGS_PAD
            place_help()
        elseif n > 0 then
            coroutine.schedule(function() fit(n - 1) end, 0.1)
        end
    end
    coroutine.schedule(function() fit(tries or 5) end, 0.08)
end

function destroy_help_window()
    if not help_ui then return end
    help_ui.cols[1]:destroy()
    help_ui.cols[2]:destroy()
    help_ui.hint:destroy()
    help_ui.border:destroy()
    help_ui.backdrop:destroy()
    help_ui.title:destroy()
    help_ui.close:destroy()
    help_ui.grip:destroy()
    help_ui = nil
    help_resize = nil
end

function help_scroll_by(lines)
    if not help_ui or help_ui.per <= help_ui.rows then return false end
    help_ui.off = help_ui.off + lines
    help_refresh_text()
    place_help()
    return true
end

-- Called every frame: follows the OS-level drag of the backdrop, and holds
-- the window still while its resize grip is being dragged.
function update_help_window_drag()
    if not help_ui then return end
    local bx, by = help_ui.backdrop:pos()
    if help_resize then
        help_ui.backdrop:pos(help_ui.x, help_ui.y)
    elseif bx ~= help_ui.x or by ~= help_ui.y then
        help_ui.x, help_ui.y = bx, by
        place_help()
    end
end

-- Rows-per-pixel for the resize grip: the on-screen height of one list row.
function settings_row_height()
    local step = UI_COMPACT and 1 or 2
    for i, t in ipairs(settings_ui.columns) do
        local entries = settings_ui.column_data[i]
        if entries and #entries > 2 then
            local _, th = texts.extents(t)
            if th and th > 0 then return (th / #entries) * step end
        end
    end
    return 22 * step
end

resize_drag = nil
windower.register_event('mouse', function(type, x, y, delta, blocked)
    if help_ui then
        if type == 1 and help_ui.grip:hover(x, y) then
            help_resize = {x0 = x, y0 = y, w0 = help_ui.w, rows0 = help_ui.rows}
            return true
        elseif help_resize and type == 0 then
            local sw = windower.get_windower_settings()
            local maxw = sw and (sw.x_res - 20) or 2000
            help_ui.w = math.floor(math.min(maxw, math.max(help_min_w(), help_resize.w0 + (x - help_resize.x0))))
            help_ui.rows = help_resize.rows0 + math.floor((y - help_resize.y0) / help_ui.line_h + 0.5)
            help_refresh_text()
            place_help()
            return true
        elseif help_resize and type == 2 then
            help_resize = nil
            UI_HELP_W = help_ui.w
            UI_HELP_ROWS = help_ui.rows
            save_ui_prefs()
            return true
        elseif type == 2 and help_ui.close:hover(x, y) then
            destroy_help_window()
            return true
        elseif type == 10 and help_ui.backdrop:hover(x, y) then
            if delta and delta ~= 0 and help_scroll_by(delta > 0 and -3 or 3) then return true end
        end
    end
    if type == 1 and settings_ui.grip and not settings_state.hidden and settings_ui.grip:hover(x, y) then
        resize_drag = {x0 = x, y0 = y, rows0 = UI_ROWS, minw0 = (UI_MIN_W > 0) and UI_MIN_W or (settings_ui.panel_w or 0), row_h = settings_row_height()}
        return true
    elseif resize_drag and type == 0 then
        local rows = math.floor(math.min(UI_ROWS_MAX, math.max(UI_ROWS_MIN, resize_drag.rows0 + math.floor((y - resize_drag.y0) / resize_drag.row_h + 0.5))))
        local minw = math.max(0, math.floor(resize_drag.minw0 + (x - resize_drag.x0)))
        local rows_changed = (rows ~= UI_ROWS)
        if rows_changed then UI_ROWS = rows end
        if minw ~= UI_MIN_W then UI_MIN_W = minw end
        if rows_changed then
            rebuild_settings_grid()
        else
            resize_settings_backdrop(true)
        end
        return true
    elseif resize_drag and type == 2 then
        resize_drag = nil
        save_ui_prefs()
        resize_settings_backdrop()
        return true
    elseif type == 0 then
        handle_settings_hover(x, y)
    elseif type == 2 then
        handle_settings_click(x, y)
    elseif type == 10 then
        -- mouse wheel: scroll the list while the pointer is over the panel
        if settings_ui.backdrop and not settings_state.hidden and settings_ui.backdrop:hover(x, y) then
            if delta and delta ~= 0 and settings_scroll_by(delta > 0 and -1 or 1) then
                return true
            end
        end
    end
end)

-- Function: log_debug_line
-- Description: Appends a single timestamped line to this character's
--   Saves/skillup_debug.log, creating the Saves directory first if it
--   doesn't exist yet. Used by every debug command (mpwsdebug,
--   partydebug, skilldebug, actionmsgdebug, actioncapture).
-- Parameters:
--   line (string) - the line of text to log
-- Returns: none
function log_debug_line(line)
    local ok, dir = pcall(function() return windower.addon_path..'data/'..windower.ffxi.get_player().name..'/Saves' end)
    if not ok then
        windower.add_to_chat(167, 'log_debug_line: failed to build path -- '..tostring(dir))
        return
    end
    if not windower.dir_exists(dir) then
        ensure_dir_path(dir)
        if not windower.dir_exists(dir) then
            windower.add_to_chat(167, 'log_debug_line: failed to create dir '..dir)
            return
        end
    end
    local file, err = io.open(dir..'/skillup_debug.log', 'a')
    if file then
        file:write('['..os.date('%Y-%m-%d %H:%M:%S')..'] '..line..'\n')
        file:close()
    else
        windower.add_to_chat(167, 'log_debug_line: io.open failed for '..dir..'/skillup_debug.log -- '..tostring(err))
    end
end
windower.register_event('incoming text', function(original, modified, original_mode, modified_mode, block)
    if addon_state.debug_action_msg and modified and modified:lower():find('skill') then
        log_debug_line('incoming text: '..modified)
    end
    if modified and pending_cast.active then
        -- The game's own reply to what we just sent (e.g. "Unable to cast spells at
        -- this time", "...is not ready yet") is the quickest way to see why a cast failed.
        pcall(function()
            local clean = modified:gsub('\30.', '')
            local l = clean:lower()
            -- Only lines that can explain a failed cast; never other players' chat.
            if not clean:find('%]<') and not clean:find('^%S*%s*<[^>]+>') and (l:find('cast') or l:find('unable') or l:find('ready')
                or l:find('recast') or l:find('interrupt') or l:find('cannot') or l:find('tool') or l:find('lacks')
                or l:find('shadow') or l:find('already') or l:find('effect') or l:find('utsusemi') or l:find('toolbag')) then
                log_debug_line('game: '..clean)
            end
        end)
    end
    if modified then
        -- FFXI/Windower embeds \30<byte> color-code control sequences between
        -- individual words in chat text (e.g. right between "Player" and
        -- "'s"), which breaks a literal match like windower.ffxi.get_player().name.."'s" -- strip
        -- them out before matching.
        local clean = modified:gsub('\30.', '')
        -- e.g. "Player's blue magic skill rises 0.3 points."
        local amount = clean:match(windower.ffxi.get_player().name.."'s .- skill rises ([%d%.]+) points")
        if addon_state.debug_action_msg and clean:lower():find('rises') then
            log_debug_line('match attempt: windower.ffxi.get_player().name="'..tostring(windower.ffxi.get_player().name)..'" clean="'..clean..'" amount='..tostring(amount)..' total_before='..tostring(addon_state.total_skill_ups))
        end
        if amount then
            local points = tonumber(amount)
            local ts = os.clock()
            addon_state.total_skill_ups = addon_state.total_skill_ups + points
            addon_state.skill_ups[ts] = points
            if addon_state.debug_action_msg then
                log_debug_line('counted: points='..tostring(points)..' total_after='..tostring(addon_state.total_skill_ups))
            end
            updatedisplay()
        end
    end
end)
windower.register_event('action message', function(actor_id, target_id, actor_index, target_index, message_id, param_1, param_2, param_3)
    if addon_state.debug_action_msg then
        log_debug_line('action message: actor='..tostring(actor_id)..' target='..tostring(target_id)..' windower.ffxi.get_player().id='..tostring(windower.ffxi.get_player().id)..' id='..tostring(message_id)..' p1='..tostring(param_1)..' p2='..tostring(param_2)..' p3='..tostring(param_3))
    end
    updatedisplay()
end)
frame_count = 0
last_drag_pos_x = nil
last_drag_pos_y = nil
drag_offsets_cache = nil
last_ui_refresh_time = nil
last_drag_activity_time = nil
windower.register_event('prerender',function()
    update_help_window_drag()
    if frame_count%30 == 0 then
        updatedisplay()
    end
    if addon_state.periodic_ui_refresh and not settings_state.hidden and not drag_offsets_cache then
        if not last_ui_refresh_time then
            last_ui_refresh_time = os.clock()
        elseif os.clock() - last_ui_refresh_time >= UI_REFRESH_INTERVAL then
            destroy_settings_ui()
            create_settings_ui()
            last_ui_refresh_time = os.clock()
        end
    end
    if settings_ui.footer_notice_expire and os.clock() >= settings_ui.footer_notice_expire then
        settings_ui.footer_notice_expire = nil
        refresh_unsaved_indicator()
    end
    
    -- The backdrop is the drag handle for the whole panel (click anywhere
    -- on the container background); everything else follows it by
    -- translation. Previously this did a getter+setter round trip for
    -- every element on EVERY frame of the drag, which was visibly
    -- laggier for text objects than images -- now each element's offset
    -- from the origin is captured once (one getter each) at the start of
    -- a drag session, and every subsequent frame just does a single
    -- setter call per element (origin + cached offset), no getters.
    if settings_ui.backdrop then
        local bx, by = settings_ui.backdrop:pos()
        if resize_drag then
            bx, by = settings_origin_x - SETTINGS_PAD, settings_origin_y - SETTINGS_PAD   -- grip drag must not move the panel
        end
        bx, by = clamp_panel_position(bx, by)
        settings_ui.backdrop:pos(bx, by)
        if last_drag_pos_x and (bx ~= last_drag_pos_x or by ~= last_drag_pos_y) then
            if not drag_offsets_cache then
                drag_offsets_cache = build_drag_offsets_cache()
            end
            local dx, dy = bx - last_drag_pos_x, by - last_drag_pos_y
            settings_origin_x = settings_origin_x + dx
            settings_origin_y = settings_origin_y + dy
            apply_drag_offsets_cache(drag_offsets_cache, dx, dy)
            last_drag_activity_time = os.clock()
        elseif drag_offsets_cache and last_drag_activity_time and os.clock() - last_drag_activity_time > 0.3 then
            -- No reported movement for a genuine pause (not just one
            -- frame with no delta, which can happen from position
            -- rounding during a slow, smooth drag) -- the drag has
            -- actually ended.
            drag_offsets_cache = nil
        end
        last_drag_pos_x, last_drag_pos_y = bx, by
    end
    if get_player_status_string() == 'Resting' then
        if skilluprun and windower.ffxi.get_player().vitals.mp >= windower.ffxi.get_player().vitals.max_mp and not addon_state.resting_recovery_sent then
            addon_state.resting_recovery_sent = true
            windower.send_command('input /heal off')
            -- Resting never resumed casting on its own -- nothing else
            -- calls back into the decision pipeline once /heal off fires,
            -- so the rotation just silently stopped after MP recovered.
            decide_and_act(2.0)
        end
    else
        addon_state.resting_recovery_sent = false
    end
    -- Safety net: not every rejected cast generates a confirmable
    -- 'action' event. ja/ws/item resolution categories were never
    -- confirmed via actioncapture in the first place, but even spells
    -- can fail silently -- a client-side rejection like "Unable to cast
    -- spells at this time" happens before anything reaches the server,
    -- so no action event fires at all, and pending_cast would otherwise
    -- stay stuck forever with nothing left to call decide_and_act()
    -- again. Treat any still-active pending cast as resolved after a
    -- generous timeout rather than hang indefinitely.
    -- Release may not produce a confirmable action event at all, so treat
    -- it as done as soon as the pet is actually gone (once its queued wait
    -- has elapsed) instead of idling out the full timeout below.
    if pending_cast.active and pending_cast.cast_type == 'ja' and pending_cast.name == 'Release'
        and pending_cast.sent_time
        and os.clock() - pending_cast.sent_time > (pending_cast.wait or 0) + 0.5
        and not pet_is_valid() then
        handle_cast_success()
    end
    if pending_cast.active and pending_cast.sent_time
        and os.clock() - pending_cast.sent_time > (pending_cast.timeout or 8) then
        log_debug_line('pending cast timed out (no action event): '..tostring(pending_cast.cast_type)..' '..tostring(pending_cast.name))
        handle_cast_success()
    end
    frame_count = frame_count + 1
end)