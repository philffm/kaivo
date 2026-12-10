-- Highlights of other books (books.lua), written into the plugin's real record store.
local json = require("aishlib.json")
local Books = require("aishlib.books")
local Library = require("aishlib.library")

assert(Books.url("abc") == "https://books.invalid/abc")
assert(Books.iso("2025-03-01 18:04:05"):match("^2025%-03%-0%dT%d%d:04:05%.000Z$"))
assert(Books.iso("yesterday") == nil)
local info = Books.info("/mnt/books/The Trial.epub", { authors = "Franz Kafka\nMax Brod" })
assert(info.title == "The Trial" and info.authors == "Franz Kafka, Max Brod", "the file's name where there is no title; several authors")
assert(Books.info("/x/y.pdf", { title = "  A  Title " }).title == "A Title")

local files = {}
local fs = { mkdirp = function() end, exists = function(p) return files[p] ~= nil end, read = function(p) return files[p] end,
    write = function(p, s) files[p] = s end, remove = function(p) files[p] = nil end }
local now = 1000000
local function library() return Library.new({ fs = fs, dataDir = "/data", outDir = "/books/Kaivo", now = function() now = now + 1; return now end }) end
local lib = library()

local function item(dt, text, more)
    local it = { datetime = dt, text = text, drawer = "lighten", pos0 = "p0:" .. text, pos1 = "p1:" .. text, chapter = "One" }
    for k, v in pairs(more or {}) do it[k] = v end
    return it
