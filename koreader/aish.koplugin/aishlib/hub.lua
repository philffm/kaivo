--[[--
What the home screen shows (no widgets here, so it is testable): the week's activity, one's own highlights from articles
and books, and the facts of the thing to go on reading.

@module aishlib.hub
]]
local books = require("aishlib.books")
local epub = require("aishlib.epub")
local json = require("aishlib.json")

local M = {}

local KEEP_DAYS = 62      -- also how far a streak is counted back

local function noon(day)
    local y, m, d = day:match("^(%d+)-(%d+)-(%d+)$")
    return os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })
end
local function shift(day, n) return os.date("%Y-%m-%d", noon(day) + n * 86400) end

--- The log { day → words written } with `today` marked as a day of reading or writing, and `words` added. Old days go.
-- → the log, and whether it changed
function M.mark(log, today, words)
    log = log or {}
    words = math.max(0, words or 0)
    if log[today] and words == 0 then return log, false end
    local out, oldest = {}, shift(today, -KEEP_DAYS)
    for day, n in pairs(log) do if day > oldest then out[day] = n end end
    out[today] = (out[today] or 0) + words
    return out, true
end

M.READ_MIN_SECONDS = 60   -- a day with less reading than this does not count as a day of reading

--- Reading from other devices (day → seconds) added to this device's statistics (day → { seconds, pages }). → a new table
function M.addOthers(reading, others)
    local out = {}
    for day, r in pairs(reading or {}) do out[day] = { seconds = r.seconds or 0, pages = r.pages or 0 } end
    for day, seconds in pairs(others or {}) do
        out[day] = out[day] or { seconds = 0, pages = 0 }
        out[day].seconds = out[day].seconds + seconds
    end
    return out
end

--- Monday to Sunday of the week `today` is in. `reading` (day → { seconds }) comes from KOReader's statistics; without it a
--- day counts when a book was opened or something was written. → { { day, weekday = 1…7, on, today, minutes } … }, days
--- active, words written, seconds read
function M.week(log, today, reading)
    log = log or {}
    local wday = (tonumber(os.date("%w", noon(today))) + 6) % 7   -- Monday = 0
    local days, active, words, seconds = {}, 0, 0, 0
    for i = 1, 7 do
        local day = shift(today, i - 1 - wday)
        local n = log[day]
        local read = reading and reading[day] and reading[day].seconds or 0
        local on = n ~= nil
        if reading then on = read >= M.READ_MIN_SECONDS or (n or 0) > 0 end
        if on then active = active + 1 end
        words, seconds = words + (n or 0), seconds + read
        days[i] = { day = day, weekday = i, on = on, today = day == today, minutes = reading and math.floor(read / 60) or nil }
    end
    return days, active, words, seconds
end

-- ── daily goals: one ring per day, a part of it for each goal ──────────────
M.PARTS = { "minutes", "highlights", "words" }
M.GOALS = { minutes = 20, highlights = 3, words = 100 }
M.COUNTS = { minutes = true, highlights = true, words = false }   -- what goes into the ring until chosen: few write on an e-reader

--- Whether a part goes into the ring, and its number (kept while the part is left out). `saved` is the stored choice.
function M.counts(saved, key)
    local on = saved and saved.on and saved.on[key]
    if on == nil then return M.COUNTS[key] end
    return on == true
end
function M.target(saved, key) return math.max(1, tonumber(saved and saved[key]) or M.GOALS[key]) end

--- The goals as the ring uses them: 0 for what is left out.
function M.goals(saved)
    local out = {}
    for _, k in ipairs(M.PARTS) do out[k] = M.counts(saved, k) and M.target(saved, k) or 0 end
    return out
end

--- The day on this device of a record's time: ISO 8601 in UTC, or milliseconds. → "YYYY-MM-DD" | nil
function M.localDay(time)
    local ms = tonumber(time)
    if ms then return os.date("%Y-%m-%d", math.floor(ms / 1000)) end
    local y, mo, d, h, mi = tostring(time or ""):match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+)")
    if not y then return tostring(time or ""):match("^%d+-%d+-%d+$") end
    local now = os.time()
    local offset = os.difftime(now, os.time(os.date("!*t", now)))
    return os.date("%Y-%m-%d", os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi) }) + offset)
end

--- How many highlights were made on each day (`list` as M.highlights returns it).
function M.marksByDay(list)
    local out = {}
    for _, h in ipairs(list or {}) do
        local day = M.localDay(h.time)
        if day then out[day] = (out[day] or 0) + 1 end
    end
    return out
