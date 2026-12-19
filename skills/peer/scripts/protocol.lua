-- Shared transition rules for publication and receipt. No I/O.
local P = {}
local function text(v, name)
    assert(type(v) == "string" and v:find("%S"), "Missing " .. name)
    return v
end
local function count(n, name)
    assert(type(n) == "number" and n >= 1 and n <= 2147483647 and n == math.floor(n), "Invalid " .. name)
    return n
end
local function other(who) return who == "A" and "B" or "A" end
local function copy(t) return assert(rex.json.decode(assert(rex.json.encode(t)))) end
local function hoff(value)
    local sections, current = {}
    for line in (text(value, "HOFF") .. "\n"):gmatch("([^\n]*)\n") do
        local h = line:match("^##%s+(.-%S)%s*$")
        if h then
            assert((h == "Context" or h == "Next" or h == "Watch") and sections[h] == nil, "Invalid HOFF heading")
            current, sections[h] = h, false
        elseif current and line:find("%S") then
            sections[current] = true
        end
    end
    assert(
        sections.Context and sections.Next and sections.Watch ~= false,
        "HOFF needs nonempty ## Context and ## Next"
    )
    return value
end

local modes = {
    review = { ["+"] = "assess", ["-"] = "request_review", ["="] = "assess" },
    consult = { ["+"] = "ask", ["-"] = "advise" },
    discuss = { ["="] = "propose" },
    handoff = { ["+"] = "provide_context", ["-"] = "request_handoff" },
    custom = { [""] = "custom" },
}

