--[[--
The books of the library (plugin/formats/book-v1.md): `b/<name>.card` (encrypted JSON about a book) and `b/<name>.epub`
(the EPUB, encrypted as it is) → EPUB files in a folder of their own. That folder lies beside the Kaivou folder, not in it:
these are the reader's own books, and their highlights go to Kaivou like those of every other book.

A book comes once. One that was deleted on the reader does not come back ("Download everything again" brings it), and one
that was removed in Kaivou stays: it holds the reader's place and highlights.
]]
local M = {}

M.DIR = "b"
M.CARD_VERSION = "book/1"
M.MAX_BYTES = 15 * 1024 * 1024 + 1024   -- the extension's limit, plus what encryption adds

--- A file name every file system of a reader takes; the end of the id keeps two books of one title apart.
function M.fileName(card)
    local name = tostring(card.title or "")
    local authors = type(card.authors) == "table" and card.authors[1] or nil
    if type(authors) == "string" and authors ~= "" then name = name .. " - " .. authors end
    name = name:gsub('[%c\\/:%*%?"<>|]+', " "):gsub("%s+", " "):gsub("^[%s%.]+", "")
    if #name > 100 then
        local cut = 100
        while cut > 0 and (name:byte(cut + 1) or 0) >= 128 and (name:byte(cut + 1) or 0) < 192 do cut = cut - 1 end   -- not inside a letter
        name = name:sub(1, cut)
    end
    name = name:gsub("%s+$", "")
    if name == "" then name = "Book" end
    return name .. " (" .. card.id:sub(1, 6) .. ").epub"
end

--[[--
o = { store, keys, crypto, json, fs = { mkdirp, exists, read, write }, dir, index = path of what already came,
      fingerprint = function(file) → KOReader's partial MD5, log = function(...) }
]]
function M.new(o)
    local self = {}

    local function known()
        local raw = o.fs.read(o.index)
        local ok, t = pcall(o.json.decode, raw or "")
        return ok and type(t) == "table" and t or {}
    end
    local function remember(t) o.fs.write(o.index, o.json.encode(t)) end

    --- The files this module wrote (for "Wipe device").
    function self.files()
        local out = {}
        for _, e in pairs(known()) do if e.file then out[#out + 1] = e.file end end
        return out
    end

    local function readCard(name)
        local raw, err = o.store.get(M.DIR .. "/" .. name)
        if not raw then return nil, err or "gone" end
        local text, why = o.crypto.decryptFile(o.keys, raw)
        if not text then return nil, why end
        local ok, card = pcall(o.json.decode, text)
        if not ok or type(card) ~= "table" or card.aish ~= M.CARD_VERSION or type(card.title) ~= "string"
            or type(card.id) ~= "string" or #card.id ~= 32 or card.id:find("[^0-9a-f]") then
            return nil, "not a book card"
        end
        return card
    end

    local function fetch(name, card)
        local file = o.dir .. "/" .. M.fileName(card)
        if o.fs.exists(file) and o.fingerprint(file) == card.id then return file end   -- connected again: it is still here
        local raw, err = o.store.get(M.DIR .. "/" .. name:gsub("%.card$", ".epub"), M.MAX_BYTES)
        if not raw then return nil, err or "the book's file is not there" end
        o.fs.mkdirp(o.dir)
        local part = file .. ".part"
        local out, werr = io.open(part, "wb")
        if not out then return nil, werr end
        local good, why = o.crypto.decryptBytesTo(o.keys, raw, function(chunk) assert(out:write(chunk)) end)
        local closed = out:close()
        if not good or not closed then os.remove(part); return nil, why or "the file could not be written" end
        local renamed, rerr = os.rename(part, file)
        if not renamed then os.remove(part); return nil, rerr end
        -- the content is what was sent (the encryption checks that); another fingerprint only means that highlights of
        -- this book would not be matched to its card
        local print_ = o.fingerprint(file)
        if print_ ~= card.id then o.log("Kaivou: book fingerprint differs: card", card.id, "file", tostring(print_)) end
        return file
    end

    --[[--
    Brings the books that are new. progress(i, n, title) → false to stop.
    → { cards, fetched = { files }, failed = { {name, reason} }, waiting }, or nil, reason
    ]]
    function self.pull(progress)
        local list, err = o.store.list(M.DIR)
        if not list then return nil, err end
        local have, todo, cards = known(), {}, 0
        for _, e in ipairs(list) do
            if e.name:match("^%x+%.card$") then
                cards = cards + 1
                if not have[e.name] then todo[#todo + 1] = e.name end
            end
        end
        table.sort(todo)
        o.log("Kaivou: books in the library", cards, "new", #todo)
        local res = { cards = cards, fetched = {}, failed = {}, waiting = 0 }
        for i, name in ipairs(todo) do
            local card, why = readCard(name)
            if card then
                if progress and progress(i, #todo, card.title) == false then res.waiting = #todo - i + 1; break end
                local ok, file, reason = pcall(fetch, name, card)
                if ok and file then
                    have[name] = { id = card.id, file = file }
                    remember(have)
                    res.fetched[#res.fetched + 1] = file
                else
                    res.failed[#res.failed + 1] = { name = card.title, reason = tostring(ok and reason or file) }
                end
            else
                res.failed[#res.failed + 1] = { name = name, reason = tostring(why) }
            end
        end
        return res
    end

    return self
end

return M
