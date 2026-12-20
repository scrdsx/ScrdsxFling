-- Grab learner. The script never guesses FTAP's grab remote: it watches the game's own FireServer calls while YOU grab something and
-- copies that call. After one grab + release it knows
--   grab    = the first call that carried the part you grabbed (which remote, which argument is the part, which are positions)
--   release = the first call the game made right after you let go of the mouse
-- and can replay both on any other part (a player's HumanoidRootPart for fling / bring / void). Positions in the call are stored
-- relative to the grabbed part, so on replay they follow the new target.
-- Saved to ScrdsxFling/learned.json, so it survives rejoins until the game changes its remotes.
--
-- The __namecall hook is installed only when something needs it (a learn run, or a feature that replays), never at load, and
-- records only while a consumer is active. Calls the executor itself makes (checkcaller) are never recorded.
local U = __import("core/util")
local F = __import("game/ftap")

local Learn = {
	grab = nil, release = nil, -- templates
	held = nil, heldAt = 0,   -- part the game itself last grabbed (seen through the hook)
	learning = false, hooked = false,
	calls = {},                -- last calls, for the report
}
local FILE = U.DIR .. "/learned.json"
local MAX_CALLS = 80
local NEAR = 30 -- studs: a CFrame / Vector3 argument this close to the grabbed part counts as a position (follows the target on replay)

local users = 0
local mouseUpAt, mouseDownAt = 0, 0
local dead = false
local onLearned -- callback(kind) for notifications

-- PATHS / SERIALISATION -------------------------------------------------------------------------------------------------------------
local function pathOf(inst)
	local parts = {}
	local o = inst
	while o and o ~= game do
		table.insert(parts, 1, o.Name)
		o = o.Parent
	end
	return parts
end
local function resolve(parts)
	local o = game
	for _, n in ipairs(parts) do
		o = o and o:FindFirstChild(n)
	end
	return o
end

local function enc(a)
	local k = a.k
	if k == "part" or k == "nil" then return { k = k } end
	if k == "cf" then return { k = k, c = { a.rel:GetComponents() } } end
	if k == "v3" then return { k = k, c = { a.rel.X, a.rel.Y, a.rel.Z } } end
	local v, t = a.v, typeof(a.v)
	if t == "Vector3" then return { k = "lit", t = t, c = { v.X, v.Y, v.Z } } end
	if t == "CFrame" then return { k = "lit", t = t, c = { v:GetComponents() } } end
	if t == "Instance" then return { k = "lit", t = t, p = pathOf(v) } end
	if t == "number" or t == "string" or t == "boolean" then return { k = "lit", t = t, v = v } end
	return { k = "nil", lost = t } -- tables / enums are not replayed
end
local function dec(e)
	if e.k == "part" or e.k == "nil" then return { k = e.k } end
	if e.k == "cf" then return { k = "cf", rel = CFrame.new(table.unpack(e.c)) } end
	if e.k == "v3" then return { k = "v3", rel = Vector3.new(table.unpack(e.c)) } end
	if e.t == "Vector3" then return { k = "lit", v = Vector3.new(table.unpack(e.c)) } end
	if e.t == "CFrame" then return { k = "lit", v = CFrame.new(table.unpack(e.c)) } end
	if e.t == "Instance" then return { k = "lit", v = resolve(e.p) } end
	return { k = "lit", v = e.v }
end

local function save()
	local out = {}
	for _, name in ipairs({ "grab", "release" }) do
		local t = Learn[name]
		if t then
			local args = {}
			for i = 1, t.n do args[i] = enc(t.args[i]) end
			out[name] = { path = pathOf(t.remote), n = t.n, args = args, place = game.PlaceId }
		end
	end
	U.ensureDir(U.DIR)
	U.write(FILE, U.Http:JSONEncode(out))
end

local function load()
	local raw = U.read(FILE)
	if not raw then return end
	local ok, data = pcall(U.Http.JSONDecode, U.Http, raw)
	if not ok or type(data) ~= "table" then return end
	for _, name in ipairs({ "grab", "release" }) do
		local d = data[name]
		if type(d) == "table" and d.place == game.PlaceId then
			local remote = resolve(d.path)
			if remote and remote:IsA("RemoteEvent") then
				local args = {}
				for i = 1, d.n do args[i] = dec(d.args[i] or { k = "nil" }) end
				Learn[name] = { remote = remote, n = d.n, args = args }
			end
		end
	end
end

-- TEMPLATES -------------------------------------------------------------------------------------------------------------------------
local function template(call, part)
	local t = { remote = call.remote, n = call.n, args = {} }
	for i = 1, call.n do
		local v = call.args[i]
		local ty = typeof(v)
		if part and v == part then
			t.args[i] = { k = "part" }
		elseif part and ty == "CFrame" and (v.Position - part.Position).Magnitude < NEAR then
			t.args[i] = { k = "cf", rel = part.CFrame:ToObjectSpace(v) }
		elseif part and ty == "Vector3" and (v - part.Position).Magnitude < NEAR then
			t.args[i] = { k = "v3", rel = part.CFrame:PointToObjectSpace(v) }
		elseif v == nil then
			t.args[i] = { k = "nil" }
		else
			t.args[i] = { k = "lit", v = v }
		end
	end
	return t
end

local function partArg(call)
	for i = 1, call.n do
		local v = call.args[i]
		if typeof(v) == "Instance" and v:IsA("BasePart") and not F.isMine(v) then return v, i end
	end
	return nil
end

local function describe(v)
	local t = typeof(v)
	if t == "Instance" then return v.ClassName .. " " .. v:GetFullName() end
	if t == "CFrame" then local p = v.Position; return ("CFrame(%.1f, %.1f, %.1f)"):format(p.X, p.Y, p.Z) end
	if t == "Vector3" then return ("Vector3(%.1f, %.1f, %.1f)"):format(v.X, v.Y, v.Z) end
	if t == "string" then return ("%q"):format(v) end
	if t == "table" then
		local n = 0
		for _ in pairs(v) do n = n + 1 end
		return "table(" .. n .. ")"
	end
	return tostring(v)
end

local grabCall -- the grab call of the current learn run
local function record(remote, ...)
	local n = select("#", ...)
	local call = { t = os.clock(), remote = remote, n = n, args = { ... }, m1 = U.UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) }
	local calls = Learn.calls
	calls[#calls + 1] = call
	if #calls > MAX_CALLS then table.remove(calls, 1) end

	local part = partArg(call)
	if Learn.learning then
		if not grabCall then
			if part then
				grabCall = call
				Learn.grab = template(call, part)
				Learn.held, Learn.heldAt = part, call.t
				task.defer(function() if onLearned then onLearned("grab", part) end end)
			end
		elseif call.t >= mouseUpAt and mouseUpAt > grabCall.t and call.t - mouseUpAt < 0.4 then
			-- first call after you let go; a repeat of the grab remote that still carries the part is a hold update, not the release
			if not (remote == grabCall.remote and part) then
				Learn.release = template(call, Learn.held)
				Learn.learning = false
				save()
				task.defer(function() if onLearned then onLearned("release") end end)
			end
		end
		return
	end
	-- after learning: follow what the game is holding
	local g = Learn.grab
	if g and remote == g.remote and part then
		Learn.held, Learn.heldAt = part, call.t
	elseif Learn.release and remote == Learn.release.remote and not part then
		Learn.held = nil
	end
end

local function install()
	if Learn.hooked or dead then return Learn.hooked end
	if not (hookmetamethod and getnamecallmethod and checkcaller) then return false end
	local old
	local ok = pcall(function()
		local wrap = newcclosure or function(f) return f end
		old = hookmetamethod(game, "__namecall", wrap(function(self, ...)
			if users > 0 and not dead and not checkcaller() and getnamecallmethod() == "FireServer" then
				pcall(record, self, ...)
			end
			return old(self, ...)
		end))
	end)
	Learn.hooked = ok and old ~= nil
	return Learn.hooked
end

-- PUBLIC -----------------------------------------------------------------------------------------------------------------------------
-- a feature that needs the hook calls need(true) when it turns on and need(false) when it turns off
function Learn.need(on)
	users = math.max(users + (on and 1 or -1), 0)
	if on then return install() end
	return Learn.hooked
end

function Learn.supported() return hookmetamethod ~= nil and getnamecallmethod ~= nil and checkcaller ~= nil end

function Learn.start(cb)
	onLearned = cb
	if not Learn.need(true) then return false end
	grabCall = nil
	Learn.learning = true
	table.clear(Learn.calls)
	-- give up after 25 s
	task.delay(25, function()
		if Learn.learning then
			Learn.learning = false
			if onLearned then onLearned(grabCall and "norelease" or "timeout") end
		end
		Learn.need(false)
	end)
	return true
end

function Learn.forget()
	Learn.grab, Learn.release, Learn.held = nil, nil, nil
	U.write(FILE, "{}")
end

function Learn.ready()
	return Learn.grab ~= nil and Learn.grab.remote.Parent ~= nil
end

local function build(t, part)
	local args = {}
	for i = 1, t.n do
		local a = t.args[i]
		if a.k == "part" then args[i] = part
		elseif a.k == "cf" then args[i] = part.CFrame * a.rel
		elseif a.k == "v3" then args[i] = part.CFrame:PointToWorldSpace(a.rel)
		elseif a.k == "lit" then args[i] = a.v
		end
	end
	return args
end

function Learn.grabPart(part)
	local t = Learn.grab
	if not (t and part and part.Parent) then return false end
	local args = build(t, part)
	return (pcall(function() t.remote:FireServer(table.unpack(args, 1, t.n)) end))
end

function Learn.releasePart(part)
	local t = Learn.release
	if not t then return false end
	local args = build(t, part or Learn.held or workspace.Terrain)
	return (pcall(function() t.remote:FireServer(table.unpack(args, 1, t.n)) end))
end

function Learn.status()
	if Learn.learning then return grabCall and "let go now" or "grab something" end
	if not Learn.grab then return Learn.supported() and "not learned" or "no hook support" end
	return Learn.release and "learned" or "grab only"
end

function Learn.describeTemplate(t)
	if not t then return "-" end
	local parts = { t.remote:GetFullName() .. ":FireServer(" }
	for i = 1, t.n do
		local a = t.args[i]
		parts[#parts + 1] = (i > 1 and ", " or "") .. (a.k == "lit" and describe(a.v) or ("<" .. a.k .. ">"))
	end
	return table.concat(parts) .. ")"
end

-- text for the clipboard: both templates + the raw call log
function Learn.report()
	local lines = { "-- ScrdsxFling grab report  place " .. game.PlaceId .. "  " .. os.date("%Y-%m-%d %H:%M:%S"),
		"grab:    " .. Learn.describeTemplate(Learn.grab), "release: " .. Learn.describeTemplate(Learn.release), "", "calls (oldest first):" }
	local t0 = Learn.calls[1] and Learn.calls[1].t or 0
	for _, c in ipairs(Learn.calls) do
		local a = {}
		for i = 1, c.n do a[i] = describe(c.args[i]) end
		lines[#lines + 1] = ("%7.3f %s %s(%s)"):format(c.t - t0, c.m1 and "[M1]" or "    ", c.remote:GetFullName(), table.concat(a, ", "))
	end
	return table.concat(lines, "\n")
end

local conns = {
	U.UIS.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 then mouseDownAt = os.clock() end
	end),
	U.UIS.InputEnded:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 then mouseUpAt = os.clock() end
	end),
}
function Learn.mouseDownAt() return mouseDownAt end

function Learn.stop()
	dead = true
	Learn.learning = false
	for _, c in ipairs(conns) do c:Disconnect() end
end

load()
return Learn
