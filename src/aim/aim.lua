-- Aim tab. FTAP's grab is a ray from the camera centre along the look direction, max reach 20 (30) studs (RaycastModule.RaycastFromCam),
-- so "aim" here means: get the crosshair on a player, grab them from further than the game allows, and throw at someone instead of
-- along the camera.
--   Target       who counts (FOV around the crosshair, range, friends) + the FOV ring
--   Grab aimbot  pulls the camera onto the target while you aren't holding anything, so the game's own grab lands
--   Trigger grab clicks for you the moment the crosshair ray is on a player inside reach (the game's own grab, fully legit path)
--   Silent grab  a key: grabs the target with the script's own grab (any range, camera spoofed inside reach); same key throws
--   Throw aim    throws (yours, Strength, Silent grab) go to the target on a ballistic arc with lead, instead of along the camera
--   Trajectory   draws where the thing you hold will fly
local U = __import("core/util")
local Config = __import("core/config")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local State = __import("core/state")
local Keys = __import("core/keys")
local Maid = __import("core/maid")
local F = __import("game/ftap")
local Net = __import("game/net")
local Hand = __import("fling/hand")
local Grab = __import("fling/grab")
local Overlay = __import("ui/overlay")
local Theme = __import("ui/theme")

local lp = U.lp
local maid = Maid.new()
local Aim = { target = nil }

-- TARGET -----------------------------------------------------------------------------------------------------------------------------
local tcfg
local function skip(plr)
	if tcfg.friends and Grab.isFriend(plr) then return true end
	if tcfg.skipHeld and Net.heldValue(plr) then return true end
	return false
end
function Aim.pick(range)
	local list = Hand.targets(tcfg.fov, range or tcfg.range, skip)
	return list[1]
end
function Aim.aimPoint(t)
	if not t then return nil end
	local c = t.plr.Character
	local part = (tcfg.part == "Head" and c and c:FindFirstChild("Head")) or (tcfg.part == "Torso" and c and c:FindFirstChild("Torso")) or t.root
	return part and part.Position or t.root.Position, part
end

local ring
Features.add({
	id = "aimtarget", page = "aim", section = "Target", name = "Target", toggle = false,
	desc = "Who the aim features go for",
	long = "Players whose body is inside the FOV circle around your crosshair and within range. Closest to the crosshair wins.",
	keywords = "fov target range friends aim",
	settings = {
		{ key = "fov", type = "slider", name = "FOV radius", min = 20, max = 600, step = 10, suffix = " px", default = 140 },
		{ key = "range", type = "slider", name = "Range", min = 10, max = 500, step = 10, suffix = " studs", default = 120 },
		{ key = "part", type = "choice", name = "Aim at", options = { "Torso", "Head", "Root" }, default = "Torso" },
		{ key = "friends", type = "toggle", name = "Ignore friends", default = true },
		{ key = "skipHeld", type = "toggle", name = "Ignore players already being held", default = false },
		{ key = "ring", type = "toggle", name = "Show FOV circle", default = true },
		{ key = "ringColor", type = "color", name = "Circle colour", default = Color3.fromRGB(230, 232, 238) },
	},
	status = function() return Aim.target and Aim.target.plr.DisplayName or "" end,
	start = function(c)
		tcfg = c
		ring = Overlay.ring(1)
		Scheduler.render("aim.target", function()
			local anyAim = Features.byId.grabaim.cfg.enabled or Features.byId.silentgrab.cfg.enabled or Features.byId.throwaim.cfg.enabled
				or Features.byId.triggergrab.cfg.enabled
			Aim.target = anyAim and Aim.pick() or nil
			local vs = workspace.CurrentCamera.ViewportSize
			ring.update(anyAim and c.ring and not State.menuOpen, c.fov, Vector2.new(vs.X / 2, vs.Y / 2), Aim.target and Theme.c.accent or c.ringColor)
		end, 60)
	end,
	stop = function() if ring then ring.destroy() end end,
})

-- GRAB AIMBOT ------------------------------------------------------------------------------------------------------------------------
Features.add({
	id = "grabaim", page = "aim", section = "Grab", name = "Grab aimbot",
	desc = "Puts your crosshair on the target so your grab lands",
	long = "While you aren't holding anything, the camera is pulled onto the target (only inside your reach, so the game's own grab can hit). Hold the key, or leave it on None for always.",
	keywords = "aimbot aim assist camera lock grab",
	settings = {
		{ key = "hold", type = "keybind", name = "Only while held (none = always)", default = "None" },
		{ key = "smooth", type = "slider", name = "Smoothness", min = 0, max = 95, step = 5, suffix = "%", default = 55 },
		{ key = "reachOnly", type = "toggle", name = "Only targets inside your reach", default = true },
	},
	status = function(c) return c.enabled and (c.smooth .. "%") or "" end,
	start = function(c)
		Scheduler.camera("grabaim", function(dt)
			if not c.enabled or State.menuOpen or Keys.typing() then return end
			if c.hold ~= "None" and not Keys.isDown(c.hold) then return end
			if Hand.anyHeld() then return end
			local t = Aim.target
			if not t then return end
			local cam = workspace.CurrentCamera
			local pos = Aim.aimPoint(t)
			if c.reachOnly and (pos - cam.CFrame.Position).Magnitude > Net.reach() + 1 then return end
			local want = CFrame.lookAt(cam.CFrame.Position, pos)
			local a = 1 - (c.smooth / 100)
			a = 1 - (1 - a) ^ (dt * 60) -- frame-rate independent
			cam.CFrame = cam.CFrame:Lerp(want, math.clamp(a, 0.02, 1))
		end)
	end,
})

-- TRIGGER GRAB -----------------------------------------------------------------------------------------------------------------------
local function rayHitsPlayer()
	local cam = workspace.CurrentCamera.CFrame
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	p.FilterDescendantsInstances = { lp.Character, workspace.CurrentCamera }
	local hit = workspace:Raycast(cam.Position, cam.LookVector * Net.reach(), p)
	if not hit then return nil end
	local plr = F.ownerOf(hit.Instance)
	return plr
end
Features.add({
	id = "triggergrab", page = "aim", section = "Grab", name = "Trigger grab",
	desc = "Grabs the moment your crosshair is on someone in reach",
	long = "Clicks for you when the game's own grab ray (camera centre, your reach) is on a player. Pair it with Grab aimbot.",
	keywords = "trigger auto grab click",
	settings = {
		{ key = "delay", type = "slider", name = "Delay", min = 0, max = 300, step = 10, suffix = " ms", default = 40 },
		{ key = "friends", type = "toggle", name = "Not on friends", default = true },
	},
	start = function(c)
		local onSince
		Scheduler.heartbeat("triggergrab", function()
			if not c.enabled or State.menuOpen or Keys.typing() or Hand.anyHeld() then onSince = nil; return end
			local plr = rayHitsPlayer()
			if not plr or (c.friends and Grab.isFriend(plr)) then onSince = nil; return end
			local now = os.clock()
			onSince = onSince or now
			if now - onSince >= c.delay / 1000 then
				onSince = nil
				if mouse1click then pcall(mouse1click)
				elseif mouse1press then pcall(mouse1press); task.delay(0.03, function() pcall(mouse1release) end) end
			end
		end, 60)
	end,
})

-- SILENT GRAB ------------------------------------------------------------------------------------------------------------------------
local function throwHeld(power)
	local p = Hand.part
	if not p then return end
	local vel = Grab.throwVel(p.Position, power, 30)
	Hand.throw(vel, Vector3.new(math.random(-40, 40), 80, math.random(-40, 40)))
end
Features.add({
	id = "silentgrab", page = "aim", section = "Grab", name = "Silent grab",
	desc = "One key: grab the target from far away, again to throw",
	long = "Press the key: grabs the FOV target (or whatever is under your crosshair) with the script's own grab, from well past the game's reach. Press again to throw it (at your target with Throw aim). Drop key lets go. I / O move it closer / further.",
	keywords = "silent grab long range reach throw key",
	settings = {
		{ key = "key", type = "keybind", name = "Grab / throw key", default = "Q" },
		{ key = "drop", type = "keybind", name = "Drop key", default = "X" },
		{ key = "power", type = "slider", name = "Throw speed", min = 100, max = 4000, step = 50, suffix = " studs/s", default = 900 },
		{ key = "toys", type = "toggle", name = "Grab toys under the crosshair when no player is in FOV", default = true },
		{ key = "toyRange", type = "slider", name = "Toy grab range", min = 20, max = 400, step = 10, suffix = " studs", default = 150 },
	},
	status = function(c)
		if not c.enabled then return "" end
		return Hand.part and ("holding " .. Hand.part.Name) or "ready"
	end,
	start = function(c)
		maid:give(U.UIS.InputBegan:Connect(function(i, gpe)
			if gpe or not c.enabled or Keys.typing() or State.menuOpen then return end
			if Keys.matches(i, c.drop) and Hand.part then Hand.drop(); return end
			if Hand.part and i.KeyCode == Enum.KeyCode.I then Hand.setDist(Hand.dist - 3); return end
			if Hand.part and i.KeyCode == Enum.KeyCode.O then Hand.setDist(Hand.dist + 3); return end
			if not Keys.matches(i, c.key) then return end
			if Hand.part then throwHeld(c.power); return end
			local t = Aim.target or Aim.pick()
			local part = t and t.root
			if not part and c.toys then part = Hand.crosshairPart(c.toyRange) end
			if not part then State.notify("Nothing to grab", "warn", 1.2); return end
			task.spawn(function()
				local ok, why = Hand.grab(part)
				if not ok then State.notify(tostring(why), "bad", 2.5) end
			end)
		end))
	end,
	onToggle = function(on) if not on then Hand.drop() end end,
})

-- THROW AIM --------------------------------------------------------------------------------------------------------------------------
local acfg
Features.add({
	id = "throwaim", page = "aim", section = "Throw", name = "Throw aim",
	desc = "Your throws curve onto the target",
	long = "Strength and Silent grab throws are solved as a real arc (workspace gravity) onto the target, leading where they're running. If the speed can't reach them it throws along the camera.",
	keywords = "throw aim prediction ballistic lead arc",
	settings = {
		{ key = "lead", type = "toggle", name = "Lead moving targets", default = true },
		{ key = "range", type = "slider", name = "Max target distance", min = 20, max = 1000, step = 10, suffix = " studs", default = 300 },
	},
	start = function(c)
		acfg = c
		Grab.setAimHook(function(from, speed)
			if not c.enabled then return nil end
			local t = Aim.target or Aim.pick(c.range)
			if not t then return nil end
			local pos = Aim.aimPoint(t)
			if (pos - from).Magnitude > c.range then return nil end
			return Hand.solve(from, pos, speed, c.lead and t.root.AssemblyLinearVelocity or nil)
		end)
	end,
	stop = function() Grab.setAimHook(nil) end,
})

-- TRAJECTORY -------------------------------------------------------------------------------------------------------------------------
local dots = {}
local folder
local function dot(i)
	local d = dots[i]
	if d then return d end
	d = Instance.new("Part")
	d.Name = "ScrdsxArc"
	d.Shape = Enum.PartType.Ball
	d.Size = Vector3.new(0.35, 0.35, 0.35)
	d.Anchored, d.CanCollide, d.CanQuery, d.CanTouch, d.CastShadow = true, false, false, false, false
	d.Material = Enum.Material.Neon
	d.Parent = folder
	dots[i] = d
	return d
end
local function hideDots(from)
	for i = from, #dots do if dots[i].Transparency ~= 1 then dots[i].Transparency = 1 end end
end
Features.add({
	id = "trajectory", page = "aim", section = "Throw", name = "Trajectory",
	desc = "Shows where the thing you hold will land",
	long = "While you hold something (either grab), dots show the arc your throw will take at your Strength / Silent grab speed, aimed or not. Only you see them.",
	keywords = "trajectory arc preview prediction",
	settings = {
		{ key = "points", type = "slider", name = "Dots", min = 8, max = 60, step = 2, default = 28 },
		{ key = "color", type = "color", name = "Colour", default = Color3.fromRGB(230, 232, 238) },
	},
	start = function(c)
		folder = U.new("Folder", { Name = "ScrdsxArc", Parent = workspace.CurrentCamera })
		Scheduler.render("trajectory", function()
			local held = c.enabled and Hand.anyHeld()
			if not held then hideDots(1); return end
			local ours = Hand.part ~= nil
			local strength = Features.byId.strength.cfg
			local speed = ours and Features.byId.silentgrab.cfg.power or (strength.enabled and strength.power or 100)
			local vel, aimed = Grab.throwVel(held.Position, speed, ours and 30 or (strength.enabled and strength.lift or 0))
			local flight = math.clamp(250 / math.max(speed, 1), 0.6, 3)
			local pts = Hand.arc(held.Position, vel, c.points, flight / c.points)
			local col = aimed and Theme.c.accent or c.color
			for i, p in ipairs(pts) do
				local d = dot(i)
				d.CFrame = CFrame.new(p)
				local tr = 0.15 + (i / #pts) * 0.6
				if d.Transparency ~= tr then d.Transparency = tr end
				if d.Color ~= col then d.Color = col end
			end
			hideDots(#pts + 1)
		end, 30)
	end,
	onToggle = function(on) if not on then hideDots(1) end end,
	stop = function() if folder then folder:Destroy(); folder = nil end; table.clear(dots) end,
})

Features.onUnload(function() maid:clean() end)

local _ = acfg
return Aim
