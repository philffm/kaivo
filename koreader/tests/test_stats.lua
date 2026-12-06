-- reading time per day from KOReader's statistics (aishlib/stats.lua)
local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]*$")
package.path = here .. "/../aish.koplugin/?.lua;" .. package.path
local S = require("aishlib.stats")
local asked
local res = S.perDay(function(sql) asked = sql; return { { "2026-12-05", "2026-12-06", "garbage" }, { 135, "600", 1 }, { 3, 9, 1 } } end, 1764000000.7)
assert(asked:find("start_time >= 1764000000", 1, true) and asked:find("page_stat_data", 1, true), asked)
assert(res["2026-12-05"].seconds == 135 and res["2026-12-05"].pages == 3 and res["2026-12-06"].seconds == 600 and not res.garbage, "rows → days")
assert(next(S.perDay(function() return nil end, 0)) == nil, "no rows")
print("PASS test_stats.lua")