end
local book = { id = "f1ng3r", title = "The Trial", authors = "Franz Kafka" }
local there = { ["/books/trial.epub"] = true }
local function scan(items, file, budget)
    return Books.reconcile({ book = book, file = file or "/books/trial.epub", items = items, links = lib.books.links, budget = { left = budget or 500 },
        exists = function(p) return there[p] == true end, state = lib.stateOf, edit = lib.edit, delete = lib.delete, now = lib.isoNow,
        hash = function(text) local h = 5381; for i = 1, #text do h = (h * 33 + text:byte(i)) % 4294967291 end return string.format("%08x%08x%08x", h, #text, text:byte(-1)) end })
end
local function ids() local out = {} for id, l in pairs(lib.books.links[book.id] or {}) do out[l.text] = id end return out end
local function values(key) local r = lib.record(key); return r and r.values end

-- the first time: marked passages go, page bookmarks, picture areas and a Kaivou article's own do not
local first = item("2025-03-01 10:00:00", "Someone must have slandered Josef K.", { note = "the first line" })
local second = item("2025-03-02 11:00:00", "Like a dog!")
local list = { second, first, { datetime = "2025-03-03 09:00:00", page = 4 }, item("2025-03-04 09:00:00", ""), item("2025-03-05 09:00:00", "from an article", { aish_id = "ko_1" }) }
assert(Books.count(list) == 2)
local act = scan(list)
assert(act.new == 2 and act.changed == 0 and act.removed == 0 and act.waiting == 0, "two sent")
local id1, id2 = ids()["Someone must have slandered Josef K."], ids()["Like a dog!"]
local v = values("hl:" .. id1)
assert(v.url == "https://books.invalid/f1ng3r" and v.type == "user" and v.source == "koreader" and v.chapter == "One" and v.id == id1)
assert(v.book.id == "f1ng3r" and v.book.title == "The Trial" and v.book.authors == "Franz Kafka", "marked as from a book")
assert(values("note:c_" .. id1).text == "the first line" and values("note:c_" .. id1).highlightId == id1)
assert(values("note:c_" .. id1).readerText == "the first line", "known as written on the reader")
assert(lib.index["hl:" .. id1].bk and lib.index["note:c_" .. id1].bk, "no article needs to read them")
assert(lib.pendingCount() == 3)

-- again, with nothing new: nothing is stamped
local rev = lib.record("hl:" .. id1).rev.t
act = scan(list)
assert(act.new + act.changed + act.removed == 0 and lib.record("hl:" .. id1).rev.t == rev and lib.pendingCount() == 3, "idle")

-- the ends of a highlight moved: the same one, changed
first.text, first.pos1 = "Someone must have slandered Josef K., for one morning", "p1:longer"
act = scan(list)
assert(act.changed == 1 and act.new == 0 and act.removed == 0 and values("hl:" .. id1).text == first.text, "an edit stays an edit")
-- its note changed, then taken away
first.note = "better words"; scan(list)
assert(values("note:c_" .. id1).text == "better words" and values("note:c_" .. id1).readerText == "better words")
first.note = nil; scan(list)
assert(lib.stateOf("note:c_" .. id1) == "deleted")

-- kept after a restart
lib.flush(); lib = library()
act = scan(list)
assert(act.new + act.changed + act.removed == 0, "what was sent is remembered")

-- deleted in Kaivou: stays deleted, whatever happens in the book, also on a reader set up anew
local gone = { aish = "rec/1", key = "hl:" .. id2, rev = json.object({ t = now + 1000000, d = "browser" }), f = json.object(), deleted = true }
lib.ingest(gone, "name", "etag")
assert(lib.stateOf("hl:" .. id2) == "deleted")
second.note, second.text = "a late thought", "Like a dog! he said"
act = scan(list)
assert(lib.stateOf("hl:" .. id2) == "deleted" and lib.stateOf("note:c_" .. id2) == nil and act.new + act.changed == 0, "not brought back")
second.text, second.note = "Like a dog!", nil
lib.books.links = {}
act = scan(list)
assert(lib.stateOf("hl:" .. id2) == "deleted" and act.new == 0, "not brought back by a fresh reader either")
assert(ids()["Like a dog!"] == id2 and ids()[first.text] ~= nil)

-- a second copy of the book with fewer highlights removes nothing of the first
there["/books/copy.epub"] = true
act = scan({}, "/books/copy.epub")
assert(act.removed == 0, "a copy")
-- no longer in the list of the book it came from: removed
local keep = ids()[first.text]
act = scan({ second }, "/books/trial.epub")
assert(act.removed == 1 and lib.stateOf("hl:" .. keep) == "deleted")

-- a moved book: found under its new name, and what is removed there goes
local third = item("2025-04-01 08:00:00", "Before the law stands a doorkeeper.")
scan({ third })
local id3 = ids()[third.text]
there = { ["/books/moved.epub"] = true }
scan({ third }, "/books/moved.epub")
act = scan({}, "/books/moved.epub")
assert(act.removed == 1 and lib.stateOf("hl:" .. id3) == "deleted")

-- a limit for one sync: the rest follows
local many = { item("2025-05-01 08:00:00", "one"), item("2025-05-01 08:00:00", "two"), item("2025-05-02 08:00:00", "three") }
act = scan(many, "/books/moved.epub", 2)
assert(act.new == 2 and act.waiting == 1)
act = scan(many, "/books/moved.epub", 2)
assert(act.new == 1 and act.waiting == 0)
assert(ids().one and ids().two and ids().one ~= ids().two, "two made in the same second stay two")
local before = { ids().one, ids().two }
lib.books.links = {}; act = scan(many, "/books/moved.epub", 0)
assert(ids().one == before[1] and ids().two == before[2], "and keep their ids")
assert(act.new == 0 and act.waiting == 0, "what the library has already is only linked: no limit holds it back")

-- comments come back from Kaivou onto the highlight
lib.books.links = {}
there = { ["/books/back.epub"] = true }
local a, b = item("2025-06-01 08:00:00", "Words to comment on"), item("2025-06-02 08:00:00", "Words with a note", { note = "mine" })
local pages = { a, b, { datetime = "2025-06-03 08:00:00", page = 9 } }
local writes = {}
local function sync(items, file, writable)
    return Books.reconcile({ book = book, file = file or "/books/back.epub", items = items or pages, links = lib.books.links, budget = { left = 500 },
        exists = function(p) return there[p] == true end, state = lib.stateOf, edit = lib.edit, delete = lib.delete, now = lib.isoNow, comment = lib.commentOf,
        write = writable ~= false and function(c) writes[#writes + 1] = c; return Books.setNote(items or pages, c, "2025-06-10 10:00:00") end or nil,
        hash = function(text) local h = 5381; for i = 1, #text do h = (h * 33 + text:byte(i)) % 4294967291 end return string.format("%08x%08x%08x", h, #text, text:byte(-1)) end })
end
sync()
local ia, ib = ids()[a.text], ids()[b.text]
assert(sync().received == 0 and #writes == 0, "nothing new on either side")
-- written in Kaivou
lib.edit("note:c_" .. ia, { id = "c_" .. ia, kind = "comment", highlightId = ia, text = "from the browser" })
assert(Books.pending(lib.books.links, lib.commentOf)["/books/back.epub"], "the book is looked at although its sidecar did not change")
assert(sync(nil, nil, false).received == 0 and a.note == nil, "the open book is left alone")
act = sync()
assert(act.received == 1 and a.note == "from the browser" and a.datetime_updated == "2025-06-10 10:00:00", "now the highlight's note")
assert(next(Books.pending(lib.books.links, lib.commentOf)) == nil)
act = sync(); assert(act.received == 0 and act.changed == 0, "and not sent back as the reader's change")
assert(lib.record("note:c_" .. ia).values.text == "from the browser")
-- changed in Kaivou over a note of the reader's own
lib.edit("note:c_" .. ib, { text = "mine, improved in the browser" })
assert(sync().received == 1 and b.note == "mine, improved in the browser")
-- changed on both sides: the reader's wins
lib.edit("note:c_" .. ib, { text = "browser again" }); b.note = "reader again"
act = sync(); assert(act.received == 0 and act.changed == 1 and b.note == "reader again" and lib.record("note:c_" .. ib).values.text == "reader again")
assert(sync().received == 0 and b.note == "reader again")
-- removed in Kaivou: removed on the reader
lib.delete("note:c_" .. ia)
assert(sync().received == 1 and a.note == nil)
assert(sync().changed == 0 and lib.stateOf("note:c_" .. ia) == "deleted", "stays removed")
-- a second copy with an older note changes nothing
there["/books/second.epub"] = true
local copy = { item("2025-06-02 08:00:00", "Words with a note", { note = "old words" }) }
act = sync(copy, "/books/second.epub"); assert(act.received == 0 and lib.record("note:c_" .. ib).values.text == "reader again" and copy[1].note == "old words")
-- a reader set up anew keeps its own note until Kaivou's changes
lib.books.links = {}; b.note = "kept on the new reader"; writes = {}
sync(); sync(); assert(b.note == "kept on the new reader" and lib.record("note:c_" .. ib).values.text == "reader again", "linking overwrites neither side")
lib.edit("note:c_" .. ib, { text = "changed later" }); sync(); assert(b.note == "changed later")
-- a write that finds no such highlight leaves the link as it was
lib.edit("note:c_" .. ib, { text = "nowhere to go" })
act = Books.reconcile({ book = book, file = "/books/back.epub", items = pages, links = lib.books.links, budget = { left = 0 }, exists = function() return true end,
    state = lib.stateOf, edit = lib.edit, delete = lib.delete, now = lib.isoNow, comment = lib.commentOf, write = function() return false end, hash = function() return "x" end })
assert(act.received == 0 and lib.books.links[book.id][ib].note == "changed later" and Books.pending(lib.books.links, lib.commentOf)["/books/back.epub"])

-- another library: it has none of them yet
lib.resetIfNewPlace("salt-1"); lib.resetIfNewPlace("salt-2")
assert(next(lib.books.links) == nil)
