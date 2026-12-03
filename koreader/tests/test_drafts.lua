-- Drafts: notes tagged #draft ↔ Markdown files. An in-memory server, a second device editing there; the keys of sync-vector.json.
local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]*$")
local C, json, S, D = require("aishlib.crypto"), require("aishlib.json"), require("aishlib.stamps"), require("aishlib.drafts")
local fsu = require("fsutil")
local f = assert(io.open(here .. "/../../plugin/tests/fixtures/sync-vector.json", "rb")); local vec = json.decode(f:read("*a")); f:close()
local keys = assert(C.openMeta(vec.crypto.meta, vec.crypto.passphrase))

local fs = setmetatable({ ls = function(dir)   -- hidden files too, as the plugin lists them
    local out = {}; local h = io.popen("ls -1A '" .. dir .. "' 2>/dev/null"); for l in h:lines() do out[#out + 1] = l end h:close(); return out
end }, { __index = fsu })

local files, n, offline = {}, 0, false
local server = {
    list = function() local out = {}; for name, x in pairs(files) do out[#out + 1] = { name = name, etag = x.etag } end return out end,
    get = function(p) local x = files[p:match("[^/]+$")]; if not x then return false end return x.bytes, x.etag end,
    put = function(p, bytes, o)
        if offline then return nil, "offline" end
        local name = p:match("[^/]+$"); local cur = files[name]
        if o.ifNoneMatch == "*" and cur then return nil, "exists", 412 end
        if o.ifMatch and (not cur or cur.etag ~= o.ifMatch) then return nil, "changed", 412 end
        n = n + 1; files[name] = { bytes = bytes, etag = "e" .. n }; return "e" .. n
    end,
}
local function serverRead(id) local x = files[C.nameOf(keys, "note", id)]; return x and json.decode(C.decryptFile(keys, x.bytes)) end
local function serverWrite(id, rec) rec.aish, rec.key = "rec/1", "note:" .. id; n = n + 1; files[C.nameOf(keys, "note", id)] = { bytes = C.encryptFile(keys, json.encode(rec)), etag = "e" .. n } end
local clock = 1800000000000
local browser = { clock = { t = 0 }, now = clock, device = "browser" }
local function browserEdit(id, changes) clock = clock + 1000; browser.now = clock; serverWrite(id, (S.edit(serverRead(id), changes, browser))) end

local dir = os.tmpname(); os.remove(dir); fsu.mkdirp(dir)
local write = dir .. "/Kaivo/Write"
local function open()
    local lib = require("aishlib.library").new({ store = server, fs = fs, dataDir = dir .. "/data", outDir = dir .. "/Kaivo", now = function() clock = clock + 1; return clock end })
    return lib, D.new({ lib = lib, dir = write, fs = fs, now = function() return math.floor(clock / 1000) end })
end
--- As main.lua syncs: pull, bring together, send, note what arrived.
local function sync()
    local lib, d = open()
    d.watch()
    local p = assert(lib.pull(keys))
    local res = d.reconcile({ pulled = #p.failed == 0 })
    lib.flush()
    local sent = lib.push(keys)
    if sent.pushed > 0 or #d.copies > 0 then for _, x in ipairs(d.reconcile().conflicts) do res.conflicts[#res.conflicts + 1] = x end; lib.flush() end
    return res, lib, d
end
local function md() local out = {}; for _, x in ipairs(fs.ls(write)) do if x:match("%.md$") then out[#out + 1] = x end end table.sort(out); return out end
local function read(name) return fs.read(write .. "/" .. name) end
local function history() local out = {}; for _, x in ipairs(fs.ls(write .. "/.history")) do out[#out + 1] = fs.read(write .. "/.history/" .. x) end return table.concat(out, "|") end

-- a draft from the extension arrives as a file; other notes do not
browserEdit("n_a", { id = "n_a", kind = "note", text = "# From the browser\n\nfirst", ["tag:draft"] = "draft", created = "2026-12-03T10:00:00.000Z" })
browserEdit("n_b", { id = "n_b", kind = "note", text = "an ordinary note", created = "2026-12-03T10:00:00.000Z" })
sync()
assert(#md() == 1 and md()[1] == "From the browser.md" and read(md()[1]) == "# From the browser\n\nfirst\n", table.concat(md(), ","))

-- written on the reader: a new draft and a change; both reach the server, tagged
local lib, d = open()
local id = d.write(nil, "Über Wasser\n\nein Anfang"); lib.flush()
fs.write(write .. "/From the browser.md", "# From the browser\n\nfirst\nsecond\n")
sync()
assert(serverRead(id).values.text == "Über Wasser\n\nein Anfang" and serverRead(id).values["tag:draft"] == "draft" and serverRead(id).values.kind == "note", "new draft sent")
assert(serverRead("n_a").values.text:match("second$"), "file change sent")

-- changed elsewhere only: the file follows, the earlier text is kept
browserEdit("n_a", { text = "# From the browser\n\nrewritten there" })
sync()
assert(read("From the browser.md"):match("rewritten there"), "file follows")
assert(history():match("second"), "earlier text kept")

-- changed on both sides: two drafts, nothing lost
fs.write(write .. "/From the browser.md", "mine on the reader\n")
browserEdit("n_a", { text = "theirs in the browser" })
local res = sync()
assert(#res.conflicts == 1 and #md() == 3, "a copy: " .. table.concat(md(), ","))
assert(read("From the browser.md") == "theirs in the browser\n" and read(res.conflicts[1]) == "mine on the reader\n")
assert(serverRead("n_a").values.text == "theirs in the browser", "the other side is not overwritten")
local res2 = sync(); assert(#res2.conflicts == 0 and res2.sent == 0 and #md() == 3, "settled")

-- saved while offline, then a newer change elsewhere wins the merge: still two texts
lib, d = open(); d.write(id, "offline text of the reader"); lib.flush()
offline = true; sync(); offline = false
browserEdit(id, { text = "later text of the browser" })
res = sync()
assert(#res.conflicts == 1, "seen as a conflict")
assert(read(res.conflicts[1]) == "offline text of the reader\n" and serverRead(id).values.text == "later text of the browser")
-- saved offline twice, nothing elsewhere: no conflict, the last text arrives
lib, d = open(); d.write(id, "one"); lib.flush(); offline = true; sync()
lib, d = open(); d.write(id, "two"); lib.flush(); sync(); offline = false
res = sync(); assert(#res.conflicts == 0 and serverRead(id).values.text == "two", "last text sent")

-- the other way round: changed elsewhere first, then written here without pulling. This reader wins the merge, and the
-- other text is still kept, as a draft of its own
local function everywhere(text)
    for _, x in ipairs(md()) do if read(x) == text .. "\n" then return true end end
    return false
end
browserEdit(id, { text = "browser in the morning" })
clock = clock + 5000
lib, d = open(); d.write(id, "reader in the afternoon"); lib.flush()
res = sync()
assert(serverRead(id).values.text == "reader in the afternoon", "the newer text is the note")
assert(everywhere("browser in the morning"), "the other text is kept: " .. table.concat(md(), ","))
local copies = {}; lib, d = open(); for _, x in ipairs(d.list()) do if fs.read(x.path) == "browser in the morning\n" then copies[#copies + 1] = x.id end end
assert(#copies == 1 and serverRead(copies[1]).values.text == "browser in the morning", "and is a note elsewhere too")
res = sync(); assert(#res.conflicts == 0 and res.sent == 0, "settled")
-- the same when another device writes between the pull and the push
lib, d = open(); d.watch(); assert(lib.pull(keys))
clock = clock + 5000; browserEdit(id, { text = "written between pull and push" })
clock = clock + 5000; d.write(id, "reader, a moment later"); lib.flush()
lib.push(keys); d.reconcile(); lib.flush(); sync()
assert(serverRead(id).values.text == "reader, a moment later" and everywhere("written between pull and push"), "kept after a 412 too")
fs.write(write .. "/" .. (function() lib, d = open(); for _, x in ipairs(d.list()) do if x.id == id then return x.file end end end)(), "two\n"); sync()

-- a file removed by hand comes back; an emptied one sends nothing
local count = #md()
local one; lib, d = open(); for _, x in ipairs(d.list()) do if x.id == id then one = x end end
fs.remove(one.path); sync(); assert(fs.read(one.path) == "two\n" and not serverRead(id).deleted, "written again")
fs.write(one.path, ""); sync(); assert(serverRead(id).values.text == "two" and #md() == count, "empty: not sent")
fs.write(one.path, "two\n")

-- a half-written save is picked up, not thrown away
fs.remove(one.path); local h = assert(io.open(one.path .. ".part", "wb")); h:write("typed before the battery died\n"); h:close()
sync(); assert(serverRead(id).values.text == "typed before the battery died", "recovered")

-- a file put into the folder becomes a draft
fs.write(write .. "/Idea.md", "an idea\n"); sync()
local found; lib, d = open(); for _, x in ipairs(d.list()) do if x.file == "Idea.md" then found = x.id end end
assert(found and serverRead(found).values.text == "an idea")

-- deleted elsewhere: the file goes (its text stays in .history); deleted here: a deletion marker
clock = clock + 1000; browser.now = clock; serverWrite(found, S.tombstone(browser))
sync(); assert(not fs.exists(write .. "/Idea.md") and history():match("an idea"))
lib, d = open(); assert(d.delete(id)); lib.flush(); sync()
assert(serverRead(id).deleted == true and not fs.exists(one.path))

-- disconnected (the data folder goes) and connected again: no duplicates; what was not sent still arrives
fs.write(write .. "/From the browser.md", "written while disconnected\n")
count = #md()
os.execute("rm -rf '" .. dir .. "/data'")
res = sync()
assert(serverRead("n_a").values.text == "written while disconnected" and #md() == count and #res.conflicts == 0, "nothing changed elsewhere: the file goes on being that draft")
local texts = {}; for _, x in ipairs(md()) do texts[#texts + 1] = read(x) end
assert(table.concat(texts):match("written while disconnected"), "nothing lost")
res = sync(); assert(res.sent == 0 and res.written == 0, "settled after reconnecting: " .. res.sent .. "/" .. res.written)
os.execute("rm -rf '" .. dir .. "'")
