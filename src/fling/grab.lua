-- Fling tab: Strength (boosts the game's own right-click throw), Fling aura, Pin (build), the Hand settings, and Grab.act - the
-- one routine behind aura / target fling / bring / void.
-- The game's throw (GrabbingScript "throw"): right mouse while grabbing -> endGrab (DestroyGrabLine) -> Velocity on every part of
-- the model = look * (750 / mass + 15), clamped to 50..100 studs/s. Strength writes its own velocity right after, for a few frames.
local U = __import("core/util")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local State = __import("core/state")
local Maid = __import("core/maid")
local Keys = __import("core/keys")
local F = __import("game/ftap")
local Net = __import("game/net")
local Hand = __import("fling/hand")

local maid = Maid.new()
local Grab = { busy = false }

-- the game's held part, remembered for a moment after it lets go (our input handler may run after the game's throw)
local lastHeld, lastHeldAt = nil, 0
Scheduler.heartbeat("grab.track", function()
	local p = Net.gameHeld()
	if p then lastHeld, lastHeldAt = p, os.clock() end
end)
function Grab.recentGameHeld()
	return Net.gameHeld() or ((lastHeld and os.clock() - lastHeldAt < 0.25) and lastHeld or nil)
end

-- throw velocity: aimed at the Aim tab's target when Throw aim is on, otherwise along the camera
local aimHook -- set by aim/aim.lua: function(fromPos, speed) -> Vector3 | nil
function Grab.setAimHook(fn) aimHook = fn end
function Grab.throwVel(fromPos, speed, lift)
	if aimHook then
		local v = aimHook(fromPos, speed)
		if v then return v, true end
	end
	return workspace.CurrentCamera.CFrame.LookVector * speed + Vector3.new(0, lift or 0, 0), false
end

-- STRENGTH ---------------------------------------------------------------------------------------------------------------------------
Features.add({
	id = "strength", page = "fling", section = "Throw", name = "Strength",
	desc = "Your right-click throws fly way harder",
	long = "The game caps throws at 100 studs/s. This takes over right after the game's own throw and launches the thing at your speed instead (aimed at your target if Aim > Throw aim is on). Works on toys and players.",
	keywords = "strength throw power fling launch",
	settings = {
		{ key = "power", type = "slider", name = "Throw speed", min = 100, max = 4000, step = 50, suffix = " studs/s", default = 700 },
		{ key = "lift", type = "slider", name = "Extra lift (unaimed throws)", min = 0, max = 500, step = 10, suffix = " studs/s", default = 40 },
		{ key = "spin", type = "toggle", name = "Spin it", default = true },
		{ key = "who", type = "choice", name = "Applies to", options = { "Everything", "Players only", "Toys only" }, default = "Everything" },
	},
	status = function(c) return c.enabled and tostring(c.power) or "" end,
	start = function(c)
		maid:give(U.UIS.InputBegan:Connect(function(i, gpe)
			if gpe or not c.enabled or State.menuOpen or i.UserInputType ~= Enum.UserInputType.MouseButton2 then return end
			local part = Grab.recentGameHeld()
			if not part then return end
			local isPlayer = F.ownerOf(part) ~= nil
			if (c.who == "Players only" and not isPlayer) or (c.who == "Toys only" and isPlayer) then return end
			local parts = Net.throwParts(part)
			task.spawn(function()
				U.RunService.Heartbeat:Wait() -- let the game's throw write its velocity first, then overwrite it
				local vel = Grab.throwVel(part.Position, c.power, c.lift)
				Hand.push(parts, vel, 0.18, c.spin and Vector3.new(math.random(-60, 60), 90, math.random(-60, 60)) or nil)
			end)
		end))
	end,
})