end

--- One day against the goals. Reading time is left out without KOReader's statistics (`reading` nil).
-- → { parts = { { key, value, goal, fraction } … } (active goals only), done = all of them reached }
function M.ring(day, log, reading, marks, goals)
    local values = {
        minutes = reading and math.floor((reading[day] and reading[day].seconds or 0) / 60),
        highlights = marks and marks[day] or 0,
        words = log and log[day] or 0,
    }
    local parts, done = {}, true
    for _, k in ipairs(M.PARTS) do
        local value, goal = values[k], goals[k]
        if value and goal > 0 then
            parts[#parts + 1] = { key = k, value = value, goal = goal, fraction = math.min(1, value / goal) }
            done = done and value >= goal
        end
    end
    return { parts = parts, done = done and #parts > 0 }
end

--- Days in a row with all goals reached. Today counts once it is done and does not break the row before that.
function M.streak(today, log, reading, marks, goals)
    local n = M.ring(today, log, reading, marks, goals).done and 1 or 0
    for back = 1, KEEP_DAYS do
        if not M.ring(shift(today, -back), log, reading, marks, goals).done then break end
        n = n + 1
    end
    return n
end

--- "3 h 20 min" · "45 min"
function M.duration(seconds)
    local m = math.floor((seconds or 0) / 60 + 0.5)
    if m < 60 then return m .. " min" end
    return math.floor(m / 60) .. " h " .. (m % 60) .. " min"
end

local function oneLine(s) return (tostring(s):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")) end

--- A highlight record as the home screen needs it, or nil: one's own or kept ones, not suggestions or dismissed ones.
local function highlight(rec)
    local v = rec and rec.values
    if not v or rec.deleted then return nil end
    local text = json.val(v.text)
    if type(text) ~= "string" or json.val(v.type) == "ghost" or json.val(v.dismissed) then return nil end
    local url = json.val(v.url)
    local h = { text = oneLine(text), url = type(url) == "string" and url or nil, time = tostring(json.val(v.timestamp) or json.val(v.created) or "") }
    local book = json.val(v.book)
    if h.url and h.url:sub(1, #books.HOST) == books.HOST then
        h.bookId = h.url:sub(#books.HOST + 1)
        h.title = type(book) == "table" and json.val(book.title) or nil
    end
    return h
end

local function keys(lib)
    local out = {}
    for key, e in pairs(lib.index) do if e.type == "hl" and not e.deleted then out[#out + 1] = key end end
    table.sort(out)
    return out
end

--- One of one's own highlights, of an article or a book, picked by `random(n)`. → { id, text, url, bookId?, title? } | nil
function M.quote(lib, random)
    local list = keys(lib)
    for _ = 1, math.min(16, #list) do
        local key = table.remove(list, random(#list))
        local h = highlight(lib.record(key))
        if h and #h.text >= 20 and #h.text <= 220 then h.id = key:sub(4); return h end
    end
end

--- All of them, the newest first, at most `max`.
function M.highlights(lib, max)
    local out = {}
    for _, key in ipairs(keys(lib)) do
        local h = highlight(lib.record(key))
        if h and h.text ~= "" then h.id = key:sub(4); out[#out + 1] = h end
    end
    table.sort(out, function(a, b) if a.time ~= b.time then return a.time > b.time end return a.id < b.id end)
    while max and #out > max do out[#out] = nil end
    return out
end

--- Title, where from and summary of a Kaivou article (`values` of its record).
function M.article(values)
    local a = {}
    for k, v in pairs(values or {}) do a[k] = json.val(v) end
    local info = epub.coverInfo(a, {})
    local site = info.site:gsub("^www%.", "")
    return { title = info.title, source = site, summary = epub.plainText(a.summaryBase or a.summary, 600) }
end

--- The same for another book, from KOReader's `doc_props`.
function M.book(file, props)
    local info = books.info(file, props)
    local desc = type(props) == "table" and props.description or nil
    return { title = info.title, source = info.authors or "", summary = desc and epub.plainText(desc, 600) or "" }
end

--- The newest entry of KOReader's history that is still being read. `state(file)` → nil (gone) | percent, finished
function M.continueFile(history, state)
    for i, entry in ipairs(history or {}) do
        if i > 20 then break end
        if not entry.dim and entry.file then
            local pct, finished = state(entry.file)
            if pct and not finished and pct < 0.99 then return entry.file, pct end
        end
    end
end

return M
