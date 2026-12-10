--[[--
Kaivou library for KOReader.

Connects to the encrypted sync place of the Kaivou browser extension (a folder on your Nextcloud/WebDAV server, or Kaivou
Cloud), decrypts it
on the reader and keeps a folder of HTML files: per article the AI summary, the full text and your notes. Kaivou collections
become KOReader collections ("Kaivou: <name>").

Highlights are KOReader's own: Kaivou highlights appear as KOReader highlights when an article is opened (AI ones underlined,
comments as notes), and highlights and notes made on the reader go back to Kaivou, like deleting one and opening an article
(it counts as read). Changes made on the reader are sent at the next sync, and when a Kaivou article is closed while online.

Kaivou Cloud: the reader signs in to the account with a code sent by e-mail and keeps that session as its login
(aishlib/cloud.lua), sealed by the PIN like any other.

Security: "Connect with Nextcloud" logs the reader in with its own token (Login Flow v2: a QR code opened on the phone).
"Wipe device" in Nextcloud then removes the Kaivou library from the reader the next time it is online; the token can be
revoked there at once. An optional PIN seals the login and the library key in KOReader's settings (aishlib/vault.lua).

The passphrase is not kept: the key made from it is (like the extension's background worker does), so later syncs do not
spend seconds on key derivation. "Disconnect" forgets the login and the key.

@module koplugin.aish
]]
local DataStorage = require("datastorage")
local Dispatcher = require("dispatcher")
local DocSettings = require("docsettings")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local TextViewer = require("ui/widget/textviewer")
local Trapper = require("ui/trapper")
local InputDialog = require("ui/widget/inputdialog")
local ConfirmBox = require("ui/widget/confirmbox")
local LuaSettings = require("luasettings")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local socketutil = require("socketutil")
local util = require("util")
local _ = require("gettext")
local T = ffiUtil.template

