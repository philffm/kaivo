--[[--
Kaivou home: one screen with four panes (Today · Read · Write · Highlights). The head and the tab bar stay, the middle is
swapped, so there is no closing and reopening between them. Lists are paged (no scrolling). Everything can be tapped; with
a keyboard: T R W H switch the pane, Enter continues, N writes about the highlight, S syncs, Back goes to Today, then out.

o = {
  tab?, date, battery?, sync(), open(file), newDraft(), resume(id), drafts(), about(h, source), openSource(file),
  continue? = { label, title, source, summary, percent, cover? (blitbuffer, freed here), file },
  quote? = { text, source, file, … }, week = { label, streak, days = { { letter, today, ring = { parts, done } } … } },  editGoals(),
  readCounts() → { inbox, fav, books },  readFiles(kind) → files,  describeFile(file) → { title, source, meta, status },
  cover(file) → blitbuffer | nil,
  writeInfo() → { greeting, stats = { { n, label } ×3 }, draft? = { id, title, line }, recent = { { id, title, meta } }, total },
  marksList(kind) → highlights,  describeMark(h) → { file, source, kind, date },
}

@module aishlib.hubview
]]
local Blitbuffer = require("ffi/blitbuffer")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local OverlapGroup = require("ui/widget/overlapgroup")
local ProgressWidget = require("ui/widget/progresswidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local T = require("ffi/util").template
local _ = require("gettext")
local Screen = Device.screen

local SERIF, ITALIC = "NotoSerif-Regular.ttf", "NotoSerif-Italic.ttf"
local SANS, BOLD = "NotoSans-Regular.ttf", "NotoSans-Bold.ttf"
local BLACK, WHITE, GREY = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_DARK_GRAY

local function px(n) return Screen:scaleBySize(n) end

-- the tab icons sit in the plugin's own folder (icons/<tab>.svg, and _white for the chosen tab)
local ICON_DIR = (debug.getinfo(1, "S").source:match("^@(.*)/aishlib/[^/]*$") or ".") .. "/icons/"

--- A widget that can be tapped.
local Tap = InputContainer:extend{}
function Tap:init()
    local size = self[1]:getSize()
    self.dimen = Geom:new{ x = 0, y = 0, w = size.w, h = size.h }
    self.ges_events = { TapIt = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } } }
end
function Tap:onTapIt() self.callback(); return true end

--- A day's ring: one part per goal, clockwise from the top, each filled as far as its goal is reached.
local Ring = Widget:extend{ size = 0, thick = 0, fractions = nil }
function Ring:getSize() return Geom:new{ w = self.size, h = self.size } end
function Ring:paintTo(bb, x, y)
    local r, n = self.size / 2, #self.fractions
    if n == 0 then return end
    local inner2, outer2, turn = (r - self.thick) ^ 2, r ^ 2, 2 * math.pi
    local span = turn / n
    local full = true
    for _i, f in ipairs(self.fractions) do full = full and f >= 1 end
    local gap = (n > 1 and not full) and math.max(px(3) / r, 0.1) or 0   -- all reached: one closed ring
    for j = 0, self.size - 1 do
        for i = 0, self.size - 1 do
            local sum, hit = 0, 0
            for s = 0, 3 do   -- four samples a pixel, so that the edge is smooth
                local dx, dy = i + 0.25 + 0.5 * (s % 2) - r, j + 0.25 + 0.5 * math.floor(s / 2) - r
                local d2 = dx * dx + dy * dy
                local ink = 255
                if d2 >= inner2 and d2 <= outer2 then
                    local a = math.atan2(dx, -dy) % turn
                    local part = math.min(n - 1, math.floor(a / span))
                    local at = a - part * span - gap / 2
                    if at >= 0 and at <= span - gap then
                        ink = at <= self.fractions[part + 1] * (span - gap) and 0 or 200
                        hit = hit + 1
                    end
                end
                sum = sum + ink
            end
            if hit > 0 then bb:setPixelClamped(x + i, y + j, Blitbuffer.Color8(math.floor(sum / 4))) end
        end
    end
end

local Hub = InputContainer:extend{ covers_fullscreen = true }

local TABS = { "today", "read", "write", "marks" }

