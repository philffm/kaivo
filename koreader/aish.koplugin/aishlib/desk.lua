--[[--
The writing desk's numbers (no widgets here, so they are testable): words, the daily count and the streak, the greeting,
and a highlight to write from.

@module aishlib.desk
]]
local json = require("aishlib.json")

local M = {}

--- Words of a text: runs of non-space; Markdown's lone marks (#, -, *, >) do not count. A CJK character counts as a word.
function M.words(text)
    local n = 0
    local s = tostring(text or ""):gsub("[\227-\233][\128-\191][\128-\191]", function() n = n + 1; return " " end)
    for w in s:gmatch("%S+") do if not w:match("^[#>%*%-%+_=|`~]+$") then n = n + 1 end end
    return n
end

local function dayBefore(day)
    local y, m, d = day:match("^(%d+)-(%d+)-(%d+)$")
    return os.date("%Y-%m-%d", os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(d) - 1, hour = 12 }))
end

--- The daily log after `added` words were written on `today` ("YYYY-MM-DD"). Deleting takes nothing away.
function M.count(log, today, added)
    log = log or {}
    if added <= 0 then return log end
    if log.day == today then return { day = today, words = (log.words or 0) + added, streak = log.streak or 1 } end
    return { day = today, words = added, streak = log.day == dayBefore(today) and (log.streak or 0) + 1 or 1 }
end

--- → words written today, days in a row (still alive when the last one was yesterday)
function M.stats(log, today)
    if not log or not log.day then return 0, 0 end
    if log.day == today then return log.words or 0, log.streak or 1 end
    if log.day == dayBefore(today) then return 0, log.streak or 0 end
    return 0, 0
end

--- "morning" | "day" | "evening"
function M.partOfDay(hour) return hour >= 5 and hour < 11 and "morning" or hour >= 11 and hour < 18 and "day" or "evening" end

--- A highlight of one's own, picked by `random(n)`. → text | nil
function M.quote(lib, random)
    local keys = {}
    for key, e in pairs(lib.index) do if e.type == "hl" and not e.deleted and not e.bk then keys[#keys + 1] = key end end
    table.sort(keys)
    for _ = 1, math.min(12, #keys) do
        local i = random(#keys)
        local rec = lib.record(table.remove(keys, i))
        local v = rec and rec.values
        local text = v and json.val(v.text)
        if type(text) == "string" and json.val(v.type) ~= "ghost" and not json.val(v.dismissed) and #text >= 20 and #text <= 220 then
            return (text:gsub("%s+", " "))
        end
    end
end

return M
