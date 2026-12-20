-- Grab tools: the learner, Strength (throw boost), Fling aura, Pin (build), and the shared fling / bring / void routine.
-- Two ways of knowing what you hold:
--   * hook-free: at mouse-down the part under the mouse is remembered; while the button is held and we own that part's physics,
--     it's what we hold (works with no learner at all)
--   * the learner (game/learn) sees the game's own grab call, and can replay it on any part
-- Anything written to a part only replicates while we own it, so every action waits for F.owns() before writing.
local U = __import("core/util")
local Config = __import("core/config")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local State = __import("core/state")
local Maid = __import("core/maid")
local F = __import("game/ftap")
local Learn = __import("game/learn")

local RS = U.RunService
local maid = Maid.new()
local Grab = { held = nil, busy = false }

-- HELD-PART TRACKER ------------------------------------------------------------------------------------------------------------------
local candidate, releasedAt, released = nil, 0, nil
local releaseHandlers = {}
maid:give(U.UIS.InputBegan:Connect(function(i, gpe)
	if gpe or State.menuOpen or i.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
	local hit = F.mouseTarget(600)
	candidate = (hit and not hit.Anchored and not F.isMine(hit)) and F.assembly(hit) or nil
end))
maid:give(U.UIS.InputEnded:Connect(function(i)
	if i.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
	released, releasedAt = Grab.held, os.clock()
	Grab.held = nil
	candidate = nil
	if released then
		for _, fn in ipairs(releaseHandlers) do task.spawn(fn, released) end
	end
end))
Scheduler.heartbeat("grab.track", function()
	if not U.UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then return end
	-- the learner saw the game grab something just now: that wins
	local lh = Learn.held
	if lh and lh.Parent and os.clock() - Learn.heldAt < 1 then
		Grab.held = F.assembly(lh)
		return
	end
	if candidate and candidate.Parent and F.owns(candidate) then Grab.held = candidate end
end)

-- write velocity on a part for `secs`, every frame we own it
local function push(part, vel, secs, ang)
	local t0 = os.clock()
	while os.clock() - t0 < secs and part.Parent do
		if F.owns(part) then
			part.AssemblyLinearVelocity = vel
			if ang then part.AssemblyAngularVelocity = ang end
		end
		RS.Heartbeat:Wait()
	end
end

-- LEARNER ----------------------------------------------------------------------------------------------------------------------------
Features.add({
	id = "learner", page = "fling", section = "Setup", name = "Grab learner", toggle = false,
	desc = "Teach the script the game's grab (one grab, once)",
	long = "Press Learn, then grab anything (a toy is fine) and let go. The script copies the game's own grab and release calls, so Fling aura, Bring, Void and Loop fling can grab other players for you. Saved, so you only do it again after a game update.",
	keywords = "learn grab remote setup hook",
	settings = {
		{ type = "button", name = "Learn (then grab + let go)", run = function(_, ctx)
			local ok = Learn.start(function(kind, part)
				if kind == "grab" then ctx.notify("Got the grab on <b>" .. (part and part.Name or "?") .. "</b> - now let go", "good", 3)
				elseif kind == "release" then ctx.notify("<b>Learned</b> grab + release. Fling tools are ready.", "good", 5)
				elseif kind == "norelease" then ctx.notify("Learned the grab, but no release call was seen (aura still works, it just lets go by itself)", "warn", 6)
				else ctx.notify("Nothing grabbed in 25 s - try again", "bad", 4) end
			end)
			if ok then ctx.notify("Learning: grab something and let go", "info", 4)
			else ctx.notify("Your executor has no hookmetamethod: the learner can't run (Strength and Pin still work)", "bad", 6) end
		end },
		{ type = "button", name = "Copy grab report", run = function(_, ctx)
			if setclipboard then setclipboard(Learn.report()); ctx.notify("Report copied", "good", 2)
			else ctx.notify("No clipboard in this executor", "bad") end
		end },
		{ type = "button", name = "Forget", danger = true, run = function(_, ctx) Learn.forget(); ctx.notify("Forgot the learned grab", "warn", 2) end },
		{ type = "info", name = "Grab", mono = true, get = function() return Learn.describeTemplate(Learn.grab) end },
		{ type = "info", name = "Release", mono = true, get = function() return Learn.describeTemplate(Learn.release) end },
	},
	status = function() return Learn.status() end,
})

