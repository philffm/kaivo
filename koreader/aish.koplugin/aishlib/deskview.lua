--[[--
The writing desk: a full-screen home for writing (greeting, today's numbers, the draft to go on with, a highlight to write
from, what to read next). Everything can be tapped; with a keyboard: N new, Enter continue, D drafts, R read, S sync.

o = { date, battery?, greeting, stats = { { number, label } … }, draft? = { title, line }, quote?, reading?,
      new(), resume(), drafts(), read(), sync(), closed() }

@module aishlib.deskview
]]
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local ButtonTable = require("ui/widget/buttontable")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local OverlapGroup = require("ui/widget/overlapgroup")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local _ = require("gettext")
local Screen = Device.screen

local SERIF = "NotoSerif-Regular.ttf"
local SANS = "NotoSans-Regular.ttf"

local Desk = InputContainer:extend{ covers_fullscreen = true }

function Desk:init()
    local o = self.o
    local w, h = Screen:getWidth(), Screen:getHeight()
    local pad = Screen:scaleBySize(28)
    local inner = w - 2 * pad
    local function gap(n) return VerticalSpan:new{ width = Screen:scaleBySize(n) } end
    local function line(thick) return LineWidget:new{ dimen = Geom:new{ w = inner, h = Screen:scaleBySize(thick) }, background = Blitbuffer.COLOR_BLACK } end
    local function text(s, face, size, grey, width)
        return TextWidget:new{ text = s, face = Font:getFace(face, size), max_width = width or inner, fgcolor = grey and Blitbuffer.COLOR_DARK_GRAY or Blitbuffer.COLOR_BLACK }
    end
    local function act(fn, keep) return function() if not keep then self:close() end; fn() end end

    local page = VerticalGroup:new{ align = "left",
        text(o.battery and (o.date .. "  ·  " .. o.battery) or o.date, SANS, 14, true),
        gap(14), text(o.greeting, SERIF, 30),
        gap(12), line(2), gap(8),
    }
    local row = HorizontalGroup:new{ align = "top" }
    for _i, s in ipairs(o.stats) do
        row[#row + 1] = FrameContainer:new{ bordersize = 0, padding = 0, width = math.floor(inner / #o.stats),
            VerticalGroup:new{ align = "left", text(s[1], SERIF, 28), text(s[2], SANS, 13, true, math.floor(inner / #o.stats) - Screen:scaleBySize(8)) } }
    end
    page[#page + 1] = row
    page[#page + 1] = gap(8)
    page[#page + 1] = line(1)
    page[#page + 1] = gap(18)
    local function card(label, title, detail, fn)
        page[#page + 1] = text(label, SANS, 13, true)
        page[#page + 1] = Button:new{ text = title, align = "left", width = inner, bordersize = Screen:scaleBySize(2), radius = 0, padding = Screen:scaleBySize(14),
            text_font_face = SERIF, text_font_size = 22, text_font_bold = false, callback = fn }
        if detail then page[#page + 1] = text(detail, SANS, 13, true) end
        page[#page + 1] = gap(16)
    end
    if o.draft then card(_("Go on writing"), o.draft.title, o.draft.line, act(o.resume))
    else card(_("Writing"), _("Start a draft"), nil, act(o.new)) end
    if o.quote then
        page[#page + 1] = TextBoxWidget:new{ text = "„" .. o.quote .. "“", face = Font:getFace("NotoSerif-Italic.ttf", 19), width = inner }
        page[#page + 1] = text(_("From your highlights"), SANS, 13, true)
        page[#page + 1] = gap(16)
    end
    if o.reading then card(_("Read next"), o.reading, nil, act(o.read)) end

    local bar = ButtonTable:new{ width = inner, show_parent = self, buttons = { {
        { text = _("New"), callback = act(o.new) }, { text = _("Drafts"), callback = act(o.drafts) },
        { text = _("Sync"), callback = act(o.sync) }, { text = _("Close"), callback = function() self:onDeskClose() end },
    } } }
    local size = Geom:new{ w = w, h = h }
    self.dimen = size
    self[1] = FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, background = Blitbuffer.COLOR_WHITE,
        OverlapGroup:new{ dimen = size:copy(), allow_mirroring = false,
            FrameContainer:new{ bordersize = 0, padding = pad, margin = 0, page },
            BottomContainer:new{ dimen = size:copy(), FrameContainer:new{ bordersize = 0, padding = pad, padding_top = Size.padding.default, margin = 0, background = Blitbuffer.COLOR_WHITE, VerticalGroup:new{ line(2), bar } } },
        } }
    self.key_events = {
        DeskNew = { { "N" } }, DeskResume = { { "Press" } }, DeskDrafts = { { "D" } }, DeskRead = { { "R" } }, DeskSync = { { "S" } },
        DeskClose = { { Device.input.group.Back } },
    }
end

function Desk:close() UIManager:close(self) end
function Desk:onDeskNew() self:close(); self.o.new(); return true end
function Desk:onDeskResume() self:close(); if self.o.draft then self.o.resume() else self.o.new() end; return true end
function Desk:onDeskDrafts() self:close(); self.o.drafts(); return true end
function Desk:onDeskRead() if self.o.reading then self:close(); self.o.read() end; return true end
function Desk:onDeskSync() self:close(); self.o.sync(); return true end
function Desk:onDeskClose() self:close(); if self.o.closed then self.o.closed() end; return true end
function Desk:onShow() UIManager:setDirty(self, "full"); return true end
function Desk:onCloseWidget() UIManager:setDirty(nil, "full") end

return { show = function(o) local d = Desk:new{ o = o }; UIManager:show(d); return d end }
