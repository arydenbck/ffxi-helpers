-- cfgutil.lua: small helpers for the addon's settings file.
local cfgutil = {}

-- Does the settings file hold sections for particular characters besides <global>? (The config library writes one
-- <name> section per character that differs from the global one.) nil when the file cannot be read.
function cfgutil.has_character_sections(path)
    local f = io.open(path, 'r')
    if not f then return nil end
    local s = f:read('*a'); f:close()
    s = s:gsub('<%?.-%?>', ''):gsub('<!%-%-.-%-%->', '')
    s = s:gsub('<global>.-</global>', '')
    s = s:gsub('</?settings>', '')
    return s:find('<%a[%w_]*>') ~= nil
end

return cfgutil
