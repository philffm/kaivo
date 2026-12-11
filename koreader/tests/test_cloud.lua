-- byPhil Cloud against a stand-in server: the store (names, ETags, conflicts, refusals) and the e-mail sign-in.
local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]*$")
package.path = here .. "/../aish.koplugin/?.lua;" .. here .. "/?.lua;" .. package.path
local had = package.loaded["ltn12"]
if not pcall(require, "ltn12") then
    package.loaded["ltn12"] = { source = { string = function(s) local sent; return function() if sent then return nil end; sent = true; return s end end } }
end
local Cloud = require("aishlib.cloud")
local json = require("aishlib.json")
local crypto = require("aishlib.crypto")
local Code = require("aishlib.code")

local function jwt(exp) return "aaa." .. require("aishlib.vault").b64(json.encode({ exp = exp, id = "u1" })):gsub("=", ""):gsub("+", "-"):gsub("/", "_") .. ".sig" end
local calls, answers = {}, {}
local http = { request = function(r)
    local body = r.source and r.source() or nil
    calls[#calls + 1] = { method = r.method, url = r.url, headers = r.headers, body = body, redirect = r.redirect }
    local a = table.remove(answers, 1) or error("no answer for " .. r.method .. " " .. r.url)
    if a.offline then return nil, "connection refused" end
    assert(r.sink(a.body or ""))
    return 1, a.code, a.headers or {}, "HTTP/1.1 " .. a.code
end }
local function reply(a) answers[#answers + 1] = a end
local function J(code, t, headers) reply({ code = code, body = json.encode(t), headers = headers }) end

local s = Cloud.new({ token = "TOKEN", http = http, base = "https://api.test" })

-- list: the names alone, bare ETags (the ledger compares them with what get and put answer), nothing from deeper folders
J(200, { success = true, files = json.array({ { path = "kaivo-sync/r/ab12", etag = '"e1"', size = 40 }, { path = "kaivo-sync/r/deeper/x", etag = "e2", size = 1 }, { path = "kaivo-sync/meta.json", etag = "e3", size = 9 } }) })
local list = assert(s.list("r"))
assert(#list == 1 and list[1].name == "ab12" and list[1].etag == "e1" and list[1].size == 40)
assert(calls[1].url == "https://api.test/v1/cloud/list?prefix=kaivo-sync%2Fr", calls[1].url)
assert(calls[1].headers.Authorization == "Bearer TOKEN" and calls[1].redirect == false)

reply({ code = 200, body = "\1bytes", headers = { etag = '"e1"' } })
local bytes, etag = s.get("r/ab12")
assert(bytes == "\1bytes" and etag == "e1")
assert(calls[#calls].url == "https://api.test/v1/cloud/file?path=kaivo-sync%2Fr%2Fab12")
J(404, { success = false, code = "not_found" })
assert(s.get("r/gone") == false)
reply({ code = 404, body = "404 Not Found" })   -- a server without the cloud
local none, why = s.get("meta.json")
assert(none == nil and why:find("not available", 1, true))

J(200, { success = true, etag = "e9" })
assert(s.put("r/ab12", "\1new", { ifMatch = "e1" }) == "e9")
local c = calls[#calls]
assert(c.method == "PUT" and c.headers["If-Match"] == '"e1"' and c.headers["Content-Length"] == "4" and c.body == "\1new")
J(412, { success = false })
local nothing, reason, status = s.put("r/ab12", "\1new", { ifNoneMatch = "*" })
assert(nothing == nil and status == 412 and calls[#calls].headers["If-None-Match"] == "*", reason)
J(413, {}); assert(select(3, s.put("r/big", "\1x")) == 413)
reply({ offline = true })
assert(select(2, s.list("r")):find("^The server could not be reached"), "offline, as library.lua knows it")

-- no pass: said once, and nothing more is sent in this sync
J(402, { success = false, code = "pass_required" })
local before = #calls
assert(select(3, s.put("r/a", "\1x")) == 402)
local r2, why2, st2 = s.put("r/b", "\1x")
assert(r2 == nil and st2 == 402 and why2 == Cloud.NO_PASS and #calls == before + 1)

-- without a session nothing is asked
local out = Cloud.new({ http = http, base = "https://api.test" })
assert(select(3, out.get("meta.json")) == 401 and #calls == before + 1)

-- the sign-in: no session is sent with it, and the new one is used afterwards
J(200, { success = true, otpId = "otp1" })
assert(out.requestCode("a@example.org") == "otp1")
c = calls[#calls]
assert(c.url == "https://api.test/v1/auth/request-otp" and not c.headers.Authorization and json.decode(c.body).email == "a@example.org")
J(401, { success = false, error = "Invalid OTP" })
local session, bad = out.signIn("otp1", "000000")
assert(session == nil and bad == "Invalid OTP")
J(200, { success = true, token = "NEW", record = { email = "a@example.org" } })
session = assert(out.signIn("otp1", "123456"))
assert(session.token == "NEW" and session.email == "a@example.org")
J(200, { success = true, available = true, pass = true, files = 3 })
assert(assert(out.status()).files == 3 and calls[#calls].headers.Authorization == "Bearer NEW")
J(200, { success = true, token = "NEWER" })
assert(out.renew() == "NEWER" and calls[#calls].method == "POST" and calls[#calls].headers["Content-Length"] == "0")
J(401, { success = false })
assert(out.renew() == nil)

-- when a session is renewed
local now = 1800000000
assert(Cloud.expiresAt(jwt(now + 100)) == now + 100 and Cloud.expiresAt("no token") == nil and Cloud.expiresAt(nil) == nil)
assert(Cloud.renewDue(jwt(now + 6 * 86400), nil, now))
assert(not Cloud.renewDue(jwt(now + 6 * 86400), now - 3600, now), "once a day")
assert(Cloud.renewDue(jwt(now + 6 * 86400), now - 2 * 86400, now))
assert(not Cloud.renewDue(jwt(now + 80 * 86400), nil, now), "plenty left")
assert(Cloud.renewDue(jwt(now + 86400), now + 40 * 86400, now), "a clock that jumped back")

-- several files at once: the framing keeps every byte, also line ends and zeros
local many = Cloud.new({ token = "TOKEN", http = http, base = "https://api.test" })
local function frame(list, ...)
    local head = json.encode(json.array(list))
    local n = #head
    return string.char(math.floor(n / 16777216) % 256, math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256) .. head .. table.concat({ ... })
end
local one, two = "\1\0\n\13bytes", "\1\255\0\0end"
reply({ code = 200, body = frame({ { path = "kaivo-sync/r/a", status = "ok", etag = "e1", size = #one }, { path = "kaivo-sync/r/b", status = "gone" },
    { path = "kaivo-sync/r/c", status = "ok", etag = "e3", size = #two }, { path = "kaivo-sync/r/d", status = "left" } }, one, two) })
local got = assert(many.getMany({ "r/a", "r/b", "r/c", "r/d" }))
assert(got["r/a"][1] == one and got["r/a"][2] == "e1" and got["r/b"] == false and got["r/c"][1] == two and got["r/d"] == nil)
c = calls[#calls]
assert(c.method == "POST" and c.url == "https://api.test/v1/cloud/files" and c.headers.Authorization == "Bearer TOKEN")
assert(json.decode(c.body).paths[1] == "kaivo-sync/r/a")
reply({ code = 200, body = frame({ { path = "kaivo-sync/r/a", status = "ok", etag = "e1", size = 99 } }, "short") })
assert(many.getMany({ "r/a" }) == nil, "a cut answer is not taken")
reply({ code = 404, body = "404 Not Found" })
assert(select(3, many.getMany({ "r/a" })) == 404)

-- the library asks in requests that stay small: by number and by size, a large file on its own
do
    local fsu = require("fsutil")
    local Library = require("aishlib.library")
    local files = {}
    local function file(size) files[#files + 1] = { name = string.format("%064x", #files + 1), etag = "e" .. #files, size = size } end
    for _ = 1, 60 do file(100) end
    file(Library.BATCH_BYTES + 1)
    for _ = 1, 3 do file(400 * 1024) end
    local asked, single, can = {}, 0, true
    local store = { list = function() return files end, get = function() single = single + 1; return false end,
        getMany = function(paths) if not can then return nil, "no", 404 end; asked[#asked + 1] = #paths; local out = {}; for _, p in ipairs(paths) do out[p] = false end; return out end }
    local dir = os.tmpname() .. ".d"; fsu.mkdirp(dir)
    local function pull() return assert(Library.new({ store = store, fs = fsu, dataDir = dir, outDir = dir .. "/out", labels = {} }).pull({})) end
    pull()
    assert(table.concat(asked, ",") == "50,10,2" and single == 2, table.concat(asked, ",") .. " " .. single)   -- the large one and the third big one alone
    asked, single, can = {}, 0, false
    pull()
    assert(#asked == 0 and single == #files, "an older server is asked file by file: " .. single)
    os.execute("rm -rf '" .. dir .. "'")
end

-- never over plain http, except to this machine
assert(not pcall(Cloud.new, { http = http, base = "http://api.test" }))
assert(pcall(Cloud.new, { http = http, base = "http://127.0.0.1:1" }))
assert(not pcall(Cloud.new, { http = http, base = "http://127.0.0.1.evil.test" }))
assert(not pcall(Cloud.new, { http = http, base = "http://127.0.0.1:80@evil.test" }))

local code = assert(Code.parse("aish-library://v1?k=cloud&r=aish-sync&w=orbit-lemon-tunnel-paper-river-cloud"))
assert(code.kind == "cloud" and code.root == "aish-sync" and code.password == "" and code.words == "orbit-lemon-tunnel-paper-river-cloud")
assert(Code.parse("aish-library://v1?k=ftp&r=x") == nil)
-- the folder of a library made now; a code without one can only be an old one
assert(Code.ROOT == "kaivo-sync" and Cloud.ROOT == Code.ROOT and Code.parse("aish-library://v1?k=webdav&u=https%3A%2F%2Fd.test").root == "aish-sync")
package.loaded["ltn12"] = had
