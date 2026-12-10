--[[--
Drafts: your Kaivou notes tagged #draft, each also a Markdown file in a folder of its own on this reader (Kaivo/Write/).
The note is what syncs (record type "note", like every other); the file is what is written in. The folder lies outside the
plugin's data folder, so the files stay when the library is disconnected. "Wipe device" removes them (main.lua).

  reconcile()  brings files and notes together: a changed file becomes a change of its note, a note changed elsewhere is
               written into its file. Called after a pull (before the push), again after the push, and after saving here.

No text is ever replaced without being kept:
  • changed here and elsewhere since both last agreed: the file's text becomes a second draft, the note's text goes into
    the first file;
  • before a file is overwritten or taken away, its text is put into .history (the last KEEP per draft);
  • a missing file never deletes its note (it is written again); only delete() and a deletion marker from another device do.
What both sides agreed on (base) moves only once the server has it: until then it stays, so that a newer note from
elsewhere that wins the merge is seen as a conflict, not as the answer to our own change.

o = { lib = library (library.lua), dir = folder, fs = { mkdirp, exists, read, write, remove, ls }, now? }

@module aishlib.drafts
]]
local crypto = require("aishlib.crypto")
local json = require("aishlib.json")

local M = {}
M.TAG = "tag:draft"
M.KEEP = 10                 -- earlier versions kept per draft
M.MAX_BYTES = 200000        -- a longer file is left alone and reported: Kaivou would cut the text

local function trim(s) return (tostring(s or ""):gsub("^\239\187\191", ""):gsub("\r\n", "\n"):gsub("^%s+", ""):gsub("%s+$", "")) end
M.trim = trim

--- The first line, without Markdown's heading marks: what a draft is called.
function M.titleOf(text)
    local line = trim(text):match("^[^\n]*") or ""
    return (line:gsub("^#+%s*", ""))
end

--- A file name for a text: its first line, cut at a whole character.
local function stem(text, fallback)
    local s = M.titleOf(text):gsub("[/\\:%*%?\"<>|%c]", " "):gsub("%s+", " "):gsub("^[%s%.]+", "")
    if #s > 60 then
        local n = 60
        while n > 0 and s:byte(n + 1) and s:byte(n + 1) >= 128 and s:byte(n + 1) < 192 do n = n - 1 end
        s = s:sub(1, n)
    end
    s = s:gsub("[%s%.]+$", "")
    return s ~= "" and s or fallback
end

