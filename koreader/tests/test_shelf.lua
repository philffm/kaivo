-- Books of the library → files on the reader: card and EPUB as the extension makes them (book-vector.json), a store that
-- stands in for the cloud, and what happens at the next sync.
local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]*$")
package.path = here .. "/../aish.koplugin/?.lua;" .. here .. "/?.lua;" .. package.path
local C = require("aishlib.crypto")
local json = require("aishlib.json")
local Shelf = require("aishlib.shelf")
local fsu = require("fsutil")
local function slurp(p) local f = io.open(p, "rb"); if not f then return nil end; local s = f:read("*a"); f:close(); return s end
local vec = json.decode(slurp(here .. "/../../plugin/tests/fixtures/sync-vector.json")).crypto
local keys = assert(C.openMeta(vec.meta, vec.passphrase))
local book = json.decode(slurp(here .. "/book-vector.json"))
local card, epub, plain = C.fromB64(book.card), C.fromB64(book.epub), C.fromB64(book.plain)

local work = os.tmpname(); os.remove(work); fsu.mkdirp(work)
local cloud = { [book.name] = card, [(book.name:gsub("card$", "epub"))] = epub }
local asked = {}
local store = {
    list = function(dir) assert(dir == "b"); local out = {}; for n in pairs(cloud) do out[#out + 1] = { name = n } end; return out end,
    get = function(path) asked[#asked + 1] = path; local b = cloud[path:sub(3)]; if b then return b, "e" end; return false end,
}
local logged = {}
local fs = { mkdirp = fsu.mkdirp, exists = function(p) return slurp(p) ~= nil end, read = slurp,
    write = function(p, s) local f = assert(io.open(p, "wb")); f:write(s); f:close() end }
local function shelf()
    return Shelf.new({ store = store, keys = keys, crypto = C, json = json, fs = fs, dir = work .. "/Kaivo Books", index = work .. "/shelf.json",
        fingerprint = function(file) return slurp(file) == plain and book.id or "other" end, log = function(...) logged[#logged + 1] = { ... } end })
end

local res = assert(shelf().pull())
assert(res.cards == 1 and #res.fetched == 1 and #res.failed == 0, "one book came: " .. json.encode(res))
local file = res.fetched[1]
assert(file == work .. "/Kaivo Books/Über Brunnen a deep book - Ada Quell (" .. book.id:sub(1, 6) .. ").epub", file)
assert(slurp(file) == plain, "the EPUB is as it was added in the browser")
assert(shelf().files()[1] == file)

asked = {}
res = assert(shelf().pull())
assert(res.cards == 1 and #res.fetched == 0 and #asked == 0, "a book comes once")
os.remove(file)
assert(#assert(shelf().pull()).fetched == 0, "deleted on the reader: stays away")
os.remove(work .. "/shelf.json")   -- "Download everything again"
assert(#assert(shelf().pull()).fetched == 1)
os.remove(work .. "/shelf.json"); asked = {}
assert(#assert(shelf().pull()).fetched == 1 and #asked == 1, "connected again: the file that is there is not loaded twice")

-- a damaged file leaves nothing behind and is tried again
os.remove(work .. "/shelf.json"); os.remove(file)
cloud[(book.name:gsub("card$", "epub"))] = epub:sub(1, 100) .. string.char((epub:byte(101) + 1) % 256) .. epub:sub(102)
res = assert(shelf().pull())
assert(#res.fetched == 0 and #res.failed == 1 and slurp(file) == nil and slurp(file .. ".part") == nil, "damaged: no file")
cloud[(book.name:gsub("card$", "epub"))] = epub
assert(#assert(shelf().pull()).fetched == 1)

-- stopped by the reader
os.remove(work .. "/shelf.json"); os.remove(file)
res = assert(shelf().pull(function() return false end))
assert(res.waiting == 1 and #res.fetched == 0)

-- more than one piece of the decryption
local big = string.rep("water ", 150000)
local nonce = C.randomBytes(12)
local got = {}
assert(C.decryptBytesTo(keys, "\1" .. nonce .. C.aesGcmEncrypt(keys.enc, nonce, big), function(s) got[#got + 1] = s end))
assert(#got > 1 and table.concat(got) == big)
assert(C.decryptBytesTo(keys, "\2" .. string.rep("x", 40), function() end) == nil)

-- names for a reader's file system
local long = Shelf.fileName({ id = string.rep("a", 32), title = "..\\/:" .. string.rep("ü", 200), authors = {} })
assert(#long < 120 and not long:find('[\\/:]') and long:sub(1, 1) ~= "." and long:find("%(aaaaaa%)%.epub$"), long)
assert(Shelf.fileName({ id = string.rep("b", 32), title = "" }):find("^Book %("))
os.execute("rm -rf '" .. work .. "'")
