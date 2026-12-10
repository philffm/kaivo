--[[--
Highlights of the reader's other books → Kaivou, and their comments back. The book files are never changed; the one
thing written here is the note of a highlight, in KOReader's own list, when its comment was written or changed in Kaivou.

A book highlight is an ordinary Kaivou highlight (hl:kb_…, its note as the comment on it) that belongs to no web page. Its
address is made up from the book file's fingerprint (books.invalid is reserved: it never resolves), so the same book has the
same address on every reader. What marks it as one from a book, for a view of its own, is the field

    book = { id = <fingerprint of the file>, title = …, authors = … }

(`source = "koreader"` alone also stands on highlights made on the reader in Kaivou articles).

What happens to a highlight:
  new on the reader          sent (at most MAX_NEW per sync, the rest follows)
  text or note changed       sent
  comment changed in Kaivou   becomes the highlight's note (also removed there); changed on both sides, the reader's wins
  removed on the reader      deleted in Kaivou (only when the book it came from was read and no longer lists it)
  deleted in Kaivou           stays deleted; it stays in the book
  book gone from the reader  nothing: what was sent stays

`links` remembers per book what was sent: id → { dt, pos, text, note, there, file } (`there`: the comment as Kaivou had
it when both sides were last in step; false: removed there). KOReader never changes a highlight's creation
time (`datetime`), also when its ends are moved, so that is what tells which one it is.

@module aishlib.books
]]
local json = require("aishlib.json")
local M = {}

M.HOST = "https://books.invalid/"
M.MAX_NEW = 500

local function norm(s) return (tostring(s or ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")) end
local function noteOf(s) if s == nil or not tostring(s):match("%S") then return nil end return tostring(s) end

function M.url(bookId) return M.HOST .. bookId end

--- "2025-03-01 18:04:05" (the reader's local time) → ISO in UTC, or nil.
function M.iso(datetime)
    local y, mo, d, h, mi, s = tostring(datetime or ""):match("^(%d%d%d%d)%-(%d%d)%-(%d%d) (%d%d):(%d%d):(%d%d)")
    if not y then return nil end
    local t = os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi), sec = tonumber(s) })
    return t and os.date("!%Y-%m-%dT%H:%M:%S.000Z", t) or nil
end

--- Title and authors from the book's own information (`doc_props`); without a title, the file's name.
function M.info(file, props)
    props = type(props) == "table" and props or {}
    local title = norm(props.title)
    if title == "" then title = (tostring(file):match("([^/]*)$") or ""):gsub("%.[^.]*$", "") end
    local authors = noteOf(props.authors)
    if authors then authors = norm((authors:gsub("%s*\n%s*", ", "))) end
    return { title = title, authors = authors }
end

-- where a highlight starts or ends: a position in a reflowable book, or { page, x, y } in a PDF
local function place(v)
    if type(v) ~= "table" then return tostring(v or "") end
    return tostring(v.page or "") .. "," .. tostring(v.x or "") .. "," .. tostring(v.y or "")
end

--[[--
The highlights in KOReader's list, in a fixed order: marked passages, not page bookmarks, and not those of a Kaivou article
(they carry `aish_id`). One without words (an area of a picture in a PDF) is listed with an empty text: it is never sent.
]]
function M.highlights(items)
    local out = {}
    for _, it in ipairs(items or {}) do
        if type(it) == "table" and it.drawer and not it.aish_id and type(it.datetime) == "string" then
            out[#out + 1] = { dt = it.datetime, pos = place(it.pos0) .. "|" .. place(it.pos1), text = norm(it.text), note = noteOf(it.note),
                chapter = noteOf(it.chapter) }
        end
    end
    table.sort(out, function(a, b) if a.dt ~= b.dt then return a.dt < b.dt end return a.pos < b.pos end)
    return out
end

--- How many of them can be sent.
function M.count(items)
    local n = 0
    for _, h in ipairs(M.highlights(items)) do if h.text ~= "" then n = n + 1 end end
    return n
end

-- what the reader's note would be for a comment as the library has it (false: removed in Kaivou)
local function wanted(there) if there then return noteOf(there) end return nil end

--[[--
Files with a comment that changed in Kaivou and is not on the reader yet: their sidecars did not change, so a sync would
not look at them otherwise. comment(id) → the text, false when removed in Kaivou, nil when the library has none.
]]
function M.pending(links, comment)
    local files = {}
    for _, book in pairs(links) do
        for id, l in pairs(book) do
            local there = comment(id)
            if there ~= nil and there ~= l.there and wanted(there) ~= l.note and l.file then files[l.file] = true end
        end
    end
    return files
end

--- Puts `change` = { dt, pos, note } on that highlight in KOReader's list (note nil: removes it). → whether it was found.
function M.setNote(items, change, stamp)
    for _, it in ipairs(items or {}) do
        if type(it) == "table" and it.drawer and not it.aish_id and it.datetime == change.dt
                and place(it.pos0) .. "|" .. place(it.pos1) == change.pos then
            it.note = change.note
            it.datetime_updated = stamp
            return true
        end
    end
    return false
end

