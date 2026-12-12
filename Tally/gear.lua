-- gear.lua: the gear picture in the header of a text window (settings, rewards). The panel draws its own in hud.lua.
-- The picture sits in the two-character margin at the left of the first line; the window text has a space after it.
local G = {}
local images_ok, images = pcall(require, 'images')

function G.new() return {} end

local function hide(g) if g.img then g.img:hide() end end

-- frame: the window's Frame; nlines: lines in its text; W: characters per line (margins included);
-- show: whether the window is on screen; settings: for settings.icon ('image' or 'text')
function G.place(g, frame, nlines, W, show, settings)
    if not (show and images_ok and frame and nlines and nlines > 0) or (settings and settings.icon == 'text') then hide(g); return end
    if frame.w <= 0 or frame.h <= 0 then hide(g); return end
    local tx, ty = frame:origin()
    local charw, lineh = frame.w / W, frame.h / nlines
    local size = math.floor(math.min(lineh, 2 * charw)) - 1
    if size < 6 then hide(g); return end
    local ix, iy = tx + math.floor((2 * charw - size) / 2), ty + (lineh - size) / 2
    if not g.img then
        local ok, img = pcall(images.new, { color = { alpha = 255, red = 255, green = 255, blue = 255 },
            size = { width = size, height = size }, pos = { x = ix, y = iy }, draggable = false,
            texture = { path = (windower.addon_path or '') .. 'icon.png', fit = true } })
        if not ok then images_ok = false; return end
        g.img = img
    else
        g.img:pos(ix, iy); g.img:size(size, size)
    end
    g.img:show()
end

function G.hide(g) hide(g) end
function G.destroy(g) if g.img then g.img:destroy(); g.img = nil end end

-- With settings.icon = 'text' the first two characters of the header line become "* " instead of a picture.
function G.head(line, settings)
    if settings and settings.icon == 'text' then return '* ' .. line:sub(3) end
    return line
end

return G