-- HAND SETTINGS ----------------------------------------------------------------------------------------------------------------------
Features.add({
	id = "handcfg", page = "fling", section = "Throw", name = "Custom grab", toggle = false,
	desc = "How the script's own grab carries things",
	long = "The script's own grab (Silent grab, aura, Players tab) holds things by velocity. Too fast and the server flags \"moved another player too quickly\"; the Anti-correction log tells you when.",
	keywords = "grab carry speed reach spoof",
	settings = {
		{ key = "carrySpeed", type = "slider", name = "Carry speed cap", min = 20, max = 300, step = 5, suffix = " studs/s", default = 70 },
		{ key = "maxHold", type = "slider", name = "Max hold distance", min = 8, max = 120, step = 2, suffix = " studs", default = 40 },
		{ key = "spoof", type = "toggle", name = "Long range: send a camera position inside reach", default = true },
		{ type = "info", name = "Your reach", get = function() return Net.reach() .. " studs" .. (Net.reach() > 20 and " (Farther Reach pass)" or "") end },
	},
})

-- GRAB.ACT ---------------------------------------------------------------------------------------------------------------------------
-- mode: "fling" | "void" | "sky" | "bring" | "drop". opts.power, opts.approach (walk over first and come back)
function Grab.act(plr, mode, opts)
	opts = opts or {}
	if Grab.busy then return false, "busy" end
	local ch = plr and plr.Character
	local r = ch and ch:FindFirstChild("HumanoidRootPart")
	local ok, _, me = F.alive()
	if not (r and ok) then return false, "no character" end
	if Net.heldValue(plr) and not F.owns(r) then return false, "someone else is holding them" end
	Grab.busy = true
	local back = me.CFrame
	local res, why = pcall(function()
		if opts.approach and (r.Position - me.Position).Magnitude > Net.reach() - 2 then
			me.CFrame = r.CFrame * CFrame.new(0, 0, 6)
			me.AssemblyLinearVelocity = Vector3.zero
			U.RunService.Heartbeat:Wait()
		end
		if mode == "bring" then
			local okg, w = Hand.grab(r)
			if not okg then error(w, 0) end
			Hand.setDist(6)
			local t0 = os.clock()
			while Hand.part == r and os.clock() - t0 < 4 do
				local cam = workspace.CurrentCamera.CFrame
				if (r.Position - (cam.Position + cam.LookVector * 6)).Magnitude < 4 then break end
				U.RunService.Heartbeat:Wait()
			end
			if opts.approach then me.CFrame = back end
			return
		end
		local okt, w = Hand.take(r)
		if not okt then error(w, 0) end
		local parts = Net.throwParts(r)
		local p = opts.power or 1500
		local vel
		if mode == "void" then vel = Vector3.new(0, -p, 0)
		elseif mode == "sky" then vel = Vector3.new(0, p, 0)
		else
			local dir = r.Position - me.Position
			dir = Vector3.new(dir.X, 0, dir.Z)
			dir = dir.Magnitude > 0.1 and dir.Unit or workspace.CurrentCamera.CFrame.LookVector
			vel = dir * p + Vector3.new(0, p * 0.5, 0)
		end
		Net.release(r) -- release first, then the velocity: the order the game's own throw uses
		Hand.push(parts, vel, 0.2, Vector3.new(0, 200, 0))
	end)
	if opts.approach and mode ~= "bring" and me.Parent then
		me.CFrame = back
		me.AssemblyLinearVelocity = Vector3.zero
	end
	Grab.busy = false
	return res, not res and tostring(why) or nil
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

