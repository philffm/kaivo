-- Run by interop.sh (skipped otherwise): main.lua inside a stand-in for KOReader's modules.
--   phase "plugin":  connect with a code file, sync (the place as the interop test left it: 2 articles, one in "Exam prep"),
--                    collections, the kept key; then open an article: AISH highlights become KOReader highlights, one made
--                    on the reader and note edits go back, closing sends them.
--   phase "plugin2": after the browser changed things (browser-step.mjs edit): a sync brings them into the closed book.
--   phase "plugin3": security: PIN seal (restart, wrong PIN, right PIN), the reader's own Nextcloud login by QR code, and
--                    "Wipe device" in Nextcloud deleting the library from the reader.
local phase = os.getenv("AISH_PHASE")
if phase ~= "plugin" and phase ~= "plugin2" and phase ~= "plugin3" then return end
local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]*$")
package.path = here .. "/../aish.koplugin/?.lua;" .. here .. "/?.lua;" .. package.path
local fsu = require("fsutil")
local json = require("aishlib.json")
local work = os.getenv("AISH_WORK") .. "-plugin"
local home = work .. "/home"
fsu.mkdirp(home); fsu.mkdirp(work .. "/settings"); fsu.mkdirp(work .. "/data")

local shown, flushed = {}, {}
local function mod(name, v) package.loaded[name] = v end
local function widget(kind) return { new = function(_, o) o = o or {}; o.kind = kind; o.onShowKeyboard = function() end; return o end } end
-- settings and sidecars are kept in JSON files between the two phases (KOReader keeps them on disk too)
local function persisted(file)
    local data = json.decode(fsu.read(file) or "{}") or {}
    return data, function() fsu.write(file, json.encode(data)) end
end
local settingsStore, saveSettings = persisted(work .. "/settings.json")
local LuaSettings = { open = function(_, path)
    settingsStore[path] = settingsStore[path] or {}
    local data = settingsStore[path]
    return { data = data, readSetting = function(_, k) return json.val(data[k]) end, saveSetting = function(_, k, v) data[k] = v; saveSettings() end,
        delSetting = function(_, k) data[k] = nil; saveSettings() end, flush = function() flushed[path] = true; saveSettings() end,
        isTrue = function(_, k) return data[k] == true end, flipNilOrTrue = function(_, k) if data[k] == nil or data[k] == true then data[k] = false else data[k] = nil end end, nilOrTrue = function(_, k) return data[k] == nil or data[k] == true end }
end }
local sidecars, saveSidecars = persisted(work .. "/sidecars.json")
_G.G_reader_settings = LuaSettings:open("global"); G_reader_settings:saveSetting("home_dir", home .. "/")   -- as KOReader may keep it: a trailing slash
mod("datastorage", { getSettingsDir = function() return work .. "/settings" end, getDataDir = function() return work .. "/data" end })
mod("dispatcher", { registerAction = function() end })
mod("docsettings", { updateLocation = function() end,
    hasSidecarFile = function(_, f) return sidecars[f] ~= nil end, findSidecarFile = function() return nil end,
    open = function(_, f) sidecars[f] = sidecars[f] or {}; local d = sidecars[f]
        return { readSetting = function(_, k) return d[k] end, saveSetting = function(_, k, v) d[k] = v end, flush = saveSidecars } end })
mod("ui/event", { new = function(_, name, args) return { name = name, args = args } end })
mod("ui/widget/infomessage", widget("info")); mod("ui/widget/inputdialog", widget("input")); mod("ui/widget/confirmbox", widget("confirm"))
mod("ui/widget/textviewer", widget("viewer")); mod("ui/font", { getFace = function() return {} end }); local wrapped = false   -- as KOReader's: true inside wrap (a sync wraps itself once)
-- like KOReader's Trapper, wrap runs f in a coroutine (the background sync yields between its steps)
mod("ui/trapper", { wrap = function(_, f) local was = wrapped; wrapped = true; local ok, err = coroutine.resume(coroutine.create(f)); wrapped = was; assert(ok, err); return true end, isWrapped = function() return wrapped end,
    info = function() return true end, setPausedText = function() end, reset = function() end }); mod("ui/widget/multiinputdialog", widget("multi")); mod("luasettings", LuaSettings); mod("ui/widget/qrmessage", widget("qr"))