function M.new(o)
    local self = { lib = o.lib, dir = o.dir, fs = o.fs }
    local fs, lib = o.fs, o.lib
    local now = o.now or function() return os.time() end
    local indexPath, historyDir = self.dir .. "/.drafts.json", self.dir .. "/.history"

    local function hash(text) return crypto.toHex(crypto.hmac("kaivo-draft", trim(text))):sub(1, 24) end
    local function path(name) return self.dir .. "/" .. name end

    local entries   -- note id → { file, base?, sent? }
    local function load()
        if entries then return end
        local text = fs.read(indexPath)
        entries = (text and json.decode(text)) or {}
    end
    local function save() fs.mkdirp(self.dir); fs.write(indexPath, json.encode(json.object(entries))) end

    --- A write cut off before its rename: the .part file is the newer text, or half of it. Neither is thrown away.
    local function recover()
        for _, name in ipairs(fs.ls(self.dir)) do
            local target = name:match("^(.*%.md)%.part$")
            if target then
                local text = fs.read(path(name))
                if text and trim(text) ~= "" then
                    if not fs.exists(path(target)) then fs.write(path(target), text)
                    else fs.mkdirp(historyDir); fs.write(historyDir .. "/" .. target:gsub("%.md$", "") .. " " .. os.date("!%Y%m%d-%H%M%S", now()) .. " unfinished.md", text) end
                end
                fs.remove(path(name))
            end
        end
    end

    --- Puts a file's text into .history before it changes.
    local function keepVersion(id, text)
        if not text or trim(text) == "" then return end
        fs.mkdirp(historyDir)
        local mine = {}
        local prefix = id .. " "
        for _, name in ipairs(fs.ls(historyDir)) do if name:sub(1, #prefix) == prefix then mine[#mine + 1] = name end end
        table.sort(mine)
        if mine[#mine] and hash(fs.read(historyDir .. "/" .. mine[#mine]) or "") == hash(text) then return end
        local n, name = 0, nil
        repeat name = prefix .. os.date("!%Y%m%d-%H%M%S", now()) .. string.format("-%02d", n) .. ".md"; n = n + 1 until not fs.exists(historyDir .. "/" .. name)
        fs.write(historyDir .. "/" .. name, text)
        mine[#mine + 1] = name
        table.sort(mine)
        for i = 1, #mine - M.KEEP do fs.remove(historyDir .. "/" .. mine[i]) end
    end

    local function writeFile(id, name, text)
        local old = fs.read(path(name))
        if old and hash(old) == hash(text) then return end
        keepVersion(id, old)
        fs.mkdirp(self.dir)
        fs.write(path(name), trim(text) .. "\n")
    end

    local function freeName(text, suffix)
        local base = stem(text, "Draft " .. os.date("%Y-%m-%d", now())) .. (suffix or "")
        local used = {}
        for _, e in pairs(entries) do used[e.file:lower()] = true end
        local name, n = base .. ".md", 2
        while used[name:lower()] or fs.exists(path(name)) do name = base .. " " .. n .. ".md"; n = n + 1 end
        return name
    end

    local function noteText(id)
        local rec = lib.record("note:" .. id)
        local v = rec and rec.values
        local text = v and json.val(v.text)
        return type(text) == "string" and text or nil
    end
    local function dirty(id) local e = lib.index["note:" .. id]; return e and e.dirty and true or false end

    --- A new note for a text that has a file already.
    local function newNote(name, text)
        local id, at = lib.newId("n"), lib.isoNow()
        lib.edit("note:" .. id, { id = id, kind = "note", text = trim(text), [M.TAG] = "draft", created = at, updated = at })
        entries[id] = { file = name, sent = hash(text) }
        return id
    end
    local function change(id, text)
        lib.edit("note:" .. id, { text = trim(text), updated = lib.isoNow() })
        entries[id].sent = hash(text)
    end

    --- A newer text written here won the merge against another one from elsewhere: kept as a file, which becomes a draft
    --- of its own at the next reconcile. Written at once, so a sync that stops here has kept it.
    local function lost(key, theirs)
        load()
        local id = key:match("^note:(.+)$")
        local e = id and entries[id]
        if not e or trim(theirs) == "" then return end
        local R = hash(theirs)
        if R == e.base or R == e.sent then return end   -- the text both had agreed on, or our own earlier one
        local name = freeName(theirs, " (Kaivou " .. os.date("%m-%d %H.%M", now()) .. ")")
        fs.mkdirp(self.dir)
        fs.write(path(name), trim(theirs) .. "\n")
        self.copies[#self.copies + 1] = name
    end
    self.copies = {}
    --- To be called before the library pulls or pushes.
    function self.watch() lib.onLost = lost end

    --- The ids of the library's live notes tagged #draft.
    local function draftNotes()
        local out = {}
        for key, e in pairs(lib.index) do
            if e.type == "note" and not e.deleted then
                if e.dr == nil then   -- an entry from before drafts: looked up once
                    local rec = lib.record(key)
                    e.dr = (rec and rec.values and json.val(rec.values[M.TAG]) and json.val(rec.values.kind) == "note") and true or false
                    lib.touch()
                end
                if e.dr then out[#out + 1] = key:sub(6) end
            end
        end
        table.sort(out)
        return out
    end

    --- One draft that has an entry. res counts what happened.
    local function one(id, pulled, res)
        local e = entries[id]
        local text = fs.read(path(e.file))
        if text and #text > M.MAX_BYTES then res.tooLong[#res.tooLong + 1] = e.file; return end
        local state = lib.stateOf("note:" .. id)
        local mine = text and trim(text) ~= "" and hash(text) or nil
        if state == "deleted" then
            if mine and mine ~= e.base then newNote(e.file, text); res.sent = res.sent + 1   -- written on after it was deleted elsewhere
            else keepVersion(id, text); fs.remove(path(e.file)); res.removed = res.removed + 1 end
            entries[id] = nil
            return
        end
        local theirs = state == "live" and noteText(id) or nil
        if not theirs then
            -- not in the library: never sent (or sent and since gone with a disconnect or a new place on the server).
            -- Only after a pull is that known; before it, a note that was synced may simply not be here yet.
            if mine and (pulled or not e.base) then newNote(e.file, text); entries[id] = nil; res.sent = res.sent + 1 end
            return
        end
        local R = hash(theirs)
        if not mine then
            if not text then writeFile(id, e.file, theirs); e.base, e.sent = R, nil; res.written = res.written + 1 end
            return   -- an emptied file: Kaivou keeps no empty note, so nothing is sent
        end
        if mine == R then
            if dirty(id) then e.sent = R else e.base, e.sent = R, nil end
        elseif R == e.base or R == e.sent then   -- nothing new from elsewhere: only this file changed
            keepVersion(id, theirs)
            change(id, text); res.sent = res.sent + 1
        elseif mine == e.base and not e.sent then
            writeFile(id, e.file, theirs); e.base = R; res.written = res.written + 1
        else   -- both changed
            local copy = freeName(text, " (this reader " .. os.date("%m-%d %H.%M", now()) .. ")")
            fs.write(path(copy), trim(text) .. "\n")
            newNote(copy, text)
            writeFile(id, e.file, theirs)
            e.base, e.sent = R, nil
            if dirty(id) then e.base, e.sent = nil, R end
            res.conflicts[#res.conflicts + 1] = copy
        end
    end

    --[[--
    → { sent, written, removed, conflicts = { file }, tooLong = { file } }
    opts = { pulled = true after a complete pull; open = id of the draft being edited (left alone) }
    ]]
    function self.reconcile(opts)
        opts = opts or {}
        load()
        recover()
        local res = { sent = 0, written = 0, removed = 0, conflicts = {}, tooLong = {} }
        for i, name in ipairs(self.copies) do res.conflicts[i] = name end
        for i = #self.copies, 1, -1 do self.copies[i] = nil end
        local ids = {}
        for id in pairs(entries) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do if id ~= opts.open then one(id, opts.pulled, res) end end
        local known = {}
        for _, e in pairs(entries) do known[e.file] = true end
        -- drafts written elsewhere
        for _, id in ipairs(draftNotes()) do
            if not entries[id] and id ~= opts.open then
                local text = noteText(id)
                if text then
                    -- the same text already lies here (the index was lost): that file is this draft
                    local name
                    for _, f in ipairs(fs.ls(self.dir)) do
                        if f:match("%.md$") and not known[f] and hash(fs.read(path(f)) or "") == hash(text) then name = f; break end
                    end
                    if not name then name = freeName(text); fs.mkdirp(self.dir); fs.write(path(name), trim(text) .. "\n"); res.written = res.written + 1 end
                    entries[id] = { file = name, base = not dirty(id) and hash(text) or nil, sent = dirty(id) and hash(text) or nil }
                    known[name] = true
                end
            end
        end
        -- files put into the folder (or written while no library was connected)
        local files = fs.ls(self.dir)
        table.sort(files)
        for _, f in ipairs(files) do
            if f:match("%.md$") and f:sub(1, 1) ~= "." and not known[f] then
                local text = fs.read(path(f))
                if text and #text > M.MAX_BYTES then res.tooLong[#res.tooLong + 1] = f
                elseif text and trim(text) ~= "" then newNote(f, text); res.sent = res.sent + 1 end
            end
        end
        if next(entries) or fs.exists(indexPath) then save() end
        return res
    end

    --- The drafts on this reader, the most recently changed note first: { { id, file, path, title } }
    function self.list()
        load()
        local out = {}
        for id, e in pairs(entries) do
            local text = fs.read(path(e.file))
            if text then
                local rec = lib.record("note:" .. id)
                out[#out + 1] = { id = id, file = e.file, path = path(e.file), title = M.titleOf(text) ~= "" and M.titleOf(text) or e.file, at = rec and rec.values and json.val(rec.values.updated) or "" }
            end
        end
        table.sort(out, function(a, b) if a.at ~= b.at then return tostring(a.at) > tostring(b.at) end return a.file < b.file end)
        return out
    end

    function self.read(id)
        load()
        local e = entries[id]
        return e and fs.read(path(e.file)) or nil
    end

    --- Saves what was written here; id = nil for a new draft. → the id (nil for an empty new text)
    function self.write(id, text)
        load()
        if trim(text) == "" then return id end   -- an emptied draft keeps its last text; delete() removes it
        local e = id and entries[id]
        if not e then
            local name = freeName(text)
            fs.mkdirp(self.dir)
            fs.write(path(name), trim(text) .. "\n")
            id = newNote(name, text)
        else
            writeFile(id, e.file, text)
            one(id, false, { sent = 0, written = 0, removed = 0, conflicts = {}, tooLong = {} })
        end
        save()
        return id
    end

    --- Deletes a draft here and everywhere. Its last text stays in .history.
    function self.delete(id)
        load()
        local e = entries[id]
        if not e then return false end
        keepVersion(id, fs.read(path(e.file)))
        fs.remove(path(e.file))
        lib.delete("note:" .. id)
        entries[id] = nil
        save()
        return true
    end

    return self
end

return M
