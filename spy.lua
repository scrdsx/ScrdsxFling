-- Scrdsx Spy: records what ANOTHER script does in Fling Things and People, so two scripts can be compared.
-- Run this FIRST, then run the other script (or ours), use the feature you want to compare for ~30 seconds, then press F6 (or get
-- kicked: it saves by itself). Files go to your executor workspace: ScrdsxSpy/<label>_<time>.txt (readable) + .json (raw).
--
-- What it records (only calls made from executor threads, i.e. scripts you ran, unless noted):
--   remotes      every FireServer / InvokeServer: count, rate, the first samples with their arguments, and a timeline
--   game remotes the same for calls the GAME's own scripts make (so we can see the anti-cheat's own traffic), counts only
--   writes       property writes on parts / models / humanoids / body movers: which properties, how often per second,
--                how far CFrame writes jump, how big velocity writes are, which models they were on
--   new          Instance.new class counts (BodyPosition, AlignPosition, ...) and where they were parented
--   methods      PivotTo, SetPrimaryPartCFrame, ApplyImpulse, Kick, Destroy, ... from executor threads
--   server->you  every OnClientEvent the server sends you (counts + last arguments): anti-cheat warnings show up here
--   kicks        the kick / disconnect message, the moment it happened and what was going on in the 3 seconds before
--
-- getgenv().ScrdsxSpyLabel = "moondiety" before running names the file. F6 saves, F7 stops and saves.
local env = getgenv and getgenv() or _G
if env.ScrdsxSpy and env.ScrdsxSpy.stop then pcall(env.ScrdsxSpy.stop) end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Http = game:GetService("HttpService")
local lp = Players.LocalPlayer

local LABEL = tostring(env.ScrdsxSpyLabel or "run"):gsub("[^%w%-_]", "")
local DIR = "ScrdsxSpy"
local FILE = ("%s/%s_%s"):format(DIR, LABEL, os.date("%m%d_%H%M%S")) -- one file per run, overwritten by each save
local T0 = os.clock()
local recording = true
local conns = {}

local Spy = {}
env.ScrdsxSpy = Spy

-- SERIALISING ------------------------------------------------------------------------------------------------------------------------
local function r2(n) return math.floor(n * 100 + 0.5) / 100 end
local function path(inst)
	local ok, s = pcall(function() return inst:GetFullName() end)
	return ok and s or tostring(inst)
