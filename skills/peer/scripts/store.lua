local dir = ...
local S = {}
local max = 1048576
local function files(op, id, tag, data, deadline, remove)
    local command =
        { "/usr/bin/perl", dir .. "files.pl", op, id or "", tag or "", tostring(deadline or 0), remove or "" }
    local r, err = rex.exec(
        command,
        {
            stdin = data or "",
            timeout = 15,
            clear_env = true,
            env = { TMPDIR = os.getenv("TMPDIR"), XDG_RUNTIME_DIR = os.getenv("XDG_RUNTIME_DIR") },
        }
    )
    assert(r, err)
    assert(r.ok, r.stderr ~= "" and r.stderr or "File operation failed")
    return r.stdout
end

function S.encode(value) return assert(rex.json.encode(value)) end
function S.digest(raw) return files("digest", nil, nil, raw) end
function S.id()
    local f = assert(io.open("/dev/urandom", "rb"))
    local bytes = f:read(16)
    f:close()
    assert(bytes and #bytes == 16, "Random source unavailable")
    return (bytes:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end
function S.valid(id)
    assert(type(id) == "string" and #id == 32 and id:match("^[0-9a-f]+$"), "Invalid exchange ID")
    return id
end

function S.live(s) return s.state ~= "closed" and s.state ~= "halted" end
function S.message(s)
    if not s.message then return nil, false end
    assert(S.digest(s.message) == s.digest, "Message digest mismatch")
    local m = assert(rex.json.decode(s.message))
    assert(
        m.id == s.id and (m.from == "A" or m.from == "B") and (m.seq == s.seq or m.seq == s.seq + 1),
        "Corrupt message"
    )
    local pending = m.seq == s.seq + 1
    assert(not pending or S.live(s) and m.from == s.turn, "Unexpected pending message")
    return m, pending
end

function S.halt(s, reason, now, pending)
    assert(S.live(s), "Exchange already ended")
    if pending then
        if s.checkpoint then s.checkpoint.unconfirmed = pending.hoff or pending.body and pending.body.hoff end
        s.message, s.digest = nil, nil
    end
    s.state, s.reason, s.ended_at, s.turn = "halted", reason, now, nil
end

local function load_record(tag, raw)
    local s = assert(rex.json.decode(raw))
    assert(s.version == 1 and S.valid(s.id) == tag:sub(1, 32), "Unsupported or mismatched exchange")
    assert(
        type(s.deadline) == "number"
            and type(s.state) == "string"
            and s.a
            and (s.launch or (s.contract and s.b and type(s.seq) == "number")),
        "Corrupt exchange"
    )
    assert((s.message == nil) == (s.digest == nil), "Missing message or digest")
    if S.live(s) then
        assert(
            s.state == "starting" and s.launch or s.message and (s.turn == "A" or s.turn == "B"),
            "Incomplete live exchange"
        )
    else
        assert(type(s.ended_at) == "number" and not s.turn, "Invalid closure")
    end
    if S.live(s) and os.time() >= s.deadline then
        local m, pending = S.message(s)
        S.halt(s, "expired", s.deadline, pending and m)
        return s, true
    end
    return s, false
end

function S.read(id, write)
    local raw = files("read", S.valid(id))
    local tag, data = raw:match("^([%x:]+) (.-)\n$")
    assert(tag and tag:sub(1, 32) == id, "Missing record")
    local s, expired = load_record(tag, data)
    if expired and write then
        files("replace", id, tag, S.encode(s))
        error("Exchange expired")
    end
    return s, tag
end

function S.scan(clean)
    local entries, tags, drop = {}, {}, {}
    for initial, raw in files("scan"):gmatch("([%x:]+) ([^\n]+)\n") do
        local tag = initial
        local s, expired = load_record(tag, raw)
        if clean and expired then
            local value = S.encode(s)
            files("replace", s.id, tag, value)
            tag = s.id .. ":" .. S.digest(value)
        end
        tags[#tags + 1] = tag
        local ttl = s.state == "closed" and s.contract.timeout or 86400
        if clean and not S.live(s) and os.time() >= s.ended_at + ttl then
            S.message(s)
            drop[#drop + 1] = s.id
        else
            entries[#entries + 1] = s
        end
    end
    return entries, table.concat(tags, ","), table.concat(drop, ",")
end

function S.fit(s)
    local raw = S.encode(s)
    -- Space for the terminal timestamp, reason and removal of a pending message.
    local limit = S.live(s) and max - 128 or max
    assert(#raw <= limit, "Record is " .. #raw .. " bytes. Limit " .. limit .. ". Shorten the update.")
    return raw
end

function S.admit(s, tags, drop, deadline) files("admit", s.id, tags, S.fit(s), deadline or s.deadline, drop) end
function S.bind(s, tags, deadline) files("bind", s.id, tags, S.fit(s), deadline) end
function S.commit(s, tag, deadline) files("replace", s.id, tag, S.fit(s), deadline) end
return S
