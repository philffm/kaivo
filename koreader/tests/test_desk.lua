-- the writing desk's numbers (aishlib/desk.lua)
local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]*$")
package.path = here .. "/../aish.koplugin/?.lua;" .. package.path
local D = require("aishlib.desk")

assert(D.words("# A title\n\n- one, two  three\n> four") == 6, "words, without Markdown's lone marks: " .. D.words("# A title\n\n- one, two  three\n> four"))
assert(D.words("") == 0 and D.words(nil) == 0)
assert(D.words("日本語 ok") == 4, "CJK characters count one each")

local log = D.count(nil, "2026-12-04", 10)
assert(log.words == 10 and log.streak == 1)
log = D.count(log, "2026-12-04", 5); assert(log.words == 15 and log.streak == 1)
assert(D.count(log, "2026-12-04", -20) == log, "deleting takes nothing away")
log = D.count(log, "2026-12-05", 1); assert(log.words == 1 and log.streak == 2)
local w, s = D.stats(log, "2026-12-06"); assert(w == 0 and s == 2, "the streak lives through the next day")
w, s = D.stats(log, "2026-12-07"); assert(w == 0 and s == 0)
assert(D.count(log, "2027-01-01", 3).streak == 1)
local newYear = D.count(D.count(nil, "2026-12-31", 1), "2027-01-01", 1); assert(newYear.streak == 2, "across the year")
assert(D.partOfDay(7) == "morning" and D.partOfDay(13) == "day" and D.partOfDay(22) == "evening" and D.partOfDay(2) == "evening")

local records = {
    ["hl:a"] = { values = { text = "Too short", type = "user" } },
    ["hl:b"] = { values = { text = "A suggestion of the AI, long enough to count", type = "ghost" } },
    ["hl:c"] = { values = { text = "Good notes are questions\nput to one's own text.", type = "user" } },
}
local lib = { index = { ["hl:a"] = { type = "hl" }, ["hl:b"] = { type = "hl" }, ["hl:c"] = { type = "hl" }, ["hl:d"] = { type = "hl", deleted = true } }, record = function(k) return records[k] end }
assert(D.quote(lib, function() return 1 end) == "Good notes are questions put to one's own text.")
assert(D.quote({ index = {}, record = function() end }, math.random) == nil)
print("PASS test_desk.lua")