local auraHits, lastHit = 0, {}
Features.add({
	id = "aura", page = "fling", section = "Attack", name = "Fling aura",
	desc = "Launches anyone who walks near you",
	long = "Grabs every player that comes inside the range (with the game's real grab calls) and throws them. The game's reach is 20 studs (30 with the pass): inside that the grab is legit; past it the server may log a NonsenseGrab.",
	keywords = "aura fling kill range auto",
	settings = {
		{ key = "range", type = "slider", name = "Range", min = 5, max = 60, step = 1, suffix = " studs", default = 18 },
		{ key = "power", type = "slider", name = "Power", min = 200, max = 5000, step = 100, suffix = " studs/s", default = 1500 },
		{ key = "mode", type = "choice", name = "Send them", options = { "Away", "Down (void)", "Up (sky)" }, default = "Away" },
		{ key = "cooldown", type = "slider", name = "Per-player cooldown", min = 0.2, max = 5, step = 0.1, suffix = " s", default = 1.2 },
		{ key = "friends", type = "toggle", name = "Leave friends alone", default = true },
		{ key = "skipHeld", type = "toggle", name = "Skip players someone is holding", default = true },
	},
	status = function(c) return c.enabled and (auraHits .. " hits") or "" end,
	start = function(c)
		local MODE = { Away = "fling", ["Down (void)"] = "void", ["Up (sky)"] = "sky" }
		Scheduler.heartbeat("aura", function()
			if not c.enabled or Grab.busy or Hand.part then return end
			local ok, _, me = F.alive()
			if not ok or Net.isHeld() then return end
			local now = os.clock()
			local list = F.nearestPlayers(me.Position, c.range, function(plr)
				return (c.friends and isFriend(plr)) or (lastHit[plr] and now - lastHit[plr] < c.cooldown) or (c.skipHeld and Net.heldValue(plr))
			end)
			local t = list[1]
			if not t then return end
			lastHit[t.plr] = now
			task.spawn(function()
				if Grab.act(t.plr, MODE[c.mode] or "fling", { power = c.power }) then auraHits = auraHits + 1 end
			end)
		end, 20)
	end,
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
	id = "pin", page = "toys", section = "Builder", name = "Pin",
	desc = "Freeze what you're holding in mid-air to build",
	long = "Hold a toy (with the game's grab or Silent grab), put it where you want, press the pin key: it stays frozen there as long as you still own it. Stack toys into walls, stairs and towers. Someone else grabbing it takes it over.",
	keywords = "build pin freeze place stack toy",
	settings = {
		{ key = "key", type = "keybind", name = "Pin / unpin key", default = "P" },
		{ type = "button", name = "Unpin all", run = function(_, ctx) table.clear(pins); ctx.notify("Unpinned everything", "good", 2) end },
	},
	status = function(c)
		if not c.enabled then return "" end
		local n, live = pinCount()
		return live .. "/" .. n .. " pinned"
	end,
	start = function(c)
		maid:give(U.UIS.InputBegan:Connect(function(i, gpe)
			if gpe or not c.enabled or Keys.typing() or not Keys.matches(i, c.key) then return end
			local p = Hand.anyHeld()
			if not p then State.notify("Hold something first", "warn", 1.5); return end
			p = F.assembly(p)
			local Puppet = __import("toys/puppet")
			local model = p:FindFirstAncestorOfClass("Model")
			if pins[p] then
				pins[p] = nil
				if model and Puppet.claims[model] == "pin" then Puppet.claims[model] = nil end
				State.notify("Unpinned " .. p.Name, "info", 1.5)
				return
			end
			if model and Puppet.claims[model] and Puppet.claims[model] ~= "pin" then State.notify("That toy is in a build / rig", "warn", 2); return end
			if model then Puppet.claims[model] = "pin" end
			pins[p] = p.CFrame
			if Hand.part and F.assembly(Hand.part) == p then
				-- keep ownership: our grab lets go locally but never tells the server
				Hand.part, Hand.root = nil, nil
			end
			State.notify("Pinned <b>" .. p.Name .. "</b>", "good", 1.5)
		end))
		Scheduler.heartbeat("pin", function()
			if not c.enabled then return end
			local held = Hand.anyHeld()
			held = held and F.assembly(held)
			for p, cf in pairs(pins) do
				if not p.Parent then pins[p] = nil
				elseif p ~= held and F.owns(p) then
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
	Hand.stop()
end)

return Grab
