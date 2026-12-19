-- Inspect live Rex blocks. Never infer identity from text in a terminal.
local clients = {
    antigravity = "antigravity",
    agy = "antigravity",
    claude = "claude",
    codex = "codex",
    gemini = "gemini",
    opencode = "opencode",
}
local terminal = "com.superlogical.terminal"
local R = {}
local function call(method, params)
    local result, err = rex.call(method, params)
    assert(result, err or ("Cannot read " .. method))
    return result
end
local function address(b, args) return { session_id = b.session_id, block_id = b.block_id, args = args or {} } end
local function method(b, key, args) return call(terminal .. "." .. key, address(b, args)) end
local function describe(session, id)
    local b = call("session.describe_block", { session_id = session, block_id = id }).block
    assert(b.block_id == id, "Block changed")
    return b
end
local function client(p)
    local name = p.name:lower()
    if clients[name] then return clients[name] end
    if p.script then
        if name ~= "node" and name ~= "nodejs" then return end
        name = p.script:match("[^/]+$"):lower():gsub("%.js$", "")
    elseif p.invoked_path then
        name = p.invoked_path:match("[^/]+$"):lower()
    end
    return clients[name]
end
local function inspect(b, session, me)
    if b.creator_name ~= terminal or b.placement ~= "placed" then return end
    assert(b.block_id and b.window_id and b.host_id, "Incomplete block identity")
    if me and (me.block_id == b.block_id or b.host_id ~= me.host_id) then return end
    local x = { block_id = b.block_id, session_id = session, window_id = b.window_id, host_id = b.host_id }
    local process = method(x, "process")
    if process.last_exit then return end
    local p = process.foreground
    assert(p and p.pid and p.user_id and p.name, "Incomplete foreground identity")
    x.agent = client(p)
    if not x.agent or me and p.user_id ~= me.user_id then return end
    assert(p.cwd and p.cwd ~= "", "Missing agent working directory")
    if me and me.cwd ~= p.cwd then return end
    x.cwd, x.pid, x.name, x.user_id = p.cwd, p.pid, p.name, p.user_id
    return x
end
function R.self()
    local session, id = rex.session_id, rex.block_id
    assert(session and id and id == os.getenv("REX_BLOCK"), 'Use rex do -b "$REX_BLOCK" in your own block')
    return assert(inspect(describe(session, id), session), "Caller is not a supported foreground agent")
end

local function same(a, b)
    if not a or not b then return false end
    for _, k in ipairs({ "block_id", "session_id", "host_id", "agent", "cwd", "pid", "name", "user_id" }) do
        if not a[k] or a[k] ~= b[k] then return false end
    end
    return true
end
function R.actor(s, me)
    if same(s.a, me) then return "A" end
    if same(s.b, me) then return "B" end
    error("Caller does not match the binding")
end
function R.bound(s)
    for _, b in ipairs({ s.a, s.b }) do
        local live = inspect(describe(b.session_id, b.block_id), b.session_id)
        assert(same(live, b), "Participant changed. Halt this exchange.")
    end
end

local function status(b)
    local ok, result = pcall(method, b, "program_status")
    local records = ok and result and result.records
    local root = records and records[1]
    if
        not root
        or root.id
        or not root.app
        or clients[root.app:lower()] ~= b.agent
        or not root.owner
        or root.owner.pid ~= b.pid
        or root.owner.name ~= b.name
    then
        return "unknown"
    end
    local state = root.state
    for _, child in ipairs(records) do
        if child.state == "blocked" or child.state == "error" then return child.state end
        if child.state == "working" then
            state = "working"
        elseif child.state ~= "idle" and child.state ~= "done" then
            return "unknown"
        end
    end
    return state
end

local function occupied(records, id, exclude)
    for _, s in ipairs(records) do
        if
            s.id ~= exclude
            and s.state ~= "halted"
            and s.state ~= "closed"
            and (s.a.block_id == id or s.b and s.b.block_id == id)
        then
            return true
        end
    end
    return false