end
local function ser(v, depth)
	depth = depth or 0
	local t = typeof(v)
	if t == "Instance" then return "<" .. v.ClassName .. "> " .. path(v)
	elseif t == "CFrame" then
		local p, lv = v.Position, v.LookVector
		return ("CF(%s, %s, %s | look %s, %s, %s)"):format(r2(p.X), r2(p.Y), r2(p.Z), r2(lv.X), r2(lv.Y), r2(lv.Z))
	elseif t == "Vector3" then return ("V3(%s, %s, %s)"):format(r2(v.X), r2(v.Y), r2(v.Z))
	elseif t == "number" then return tostring(r2(v))
	elseif t == "string" then return ("%q"):format(#v > 120 and v:sub(1, 120) .. "..." or v)
	elseif t == "table" then
		if depth >= 2 then return "{...}" end
		local parts, n = {}, 0
		for k, x in pairs(v) do
			n = n + 1
			if n > 12 then parts[#parts + 1] = "..."; break end
			parts[#parts + 1] = tostring(k) .. "=" .. ser(x, depth + 1)
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	return t .. "(" .. tostring(v) .. ")"
end
local function serArgs(args, n)
	local out = {}
	for i = 1, n do out[i] = ser(args[i]) end
	return table.concat(out, ", ")
end
local function now() return os.clock() - T0 end

-- STORAGE ----------------------------------------------------------------------------------------------------------------------------
local remotes = {}   -- [path] = { n, game, first = {samples}, last, t0, t1 }
local timeline = {}  -- executor remote calls, first 800
local methods = {}   -- [method .. " on " .. class] = { n, samples }
local writes = {}    -- [class .. "." .. prop] = { n, maxJump, sumJump, maxSpeed, models = {[name]=n}, samples }
local created = {}   -- [class] = { n, parents = {[path]=n} }
local fromServer = {}-- [path] = { n, last, t1 }
local recent = {}    -- ring of the last ~3 s of events, for the kick report
local kicks = {}

local function pushRecent(s)
	recent[#recent + 1] = { t = now(), s = s }
	if #recent > 400 then table.remove(recent, 1) end
end

local function modelOf(inst)
	local m = inst
	local guard = 0
	while m and m.Parent and m.Parent ~= workspace and guard < 12 do m = m.Parent; guard = guard + 1 end
	return m and m.Name or "?"
end

local function onRemote(self, method, args, n, mine)
	local key = path(self)
	local r = remotes[key]
	if not r then r = { n = 0, game = 0, first = {}, t0 = now(), class = self.ClassName }; remotes[key] = r end
	if mine then
		r.n = r.n + 1
		r.t1 = now()
		local s = serArgs(args, n)
		if #r.first < 6 then r.first[#r.first + 1] = ("%.2fs  %s(%s)"):format(now(), method, s) end
		r.last = s
		if #timeline < 800 then timeline[#timeline + 1] = ("%.3f  %s:%s(%s)"):format(now(), key, method, s) end
		pushRecent(key .. ":" .. method .. "(" .. s .. ")")
	else
		r.game = r.game + 1
	end
end

local WATCH_METHODS = { PivotTo = true, SetPrimaryPartCFrame = true, ApplyImpulse = true, ApplyAngularImpulse = true, Kick = true,
	Destroy = true, BreakJoints = true, MoveTo = true, ChangeState = true, SetStateEnabled = true, SetAttribute = true, TranslateBy = true }

local function onMethod(self, method, args, n)
	local key = method .. " on " .. self.ClassName
	local m = methods[key]
	if not m then m = { n = 0, samples = {} }; methods[key] = m end
	m.n = m.n + 1
	if #m.samples < 5 then m.samples[#m.samples + 1] = ("%.2fs  %s  (%s)"):format(now(), path(self), serArgs(args, n)) end
	pushRecent(key .. " " .. path(self))
end

local UI = {}
local function isUI(inst)
	local c = inst.ClassName
	local v = UI[c]
	if v == nil then
		v = inst:IsA("GuiBase") or inst:IsA("UIComponent") or inst:IsA("LayerCollector") or inst:IsA("UIBase") == true
		UI[c] = v
	end
	return v
end
local lastCF = setmetatable({}, { __mode = "k" })
local WATCH_PROPS = { CFrame = true, Position = true, Velocity = true, AssemblyLinearVelocity = true, AssemblyAngularVelocity = true,
	RotVelocity = true, Anchored = true, CanCollide = true, Massless = true, CustomPhysicalProperties = true, Parent = true, WalkSpeed = true,
	JumpPower = true, HipHeight = true, PlatformStand = true, Sit = true, Health = true, PrimaryPart = true, Transparency = true,
	MaxForce = true, MaxTorque = true, P = true, D = true, Responsiveness = true, MaxVelocity = true, RigidityEnabled = true, Attachment0 = true,
	Attachment1 = true, Mode = true, Force = true, Torque = true, CanTouch = true, CanQuery = true, NetworkOwnershipRule = true }

local function onWrite(self, k, v)
	if not WATCH_PROPS[k] or isUI(self) then return end
	local key = self.ClassName .. "." .. k
	local w = writes[key]
	if not w then w = { n = 0, maxJump = 0, sumJump = 0, maxSpeed = 0, models = {}, samples = {}, t0 = now() }; writes[key] = w end
	w.n = w.n + 1
	w.t1 = now()
	local mdl = modelOf(self)
	w.models[mdl] = (w.models[mdl] or 0) + 1
	if k == "CFrame" and typeof(v) == "CFrame" then
		local prev = lastCF[self]
		if prev then
			local j = (v.Position - prev).Magnitude
			w.sumJump = w.sumJump + j
			if j > w.maxJump then w.maxJump = j end
		end
		lastCF[self] = v.Position
	elseif typeof(v) == "Vector3" and (k == "Velocity" or k:find("Velocity")) then
		local s = v.Magnitude
		if s > w.maxSpeed then w.maxSpeed = s end
	end
	if #w.samples < 4 then w.samples[#w.samples + 1] = ("%.2fs  %s = %s"):format(now(), path(self), ser(v)) end
	if w.n % 30 == 1 then pushRecent("write " .. key .. " on " .. mdl) end
end

local function onNew(inst)
	local c = inst.ClassName
	local e = created[c]
	if not e then e = { n = 0, parents = {} }; created[c] = e end
	e.n = e.n + 1
	task.defer(function()
		local p = inst.Parent and path(inst.Parent) or "(no parent)"
		e.parents[p] = (e.parents[p] or 0) + 1
	end)
end

-- HOOKS ------------------------------------------------------------------------------------------------------------------------------
local REMOTE = { FireServer = true, InvokeServer = true }
local oldNamecall, oldNewindex, oldNew
local cc = newcclosure or function(f) return f end
local isExec = checkcaller or function() return false end

if hookmetamethod and getnamecallmethod then
	oldNamecall = hookmetamethod(game, "__namecall", cc(function(self, ...)
		if recording and typeof(self) == "Instance" then
			local method = getnamecallmethod()
			if REMOTE[method] then
				local n = select("#", ...)
				local args = { ... }
				local mine = isExec()
				pcall(onRemote, self, method, args, n, mine)
			elseif method == "Kick" and self == lp then
				local who = isExec() and "executor" or "GAME SCRIPT"
				local okS, scr = pcall(function() return getcallingscript and getcallingscript() end)
				local n = select("#", ...)
				pcall(onMethod, self, method, { who, okS and scr and path(scr) or "?", ... }, n + 2)
			elseif WATCH_METHODS[method] and isExec() then
				local n = select("#", ...)
				local args = { ... }
				pcall(onMethod, self, method, args, n)
			end
		end
		return oldNamecall(self, ...)
	end))
	oldNewindex = hookmetamethod(game, "__newindex", cc(function(self, k, v)
		if recording and isExec() and typeof(self) == "Instance" then pcall(onWrite, self, k, v) end
		return oldNewindex(self, k, v)
	end))
end
if hookfunction then
	local ok = pcall(function()
		oldNew = hookfunction(Instance.new, cc(function(cls, parent, ...)
			local inst = oldNew(cls, parent, ...)
			if recording and isExec() then pcall(onNew, inst) end
			return inst
		end))
	end)
	if not ok then oldNew = nil end
end

-- server -> you
local function watchRemote(r)
	if not r:IsA("RemoteEvent") and not r:IsA("UnreliableRemoteEvent") then return end
	local key = path(r)
	conns[#conns + 1] = r.OnClientEvent:Connect(function(...)
		if not recording then return end
		local e = fromServer[key]
		if not e then e = { n = 0 }; fromServer[key] = e end
		e.n = e.n + 1
		e.t1 = now()
		local n = select("#", ...)
		e.last = serArgs({ ... }, math.min(n, 6))
		pushRecent("server -> " .. key .. "(" .. e.last .. ")")
	end)
end
for _, d in ipairs(RS:GetDescendants()) do pcall(watchRemote, d) end
conns[#conns + 1] = RS.DescendantAdded:Connect(function(d) pcall(watchRemote, d) end)

-- REPORT -----------------------------------------------------------------------------------------------------------------------------
local function sortedKeys(t, by)
	local keys = {}
	for k in pairs(t) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return by(t[a]) > by(t[b]) end)
	return keys
end
local function topModels(models)
	local list = {}
	for name, n in pairs(models) do list[#list + 1] = { name, n } end
	table.sort(list, function(a, b) return a[2] > b[2] end)
	local out = {}
	for i = 1, math.min(6, #list) do out[i] = list[i][1] .. " x" .. list[i][2] end
	return table.concat(out, ", ")
end

local function report()
	local L = {}
	local function add(s) L[#L + 1] = s end
	local dur = math.max(now(), 0.001)
	add(("Scrdsx Spy  ·  %s  ·  %s  ·  place %d  ·  %.1f s recorded  ·  hooks: namecall %s, newindex %s, Instance.new %s"):format(
		LABEL, os.date("%Y-%m-%d %H:%M:%S"), game.PlaceId, dur, tostring(oldNamecall ~= nil), tostring(oldNewindex ~= nil), tostring(oldNew ~= nil)))
	add("")
	if #kicks > 0 then
		add("== KICKS ==")
		for _, k in ipairs(kicks) do
			add(("%.2fs  %s"):format(k.t, k.msg))
			add("  the 3 seconds before:")
			for _, e in ipairs(k.before) do add(("    %.2fs  %s"):format(e.t, e.s)) end
		end
		add("")
	end
	add("== REMOTES YOUR SCRIPTS FIRED (executor) ==")
	for _, key in ipairs(sortedKeys(remotes, function(r) return r.n end)) do
		local r = remotes[key]
		if r.n > 0 then
			local span = math.max((r.t1 or r.t0) - r.t0, 0.001)
			add(("%s  [%s]  x%d  (%.1f/s while active)  game itself: x%d"):format(key, r.class, r.n, r.n / span, r.game))
			for _, s in ipairs(r.first) do add("    " .. s) end
			if r.last then add("    last: " .. r.last) end
		end
	end
	add("")
	add("== REMOTES THE GAME FIRED ITSELF ==")
	for _, key in ipairs(sortedKeys(remotes, function(r) return r.game end)) do
		local r = remotes[key]
		if r.game > 0 then add(("%s  x%d"):format(key, r.game)) end
	end
	add("")
	add("== PROPERTY WRITES (executor) ==")
	for _, key in ipairs(sortedKeys(writes, function(w) return w.n end)) do
		local w = writes[key]
		local span = math.max((w.t1 or w.t0) - w.t0, 0.001)
		local extra = ""
		if key:find("%.CFrame$") then extra = ("  jump avg %.2f / max %.2f studs per write"):format(w.sumJump / math.max(w.n - 1, 1), w.maxJump) end
		if w.maxSpeed > 0 then extra = extra .. ("  max speed %.1f"):format(w.maxSpeed) end
		add(("%s  x%d  (%.1f/s)%s"):format(key, w.n, w.n / span, extra))
		add("    on: " .. topModels(w.models))
		for _, s in ipairs(w.samples) do add("    " .. s) end
	end
	add("")
	add("== METHODS (executor) ==")
	for _, key in ipairs(sortedKeys(methods, function(m) return m.n end)) do
		local m = methods[key]
		add(("%s  x%d"):format(key, m.n))
		for _, s in ipairs(m.samples) do add("    " .. s) end
	end
	add("")
	add("== INSTANCE.NEW (executor) ==")
	for _, key in ipairs(sortedKeys(created, function(e) return e.n end)) do
		local e = created[key]
		add(("%s  x%d   parents: %s"):format(key, e.n, topModels(e.parents)))
	end
	add("")
	add("== SERVER -> YOU ==")
	for _, key in ipairs(sortedKeys(fromServer, function(e) return e.n end)) do
		local e = fromServer[key]
		add(("%s  x%d  last at %.2fs: (%s)"):format(key, e.n, e.t1 or 0, e.last or ""))
	end
	add("")
	add("== TIMELINE (executor remote calls, first 800) ==")
	for _, s in ipairs(timeline) do add(s) end
	return table.concat(L, "\n")
end

local saving = false
function Spy.save(why)
	if saving then return end
	saving = true
	local text = report()
	local name = FILE
	local ok, err = pcall(function()
		if makefolder and isfolder and not isfolder(DIR) then makefolder(DIR) end
		writefile(name .. ".txt", text)
		writefile(name .. ".json", Http:JSONEncode({ label = LABEL, remotes = remotes, writes = writes, methods = methods, created = created,
			fromServer = fromServer, kicks = kicks, timeline = timeline }))
	end)
	if ok and setclipboard then pcall(setclipboard, name .. ".txt") end
	saving = false
	Spy.status(ok and ("saved " .. name .. ".txt" .. (why and (" (" .. why .. ")") or "")) or ("save failed: " .. tostring(err)))
	return ok
end

-- kicks: Roblox shows the kick text through GuiService
conns[#conns + 1] = GuiService.ErrorMessageChanged:Connect(function(msg)
	if not msg or msg == "" then return end
	local before = {}
	local t = now()
	for _, e in ipairs(recent) do if t - e.t <= 3 then before[#before + 1] = e end end
	kicks[#kicks + 1] = { t = t, msg = msg, before = before }
	Spy.save("kicked")
end)

-- HUD --------------------------------------------------------------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "ScrdsxSpy"
gui.ResetOnSpawn = false
gui.DisplayOrder = 99
pcall(function() gui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
if not gui.Parent then gui.Parent = lp:WaitForChild("PlayerGui") end
local pill = Instance.new("TextLabel")
pill.AnchorPoint = Vector2.new(0.5, 0)
pill.Position = UDim2.new(0.5, 0, 0, 8)
pill.Size = UDim2.fromOffset(0, 26)
pill.AutomaticSize = Enum.AutomaticSize.X
pill.BackgroundColor3 = Color3.fromRGB(17, 20, 28)
pill.BackgroundTransparency = 0.1
pill.TextColor3 = Color3.fromRGB(237, 239, 248)
pill.Font = Enum.Font.GothamMedium
pill.TextSize = 12
pill.Parent = gui
Instance.new("UICorner", pill).CornerRadius = UDim.new(0, 13)
local p = Instance.new("UIPadding", pill)
p.PaddingLeft, p.PaddingRight = UDim.new(0, 12), UDim.new(0, 12)
local st = Instance.new("UIStroke", pill)
st.Color = Color3.fromRGB(45, 50, 62)
local note = ""
function Spy.status(s) note = s end
task.spawn(function()
	while gui.Parent do
		local calls, w = 0, 0
		for _, r in pairs(remotes) do calls = calls + r.n end
		for _, x in pairs(writes) do w = w + x.n end
		pill.Text = ("● Spy %s  ·  %.0fs  ·  %d remote calls  ·  %d writes  ·  F6 save, F7 stop%s"):format(
			recording and "recording" or "stopped", now(), calls, w, note ~= "" and ("  ·  " .. note) or "")
		task.wait(0.5)
	end
end)

conns[#conns + 1] = UIS.InputBegan:Connect(function(i, gpe)
	if gpe then return end
	if i.KeyCode == Enum.KeyCode.F6 then Spy.save("F6")
	elseif i.KeyCode == Enum.KeyCode.F7 then Spy.stop() end
end)

-- autosave every 20 s, so a crash or hard disconnect still leaves something
task.spawn(function()
	while recording do
		task.wait(20)
		if recording then Spy.save("autosave") end
	end
end)

function Spy.stop()
	if not recording then return end
	Spy.save("stopped")
	recording = false -- the hooks stay installed (unhooking a metamethod is not safe everywhere) but stop recording
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	task.delay(4, function() pcall(function() gui:Destroy() end) end)
end

Spy.status("run the other script now")
