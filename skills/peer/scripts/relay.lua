-- rex do -b "$REX_BLOCK" /path/to/peer/scripts/relay.lua --args -
local dir = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*[/])") or "./"
local function module(name) return assert(loadfile(dir .. name .. ".lua"))(dir) end
local P, S, R = module("protocol"), module("store"), module("terminal")
local a = rex.args
local op = a.op or "select"
local fields = {
    select = "agent block",
    start = "agent block choice mode scope permissions fix rounds timeout targets question roles decider result criteria replies",
    status = "id wait",
    receive = "id seq",
    send = "id seq checkpoint type body hoff",
    halt = "id reason",
    checkpoint = "id seq checkpoint work action target verify outcome",
}
local accepted = " " .. assert(fields[op], "Unknown operation") .. " "
for key in pairs(a) do
    assert(key == "op" or accepted:find(" " .. key .. " ", 1, true), "Unexpected field: " .. key)
end

local me = R.self()
local function view(s, who)
    local m, pending = S.message(s)
    local v = {
        participants = { A = s.a, B = s.b },
        id = s.id,
        seq = s.seq,
        actor = who,
        state = s.state,
        turn = s.turn,
        round = s.round,
        deadline = s.deadline,
        ended_at = s.ended_at,
        reason = s.reason,
        checkpoint = s.checkpoint,
        contract = s.contract,
        hoff = s.hoff,
        review = s.review,
        handoff = s.handoff,
    }
    if s.contract then
        v.roles = P.roles(s)
        v.rounds_left = s.contract.rounds - (s.round or 0)
    end
    if s.state == "check_context" and s.round == s.contract.rounds then v.correction_allowed = false end
    if pending then
        v.pending = { seq = m.seq, recipient = P.other(m.from) }
        if who ~= m.from then v.next = { op = "receive", id = s.id, seq = m.seq } end
    elseif m and who ~= m.from then
        v.message = m
    end
    v.allowed = pending and {} or P.allowed(s)
    if s.turn == who and not pending then
        v.next = { op = "send", id = s.id, seq = s.seq, checkpoint = s.checkpoint and s.checkpoint.number }
    end
    return v
end