--[[--
One book file in step.

o = {
  book    { id, title, authors },
  file    the file `items` were read from,
  items   KOReader's annotations of it (not changed),
  links   book id → { hl id → link } (changed in place),
  exists  function(file) → whether it is still there,
  state   function(record key) → nil (unknown to the library) | "live" | "deleted",
  comment function(hl id) → the comment's text, false when removed in Kaivou, nil when there is none (optional),
  write   function({ dt, pos, note }) → true once that note is saved with the book (optional: without it nothing goes back),
  edit    function(record key, values),   delete  function(record key),
  hash    function(text) → hex,
  now     function() → ISO time,
  budget  { left = how many new highlights may still be sent in this sync } (counted down),
}
→ { new = n, changed = n, removed = n, waiting = n, received = comments put on the reader }
]]
function M.reconcile(o)
    local book, url = o.book, M.url(o.book.id)
    local mine = o.links[book.id] or {}
    local act = { new = 0, changed = 0, removed = 0, waiting = 0, received = 0 }
    local list = M.highlights(o.items)
    local ids = {}
    for id in pairs(mine) do ids[#ids + 1] = id end
    table.sort(ids)

    -- which is which: the same time and place first, then the time alone (its ends were moved)
    local taken = {}
    for _, exact in ipairs({ true, false }) do
        for _, h in ipairs(list) do
            if not h.id then
                for _, id in ipairs(ids) do
                    local l = mine[id]
                    if not taken[id] and l.dt == h.dt and (not exact or l.pos == h.pos) then h.id = id; taken[id] = true; break end
                end
            end
        end
    end

    local function comment(id, note)
        local key = "note:c_" .. id
        local state = o.state(key)
        if note then
            -- readerText: the words as the reader has them. "Notes" calls a comment the reader's own only while it still says that.
            if state == "live" then o.edit(key, { text = note, readerText = note })
            else o.edit(key, { id = "c_" .. id, kind = "comment", highlightId = id, created = o.now(), text = note, readerText = note, url = url }) end
        elseif state == "live" then o.delete(key) end
    end

    -- removed on the reader: only what came from this very file (a second copy of a book does not remove the other's)
    for _, id in ipairs(ids) do
        if not taken[id] and mine[id].file == o.file then
            if o.state("hl:" .. id) == "live" then o.delete("hl:" .. id); act.removed = act.removed + 1 end
            if o.state("note:c_" .. id) == "live" then o.delete("note:c_" .. id) end
            mine[id] = nil
        end
    end

    for _, h in ipairs(list) do
        if h.id then
            local l = mine[h.id]
            if l.file ~= o.file and not o.exists(l.file) then l.file = o.file end   -- the book was moved or renamed
            -- notes are kept in step with one file: a second copy's older note would otherwise undo the newer one
            local own, note = l.file == o.file, h.note
            if h.text ~= "" then
                -- a highlight deleted in Kaivou stays deleted: nothing of it is sent again
                if o.state("hl:" .. h.id) == "live" then
                    local changed = false
                    if h.text ~= l.text then o.edit("hl:" .. h.id, { text = h.text, chapter = h.chapter or json.null }); changed = true end
                    local there
                    if own and o.comment then there = o.comment(h.id) end
                    if own and h.note ~= l.note then
                        comment(h.id, h.note); changed = true
                        l.there = h.note or false
                    elseif there ~= nil and there ~= l.there then
                        local want = wanted(there)
                        if want == h.note then l.there = there
                        elseif o.write and o.write({ dt = h.dt, pos = h.pos, note = want }) then
                            note, l.there = want, there
                            act.received = act.received + 1
                        end
                    end
                    if changed then act.changed = act.changed + 1 end
                end
                l.dt, l.pos, l.text = h.dt, h.pos, h.text
                if own then l.note = note end
            end
        elseif h.text ~= "" then
            local id = "kb_" .. o.hash(book.id .. "\0" .. h.dt):sub(1, 20)
            local extra = 0
            while mine[id] do   -- two highlights made in the same second
                id = "kb_" .. o.hash(book.id .. "\0" .. h.dt .. "\0" .. h.pos .. (extra > 0 and ("\0" .. extra) or "")):sub(1, 20)
                extra = extra + 1
            end
            local state = o.state("hl:" .. id)
            -- known to the library already (another reader with this book, or this one set up anew): linked, never overwritten
            if state or o.budget.left > 0 then
                if not state then
                    o.budget.left = o.budget.left - 1
                    o.edit("hl:" .. id, { id = id, url = url, text = h.text, type = "user", timestamp = M.iso(h.dt) or o.now(), v = 2, source = "koreader",
                        book = json.object({ id = book.id, title = book.title, authors = book.authors }), chapter = h.chapter })
                    if h.note then comment(id, h.note) end
                    act.new = act.new + 1
                end
                -- linked to what the library has: a note the reader already has is not replaced until Kaivou's changes
                local there
                if state and h.note and o.comment then there = o.comment(id) end
                mine[id] = { dt = h.dt, pos = h.pos, text = h.text, note = h.note, there = there, file = o.file }
            else act.waiting = act.waiting + 1 end
        end
    end

    o.links[book.id] = next(mine) and mine or nil
    return act
end

return M