local function revision(v)
    assert(
        type(v) == "string" and (#v == 40 or #v == 64) and v:match("^[0-9a-f]+$"),
        "Use a full commit ID or snapshot digest"
    )
    return v
end

function P.contract(a)
    local mode, sign = text(a.mode, "mode"):match("^(%a+)([+=%-]?)$")
    assert(modes[mode], "Unsupported mode")
    if sign == "" and mode ~= "custom" then sign = mode == "discuss" and "=" or "+" end
    assert(modes[mode][sign], "Unsupported role for " .. mode)
    local c = {
        mode = mode,
        sign = sign,
        scope = text(a.scope, "scope"),
        permissions = text(a.permissions or "Read and discuss only", "permissions"),
        rounds = count(a.rounds or 5, "rounds"),
        timeout = count(a.timeout or 600, "timeout"),
    }
    assert(a.fix == nil or (mode == "review" and type(a.fix) == "boolean"), "Invalid fix permission")
    if mode == "review" then
        assert(not a.fix or a.permissions, "State the user's permission to fix")
        c.fix = a.fix == true
        local n = sign == "=" and 2 or 1
        assert(type(a.targets) == "table" and #a.targets == n, "Expected " .. n .. " review target(s)")
        c.targets = {}
        for i, t in ipairs(a.targets) do
            c.targets[i] = { target = text(t.target, "target"), revision = revision(t.revision) }
        end
        if n == 2 then assert(c.targets[1].target ~= c.targets[2].target, "Name distinct targets") end
    elseif mode == "consult" then
        c.question = text(a.question, "question")
    elseif mode == "custom" then
        c.roles = { A = text(a.roles and a.roles.A, "role A"), B = text(a.roles and a.roles.B, "role B") }
        c.result, c.criteria = text(a.result, "result"), text(a.criteria, "criteria")
        c.replies = count(a.replies or 2, "replies")
        c.decider = c.rounds % 2 == 1 and c.replies % 2 == 1 and "B" or "A"
        assert(
            a.decider == c.decider,
            "Final turn belongs to " .. c.decider .. ". Resolve decision authority before inviting."
        )
    end
    return c
end

local function roles(s)
    local c = s.contract
    if c.roles then return c.roles end
    if c.mode == "discuss" then return { A = "equal", B = "equal" } end
    local first = c.sign == "-" and "B" or "A"
    local pair = {
        review = { "reviewer", "implementer" },
        consult = { "requester", "adviser" },
        handoff = { "outgoing", "successor" },
    }
    if s.review and s.review.index == 2 then first = "B" end
    return { [first] = pair[c.mode][1], [other(first)] = pair[c.mode][2] }
end

local function start(s)
    local c = s.contract
    s.state, s.round = modes[c.mode][c.sign], 1
    if c.mode == "review" then
        s.review = { index = 1, targets = copy(c.targets), findings = {} }
    elseif c.mode == "handoff" then
        s.handoff = { owner = c.sign == "-" and "B" or "A" }
    end
    s.hoff = "## Context\n" .. c.scope .. "\n\n## Next\n" .. s.state
end

local function swap(s)
    return s.review
        and s.review.index == 1
        and s.contract.sign == "="
        and (s.state == "passed" or s.state == "findings_received")
end
local actions = {
    bound = { "HELLO" },
    invited = { "ACCEPT", "DECLINE" },
    request_review = { "REVIEW" },
    assess = { "FINDINGS", "PASS" },
    ask = { "REPLY" },
    advise = { "REPLY" },
    propose = { "REPLY" },
    consider = { "REPLY" },
    request_handoff = { "REPLY" },
    provide_context = { "REPLY" },
    check_context = { "REPLY" },
}

local function custom_boundary(s) return s.seq > 2 and (s.seq - 2) % s.contract.replies == 0 end

function P.allowed(s)
    if not s.turn then return {} end
    local result = {}
    local function add(action) result[#result + 1] = action end
    for _, action in ipairs(actions[s.state] or {}) do
        add(action)
    end
    if not s.round then return result end
    local more = s.round < s.contract.rounds
    if s.state == "findings_received" and more then
        add("REPLY")
        if s.contract.fix then add("VERIFY") end
    end
    if swap(s) then
        add("FINDINGS")
        add("PASS")
    end
    if (s.state == "decide" or s.state == "reconsider") and more then add("REPLY") end
    if s.state == "custom" and (more or not custom_boundary(s)) then add("REPLY") end
    add("STOP")
    return result
end

local function assessment(s, m)
    local r, b = s.review, m.body
    if swap(s) and (m.type == "FINDINGS" or m.type == "PASS") then
        r.index, s.round = 2, 1
    end
    local t = r.targets[r.index]
    assert(b.target == t.target, "Wrong review target")
    local fix = m.type == "VERIFY"
    if fix then
        assert(s.contract.fix and revision(b.revision) ~= t.revision, "Expected an authorized new revision")
        t.revision = b.revision
        text(b.tests, "test results")
    else
        assert(b.revision == t.revision, "Wrong revision")
        text(b.coverage, "coverage")
        text(b.limits, "limits")
    end
    local seen = {}
    for _, change in ipairs(b.findings or {}) do
        local id = text(change.id, "finding ID")
        local state = change.state
        local f = r.findings[id]
        assert(not seen[id], "Duplicate finding ID")
        seen[id] = true
        if not f then
            assert(m.type == "FINDINGS" and state == "open", "New findings must open in FINDINGS")
            f = { target = t.target, history = {} }
            for _, key in ipairs({ "severity", "location", "impact", "criterion" }) do
                f[key] = text(change[key], key)
            end
            r.findings[id] = f
        else
            assert(f.target == t.target, "Finding belongs to the other target")
            if fix then
                assert(
                    state == "fixed" and (f.state == "open" or f.state == "reopened"),
                    "Implementer can only report fixes"
                )
            elseif state == "verified" or state == "reopened" then
                assert(f.state == "fixed" or f.state == "verified", "Expected a reported fix")
            else
                assert(state == "dismissed" or state == "deferred", "Invalid reviewer change")
            end
        end
        f.state, f.revision = state, t.revision
        f.history[#f.history + 1] = {
            round = s.round,
            revision = t.revision,
            actor = m.from,
            state = state,
            evidence = text(change.evidence, "finding evidence or reason"),
        }
    end
    if fix then
        assert(next(seen), "Name the fixed findings")
        s.state, s.round = "assess", s.round + 1
        return
    end
    local unresolved = false
    for id, f in pairs(r.findings) do
        if
            f.target == t.target
            and f.state ~= "dismissed"
            and not (f.state == "verified" and f.revision == t.revision)
        then
            assert(m.type ~= "PASS", "Unresolved or stale finding " .. id)
            unresolved = true
        end
    end
    if m.type == "PASS" then
        text(b.tests, "current check results")
    else
        assert(unresolved, "FINDINGS needs an unresolved finding")
    end
    t.outcome = { type = m.type, revision = t.revision, coverage = b.coverage, limits = b.limits, tests = b.tests }
    s.state = m.type == "PASS" and "passed" or "findings_received"
end

local function reply(s, b)
    local st = s.state
    if st == "provide_context" then
        hoff(b.hoff)
        s.state = "check_context"
    elseif st == "check_context" then
        assert(type(b.takeover) == "boolean", "Set takeover")
        if b.takeover then
            s.handoff.next = text(b.next, "first action")
            s.state = "confirm_transfer"
        else
            text(b.text, "correction request")
            s.state, s.round = "provide_context", s.round + 1
        end
    else
        text(b.text, "reply")
        local next_state = {
            findings_received = "assess",
            ask = "advise",
            advise = "decide",
            decide = "advise",
            propose = "consider",
            consider = "reconsider",
            reconsider = "consider",
            request_handoff = "provide_context",
            custom = "custom",
        }
        if
            st == "findings_received"
            or st == "decide"
            or st == "reconsider"
            or st == "custom" and custom_boundary(s)
        then
            s.round = s.round + 1
        end
        if st == "findings_received" then
            local t = s.review.targets[s.review.index]
            assert(b.revision == t.revision and b.target == t.target, "Dispute needs current target and revision")
        end
        s.state = assert(next_state[st])
    end
end

local function finish(s, m)
    local b = m.body
    assert(type(b.complete) == "boolean", "Set complete")
    text(b.text, "outcome or reason")
    text(b.evidence, "evidence")
    text(b.remaining, "remaining work or None")
    if b.complete then
        local st = s.state
        local ok = (st == "passed" or st == "findings_received") and not swap(s)
            or st == "decide"
            or st == "consider"
            or st == "reconsider"
            or st == "custom" and s.contract.decider == m.from
            or st == "confirm_transfer"
        assert(ok, "Cannot claim completion here")
        if st == "confirm_transfer" then
            assert(s.handoff.owner == m.from and s.handoff.hoff and s.handoff.next, "Transfer not ready")
            s.handoff.owner = other(m.from)
        end
    end
    s.state = "closed"
end

function P.transition(old, m, now)
    assert(m.id == old.id and m.seq == old.seq + 1 and m.from == old.turn, "Wrong exchange, sequence or turn")
    local allowed = false
    for _, v in ipairs(P.allowed(old)) do
        if m.type == v then allowed = true end
    end
    assert(allowed, "Illegal action for " .. old.state)
    local s, b = copy(old), m.body or {}
    assert(type(b) == "table", "Expected a body object")
    assert(b.state == nil and b.turn == nil and b.contract == nil, "Only the relay changes state")
    if s.round then
        assert(
            not b.hoff or s.state == "provide_context" and m.type == "REPLY" and not m.hoff,
            "Unexpected handoff"
        )
        s.hoff = hoff(b.hoff or m.hoff)
    else
        assert(not m.hoff and not b.hoff, "Unexpected HOFF")
    end
    if m.type == "HELLO" then
        s.state = "invited"
    elseif m.type == "ACCEPT" then
        start(s)
    elseif m.type == "DECLINE" then
        text(b.text, "decline reason")
        s.state = "closed"
    elseif m.type == "STOP" then
        finish(s, m)
    elseif m.type == "REVIEW" then
        text(b.text, "review request")
        s.state = "assess"
    elseif m.type == "REPLY" then
        reply(s, b)
    else
        assessment(s, m)
    end
    assert(not s.round or s.round <= s.contract.rounds, "Round limit reached")
    if s.state == "closed" then
        s.ended_at, s.turn = now, nil
    else
        s.turn = other(m.from)
    end
    s.seq, s.checkpoint = m.seq, nil
    return s
end

P.roles, P.text, P.other = roles, text, other
return P