function Hub:init()
    self.tab = self.o.tab or "today"
    self.first = { read = 1, marks = 1 }      -- the first item of the page that is shown
    self.starts = { read = {}, marks = {} }   -- where the earlier pages began
    self.pick = { read = 1, marks = 1 }       -- the filter of each list
    self.covers = {}                          -- file → cover (a blitbuffer, freed with the screen)
    self.cache = {}
    self.queue = {}
    self.pagers = {}                          -- tab → { prev, next } of its paged list, for swiping
    self.trees = {}                           -- tab → its finished screen, so that going back to it builds nothing
    self.queues = {}                          -- tab → the covers it still waits for
    self.loader = function() self:loadCovers() end
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    -- the top edge is KOReader's, as everywhere else: a tap or a swipe down there opens its menu
    self.top = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = math.floor(Screen:getHeight() / 8) }
    self.ges_events = { SwipePage = { GestureRange:new{ ges = "swipe", range = function() return self.dimen end } },
        TopMenu = { GestureRange:new{ ges = "tap", range = function() return self.top end } } }
    self.key_events = {
        HubToday = { { "T" } }, HubRead = { { "R" } }, HubWrite = { { "W" } }, HubMarks = { { "H" } },
        HubOpen = { { "Press" } }, HubAbout = { { "N" } }, HubSync = { { "S" } }, HubBack = { { Device.input.group.Back } },
    }
    self:rebuild(false)
end

function Hub:close() UIManager:close(self) end
--- A swipe along a paged list turns its page: to the left the next one, to the right the one before.
function Hub:onSwipePage(_, ges)
    if ges and ges.direction == "south" and ges.pos and ges.pos.y < self.top.h then return self:onTopMenu() end
    local pager = self.pagers[self.tab]
    local direction = ges and ges.direction
    local turn = pager and (direction == "west" and pager.next or direction == "east" and pager.prev)
    if turn then turn(); return true end
    return false
end
function Hub:onTopMenu()
    if not self.o.menu then return false end
    self.o.menu()
    return true
end
--- A book is being opened from the menu: the home screen does not stay underneath it.
function Hub:onShowingReader() self:close() end
function Hub:go(tab)
    if tab == self.tab then return end
    self.tab = tab
    self:rebuild(true, true)
end
function Hub:leave(fn)
    local function out() self:close(); fn() end
    if not (self.o.busy and self.o.busy(out)) then out() end   -- during a sync: when it has stopped
end
--- After a sync: new data (the model is asked again), the same pane and filters, back at the first page.
function Hub:refresh()
    local fresh = self.o.reload and self.o.reload()
    if fresh then
        if self.o.continue and self.o.continue.cover then pcall(self.o.continue.cover.free, self.o.continue.cover) end
        fresh.tab = self.tab
        self.o = fresh
        self.cache = {}
        self:reset("read"); self:reset("marks")
    end
    self:rebuild(true)
end
--- Where a page started: back to the first item of a list after another filter.
function Hub:reset(list) self.first[list], self.starts[list] = 1, {} end
function Hub:cached(key, make)
    if self.cache[key] == nil then self.cache[key] = make() end
    return self.cache[key]
end

--- Shows the screen of the current pane. `keep`: a pane that was built before comes back as it was (as long as the head,
--- the date and what it says about the sync are still the same); "this": only this pane is made anew; without it everything is.
function Hub:rebuild(refresh, keep)
    UIManager:unschedule(self.loader)
    local stamp = (self.o.status and self.o.status() or "") .. "|" .. tostring(self.o.date) .. "|" .. tostring(self.o.battery)
    if keep == "this" and stamp == self.stamp then   -- a page or a filter of this pane: only its screen is made anew
        local tree = self.trees[self.tab]
        if tree then tree:free() end
        self.trees[self.tab], self.queues[self.tab] = nil, nil
    elseif not keep or stamp ~= self.stamp then
        for _t, tree in pairs(self.trees) do tree:free() end
        self.trees, self.queues = {}, {}
        self.stamp = stamp
    end
    self[1] = nil
    local tree = self.trees[self.tab]
    if tree then
        self.queue = self.queues[self.tab]
    else
        self.queue = {}
        tree = self:build()
        self.trees[self.tab], self.queues[self.tab] = tree, self.queue
    end
    self[1] = tree
    if refresh then UIManager:setDirty(self, "ui") end
    if #self.queue > 0 then UIManager:scheduleIn(0.3, self.loader) end
end

--- Covers of the rows on the screen, one after the other, then one refresh (opening a book for its cover takes a moment).
function Hub:loadCovers()
    local any
    local started = os.clock()
    while #self.queue > 0 and os.clock() - started < 2 do
        local item = table.remove(self.queue, 1)
        local ok, bb = pcall(self.o.cover, item.file)
        if ok and bb then
            self.covers[item.file] = bb
            item.holder[1]:free()
            item.holder[1] = ImageWidget:new{ image = bb, image_disposable = false, width = item.w, height = item.h, scale_factor = 0 }
            any = true
        end
    end
    if any then UIManager:setDirty(self, "ui") end
    if #self.queue > 0 then UIManager:scheduleIn(0.2, self.loader) end
end