-- STRENGTH ---------------------------------------------------------------------------------------------------------------------------
Features.add({
	id = "strength", page = "fling", section = "Throw", name = "Strength",
	desc = "Everything you let go of flies way harder",
	long = "When you release something you were holding, it gets launched where the camera looks while you still own it. Works on toys and players, no learner needed.",
	keywords = "strength throw power fling launch",
	settings = {
		{ key = "power", type = "slider", name = "Throw speed", min = 50, max = 3000, step = 25, suffix = " studs/s", default = 600 },
		{ key = "lift", type = "slider", name = "Extra lift", min = 0, max = 500, step = 10, suffix = " studs/s", default = 60 },
		{ key = "spin", type = "toggle", name = "Spin it", default = true },
		{ key = "who", type = "choice", name = "Applies to", options = { "Everything", "Players only", "Toys only" }, default = "Everything" },
	},
	status = function(c) return c.enabled and (c.power .. "") or "" end,
	start = function(c)
		releaseHandlers[#releaseHandlers + 1] = function(part)
			if not c.enabled then return end
			local isPlayer = F.ownerOf(part) ~= nil
			if (c.who == "Players only" and not isPlayer) or (c.who == "Toys only" and isPlayer) then return end
			local look = workspace.CurrentCamera.CFrame.LookVector
			local vel = look * c.power + Vector3.new(0, c.lift, 0)
			push(part, vel, 0.15, c.spin and Vector3.new(math.random(-80, 80), 120, math.random(-80, 80)) or nil)
		end
	end,
})

-- THE ONE ROUTINE: grab a player's root (learned call), do something while we own it, let go ---------------------------------------
local function waitOwn(part, secs)
	local t0 = os.clock()
	while os.clock() - t0 < secs do
		if F.owns(part) then return true end
		RS.Heartbeat:Wait()
	end
	return F.owns(part)
end

-- mode: "fling" | "bring" | "void"; opts.power, opts.approach (walk over first, come back after)
function Grab.act(plr, mode, opts)
	opts = opts or {}
	if Grab.busy then return false, "busy" end
	if not Learn.ready() then return false, "learn the grab first (Fling > Grab learner)" end
	local ch = plr and plr.Character
	local r = ch and ch:FindFirstChild("HumanoidRootPart")
	local ok, _, me = F.alive()
	if not (r and ok) then return false, "no character" end
	Grab.busy = true
	local back = me.CFrame
	local result, why = pcall(function()
		if opts.approach then
			me.CFrame = r.CFrame * CFrame.new(0, 0, 4)
			RS.Heartbeat:Wait()
		end
		Learn.grabPart(r)
		if not waitOwn(r, 0.6) then
			Learn.releasePart(r)
			error("server didn't hand them over (too far, or they're protected)", 0)
		end
		if mode == "fling" then
			local dir = (r.Position - me.Position)
			dir = Vector3.new(dir.X, 0, dir.Z)
			dir = dir.Magnitude > 0.1 and dir.Unit or workspace.CurrentCamera.CFrame.LookVector
			push(r, dir * (opts.power or 1500) + Vector3.new(0, (opts.power or 1500) * 0.6, 0), 0.2, Vector3.new(0, 300, 0))
		elseif mode == "void" then
			local t0 = os.clock()
			while os.clock() - t0 < 0.35 and r.Parent do
				if F.owns(r) then
					r.CFrame = CFrame.new(r.Position.X, F.voidY() - 30, r.Position.Z)
					r.AssemblyLinearVelocity = Vector3.new(0, -800, 0)
				end
				RS.Heartbeat:Wait()
			end
		elseif mode == "bring" then
			local t0 = os.clock()
			while os.clock() - t0 < 0.4 and r.Parent do
				if F.owns(r) then
					r.CFrame = back * CFrame.new(0, 1, -5)
					r.AssemblyLinearVelocity = Vector3.zero
				end
				RS.Heartbeat:Wait()
			end
		end
		Learn.releasePart(r)
	end)
	if opts.approach and me.Parent and mode ~= "bring" then
		me.CFrame = back
		me.AssemblyLinearVelocity = Vector3.zero
	end
	Grab.busy = false
	return result, not result and tostring(why) or nil
end

-- FLING AURA -------------------------------------------------------------------------------------------------------------------------
local friends = {}
local function isFriend(plr)
	local c = friends[plr.UserId]
	if c == nil then
		friends[plr.UserId] = false
		task.spawn(function()
			local ok, f = pcall(U.lp.IsFriendsWith, U.lp, plr.UserId)
			friends[plr.UserId] = ok and f == true
		end)
		return false
	end
	return c
end
Grab.isFriend = isFriend

local auraHits = 0
local lastHit = {}
Features.add({
	id = "aura", page = "fling", section = "Attack", name = "Fling aura",
	desc = "Launches anyone who walks near you",
	long = "Grabs every player inside the range with the learned grab and throws them. Needs the Grab learner once. If the server keeps refusing, the range is beyond what the game allows: lower it.",
	keywords = "aura fling kill range auto",
	settings = {
		{ key = "range", type = "slider", name = "Range", min = 5, max = 60, step = 1, suffix = " studs", default = 18 },
		{ key = "power", type = "slider", name = "Power", min = 200, max = 5000, step = 100, suffix = " studs/s", default = 1500 },
		{ key = "mode", type = "choice", name = "Do what", options = { "Fling", "Void" }, default = "Fling" },
		{ key = "cooldown", type = "slider", name = "Per-player cooldown", min = 0.2, max = 5, step = 0.1, suffix = " s", default = 1.2 },
		{ key = "friends", type = "toggle", name = "Leave friends alone", default = true },
	},
	status = function(c)
		if not c.enabled then return "" end
		return Learn.ready() and (auraHits .. " hits") or "learn grab"
	end,
	start = function(c)
		local warned = false
		Scheduler.heartbeat("aura", function()
			if not c.enabled or Grab.busy then return end
			if not Learn.ready() then
				if not warned then warned = true; State.notify("Fling aura needs the Grab learner first (Fling tab)", "warn", 4) end
				return
			end
			warned = false
			local ok, _, me = F.alive()
			if not ok then return end
			local now = os.clock()
			local list = F.nearestPlayers(me.Position, c.range, function(plr)
				return (c.friends and isFriend(plr)) or (lastHit[plr] and now - lastHit[plr] < c.cooldown)
			end)
			local t = list[1]
			if not t then return end
			lastHit[t.plr] = now
			task.spawn(function()
				local done = Grab.act(t.plr, c.mode == "Void" and "void" or "fling", { power = c.power })
				if done then auraHits = auraHits + 1 end
			end)
		end, 20)
	end,
	onToggle = function(on) Learn.need(on) end,
})

-- PIN (BUILD) ------------------------------------------------------------------------------------------------------------------------
local pins = {} -- part -> CFrame
local function pinCount()
	local n, live = 0, 0
	for p in pairs(pins) do
		n = n + 1
		if F.owns(p) then live = live + 1 end
	end
	return n, live
end
Features.add({
	id = "pin", page = "fling", section = "Build", name = "Pin",
	desc = "Freeze what you're holding in mid-air to build",
	long = "Hold a toy, put it where you want, press the pin key: it stays there frozen for as long as you still own it. Stack toys into walls, stairs and towers. Someone else grabbing it takes it over.",
	keywords = "build pin freeze place stack toy",
	settings = {
		{ key = "key", type = "keybind", name = "Pin key", default = "P" },
		{ type = "button", name = "Unpin all", run = function(_, ctx) table.clear(pins); ctx.notify("Unpinned everything", "good", 2) end },
	},
	status = function(c)
		if not c.enabled then return "" end
		local n, live = pinCount()
		return live .. "/" .. n .. " pinned"
	end,
	start = function(c)
		local Keys = __import("core/keys")
		maid:give(U.UIS.InputBegan:Connect(function(i, gpe)
			if gpe or not c.enabled or Keys.typing() or not Keys.matches(i, c.key) then return end
			local p = Grab.held
			if not p then State.notify("Hold something first", "warn", 1.5); return end
			if pins[p] then pins[p] = nil; State.notify("Unpinned " .. p.Name, "info", 1.5); return end
			pins[p] = p.CFrame
			State.notify("Pinned <b>" .. p.Name .. "</b>", "good", 1.5)
		end))
		Scheduler.heartbeat("pin", function()
			if not c.enabled then return end
			for p, cf in pairs(pins) do
				if not p.Parent then pins[p] = nil
				elseif F.owns(p) and p ~= Grab.held then
					p.CFrame = cf
					p.AssemblyLinearVelocity, p.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
				end
			end
		end)
	end,
	onToggle = function(on) if not on then table.clear(pins) end end,
})

Features.onUnload(function()
	maid:clean()
	table.clear(pins)
	Learn.stop()
end)

local _ = Config
return Grab