local function status()
    local id = a.id
    if not id then
        local matches = {}
        for _, s in ipairs(S.scan()) do
            if pcall(R.actor, s, me) then matches[#matches + 1] = { id = s.id, state = s.state } end
        end
        if #matches ~= 1 then return { matches = matches } end
        id = matches[1].id
    end
    local wait = a.wait or 0
    assert(type(wait) == "number" and wait >= 0 and wait <= 600, "wait must be 0..600 seconds")
    local finish = os.time() + wait
    repeat
        local s = S.read(id)
        local v = view(s, R.actor(s, me))
        if v.next or not S.live(s) or os.time() >= finish then return v end
        rex.sleep(0.5)
    until false
end

local function publish(s, who, kind, body, summary, save)
    local m = { id = s.id, seq = s.seq + 1, from = who, type = kind, body = body, hoff = summary }
    if s.state == "check_context" and kind == "REPLY" and body and body.takeover == true then
        local previous = S.message(s)
        s.handoff.hoff = assert(previous.body.hoff, "Missing transfer context")
    end
    local now = os.time()
    s.message = S.encode(m)
    s.digest = S.digest(s.message)
    s.deadline = now + s.contract.timeout
    S.fit(P.transition(s, m, now))
    save(s)
    -- Publication is final, even when the subsequent terminal operation fails.
    local function pending()
        local current = S.read(s.id)
        return S.live(current) and s.seq == current.seq and s.digest == current.digest
    end
    local ok, notice, manual = pcall(R.notify, s, m, pending)
    local out =
        { id = s.id, seq = m.seq, published = true, notice = ok and notice or "uncertain", manual = manual }
    if not ok then out.error = tostring(notice) end
    local read, current, tag = pcall(S.read, s.id)
    if read then
        out.received = current.seq >= m.seq
        if not ok and S.live(current) and not out.received and not pcall(R.bound, current) then
            S.halt(current, "binding", os.time(), m)
            local success = pcall(S.commit, current, tag)
            if success then out.notice = "halted" end
        end
        out.state = current.state
    end
    return out
end

local function start()
    if a.targets then
        for _, t in ipairs(a.targets) do
            if t.revision == "HEAD" then
                local r = assert(rex.exec({ "git", "rev-parse", "--verify", "HEAD^{commit}" }, { cwd = me.cwd }))
                assert(r.ok, "Cannot resolve HEAD")
                t.revision = r.stdout:match("^(%x+)")
            end
        end
    end
    local c = P.contract(a)
    local deadline = os.time() + c.timeout
    local records, tags, drop, selected, b
    repeat
        records, tags, drop = S.scan(true)
        selected, b = R.select(me, a, records)
        if selected.result ~= "starting" then break end
        rex.sleep(0.5)
    until os.time() >= deadline
    if selected.result ~= "missing" and selected.result ~= "match" then return selected end
    local s = { id = S.id(), version = 1, a = me, deadline = deadline }
    local tag
    if selected.result == "missing" then
        s.launch, s.state = a.agent:lower(), "starting"
        S.admit(s, tags, drop)
        -- A client can appear between the scan and admission. Never launch over it.
        local observed = R.select(me, a, records)
        if observed.result ~= "missing" then
            local reserved, old = S.read(s.id, true)
            assert(reserved.state == "starting", "Reservation ended")
            S.halt(reserved, "selection_changed", os.time())
            S.commit(reserved, old, deadline)
            return observed
        end
        local ok, launched = pcall(R.launch, s, function() return S.read(s.id) end)
        s, tag = S.read(s.id, true)
        assert(s.state == "starting", "Reservation ended")
        if not ok then
            if tostring(launched):find("Launch command unavailable", 1, true) then
                S.halt(s, "unavailable", os.time())
                S.commit(s, tag, deadline)
            end
            error("Launch " .. s.id .. ": " .. tostring(launched))
        end
        b = launched
        records, tags = S.scan(false)
        assert(("," .. tags .. ","):find("," .. tag .. ",", 1, true), "Reservation changed. Check status.")
        for _, live in ipairs(records) do
            if live.id ~= s.id and S.live(live) then
                assert(
                    live.a.block_id ~= b.block_id and (not live.b or live.b.block_id ~= b.block_id),
                    "New client already paired"
                )
            end
        end
        s.launch = nil
    end
    b.eligible, b.state = nil, nil
    s.b, s.contract, s.seq, s.state, s.turn = b, c, 0, "bound", "A"
    R.bound(s)
    return publish(s, "A", "HELLO", nil, nil, function(current)
        if tag then
            S.bind(current, tags, deadline)
        else
            S.admit(current, tags, drop, deadline)
        end
    end)
end

if op == "select" then
    local result = R.select(me, a, S.scan())
    return result
end
if op == "start" then return start() end
if op == "status" then return status() end

local s, tag = S.read(a.id, true)
local who = R.actor(s, me)
local m, pending = S.message(s)
local deadline = s.deadline
if op == "receive" and m and a.seq == s.seq and not pending and m.from ~= who then
    return { id = s.id, seq = s.seq, duplicate = true }
end
assert(S.live(s), "Exchange ended")
if op == "halt" then
    local reason = P.text(a.reason, "halt reason code")
    assert(#reason <= 32 and reason:match("^[a-z_]+$"), "Use a short reason code")
    S.halt(s, reason, os.time(), pending and m)
    S.commit(s, tag, deadline)
    return view(s, who)
end
assert(s.contract and s.turn, "Pairing incomplete")
if not pcall(R.bound, s) then
    S.halt(s, "binding", os.time(), pending and m)
    S.commit(s, tag, deadline)
    error("Participant changed. Exchange halted.")
end
if op == "receive" then
    assert(pending and a.seq == m.seq and m.from ~= who, "Expected a pending message for this block and sequence")
    if m.type == "HELLO" then
        local c = assert(rex.json.decode(S.encode(s.contract)))
        c.mode = c.mode .. c.sign
        assert(S.encode(P.contract(c)) == S.encode(s.contract), "Invalid contract")
    end
    s = P.transition(s, m, os.time())
    S.commit(s, tag, deadline)
    return view(s, who)
end
assert(not pending and s.turn == who and a.seq == s.seq, "Pending delivery, wrong turn or stale sequence")
local number = s.checkpoint and s.checkpoint.number
assert(a.checkpoint == number, "Stale checkpoint. Read status.")
if op == "checkpoint" then
    assert(s.round, "No working turn")
    if number then P.text(a.outcome, "previous outcome and evidence") end
    s.checkpoint = { actor = who, seq = s.seq, number = (number or 0) + 1, outcome = a.outcome }
    for _, field in ipairs({ "work", "action", "target", "verify" }) do
        s.checkpoint[field] = P.text(a[field], field)
    end
    S.commit(s, tag, deadline)
    return view(s, who)
end
return publish(s, who, a.type, a.body, a.hoff, function(current) S.commit(current, tag, deadline) end)
