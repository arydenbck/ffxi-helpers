-- frame.lua (GeasFete): a window made of a background image plus one text object per line, so the pixel gap between lines can be chosen.
--
-- The title bar is a text object of its own, then each body line is. Windower draws every image under every text, so the
-- background is an ordinary image and the texts have no background of their own (extra images created later -- chips, rules --
-- draw above the background and below the text). A text box is one line plus a constant c of its own (stroke, padding): the true
-- line pitch l is measured once with a two-line probe (l = height of 2 lines - height of 1), and a line's glyph cell starts about
-- c/2 below the top of its text object.

local texts = require('texts')
local images_ok, images = pcall(require, 'images')

local Frame = {}
Frame.__index = Frame

local function new_text(look, x, y)
    local tl = {}
    for k, v in pairs(look) do tl[k] = v end
    tl.flags = { draggable = false }
    tl.bg = { alpha = 0, red = 0, green = 0, blue = 0, visible = false }
    tl.padding = 0
    tl.pos = { x = x, y = y }
    return texts.new('${text}', tl)
end

-- look: { text = {...}, bg = { alpha, red, green, blue }, padding = n }   pos: { x =, y = }
function Frame.new(look, pos)
    local self = setmetatable({}, Frame)
    self.look = look
    self.size = (look.text or {}).size       -- the text size new lines are made at (set_size keeps it current)
    self.pad = look.padding or 4
    self.x, self.y = pos.x, pos.y
    self.w, self.h = 0, 0
    self.visible = false
    self.gap = 0                       -- pixels between the title bar and the first body line
    self.l, self.c, self.hh = 0, 0, 0  -- line pitch, text object padding, one-line text object height
    self.rows, self.nrows, self.extra, self.tops = {}, 0, {}, {}
    self.cols, self.fullcols = 1, 1    -- characters in the title bar's left text object / in a whole line: char width = title bar width / cols
    self.shift = 0                     -- pixels the right-hand part of a line is moved right (a gap in the middle of the line)
    self.right, self.rrows, self.rhead = {}, {}, nil   -- right-hand parts: right[k] = { col, text }; one text object each
    local bg = look.bg or {}
    if images_ok then
        local ok, img = pcall(images.new, { color = { alpha = bg.alpha or 180, red = bg.red or 0, green = bg.green or 0, blue = bg.blue or 0 },
                                            size = { width = 10, height = 10 }, pos = { x = self.x, y = self.y }, draggable = false })
        if ok then self.bgimg = img end
    end
    self.head = new_text(look, self.x + self.pad, self.y + self.pad)
    self.rhead = new_text(look, self.x + self.pad, self.y + self.pad)
    return self
end

function Frame:origin() return self.x + self.pad, self.y + self.pad end

-- Measure the line pitch once (and again after a size change): needs the title bar's text to be set.
function Frame:measure()
    local ok, w, h1 = pcall(self.head.extents, self.head)
    if not (ok and w and h1 and h1 > 0 and w > 0) then return false end
    if not self.probe then self.probe = new_text(self.look, -2000, -2000); self.probe:size(self.size or 12) end
    self.probe:update({ text = 'Wg\nWg' }); self.probe:show()
    local ok2, _, h2 = pcall(self.probe.extents, self.probe)
    self.probe:hide()
    local l = ok2 and h2 and (h2 - h1) or 0
    if l < 4 or l > h1 + 1 then l = h1 end            -- a failed probe: treat the box as exactly one line
    self.hh, self.l, self.c = h1, l, math.max(0, h1 - l)
    self.hw = w
    self.w = w * self.fullcols / math.max(1, self.cols)
    return true
end

-- Place the lines. cell tops: tops[1] is the title bar's, tops[k] (k >= 2) the body lines'; extra[k] pixels are added before line k.
function Frame:layout()
    local x, y = self:origin()
    local c2 = self.c / 2
    self.tops[1] = y + c2
    self.head:pos(x, y)
    local cur = y + self.hh + self.gap + c2
    for k = 2, self.nrows + 1 do
        cur = cur + (self.extra[k] or 0)
        self.tops[k] = cur
        local t = self.rows[k - 1]
        t:pos(x, cur - c2)
        cur = cur + self.l
    end
    for k = self.nrows + 2, #self.tops do self.tops[k] = nil end
    local bottom = cur + c2
    self.h = bottom - y
    if self.bgimg then self.bgimg:size(self.w + self.shift + 2 * self.pad, self.h + 2 * self.pad) end
    local charw = self.w / math.max(1, self.fullcols)
    local function place(t, k)
        local r = self.right[k]
        if not (t and r and self.tops[k]) then if t then t:hide() end return end
        t:pos(x + charw * (r.col + 2) + self.shift, self.tops[k] - c2)
        if self.visible then t:show() end
    end
    place(self.rhead, 1)
    for k = 2, self.nrows + 1 do place(self.rrows[k - 1], k) end
