-- From the repository root, run rex do tests/relay.lua.
-- Substitute only Rex terminal observations. Exercise real JSON, lock and file operations.
local real, getenv = rex, os.getenv
local tmp = assert(rex.exec({ "/usr/bin/mktemp", "-d", "/tmp/peer.XXXXXXXX" })).stdout:match("^%S+")
local now = os.time()
os.time = function() return now end
local writes, busyRead, screen = {}, nil, "›"
local relay = assert(loadfile("skills/peer/scripts/relay.lua"))
local function pane(n, name, window)
    local process = { pid = n, name = name, user_id = 501, cwd = "/project" }
    return {
        block_id = ("block:00000000-0000-0000-0000-%012d"):format(n),
        creator_name = "com.superlogical.terminal",
        placement = "placed",
        host_id = "local",
        window_id = window or "here",
        process = { foreground = process },
        records = { { app = name, state = "idle", owner = { pid = n, name = name } } },
    }
end

local me = pane(1, "codex")
local other = pane(2, "codex", "there")
local near = pane(3, "codex")
local busy = pane(4, "claude")
local agy = pane(10, "antigravity")
busy.records[1].state = "working"
local blocks = { me, other, near, busy }
os.getenv = function(key)
    if key == "REX_BLOCK" then return rex.block_id end
    if key == "TMPDIR" or key == "XDG_RUNTIME_DIR" then return tmp end
    return getenv(key)
end

local function exec(args, opts)
    if args[1] == "/usr/bin/which" then return { ok = true, stdout = "/bin/" .. args[2] .. "\n" } end
    return real.exec(args, opts)
end
rex = { session_id = "session:local", block_id = me.block_id, exec = exec, json = real.json }
rex.sleep = function()
    assert(busyRead, "Unexpected wait")()
    busyRead = nil