end

function R.select(me, a, records)
    local target, requested = a.block, a.agent and a.agent:lower()
    local agent = requested and assert(clients[requested], "Unrecognized client")
    -- Keep running Gemini CLI sessions discoverable, but reserve and launch Antigravity.
    if agent == "gemini" then agent = "antigravity" end
    local list = {}
    local function add(block, session)
        local b = inspect(block, session, me)
        if b and (not agent or b.agent == agent or b.agent == requested) then
            b.state, b.eligible = status(b), not occupied(records, b.block_id)
            list[#list + 1] = b
        end
    end
    if target then
        assert(
            type(target) == "string" and #target == 42 and target:match("^block:[%x%-]+$"),
            "Expected a full block ID"
        )
        local query = call("target.resolve", { kinds = { "block" }, queries = { target } }).results[1]
        local b = query.target
        if query.status == "resolved" and b and b.block_id == target and target ~= me.block_id then
            add(describe(b.session_id, target), b.session_id)
        end
    else
        local blocks = call("session.list_blocks", { session_id = me.session_id }).blocks
        for _, b in ipairs(blocks) do
            add(b, me.session_id)
        end
    end
    table.sort(list, function(a, b)
        local first, second = a.window_id == me.window_id, b.window_id == me.window_id
        if first ~= second then return first end
        return a.block_id < b.block_id
    end)
    local n, peer = 0, nil
    for _, b in ipairs(list) do
        if b.eligible then
            n, peer = n + 1, b
        end
    end
    local result = "choose"
    if occupied(records, me.block_id) then
        result = "occupied"
    elseif target and #list == 0 then
        result = "unavailable"
    elseif not agent and not target and #list == 0 then
        result = "need_agent"
    elseif agent or target then
        if #list == 0 then
            result = "missing"
        elseif n == 0 then
            result = "occupied"
        elseif n == 1 then
            result = "match"
        end
    end
    for _, s in ipairs(records) do
        if
            s.state == "starting"
            and s.launch == agent
            and me.session_id == s.a.session_id
            and me.cwd == s.a.cwd
            and me.user_id == s.a.user_id
            and me.host_id == s.a.host_id
        then
            result = "starting"
        end
    end
    if a.choice then assert(target and same(peer, a.choice), "Chosen participant changed. Repeat selection.") end
    return { result = result, sender = me, candidates = list, launch = result == "missing" and agent or nil }, peer
end

local empty_prompt
function R.launch(s, scan)
    local me = s.a
    assert(clients[s.launch], "Unknown launch command")
    local command = rex.exec({ "/usr/bin/which", s.launch == "antigravity" and "agy" or s.launch })
    assert(command and command.ok, "Launch command unavailable")
    local path = command.stdout:match("^(/[^\n]+)\n?$")
    assert(path, "Cannot identify launch command")
    local window = call(
        "session.new_window",
        {
            session_id = me.session_id,
            focus = false,
            idempotency_key = s.id,
            layout = {
                block = {
                    flavor = terminal .. ".shell",
                    options = { command = { path }, shell = "none", login = false, cwd = me.cwd },
                },
            },
        }
    )
    local id = assert(window.block_ids[1], "No new block")
    repeat
        local current = scan()
        assert(current.state == "starting", "Launch stopped")
        local b = describe(me.session_id, id)
        local ok, live = pcall(inspect, b, me.session_id, me)
        if ok and live and live.agent == s.launch then
            -- On startup Antigravity can report idle before it draws the input area.
            if live.agent == "antigravity" then
                for _ = 1, 25 do
                    local state = status(live)
                    if state == "working" or state == "error" or os.time() + 1 >= s.deadline then break end
                    if state == "idle" or state == "done" then
                        local ready, empty = pcall(empty_prompt, live)
                        if not ready or empty then break end
                    end
                    rex.sleep(0.2)
                    assert(scan().state == "starting", "Launch stopped")
                end
            end
            return live
        end
        rex.sleep(0.4)
    until os.time() >= s.deadline
    error("Cannot confirm launch")
end

-- The CLI draws its hint in gray. A draft can have identical text and cursor position.
local function antigravity_prompt(content, row, size)
    if row < 2 or row >= size.rows then return false end
    local lines = {}
    for line in (content .. "\n"):gmatch("([^\n]*)\n") do
        lines[#lines + 1] = line:gsub("\r$", "")
    end
    if #lines > size.rows then return false end
    local gray, reset = "\27[0m\27[38;5;8m", "\27[0m"
    local border = gray .. ("─"):rep(size.columns) .. reset
    if lines[row - 1] ~= border or lines[row + 1] ~= border then return false end
    local prompt = "\27[0m\27[38;5;12m>" .. reset .. " " .. gray
    local suffix = " (shift+tab to cycle)" .. reset
    local line = lines[row]
    return line == prompt .. "Auto mode: edits & safe commands auto-approved" .. suffix
        or line == prompt .. "Plan mode: research & plan only" .. suffix
        or line == prompt .. "Accept-edits mode: file edits auto-approved" .. suffix
end

-- Limit recognition to the live cursor row in the current viewport. A draft,
-- a wrapped line or an unfamiliar layout must never receive a paste.
function empty_prompt(b)
    local mode = method(b, "input_mode")
    if mode.echo ~= false or mode.canonical ~= false then return false end
    local paste = false
    for _, m in ipairs(method(b, "modes").modes) do
        if m.number == 2004 and m.set then paste = true end
    end
    if not paste then return false end
    local size = method(b, "size")
    local vt = method(b, "format", { format = "vt", extra_cursor = true, trim = true, max_bytes = 200000 })
    if vt.id then return false end
    local row, col = vt.content:match("\27%[(%d+);(%d+)H$")
    if not row or tonumber(col) ~= 3 then return false end
    if b.agent == "antigravity" then return antigravity_prompt(vt.content, tonumber(row), size) end
    if tonumber(row) < size.rows - 8 then return false end
    local view = method(b, "format", { format = "text", trim = true, max_bytes = 200000 })
    if view.id then return false end
    local lines = {}
    for line in (view.content .. "\n"):gmatch("([^\n]*)\n") do
        lines[#lines + 1] = line
    end
    local i = math.max(0, #lines - size.rows) + tonumber(row)
    local above, line, below = lines[i - 1] or "", lines[i] or "", lines[i + 1] or ""
    if b.agent == "codex" then
        return above:match("^%s*$") and line:match("^›%s*$") and below:match("^%s*$")
    elseif b.agent == "claude" then
        return above:find("────", 1, true)
            and line:match("^❯%s*$")
            and below:find("────", 1, true)
    end
    return false
end

function R.notify(s, m, pending)
    local to = m.from == "A" and s.b or s.a
    local line = "Peer "
        .. m.id
        .. " "
        .. m.seq
        .. ". Load the Peer skill. Call its relay receive with this id and seq."
    if m.type == "HELLO" then
        line = line
            .. " If Peer is missing, offer to install it for this client. Give the user the source and location and wait for approval here. After installation wait for a fresh invitation. If Peer or its relay fails, report it and stop."
    end
    while pending() do
        R.bound(s)
        local state = status(to)
        if state == "working" then
            rex.sleep(0.5)
        elseif state == "idle" or state == "done" then
            if not empty_prompt(to) then return "manual", line end
            R.bound(s)
            local final = status(to)
            if final ~= "idle" and final ~= "done" or not empty_prompt(to) then return "suppressed" end
            if not pending() then return "no longer pending" end
            local data = "\27[200~" .. line .. "\27[201~\r"
            local result = method(to, "write", { data = data })
            if result.bytes_written ~= #data then return "uncertain" end
            return "queued"
        else
            return "suppressed: " .. state, line
        end
    end
    return "no longer pending"
end
return R