-- pressing a button of the last dialog that has it, with what was typed
local function press(label, input)
    for i = #shown, 1, -1 do
        local d = shown[i]
        if d.ok_text == label then table.remove(shown, i); return d.ok_callback() end
        for _, row in ipairs(d.buttons or {}) do
            for _, b in ipairs(row) do
                if b.text == label then
                    if type(input) == "table" then d.getFields = function() return input end else d.getInputText = function() return input end end
                    table.remove(shown, i)
                    return b.callback()
                end
            end
        end
    end
    error("no button " .. label)
end
mod("ui/network/manager", { runWhenOnline = function(_, cb) cb() end, isOnline = function() return true end })
mod("ui/uimanager", { show = function(_, w) shown[#shown + 1] = w end, close = function() end, forceRePaint = function() end,
    nextTick = function(_, cb) cb() end, scheduleIn = function(_, t, cb) if t == 2.5 then return end; cb() end,   -- 2.5: the editor's autosave, which never ends by itself
    unschedule = function() end, setDirty = function() end })
mod("ui/widget/container/widgetcontainer", { extend = function(_, o) o.__index = o; return setmetatable(o, {}) end })
mod("ffi/util", { template = function(s, ...) local a = { ... }; return (s:gsub("%%(%d)", function(i) return tostring(a[tonumber(i)]) end)) end,
    realpath = function(p) return p end, purgeDir = function(d) os.execute("rm -rf '" .. d .. "'") end })
mod("libs/libkoreader-lfs", { attributes = function(p, what)
    if what == "modification" then return fsu.mtime(p) end
    if fsu.exists(p) then return "file" end
    return os.execute("test -d '" .. p .. "'") == 0 and "directory" or nil end,
    touch = function(p, _, m) fsu.touch(p, m) end,
    dir = function(d) local l = fsu.ls(d); local i = 0; return function() i = i + 1; return l[i] end end })
local opened = {}
mod("apps/reader/readerui", { showReader = function(_, f) opened[#opened + 1] = f end })
mod("logger", { info = function() end, warn = print, err = print, dbg = function() end })
mod("socketutil", { set_timeout = function() end, reset_timeout = function() end, FILE_BLOCK_TIMEOUT = 15, FILE_TOTAL_TIMEOUT = 60 })
mod("util", { makePath = fsu.mkdirp, partialMD5 = function() return "none" end, trim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end })
mod("gettext", function(s) return s end)
local RC = { coll = {}, writes = 0 }
function RC:addCollection(n) self.coll[n] = {} end
function RC:addItemsMultiple(files, colls) local c = 0; for f in pairs(files) do for n in pairs(colls) do if not self.coll[n][f] then self.coll[n][f] = { file = f, order = 999 }; c = c + 1 end end end return c end
function RC:write() self.writes = self.writes + 1 end
function RC:removeItem() end
function RC:removeCollection(n) self.coll[n] = nil end
function RC:getOrderedCollection(n) local l = {}; for _, it in pairs(self.coll[n]) do l[#l + 1] = it end; table.sort(l, function(a, b) return (a.order or 0) < (b.order or 0) end); return l end
mod("readcollection", RC); mod("readhistory", { fileDeleted = function() end })
mod("apps/filemanager/filemanager", { instance = nil }); mod("apps/filemanager/filemanagerutil", { getDefaultDir = function() return home end })

local AISH = require("main")
local menu = {}
local plugin = setmetatable({ ui = { menu = { registerToMainMenu = function(_, p) p:addToMainMenu(menu) end } } }, { __index = AISH })
plugin:init()
local sleepFile = home .. "/Kaivo/Why we sleep what the new studies show [ka1].epub"
local function unzipText(file, member)
    local h = io.popen("unzip -p '" .. file .. "' '" .. member .. "' 2>/dev/null"); local t = h:read("*a"); h:close(); return t
end

-- a stand-in for an open book: KOReader's search over the file's text, its annotation list
local marks = require("aishlib.marks")
local function openBook(file, annotations)
    local _, plain = marks._index(unzipText(file, "OEBPS/article.xhtml"))
    local ann = { annotations = annotations or {} }
    function ann:addItem(it) self.annotations[#self.annotations + 1] = it; return #self.annotations end
    local events = {}
    local ds = {}
    local docSettings = { readSetting = function(_, k) return ds[k] end, hasNot = function(_, k) return ds[k] == nil end, makeTrue = function(_, k) ds[k] = true end, data = ds }
    local ui = { annotation = ann, doc_settings = docSettings, toc = { getTocTitleByPage = function() return "Chapter" end, resetToc = function() end, fillToc = function() end }, view = { highlight = { saved_color = "yellow" } },
        handleEvent = function(_, e) events[#events + 1] = e end, dialog = {}, menu = plugin.ui.menu, events = events }
    ui.document = { file = file, canHaveAlternativeToc = function() return true end,
        findAllText = function(_, pat)
            local out, from = {}, 1
            while true do
                local s = plain:find(marks.norm(pat), from, true)
                if not s then break end
                out[#out + 1] = { start = "xp:" .. s, ["end"] = "xp:" .. (s + #pat), prev_text = plain:sub(math.max(1, s - 30), s - 1), next_text = plain:sub(s + #pat, s + #pat + 30) }
                from = s + 1
            end
            return out
        end,
        compareXPointers = function(_, a, b) local x, y = tonumber(a:match("%d+")), tonumber(b:match("%d+")); return x < y and 1 or (x > y and -1 or 0) end }
    plugin.ui = ui
    return ui
end
local function closeBook(ui)
    plugin:onCloseDocument()
    sidecars[ui.document.file] = { annotations = ui.annotation.annotations }; saveSidecars()   -- KOReader saves the book's settings
    plugin.ui = { menu = ui.menu }
end

if phase == "plugin3" then
    local Real = require("aishlib.nc")
    local fakeCalls = {}
    package.loaded["aishlib.nc"] = { serverOf = Real.serverOf, normalizeServer = Real.normalizeServer, new = function()
        local polls = 0
        return {
            startLogin = function(server) fakeCalls[#fakeCalls + 1] = "start " .. server; return { login = server .. "/login/v2/flow/x", token = "T", endpoint = server .. "/login/v2/poll" } end,
            poll = function() polls = polls + 1; if polls == 1 then return false end
                return { server = os.getenv("AISH_URL"):gsub("/$", ""), loginName = "phil", appPassword = "app pass/ü" } end,
            wipeRequested = function(server, pw) fakeCalls[#fakeCalls + 1] = "wipe? " .. pw; return true end,
            wipeDone = function(server, pw) fakeCalls[#fakeCalls + 1] = "wiped " .. pw end,
            revoke = function() fakeCalls[#fakeCalls + 1] = "revoke" end,
        } end }
    local settingsFile = work .. "/settings/aish.lua"
    -- PIN on
    shown = {}
    plugin:togglePin()
    press("OK", "123456"); press("OK", "123456")
    local st = settingsStore[settingsFile]
    assert(st.sealed and not st.master and not st.connection.password, "sealed; nothing in the clear")
    assert(not fsu.read(work .. "/settings.json"):find("app pass", 1, true), "the password is not in the settings file")
    -- a restart: locked; a wrong PIN, then the right one
    for k in pairs(AISH._shared) do AISH._shared[k] = nil end
    local fresh = setmetatable({ ui = { menu = plugin.ui.menu } }, { __index = AISH }); fresh:init()
    assert(fresh:isLocked())
    shown = {}
    fresh:syncNow(); press("Unlock", "000000")
    assert(shown[#shown].text == "Wrong PIN." and fresh:isLocked())
    fresh:syncNow(); press("Unlock", "123456")
    assert(shown[#shown].text and shown[#shown].text:find("Kaivou library: 2 articles", 1, true), "synced after the PIN: " .. tostring(shown[#shown].text))
    local books = fsu.ls(home .. "/Kaivo Books")
    assert(#books == 1 and books[1]:find("^Wells %- Ada Quell %(%x+%)%.epub$"), "the book added in the browser is on the reader: " .. table.concat(books, ", "))
    assert(#fsu.read(home .. "/Kaivo Books/" .. books[1]) == 4000)
    -- the reader's own Nextcloud login by QR code (the PIN stays on: the new login is sealed too)
    shown = {}
    fresh:connectWithNextcloud()
    press("Show QR code", { "127.0.0.1:8766", "My Library" })
    local qr; for _, w in ipairs(shown) do if w.kind == "qr" then qr = w end end
    assert(qr and qr.text == "https://127.0.0.1:8766/login/v2/flow/x", "QR code with the login address")
    local c = settingsStore[settingsFile].connection
    assert(c.flow and c.username == "phil" and c.url == os.getenv("AISH_URL") .. "remote.php/dav/files/phil/" and not c.password, "connected with its own login: " .. tostring(c.url))
    assert(settingsStore[settingsFile].sealed and AISH._shared.secrets.password == "app pass/ü", "the new login sealed with the PIN")
    press("Unlock", "orbit lemon tunnel paper river cloud")   -- the library key was for the old connection: the passphrase once
    assert(shown[#shown].text:find("Kaivou library: 2 articles", 1, true), "synced through the new login: " .. tostring(shown[#shown].text))
    -- lost: "Wipe device" in Nextcloud. The server refuses the login; the reader asks, deletes everything, confirms
    AISH._shared.secrets.password = "revoked"
    assert(fsu.exists(home .. "/Kaivo/Write/Draft from the reader.md"))
    shown = {}
    fresh:syncNow()
    assert(fakeCalls[#fakeCalls - 1] == "wipe? revoked" and fakeCalls[#fakeCalls] == "wiped revoked", table.concat(fakeCalls, ", "))
    assert(#fsu.ls(home .. "/Kaivo") == 0, "articles and drafts deleted")
    assert(#fsu.ls(home .. "/Kaivo Books") == 0, "downloaded books deleted")
    st = settingsStore[settingsFile]
    assert(not st.connection and not st.sealed and not st.master and not AISH._shared.secrets, "login, key and seal deleted")
    assert(not fsu.exists(work .. "/data/aish/index.json"), "library data deleted")
    assert(shown[#shown].text:find("Wipe device", 1, true))
    -- "Disconnect", unlike a wipe, leaves what was written
    fsu.mkdirp(home .. "/Kaivo/Write"); fsu.write(home .. "/Kaivo/Write/mine.md", "mine\n")
    shown = {}
    fresh:disconnect(); press("Disconnect")
    assert(fsu.read(home .. "/Kaivo/Write/mine.md") == "mine\n", "drafts stay on disconnect")
    print("TEST plugin3 OK")
    os.exit(0)
end

if phase == "plugin2" then
    -- the browser edited the comment on the reader's highlight and deleted h-3; the book is closed and was finished
    sidecars[sleepFile].summary = { status = "complete" }; saveSidecars()
    shown = {}
    plugin:syncNow()
    assert(shown[#shown].text:find("Kaivou library: 2 articles", 1, true), shown[#shown].text)
    local items = sidecars[sleepFile].annotations
    local ko, h3
    for _, it in ipairs(items) do
        if it.text == "Short naps of about twenty minutes" then ko = it end
        if it.aish_id == "h-3" then h3 = it end
    end
    assert(ko and ko.note == "Edited in the browser.", "comment edited in the browser → note in the closed book: " .. tostring(ko and ko.note))
    assert(fsu.read(home .. "/Kaivo/Write/Draft from the reader.md") == "Draft from the reader\n\nfinished in the browser\n", "the draft edited in the browser → its file")
    assert(not h3, "highlight deleted in the browser → gone from the book")
    local RCo = require("readcollection")
    local arch = {}; for f in pairs(RCo.coll["Kaivou · Archive"] or {}) do arch[#arch + 1] = f end
    assert(#arch == 1 and arch[1]:find("Why we sleep", 1, true), "finished in KOReader → archived in AISH")
    -- a new layout (render version) reaches the articles already on the reader
    local L = require("aishlib.library")
    local was = L.RENDER_VERSION
    L.RENDER_VERSION = was .. "-next"
    shown = {}
    plugin:syncNow()
    assert(shown[#shown].text:find("2 files written", 1, true), "every file rewritten for the new layout: " .. shown[#shown].text)
    L.RENDER_VERSION = was
    -- "Download everything again": a highlight made on the reader is sent first, the files and records go, everything
    -- comes back; the highlight is back in the book on opening
    sidecars[sleepFile].annotations[#sidecars[sleepFile].annotations + 1] = { text = "the connections between neurons", drawer = "lighten", pos0 = "xp:9", pos1 = "xp:10", page = "xp:9" }
    saveSidecars()
    local before = fsu.read(work .. "/data/aish/index.json")
    -- covers: drawn once, then taken from the cache (a stand-in for KOReader's drawing)
    local drawn = 0
    plugin.drawCover = function(_, info, dir, path)
        drawn = drawn + 1; fsu.mkdirp(dir)
        fsu.write(path, "\255\216\255\224" .. info.title); return fsu.read(path)
    end
    shown = {}
    plugin:downloadAgain(); press("Download again")
    assert(shown[#shown].text:find("Kaivou library: 2 articles on this reader.\n%d+ downloaded, 2 files written"), "downloaded again: " .. tostring(shown[#shown].text))
    local lib = plugin:library()
    local hls = lib.highlightsOf("k-a1")
    local found = false
    for __, h in ipairs(hls) do if h.text == "the connections between neurons" then found = true end end
    assert(found, "the reader's new highlight was sent before starting over, and came back")
    assert(fsu.read(work .. "/data/aish/index.json") ~= before and lib.pendingCount() == 0)
    assert(drawn == 2, "a cover drawn per article: " .. drawn)
    assert(unzipText(sleepFile, "OEBPS/content.opf"):find('href="images/cover.jpg"', 1, true), "the drawn cover is in the EPUB")
    shown = {}
    plugin:downloadAgain(); press("Download again")
    assert(drawn == 2, "downloaded again: the covers come from the cache, nothing is drawn")
    assert(#fsu.ls(work .. "/data/aish-covers") == 2, "the cache holds the covers in use")
    print("TEST plugin2 OK")
    os.exit(0)
end
local function entries() return menu.aish_library.sub_item_table_func() end
assert(menu.aish_library and #entries() == 26, "menu")
assert(entries()[10].text_func() == "Not connected")

local function enc(s) return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end)) end
fsu.write(home .. "/aish-library.txt", "Here is my code:\naish-library://v1?k=webdav&u=" .. enc(os.getenv("AISH_URL")) .. "&n=phil&p=" .. enc("app pass/ü") .. "&r=" .. enc("My Library") .. "&w=" .. enc("orbit lemon tunnel paper river cloud") .. "\n")
assert(#entries() == 27 and entries()[1].text == "Code file found: connect", "a code file on the reader is offered first")
assert(fsu.exists(home .. "/aish-library.txt"), "looking for it removes nothing")
local offered = entries()
offered[1].callback()
assert(#offered == 26 and offered[1].text ~= "Code file found: connect", "used: the entry leaves the open menu")
assert(not fsu.exists(home .. "/aish-library.txt"), "the code file (it holds the login) is removed after reading")
local last = shown[#shown]
assert(last.kind == "info" and last.text:find("Kaivou library: 2 articles", 1, true), "sync result: " .. tostring(last.text))
local files = fsu.ls(home .. "/Kaivo")
assert(#files == 2, "2 files in the Kaivou folder of the home folder: " .. table.concat(files, ", "))
local exam = RC.coll["Kaivou: Exam prep"]
local n = 0; for _ in pairs(exam or {}) do n = n + 1 end
assert(n == 1 and RC.writes == 1, "KOReader collection Kaivou: Exam prep with its file")
-- the AISH tabs as collections, newest first; the top tags; file dates = saved dates; images as files
local function ordered(name) local out = {}; for _, it in ipairs(RC:getOrderedCollection(name)) do out[#out + 1] = it.file:match("[^/]+$") end return table.concat(out, " | ") end
assert(ordered("Kaivou · Inbox") == "Only a summary here (renamed) [ka3].epub | Why we sleep what the new studies show [ka1].epub", "Inbox newest first: " .. ordered("Kaivou · Inbox"))
assert(ordered("Kaivou · Read") == "" and ordered("Kaivou · Archive") == "", "nothing read or archived yet")
assert(ordered("Kaivou #science") == "Why we sleep what the new studies show [ka1].epub", "tag collection")
assert(fsu.mtime(sleepFile) == require("aishlib.library").isoToEpoch("2026-11-02T08:00:00.000Z"), "the file's date is the day it was saved")
-- the EPUB: text with the image inside, book information, table of contents
local xhtml, opf, nav = unzipText(sleepFile, "OEBPS/article.xhtml"), unzipText(sleepFile, "OEBPS/content.opf"), unzipText(sleepFile, "OEBPS/nav.xhtml")
assert(xhtml:find('<img src="images/1.png" alt="A tiny chart"/>', 1, true) and unzipText(sleepFile, "OEBPS/images/1.png"):sub(2, 4) == "PNG", "image inside the EPUB")
assert(not opf:find("cover-image", 1, true), "a 1-pixel image is never the cover (and KOReader's drawing is not available here)")
assert(opf:find("<dc:title>Why we sleep: what the new studies show</dc:title>", 1, true) and opf:find("<dc:publisher>science.example</dc:publisher>", 1, true), "title, site")
assert(opf:find("<dc:subject>science</dc:subject>", 1, true) and opf:find("<dc:date>2026-11-02</dc:date>", 1, true), "tags, date saved")
assert(opf:find("<dc:description>• Sleep consolidates memory.</dc:description>", 1, true), "summary as description")
assert(opf:find('<meta name="calibre:series" content="Exam prep"/>', 1, true), "AISH collection as series")
assert(nav:find(">Summary</a>", 1, true) and not fsu.exists(home .. "/Kaivo/.images"), "table of contents; no loose image files")
-- gesture: the newest unread article opens
plugin:onAishOpenNewest()
assert(opened[#opened] and opened[#opened]:find("Only a summary here", 1, true), "newest unread opened")
local s = settingsStore[work .. "/settings/aish.lua"]
assert(s.master and #s.master == 64 and s.salt and not s.passphrase, "the key is kept, the passphrase is not")
assert(entries()[10].text_func():find("2 articles"), "status line")
assert(#entries() == 26, "connected: no offer for a code file")
-- the writing desk: its numbers and actions (the widgets themselves are KOReader's)
local desk
package.loaded["aishlib.deskview"] = { show = function(o) desk = o end }
plugin:onAishShowDesk()
assert(desk and desk.greeting and #desk.stats == 3 and desk.new and desk.sync, "the writing desk gets its model")
local before = #shown
desk.new()
assert(#shown == before + 1 and shown[#shown].kind == "input" and shown[#shown].title == "0 words", "New opens an empty draft: " .. tostring(shown[#shown].title))
shown[#shown].close_callback()
-- the hub screen: its model and actions
local hub
package.loaded["aishlib.hubview"] = { show = function(o) hub = o end }
plugin:onAishShowHome()
assert(hub and hub.continue and hub.continue.title ~= "" and #hub.week.days == 7, "the home screen gets its model")
local n = #opened
hub.open(hub.continue.file); assert(#opened == n + 1 and opened[#opened] == hub.continue.file, "Continue opens it")
local counts = hub.readCounts()
assert(counts.inbox >= 1 and counts.fav >= 0 and counts.books >= 0, "the Read pane counts")
local inbox = hub.readFiles(1)
local row = hub.describeFile(inbox[1])
assert(#inbox == counts.inbox and row.title ~= "" and row.status == "New", "a row of the Read pane: " .. tostring(row.title) .. " " .. tostring(row.status))
local info = hub.writeInfo()
assert(info.greeting and #info.stats == 3 and info.total >= 0, "the Write pane")
assert(type(hub.marksList(1)) == "table" and type(hub.marksList(2)) == "table" and type(hub.marksList(3)) == "table", "the Highlights pane")
local shownBefore = #shown
hub.newDraft()
assert(#shown == shownBefore + 1 and shown[#shown].kind == "input", "New draft opens the editor")
hub = nil; shown[#shown].close_callback(); assert(hub, "leaving the editor leads back hub")
assert(hub.status() and hub.status():find("Synced", 1, true), "the head says how current the library is: " .. tostring(hub.status()))
local fresh = hub.reload()
assert(fresh.continue and fresh.readFiles and fresh.open and fresh.status and fresh.reload, "a reload keeps the actions")
hub = nil
-- at start: only when asked for, and never twice into a start that did not come through
plugin:deskAtStart(); assert(not hub, "off by default")
plugin.settings:saveSetting("desk_at_start", true); plugin:deskAtStart()
assert(hub and not plugin.settings:isTrue("desk_starting"), "shown, and the mark taken away once it stood")
hub = nil; plugin.settings:saveSetting("desk_starting", true); plugin:deskAtStart()
assert(not hub and not plugin.settings:isTrue("desk_at_start"), "a start that did not come through switches it off")
-- with the PIN protection on, the start shows the lock screen and then the home screen (Close: nothing opens, nothing is switched off)
do
    local isLocked, unlock = plugin.isLocked, plugin.unlock
    local locked, screen = true, nil
    package.loaded["aishlib.hubview"].lock = function(o) screen = o; return o end
    plugin.isLocked = function() return locked end
    plugin.unlock = function(_, pin) if pin == "123456" then locked = false; return true end return false end
    plugin.settings:saveSetting("desk_at_start", true); plugin:deskAtStart()
    assert(screen and not hub and not plugin.settings:isTrue("desk_starting"), "locked: the lock screen first")
    screen.cancel(); screen.onClose()
    assert(not hub and plugin.settings:isTrue("desk_at_start"), "Close: nothing opens, the setting stays")
    screen = nil; plugin:onAishShowHome()
    assert(screen and not hub, "the home screen from the menu goes through the lock screen too")
    assert(not screen.unlock("000000") and not hub, "wrong PIN: no home screen")
    assert(screen.unlock("123456")); screen.done(); screen.onClose()
    assert(hub, "unlocked: the home screen opens")
    hub = nil; screen = nil; locked = true
    local askPin, asked = plugin.askPin, nil
    plugin.askPin = function(_, onOk) asked = onOk end
    plugin.settings:saveSetting("lock_starting", true); plugin:deskAtStart()
    assert(asked and not screen and not plugin.settings:isTrue("lock_starting"), "a start the lock screen did not get through: the window instead")
    hub = nil; plugin.settings:saveSetting("desk_at_start", false)
    plugin.isLocked, plugin.unlock, plugin.askPin = isLocked, unlock, askPin
end

-- second sync: the kept key opens the place (no passphrase), nothing new
shown = {}
plugin:syncNow()
assert(shown[#shown].text:find("0 downloaded, 0 files written, 0 removed", 1, true), shown[#shown].text)
for _, w in ipairs(shown) do assert(w.kind ~= "input", "no passphrase asked") end

-- a wrong kept key (place made anew elsewhere) asks for the passphrase instead of failing
local master_ok = s.master
s.master = string.rep("00", 32)
shown = {}
plugin:syncNow()
local asked = false
for _, w in ipairs(shown) do if w.kind == "input" and w.title:find("Passphrase") then asked = true end end
assert(asked, "asks for the passphrase when the kept key no longer opens the place")

-- stage 2: open the sleep article
s.master = master_ok
local ui = openBook(sleepFile)
plugin:onReaderReady()
local items = ui.annotation.annotations
local by = {}
for _, it in ipairs(items) do by[it.aish_id] = it end
assert(#items == 3 and by["h-1"] and by["h-2"] and by["h-3"], "the 3 AISH highlights became KOReader highlights: " .. #items)
assert(by["h-1"].note == "Matches chapter 3 of the textbook." and by["h-1"].drawer == "lighten" and by["h-1"].color == "yellow", "comment as note")
assert(by["h-2"].drawer == "underscore" and by["h-1"].chapter == "Chapter", "AI one underlined")
assert(#ui.events == 1 and ui.events[1].name == "AnnotationsModified", "KOReader told once")
assert(ui.doc_settings.data.alternative_toc == nil, "an EPUB brings its own table of contents")
-- the reader: a new highlight with a note, the comment on h-1 edited, the AI highlight removed
items[#items + 1] = { text = "Short naps of about twenty minutes", drawer = "lighten", pos0 = "xp:1", pos1 = "xp:2", page = "xp:1", note = "Try it this week." }
plugin:onAnnotationsModified()
assert(items[#items].aish_id and items[#items].aish_id:match("^ko_"), "linked right away (saved with the book)")
by["h-1"].note = "Matches chapter 3 - and chapter 5."
for i = #items, 1, -1 do if items[i].aish_id == "h-2" then table.remove(items, i) end end
plugin:onAnnotationsModified()
shown = {}
closeBook(ui)   -- online: sent right away, quietly
for _, w in ipairs(shown) do assert(not (w.text and w.text:find("failed")), "no error: " .. tostring(w.text)) end
assert(settingsStore[work .. "/settings/aish.lua"].last_sync.pending == 0, "everything sent")
assert(ordered("Kaivou · Read") == "Why we sleep what the new studies show [ka1].epub" and ordered("Kaivou · Inbox") == "Only a summary here (renamed) [ka3].epub", "opened → Read: " .. ordered("Kaivou · Read"))
-- Wi-Fi comes on: a sync when one is due, not before
local before = settingsStore[work .. "/settings/aish.lua"].last_sync.time
plugin:onNetworkConnected()
assert(settingsStore[work .. "/settings/aish.lua"].last_sync.time == before, "not due yet")
settingsStore[work .. "/settings/aish.lua"].last_sync.time = 0
shown = {}
plugin:onNetworkConnected()
assert(settingsStore[work .. "/settings/aish.lua"].last_sync.time > 0, "synced")
for _, w in ipairs(shown) do assert(w.kind ~= "info" and w.kind ~= "viewer", "quietly: " .. tostring(w.text)) end
-- only the newest article on the reader: the older one goes (its highlights are in AISH), and comes back
s.limit = 1
shown = {}
plugin:syncNow()
assert(not fsu.exists(sleepFile) and ordered("Kaivou · Inbox") == "Only a summary here (renamed) [ka3].epub", "limit 1: " .. ordered("Kaivou · Read"))
assert(shown[#shown].text:find("1 removed", 1, true) and shown[#shown].text:find("1 older or archived", 1, true), shown[#shown].text)
s.limit = nil
shown = {}
plugin:syncNow()
assert(fsu.exists(sleepFile) and shown[#shown].text:find("0 downloaded, 1 files written", 1, true), "back, nothing downloaded: " .. shown[#shown].text)
-- messages: every error, short or long, is a window with a Close button
shown = {}
plugin:fail("Short."); assert(shown[#shown].kind == "viewer" and shown[#shown].title)
plugin:fail(string.rep("long ", 100)); assert(shown[#shown].kind == "viewer")
-- right behind a failure Wi-Fi starts no sync (it would block the reader with the message up); five minutes later it does
settingsStore[work .. "/settings/aish.lua"].last_sync.time = 0
shown = {}
plugin:onNetworkConnected()
assert(settingsStore[work .. "/settings/aish.lua"].last_sync.time == 0, "paused after a failure")
AISH._shared.failed = os.time() - 301
plugin:onNetworkConnected()
assert(settingsStore[work .. "/settings/aish.lua"].last_sync.time > 0, "synced again")
-- a draft written on the reader: New draft → Save → the next sync takes it to Kaivou
local draftMenu; for _, e in ipairs(entries()) do if e.text == "Drafts" then draftMenu = e end end
shown = {}
draftMenu.sub_item_table_func()[1].callback()
local editor = shown[#shown]
assert(editor.kind == "input" and editor.fullscreen and editor.save_callback, "a full-screen editor")
assert(editor.save_callback("Draft from the reader\n\nsecond line"))
local last = settingsStore[work .. "/settings/aish.lua"].last_sync.time
plugin:onNetworkConnected()
assert(settingsStore[work .. "/settings/aish.lua"].last_sync.time == last, "no sync while a draft is open")
editor.close_callback()
local listed = draftMenu.sub_item_table_func()
assert(#listed == 2 and listed[2].text == "Draft from the reader", "listed under its first line")
plugin:syncNow()
assert(fsu.read(home .. "/Kaivo/Write/Draft from the reader.md") == "Draft from the reader\n\nsecond line\n")
assert(settingsStore[work .. "/settings/aish.lua"].last_sync.pending == 0, "the draft was sent")
-- a library that did not change leaves the collections alone (the stamp of the last run is kept)
assert(settingsStore[work .. "/settings/aish.lua"].collections_stamp, "the collections stamp is kept")
local writes = RC.writes
plugin:syncNow()
assert(RC.writes == writes, "an unchanged library leaves the collections alone")
-- a background sync hands the reader back between its steps, and stops when something else is wanted
do
    local UIM = require("ui/uimanager")
    local scheduleIn, held = UIM.scheduleIn, {}
    UIM.scheduleIn = function(_, _, cb) held[#held + 1] = cb end
    local ran = 0
    assert(not plugin:interruptSync(function() ran = ran + 1 end), "nothing to interrupt")
    plugin.quiet = true
    plugin:sync()
    assert(#held == 1, "the sync waits after its first step: " .. #held)
    assert(plugin:interruptSync(function() ran = ran + 1 end) and ran == 0, "asked to stop, not run yet")
    local n = 1
    while held[n] do held[n](); n = n + 1 end
    assert(ran == 1, "what was wanted runs once, when the sync has ended: " .. ran)
    assert(not plugin:interruptSync(), "the sync is over")
    plugin.quiet, held = true, {}
    plugin:sync()
    n = 1
    while held[n] do held[n](); n = n + 1 end
    assert(n > 2, "a sync left alone goes through step by step")
    UIM.scheduleIn = scheduleIn
end
print("TEST plugin OK")
