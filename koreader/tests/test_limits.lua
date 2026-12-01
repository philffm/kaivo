-- What goes onto the reader (the newest N, the favourites) and stopping a download, sending or writing: what is there is
-- kept and the next sync goes on. An in-memory server; the keys of sync-vector.json.
local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]*$")
local C, json, S = require("aishlib.crypto"), require("aishlib.json"), require("aishlib.stamps")
local fsu = require("fsutil")
local f = assert(io.open(here .. "/../../plugin/tests/fixtures/sync-vector.json", "rb")); local vec = json.decode(f:read("*a")); f:close()
local keys = assert(C.openMeta(vec.crypto.meta, vec.crypto.passphrase))

local files, n = {}, 0
local server = {
    list = function() local out = {}; for name, x in pairs(files) do out[#out + 1] = { name = name, etag = x.etag } end return out end,
    get = function(p) local x = files[p:match("[^/]+$")]; if not x then return false end return x.bytes, x.etag end,
    put = function(p, bytes) n = n + 1; files[p:match("[^/]+$")] = { bytes = bytes, etag = "e" .. n }; return "e" .. n end,
}
local browser = { clock = { t = 0 }, now = 1700000000000, device = "browser" }
local function article(i, extra)
    local v = { id = "a" .. i, title = "Article " .. i, url = "https://x.example/" .. i, timestamp = string.format("2026-11-%02dT10:00:00.000Z", i), content = "<p>Text " .. i .. "</p>" }
    for k, x in pairs(extra or {}) do v[k] = x end
    local rec = S.edit(nil, v, browser); rec.aish, rec.key = "rec/1", "article:a" .. i
    server.put("r/" .. C.nameOf(keys, "article", "a" .. i), C.encryptFile(keys, json.encode(rec)))
end
article(1, { favorite = true }); article(2, { favorite = true, archived = true })
for i = 3, 8 do article(i) end

local dir = os.tmpname(); os.remove(dir); fsu.mkdirp(dir)
local clock = 1800000000000
local function library(o)
    o = o or {}
    return require("aishlib.library").new({ store = server, fs = fsu, dataDir = dir .. "/data", outDir = dir .. "/out", format = "html",
        limit = o.limit, favorites = o.favorites, archive = o.archive, now = function() clock = clock + 1000; return clock end })
end

-- stopped by the caller: what came in is kept, the rest is counted and comes next time
local plan
local lib = library()
local res = assert(lib.pull(keys, function(done) return done < 3 end, { plan = function(todo, new, total) plan = { todo, new, total } end }))
assert(plan[1] == 8 and plan[2] == 8 and plan[3] == 8, "the plan: " .. table.concat(plan, " "))
assert(res.stopped and res.fetched == 3 and res.waiting == 5, "stopped after three: " .. res.fetched .. " / " .. tostring(res.waiting))
lib = library()   -- KOReader restarted
res = assert(lib.pull(keys, nil, { plan = function(todo, new, total) plan = { todo, new, total } end }))
assert(plan[1] == 5 and plan[2] == 5 and res.fetched == 5 and not res.stopped, "only the rest is downloaded: " .. plan[1])
res = assert(lib.pull(keys)); assert(res.fetched == 0, "nothing twice")
-- a time budget (the background sync): the clock moves a second per look
article(9); article(10); article(11)
res = assert(lib.pull(keys, nil, { seconds = 1 }))
assert(res.stopped and res.fetched >= 1 and res.waiting >= 1 and res.fetched + res.waiting == 3, "stopped by time: " .. res.fetched)
assert(lib.pull(keys).fetched == res.waiting)

-- the newest two; the favourites come on top only when wanted, also from the archive
local function names(l) local m = l.materialize(function(p) os.remove(p) end, nil, { prune = true }); local out = {}
    for _, file in ipairs(l.files()) do out[#out + 1] = file:match("Article (%d+)") end
    table.sort(out, function(a, b) return tonumber(a) < tonumber(b) end); return table.concat(out, ","), m end
assert(names(library({ limit = 2 })) == "10,11", "the newest two: " .. names(library({ limit = 2 })))
local got = names(library({ limit = 2, favorites = true, archive = false }))
assert(got == "1,2,10,11", "the favourites too, the archived one as well: " .. got)
got = names(library({ limit = 2 })); assert(got == "10,11", "switched off again: they go: " .. got)

-- an index from before the favourite mark: looked up before anything is pruned, without writing any record again
names(library({ limit = 2, favorites = true }))
local recordWrites, write = 0, fsu.write
lib = library({ limit = 2, favorites = true })
for _, e in pairs(lib.index) do e.fav = nil end
fsu.write = function(p, x) if p:find("/records/", 1, true) then recordWrites = recordWrites + 1 end return write(p, x) end
got = names(lib); assert(got == "1,2,10,11", "old index: " .. got)
fsu.write = write
assert(recordWrites == 0, "no record written again: " .. recordWrites)
for key, e in pairs(library().index) do if key:sub(1, 8) == "article:" then assert(type(e.fav) == "boolean", "the mark is saved") end end

-- stopping while writing keeps what is there and removes nothing
lib = library()
local m = lib.materialize(function(p) os.remove(p) end, function(done) return done < 3 end, { prune = true })
assert(m.stopped and #m.removed == 0, "stopped while writing")
assert(#library().files() >= 4, "the files before stay known")
assert(not library().materialize(function(p) os.remove(p) end).stopped and #library().files() == 11, "the next run writes the rest")

-- stopping while sending: the rest waits
lib = library()
for i = 1, 4 do lib.edit("hl:k" .. i, { id = "k" .. i, url = "https://x.example/1", text = "words " .. i, type = "user" }) end
local sent = lib.push(keys, function(done) return done < 1 end)
assert(sent.stopped and sent.pushed == 1 and sent.waiting == 3 and lib.pendingCount() == 3, "one sent, three wait")
assert(library().push(keys).pushed == 3)
-- what the reader itself sent is not downloaded again
res = assert(library().pull(keys)); assert(res.fetched == 0, "own uploads are not fetched back: " .. res.fetched)
-- the server holds a form of a record that lacks a field the reader has: it goes back, and the pull says what differs
local name = C.nameOf(keys, "article", "a3")
local full = json.decode(C.decryptFile(keys, files[name].bytes))
local less = json.decode(C.decryptFile(keys, files[name].bytes))
less.f.content, less.values.content = nil, nil
server.put("r/" .. name, C.encryptFile(keys, json.encode(less)))
res = assert(library().pull(keys))
assert(res.back == 1 and res.why["here:content"] == 1, "what differs: " .. json.encode(res.why or {}))
assert(library().pendingCount() == 1)
server.put("r/" .. name, C.encryptFile(keys, json.encode(full)))
-- what the server does not have yet is sent first, whatever its name sorts to
lib = library()
lib.edit("article:a4", { readAt = "2026-11-30T10:00:00.000Z" })   -- a change to a record the server has
lib.edit("note:zz", { id = "zz", kind = "note", text = "new here", url = "https://x.example/1" })
local first = lib.push(keys, function(done) return done < 1 end)
assert(first.pushed == 1 and files[C.nameOf(keys, "note", "zz")], "the new note went first")
assert(library().push(keys).pushed == 2, 'then the rest: the two changed articles')
-- the connection lost in the middle of a download: what the pull learned is still told
article(12); article(13); article(14); article(15)
local get = server.get
server.get = function() return nil, "The server could not be reached: no response" end
local none, why, part = library().pull(keys)
assert(none == nil and why:find("could not be reached", 1, true) and type(part) == "table" and #part.failed >= 3)
server.get = get
os.execute("rm -rf '" .. dir .. "'")
