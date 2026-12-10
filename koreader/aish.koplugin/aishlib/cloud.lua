--[[--
Kaivou Cloud: the encrypted sync place byPhil keeps for accounts with the Support Pass.

The same store as webdav.lua (list, get, put; paths relative to the place's folder), over byPhil's API with the
account's session, like plugin/src/modules/syncCloud.js. And the sign-in that gives the reader a session of its own:
a code sent by e-mail, the same one the extension and the app use. The session is renewed while the reader is in use.

The token is a login to the account: it goes to byPhil's address only, never into a log or a message.

@module aishlib.cloud
]]
local json = require("aishlib.json")

local M = {}
M.API = "https://api.byphil.eu"
M.ROOT = require("aishlib.code").ROOT   -- the folder the extension and the app use in the cloud
M.RENEW_WITHIN = 30 * 86400       -- renewed when less than this is left …
M.RENEW_EVERY = 86400             -- … at most this often
M.USER_AGENT = "Kaivou KOReader"
M.ANSWER_MAX = 6 * 1024 * 1024    -- of several files at once; the reader asks for about 1 MB

M.SIGN_IN = "The Kaivou sign-in on this reader has ended. Sign in again: Kaivou library → Connect with Kaivou Cloud."
M.NO_PASS = "Kaivou Cloud needs the Support Pass. What is stored stays readable for a while."

local function encode(s) return (tostring(s):gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end)) end
local function bare(etag) return (tostring(etag or ""):gsub("^W/", ""):gsub('"', "")) end
local function segs(p)
    local out = {}
    for s in tostring(p or ""):gmatch("[^/]+") do out[#out + 1] = s end
    return out
end

--- A server's answer as a sentence. "The server could not be reached…" is what library.lua knows as being offline.
local function failure(code, said)
    if code == 401 then return M.SIGN_IN end
    if code == 402 then return M.NO_PASS end
    if code == 412 then return "changed on the server" end
    if code == 413 then return "This file is too large for Kaivou Cloud." end
    if code == 415 then return "Kaivou Cloud takes encrypted files only." end
    if code == 429 then return "Too many requests to Kaivou Cloud. Please wait a bit." end
    if code == 503 or code == 404 then return "Kaivou Cloud is not available yet." end
    if code == 507 then return "Your cloud storage is full." end
    return "Kaivou Cloud answered " .. tostring(code) .. (said and (": " .. tostring(said):sub(1, 120)) or "")
end
-- answers that the next request would get too: the rest of this sync is not asked for
local FINAL = { [401] = true, [402] = true, [429] = true, [507] = true }

--- When a session ends (seconds since 1970), or nil when the token does not say.
function M.expiresAt(token)
    local middle = tostring(token or ""):match("^[^%.]+%.([^%.]+)%.")
    if not middle then return nil end
    middle = middle:gsub("-", "+"):gsub("_", "/")
    middle = middle .. string.rep("=", (4 - #middle % 4) % 4)
    local ok, claims = pcall(function() return json.decode(require("aishlib.crypto").fromB64(middle)) end)
    return ok and type(claims) == "table" and tonumber(claims.exp) or nil
end

--- Whether the session should be renewed now. `last` = when it last was; a reader's clock may jump, so both ways count.
function M.renewDue(token, last, now)
    local exp = M.expiresAt(token)
    if not exp then return false end
    now = now or os.time()
    if last and math.abs(now - last) < M.RENEW_EVERY then return false end
    return exp - now < M.RENEW_WITHIN
end

--[[--
cfg = { token, root, http = socket.http-like module, base (tests only), beforeRequest, afterRequest }
]]
function M.new(cfg)
    cfg = cfg or {}
    local self = {}
    local http = cfg.http or require("socket.http")
    local base = tostring(cfg.base or M.API):gsub("/+$", "")
    -- the token and the e-mail code travel encrypted; plain http is for a test server on this machine
    local here = base:match("^http://([^/]+)")
    here = here and here:gsub(":%d+$", "")
    assert(base:match("^https://") or here == "127.0.0.1" or here == "localhost", "Kaivou Cloud needs https")
    local root = segs(cfg.root or M.ROOT)
    local token = cfg.token
    local ended   -- { reason, status } once an answer says that nothing more will work

    local function full(path)
        local out = {}
        for _, s in ipairs(root) do out[#out + 1] = s end
        for _, s in ipairs(segs(path)) do out[#out + 1] = s end
        return table.concat(out, "/")
    end

    --- → status, body, headers; or nil, reason
    local function request(method, path, opts)
        opts = opts or {}
        local sink, size = {}, 0
        local limited = function(chunk)
            if chunk then
                size = size + #chunk
                if size > (opts.maxBytes or 5 * 1024 * 1024) then return nil, "too large" end
                sink[#sink + 1] = chunk
            end
            return 1
        end
        local headers = { ["User-Agent"] = M.USER_AGENT }
        for k, v in pairs(opts.headers or {}) do headers[k] = v end
        if token and not opts.anonymous then headers["Authorization"] = "Bearer " .. token end
        if opts.body or method == "POST" then headers["Content-Length"] = tostring(#(opts.body or "")) end
        if cfg.beforeRequest then cfg.beforeRequest(method) end
        local ok, one, code, resHeaders, status = pcall(http.request, {
            url = base .. path, method = method, headers = headers,
            source = opts.body and require("ltn12").source.string(opts.body) or nil,
            sink = limited, redirect = false,
        })
        if cfg.afterRequest then cfg.afterRequest(method) end
        if not ok then return nil, tostring(one) end
        if one == nil or type(code) ~= "number" then return nil, "The server could not be reached: " .. tostring(status or code or "no response") end
        return code, table.concat(sink), resHeaders
    end

    --- A request of the library: with the session, and not repeated once the server said no for good.
    local function call(method, path, opts)
        if not token or token == "" then return nil, M.SIGN_IN, 401 end
        if ended then return nil, ended.reason, ended.status end
        local code, text, h = request(method, path, opts)
        if not code then return nil, text end
        if code >= 200 and code < 300 then return code, text, h end
        -- 404 is an answer of its own for a file; everything else is a failure
        if code == 404 then return code, text, h end
        local reason = failure(code)
        if FINAL[code] then ended = { reason = reason, status = code } end
        return nil, reason, code
    end

    local function answer(text)
        local ok, v = pcall(json.decode, text or "")
        return ok and type(v) == "table" and v or nil
    end

    --- Files directly in `prefix` → { { name, etag, size } }, or nil, reason.
    function self.list(prefix)
        local dir = full(prefix)
        local code, text, status = call("GET", "/v1/cloud/list?prefix=" .. encode(dir), { maxBytes = 30 * 1024 * 1024 })
        if not code then return nil, text, status end
        local r = code == 200 and answer(text)
        if not r or type(r.files) ~= "table" then return nil, failure(code), code end
        local out = {}
        for _, f in ipairs(r.files) do
            local path = type(f) == "table" and tostring(f.path or "")
            local name = path and path:sub(1, #dir + 1) == dir .. "/" and path:sub(#dir + 2)
            if name and name ~= "" and not name:find("/", 1, true) then
                out[#out + 1] = { name = name, etag = bare(f.etag), size = tonumber(f.size) or 0 }
            end
        end
        return out
    end

    --- A file's bytes and ETag, false when it does not exist, or nil, reason.
    function self.get(path, maxBytes)
        local code, text, h = call("GET", "/v1/cloud/file?path=" .. encode(full(path)), { maxBytes = maxBytes or 20 * 1024 * 1024 })
        if code == 200 then return text, bare(h and (h.etag or h.ETag)) end
        if code == 404 then
            local r = answer(text)
            if r and r.code == "not_found" then return false end   -- a server without the cloud answers 404 differently
            return nil, failure(404), 404
        end
        return nil, text, h
    end

    --[[--
    Several files in one request → { [path] = { bytes, etag }, or false when it is not there }; a file the answer left
    out is not in the table. Or nil, reason, status (404: a server that cannot do this yet).
    The answer: 4 bytes (length of the list, big-endian), the list as JSON, then the bytes of every file, in its order.
    ]]
    function self.getMany(paths)
        local asked, back = json.array(), {}
        for i, p in ipairs(paths) do local f = full(p); asked[i] = f; back[f] = p end
        local code, text, status = call("POST", "/v1/cloud/files", { body = json.encode(json.object({ paths = asked })),
            headers = { ["Content-Type"] = "application/json" }, maxBytes = M.ANSWER_MAX })
        if not code then return nil, text, status end
        if code ~= 200 then return nil, failure(code), code end
        local a, b, c, d = text:byte(1, 4)
        local length = d and a * 16777216 + b * 65536 + c * 256 + d
        local list = length and answer(text:sub(5, 4 + length))
        if not list then return nil, "Kaivou Cloud sent an answer that cannot be read.", code end
        local out, at = {}, 5 + length
        for _, f in ipairs(list) do
            local path = type(f) == "table" and back[f.path]
            if type(f) == "table" and f.status == "ok" then
                local size = tonumber(f.size) or -1
                local bytes = size >= 0 and text:sub(at, at + size - 1)
                if not bytes or #bytes ~= size then return nil, "Kaivou Cloud sent an answer that was cut off.", code end
                at = at + size
                if path then out[path] = { bytes, bare(f.etag) } end
            elseif path and f.status == "gone" then out[path] = false end
        end
        return out
    end

    --- As webdav.lua: opts.ifMatch = ETag, or opts.ifNoneMatch = "*". → etag, or nil, reason, status.
    function self.put(path, body, opts)
        opts = opts or {}
        local headers = { ["Content-Type"] = "application/octet-stream" }
        if opts.ifMatch and opts.ifMatch ~= "" then headers["If-Match"] = '"' .. opts.ifMatch .. '"' end
        if opts.ifNoneMatch then headers["If-None-Match"] = opts.ifNoneMatch end
        local code, text, status = call("PUT", "/v1/cloud/file?path=" .. encode(full(path)), { body = body, headers = headers })
        if not code then return nil, text, status end
        local r = code == 200 and answer(text)
        if not r then return nil, failure(code), code end
        return bare(r.etag)
    end

    --- → { available, pass, files, … }, or nil, reason, status.
    function self.status()
        local code, text, status = call("GET", "/v1/cloud")
        if not code then return nil, text, status end
        if code == 404 then return { available = false } end
        local r = answer(text)
        if not r then return nil, failure(code), code end
        return r
    end

    -- ── the sign-in ──────────────────────────────────────────────────────────
    local function post(path, body)
        local code, text = request("POST", path, { anonymous = true, body = json.encode(body), headers = { ["Content-Type"] = "application/json" } })
        if not code then return nil, text end
        local r = answer(text)
        if code == 200 and r and r.success then return r end
        local said = r and type(r.error) == "string" and r.error
        if code == 429 then return nil, said or failure(429), 429 end
        return nil, said or ("Kaivou answered " .. code), code
    end

    --- Sends a code to the address. → otpId, or nil, reason.
    function self.requestCode(email)
        local r, reason, status = post("/v1/auth/request-otp", { email = email })
        if not r or type(r.otpId) ~= "string" then return nil, reason or "No code was sent.", status end
        return r.otpId
    end

    --- The code from the mail → { token, email }, or nil, reason.
    function self.signIn(otpId, code)
        local r, reason, status = post("/v1/auth/verify-otp", { otpId = otpId, code = code })
        if not r or type(r.token) ~= "string" then return nil, reason or "The sign-in did not work.", status end
        token, ended = r.token, nil
        return { token = r.token, email = type(r.record) == "table" and json.val(r.record.email) or nil }
    end

    --- Swaps a session that is still valid for a fresh one. → token, or nil, reason, status.
    function self.renew()
        if not token or token == "" then return nil, M.SIGN_IN, 401 end
        local code, text = request("POST", "/v1/auth/refresh", { body = "", headers = {} })
        if not code then return nil, text end
        local r = answer(text)
        if code == 200 and r and r.success and type(r.token) == "string" then token, ended = r.token, nil; return r.token end
        return nil, failure(code), code
    end

    return self
end

return M