end
function rex.call(method, args)
    if method == "session.new_window" then
        local opts = args.layout.block.options
        local launched = assert(({ ["/bin/codex"] = other, ["/bin/agy"] = agy })[opts.command[1]])
        assert(#blocks == 1 and opts.cwd == "/project")
        assert(opts.login == false and opts.shell == "none")
        blocks[2] = launched
        return { block_ids = { launched.block_id } }
    end
    if method == "session.list_blocks" then return { blocks = blocks } end
    if method == "target.resolve" then
        local id = args.queries[1]
        for _, b in ipairs(blocks) do
            if b.block_id == id then
                local target = { block_id = id, session_id = "session:local" }
                return { results = { { status = "resolved", target = target } } }
            end
        end
        return { results = { { status = "not_found" } } }
    end
    for _, b in ipairs(blocks) do
        if b.block_id == args.block_id then
            if method == "com.superlogical.terminal.input_mode" then return { echo = false, canonical = false } end
            if method == "com.superlogical.terminal.modes" then
                return { modes = { { number = 2004, set = true } } }
            end
            if method == "com.superlogical.terminal.size" then return { rows = b.vt and 24 or 3, columns = 80 } end
            if method == "com.superlogical.terminal.format" then
                if b.vt and args.args.format == "vt" then return { content = b.vt } end
                return { content = args.args.format == "vt" and "\27[2;3H" or "\n" .. screen .. "\n" }
            end
            if method == "com.superlogical.terminal.write" then
                local data = args.args.data
                writes[#writes + 1] = data
                return { bytes_written = #data }
            end
            if method == "session.describe_block" then return { block = b } end
            if method == "com.superlogical.terminal.process" then return b.process end
            if method == "com.superlogical.terminal.program_status" then return { records = b.records } end
        end
    end
    error("Unexpected Rex call: " .. method)
end

local function select_peer(args)
    rex.args = args
    return relay()
end

local function suite()
    local peers = select_peer({ agent = "Codex" })
    assert(peers.result == "choose" and #peers.candidates == 2)
    assert(peers.candidates[1].block_id == near.block_id and peers.candidates[2].block_id == other.block_id)
    assert(select_peer({ block = me.block_id }).result == "unavailable")
    assert(select_peer({ block = pane(99, "codex").block_id, agent = "codex" }).result == "unavailable")
    assert(select_peer({ block = other.block_id }).candidates[1].pid == 2)
    assert(select_peer({ block = other.block_id, agent = "claude" }).result == "unavailable")
    assert(select_peer({ agent = "claude" }).result == "match")
    assert(not pcall(select_peer, { agent = "sh" }))
    assert(not pcall(select_peer, { agnet = "codex" }))

    local shell, remote, detached, elsewhere = pane(5, "sh"), pane(6, "codex"), pane(7, "codex"), pane(8, "codex")
    shell.label, shell.records = "codex", near.records
    shell.process.foreground.script = "/tmp/codex"
    remote.host_id, detached.placement, elsewhere.process.foreground.cwd = "remote", "detached", "/other"
    blocks = { me, shell, remote, detached, elsewhere }
    assert(select_peer({ agent = "codex" }).result == "missing")
    assert(select_peer({}).result == "need_agent")
    assert(select_peer({ block = shell.block_id }).result == "unavailable")
    assert(select_peer({ block = elsewhere.block_id }).result == "unavailable")
    local node = pane(9, "node")
    node.process.foreground.script = "/bin/gemini.js"
    node.records[1].app = "gemini"
    blocks[#blocks + 1] = node
    assert(select_peer({ agent = "gemini" }).result == "match")
    blocks[#blocks + 1] = agy
    assert(select_peer({ agent = "gemini" }).result == "choose")
    assert(select_peer({ agent = "agy", block = node.block_id }).result == "unavailable")
    for _, name in ipairs({ "Gemini", "ANTIGRAVITY", "agy" }) do
        local selected = select_peer({ agent = name, block = agy.block_id })
        assert(selected.result == "match" and selected.candidates[1].agent == "antigravity")
    end
    blocks[#blocks] = nil
    node.process.foreground.user_id = 0
    assert(select_peer({ agent = "gemini" }).result == "missing")
    blocks[#blocks + 1] = near
    assert(select_peer({}).result == "choose")
    assert(select_peer({ agent = "codex" }).result == "match")
    local root = near.records[1]
    local function readiness()
        local selection = select_peer({ agent = "codex" })
        assert(selection.result == "match")
        return selection.candidates[1].state
    end
    for _, state in ipairs({ "blocked", "error", "unknown", "done" }) do
        root.state = state
        assert(readiness() == state)
    end
    near.records[2] = { id = "tool", state = "blocked" }
    assert(readiness() == "blocked")
    near.records[2].state = "working"
    assert(readiness() == "working")
    near.records[2].state = "unexpected"
    assert(readiness() == "unknown")
    near.records[2], root.owner.pid = nil, 100
    assert(readiness() == "unknown")
    near.records = {}
    assert(readiness() == "unknown")
    near.process = { last_exit = { exit_code = 0 } }
    assert(select_peer({ agent = "codex" }).result == "missing")
    near.process = {}
    assert(not pcall(select_peer, { agent = "codex" }))
    near.process = nil
    assert(not pcall(select_peer, { agent = "codex" }))

    blocks = { me, other }
    local function run(actor, op, args)
        local caller = rex.block_id
        rex.block_id = actor.block_id
        args.op = op
        local ok, r = pcall(select_peer, args)
        rex.block_id = caller
        assert(ok, r)
        return r
    end
    local id, seq
    local function start(mode, params)
        local req = params or {}
        req.agent, req.scope, req.mode = "codex", "storage design", mode
        local out = run(me, "start", req)
        assert(out.published and out.notice == "queued", real.json.encode(out))
        id, seq = out.id, out.seq
        return out
    end
    local function receive(actor) return run(actor, "receive", { id = id, seq = seq }) end
    local function status(actor) return run(actor, "status", { id = id }) end
    local summary = "## Context\nStorage policy.\n## Next\nCheck the evidence."
    local function send(actor, kind, body, n)
        local hoff
        if kind ~= "ACCEPT" and kind ~= "DECLINE" and not (body and body.hoff) then hoff = summary end
        local result =
            run(actor, "send", { id = id, seq = seq, type = kind, body = body, hoff = hoff, checkpoint = n })
        assert(result.published and result.seq == seq + 1)
        seq = result.seq
        return result
    end
    local function accept()
        local invite = receive(other)
        assert(invite.participants.A.block_id == me.block_id and invite.participants.B.block_id == other.block_id)
        assert(invite.state == "invited" and invite.next.seq == 1)
        send(other, "ACCEPT")
        return receive(me)
    end
    local function close(actor, complete)
        return send(
            actor,
            "STOP",
            { text = "result", complete = complete, evidence = "checked", remaining = "None" }
        )
    end
    local function fails(fn, ...)
        local ok, err = pcall(fn, ...)
        assert(not ok, "Expected rejection")
        return tostring(err)
    end

    -- Rex reports the same cursor position for a hint and a draft with the cursor at the start.
    local gray, reset = "\27[0m\27[38;5;8m", "\27[0m"
    local border = gray .. ("─"):rep(80) .. reset
    local hint = "Auto mode: edits & safe commands auto-approved (shift+tab to cycle)"
    local function prompt(content)
        return "\r\n" .. border .. "\r\n\27[0m\27[38;5;12m>" .. reset .. " " .. content
            .. "\r\n" .. border .. "\r\nstatus\27[3;3H"
    end
    blocks = { me }
    agy.vt = "Loading\27[1;1H"
    busyRead = function() agy.vt = prompt(gray .. hint .. reset) end
    local invite = run(me, "start", { mode = "discuss", agent = "Gemini", scope = "storage" })
    assert(invite.notice == "queued" and blocks[2] == agy)
    id, seq = invite.id, invite.seq
    assert(receive(agy).participants.B.agent == "antigravity")
    send(agy, "ACCEPT")
    receive(me)
    local count = #writes
    agy.vt = prompt(hint)
    assert(send(me, "REPLY", { text = "proposal" }).notice == "manual" and #writes == count)
    receive(agy)
    close(agy, true)
    receive(me)
    for _, message in ipairs({
        "Plan mode: research & plan only",
        "Accept-edits mode: file edits auto-approved",
    }) do
        agy.vt = prompt(gray .. message .. " (shift+tab to cycle)" .. reset)
        local trial = run(me, "start", { mode = "discuss", agent = "Antigravity", scope = "storage" })
        assert(trial.notice == "queued")
        run(me, "halt", { id = trial.id, reason = "user" })
    end
    agy.vt = prompt(gray .. hint .. reset)
    agy.records[1].state = "blocked"
    local blocked = run(me, "start", { mode = "discuss", agent = "agy", scope = "storage" })
    assert(blocked.notice == "suppressed: blocked")
    run(me, "halt", { id = blocked.id, reason = "user" })

    -- Reserve the launch and bind only the returned block.
    blocks = { me }
    start("discuss")
    assert(accept().state == "propose")
    local deadline = status(me).deadline
    fails(send, me, "REPLY", { text = "force close", state = "closed" })
    assert(fails(send, me, "REPLY", { text = ("ü"):rep(550000) }):find("bytes"))
    -- This fits in a pending message but not in the accepted message plus its current summary.
    assert(
        fails(
            run,
            me,
            "send",
            { id = id, seq = seq, type = "REPLY", body = { text = "proposal" }, hoff = summary
                .. ("ü"):rep(300000) }
        ):find("bytes")
    )
    assert(status(me).deadline == deadline and status(me).next.seq == seq)
    send(me, "REPLY", { text = "ship" })
    assert(receive(other).state == "consider")
    close(other, true)
    assert(receive(me).state == "closed")
    -- A lost reply, a duplicate, a stale turn, and context recovery.
    start("consult", { question = "Which backend?" })
    assert(accept().state == "ask")
    send(me, "REPLY", { text = "Which backend?" })
    assert(receive(other).state == "advise")
    send(other, "REPLY", { text = "Local" })
    assert(receive(me).state == "decide")
    close(me, true)
    receive(other)

    start("handoff", { rounds = 1 })
    accept()
    send(me, "REPLY", { hoff = summary })
    assert(receive(other).correction_allowed == false)
    fails(send, other, "REPLY", { takeover = false, text = "Missing details" })
    close(other, false)
    assert(receive(me).handoff.owner == "A")

    start("consult-", { question = "Which backend?" })
    assert(run(me, "select", { agent = "codex" }).result == "occupied")
    assert(status(other).pending.seq == 1 and not status(other).message)
    fails(receive, me)
    assert(accept().state == "advise")
    assert(receive(me).duplicate)
    fails(run, me, "send", { id = id, seq = seq, type = "REPLY", body = { text = "local" } })
    send(me, "REPLY", { text = "local" })
    assert(receive(other).message.body.text == "local")
    send(other, "REPLY", { text = "why?" })
    assert(receive(me).round == 2)
    fails(run, me, "send", { id = id, seq = 2, type = "REPLY", body = { text = "old" }, hoff = summary })
    send(me, "REPLY", { text = "latency" })
    assert(receive(other).state == "decide")
    close(other, true)
    assert(receive(me).state == "closed")

    for _, reverse in ipairs({ false, true }) do
        start(reverse and "handoff-" or "handoff")
        accept()
        local from, to = me, other
        if reverse then
            send(me, "REPLY", { text = "request" })
            receive(other)
            from, to = other, me
        end
        fails(send, from, "REPLY", { hoff = "## Context\nmissing next" })
        local full = "## Context\nDone ö ç \"$(echo 'not input')\"\n## Next\nCheck files."
        send(from, "REPLY", { hoff = full })
        assert(not writes[#writes]:find("echo"))
        assert(receive(to).message.body.hoff == full)
        send(to, "REPLY", { takeover = false, text = "Which files?" })
        assert(receive(from).round == 2)
        send(from, "REPLY", { hoff = full })
        receive(to)
        send(to, "REPLY", { takeover = true, next = "Inspect storage" })
        assert(receive(from).state == "confirm_transfer")
        close(from, true)
        assert(status(to).handoff.owner == (reverse and "B" or "A"))
        local done = receive(to)
        assert(done.handoff.owner == done.actor and done.handoff.hoff == full and done.state == "closed")
        assert(status(from).handoff.next == "Inspect storage")
    end

    local r1, r2, r3 = ("a"):rep(40), ("b"):rep(40), ("c"):rep(40)
    local target = { target = "lib", revision = r1 }
    local function finding(key, state)
        return {
            id = key,
            state = state,
            evidence = "input lost",
            impact = "loss",
            location = "x:1",
            severity = "high",
            criterion = "retains input",
        }
    end
    local function report(rev, ...)
        return { target = "lib", revision = rev, coverage = "all", tests = "tested", limits = "none", findings = {
            ...,
        } }
    end
    start("review", { targets = { target }, fix = true, permissions = "fix lib" })
    accept()
    send(me, "FINDINGS", report(r1, finding("X", "open"), finding("Y", "open")))
    receive(other)
    local check = { id = id, seq = seq, work = "patch", action = "edit", target = "lib", verify = "diff" }
    fails(run, me, "checkpoint", check)
    assert(run(other, "checkpoint", check).checkpoint.number == 1)
    fails(run, other, "checkpoint", check)
    fails(send, other, "VERIFY", report(r2, finding("X", "dismissed")), 1)
    fails(send, other, "VERIFY", report(r2, finding("X", "fixed")))
    send(other, "VERIFY", report(r2, finding("X", "fixed")), 1)
    assert(not receive(me).checkpoint)
    send(me, "FINDINGS", report(r2, finding("X", "verified")))
    receive(other)
    send(other, "VERIFY", report(r3, finding("Y", "fixed")))
    receive(me)
    fails(send, me, "PASS", report(r3, finding("Y", "verified")))
    send(me, "PASS", report(r3, finding("X", "verified"), finding("Y", "verified")))
    local result = receive(other)
    assert(#result.review.findings.X.history == 4)
    close(other, true)
    receive(me)

    start("review=", { targets = { target, { target = "tests", revision = r1 } }, rounds = 1 })
    accept()
    send(me, "FINDINGS", report(r1, finding("X", "open")))
    receive(other)
    fails(close, other, true)
    fails(send, other, "VERIFY", report(r2, finding("X", "fixed")))
    local second = report(r1)
    second.target = "tests"
    send(other, "PASS", second)
    local switched = receive(me)
    assert(
        switched.review.index == 2
            and switched.roles.A == "implementer"
            and switched.review.targets[1].outcome.type == "FINDINGS"
    )
    close(me, true)
    receive(other)

    start("review-", { targets = { target }, rounds = 1 })
    accept()
    send(me, "REVIEW", { text = "review lib" })
    receive(other)
    send(other, "FINDINGS", report(r1, finding("X", "open")))
    assert(receive(me).allowed[1] == "STOP")
    close(me, true)
    receive(other)

    local custom =
        { roles = { A = "ask", B = "decide" }, result = "answer", criteria = "clear", decider = "B", rounds = 2, replies = 1 }
    fails(start, "custom", custom)
    custom.rounds = 1
    start("custom", custom)
    accept()
    send(me, "REPLY", { text = "question" })
    receive(other)
    fails(send, other, "REPLY", { text = "excess" })
    close(other, true)
    receive(me)

    start("discuss", { timeout = 60 })
    accept()
    local before = #writes
    screen = "› draft"
    assert(send(me, "REPLY", { text = "propose" }).notice == "manual" and #writes == before)
    receive(other)
    screen = "›"
    other.records[2] = { id = "tool", state = "blocked" }
    assert(send(other, "REPLY", { text = "response" }).notice == "queued")
    receive(me)
    local count = #writes
    assert(send(me, "REPLY", { text = "proposal" }).notice == "suppressed: blocked" and #writes == count)
    other.records[2] = nil
    local halted = run(me, "halt", { id = id, reason = "user" })
    assert(halted.state == "halted")
    fails(close, other, false)
    local previous = id
    now = now + 86401
    start("discuss", { timeout = 60 })
    fails(run, me, "status", { id = previous })
    other.process.foreground.pid = 9
    fails(receive, me)
    assert(status(me).reason == "binding")
    other.process.foreground.pid = 2
    start("discuss", { timeout = 60 })
    accept()
    other.records[1].state = "working"
    busyRead = function() assert(run(other, "receive", { id = id, seq = seq + 1 }).state == "consider") end
    assert(send(me, "REPLY", { text = "proposal" }).received)
    other.records[1].state = "idle"
    now = now + 61
    assert(status(other).reason == "expired")
    fails(close, other, true)

    -- Use an isolated store to exercise stale snapshots and the last admission slot.
    local S = assert(loadfile("skills/peer/scripts/store.lua"))("skills/peer/scripts/")
    local function reserve()
        return { id = S.id(), a = me, launch = "codex", state = "starting", deadline = now + 600, version = 1 }
    end
    now = now + 86400
    local stale
    for i = 1, 64 do
        local records, tags, drop = S.scan(true)
        assert(#records == i - 1)
        if i == 64 then stale = tags end
        S.admit(reserve(), tags, drop)
    end
    assert(fails(S.admit, reserve(), stale, ""):find("Admission changed"))
    local records, tags, drop = S.scan(true)
    assert(fails(S.admit, reserve(), tags, drop):find("limit reached"))
    local key = records[1].id
    local record, tag = S.read(key)
    S.halt(record, "user", now)
    S.commit(record, tag)
    assert(fails(S.commit, record, tag):find("Exchange changed"))
    now = now + 86400
    records, tags, drop = S.scan(true)
    assert(#records == 63)
    S.admit(reserve(), tags, drop)
    fails(S.read, key)

    local link = tmp .. "/peer/" .. S.id() .. ".json"
    assert(real.exec({ "/bin/ln", "-s", tmp, link }).ok)
    assert(fails(S.scan, true):find("Unsafe peer file"))
end
local ok, failure = pcall(suite)
assert(tmp:match("^/tmp/peer%.%w+$"))
assert(real.exec({ "/bin/rm", "-rf", tmp }).ok)
if not ok then error(failure, 0) end
return "Peer tests passed"
