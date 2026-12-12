-- frame.lua: a text box with its own background rectangle, built the way GearInfo draws its panel.
--
-- Windower draws every image (primitive) underneath every text object, text backgrounds included. So a
-- gear icon or highlight image placed on a text box's own background ends up hidden behind it. Here the
-- background is an ordinary image, the text object has no background of its own, and the text always draws
-- on top. Extra images created later (the highlight, the gear) draw above the background and below the text.
--
-- Because the text has no padding or background of its own, its extents are exactly the text, so line height
-- and character width can be measured directly: height / lines and width / longest line.

local texts = require('texts')
local images_ok, images = pcall(require, 'images')

local Frame = {}
Frame.__index = Frame

-- look: { text = {...}, bg = { alpha, red, green, blue }, padding = n }   pos: { x =, y = }
function Frame.new(look, pos)
    local self = setmetatable({}, Frame)
    self.pad = look.padding or 4
    self.x, self.y = pos.x, pos.y
    self.w, self.h = 0, 0
    self.visible = false
    local bg = look.bg or {}
    local tl = {}
    for k, v in pairs(look) do tl[k] = v end
    tl.flags = { draggable = false }
    if images_ok then
        local ok, img = pcall(images.new, { color = { alpha = bg.alpha or 180, red = bg.red or 0, green = bg.green or 0, blue = bg.blue or 0 },
                                            size = { width = 10, height = 10 }, pos = { x = self.x, y = self.y }, draggable = false })
        if ok then self.bgimg = img end
    end
    if self.bgimg then
        tl.bg = { alpha = 0, red = 0, green = 0, blue = 0, visible = false }
        tl.padding = 0
        tl.pos = { x = self.x + self.pad, y = self.y + self.pad }   -- its own table: the saved position is the frame's
    else   -- no images library: fall back to the text object's own background
        tl.bg = { alpha = bg.alpha or 180, red = bg.red or 0, green = bg.green or 0, blue = bg.blue or 0, visible = true }
        tl.pos = { x = self.x, y = self.y }
    end
    self.text = texts.new('${text}', tl)
    return self
end

-- Text origin (top-left of the first character).
function Frame:origin()
    if self.bgimg then return self.x + self.pad, self.y + self.pad end
    return self.x, self.y
end

-- Size the background to the text. The engine can report the old text size for a frame or two after a text
-- change, so this is called every frame (it only does work when the size changed).
function Frame:fit()
    local ok, w, h = pcall(self.text.extents, self.text)
    if not (ok and w and h) then return false end
    if w == self.w and h == self.h then return false end
    self.w, self.h = w, h
    if self.bgimg then self.bgimg:size(w + 2 * self.pad, h + 2 * self.pad) end
    return true
end

-- Background opacity, 0 (clear) to 255 (solid).
function Frame:set_alpha(a)
    self.alpha = a
    if self.bgimg then self.bgimg:alpha(a) end
end

-- Text size in points. The background follows on the next fit().
function Frame:set_size(n)
    pcall(self.text.size, self.text, n)
    self.w, self.h = 0, 0
    self:fit()
end

function Frame:update(str)
    self.text:update({ text = str })
    self:fit()
end

function Frame:move(x, y)
    self.x, self.y = x, y
    if self.bgimg then
        self.bgimg:pos(x, y)
        self.text:pos(x + self.pad, y + self.pad)
    else
        self.text:pos(x, y)
    end
end

-- Whole frame (background included): x, y, width, height
function Frame:rect()
    if self.bgimg then return self.x, self.y, self.w + 2 * self.pad, self.h + 2 * self.pad end
    return self.x, self.y, self.w, self.h
end

function Frame:contains(mx, my)
    if not self.visible then return false end
    local x, y, w, h = self:rect()
    return mx >= x and mx <= x + w and my >= y and my <= y + h
end

function Frame:show()
    self.visible = true
    if self.bgimg then self.bgimg:show() end
    self.text:show()
end

function Frame:hide()
    self.visible = false
    if self.bgimg then self.bgimg:hide() end
    self.text:hide()
end

function Frame:destroy()
    if self.bgimg then self.bgimg:destroy(); self.bgimg = nil end
    if self.text then self.text:destroy(); self.text = nil end
end

return Frame