function Hub:build()
    local o = self.o
    local w, h = Screen:getWidth(), Screen:getHeight()
    local pad = px(26)
    local inner = w - 2 * pad
    local tabH = px(62)
    local sideRoom, bottomRoom = px(14), px(10)   -- the tab bar keeps off the edges of the screen, its blocks are round
    local barH = tabH + bottomRoom
    local hub = self
    self.pagers[self.tab] = nil

    local c = { inner = inner }
    function c.gap(n) return VerticalSpan:new{ width = px(n) } end
    function c.line(thick, width, grey)
        return LineWidget:new{ dimen = Geom:new{ w = width or inner, h = px(thick) }, background = grey and GREY or BLACK }
    end
    function c.text(s, face, size, opts)
        opts = opts or {}
        return TextWidget:new{ text = s, face = Font:getFace(face, size), max_width = opts.width or inner, fgcolor = opts.color or BLACK }
    end
    --- at most `height` high, cut with "…"
    function c.para(s, face, size, width, height)
        local t = TextBoxWidget:new{ text = s, face = Font:getFace(face, size), width = width }
        if height and t:getSize().h > height then
            t:free()
            t = TextBoxWidget:new{ text = s, face = Font:getFace(face, size), width = width, height = height, height_adjust = true, height_overflow_show_ellipsis = true }
        end
        return t
    end
    function c.frame(widget, opts)
        opts = opts or {}
        -- boxes with a border or a filled ground have round corners; `radius` says how round
        local round = opts.radius or ((opts.border or opts.background) and px(12) or 0)
        return FrameContainer:new{ bordersize = opts.border or 0, padding = opts.pad or 0, margin = opts.margin or 0, radius = round, color = opts.color or BLACK,
            background = opts.background, widget }
    end
    function c.tap(widget, fn) return Tap:new{ callback = fn, widget } end
    function c.spread(left, right, width)
        width = width or inner
        local space = math.max(0, width - left:getSize().w - right:getSize().w)
        return HorizontalGroup:new{ align = "center", left, HorizontalSpan:new{ width = space }, right }
    end
    function c.label(s, right)
        local l = c.text(s, BOLD, 13, { color = GREY })
        return right and c.spread(l, c.text(right, SANS, 13, { color = GREY }), inner) or l
    end
    --- the pane's name with a rule above it
    function c.title(name, sub)
        return VerticalGroup:new{ align = "left", c.line(3), c.gap(8),
            c.spread(c.text(name, SERIF, 30, { width = inner - px(120) }), c.text(sub or "", SANS, 13, { color = GREY, width = px(120) }), inner), c.gap(4) }
    end
    --- a row of choices; `on` is the current one
    function c.seg(names, on, pick)
        local gap = px(6)
        local row, cell = HorizontalGroup:new{ align = "top" }, math.floor((inner - gap * (#names - 1)) / #names)
        for i, name in ipairs(names) do
            if i > 1 then row[#row + 1] = HorizontalSpan:new{ width = gap } end
            local here = i == on
            local box = c.frame(CenterContainer:new{ dimen = Geom:new{ w = cell - 2 * px(1), h = px(44) },
                c.text(name, here and BOLD or SANS, 14, { color = here and WHITE or BLACK, width = cell - px(8) }) },
                { border = px(1), background = here and BLACK or WHITE })
            row[#row + 1] = here and box or c.tap(box, function() pick(i) end)
        end
        return row
    end
    --- "a–b of n" with the buttons for the earlier and the later page
    function c.pager(info, onPrev, onNext)
        local function button(glyph, fn)
            local box = c.frame(CenterContainer:new{ dimen = Geom:new{ w = px(44) - 2 * px(1), h = px(44) - 2 * px(1) },
                c.text(glyph, BOLD, 20, { color = fn and BLACK or GREY }) }, { border = px(1), color = fn and BLACK or GREY })
            return fn and c.tap(box, fn) or box
        end
        hub.pagers[hub.tab] = { prev = onPrev, next = onNext }
        local buttons = HorizontalGroup:new{ align = "center", button("‹", onPrev), HorizontalSpan:new{ width = px(8) }, button("›", onNext) }
        return c.spread(c.text(info, SANS, 13, { color = GREY, width = inner - buttons:getSize().w - px(8) }), buttons, inner)
    end
    function c.button(name, fn, filled, width)
        local box = c.frame(CenterContainer:new{ dimen = Geom:new{ w = width - 2 * px(1), h = px(44) - 2 * px(1) },
            c.text(name, BOLD, 14, { color = filled and WHITE or BLACK, width = width - px(10) }) }, { border = px(1), background = filled and BLACK or WHITE })
        return fn and c.tap(box, fn) or box
    end
    --- a cover tile; the real cover replaces it when it is loaded
    function c.tile(file, title, tw, th)
        local bb = file and self.covers[file]
        local inside
        if bb then inside = ImageWidget:new{ image = bb, image_disposable = false, width = tw, height = th, scale_factor = 0 }
        else
            local iw = tw - 2 * (px(5) + px(1))
            inside = c.frame(CenterContainer:new{ dimen = Geom:new{ w = iw, h = th - 2 * (px(5) + px(1)) }, c.para(title or "", SERIF, 11, iw, th - 2 * px(8)) },
                { border = px(1), pad = px(5), radius = px(6) })
        end
        local holder = CenterContainer:new{ dimen = Geom:new{ w = tw, h = th }, inside }
        if file and not bb and o.cover then self.queue[#self.queue + 1] = { file = file, holder = holder, w = tw, h = th } end
        return holder
    end

    -- the head: the name, the date and the battery; Sync and Close (the screen covers everything, so it has its own way out)
    local function word(s, fn) return c.tap(c.frame(c.text(s, BOLD, 14), { pad = px(8) }), fn) end
    local tools = HorizontalGroup:new{ align = "center", word(_("Sync"), function() hub:leave(o.sync) end), HorizontalSpan:new{ width = px(6) },
        word(_("Close"), function() hub:close() end) }
    local name = c.text("KAIVOU", BOLD, 13)
    local when = c.text(o.battery and (o.date .. "  ·  " .. o.battery) or o.date, SANS, 13, { color = GREY, width = inner - tools:getSize().w - name:getSize().w - px(30) })
    local head = c.spread(HorizontalGroup:new{ align = "center", name, HorizontalSpan:new{ width = px(12) }, when }, tools, inner)

    local status = o.status and c.text(o.status(), SANS, 12, { color = GREY }) or c.gap(0)
    local page = VerticalGroup:new{ align = "left", head, status, c.gap(8) }
    c.room = h - barH - px(2) - px(14) - px(10) - head:getSize().h - status:getSize().h - px(8)
    --- a section goes on the screen only when it still fits (small screens, landscape). → whether it did
    function c.add(section, force)
        local need = section:getSize().h + px(14)
        if need > c.room and not force then section:free(); return false end
        c.room = c.room - need
        page[#page + 1] = section
        page[#page + 1] = c.gap(14)
        return true
    end

    self["pane_" .. self.tab](self, c)

    local tabW = math.floor((w - 2 * sideRoom) / 4)
    local bar = HorizontalGroup:new{ align = "top" }
    for i, key in ipairs(TABS) do
        local label = ({ _("Today"), _("Read"), _("Write"), _("Highlights") })[i]
        local here = key == self.tab
        local icon = IconWidget:new{ file = ICON_DIR .. key .. (here and "_white" or "") .. ".svg", width = px(24), height = px(24), alpha = true }
        -- the chosen tab is a rounded block with a little room around it
        local room = px(6)
        local box = c.frame(CenterContainer:new{ dimen = Geom:new{ w = tabW - 2 * room, h = tabH - 2 * room },
            VerticalGroup:new{ align = "center", icon, c.gap(2),
                c.text(label, here and BOLD or SANS, 12, { color = here and WHITE or BLACK, width = tabW - px(8) - 2 * room }) } },
            { background = here and BLACK or WHITE, margin = room, radius = px(14) })
        bar[#bar + 1] = here and box or c.tap(box, function() hub:go(key) end)
    end

    local size = Geom:new{ x = 0, y = 0, w = w, h = h }
    local layers = OverlapGroup:new{ dimen = size:copy(), allow_mirroring = false,
        FrameContainer:new{ bordersize = 0, padding = pad, padding_top = px(10), margin = 0, page },
        BottomContainer:new{ dimen = size:copy(),
            FrameContainer:new{ bordersize = 0, padding = 0, padding_left = sideRoom, padding_right = sideRoom, padding_bottom = bottomRoom, margin = 0, bar } },
    }
    -- the paging buttons of a list sit just above the tab bar, wherever the last row ends
    if c.footer then
        layers[#layers + 1] = BottomContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = w, h = h - barH - px(2) },
            FrameContainer:new{ bordersize = 0, padding = pad, padding_top = 0, padding_bottom = px(10), margin = 0, c.footer } }
    end
    return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, background = WHITE, layers }
end

-- ── Today ────────────────────────────────────────────────────────────────────
function Hub:pane_today(c)
    local o, inner, hub = self.o, c.inner, self
    local k = o.continue
    if k then
        local box = inner - 2 * (px(14) + px(2))
        local cw = math.min(px(140), math.floor(box * 0.36))
        local ch = math.floor(cw * 4 / 3)
        if Screen:getHeight() < Screen:getWidth() then ch = math.floor(Screen:getHeight() * 0.3); cw = math.floor(ch * 3 / 4) end
        local cover
        if k.cover then cover = CenterContainer:new{ dimen = Geom:new{ w = cw, h = ch }, ImageWidget:new{ image = k.cover, image_disposable = false, width = cw, height = ch, scale_factor = 0 } }
        else cover = c.tile(nil, k.title, cw, ch) end
        local tw = box - cw - px(14)
        local title = c.para(k.title, SERIF, 22, tw, math.floor(ch * 0.5))
        local source = c.text(k.source, SANS, 13, { color = GREY, width = tw })
        local words = VerticalGroup:new{ align = "left", title, c.gap(4), source, c.gap(6) }
        local left = ch - title:getSize().h - source:getSize().h - px(10)
        if k.summary ~= "" and left > px(40) then words[#words + 1] = c.para(k.summary, SERIF, 15, tw, left) end
        local percent = c.text(tostring(math.floor(k.percent * 100 + 0.5)) .. " %", SANS, 13)
        local progress = HorizontalGroup:new{ align = "center",
            ProgressWidget:new{ width = box - percent:getSize().w - px(10), height = px(9), percentage = math.max(0, math.min(1, k.percent)),
                margin_h = 0, margin_v = 0, radius = 0, bordersize = px(1), fillcolor = BLACK },
            HorizontalSpan:new{ width = px(10) }, percent }
        local card = c.frame(VerticalGroup:new{ align = "left", HorizontalGroup:new{ align = "top", cover, HorizontalSpan:new{ width = px(14) }, words }, c.gap(12), progress },
            { border = px(2), pad = px(14) })
        c.add(VerticalGroup:new{ align = "left", c.label(k.label), c.gap(6), c.tap(card, function() hub:leave(function() o.open(k.file) end) end) })
    else
        c.add(c.frame(c.para(_("Nothing to read yet. Sync to fetch your Kaivou Inbox."), SERIF, 18, inner - 2 * px(18)), { border = px(2), pad = px(16) }))
    end

    self:goals(c)

    if o.quote then
        local function words(max)
            return c.tap(VerticalGroup:new{ align = "left",
                c.para("“" .. o.quote.text .. "”", ITALIC, 19, inner, px(max)), c.gap(4),
                c.text(o.quote.source .. "  ›", SANS, 13, { color = GREY }),
            }, function() hub:leave(function() o.openSource(o.quote.file) end) end)
        end
        local full = c.add(VerticalGroup:new{ align = "left", c.line(1), c.gap(10), words(110), c.gap(8),
            c.button(_("Write about it"), function() hub:leave(function() o.about(o.quote, o.quote.source) end) end, false, px(200)) })
        -- less room: the sentence alone (N still writes about it)
        if not full then c.add(VerticalGroup:new{ align = "left", c.line(1), c.gap(8), words(56) }) end
    end
end

--- Today's ring with the days in a row in it, what it is made of, and the rings of the week.
function Hub:goals(c)
    local o, inner, hub = self.o, c.inner, self
    local week = o.week
    local function fractions(ring)
        local out = {}
        for i, p in ipairs(ring.parts) do out[i] = p.fraction end
        return out
    end
    local today
    for _i, d in ipairs(week.days) do if d.today then today = d end end
    local size = px(86)
    local ring = OverlapGroup:new{ dimen = Geom:new{ w = size, h = size }, allow_mirroring = false,
        Ring:new{ size = size, thick = px(11), fractions = fractions(today.ring) },
        CenterContainer:new{ dimen = Geom:new{ w = size, h = size }, VerticalGroup:new{ align = "center",
            c.text(tostring(week.streak), SERIF, 22), c.text(_("in a row"), SANS, 10, { color = GREY }) } },
    }
    local textW = inner - size - px(16)
    local names = { minutes = _("%1 of %2 min read"), highlights = _("%1 of %2 highlights"), words = _("%1 of %2 words written") }
    local legend = VerticalGroup:new{ align = "left" }
    for _i, p in ipairs(today.ring.parts) do
        legend[#legend + 1] = c.text(T(names[p.key], p.value, p.goal), p.value >= p.goal and BOLD or SANS, 14, { width = textW })
    end
    if #today.ring.parts == 0 then legend[#legend + 1] = c.text(_("No daily goal set."), SANS, 14, { width = textW }) end
    legend[#legend + 1] = c.text(_("Set goals  ›"), SANS, 13, { color = GREY, width = textW })
    local top = HorizontalGroup:new{ align = "center", ring, HorizontalSpan:new{ width = px(16) }, legend }

    local cell = math.floor(inner / 7)
    local row = HorizontalGroup:new{ align = "top" }
    for _i, d in ipairs(week.days) do
        local small = Ring:new{ size = px(28), thick = px(6), fractions = fractions(d.ring) }
        row[#row + 1] = CenterContainer:new{ dimen = Geom:new{ w = cell, h = px(48) },
            VerticalGroup:new{ align = "center", small, c.gap(2), c.text(d.letter, d.today and BOLD or SANS, 12, { color = d.today and BLACK or GREY }) } }
    end
    c.add(VerticalGroup:new{ align = "left", c.label(_("Today's goals"), week.label), c.gap(8),
        o.editGoals and c.tap(top, function() o.editGoals() end) or top, c.gap(10), row })
end

-- ── Read ─────────────────────────────────────────────────────────────────────
function Hub:pane_read(c)
    local o, inner, hub = self.o, c.inner, self
    local counts = self:cached("counts", o.readCounts)
    c.add(c.title(_("Read"), T(_("%1 unread"), counts.inbox)), true)
    c.add(c.seg({ T(_("Inbox %1"), counts.inbox), T(_("Favourites %1"), counts.fav), T(_("Books %1"), counts.books) }, self.pick.read,
        function(i) hub.pick.read = i; hub:reset("read"); hub:rebuild(true, "this") end), true)
    local files = self:cached("read" .. self.pick.read, function() return o.readFiles(self.pick.read) end)
    local pagerH = px(44) + px(14)
    c.room = c.room - pagerH
    local first = self.first.read
    local last = first - 1
    local th, tw = px(72), px(52)
    for i = first, #files do
        local file = files[i]
        local d = o.describeFile(file)
        local tag = c.frame(c.text(d.status, BOLD, 12), { border = px(1), pad = px(5), radius = px(6) })
        local textW = inner - tw - px(14) - tag:getSize().w - px(14)
        local info = VerticalGroup:new{ align = "left", c.para(d.title, SERIF, 18, textW, px(50)), c.gap(2),
            c.text(d.meta ~= "" and (d.source .. " · " .. d.meta) or d.source, SANS, 12, { color = GREY, width = textW }) }
        local row = HorizontalGroup:new{ align = "center", c.tile(file, d.title, tw, th), HorizontalSpan:new{ width = px(14) },
            CenterContainer:new{ dimen = Geom:new{ w = textW, h = th }, info }, HorizontalSpan:new{ width = px(14) }, tag }
        local item = VerticalGroup:new{ align = "left", c.line(1, nil, true), c.gap(8), c.tap(row, function() hub:leave(function() o.open(file) end) end), c.gap(6) }
        if not c.add(item, i == first) then break end
        last = i
    end
    if #files == 0 then c.add(c.text(_("Nothing here yet."), SERIF, 18, { color = GREY }), true) end
    local starts = self.starts.read
    c.footer = (c.pager(#files == 0 and "" or T(_("%1–%2 of %3"), first, last, #files),
        #starts > 0 and function() hub.first.read = table.remove(starts); hub:rebuild(true, "this") end or nil,
        last < #files and function() starts[#starts + 1] = first; hub.first.read = last + 1; hub:rebuild(true, "this") end or nil))
end

-- ── Write ────────────────────────────────────────────────────────────────────
function Hub:pane_write(c)
    local o, inner, hub = self.o, c.inner, self
    local info = self:cached("write", o.writeInfo)
    c.add(c.title(info.greeting, _("Writing desk")), true)
    local col = math.floor(inner / 3)
    local cols = HorizontalGroup:new{ align = "top" }
    for _i, s in ipairs(info.stats) do
        cols[#cols + 1] = CenterContainer:new{ dimen = Geom:new{ w = col, h = px(58) },
            VerticalGroup:new{ align = "left", c.text(s[1], SERIF, 28, { width = col - px(6) }), c.text(s[2], SANS, 13, { color = GREY, width = col - px(6) }) } }
    end
    c.add(VerticalGroup:new{ align = "left", c.line(1), c.gap(4), cols, c.gap(4), c.line(1) })

    local d = info.draft
    local card = c.frame(VerticalGroup:new{ align = "left",
        c.label(d and _("Go on writing") or _("Writing")), c.gap(6),
        c.para(d and d.title or _("Start a draft"), SERIF, 24, inner - 2 * (px(16) + px(2)), px(36)), c.gap(4),
        c.text(d and d.line or _("A new note, tagged #draft"), SANS, 13, { color = GREY, width = inner - 2 * (px(16) + px(2)) }) },
        { border = px(2), pad = px(16) })
    c.add(c.tap(card, function() hub:leave(function() if d then o.resume(d.id) else o.newDraft() end end) end))

    local half = math.floor((inner - px(10)) / 2)
    c.add(HorizontalGroup:new{ align = "top", c.button(_("New draft"), function() hub:leave(o.newDraft) end, true, half), HorizontalSpan:new{ width = px(10) },
        c.button(_("All drafts"), function() hub:leave(o.drafts) end, false, half) })

    if #info.recent > 0 then
        local list = VerticalGroup:new{ align = "left", c.label(_("Recent drafts"), T(_("%1 in all"), info.total)), c.gap(4) }
        for _i, r in ipairs(info.recent) do
            local row = VerticalGroup:new{ align = "left", c.line(1, nil, true), c.gap(8), c.para(r.title, SERIF, 18, inner, px(30)),
                c.text(r.meta, SANS, 12, { color = GREY }), c.gap(8) }
            list[#list + 1] = c.tap(row, function() hub:leave(function() o.resume(r.id) end) end)
        end
        c.add(list)
    end
end

-- ── Highlights ───────────────────────────────────────────────────────────────
function Hub:pane_marks(c)
    local o, inner, hub = self.o, c.inner, self
    local list = self:cached("marks" .. self.pick.marks, function() return o.marksList(self.pick.marks) end)
    c.add(c.title(_("Highlights"), T(_("%1 in all"), #self:cached("marks1", function() return o.marksList(1) end))), true)
    c.add(c.seg({ _("All"), _("Articles"), _("Books") }, self.pick.marks, function(i) hub.pick.marks = i; hub:reset("marks"); hub:rebuild(true, "this") end), true)
    local pagerH = px(44) + px(14)
    c.room = c.room - pagerH
    local first = self.first.marks
    local last = first - 1
    local boxW = inner - 2 * (px(12) + px(1))
    for i = first, #list do
        local h = list[i]
        local d = o.describeMark(h)
        local half = math.floor((boxW - px(8)) / 2)
        local buttons = HorizontalGroup:new{ align = "top", c.button(_("Open source"), function() hub:leave(function() o.openSource(d.file) end) end, false, half),
            HorizontalSpan:new{ width = px(8) }, c.button(_("Write about it"), function() hub:leave(function() o.about(h, d.source) end) end, false, half) }
        local card = c.frame(VerticalGroup:new{ align = "left",
            c.para("“" .. h.text .. "”", ITALIC, 18, boxW, px(120)), c.gap(6),
            c.text(d.kind .. " · " .. d.source .. (d.date ~= "" and (" · " .. d.date) or ""), SANS, 12, { color = GREY, width = boxW }), c.gap(8), buttons },
            { border = px(1), pad = px(12) })
        if not c.add(card, i == first) then break end
        last = i
    end
    if #list == 0 then c.add(c.text(_("No highlights yet."), SERIF, 18, { color = GREY }), true) end
    local starts = self.starts.marks
    c.footer = (c.pager(#list == 0 and "" or T(_("%1–%2 of %3"), first, last, #list),
        #starts > 0 and function() hub.first.marks = table.remove(starts); hub:rebuild(true, "this") end or nil,
        last < #list and function() starts[#starts + 1] = first; hub.first.marks = last + 1; hub:rebuild(true, "this") end or nil))
end

-- ── keys and closing ─────────────────────────────────────────────────────────
function Hub:onHubToday() self:go("today"); return true end
function Hub:onHubRead() self:go("read"); return true end
function Hub:onHubWrite() self:go("write"); return true end
function Hub:onHubMarks() self:go("marks"); return true end
function Hub:onHubOpen()
    if self.tab == "today" and self.o.continue then self:leave(function() self.o.open(self.o.continue.file) end) end
    return true
end
function Hub:onHubAbout()
    if self.tab == "today" and self.o.quote then self:leave(function() self.o.about(self.o.quote, self.o.quote.source) end) end
    return true
end
function Hub:onHubSync() self:leave(self.o.sync); return true end
function Hub:onHubBack()
    if self.tab ~= "today" then self:go("today") else self:close() end
    return true
end
function Hub:onShow() UIManager:setDirty(self, "full"); return true end
function Hub:onCloseWidget()
    UIManager:unschedule(self.loader)
    self[1] = nil
    for _t, tree in pairs(self.trees) do pcall(tree.free, tree) end
    self.trees = {}
    if self.o.onClose then self.o.onClose() end
    for _f, bb in pairs(self.covers) do pcall(bb.free, bb) end
    self.covers = {}
    if self.o.continue and self.o.continue.cover then pcall(self.o.continue.cover.free, self.o.continue.cover); self.o.continue.cover = nil end
    UIManager:setDirty(nil, "full")
end

-- ── the lock screen: the PIN is typed on the screen itself, not into a window with a keyboard ──
-- o = { unlock(pin) → true | false, done(), cancel(), menu(), onClose() }
local Lock = InputContainer:extend{ covers_fullscreen = true }

function Lock:init()
    local w, h = Screen:getWidth(), Screen:getHeight()
    self.pin = ""
    self.dimen = Geom:new{ x = 0, y = 0, w = w, h = h }
    self.top = Geom:new{ x = 0, y = 0, w = w, h = math.floor(h / 8) }
    self.ges_events = { TopMenu = { GestureRange:new{ ges = "tap", range = function() return self.top end } },
        Swipe = { GestureRange:new{ ges = "swipe", range = function() return self.top end } } }
    self.key_events = { LockBack = { { Device.input.group.Back } } }

    local function text(s, face, size, color) return TextWidget:new{ text = s, face = Font:getFace(face, size), fgcolor = color or BLACK, max_width = w - 2 * px(20) } end
    local function gap(n) return VerticalSpan:new{ width = px(n) } end
    -- the keys take what the height leaves (a small screen, landscape)
    local cell = math.min(px(92), math.floor((w - 2 * px(40)) / 3))
    local keyH = math.max(px(34), math.min(px(62), math.floor((h - px(270)) / 4)))
    local space = px(8)
    local function key(label, fn, filled, size)
        return Tap:new{ callback = fn, FrameContainer:new{ bordersize = px(1), padding = 0, margin = 0, radius = px(12), color = BLACK,
            background = filled and BLACK or WHITE, CenterContainer:new{ dimen = Geom:new{ w = cell - 2 * px(1), h = keyH - 2 * px(1) },
            text(label, BOLD, size or 22, filled and WHITE or BLACK) } } }
    end
    local function digit(d) return key(d, function() self:type(d) end) end
    local pad = VerticalGroup:new{ align = "center" }
    local rows = { { digit("1"), digit("2"), digit("3") }, { digit("4"), digit("5"), digit("6") }, { digit("7"), digit("8"), digit("9") },
        { key("←", function() self:erase() end), digit("0"), key(_("Unlock"), function() self:submit() end, true, 15) } }
    for i, keys in ipairs(rows) do
        if i > 1 then pad[#pad + 1] = gap(8) end
        pad[#pad + 1] = HorizontalGroup:new{ keys[1], HorizontalSpan:new{ width = space }, keys[2], HorizontalSpan:new{ width = space }, keys[3] }
    end

    -- the dots and the message below them: the only part that is drawn again while typing
    self.dots = CenterContainer:new{ dimen = Geom:new{ w = w, h = px(34) }, text(" ", SANS, 22) }
    self.note = CenterContainer:new{ dimen = Geom:new{ w = w, h = px(26) }, text(_("PIN of the Kaivou library"), SANS, 14, GREY) }
    self.entry = FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, VerticalGroup:new{ align = "center", self.dots, self.note } }

    local close = Tap:new{ callback = function() self:onLockBack() end,
        FrameContainer:new{ bordersize = 0, padding = px(12), margin = 0, text(_("Close"), BOLD, 14) } }
    local mark = IconWidget:new{ file = ICON_DIR .. "mark.svg", width = px(56), height = px(56), alpha = true }
    self[1] = FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, background = WHITE,
        CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, VerticalGroup:new{ align = "center",
            mark, gap(6), text("Kaivou", SERIF, 30), gap(10), self.entry, gap(10), pad, gap(8), close } } }
end

--- Draws the dots and the message again, and only them.
function Lock:redraw(message)
    local function set(box, s, size, color)
        box[1]:free()
        box[1] = TextWidget:new{ text = s, face = Font:getFace(SANS, size), fgcolor = color }
    end
    local dots = {}
    for i = 1, #self.pin do dots[i] = "●" end
    set(self.dots, #dots > 0 and table.concat(dots, " ") or " ", #dots > 10 and 14 or 22, BLACK)
    set(self.note, message or _("PIN of the Kaivou library"), 14, message and BLACK or GREY)
    UIManager:setDirty(self, function() return "ui", self.entry.dimen end)
end
function Lock:type(d)
    if self.busy or #self.pin >= 20 then return end
    self.pin = self.pin .. d
    self:redraw()
end
function Lock:erase()
    if self.busy or self.pin == "" then return end
    self.pin = self.pin:sub(1, -2)
    self:redraw()
end
function Lock:submit()
    if self.busy then return end
    if #self.pin < 6 then return self:redraw(_("The PIN needs at least 6 digits.")) end
    self.busy = true
    self:redraw(_("Unlocking…"))
    UIManager:forceRePaint()   -- opening the seal takes a moment: say so first
    UIManager:nextTick(function()
        local pin = self.pin
        self.pin = ""
        if self.closed then return end
        if self.o.unlock(pin) then
            self.o.done()      -- the home screen first, then the lock goes: the files do not flash in between
            self:close()
        else
            self.busy = false
            self:redraw(_("Wrong PIN."))
        end
    end)
end
function Lock:close() UIManager:close(self) end
function Lock:onLockBack() self.o.cancel(); self:close(); return true end
function Lock:onTopMenu() self.o.menu(); return true end
function Lock:onSwipe(_, ges)
    if ges and ges.direction == "south" then return self:onTopMenu() end
    return false
end
function Lock:onShowingReader() self:close() end
function Lock:onShow() UIManager:setDirty(self, "full"); return true end
function Lock:onCloseWidget()
    self.closed, self.pin = true, ""
    self.o.onClose()
    UIManager:setDirty(nil, "ui")
end

return {
    show = function(o) local view = Hub:new{ o = o }; UIManager:show(view); return view end,
    lock = function(o) local view = Lock:new{ o = o }; UIManager:show(view); return view end,
}