end

-- Called every frame: the engine reports the old text size for a frame or two after a change. True when the size changed.
function Frame:fit()
    local ok, w, h1 = pcall(self.head.extents, self.head)
    if not (ok and w and h1) then return false end
    if w == self.hw and h1 == self.hh and self.l > 0 then return false end
    if not self:measure() then return false end
    self:layout()
    return true
end

function Frame:set_alpha(a) self.alpha = a; if self.bgimg then self.bgimg:alpha(a) end end

function Frame:set_size(n)
    self.size = n
    pcall(self.head.size, self.head, n)
    pcall(self.rhead.size, self.rhead, n)
    for _, t in ipairs(self.rrows) do pcall(t.size, t, n) end
    if self.probe then pcall(self.probe.size, self.probe, n) end
    for _, t in ipairs(self.rows) do pcall(t.size, t, n) end
    self.w, self.l, self.hh = 0, 0, -1
    self:fit()
end

-- Pixels of air between the title bar and the first body line.
function Frame:set_gap(px) self.gap = px or 0; if self.l > 0 then self:layout() end end

-- head: the title bar's text; body: array of line strings; extra: { [line number] = pixels added before that line } (lines count from 1 = title bar)
function Frame:update(body, head, extra, right)
    self.head:update({ text = head or '' })
    self.right = right or {}
    if self.right[1] then self.rhead:update({ text = self.right[1].text }) end
    self.nrows = #body
    self.extra = extra or {}
    local size = self.size
    for i = #self.rows + 1, #body do
        local t = new_text(self.look, self.x + self.pad, self.y + self.pad)
        if size then pcall(t.size, t, size) end
        if self.visible then t:show() end
        self.rows[i] = t
    end
    for i, s in ipairs(self.rows) do
        if body[i] then s:update({ text = body[i] }); if self.visible then s:show() end else s:hide() end
    end
    for i = #self.rrows + 1, #body do
        local t = new_text(self.look, self.x + self.pad, self.y + self.pad)
        if size then pcall(t.size, t, size) end
        self.rrows[i] = t
    end
    for i, t in ipairs(self.rrows) do
        local r = self.right[i + 1]
        if body[i] and r then t:update({ text = r.text }) else t:hide() end
    end
    if self.l > 0 then self:layout() else self:fit() end
end

function Frame:move(x, y)
    self.x, self.y = x, y
    if self.bgimg then self.bgimg:pos(x, y) end
    if self.l > 0 then self:layout() else self.head:pos(x + self.pad, y + self.pad) end
end

-- Whole frame (background included): x, y, width, height
function Frame:rect() return self.x, self.y, self.w + self.shift + 2 * self.pad, self.h + 2 * self.pad end

function Frame:contains(mx, my)
    if not self.visible then return false end
    local x, y, w, h = self:rect()
    return mx >= x and mx <= x + w and my >= y and my <= y + h
end

function Frame:show()
    self.visible = true
    if self.bgimg then self.bgimg:show() end
    self.head:show()
    for i, t in ipairs(self.rows) do if i <= self.nrows then t:show() end end
    if self.l > 0 then self:layout() end         -- shows the right-hand parts that exist
end

function Frame:hide()
    self.visible = false
    if self.bgimg then self.bgimg:hide() end
    self.head:hide(); self.rhead:hide()
    for _, t in ipairs(self.rows) do t:hide() end
    for _, t in ipairs(self.rrows) do t:hide() end
end

function Frame:destroy()
    if self.bgimg then self.bgimg:destroy(); self.bgimg = nil end
    if self.head then self.head:destroy(); self.head = nil end
    if self.probe then self.probe:destroy(); self.probe = nil end
    if self.rhead then self.rhead:destroy(); self.rhead = nil end
    for _, t in ipairs(self.rows) do t:destroy() end
    for _, t in ipairs(self.rrows) do t:destroy() end
    self.rows, self.rrows = {}, {}
end

return Frame