local COLL_PREFIX = "Kaivou: "    -- your Kaivou collections
local TAB_PREFIX = "Kaivou · "     -- the Kaivou tabs: Inbox, Read, Archive
local TAG_PREFIX = "Kaivou #"      -- the most used tags
-- the names before the rename (AISH): still ours, so a sync removes them and the new names take their place
local LEGACY_PREFIXES = { "AISH: ", "AISH · ", "AISH #" }
local function isOurName(name)
    for __, p in ipairs({ COLL_PREFIX, TAB_PREFIX, TAG_PREFIX, LEGACY_PREFIXES[1], LEGACY_PREFIXES[2], LEGACY_PREFIXES[3] }) do
        if name:sub(1, #p) == p then return true end
    end
    return false
end
local TOP_TAGS = 10
local CODE_FILE = "kaivo-library.txt"
local OLD_CODE_FILE = "aish-library.txt"   -- what an extension from before the rename saves

local fs = {
    mkdirp = function(p) util.makePath(p) end,
    exists = function(p) return lfs.attributes(p, "mode") == "file" end,
    read = function(p)
        local f = io.open(p, "rb"); if not f then return nil end
        local s = f:read("*a"); f:close(); return s
    end,
    write = function(p, s)   -- a new file first, then the rename: a reader switched off mid-write keeps the old file
        local f = assert(io.open(p .. ".part", "wb")); f:write(s); f:close()
        assert(os.rename(p .. ".part", p))
    end,
    remove = function(p) os.remove(p) end,
    ls = function(dir)
        local out = {}
        if lfs.attributes(dir, "mode") ~= "directory" then return out end
        for name in lfs.dir(dir) do if name ~= "." and name ~= ".." then out[#out + 1] = name end end
        return out
    end,
    touch = function(p, t) pcall(lfs.touch, p, t, t) end,
}

-- what is being written by hand must also survive an empty battery: the new file is on the disk before it takes the old
-- one's place
local draftFs = setmetatable({
    write = function(p, s)
        local f = assert(io.open(p .. ".part", "wb"))
        assert(f:write(s))
        if ffiUtil.fsyncOpenedFile then ffiUtil.fsyncOpenedFile(f) end
        assert(f:close())
        assert(os.rename(p .. ".part", p))
        if ffiUtil.fsyncDirectory then pcall(ffiUtil.fsyncDirectory, p) end
    end,
}, { __index = fs })

-- KOReader makes one instance of a plugin for the file browser and one for each opened book. What must not differ
-- between them lives here, once: the settings object (two copies would overwrite each other's changes), the PIN-unlocked
-- secrets and whether a sync is running.
local shared = {}

local AISH = WidgetContainer:extend{
    name = "aish",
    is_doc_only = false,
}

function AISH:init()
    shared.settings = shared.settings or LuaSettings:open(DataStorage:getSettingsDir() .. "/aish.lua")
    self.settings = shared.settings
    if not (self.ui and self.ui.document) then shared.browser = self end   -- the file browser's instance outlives a book
    self.data_dir = DataStorage:getDataDir() .. "/aish"
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    if self.ui and self.ui.document then
        shared.was_reading = true
        self:interruptSync()   -- a book was opened another way: the background sync gets out of its way
    elseif shared.was_reading then   -- back from a book: as the launcher, the home screen comes back
        shared.was_reading = nil
        if self.settings:isTrue("desk_at_start") and self:isConnected() and not self:isLocked() then
            UIManager:scheduleIn(0.5, function() if not shared.home then self:onAishShowHome() end end)
        end
    end
    if not shared.desk_offered then
        shared.desk_offered = true   -- once per start of KOReader
        UIManager:scheduleIn(1, function() self:deskAtStart() end)
    end
end

function AISH:onDispatcherRegisterActions()
    Dispatcher:registerAction("aish_sync", { category = "none", event = "AishSync", title = _("Kaivou: sync library"), general = true })
    Dispatcher:registerAction("aish_newest", { category = "none", event = "AishOpenNewest", title = _("Kaivou: open newest unread"), general = true })
    Dispatcher:registerAction("aish_home", { category = "none", event = "AishShowHome", title = _("Kaivou: home"), general = true })
    Dispatcher:registerAction("aish_desk", { category = "none", event = "AishShowDesk", title = _("Kaivou: writing desk"), general = true })
    Dispatcher:registerAction("aish_inbox", { category = "none", event = "AishShowInbox", title = _("Kaivou: show Inbox"), general = true })
end

-- ── messages ──────────────────────────────────────────────────────────────
-- how long a background sync sends (the reader does not react meanwhile); from the menu it sends until done or stopped
local SEND_SECONDS_QUIET = 30
-- a background sync cannot be stopped by a tap: it downloads for this long at most, the rest follows later
local DOWNLOAD_SECONDS_QUIET = 30
-- after a sync with problems, nothing starts by itself for this long: it would block the reader with the message still up
local AUTO_PAUSE = 5 * 60
local function notify(text, timeout)
    UIManager:show(InfoMessage:new{ text = text, timeout = timeout })
end

--- A message that has to be read (every error, a sync with problems): a window that scrolls and has a Close button.
--- A popup shows no way to close it, and one taller than the screen cannot be scrolled or may leave no place to tap.
local function report(text)
    UIManager:show(TextViewer:new{ title = _("Kaivou library"), text = text })
end

-- ── settings ────────────────────────────────────────────────────────────────
function AISH:conn() return self.settings:readSetting("connection") end
function AISH:isConnected() local c = self:conn(); return c and c.url and c.url ~= "" end
--- A path as KOReader names the open book: real path, no doubled or trailing slashes (a home folder set as
--- "/mnt/onboard/" made "/mnt/onboard//Kaivo/…", and the open article was never recognised).
local function normPath(p)
    if not p then return p end
    local dir, name = p:match("^(.*)/([^/]*)$")
    local real = dir and dir ~= "" and ffiUtil.realpath(dir)
    p = real and (real .. "/" .. name) or p
    return (p:gsub("//+", "/"):gsub("(.)/$", "%1"))
end
AISH.normPath = normPath
AISH._shared = shared   -- for the tests: a restart of KOReader starts with none

function AISH:outDir()
    local d = self.settings:readSetting("folder")
    if not (d and d ~= "") then
        local home = G_reader_settings:readSetting("home_dir") or require("apps/filemanager/filemanagerutil").getDefaultDir()
        local base = home or DataStorage:getDataDir()
        d = base .. "/Kaivo"
        -- before the rename the folder was called AISH: an existing one stays in use (its files are known by their paths)
        local old = base .. "/AISH"
        if lfs.attributes(old, "mode") == "directory" and lfs.attributes(d, "mode") ~= "directory" then d = old end
    end
    return (d:gsub("//+", "/"):gsub("(.)/$", "%1"))
end
function AISH:save() self.settings:flush() end

-- ── secrets: the Nextcloud password and the library key, plain or sealed with a PIN ──
function AISH:isSealed() return self.settings:readSetting("sealed") ~= nil end
function AISH:isLocked() return self:isSealed() and not shared.secrets end
function AISH:secret(name)
    if self:isSealed() then return shared.secrets and shared.secrets[name] end
    if name == "password" then local c = self:conn(); return c and c.password end
    return self.settings:readSetting("master")
end
--- Stores secrets: sealed while the PIN protection is on and unlocked; a new login while it is locked turns it off.
function AISH:setSecrets(changes)
    local Vault = require("aishlib.vault")
    local sealed = self.settings:readSetting("sealed")
    if sealed and shared.vault_key then
        shared.secrets = shared.secrets or {}
        for k, v in pairs(changes) do shared.secrets[k] = v end
        self.settings:saveSetting("sealed", Vault.seal(shared.secrets, shared.vault_key, Vault.saltOf(sealed), sealed.rounds))
    else
        if sealed then
            self.settings:delSetting("sealed"); shared.secrets, shared.vault_key = nil, nil
            notify(_("The PIN protection was turned off with the new connection. You can turn it on again in the menu."))
        end
        local c = self:conn()
        if changes.password ~= nil and c then c.password = changes.password; self.settings:saveSetting("connection", c) end
        if changes.master ~= nil then self.settings:saveSetting("master", changes.master) end
    end
    self:save()
end
function AISH:saveConnection(conn, secrets)
    self.settings:delSetting("salt")   -- the kept library key belongs to the old place
    if self:isSealed() and shared.vault_key then   -- PIN on and unlocked: the new login is sealed too
        conn.password = nil
        self.settings:saveSetting("connection", conn)
        shared.secrets = { password = secrets.password }
        self:setSecrets({})
    else
        if self:isSealed() then
            self.settings:delSetting("sealed"); shared.secrets, shared.vault_key = nil, nil
            notify(_("The PIN protection was turned off with the new connection. You can turn it on again in the menu."))
        end
        conn.password = secrets.password
        self.settings:saveSetting("connection", conn)
        self.settings:delSetting("master")
    end
    self:save()
end

-- ── menu ────────────────────────────────────────────────────────────────────
function AISH:addToMainMenu(menu_items)
    local entries
    menu_items.aish_library = {
        text = _("Kaivou library"),
        sorting_hint = "tools",
        sub_item_table_func = function() return self:menuEntries(entries) end,
    }
    entries = {
            {
                text = _("Sync now"),
                enabled_func = function() return self:isConnected() end,
                callback = function() self:syncNow() end,
            },
            {
                text = _("Open newest unread"),
                enabled_func = function() return self:isConnected() end,
                callback = function() self:onAishOpenNewest() end,
            },
            {
                text = _("Show Inbox"),
                enabled_func = function() return self:isConnected() end,
                callback = function() self:onAishShowInbox() end,
            },
            {
                text = _("Go to Kaivou folder"),
                enabled_func = function() return lfs.attributes(self:outDir(), "mode") == "directory" end,
                callback = function() self:goToFolder() end,
            },
            {
                text = _("Kaivou home"),
                help_text = _("What to go on reading, one of your highlights and your week, with tabs to your Inbox, the writing desk and your highlights."),
                enabled_func = function() return self:isConnected() end,
                callback = function() self:onAishShowHome() end,
            },
            {
                text = _("Daily goals"),
                help_text = _("Choose what counts each day (reading time, highlights, words written) and how much: the ring on the Kaivou home screen, and the days in a row on which it was closed."),
                sub_item_table_func = function() return self:goalEntries() end,
            },
            {
                text = _("Writing desk"),
                enabled_func = function() return self:isConnected() end,
                callback = function() self:onAishShowDesk() end,
            },
            {
                text = _("Kaivou home as launcher"),
                help_text = _("Opens the Kaivou home screen when KOReader starts and after you close a book. Tap the top edge for KOReader’s menu; “Close” leads to your files."),
                enabled_func = function() return self:isConnected() end,
                checked_func = function() return self.settings:isTrue("desk_at_start") end,
                callback = function() self.settings:saveSetting("desk_at_start", not self.settings:isTrue("desk_at_start")); self:save() end,
            },
            {
                text = _("Drafts"),
                help_text = _("Your Kaivou notes tagged #draft. Each is also a Markdown file in the folder Write inside the Kaivou folder; what you write goes to Kaivou at the next sync."),
                enabled_func = function() return self:isConnected() end,
                sub_item_table_func = function() return self:draftEntries() end,
            },
            {
                text_func = function()
                    local last = self.settings:readSetting("last_sync")
                    if not self:isConnected() then return _("Not connected") end
                    if not last then return _("Not synced yet") end
                    local text = T(_("Last sync: %1 · %2 articles"), os.date("%Y-%m-%d %H:%M", last.time), last.articles or 0)
                    if (last.pending or 0) > 0 then text = text .. " · " .. T(_("%1 not sent"), last.pending) end
                    return text
                end,
                enabled = false,
                separator = true,
            },
            {
                text_func = function()
                    local c = self:conn()
                    if c and c.kind == "cloud" then return T(_("Kaivou Cloud: %1"), c.username or "?") end
                    return _("Connect with Kaivou Cloud")
                end,
                help_text = _([[For accounts with the Support Pass: the library lies encrypted in Kaivou Cloud, no server of your own needed. Switch it on in the Kaivou extension first (Settings → Sync & backup → Add a place → Kaivou Cloud).

The reader signs in with a code sent to your e-mail address, then asks for the six words of the library.]]),
                keep_menu_open = true,
                callback = function(touchmenu) self:connectWithCloud(touchmenu) end,
            },
            {
                text = _("Connect with Nextcloud (QR code)"),
                help_text = _([[The reader gets its own Nextcloud login: scan the code with your phone, log in there and allow access. Nothing to type on the reader.

If the reader is lost: Nextcloud → Settings → Security → Devices & sessions → "Kaivou KOReader" → Wipe device. The login stops working at once, and the next time the reader is online the plugin deletes the Kaivou library, its login and key from it.

Tip: give the reader a Nextcloud user of its own that only has the Kaivou folder shared with it.]]),
                keep_menu_open = true,
                callback = function(touchmenu) self:connectWithNextcloud(touchmenu) end,
            },
            {
                text = _("Connect with a code"),
                help_text = T(_([[In the Kaivou extension: Settings → Sync & backup → your encrypted place → "Show code for the phone" → "Save code as file (KOReader)".

Copy the file %1 into KOReader's home folder (over USB), or paste the code (aish-library://…) here. The file is deleted after it was read: it holds your login.]]), CODE_FILE),
                keep_menu_open = true,
                callback = function(touchmenu) self:connectWithCode(touchmenu) end,
            },
            {
                text = _("Connect manually"),
                keep_menu_open = true,
                callback = function(touchmenu) self:connectManually(touchmenu) end,
            },
            {
                text_func = function() return T(_("Folder: %1"), self:outDir()) end,
                keep_menu_open = true,
                callback = function(touchmenu)
                    require("ui/downloadmgr"):new{
                        onConfirm = function(path)
                            self.settings:saveSetting("folder", path .. "/Kaivo"); self:save()
                            if touchmenu then touchmenu:updateItems() end
                        end,
                    }:chooseDir()
                end,
            },
            {
                text = _("Protect login and key with a PIN"),
                help_text = _([[The Nextcloud login and the key of the library are kept sealed with a PIN; KOReader asks for it once after each start, when the library is synced.

It keeps a lost reader's settings from giving away your login. A short PIN can still be guessed by someone with the copied files and enough computing power, and the articles already on the reader stay readable.]]),
                enabled_func = function() return self:isConnected() end,
                checked_func = function() return self:isSealed() end,
                keep_menu_open = true,
                callback = function(touchmenu) self:togglePin(touchmenu) end,
            },
            {
                text_func = function()
                    return T(_("Format: %1"), (self.settings:readSetting("format") or "epub") == "epub" and "EPUB" or "HTML")
                end,
                sub_item_table = {
                    {
                        text = _("EPUB: book information and cover"),
                        help_text = _([[Each article is a small book: the source as author, the date saved, the tags, the summary as description, the Kaivou collection as series, a cover with the title, and a table of contents. KOReader shows it in its lists, the cover view and Book information.

Writing takes longer, mostly for the covers: the first time, a library of a few hundred articles can take minutes. After that only new or changed articles are written.]]),
                        checked_func = function() return (self.settings:readSetting("format") or "epub") == "epub" end,
                        radio = true,
                        callback = function() self:setFormat("epub") end,
                    },
                    {
                        text = _("HTML: fastest"),
                        help_text = _([[Plain HTML files: written several times faster, no book information. The cover is KOReader's custom cover for the file. Summary, article, key points and notes are the same.]]),
                        checked_func = function() return self.settings:readSetting("format") == "html" end,
                        radio = true,
                        callback = function() self:setFormat("html") end,
                    },
                },
            },
            {
                text_func = function()
                    local n = tonumber(self.settings:readSetting("limit"))
                    local text = T(_("Articles on this reader: %1"), n and tostring(n) or _("all"))
                    if n and self.settings:isTrue("include_favorites") then text = text .. " + " .. _("favourites") end
                    return text
                end,
                help_text = _("Only the newest articles (by the date saved in Kaivou) are put on the reader. Older ones are removed from it after their highlights and notes went out; they stay in Kaivou and come back when you raise the limit. The download still covers the whole library (it is encrypted: the reader cannot tell beforehand which files are the newest)."),
                sub_item_table_func = function()
                    local items = {}
                    for __, n in ipairs({ 20, 50, 100, 250, 0 }) do
                        items[#items + 1] = {
                            text = n == 0 and _("All (can take very long)") or T(_("The newest %1"), n),
                            radio = true,
                            checked_func = function() return (tonumber(self.settings:readSetting("limit")) or 0) == n end,
                            callback = function() self:setLimit(n, "limit") end,
                        }
                    end
                    items[#items].separator = true
                    items[#items + 1] = {
                        text = _("Also all favourites"),
                        help_text = _("Your favourites are put on the reader too, however old they are and also from the archive."),
                        checked_func = function() return self.settings:isTrue("include_favorites") end,
                        callback = function() self.settings:saveSetting("include_favorites", not self.settings:isTrue("include_favorites")); self:setLimit() end,
                    }
                    items[#items + 1] = {
                        text = _("Include archive"),
                        help_text = _("Off: articles archived in Kaivou are not put on the reader (and are removed from it)."),
                        checked_func = function() return self.settings:nilOrTrue("include_archive") end,
                        callback = function() self.settings:flipNilOrTrue("include_archive"); self:setLimit() end,
                    }
                    return items
                end,
            },
            {
                text = _("Include images"),
                help_text = _([[The images saved with the articles, in both formats (up to a few MB per article). Off: smaller files and faster writing; each image shows its description instead.]]),
                checked_func = function() return self.settings:nilOrTrue("images") end,
                callback = function()
                    self.settings:flipNilOrTrue("images"); self:save()
                    notify(_("The articles are written again at the next sync (nothing is downloaded again)."), 3)
                end,
            },
            {
                text = _("Sync automatically"),
                help_text = _("When Wi-Fi comes on or the reader wakes up, and the last sync is more than 30 minutes ago. Not while an article is open; changes made in it are sent when you close it."),
                checked_func = function() return self.settings:nilOrTrue("auto_sync") end,
                callback = function() self.settings:flipNilOrTrue("auto_sync"); self:save() end,
            },
            {
                text = _("Finished articles go to the Kaivou archive"),
                help_text = _("When you mark a Kaivou article as finished in KOReader (or reach its end with that setting), it is archived in Kaivou."),
                checked_func = function() return self.settings:nilOrTrue("finished_archive") end,
                callback = function() self.settings:flipNilOrTrue("finished_archive"); self:save() end,
            },
            {
                text = _("Collections for the 10 most used tags"),
                checked_func = function() return self.settings:nilOrTrue("tag_collections") end,
                callback = function() self.settings:flipNilOrTrue("tag_collections"); self:save() end,
            },
            {
                text = _("Highlights from other books"),
                help_text = _([[Sends the highlights and notes of the other books in KOReader's history to your Kaivou library, at each sync. They show there with the book's title.

The book files are never changed. A comment you write or change in Kaivou becomes the note of that highlight here (if both changed, this reader's wins). A highlight you remove on the reader is removed in Kaivou; one you delete in Kaivou stays in the book.]]),
                enabled_func = function() return self:isConnected() end,
                checked_func = function() return self.settings:isTrue("book_highlights") end,
                keep_menu_open = true,
                callback = function(touchmenu) self:toggleBookHighlights(touchmenu) end,
            },
            {
                text = _("Send changes when closing an article"),
                help_text = _("Highlights, notes and read marks made on the reader go to Kaivou as soon as you close the article, when Wi-Fi is on. Otherwise they go at the next sync."),
                checked_func = function() return self.settings:nilOrTrue("send_on_close") end,
                callback = function() self.settings:flipNilOrTrue("send_on_close"); self:save() end,
            },
            {
                text = _("Download everything again"),
                help_text = _("Removes the Kaivou articles from this reader and downloads the whole library again, with the newest layout. Highlights and notes made on the reader are sent to Kaivou first and come back; reading positions start over."),
                enabled_func = function() return self:isConnected() end,
                keep_menu_open = true,
                callback = function() self:downloadAgain() end,
            },
            {
                text = _("Disconnect"),
                enabled_func = function() return self:isConnected() end,
                keep_menu_open = true,
                callback = function(touchmenu) self:disconnect(touchmenu) end,
            },
    }
end

function AISH:goToFolder()
    local dir = self:outDir()
    if self.ui.document then self.ui:onClose() end
    local FileManager = require("apps/filemanager/filemanager")
    if FileManager.instance then FileManager.instance:reinit(dir) else FileManager:showFiles(dir) end
end

-- ── connecting ──────────────────────────────────────────────────────────────
function AISH:applyCode(text, touchmenu)
    local Code = require("aishlib.code")
    local c = Code.parse(text)
    if not c then notify(_("This is not a Kaivou library code. It starts with aish-library://")); return end
    if c.kind == "cloud" then
        local now = self:conn()
        -- signed in to Kaivou Cloud already: the code brings the folder and the words
        if now and now.kind == "cloud" and self:isLocked() then return self:askPin(function() self:applyCode(text, touchmenu) end) end
        if now and now.kind == "cloud" and self:secret("password") then
            if now.root ~= c.root then self:saveConnection({ kind = "cloud", url = now.url, username = now.username, root = c.root }, { password = self:secret("password") }) end
            if touchmenu then touchmenu:updateItems() end
            return self:syncNow(c.words)
        end
        return self:connectWithCloud(touchmenu, { root = c.root, words = c.words })
    end
    if c.kind ~= "webdav" then notify(_("This reader can only use Kaivou Cloud or a Nextcloud/WebDAV place for now, not S3.")); return end
    self:saveConnection({ url = c.url, username = c.username, root = c.root }, { password = c.password })
    if touchmenu then touchmenu:updateItems() end
    self:syncNow(c.words)
end

--- The code file put on the reader over USB → its path and text, or nil. Nothing is removed here.
function AISH:findCodeFile()
    local FileManagerUtil = require("apps/filemanager/filemanagerutil")
    local home = G_reader_settings:readSetting("home_dir") or FileManagerUtil.getDefaultDir()
    for __, dir in ipairs({ home, DataStorage:getDataDir(), self:outDir() }) do
        for ___, name in ipairs({ CODE_FILE, OLD_CODE_FILE }) do
            local path = dir .. "/" .. name
            local text = fs.read(path)
            if text and text:find("aish%-library://") then return path, text end
        end
    end
end

--- The entries of the menu, asked for each time it opens: a reader that is not connected and holds a code file is offered
--- the way on first.
function AISH:menuEntries(entries)
    if self:isConnected() or not self:findCodeFile() then return entries end
    local list = {}
    list[1] = {
        text = _("Code file found: connect"),
        keep_menu_open = true,
        separator = true,
        -- the file is gone once it is read: the entry leaves the menu that is open, too
        callback = function(touchmenu) table.remove(list, 1); self:connectWithCode(touchmenu) end,
    }
    for __, entry in ipairs(entries) do list[#list + 1] = entry end
    return list
end

function AISH:connectWithCode(touchmenu)
    -- a code file put on the reader over USB wins: typing a long code on an e-ink keyboard is no fun
    local path, text = self:findCodeFile()
    if path then
        os.remove(path)
        logger.info("Kaivou: read the connection code from", path, "and removed the file")
        self:applyCode(text:match("aish%-library://%S+"), touchmenu)
        return
    end
    local dialog
    dialog = InputDialog:new{
        title = _("Kaivou library code"),
        description = T(_("Paste the code from the extension, or put it in a file named %1 in your home folder."), CODE_FILE),
        input_hint = "aish-library://v1?…",
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() self.fresh = nil; UIManager:close(dialog) end },
            { text = _("Connect"), is_enter_default = true, callback = function()
                local text = dialog:getInputText()
                UIManager:close(dialog)
                self:applyCode(text, touchmenu)
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

--- The connection the Nextcloud and WebDAV forms start from: never the Kaivou Cloud one, whose password is the session.
function AISH:davConn()
    local c = self:conn()
    if c and c.kind == "cloud" then return nil end
    return c
end

function AISH:connectManually(touchmenu)
    local c = self:davConn() or {}
    local dialog
    dialog = MultiInputDialog:new{
        title = _("Kaivou library on Nextcloud/WebDAV"),
        fields = {
            { text = c.url or "", hint = _("WebDAV address, e.g. https://cloud.example.com/remote.php/dav/files/you/") },
            { text = c.username or "", hint = _("User") },
            { text = self:davConn() and self:secret("password") or "", text_type = "password", hint = _("App password") },
            { text = c.root or require("aishlib.code").ROOT, hint = _("Folder of the Kaivou place") },
        },
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() self.fresh = nil; UIManager:close(dialog) end },
            { text = _("Save and sync"), callback = function()
                local f = dialog:getFields()
                UIManager:close(dialog)
                if not f[1]:match("^https?://") then notify(_("The address must start with https://")); return end
                self:saveConnection({ url = util.trim(f[1]), username = util.trim(f[2]), root = util.trim(f[4]) ~= "" and util.trim(f[4]) or require("aishlib.code").ROOT }, { password = f[3] })
                if touchmenu then touchmenu:updateItems() end
                self:syncNow()
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

-- ── drafts (aishlib/drafts.lua) ─────────────────────────────────────────────
function AISH:draftsDir() return self:outDir() .. "/Write" end
function AISH:drafts(lib)
    return require("aishlib.drafts").new({ lib = lib, dir = self:draftsDir(), fs = draftFs })
end
--- Files and notes brought together; a draft that is open in the editor waits.
function AISH:reconcileDrafts(drafts, pulled)
    local ok, res = pcall(function() return drafts.reconcile({ pulled = pulled, open = shared.editing_draft }) end)
    if not ok then logger.err("Kaivou: drafts failed", res); return nil end
    for __, f in ipairs(res.tooLong) do logger.warn("Kaivou: draft too long, not sent", f) end
    for __, f in ipairs(res.conflicts) do logger.warn("Kaivou: draft changed in two places, copy", f) end
    return res
end

function AISH:draftEntries()
    local entries = { { text = _("New draft"), keep_menu_open = true, separator = true, callback = function(touchmenu) self:editDraft(nil, touchmenu) end } }
    local lib = self:library()
    for __, d in ipairs(self:drafts(lib).list()) do
        entries[#entries + 1] = {
            text = d.title, keep_menu_open = true,
            callback = function(touchmenu) self:editDraft(d.id, touchmenu) end,
            hold_callback = function(touchmenu) self:deleteDraft(d, touchmenu) end,
        }
    end
    return entries
end

-- ── the home screen (aishlib/hub.lua, hubview.lua) ──────────────────────────
--- Today counts as a day of reading or writing. → whether anything changed
function AISH:markDay(words)
    local log, changed = require("aishlib.hub").mark(self.settings:readSetting("week"), os.date("%Y-%m-%d"), words)
    if changed then self.settings:saveSetting("week", log) end
    return changed
end

--- The daily goals: what goes into the ring is chosen part by part (not everyone writes on a reader), each with its number.
function AISH:setGoal(key, field, value)
    local goals = self.settings:readSetting("goals") or {}
    goals.on = goals.on or {}
    if field == "on" then goals.on[key] = value else goals[key] = value end
    self.settings:saveSetting("goals", goals); self:save()
end

local GOAL_NAMES = {
    minutes = { _("Count reading time"), _("Minutes a day: %1"), 240, 5 },
    highlights = { _("Count highlights"), _("Highlights a day: %1"), 30, 1 },
    words = { _("Count words written"), _("Words a day: %1"), 2000, 50 },
}

function AISH:pickGoal(key, after)
    local H = require("aishlib.hub")
    local name = GOAL_NAMES[key]
    UIManager:show(require("ui/widget/spinwidget"):new{
        title_text = _("Daily goals"), info_text = T(name[2], "…"),
        value = H.target(self.settings:readSetting("goals"), key), value_min = 1, value_max = name[3], value_step = name[4], default_value = H.GOALS[key],
        callback = function(spin) self:setGoal(key, "number", spin.value); if after then after() end end,
    })
end

function AISH:goalEntries()
    local H = require("aishlib.hub")
    local out = {}
    for __, key in ipairs(H.PARTS) do
        local function on() return H.counts(self.settings:readSetting("goals"), key) end
        out[#out + 1] = { text = GOAL_NAMES[key][1], checked_func = on, callback = function() self:setGoal(key, "on", not on()) end }
        out[#out + 1] = {
            text_func = function() return T(GOAL_NAMES[key][2], H.target(self.settings:readSetting("goals"), key)) end,
            enabled_func = on, keep_menu_open = true, separator = true,
            callback = function(touchmenu) self:pickGoal(key, function() if touchmenu then touchmenu:updateItems() end end) end,
        }
    end
    return out
end

--- The same from the home screen: tap the ring. One row a part: in or out, and its number.
function AISH:editGoals(after)
    local H = require("aishlib.hub")
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local function again() UIManager:close(dialog); if after then after() end; self:editGoals(after) end
    local rows = {}
    for __, key in ipairs(H.PARTS) do
        local saved = self.settings:readSetting("goals")
        local on = H.counts(saved, key)
        rows[#rows + 1] = {
            { text = (on and "☑ " or "☐ ") .. GOAL_NAMES[key][1], callback = function() self:setGoal(key, "on", not on); again() end },
            { text = T(GOAL_NAMES[key][2], H.target(saved, key)), enabled = on, callback = function() UIManager:close(dialog); self:pickGoal(key, function() if after then after() end; self:editGoals(after) end) end },
        }
    end
    dialog = ButtonDialog:new{ title = _("Daily goals"), title_align = "center", buttons = rows }
    UIManager:show(dialog)
end

function AISH:openFile(file)
    if self.ui.document then
        if self.ui.document.file ~= file then self.ui:switchDocument(file) end
    else require("apps/reader/readerui"):showReader(file) end
end

--- What to go on reading: the latest book or article in KOReader's history that is not finished, else the newest unread.
function AISH:continueModel(lib)
    local H = require("aishlib.hub")
    local history = require("readhistory")
    pcall(function() history:reload() end)
    local open = self.ui.document and self.ui.document.file
    local function settingsOf(file)
        if file == open and self.ui.doc_settings then return self.ui.doc_settings end
        if DocSettings:hasSidecarFile(file) then return DocSettings:open(file) end
    end
    local file, pct = H.continueFile(history.hist, function(f)
        if lfs.attributes(f, "mode") ~= "file" then return nil end
        local ds = settingsOf(f)
        if not ds then return nil end
        local p = tonumber(ds:readSetting("percent_finished")) or 0
        if f == open then
            pcall(function() p = self.ui.document:getCurrentPage() / self.ui.document:getPageCount() end)
        end
        local summary = ds:readSetting("summary")
        return p, type(summary) == "table" and summary.status == "complete"
    end)
    local label = _("Continue")
    if not file then file, pct, label = self:newestUnread(), 0, _("Read next") end
    if not file then return nil end
    local id = lib.articleOfFile(file)
    local art = id and lib.article(id)
    local c
    if art then c = H.article(art.values)
    else
        local ds = settingsOf(file)
        c = H.book(file, ds and ds:readSetting("doc_props"))
    end
    c.file, c.percent, c.label = file, pct, label
    if c.source == "" then c.source = art and _("Article") or _("Book") end
    local ok, cover = pcall(function()
        return require("apps/filemanager/filemanagerbookinfo"):getCoverImage(file == open and self.ui.document or nil, file)
    end)
    if ok then c.cover = cover end
    return c
end

--- Where a highlight is from: its file on this reader (nil when it is not here) and what to call it.
function AISH:highlightSource(lib, h)
    if h.bookId then
        local link = (lib.books.links[h.bookId] or {})[h.id]
        local file = link and link.file
        if file and lfs.attributes(file, "mode") ~= "file" then file = nil end
        return file, h.title or _("Book")
    end
    local id = lib.articleOfPage(h.url)
    if not id then return nil, _("Your highlight") end
    local art = lib.article(id)
    local st = lib.state[id]
    local file = st and lfs.attributes(st.file, "mode") == "file" and st.file or nil
    return file, art and require("aishlib.hub").article(art.values).title or _("Article")
end

function AISH:openHighlight(file)
    if file then self:openFile(file) else notify(_("The source of this highlight is not on this reader."), 3) end
end

--- A new draft that starts with the highlight as a quotation.
function AISH:writeAbout(h, source, after)
    self:editDraft(nil, nil, after, "> " .. h.text .. "\n> — " .. source .. "\n\n")
end

--- Reading time per day since `from` from KOReader's statistics (opened read-only), or nil when they are off or not there.
function AISH:readingByDay(from)
    local st = G_reader_settings and G_reader_settings:readSetting("statistics")
    if type(st) == "table" and st.is_enabled == false then return nil end
    local path = DataStorage:getSettingsDir() .. "/" .. require("aishlib.stats").FILE
    if lfs.attributes(path, "mode") ~= "file" then return nil end
    local ok, res = pcall(function()
        local conn = require("lua-ljsqlite3/init").open(path, "ro")
        local ok2, rows = pcall(function() return require("aishlib.stats").perDay(function(sql) return conn:exec(sql) end, from) end)
        pcall(conn.close, conn)
        if not ok2 then error(rows) end
        return rows
    end)
    if not ok then logger.warn("Kaivou: statistics not read", res) end
    return ok and res or nil
end

function AISH:homeModel(tab)
    local H = require("aishlib.hub")
    local json = require("aishlib.json")
    local lib = self:library()
    local today = os.date("%Y-%m-%d")
    local reading = self:readingByDay(os.time() - 63 * 86400)
    -- the days read on the phone, the browser and other readers count too
    if reading then reading = H.addOthers(reading, lib.otherActivity()) end
    local days, active, words, seconds = H.week(self.settings:readSetting("week"), today, reading)
    local letters = { _("Mo"), _("Tu"), _("We"), _("Th"), _("Fr"), _("Sa"), _("Su") }
    local log, goals = self.settings:readSetting("week"), H.goals(self.settings:readSetting("goals"))
    local marks = H.marksByDay(H.highlights(lib))
    for __, d in ipairs(days) do d.letter, d.ring = letters[d.weekday], H.ring(d.day, log, reading, marks, goals) end
    local streak = H.streak(today, log, reading, marks, goals)
    local battery
    pcall(function() battery = require("device"):getPowerDevice():getCapacity() .. " %" end)
    local quote = H.quote(lib, math.random)
    if quote then
        local file, source = self:highlightSource(lib, quote)
        quote.file, quote.source = file, source
    end
    local function exists(f) return lfs.attributes(f, "mode") == "file" end
    local o = {
        tab = tab, date = os.date("%a %d %B"), battery = battery, continue = self:continueModel(lib), quote = quote,
        week = { days = days, streak = streak,
            label = reading and T(_("%1 days · %2 read"), active, H.duration(seconds)) or T(_("%1 days · %2 words"), active, words) },
    }
    function o.readFiles(kind)
        local out = {}
        if kind == 1 then
            for __, f in ipairs(self:inboxFiles()) do if exists(f) then out[#out + 1] = f end end
        elseif kind == 2 then
            local list = {}
            for key, e in pairs(lib.index) do
                local id = e.type == "article" and not e.deleted and e.fav and key:match("^article:(.+)$")
                local st = id and lib.state[id]
                if st and exists(st.file) then list[#list + 1] = { file = st.file, ts = e.ts or "" } end
            end
            table.sort(list, function(a, b) return a.ts > b.ts end)
            for i, it in ipairs(list) do out[i] = it.file end
        else
            for __, f in ipairs(self:otherBooks(lib)) do if exists(f) then out[#out + 1] = f end end
        end
        return out
    end
    function o.readCounts()
        local files = {}
        for kind = 1, 3 do files[kind] = #o.readFiles(kind) end
        return { inbox = files[1], fav = files[2], books = files[3] }
    end
    function o.describeFile(file)
        local id = lib.articleOfFile(file)
        local art = id and lib.article(id)
        local ds = DocSettings:hasSidecarFile(file) and DocSettings:open(file) or nil
        local pct = ds and tonumber(ds:readSetting("percent_finished")) or 0
        local r
        if art then
            r = H.article(art.values)
            r.meta = tostring(json.val(art.values.timestamp) or ""):match("^%d%d%d%d%-%d%d%-%d%d") or ""
        else
            r = H.book(file, ds and ds:readSetting("doc_props"))
            r.meta = _("Book")
        end
        r.status = pct >= 0.9 and _("Done") or pct > 0 and (math.floor(pct * 100 + 0.5) .. " %") or _("New")
        return r
    end
    function o.cover(file) return require("apps/filemanager/filemanagerbookinfo"):getCoverImage(nil, file) end
    function o.writeInfo()
        local d = self:deskModel()
        local list = self:drafts(lib).list()
        local recent = {}
        for i = 2, math.min(#list, 4) do recent[#recent + 1] = { id = list[i].id, title = list[i].title, meta = tostring(list[i].at or ""):match("^%d%d%d%d%-%d%d%-%d%d") or "" } end
        return { greeting = d.greeting, stats = d.stats, draft = d.draft, recent = recent, total = #list }
    end
    local marks
    function o.marksList(kind)
        marks = marks or H.highlights(lib, 300)
        if kind == 1 then return marks end
        local out = {}
        for __, h in ipairs(marks) do if (kind == 3) == (h.bookId ~= nil) then out[#out + 1] = h end end
        return out
    end
    function o.describeMark(h)
        local file, source = self:highlightSource(lib, h)
        return { file = file, source = source, kind = h.bookId and _("Book") or _("Article"), date = tostring(h.time):match("^%d%d%d%d%-%d%d%-%d%d") or "" }
    end
    return o
end

--- The home screen, on the pane `tab` ("today" · "read" · "write" · "marks").
--- How current the library is, for the head of the home screen.
function AISH:syncStatus()
    if shared.syncing or self.home_pending then return _("Syncing…") end
    local last = self.settings:readSetting("last_sync")
    local text
    if shared.failed and os.time() - shared.failed < AUTO_PAUSE then text = _("The last sync did not get through")
    elseif not last or not last.time then text = _("Not synced yet")
    else
        local s = math.max(0, os.time() - last.time)
        text = s < 60 and _("Synced just now") or s < 3600 and T(_("Synced %1 min ago"), math.floor(s / 60))
            or s < 86400 and T(_("Synced %1 h ago"), math.floor(s / 3600)) or T(_("Synced %1"), os.date("%Y-%m-%d", last.time))
    end
    if not NetworkMgr:isOnline() then text = text .. " · " .. _("Wi-Fi off") end
    return text
end

--- Opening the home screen brings the library up to date when that is due and Wi-Fi is on (it never switches Wi-Fi on).
function AISH:homeSync()
    if not self:autoSyncDue() then return end
    self.home_pending = true
    if shared.home then shared.home:refresh() end   -- "Syncing…" is on the screen before the reader is held
    UIManager:scheduleIn(1, function()
        self.home_pending = nil
        self:autoSync()
        if not shared.syncing and shared.home then shared.home:refresh() end
    end)
end

function AISH:onAishShowHome(tab)
    if not self:isConnected() then notify(_("Connect the Kaivou library first."), 3); return true end
    if self:isLocked() then self:showLock(function() self:onAishShowHome(tab) end); return true end
    local ok, err = pcall(function()
        local o = self:homeModel(type(tab) == "string" and tab or nil)
        local function back(pane) return function() self:onAishShowHome(pane) end end
        o.open = function(file) self:openFile(file) end
        o.openSource = function(file) self:openHighlight(file) end
        o.about = function(h, source) self:writeAbout(h, source, back("marks")) end
        o.newDraft = function() self:editDraft(nil, nil, back("write")) end
        o.resume = function(id) self:editDraft(id, nil, back("write")) end
        o.drafts = function() self:showDraftList(back("write")) end
        o.sync = function() self:syncNow() end
        o.editGoals = function() self:editGoals(function() if shared.home then shared.home:refresh() end end) end
        o.status = function() return self:syncStatus() end
        o.reload = function()   -- after a sync: the same screen with new data
            local fresh = self:homeModel(nil)
            for k in pairs(o) do if type(o[k]) == "function" and k ~= "reload" then fresh[k] = fresh[k] or o[k] end end
            fresh.reload = o.reload
            return fresh
        end
        o.onClose = function() shared.home = nil end
        o.busy = function(fn) return self:interruptSync(fn) end
        o.menu = function()   -- KOReader's own top menu, above the home screen
            local function show() if self.ui.menu and self.ui.menu.onShowMenu then self.ui.menu:onShowMenu() end end
            if not self:interruptSync(show) then show() end
        end
        shared.home = require("aishlib.hubview").show(o)
        self:homeSync()
    end)
    if not ok then logger.err("Kaivou: home screen failed", err); notify(_("The home screen could not be opened."), 3) end
    return true
end

-- ── the writing desk (aishlib/desk.lua, deskview.lua) ───────────────────────
local AUTOSAVE_S = 2.5
function AISH:deskModel()
    local D = require("aishlib.desk")
    local lib = self:library()
    local list = self:drafts(lib).list()
    local words, streak = D.stats(self.settings:readSetting("writing"), os.date("%Y-%m-%d"))
    local latest = list[1]
    local inDraft = latest and D.words(self:drafts(lib).read(latest.id)) or 0
    local part = D.partOfDay(tonumber(os.date("%H")))
    local battery
    pcall(function() battery = require("device"):getPowerDevice():getCapacity() .. " %" end)
    local unread = self:newestUnread()
    return {
        date = os.date("%a %d %B"), battery = battery,
        greeting = part == "morning" and _("Good morning.") or part == "day" and _("Good day.") or _("Good evening."),
        stats = { { tostring(words), _("words today") }, { tostring(streak), _("days in a row") }, { tostring(inDraft), _("in the draft") } },
        draft = latest and { id = latest.id, title = latest.title, line = T(_("%1 words"), inDraft) } or nil,
        quote = D.quote(lib, math.random),
        reading = unread and (unread:match("([^/]+)$"):gsub("%.%w+$", ""):gsub("%s*%[%w+%]$", "")) or nil,
    }
end

function AISH:onAishShowDesk(closed)
    if not self:isConnected() then notify(_("Connect the Kaivou library first."), 3); return true end
    if self:isLocked() then notify(_("Unlock the Kaivou library first (Kaivou menu)."), 3); return true end
    local ok, err = pcall(function()
        local o = self:deskModel()
        local back = function() self:onAishShowDesk(closed) end
        o.closed = closed
        o.new = function() self:editDraft(nil, nil, back) end
        o.resume = function() self:editDraft(o.draft.id, nil, back) end
        o.drafts = function() self:showDraftList() end
        o.read = function() self:onAishOpenNewest() end
        o.sync = function() self:syncNow() end
        require("aishlib.deskview").show(o)
    end)
    if not ok then logger.err("Kaivou: writing desk failed", err); notify(_("The writing desk could not be opened."), 3) end
    return true
end

--- The home screen at start, when asked for (the setting keeps its first name). A screen that took KOReader down with it must not do so at every start: a mark is
--- set before showing and taken away a few seconds later; found at the next start, the setting is switched off.
function AISH:deskAtStart()
    if not self.settings:isTrue("desk_at_start") or not self:isConnected() then return end
    -- with the PIN protection on, nothing is unlocked yet at a start: the lock screen first (Close leads to KOReader as usual)
    if self:isLocked() then
        local function open() self:deskAtStart() end
        -- the same care for the lock screen: found still marked, this start asks in the window instead
        if self.settings:isTrue("lock_starting") then
            self.settings:delSetting("lock_starting"); self:save()
            return self:askPin(open)
        end
        self.settings:saveSetting("lock_starting", true); self:save()
        self:showLock(open)
        UIManager:scheduleIn(6, function() self.settings:delSetting("lock_starting"); self:save() end)
        return
    end
    if self.settings:isTrue("desk_starting") then
        self.settings:saveSetting("desk_at_start", false); self.settings:delSetting("desk_starting"); self:save()
        notify(_("The home screen was not opened: KOReader did not get through it last time. “Kaivou home as launcher” is off."), 6)
        return
    end
    self.settings:saveSetting("desk_starting", true); self:save()
    self:onAishShowHome()
    UIManager:scheduleIn(6, function() self.settings:delSetting("desk_starting"); self:save() end)
end

function AISH:showDraftList(closed)
    local Menu = require("ui/widget/menu")
    local menu, chosen
    local items = {}
    for __, d in ipairs(self:drafts(self:library()).list()) do
        items[#items + 1] = { text = d.title, callback = function() chosen = true; UIManager:close(menu); self:editDraft(d.id, nil, function() self:showDraftList(closed) end) end }
    end
    menu = Menu:new{ title = _("Drafts"), item_table = items, covers_fullscreen = true, is_borderless = true, is_popout = false,
        close_callback = function() UIManager:close(menu); if not chosen then if closed then closed() else self:onAishShowDesk() end end end }
    UIManager:show(menu)
end

local function refreshDrafts(self, touchmenu)
    if not (touchmenu and touchmenu.updateItems) then return end
    touchmenu.item_table = self:draftEntries()
    touchmenu:updateItems()
end

--- Saves a draft and counts it as waiting to be sent. → its id
function AISH:saveDraft(id, text)
    assert(not shared.syncing, "a sync is running")   -- the two would write over each other's list of changes
    local lib = self:library()
    local D = require("aishlib.desk")
    local before = id and D.words(self:drafts(lib).read(id)) or 0
    id = self:drafts(lib).write(id, text)
    lib.flush()
    local added = D.words(text) - before
    self.settings:saveSetting("writing", D.count(self.settings:readSetting("writing"), os.date("%Y-%m-%d"), added))
    self:markDay(added)
    self.settings:saveSetting("pending", lib.pendingCount()); self:save()
    return id
end

function AISH:editDraft(id, touchmenu, after, start)
    if shared.syncing then notify(_("Wait until the sync has finished."), 3); return end
    local D = require("aishlib.desk")
    local text = id and self:drafts(self:library()).read(id) or start or ""
    local dialog, tick
    local saved_text, seen = text, text
    shared.editing_draft = id or "new"   -- no sync while the editor is open
    local function heading(s, saved) return T(saved and _("%1 words · saved") or _("%1 words"), D.words(s)) end
    local function save(content)
        local ok, res = pcall(function() return self:saveDraft(id, content) end)
        if not ok then logger.err("Kaivou: draft not saved", res); return false end
        id, saved_text = res, content; shared.editing_draft = id
        return true
    end
    -- saved by itself once the typing pauses: two looks in a row with the same, unsaved text
    tick = function()
        local now = dialog:getInputText()
        if now == seen and now ~= saved_text and now:match("%S") and save(now) then
            if dialog._input_widget then dialog._input_widget.is_text_edited = false end
            if dialog._buttons_edit_callback then dialog._buttons_edit_callback(false) end
        end
        if now ~= seen or dialog.shown_words ~= heading(now, now == saved_text) then
            dialog.shown_words = heading(now, now == saved_text)
            if dialog.title_bar then dialog.title_bar:setTitle(dialog.shown_words) end
        end
        seen = now
        UIManager:scheduleIn(AUTOSAVE_S, tick)
    end
    dialog = InputDialog:new{
        title = heading(text, id ~= nil),
        input = text,
        input_face = require("ui/font"):getFace("NotoSerif-Regular.ttf", 22),
        fullscreen = true, condensed = true, allow_newline = true, cursor_at_end = true, add_nav_bar = true,
        save_callback = function(content)
            if not save(content) then return false, _("The draft could not be saved.") end
            return true, _("Draft saved.")
        end,
        close_callback = function()
            UIManager:unschedule(tick)
            shared.editing_draft = nil
            refreshDrafts(self, touchmenu)
            if after then after() end
        end,
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
    UIManager:scheduleIn(AUTOSAVE_S, tick)
end

function AISH:deleteDraft(d, touchmenu)
    UIManager:show(ConfirmBox:new{
        text = T(_("Delete the draft “%1” here and in Kaivou?"), d.title),
        ok_text = _("Delete"),
        ok_callback = function()
            if shared.syncing then notify(_("Wait until the sync has finished."), 3); return end
            local lib = self:library()
            self:drafts(lib).delete(d.id)
            lib.flush()
            self.settings:saveSetting("pending", lib.pendingCount()); self:save()
            refreshDrafts(self, touchmenu)
        end,
    })
end

function AISH:disconnect(touchmenu)
    UIManager:show(ConfirmBox:new{
        text = _("Forget the login and the key of the Kaivou library on this reader?\n\nThe downloaded articles and your drafts stay in the Kaivou folder; delete it in the file browser if you no longer want them."),
        ok_text = _("Disconnect"),
        ok_callback = function()
            local c, pw = self:conn(), self:secret("password")
            if c and c.flow and pw and NetworkMgr:isOnline() then   -- the reader's own login: given back to Nextcloud
                pcall(function() require("aishlib.nc").new().revoke(c.server or require("aishlib.nc").serverOf(c.url), c.username, pw) end)
            end
            for __, k in ipairs({ "connection", "master", "salt", "last_sync", "sealed", "book_highlights", "cloud_renewed", "cloud_email", "week" }) do self.settings:delSetting(k) end
            shared.secrets, shared.vault_key = nil, nil
            self:save()
            ffiUtil.purgeDir(self.data_dir)
            if touchmenu then touchmenu:updateItems() end
            notify(_("Disconnected."), 2)
        end,
    })
end

function AISH:connectWithNextcloud(touchmenu)
    local N = require("aishlib.nc")
    local c = self:davConn() or {}
    local dialog
    dialog = MultiInputDialog:new{
        title = _("Connect with Nextcloud"),
        fields = {
            { text = c.server or N.serverOf(c.url) or "", hint = _("Address of your Nextcloud, e.g. cloud.example.com") },
            { text = c.root or require("aishlib.code").ROOT, hint = _("Folder of the Kaivou place") },
        },
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() self.fresh = nil; UIManager:close(dialog) end },
            { text = _("Show QR code"), callback = function()
                local f = dialog:getFields()
                UIManager:close(dialog)
                local server = N.normalizeServer(f[1])
                if not server then notify(_("Enter the address of your Nextcloud.")); return end
                local root = util.trim(f[2] or "") ~= "" and util.trim(f[2]) or require("aishlib.code").ROOT
                NetworkMgr:runWhenOnline(function() self:loginFlow(server, root, touchmenu) end)
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function AISH:loginFlow(server, root, touchmenu)
    local N = require("aishlib.nc")
    local nc = N.new()
    local start, err = nc.startLogin(server)
    if not start then notify(T(_("Could not start the Nextcloud login:\n%1"), err or "?")); return end
    local QRMessage = require("ui/widget/qrmessage")
    local wait = { endpoint = start.endpoint, token = start.token, deadline = os.time() + 20 * 60 }
    self.login_wait = wait
    local qr
    qr = QRMessage:new{
        title = _("Scan with your phone, log in to Nextcloud and allow access"),
        text = start.login,
        dismiss_callback = function() if self.login_wait == wait then self.login_wait = nil end end,
    }
    UIManager:show(qr)
    local function tick()
        if self.login_wait ~= wait then return end
        local r, perr = nc.poll(wait.endpoint, wait.token)
        if r == false then
            if os.time() < wait.deadline then UIManager:scheduleIn(2, tick); return end
            perr = _("The login was not finished within 20 minutes.")
        end
        self.login_wait = nil
        UIManager:close(qr)
        if not r then notify(T(_("Nextcloud login failed:\n%1"), perr or "?")); return end
        local srv = N.normalizeServer(r.server) or server
        local user = r.loginName
        local enc = user:gsub("[^%w%-%._~@]", function(ch) return string.format("%%%02X", ch:byte()) end)
        self:saveConnection({ url = srv .. "/remote.php/dav/files/" .. enc .. "/", username = user, root = root, server = srv, flow = true }, { password = r.appPassword })
        if touchmenu then touchmenu:updateItems() end
        self:syncNow()
    end
    UIManager:scheduleIn(2, tick)
end

--- Asks for the PIN and unlocks the sealed secrets for this KOReader session.
--- Opens the seal with the PIN, for this run of KOReader. → whether it was the right one
function AISH:unlock(pin)
    local secrets, key = require("aishlib.vault").open(self.settings:readSetting("sealed"), pin)
    if not secrets then return false end
    shared.secrets, shared.vault_key = secrets, key
    return true
end

--- On the way to the home screen the PIN is asked for on a screen of its own; elsewhere a window (askPin) does it.
function AISH:showLock(onOk)
    if shared.lock then return end
    local ok, err = pcall(function()
        shared.lock = require("aishlib.hubview").lock{
            unlock = function(pin) return self:unlock(pin) end,
            done = onOk,
            cancel = function() self.fresh = nil end,
            menu = function() if self.ui.menu and self.ui.menu.onShowMenu then self.ui.menu:onShowMenu() end end,
            onClose = function() shared.lock = nil end,
        }
    end)
    if not ok then
        shared.lock = nil
        logger.err("Kaivou: lock screen failed", err)
        self:askPin(onOk)
    end
end

function AISH:askPin(onOk, title)
    local dialog
    dialog = InputDialog:new{
        title = title or _("PIN of the Kaivou library"),
        text_type = "password", input_type = "number",
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() self.fresh = nil; UIManager:close(dialog) end },
            { text = _("Unlock"), is_enter_default = true, callback = function()
                local pin = dialog:getInputText()
                UIManager:close(dialog)
                self:progress(_("Unlocking…"))
                UIManager:nextTick(function()
                    local ok = self:unlock(pin)
                    self:endProgress()
                    if not ok then
                        UIManager:show(InfoMessage:new{ text = _("Wrong PIN."), icon = "notice-warning", timeout = 3 })
                        return
                    end
                    onOk()
                end)
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function AISH:togglePin(touchmenu)
    local Vault = require("aishlib.vault")
    if self:isSealed() then   -- off: needs the PIN once
        local function off()
            local sec = shared.secrets or {}
            self.settings:delSetting("sealed"); shared.secrets, shared.vault_key = nil, nil
            local c = self:conn()
            if c then c.password = sec.password; self.settings:saveSetting("connection", c) end
            if sec.master then self.settings:saveSetting("master", sec.master) end
            self:save()
            if touchmenu then touchmenu:updateItems() end
            notify(_("The PIN protection is off."), 3)
        end
        if self:isLocked() then self:askPin(off) else off() end
        return
    end
    local first
    local function ask(title, cont)
        local dialog
        dialog = InputDialog:new{
            title = title, text_type = "password", input_type = "number",
            description = _("At least 6 digits. It cannot be recovered: without it, connect the reader again."),
            buttons = { {
                { text = _("Cancel"), id = "close", callback = function() self.fresh = nil; UIManager:close(dialog) end },
                { text = _("OK"), is_enter_default = true, callback = function() local v = dialog:getInputText(); UIManager:close(dialog); cont(v) end },
            } },
        }
        UIManager:show(dialog)
        dialog:onShowKeyboard()
    end
    ask(_("New PIN"), function(pin)
        if not tostring(pin):match("^%d%d%d%d%d%d+$") then notify(_("The PIN needs at least 6 digits.")); return end
        first = pin
        ask(_("The PIN again"), function(again)
            if again ~= first then notify(_("The two PINs are not the same.")); return end
            self:progress(_("Sealing…"))
            UIManager:nextTick(function()
                local secrets = { password = self:secret("password"), master = self:secret("master") }
                local sealed, key = Vault.create(secrets, first)
                self.settings:saveSetting("sealed", sealed)
                local c = self:conn()
                if c then c.password = nil; self.settings:saveSetting("connection", c) end
                self.settings:delSetting("master")
                self:save()
                shared.secrets, shared.vault_key = secrets, key
                self:endProgress()
                if touchmenu then touchmenu:updateItems() end
                notify(_("Login and key are sealed with your PIN. KOReader asks for it once after each start, when the library is synced."), 5)
            end)
        end)
    end)
end

--- After the server refused the login: was this reader removed in Nextcloud ("Wipe device")? Then everything goes.
function AISH:checkWipe()
    local N = require("aishlib.nc")
    local c, pw = self:davConn(), self:secret("password")
    if not (c and pw and pw ~= "") then return false end
    local server = c.server or N.serverOf(c.url)
    local nc = N.new()
    local ok, wipe = pcall(nc.wipeRequested, server, pw)
    if not (ok and wipe) then return false end
    self:wipeAll()
    pcall(nc.wipeDone, server, pw)
    self:endProgress()
    UIManager:show(InfoMessage:new{ text = _("This reader was removed in your Nextcloud (Wipe device). The Kaivou library, its login and key were deleted from it.") })
    return true
end

function AISH:wipeAll()
    pcall(function() ffiUtil.purgeDir(self:draftsDir()) end)   -- before the folder setting goes
    pcall(function()
        local lib = self:library()
        for __, f in ipairs(lib.files()) do self:removeArticle(f) end
    end)
    pcall(function() for __, f in ipairs(self:shelf().files()) do self:removeArticle(f) end end)
    pcall(function()
        local RC = require("readcollection")
        local gone = {}
        for name in pairs(RC.coll) do
            if isOurName(name) then gone[#gone + 1] = name end
        end
        for __, name in ipairs(gone) do RC:removeCollection(name) end
    end)
    ffiUtil.purgeDir(self.data_dir)
    for __, k in ipairs({ "connection", "master", "salt", "sealed", "last_sync", "folder", "book_highlights", "cloud_renewed", "cloud_email", "week", "writing" }) do self.settings:delSetting(k) end
    shared.secrets, shared.vault_key = nil, nil
    self:save()
end

-- ── Kaivou Cloud ─────────────────────────────────────────────────────────────
--- Runs `work` (a request, which blocks the reader) with a message on the screen.
local function busy(text, work)
    local msg = InfoMessage:new{ text = text, dismissable = false }
    UIManager:show(msg)
    UIManager:forceRePaint()
    local a, b, c = work()
    UIManager:close(msg)
    return a, b, c
end

--- Signs this reader in and connects it. `given` = { root, words } from a code.
function AISH:connectWithCloud(touchmenu, given)
    given = given or {}
    -- changes not sent yet belong to the library connected now; another library starts without them
    local waiting = self:davConn() and self:isConnected() and tonumber(self.settings:readSetting("pending")) or 0
    if waiting > 0 and not given.anyway then
        UIManager:show(ConfirmBox:new{
            text = T(_("%1 changes made on this reader are not sent yet. Highlights stay on the reader and are sent to Kaivou Cloud; marks such as “read” may be lost. To send everything to the library connected now first, choose “Sync now”."), waiting),
            ok_text = _("Connect anyway"),
            ok_callback = function() self:connectWithCloud(touchmenu, { root = given.root, words = given.words, anyway = true }) end,
        })
        return
    end
    if self:isLocked() then return self:askPin(function() self:connectWithCloud(touchmenu, given) end) end
    local c = self:conn()
    self:askEmail(c and c.kind == "cloud" and c.username or self.settings:readSetting("cloud_email") or "", touchmenu, given)
end

function AISH:askEmail(email, touchmenu, given)
    local dialog
    dialog = InputDialog:new{
        title = _("Kaivou Cloud: your e-mail address"),
        description = _("The address of your Kaivou account. A code is sent to it."),
        input = email,
        input_hint = "name@example.com",
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Send code"), is_enter_default = true, callback = function()
                local address = util.trim(dialog:getInputText()):lower()
                UIManager:close(dialog)
                if not address:match("^[^%s@]+@[^%s@]+%.[^%s@]+$") then
                    notify(_("This is not an e-mail address."), 3)
                    return self:askEmail(address, touchmenu, given)
                end
                self.settings:saveSetting("cloud_email", address); self:save()
                NetworkMgr:runWhenOnline(function()
                    local cloud = self:cloud(nil, given.root)
                    local otpId, reason = busy(_("Sending the code…"), function() return cloud.requestCode(address) end)
                    if not otpId then return report(T(_("No code was sent:\n%1"), reason or "?")) end
                    self:askCode(cloud, otpId, address, touchmenu, given)
                end)
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function AISH:askCode(cloud, otpId, address, touchmenu, given)
    local dialog
    dialog = InputDialog:new{
        title = _("Code from the e-mail"),
        description = T(_("Sent to %1. It can take a minute; look in the spam folder too."), address),
        input_type = "number",
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Sign in"), is_enter_default = true, callback = function()
                local typed = tostring(dialog:getInputText()):gsub("%s+", "")
                UIManager:close(dialog)
                NetworkMgr:runWhenOnline(function()
                    local session, reason, status = busy(_("Signing in…"), function() return cloud.signIn(otpId, typed) end)
                    if not session then
                        report(T(_("The sign-in did not work:\n%1"), reason or "?"))
                        if status ~= 429 then self:askCode(cloud, otpId, address, touchmenu, given) end
                        return
                    end
                    self:cloudSignedIn(cloud, session, address, touchmenu, given)
                end)
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

--- The new session: the connection is only replaced when there is something in the cloud to connect to.
function AISH:cloudSignedIn(cloud, session, address, touchmenu, given)
    local status, reason = cloud.status()
    if not status then return report(T(_("Signed in, but Kaivou Cloud did not answer:\n%1"), reason or "?")) end
    if not status.available then return report(_("Signed in, but Kaivou Cloud is not available yet. The connection of this reader was not changed.")) end
    local empty = (tonumber(status.files) or 0) == 0
    if empty and not status.pass then
        return report(_("Signed in, but Kaivou Cloud needs the Support Pass and this account has none. The connection of this reader was not changed.\n\nSigned in with the right address?"))
    end
    if empty and self:isConnected() and self:davConn() then
        return report(_("Signed in, but there is no Kaivou library in your cloud yet. The connection of this reader was not changed. Switch Kaivou Cloud on in the Kaivou extension first, then connect again."))
    end
    local Cloud = require("aishlib.cloud")
    local c, username, root = self:conn(), session.email or address, given.root or Cloud.ROOT
    if c and c.kind == "cloud" and c.username == username and (c.root == root or not given.root) then
        self:setSecrets({ password = session.token })   -- signed in again: the library and its key stay
    else
        self:saveConnection({ kind = "cloud", url = self.cloud_api or Cloud.API, username = username, root = root }, { password = session.token })
    end
    self.settings:saveSetting("cloud_renewed", os.time()); self:save()
    if touchmenu then touchmenu:updateItems() end
    self:syncNow(given.words)
end

-- ── syncing ─────────────────────────────────────────────────────────────────
function AISH:onAishSync() self:syncNow(); return true end

function AISH:downloadAgain()
    if self.ui and self.ui.document and self.open_article then
        notify(_("Close the Kaivou article first."), 3); return
    end
    UIManager:show(ConfirmBox:new{
        text = _("Remove the Kaivou articles from this reader and download the whole library again?\n\nHighlights and notes made on the reader are sent to Kaivou first and come back. Reading positions start over."),
        ok_text = _("Download again"),
        ok_callback = function() self.fresh = true; self:syncNow() end,
    })
end

--- The Inbox files, newest first (from the last sync, else from the collection this plugin keeps).
function AISH:inboxFiles()
    local inbox = self.inbox
    if not inbox then
        local RC = require("readcollection")
        local coll = RC.coll[TAB_PREFIX .. _("Inbox")]
        if coll then
            local list = RC:getOrderedCollection(TAB_PREFIX .. _("Inbox"))
            inbox = {}
            for __, it in ipairs(list) do inbox[#inbox + 1] = it.file end
        end
    end
    return inbox or {}
end

--- The newest article not read yet.
function AISH:newestUnread()
    for __, f in ipairs(self:inboxFiles()) do
        if lfs.attributes(f, "mode") == "file" and not (self.ui.document and self.ui.document.file == f) then return f end
    end
end
function AISH:onAishOpenNewest()
    local f = self:newestUnread()
    if not f then notify(_("Nothing unread in the Kaivou Inbox."), 3); return true end
    if self.ui.document then self.ui:switchDocument(f)
    else require("apps/reader/readerui"):showReader(f) end
    return true
end
function AISH:onAishShowInbox()
    local name = TAB_PREFIX .. _("Inbox")
    if not require("readcollection").coll[name] then notify(_("Sync the Kaivou library first."), 3); return true end
    if self.ui.collections then self.ui.collections:onShowColl(name) end
    return true
end

--- Wi-Fi on, or the reader woke up: a quiet sync when it is due (not while reading, not while locked by the PIN).
function AISH:autoSyncDue()
    if not self:isConnected() or not self.settings:nilOrTrue("auto_sync") or shared.syncing or shared.editing_draft or self:isLocked() then return false end
    if self.ui and self.ui.document then return false end
    if shared.failed and os.time() - shared.failed < AUTO_PAUSE then return false end
    local last = self.settings:readSetting("last_sync")
    local waiting = (tonumber(self.settings:readSetting("pending")) or 0) > 0   -- changes from the reader go out at once
    if not waiting and last and os.time() - (last.time or 0) < (tonumber(self.settings:readSetting("auto_sync_minutes")) or 30) * 60 then return false end
    return NetworkMgr:isOnline() and true or false
end
function AISH:autoSync()
    if not self:autoSyncDue() then return end
    self.quiet = true
    self:sync()
end
function AISH:onNetworkConnected() UIManager:scheduleIn(3, function() self:autoSync() end) end
function AISH:onResume() UIManager:scheduleIn(5, function() self:autoSync() end) end

function AISH:syncNow(words)
    if not self:isConnected() then notify(_("Connect the Kaivou library first (Tools → Kaivou library).")); return end
    if shared.syncing then return end
    if shared.editing_draft then notify(_("Close the draft first."), 3); return end   -- the sync and the editor would write over each other
    if self:isLocked() then
        if self.quiet then self.quiet = false; return end   -- a background sync never asks
        return self:askPin(function() self:syncNow(words) end)
    end
    NetworkMgr:runWhenOnline(function() self:sync(words) end)
end

local function clockSeconds()
    local ok, socket = pcall(require, "socket")
    if ok and type(socket) == "table" and socket.gettime then return socket.gettime() end
    return os.time()
end

--- A background sync shows nothing, but between its steps it hands the reader back for a moment: taps on the home screen
--- (the tabs, KOReader's menu) are answered. → false once the user wants to do something else (interruptSync).
function AISH:breathe()
    if self.stop_requested then return false end
    local co, main = coroutine.running()   -- with LuaJIT's 5.2 mode the main thread is returned too
    if not co or main or not shared.syncing then return true end
    shared.background = self
    local waiting, due = false, false
    self.breathed = clockSeconds()
    UIManager:scheduleIn(0.02, function() if waiting then coroutine.resume(co) else due = true end end)
    if not due then waiting = true; coroutine.yield() end
    return not self.stop_requested
end
--- Something that must not run beside the sync (opening a book, writing, a menu): the background sync stops at its next
--- step and `after` runs then. → false when there is no background sync to wait for.
function AISH:interruptSync(after)
    local sync = shared.background
    if not (shared.syncing and sync) then return false end
    sync.stop_requested = true
    if after then shared.after_sync = after; notify(_("Stopping the sync…"), 2) end
    return true
end

--- Shows the step. Inside a sync a tap on the message asks whether to stop (KOReader's Trapper, which also lets the
--- reader react for a moment): → false when the user chose to stop, and self.stop_requested stays set.
function AISH:progress(text)
    self.step = text   -- for the log: where a sync failed
    if self.quiet then return self:breathe() end
    if self.progress_msg then UIManager:close(self.progress_msg); self.progress_msg = nil end
    if Trapper:isWrapped() then
        if self.stop_requested then return false end
        Trapper:setPausedText(_("Stop the sync? What is already here is kept; the next sync goes on from there."), _("Stop"), _("Continue"))
        if Trapper:info(text .. "\n\n" .. _("Tap to stop.")) then return true end
        self.stop_requested = true
        return false
    end
    self.progress_msg = InfoMessage:new{ text = text, dismissable = false }
    UIManager:show(self.progress_msg)
    UIManager:forceRePaint()
    return true
end
function AISH:endProgress()
    if self.progress_msg then UIManager:close(self.progress_msg); self.progress_msg = nil end
    if Trapper:isWrapped() then Trapper:reset() end
    shared.syncing, shared.background = false, nil
    local after = shared.after_sync
    if after then shared.after_sync = nil; UIManager:nextTick(after) end
    -- the home screen, when it is up, shows what the sync brought
    if shared.home then UIManager:nextTick(function() if shared.home then shared.home:refresh() end end) end
end
--- The user stopped the sync: nothing is lost, and nothing starts again by itself right away.
function AISH:stopped(text)
    self.fresh, self.stop_requested = nil, nil
    if not shared.after_sync then shared.failed = os.time() end   -- interrupted for something else: no pause
    self:endProgress()
    logger.info("Kaivou: sync stopped at", tostring(self.step))
    if self.quiet then self.quiet = false; return end
    report(text)
end
function AISH:fail(text)
    self.fresh = nil   -- a "download everything again" that did not get through is not done later by surprise
    self:endProgress()
    shared.failed = os.time()
    logger.warn(self.quiet and "Kaivou: quiet sync failed:" or "Kaivou: sync failed:", text)   -- crash.log keeps what was shown
    if self.quiet then self.quiet = false; return end
    report(text)
end

function AISH:library(store)
    return require("aishlib.library").new({
        store = store, fs = fs, dataDir = self.data_dir, outDir = self:outDir(), format = self.settings:readSetting("format") or "epub", images = self.settings:nilOrTrue("images"),
        limit = self.settings:readSetting("limit"), archive = self.settings:nilOrTrue("include_archive"),
        favorites = self.settings:isTrue("include_favorites"),
        cover = function(info) return self:makeCover(info) end,
        sidecarCover = function(file, bytes) self:setSidecarCover(file, bytes) end,
        labels = { summary = _("Summary"), notes = _("Notes"), noText = _("The full text of this article was not saved in Kaivou.") },
    })
end

local function beforeRequest() socketutil:set_timeout(socketutil.FILE_BLOCK_TIMEOUT, socketutil.FILE_TOTAL_TIMEOUT) end
local function beforeBook() socketutil:set_timeout(30, 600) end   -- up to 15 MB over a reader's Wi-Fi
local function afterRequest() socketutil:reset_timeout() end

--- Kaivou Cloud over byPhil's API; `token` = the account's session (nil to sign in). The address is fixed in the plugin.
function AISH:cloud(token, root, before)
    return require("aishlib.cloud").new({ token = token, root = root, base = self.cloud_api, http = require("socket.http"),
        beforeRequest = before or beforeRequest, afterRequest = afterRequest })
end

function AISH:makeStore(before)
    local c = self:conn()
    if c.kind == "cloud" then return self:cloud(self:secret("password"), c.root, before) end
    return require("aishlib.webdav").new({
        url = c.url, root = c.root, username = c.username, password = self:secret("password") or "", http = require("socket.http"),
        beforeRequest = before or beforeRequest, afterRequest = afterRequest,
    })
end

--- Books lie beside the Kaivou folder, not in it: they are the reader's own books (their highlights go to Kaivou).
function AISH:booksDir() return self:outDir() .. " Books" end

function AISH:shelf(keys)
    return require("aishlib.shelf").new({
        store = keys and self:makeStore(beforeBook), keys = keys, crypto = require("aishlib.crypto"), json = require("aishlib.json"), fs = fs,
        dir = self:booksDir(), index = self.data_dir .. "/shelf.json",
        fingerprint = function(file) return util.partialMD5(file) end,
        log = function(...) logger.info(...) end,
    })
end

--- The EPUBs added to the library in the browser → the books folder. Never fails the sync. → lines for the report
function AISH:syncShelf(keys)
    local ok, res, why = pcall(function()
        return self:shelf(keys).pull(function(i, n, title)
            return self:progress(T(_("Downloading book %1 of %2:\n%3"), i, n, title))
        end)
    end)
    if not ok or not res then
        local reason = tostring(ok and why or res)
        logger.warn("Kaivou: books failed", reason)
        -- books are for those who add them: without one on this reader, a library that cannot list them says nothing
        if not lfs.attributes(self.data_dir .. "/shelf.json", "mode") then return {} end
        return { T(_("Books could not be read from the library: %1"), reason) }
    end
    local lines = {}
    if #res.fetched > 0 then lines[#lines + 1] = T(_("%1 new books in the folder %2."), #res.fetched, self:booksDir():match("[^/]+$")) end
    if res.waiting > 0 then lines[#lines + 1] = T(_("%1 more books follow at the next sync."), res.waiting) end
    for __, f in ipairs(res.failed) do logger.warn("Kaivou: book not fetched", f.name, f.reason) end
    if #res.failed > 0 then lines[#lines + 1] = T(_("%1 books could not be downloaded: %2"), #res.failed, res.failed[1].reason) end
    return lines
end

--- No library in the folder every new one gets: one from before the rename lies in the old folder, and the connection
--- moves there. → store, meta.json (false when there is none either)
function AISH:findLibrary(store)
    local raw, err, status = store.get("meta.json")
    local c, Code = self:conn(), require("aishlib.code")
    if raw ~= false or c.root ~= Code.ROOT then return store, raw, err, status end
    c.root = Code.OLD_ROOT
    local old = self:makeStore()
    local found, why, code = old.get("meta.json")
    if not found then c.root = Code.ROOT; return store, found, why, code end
    self.settings:saveSetting("connection", c); self:save()
    return old, found
end

--- A session that ends soon is swapped for a fresh one; when that does not work, the sync says why.
function AISH:renewCloud(store)
    local Cloud = require("aishlib.cloud")
    local token = self:secret("password")
    if not Cloud.renewDue(token, tonumber(self.settings:readSetting("cloud_renewed"))) then return end
    local fresh = store.renew()
    if not fresh then return end
    self.settings:saveSetting("cloud_renewed", os.time())
    self:setSecrets({ password = fresh })
end

--- The keys for `meta`: the kept key when it still opens the place, else the passphrase (from the code, or asked for).
function AISH:withKeys(meta, words, cont)
    local C, Code = require("aishlib.crypto"), require("aishlib.code")
    local master = self:secret("master")
    if master and self.settings:readSetting("salt") == meta.salt then
        local keys = C.openWithMaster(meta, C.fromHex(master))
        if keys then return cont(keys) end
    end
    local function tryPassphrase(p)
        self:progress(_("Unlocking the library…"))
        UIManager:nextTick(function()
            local keys, m = C.openMeta(meta, Code.canonicalPassphrase(p))
            if not keys then
                self:endProgress()
                UIManager:show(InfoMessage:new{ text = _("This passphrase does not open the library. Use the words (or your own passphrase) you chose in the extension."), icon = "notice-warning" })
                return self:askPassphrase(tryPassphrase)
            end
            self.settings:saveSetting("salt", meta.salt)
            self:setSecrets({ master = C.toHex(m) })
            cont(keys)
        end)
    end
    if words and words ~= "" then return tryPassphrase(words) end
    self:endProgress()
    if self.quiet then self.quiet = false; return end   -- a background sync never asks: the next sync from the menu does
    self:askPassphrase(tryPassphrase)
end

function AISH:askPassphrase(onOk)
    local dialog
    dialog = InputDialog:new{
        title = _("Passphrase of the Kaivou library"),
        description = _("The words (or your own passphrase) you chose when you made the encrypted place in the extension. It is not saved; the key made from it is."),
        text_type = "password",
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() self.fresh = nil; UIManager:close(dialog) end },
            { text = _("Unlock"), is_enter_default = true, callback = function()
                local p = dialog:getInputText()
                UIManager:close(dialog)
                shared.syncing = true
                onOk(p)
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function AISH:sync(words)
    shared.syncing = true
    self.stop_requested = nil
    self:progress(_("Connecting to the Kaivou library…"))
    UIManager:nextTick(function() Trapper:wrap(function()
        local ok, err = pcall(function()
            local json = require("aishlib.json")
            local store = self:makeStore()
            local cloud = self:conn().kind == "cloud"
            if cloud then self:renewCloud(store) end
            local raw, gerr, status
            store, raw, gerr, status = self:findLibrary(store)
            if cloud and (status == 401 or status == 402) then return self:fail(gerr) end
            if (status == 401 or status == 403) and self:checkWipe() then return end
            if raw == false and cloud then return self:fail(_("There is no Kaivou library in your cloud yet. Switch Kaivou Cloud on in the Kaivou extension first (Settings → Sync & backup → Add a place), then sync again.")) end
            if raw == false then return self:fail(_("No Kaivou library in this folder. Check the folder name of the place.")) end
            if not raw then return self:fail(T(_("Could not reach the library:\n%1"), gerr or "?")) end
            local meta = json.decode(raw)
            if type(meta) ~= "table" or meta.mode ~= "encrypted" then
                return self:fail(_("This folder holds a readable (not encrypted) Kaivou place. This plugin opens encrypted places."))
            end
            self:withKeys(meta, words, function(keys) self:pullAndWrite(store, meta, keys) end)
        end)
        if not ok then logger.err("Kaivou: sync failed", err); self:fail(T(_("Sync failed:\n%1"), tostring(err))) end
    end) end)
end

--- The limit (25, 50, 100, 0 = unlimited) or the archive switch changed: what is on the reader follows at the next sync.
function AISH:setLimit(n)
    if n then self.settings:saveSetting("limit", n > 0 and n or nil) end
    self:save()
    if n == 0 then
        return report(_("All articles: applied at the next sync. Writing a large library to the reader can take very long. You can stop a sync with a tap; the next one goes on from there."))
    end
    notify(_("Applied at the next sync. Nothing is downloaded again."), 3)
end

--- EPUB or HTML. Nothing is downloaded again: the articles are on the reader already and are written in the other format
--- (KOReader's reading positions start over; highlights come back from Kaivou).
function AISH:setFormat(fmt)
    if (self.settings:readSetting("format") or "epub") == fmt then return end
    self.settings:saveSetting("format", fmt); self:save()
    UIManager:show(ConfirmBox:new{
        text = _("Write the articles in the new format now? Nothing is downloaded again; every article is written once (reading positions start over, highlights stay)."),
        ok_text = _("Write now"),
        ok_callback = function() self:sync() end,
    })
end

function AISH:pullAndWrite(store, meta, keys)
    -- after the passphrase dialog this runs outside the sync's wrapper: without it a tap could not stop it
    if not Trapper:isWrapped() then return Trapper:wrap(function() self:pullAndWrite(store, meta, keys) end) end
    local ok, err = pcall(function()
        local clock = os.time()
        local times = {}
        local function lap(name) local now = os.time(); times[#times + 1] = name .. " " .. (now - clock) .. " s"; clock = now end
        self.cover_time, self.covers_drawn, self.covers_used = 0, 0, {}
        local lib = self:library(store)
        local drafts = self:drafts(lib)
        drafts.watch()
        lib.resetIfNewPlace(meta.salt)
        self:progress(_("Looking for changes…"))
        local shown = 0
        -- a message costs a moment each time (it waits for a tap): at most every two seconds
        -- in a background sync nothing is shown: there it is only the moment given back, a few times a second
        local function every(text)
            if self.quiet then return self.stop_requested ~= true and (clockSeconds() - (self.breathed or 0) < 0.25 or self:progress(text)) end
            if os.time() - shown < 2 then return true end
            shown = os.time(); return self:progress(text)
        end
        local res, perr, part = lib.pull(keys, function(done, todo)
            if todo > 0 then return every(T(_("Downloading %1 of %2…"), done, todo)) end
        end, {
            seconds = self.quiet and DOWNLOAD_SECONDS_QUIET or nil,
            plan = function(todo, new, total) logger.info("Kaivou: to download", todo, "of", total, "files: new", new, "changed", todo - new) end,
        })
        local got = res or part   -- also what came in before the connection was lost
        if got and got.back then   -- records the server holds an older form of: they are sent again; the log says what differs
            local list = {}
            for k, count in pairs(got.why) do list[#list + 1] = k .. "=" .. count end
            table.sort(list)
            logger.info("Kaivou: to send back", got.back, "downloaded records:", table.concat(list, " "))
        end
        if not res then return self:fail(T(_("Could not read the library:\n%1"), perr or "?")) end
        if res.stopped then
            return self:stopped(T(_("Stopped. %1 files are still to be downloaded; the next sync goes on from there."), res.waiting))
        end
        lap("download")
        local m, revision = { articles = 0, written = {}, removed = {} }, nil
        if not self.fresh then   -- before "download everything again" deletes them, the files need no rewriting
            self:progress(_("Writing articles…"))
            shown = 0
            m = lib.materialize(function(path) self:removeArticle(path) end, function(done, total)
                return every(T(_("Writing articles: %1 of %2…"), done, total))
            end)
            if m.stopped or self.stop_requested then return self:stopped(_("Stopped. The remaining articles are written at the next sync.")) end
            revision = lib.revision
            lap("write (" .. #m.written .. " files, " .. self.covers_drawn .. " covers drawn in " .. math.floor(self.cover_time) .. " s)")
        end
        -- highlights and notes of every article in KOReader ↔ Kaivou, then what changed here goes out
        self:progress(_("Highlights and notes…"))
        local hl = self:reconcileAll(lib)
        local fromBooks = self.settings:isTrue("book_highlights") and self:syncBooks(lib) or nil
        local drafted = self:reconcileDrafts(drafts, #res.failed == 0 and not res.waiting and not res.stopped)
        lib.flush()
        lap("highlights")
        if self.stop_requested then return self:stopped(_("Stopped. Changes made on this reader are sent at the next sync.")) end
        -- what this reader read in the last weeks goes out with the rest, for the home screen of the other devices
        pcall(function()
            local mine = self:readingByDay(os.time() - 30 * 86400)
            if mine then
                local days = {}
                for day, r in pairs(mine) do if r.seconds >= 1 then days[day] = r.seconds end end
                if next(days) then lib.setActivity(days, require("device").model) end
            end
        end)
        local sent = { pushed = 0, failed = {} }
        if lib.pendingCount() > 0 then
            self:progress(_("Sending changes…"))
            -- "Download everything again" sends everything: nothing is deleted while a change waits
            local seconds = not self.fresh and self.quiet and SEND_SECONDS_QUIET or nil
            shown = 0
            sent = lib.push(keys, function(done, todo)
                if done > 0 then return every(T(_("Sending changes: %1 of %2…"), done, todo)) end
            end, { seconds = seconds })
            logger.info("Kaivou: sent", sent.pushed, "changes; failed", #sent.failed, "; waiting", sent.waiting or 0)
            if sent.stopped or self.stop_requested then return self:stopped(T(_("Stopped. %1 changes made on this reader are sent at the next sync."), lib.pendingCount())) end
        end
        if sent.pushed > 0 or #drafts.copies > 0 then   -- what arrived is now agreed on; a copy kept during the push goes next time
            local after = self:reconcileDrafts(drafts, false); lib.flush()
            if drafted and after then for __, f in ipairs(after.conflicts) do drafted.conflicts[#drafted.conflicts + 1] = f end end
        end
        if self.fresh then   -- "Download everything again": what the reader changed is in Kaivou now; then start over
            self.fresh = nil
            if lib.pendingCount() > 0 then
                return self:fail(T(_("%1 changes made on this reader could not be sent, so nothing was deleted. Try again when the reader is online."), lib.pendingCount()))
            end
            self:progress(_("Removing the articles from this reader…"))
            lib.reset(function(path) self:removeArticle(path) end)
            os.remove(self.data_dir .. "/shelf.json")   -- books deleted on this reader come again
            self:updateCollections({ tabs = { inbox = {}, read = {}, archive = {} }, collections = {}, tags = {} }, {})
            for __, k in ipairs({ "reconciled", "finished_sent" }) do self.settings:delSetting(k) end
            self:save()
            return self:pullAndWrite(store, meta, keys)
        end
        -- the collections last: read marks and finished books from this very sync are in them (a second pass reads only the index)
        local openFile = self.ui and self.ui.document and normPath(self.ui.document.file) or nil
        -- nothing changed since the files were written, none failed and none is to go: the first pass still holds
        local m2 = m
        if lib.revision ~= revision or #(m.failed or {}) > 0 or (lib.pendingCount() == 0 and (m.prunable or 0) > 0) or not m.tabs then
            shown = os.time()
            m2 = lib.materialize(function(path) self:removeArticle(path) end, function(done, total)
                return every(T(_("Writing articles: %1 of %2…"), done, total))
            end, { prune = lib.pendingCount() == 0, keep = openFile })
            if m2.stopped then return self:stopped(_("Stopped. The remaining articles are written at the next sync.")) end
            for __, f in ipairs(m2.removed) do m.removed[#m.removed + 1] = f end
            for __, f in ipairs(m2.written) do m.written[#m.written + 1] = f end   -- written at the second try
        end
        self:updateCollections(m2, lib.files())
        lap("collections")
        -- books only in a sync that was asked for: a download of many megabytes holds the reader
        local books = not self.quiet and not self.stop_requested and self:syncShelf(keys) or {}
        self.stop_requested = nil
        if not self.quiet then lap("books") end
        if #m.written > 0 then self:pruneCovers() end
        logger.info("Kaivou: sync took", table.concat(times, ", "))
        self.settings:saveSetting("last_sync", { time = os.time(), articles = m2.articles, pending = lib.pendingCount() })
        self.settings:saveSetting("pending", lib.pendingCount()); self:save()
        self:endProgress()
        local FileManager = require("apps/filemanager/filemanager")
        if FileManager.instance then FileManager.instance:onRefresh() end
        for __, f in ipairs(res.failed) do logger.warn("Kaivou: skipped", f.name, f.reason) end
        for __, f in ipairs(m2.failed) do logger.warn("Kaivou: not written", f.id, f.reason) end
        shared.failed = #res.failed + #sent.failed + #m2.failed > 0 and os.time() or nil
        if self.quiet then
            self.quiet = false
            if #sent.failed > 0 then logger.warn("Kaivou: not sent", #sent.failed) end
            return
        end
        local text = T(_("Kaivou library: %1 articles on this reader.\n%2 downloaded, %3 files written, %4 removed."), m2.articles, res.fetched, #m.written, #m.removed)
        if m2.left > 0 then text = text .. "\n" .. T(_("%1 older or archived articles are left out (Articles on this reader)."), m2.left) end
        if sent.pushed > 0 or hl.added > 0 then
            text = text .. "\n" .. T(_("Highlights and notes: %1 sent, %2 placed in articles."), sent.pushed, hl.added)
        end
        for __, line in ipairs(books) do text = text .. "\n" .. line end
        if fromBooks and fromBooks.new + fromBooks.changed + fromBooks.removed > 0 then
            text = text .. "\n" .. T(_("Highlights from your books: %1 new, %2 changed, %3 removed."), fromBooks.new, fromBooks.changed, fromBooks.removed)
        end
        if drafted and #drafted.conflicts > 0 then
            text = text .. "\n" .. T(_("%1 drafts were changed here and in Kaivou: both versions are kept."), #drafted.conflicts)
        end
        if drafted and #drafted.tooLong > 0 then
            text = text .. "\n" .. T(_("%1 drafts are too long and were not sent."), #drafted.tooLong)
        end
        if fromBooks and fromBooks.received > 0 then
            text = text .. "\n" .. T(_("%1 comments from Kaivou are now notes in your books."), fromBooks.received)
        end
        if fromBooks and fromBooks.waiting > 0 then
            text = text .. "\n" .. T(_("%1 more highlights from your books follow at the next sync."), fromBooks.waiting)
        end
        if #res.failed > 0 then
            text = text .. "\n\n" .. T(_("%1 files could not be read and were skipped (they are tried again next time)."), #res.failed)
        end
        if #m2.failed > 0 then
            text = text .. "\n\n" .. T(_("%1 articles could not be written (they are tried again next time): %2"), #m2.failed, m2.failed[1].reason)
        end
        if #sent.failed > 0 then
            text = text .. "\n\n" .. T(_("%1 changes could not be sent yet. They are sent at the next sync."), #sent.failed + (sent.waiting or 0))
            for __, f in ipairs(sent.failed) do logger.warn("Kaivou: not sent", f.key, f.reason) end
            -- Kaivou Cloud says in a sentence what to do (the pass ended, the storage is full)
            if self:conn().kind == "cloud" and sent.failed[1].reason then text = text .. "\n" .. tostring(sent.failed[1].reason) end
        elseif (sent.waiting or 0) > 0 then
            text = text .. "\n" .. T(_("%1 more changes are sent at the next sync."), sent.waiting)
        end
        if #res.failed + #sent.failed + #m2.failed > 0 then report(text) else notify(text, 4) end
    end)
    if not ok then logger.err("Kaivou: sync failed at", tostring(self.step), err); self.quiet = false; self:fail(T(_("Sync failed:\n%1"), tostring(err))) end
end

-- ── covers ──────────────────────────────────────────────────────────────────
--[[--
One layout for every article's cover, drawn with KOReader's own fonts (600 × 800, grey levels for e-ink):
  a black band with the site and the date · the title, large · the article's best image, or the start of the summary
  · a thin rule and "Kaivou" at the foot. The title is always there; KOReader fits it by shrinking the font.
]]
local COVER_VERSION = "2"   -- the layout; a change draws every cover again

--- The cover for `info`: from the cache when the same cover was drawn before (a new download of the library, a sync that
--- rewrites the files for another reason), else drawn. The cache lives outside the library data, so "Download everything
--- again" keeps it.
function AISH:makeCover(info)
    local C = require("aishlib.crypto")
    local parts = { COVER_VERSION, info.title or "", info.site or "", info.author or "", info.date or "", info.summary or "",
        table.concat(info.tags or {}, "\1"), info.image and C.toHex(C.hmac("img", info.image)) or "" }
    local key = C.toHex(C.hmac("aish-cover", table.concat(parts, "\0"))):sub(1, 32)
    local dir = DataStorage:getDataDir() .. "/aish-covers"
    local path = dir .. "/" .. key .. ".jpg"
    self.covers_used = self.covers_used or {}
    self.covers_used[key .. ".jpg"] = true
    local cached = fs.read(path)
    if cached then return cached end
    local t0 = os.clock()
    local bytes = self:drawCover(info, dir, path)
    self.cover_time = (self.cover_time or 0) + (os.clock() - t0)
    self.covers_drawn = (self.covers_drawn or 0) + 1
    return bytes
end

--- A cover for an HTML article: KOReader shows `cover.<ext>` from the book's sidecar folder as its cover (Book information →
--- custom cover), whatever the format. flushCustomCover copies a file there, so the bytes go through one temporary file.
function AISH:setSidecarCover(file, bytes)
    local dir = DataStorage:getDataDir() .. "/aish-covers"
    local tmp = dir .. "/.sidecar." .. (bytes:sub(1, 2) == "\255\216" and "jpg" or "png")
    fs.mkdirp(dir)
    fs.write(tmp, bytes)
    pcall(function() DocSettings:flushCustomCover(file, tmp) end)
    os.remove(tmp)
end

--- Cover files no article uses any more (only after a run that looked at every article).
function AISH:pruneCovers()
    local dir = DataStorage:getDataDir() .. "/aish-covers"
    if not self.covers_used or lfs.attributes(dir, "mode") ~= "directory" then return end
    for f in lfs.dir(dir) do
        if f:match("%.jpg$") and not self.covers_used[f] then os.remove(dir .. "/" .. f) end
    end
end

function AISH:drawCover(info, dir, path)
    local Blitbuffer = require("ffi/blitbuffer")
    local Font = require("ui/font")
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local W, H, M = 600, 800, 36
    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:fill(Blitbuffer.COLOR_WHITE)
    local function text(t, face, size, width, opts)
        opts = opts or {}
        local w = TextBoxWidget:new{ text = t, face = Font:getFace(face, size), width = width, alignment = opts.align or "left",
            bold = opts.bold, fgcolor = opts.color, bgcolor = opts.bg, height = opts.height, height_overflow_show_ellipsis = opts.height ~= nil }
        return w
    end
    -- the band: site on the left, date on the right, one line (a long site name is cut with "…", never wrapped)
    local TextWidget = require("ui/widget/textwidget")
    local BAND = 64
    bb:paintRect(0, 0, W, BAND, Blitbuffer.COLOR_BLACK)
    local dateW = 0
    if info.date and info.date ~= "" then
        local d = TextWidget:new{ text = info.date, face = Font:getFace("cfont", 20), bold = true, fgcolor = Blitbuffer.COLOR_WHITE }
        local ds = d:getSize()
        d:paintTo(bb, W - M - ds.w, math.floor((BAND - ds.h) / 2)); dateW = ds.w + 24; d:free()
    end
    local siteText = tostring(info.site or ""):gsub("^www%.", ""):upper()
    if siteText ~= "" then
        local sw = TextWidget:new{ text = siteText, face = Font:getFace("cfont", 20), bold = true, fgcolor = Blitbuffer.COLOR_WHITE,
            max_width = W - 2 * M - dateW, truncate_with_ellipsis = true }
        sw:paintTo(bb, M, math.floor((BAND - sw:getSize().h) / 2)); sw:free()
    end
    -- the title: as large as fits in its area
    local imageH = info.image and 330 or 0
    local titleTop, titleMax = 96, H - 96 - 80 - imageH - (info.image and 24 or 140)
    local size, title = 52
    while true do
        title = text(require("aishlib.epub").coverTitle(info.title, info.site), "tfont", size, W - 2 * M, { bold = true })
        if title:getSize().h <= titleMax or size <= 22 then break end
        title:free(); size = size - 4
    end
    if title:getSize().h > titleMax then title:free(); title = text(require("aishlib.epub").coverTitle(info.title, info.site), "tfont", size, W - 2 * M, { bold = true, height = titleMax }) end
    title:paintTo(bb, M, titleTop)
    local y = titleTop + title:getSize().h + 24
    title:free()
    if info.author and info.author ~= "" then
        local by = text(info.author, "cfont", 20, W - 2 * M, { color = Blitbuffer.COLOR_DARK_GRAY })
        by:paintTo(bb, M, y); y = y + by:getSize().h + 16; by:free()
    end
    -- the image (fitted, centred) or the start of the summary
    local drawn = false
    if info.image then
        local ok = pcall(function()
            local iw, ih = require("aishlib.imgsize").size(info.image)
            local boxW, boxH = W - 2 * M, H - 80 - y - 16
            local scale = math.min(boxW / iw, boxH / ih)
            local tw, th = math.floor(iw * scale), math.floor(ih * scale)
            local img = require("ui/renderimage"):renderImageData(info.image, #info.image, false, tw, th)
            if img then
                bb:blitFrom(img, M + math.floor((boxW - img:getWidth()) / 2), y + math.floor((boxH - img:getHeight()) / 2), 0, 0, img:getWidth(), img:getHeight())
                img:free(); drawn = true
            end
        end)
        if not ok then drawn = false end
    end
    if not drawn and info.summary and info.summary ~= "" then
        local sum = text(info.summary, "cfont", 22, W - 2 * M, { height = H - 80 - y - 16, color = Blitbuffer.COLOR_DARK_GRAY })
        sum:paintTo(bb, M, y); sum:free()
    end
    -- the foot
    bb:paintRect(M, H - 64, W - 2 * M, 2, Blitbuffer.COLOR_BLACK)
    -- the foot: the article's tags on the left (up to four, cut with "…" when long), Kaivou on the right
    local brand = TextWidget:new{ text = "Kaivou", face = Font:getFace("cfont", 18), bold = true }
    local bs = brand:getSize()
    brand:paintTo(bb, W - M - bs.w, H - 52); brand:free()
    local tags = {}
    for __, tg in ipairs(info.tags or {}) do
        if #tags < 4 then tags[#tags + 1] = "#" .. tostring(tg):gsub("%s+", "-") end
    end
    if #tags > 0 then
        local tw = TextWidget:new{ text = table.concat(tags, "   "), face = Font:getFace("cfont", 18), fgcolor = Blitbuffer.COLOR_DARK_GRAY,
            max_width = W - 2 * M - bs.w - 24, truncate_with_ellipsis = true }
        tw:paintTo(bb, M, H - 52); tw:free()
    end
    -- JPEG through TurboJPEG: many times faster than KOReader's PNG writer, and smaller
    util.makePath(dir)
    local ok = pcall(function()
        local ffi = require("ffi")
        local rgb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BBRGB24)
        rgb:blitFrom(bb)
        local done, err = require("ffi/jpeg").encodeToFile(path, ffi.cast("uint8_t*", rgb.data), W, H, 3, 82, rgb.stride)
        rgb:free()
        assert(done, err)
    end)
    if not ok then bb:writePNG(path) end   -- older builds without the JPEG writer
    bb:free()
    return fs.read(path)
end

-- ── KOReader's highlights ───────────────────────────────────────────────────
local function koDate(iso)
    local y, mo, d, h, mi, sec = tostring(iso or ""):match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
    if y then return string.format("%s-%s-%s %s:%s:%s", y, mo, d, h, mi, sec) end
    return os.date("%Y-%m-%d %H:%M:%S")
end

--- Finds a Kaivou highlight in the open book: the whole quote (its saved context picks the place where it occurs more
--- than once), or for a long one its first and last words.
function AISH:findInDocument(ui, h)
    local doc = ui.document
    local q = tostring((h.quote and h.quote.exact) or h.text or ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if q == "" then return nil end
    local function search(pat)
        local ok, res = pcall(doc.findAllText, doc, pat, false, 8, 200, false)
        return ok and type(res) == "table" and res or {}
    end
    local function chapter(xp)
        local ok, t = pcall(function() return ui.toc:getTocTitleByPage(xp) end)
        return ok and t or nil
    end
    local hits = #q <= 300 and search(q) or {}
    if #hits > 0 then
        local best, bestScore = hits[1], -1
        local pre = tostring(h.quote and h.quote.prefix or ""):gsub("%s+", " "):sub(-20)
        local suf = tostring(h.quote and h.quote.suffix or ""):gsub("%s+", " "):sub(1, 20)
        for __, r in ipairs(hits) do
            local score = 0
            local prev = tostring(r.prev_text or ""):gsub("%s+", " ")
            local nxt = tostring(r.next_text or ""):gsub("%s+", " ")
            if pre:match("%S") and prev:find(pre:match("(%S+)%s*$") or "\0", 1, true) then score = score + 1 end
            if suf:match("%S") and nxt:find(suf:match("^%s*(%S+)") or "\0", 1, true) then score = score + 1 end
            if score > bestScore then best, bestScore = r, score end
        end
        return { pos0 = best.start, pos1 = best["end"], text = q, chapter = chapter(best.start) }
    end
    local words = {}
    for w in q:gmatch("%S+") do words[#words + 1] = w end
    if #words < 8 then return nil end
    local heads = search(table.concat(words, " ", 1, 6))
    local tails = search(table.concat(words, " ", #words - 5, #words))
    for __, a in ipairs(heads) do
        for __, b in ipairs(tails) do
            if doc:compareXPointers(a.start, b["end"]) == 1 then
                return { pos0 = a.start, pos1 = b["end"], text = q, chapter = chapter(a.start) }
            end
        end
    end
end

--- One article's highlights in step: in the open book (`ui`), or in its sidecar when it is closed.
function AISH:reconcileArticle(lib, id, ui)
    local Annots = require("aishlib.annots")
    local hls, comments = lib.highlightsOf(id)
    local base = lib.links[id] or {}
    local o = {
        hls = hls, comments = comments, base = base, gone = self.gone or lib.goneHighlights(),
        newHighlight = function(it) return Annots.highlightValues(lib, id, it) end,
        newItem = function(h, placed, note)
            return { page = placed.pos0, pos0 = placed.pos0, pos1 = placed.pos1, text = placed.text, note = note, chapter = placed.chapter,
                datetime = koDate(h.timestamp), drawer = h.type == "ghost" and "underscore" or "lighten",
                color = h.type ~= "ghost" and ui and ui.view and ui.view.highlight and ui.view.highlight.saved_color or nil }
        end,
    }
    local act
    if ui then
        local ann = ui.annotation
        o.items = ann.annotations
        o.find = function(h) return self:findInDocument(ui, h) end
        o.add = function(it) ann:addItem(it) end
        o.remove = function(i) table.remove(ann.annotations, i) end
        act = Annots.reconcile(o)
        if act.added + act.removed + act.notesHere > 0 then
            ui:handleEvent(Event:new("AnnotationsModified", { ann.annotations[1] or {}, nb_highlights_added = act.added - act.removed, index_modified = 0 }))
            UIManager:setDirty(ui.dialog, "ui")
        end
    else
        local st = lib.state[id]
        if not st or not DocSettings:hasSidecarFile(st.file) then return nil end
        -- nothing to do when neither the book's sidecar nor the article's highlights and comments changed since last time
        local sidecar = DocSettings:findSidecarFile(st.file)
        local mtime = sidecar and lfs.attributes(sidecar, "modification") or 0
        local parts = {}
        for __, h in ipairs(hls) do
            parts[#parts + 1] = h.id .. ":" .. tostring(h.t) .. ":" .. tostring(h.dismissed) .. ":" .. tostring(o.gone[h.id])
            local c = comments[h.id]
            if c then parts[#parts + 1] = c.id .. ":" .. tostring(c.text) end
        end
        local sig = tostring(mtime) .. "|" .. table.concat(parts, ",")
        self.seen = self.seen or self.settings:readSetting("reconciled") or {}
        if self.seen[id] == sig then return nil end
        local ds = DocSettings:open(st.file)
        local items = ds:readSetting("annotations")
        if type(items) ~= "table" then
            if next(base) then return nil end   -- linked before, but no list now: not read as "all removed"
            items = {}
        end
        o.items = items
        act = Annots.reconcile(o)
        if act.removed + act.notesHere + #act.create > 0 then ds:saveSetting("annotations", items); ds:flush()
            mtime = sidecar and lfs.attributes(sidecar, "modification") or mtime
            sig = tostring(mtime) .. "|" .. table.concat(parts, ",")
        end
        self.seen[id] = sig
    end
    Annots.apply(lib, id, act, base)
    -- finished in KOReader → archived in Kaivou (once per finish: un-archiving in Kaivou is not undone here)
    local summary
    if ui then summary = ui.doc_settings and ui.doc_settings:readSetting("summary")
    else
        local st = lib.state[id]
        summary = st and DocSettings:hasSidecarFile(st.file) and DocSettings:open(st.file):readSetting("summary")
    end
    local done = type(summary) == "table" and summary.status == "complete"
    self:recordProgress(lib, id, ui, done)
    local sent = self.settings:readSetting("finished_sent") or {}
    if done and not sent[id] and self.settings:nilOrTrue("finished_archive") then
        local art = lib.article(id)
        if art and require("aishlib.json").val(art.values.archived) ~= true then lib.edit("article:" .. id, { archived = true }) end
        sent[id] = true; self.settings:saveSetting("finished_sent", sent)
    elseif not done and sent[id] then
        sent[id] = nil; self.settings:saveSetting("finished_sent", sent)
    end
    return act
end

--- How far the article was read on this reader → Kaivou (`progress`: the deepest point, only ever more; `finishedAt` from 90 % or when
--- KOReader marks the book finished, which also makes it read). The open book is measured from its page, a closed one from its sidecar.
local FINISHED_AT = 0.9
function AISH:recordProgress(lib, id, ui, done)
    local json = require("aishlib.json")
    local pct
    if ui and ui.document then
        local ok, p = pcall(function()
            local n, c = ui.document:getPageCount(), ui.document:getCurrentPage()
            if n and n > 0 and c then return c / n end
        end)
        pct = ok and p or nil
        if not pct and ui.doc_settings then pct = ui.doc_settings:readSetting("percent_finished") end
    else
        local st = lib.state[id]
        if st and DocSettings:hasSidecarFile(st.file) then pct = DocSettings:open(st.file):readSetting("percent_finished") end
    end
    pct = tonumber(pct)
    local art = lib.article(id)
    if not art then return end
    local changes, now = {}, nil
    local p = pct and pct > 0 and math.floor(math.min(1, pct) * 100 + 0.5) / 100 or nil
    local cur = tonumber(json.val(art.values.progress)) or 0
    if p and p > cur and (p - cur >= 0.02 or p >= FINISHED_AT) then changes.progress = p end   -- small steps stay here: no sync for every page
    if ((p or 0) >= FINISHED_AT or done) and not json.val(art.values.finishedAt) then now = lib.isoNow(); changes.finishedAt = now end
    if changes.finishedAt and not json.val(art.values.readAt) then changes.readAt = now end
    if next(changes) then lib.edit("article:" .. id, changes) end
end

--- Every Kaivou article: the open one through the reader, the others through their sidecars (only books opened before).
function AISH:reconcileAll(lib)
    local total = { added = 0 }
    self.gone = lib.goneHighlights()
    self.reconciling = true
    local openFile = normPath(self.ui and self.ui.document and self.ui.document.file)
    for id, st in pairs(lib.state) do
        local ok, act = pcall(self.reconcileArticle, self, lib, id, (openFile and st.file:gsub("//+", "/") == openFile) and self.ui or nil)
        if not ok then logger.warn("Kaivou: highlights of", st.file, act)
        elseif act then total.added = total.added + act.added end
    end
    self.gone = nil
    self.reconciling = false
    if self.seen then self.settings:saveSetting("reconciled", self.seen); self:save(); self.seen = nil end
    return total
end

-- ── highlights of other books (aishlib/books.lua) ───────────────────────────
--- The files of the books in KOReader's history (and the open one) that are not Kaivou's.
function AISH:otherBooks(lib)
    local history = require("readhistory")
    pcall(function() history:reload() end)
    local ours = normPath(self:outDir()) .. "/"
    local out, seen = {}, {}
    local function add(path)
        local file = normPath(path)
        if not file or seen[file] then return end
        seen[file] = true
        if file:sub(1, #ours) ~= ours and not lib.articleOfFile(file) then out[#out + 1] = file end
    end
    add(self.ui and self.ui.document and self.ui.document.file)
    for __, entry in ipairs(history.hist or {}) do
        if not entry.dim then add(entry.file) end
    end
    return out
end

function AISH:isOpenBook(file)
    return self.ui and self.ui.document and normPath(self.ui.document.file) == file or false
end

--- A book's highlights and what it says about itself: the open one from the reader, another from its sidecar, which is
--- only read. nil when there is no list to go by (then nothing counts as removed).
function AISH:readBook(file)
    local items, settings
    if self:isOpenBook(file) and self.ui.annotation then
        items, settings = self.ui.annotation.annotations, self.ui.doc_settings
    elseif DocSettings:hasSidecarFile(file) then
        settings = DocSettings:open(file)
        items = settings:readSetting("annotations")
    end
    if type(items) ~= "table" or not settings then return nil end
    local fingerprint = settings:readSetting("partial_md5_checksum")
    if not fingerprint and lfs.attributes(file, "mode") == "file" then fingerprint = util.partialMD5(file) end
    if not fingerprint then return nil end
    local book = require("aishlib.books").info(file, settings:readSetting("doc_props"))
    book.id = tostring(fingerprint)
    return book, items
end

--- → how many highlights of other books can be sent, and in how many books.
function AISH:countBookHighlights(lib)
    local Books = require("aishlib.books")
    local highlights, books = 0, {}
    for __, file in ipairs(self:otherBooks(lib)) do
        local ok, book, items = pcall(self.readBook, self, file)
        if ok and book then
            local n = Books.count(items)
            if n > 0 then highlights = highlights + n; books[book.id] = true end
        end
    end
    local total = 0
    for __ in pairs(books) do total = total + 1 end
    return highlights, total
end

--- The highlights of other books → the library (sent with the other changes of this sync).
function AISH:syncBooks(lib)
    local Books, crypto = require("aishlib.books"), require("aishlib.crypto")
    local total = { new = 0, changed = 0, removed = 0, waiting = 0, received = 0 }
    local budget = { left = Books.MAX_NEW }
    self:progress(_("Highlights from your books…"))
    local pending = Books.pending(lib.books.links, lib.commentOf)   -- comments written in Kaivou since the last look
    for __, file in ipairs(self:otherBooks(lib)) do
        local ok, err = pcall(function()
            local open = self:isOpenBook(file)
            local sidecar = not open and DocSettings:findSidecarFile(file)
            local mtime = sidecar and lfs.attributes(sidecar, "modification")
            if mtime and lib.books.files[file] == mtime and not pending[file] then return end   -- nothing new on either side
            local book, items = self:readBook(file)
            if not book then return end
            -- a comment from Kaivou goes into the book's sidecar; not into the open book, which KOReader saves over it on closing
            local settings, list
            local function write(change)
                settings = settings or DocSettings:open(file)
                list = list or settings:readSetting("annotations")
                if not Books.setNote(list, change, os.date("%Y-%m-%d %H:%M:%S")) then return false end
                settings:saveSetting("annotations", list)
                settings:flush()
                return true
            end
            local act = Books.reconcile({
                book = book, file = file, items = items, links = lib.books.links, budget = budget,
                exists = function(path) return lfs.attributes(path, "mode") == "file" end,
                state = lib.stateOf, edit = lib.edit, delete = lib.delete, now = lib.isoNow,
                comment = lib.commentOf, write = not open and write or nil,
                hash = function(text) return crypto.toHex(crypto.hmac("aish-book", text)) end,
            })
            for k, n in pairs(act) do total[k] = total[k] + n end
            if act.received > 0 then   -- the sidecar changed here: not to be read again as the reader's change
                sidecar = DocSettings:findSidecarFile(file)
                mtime = sidecar and lfs.attributes(sidecar, "modification")
            end
            lib.books.files[file] = act.waiting == 0 and mtime or nil
            lib.touch()
        end)
        if not ok then logger.warn("Kaivou: highlights of the book", file, err) end
    end
    return total
end

--- On: first says how much would be sent. Off: nothing more is sent; what is in Kaivou stays.
function AISH:toggleBookHighlights(touchmenu)
    local function set(on)
        self.settings:saveSetting("book_highlights", on or nil); self:save()
        if touchmenu then touchmenu:updateItems() end
    end
    if self.settings:isTrue("book_highlights") then return set(false) end
    if shared.syncing then return end
    self:progress(_("Looking through your books…"))
    UIManager:nextTick(function()
        local ok, highlights, books = pcall(function() return self:countBookHighlights(self:library()) end)
        if self.progress_msg then UIManager:close(self.progress_msg); self.progress_msg = nil end
        if not ok then logger.warn("Kaivou: counting the highlights of the books", highlights); notify(_("Your books could not be looked through.")); return end
        UIManager:show(ConfirmBox:new{
            text = highlights > 0
                and T(_("Highlights found: %1, in %2 books.\n\nThey are sent to your Kaivou library now, and new ones at each sync. Your books are not changed."), highlights, books)
                or _("There are no highlights in your other books yet. New ones are sent to your Kaivou library at each sync."),
            ok_text = highlights > 0 and _("Send") or _("Turn on"),
            ok_callback = function() set(true); if highlights > 0 then self:syncNow() end end,
        })
    end)
end

--- Opening a Kaivou article: its highlights in step, and it counts as read in Kaivou.
function AISH:onReaderReady()
    local file = normPath(self.ui and self.ui.document and self.ui.document.file)
    if not file or not self:isConnected() then return end
    if self:markDay() then self:save() end
    UIManager:nextTick(function()
        local ok, err = pcall(function()
            local lib = self:library()
            local id = lib.articleOfFile(file)
            if not id then return end
            self.open_article = id
            -- HTML files: the chapters (Summary · the article's headings · Key points · Notes) come from the headings
            -- (an EPUB brings its own table of contents)
            if file:find("%.html$") and self.ui.doc_settings and self.ui.doc_settings:hasNot("alternative_toc") and self.ui.document.canHaveAlternativeToc
                    and self.ui.document:canHaveAlternativeToc() then
                self.ui.doc_settings:makeTrue("alternative_toc")
                pcall(function() self.ui.toc:resetToc(); self.ui.toc:fillToc() end)
            end
            local art = lib.article(id)
            if art and not require("aishlib.json").val(art.values.readAt) then lib.edit("article:" .. id, { readAt = lib.isoNow() }) end
            self.reconciling = true
            self:reconcileArticle(lib, id, self.ui)
            lib.flush()
        end)
        self.reconciling = false
        if not ok then logger.warn("Kaivou: on open", err) end
    end)
end

--- A highlight or note made, changed or removed in an open Kaivou article: linked to Kaivou right away, so the link is saved
--- with the book's own settings (our own changes raise this event too: ignored).
function AISH:onAnnotationsModified()
    if not self.open_article or self.reconciling then return end
    if self.reconcile_scheduled then return end
    self.reconcile_scheduled = true
    UIManager:nextTick(function()
        self.reconcile_scheduled = false
        if not self.open_article or not (self.ui and self.ui.document) then return end
        self.reconciling = true
        local ok, err = pcall(function() local lib = self:library(); self:reconcileArticle(lib, self.open_article, self.ui); lib.flush() end)
        self.reconciling = false
        if not ok then logger.warn("Kaivou: highlights", err) end
    end)
end

--- Closing one: what changed in it goes out right away when the reader is online (quietly; the next sync retries).
function AISH:onCloseDocument()
    if not self.open_article then return end
    local id = self.open_article
    self.open_article = nil
    local ok, err = pcall(function()
        local lib = self:library()
        self.reconciling = true
        self:reconcileArticle(lib, id, self.ui)
        lib.flush()
        self.reconciling = false
        local pending = lib.pendingCount()
        self.settings:saveSetting("pending", pending); self:save()
        if pending > 0 and self.settings:nilOrTrue("send_on_close") and not self:isLocked() and not shared.syncing then
            -- after the book is closed, from the file browser's instance (this one goes with the book); offline, the
            -- changes wait: Wi-Fi coming on sends them (onNetworkConnected), whatever the 30 minutes
            UIManager:scheduleIn(1, function()
                local runner = shared.browser or self
                if shared.syncing or not NetworkMgr:isOnline() then return end
                runner.quiet = true
                runner:sync()
            end)
        end
    end)
    self.reconciling = false
    if not ok then logger.warn("Kaivou: on close", err) end
end

--- An article deleted in Kaivou: the file, KOReader's sidecar for it, and its place in history and collections.
function AISH:removeArticle(path)
    os.remove(path)
    pcall(function() DocSettings.updateLocation(path) end)
    pcall(function() require("readhistory"):fileDeleted(path) end)
    pcall(function() require("readcollection"):removeItem(path) end)
end

--- Kaivou collections → KOReader collections "Kaivou: <name>", for the files this plugin made (others are never touched).
--[[--
KOReader collections for the files this plugin made (other files are never touched), each newest first:
  "Kaivou · Inbox" / "Kaivou · Read" / "Kaivou · Archive"   the Kaivou tabs (not read yet / read / archived)
  "Kaivou: <name>"                                         your Kaivou collections
  "Kaivou #<tag>"                                          the 10 most used tags
]]
-- where a file really lies, asked of the file system once (it is asked for every file in every collection otherwise)
local realPaths = {}
local function realPath(p)
    local r = realPaths[p]
    if r == nil then r = ffiUtil.realpath(p) or p; realPaths[p] = r end
    return r
end

--- A number for what the collections should hold, to see that nothing changed since the last sync (a 32 bit hash of every
--- name and path in order).
local function collectionsStamp(want, tagsOn)
    local bit = require("bit")
    local h = tagsOn and 17 or 19
    local names = {}
    for cn in pairs(want) do names[#names + 1] = cn end
    table.sort(names)
    local function feed(str)
        for i = 1, #str do h = bit.band(bit.bor(bit.lshift(h, 5) - h, 0) + str:byte(i), 0x7fffffff) end
    end
    for __, cn in ipairs(names) do
        feed(cn); h = h + 1
        for __, f in ipairs(want[cn]) do feed(f) end
    end
    return h .. ":" .. #names
end

function AISH:updateCollections(m, ourFiles)
    local ok, err = pcall(function()
        local RC = require("readcollection")
        local real = realPath
        local started, laps = os.clock(), {}
        local function lap(name) laps[#laps + 1] = name .. " " .. string.format("%.1f", os.clock() - started) .. " s"; started = os.clock() end
        local tsOf = {}
        for __, list in pairs(m.tabs) do for __, it in ipairs(list) do tsOf[it.file] = it.ts end end
        local want = {}   -- collection → files, newest first
        want[TAB_PREFIX .. _("Inbox")], want[TAB_PREFIX .. _("Read")], want[TAB_PREFIX .. _("Archive")] = {}, {}, {}
        for __, it in ipairs(m.tabs.inbox) do table.insert(want[TAB_PREFIX .. _("Inbox")], it.file) end
        for __, it in ipairs(m.tabs.read) do table.insert(want[TAB_PREFIX .. _("Read")], it.file) end
        for __, it in ipairs(m.tabs.archive) do table.insert(want[TAB_PREFIX .. _("Archive")], it.file) end
        for file, names in pairs(m.collections) do
            for __, n in ipairs(names) do
                local cn = COLL_PREFIX .. n
                want[cn] = want[cn] or {}
                table.insert(want[cn], file)
            end
        end
        local tagNames = {}
        for tg, list in pairs(m.tags) do tagNames[#tagNames + 1] = { name = tg, n = #list } end
        table.sort(tagNames, function(x, y) return x.n > y.n or (x.n == y.n and x.name:lower() < y.name:lower()) end)
        if self.settings:nilOrTrue("tag_collections") then
            for i = 1, math.min(TOP_TAGS, #tagNames) do
                local cn = TAG_PREFIX .. tagNames[i].name
                want[cn] = {}
                for __, it in ipairs(m.tags[tagNames[i].name]) do table.insert(want[cn], it.file) end
            end
        end
        local function ourColl(cn) return isOurName(cn) end
        lap("wanted")
        -- the same as last time, and every collection still there: nothing to do
        for __, files in pairs(want) do
            table.sort(files, function(x, y) return (tsOf[x] or "") > (tsOf[y] or "") end)
        end
        local stamp = collectionsStamp(want, self.settings:nilOrTrue("tag_collections"))
        local complete = true
        for cn in pairs(want) do if not RC.coll[cn] then complete = false; break end end
        if complete and self.settings:readSetting("collections_stamp") == stamp then
            lap("sorted")
            logger.info("Kaivou: collections unchanged,", table.concat(laps, ", "))
            self.inbox = want[TAB_PREFIX .. _("Inbox")]
            return
        end
        lap("sorted")
        local ours = {}
        for __, f in ipairs(ourFiles) do ours[real(f)] = true end
        lap("ours")
        local touched = {}
        for cn, files in pairs(want) do
            if not RC.coll[cn] then RC:addCollection(cn); touched[cn] = true end
            local set = {}
            for __, f in ipairs(files) do set[f] = true end
            if RC:addItemsMultiple(set, { [cn] = true }) > 0 then touched[cn] = true end
            local coll, keep = RC.coll[cn], {}
            for i, f in ipairs(files) do
                local rf = real(f)
                keep[rf] = true
                if coll[rf] and coll[rf].order ~= i then coll[rf].order = i; touched[cn] = true end   -- newest first
            end
            for f in pairs(coll) do   -- an article that left it (read, archived, removed from the collection) leaves here too
                if ours[f] and not keep[f] then coll[f] = nil; touched[cn] = true end
            end
        end
        local gone = {}
        for cn in pairs(RC.coll) do
            if ourColl(cn) and not want[cn] then   -- a Kaivou collection or tag that is no longer there
                local foreign = false
                for f in pairs(RC.coll[cn]) do if not ours[f] then foreign = true end end
                if not foreign then gone[#gone + 1] = cn end
            end
        end
        for __, cn in ipairs(gone) do RC:removeCollection(cn); touched[cn] = true end
        lap("compared")
        if next(touched) then RC:write(touched) end
        lap("written")
        self.settings:saveSetting("collections_stamp", stamp)
        logger.info("Kaivou: collections,", table.concat(laps, ", "))
        self.inbox = want[TAB_PREFIX .. _("Inbox")]
    end)
    if not ok then logger.warn("Kaivou: collections not updated", err) end
end

return AISH
