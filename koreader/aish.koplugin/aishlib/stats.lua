--[[--
Reading time per day from KOReader's own statistics (settings/statistics.sqlite3: `page_stat_data` holds one row per page
read, with `start_time` in epoch seconds and `duration` in seconds). Only read here. The database is opened by the caller;
this module only asks it.

@module aishlib.stats
]]
local M = {}

M.FILE = "statistics.sqlite3"

--- The days since `from` (epoch seconds) with what was read on them: day → { seconds, pages }.
-- `exec(sql)` runs a query and returns its columns as lists (lua-ljsqlite3's `conn:exec`).
function M.perDay(exec, from)
    local sql = string.format([[SELECT strftime('%%Y-%%m-%%d', start_time, 'unixepoch', 'localtime') AS day, sum(duration), count(DISTINCT id_book || '/' || page)
        FROM page_stat_data WHERE start_time >= %d GROUP BY day;]], math.floor(tonumber(from) or 0))
    local t = exec(sql)
    local out = {}
    if type(t) ~= "table" or type(t[1]) ~= "table" then return out end
    for i = 1, #t[1] do
        local day = tostring(t[1][i])
        if day:match("^%d%d%d%d%-%d%d%-%d%d$") then out[day] = { seconds = tonumber(t[2][i]) or 0, pages = tonumber(t[3][i]) or 0 } end
    end
    return out
end

return M
