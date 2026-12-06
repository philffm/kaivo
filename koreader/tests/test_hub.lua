-- the home screen's facts (aishlib/hub.lua)
local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]*$")
package.path = here .. "/../aish.koplugin/?.lua;" .. package.path
local H = require("aishlib.hub")

-- 2026-12-06 is a Sunday
local log, changed = H.mark(nil, "2026-12-01", 0)
assert(changed and log["2026-12-01"] == 0, "a day of reading counts without words")
assert(select(2, H.mark(log, "2026-12-01", 0)) == false, "marked once")
log = H.mark(log, "2026-12-06", 40); log = H.mark(log, "2026-12-06", 2); log = H.mark(log, "2026-12-06", -9)
local days, active, words = H.week(log, "2026-12-06")
assert(#days == 7 and days[1].day == "2026-11-30" and days[7].day == "2026-12-06" and days[7].today, "Monday to Sunday")
assert(active == 2 and words == 42 and days[2].on and not days[3].on, active .. " " .. words)
assert(select(2, H.week(log, "2026-12-07")) == 0, "a new week starts empty")
assert(H.mark(log, "2027-01-15", 1)["2026-12-01"] == nil, "old days go")
-- with KOReader's statistics: real reading counts, a quick look does not
local d2, a2, w2, s2 = H.week(log, "2026-12-06", { ["2026-12-02"] = { seconds = 1500 }, ["2026-12-03"] = { seconds = 20 }, ["2026-12-06"] = { seconds = 600 } })
assert(a2 == 2 and s2 == 2120 and d2[3].on and d2[3].minutes == 25 and not d2[4].on and d2[4].minutes == 0 and d2[7].on, "week from statistics: " .. a2)
-- days read on other devices count with this one's (added up, the statistics are not changed)
local own = { ["2026-12-03"] = { seconds = 20, pages = 2 } }
local both = H.addOthers(own, { ["2026-12-03"] = 1500, ["2026-12-04"] = 90 })
assert(both["2026-12-03"].seconds == 1520 and both["2026-12-04"].seconds == 90 and own["2026-12-03"].seconds == 20, "other devices are added")
local d3, a3 = H.week(log, "2026-12-06", both)
local __, a0 = H.week(log, "2026-12-06", own)
assert(a3 == a0 + 2, "two more days of reading: " .. a3 .. " vs " .. a0)
assert(d3[4].on and d3[5].minutes == 1 and d3[5].on, "a day read elsewhere is a day of reading")
assert(H.duration(2700) == "45 min" and H.duration(12000) == "3 h 20 min")

local records = {
    ["hl:a"] = { values = { text = "Too short", type = "user", url = "https://a.example/x" } },
    ["hl:b"] = { values = { text = "A suggestion of the AI, long enough to count", type = "ghost" } },
    ["hl:c"] = { values = { text = "Good notes are questions\nput to one's own text.", type = "user", url = "https://a.example/x", timestamp = "2026-11-01" } },
    ["hl:kb_d"] = { values = { text = "A passage marked in a book on this reader.", url = "https://books.invalid/f00", book = { id = "f00", title = "The Quiet Desk" }, timestamp = "2026-12-01" } },
}
local lib = { index = { ["hl:a"] = { type = "hl" }, ["hl:b"] = { type = "hl" }, ["hl:c"] = { type = "hl" }, ["hl:kb_d"] = { type = "hl", bk = true }, ["hl:e"] = { type = "hl", deleted = true } },
    record = function(k) return records[k] end }
local all = H.highlights(lib)
assert(#all == 3 and all[1].id == "kb_d" and all[1].bookId == "f00" and all[1].title == "The Quiet Desk" and all[2].id == "c", "own ones, books too, newest first")
assert(#H.highlights(lib, 1) == 1)
local q = H.quote(lib, function() return 1 end)
assert(q and q.id == "c" and q.text == "Good notes are questions put to one's own text.", "skips the short one and the suggestion")
assert(H.quote({ index = {}, record = function() end }, math.random) == nil)

local a = H.article({ url = "https://www.example.org/a", title = "How E-Ink works", summary = "<p>Particles &amp; pulses.</p>" })
assert(a.title == "How E-Ink works" and a.source == "example.org" and a.summary == "Particles & pulses.", a.source .. "|" .. a.summary)
local b = H.book("/books/quiet.epub", { title = "The Quiet Desk", authors = "A. Writer" })
assert(b.title == "The Quiet Desk" and b.source == "A. Writer" and b.summary == "")

local state = { gone = nil, done = { 0.5, true }, full = { 1, false }, mid = { 0.4, false } }
local file, pct = H.continueFile({ { file = "gone" }, { file = "done" }, { file = "full" }, { file = "mid", dim = true }, { file = "mid" } },
    function(f) if state[f] then return state[f][1], state[f][2] end end)
assert(file == "mid" and pct == 0.4, "the newest that is still being read")
print("PASS test_hub.lua")
