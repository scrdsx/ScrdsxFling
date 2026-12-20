-- Builder: lays your toys out in shapes and keeps them there (walls, floors, stairs, towers, rings, domes, pyramids, a bridge to
-- where you look, a cage round a player that can follow them), with a see-through preview at the crosshair and saved builds.
-- Toy storm: your free toys orbit / ram / rain on a player. Toy magnet: everything you've spawned comes to you.
-- All of it drives toys through toys/puppet.
local U = __import("core/util")
local Config = __import("core/config")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local State = __import("core/state")
local F = __import("game/ftap")
local TD = __import("game/toydata")
local Puppet = __import("toys/puppet")
local Theme = __import("ui/theme")
local Keys = __import("core/keys")
local Maid = __import("core/maid")

local lp = U.lp
local maid = Maid.new()
local Build = { builds = {} }
local BUILD_DIR = U.DIR .. "/builds"

-- LAYOUTS ----------------------------------------------------------------------------------------------------------------------------
-- each returns a list of CFrames relative to the origin (origin = ground point, -Z = away from you). cell = toy size * spacing.
local SHAPES = { "Wall", "Floor", "Stairs", "Tower", "Ring", "Dome", "Ball", "Pyramid", "Bridge to crosshair", "Cage" }
local function layout(c, cell, origin)
	local out = {}
	local W, H = c.width, c.height
	local s = c.shape
	if s == "Wall" then
		for y = 0, H - 1 do
			for x = 0, W - 1 do out[#out + 1] = CFrame.new((x - (W - 1) / 2) * cell.X, (y + 0.5) * cell.Y, 0) end
		end
	elseif s == "Floor" then
		for z = 0, H - 1 do
			for x = 0, W - 1 do out[#out + 1] = CFrame.new((x - (W - 1) / 2) * cell.X, cell.Y * 0.5, -z * cell.Z) end
		end
	elseif s == "Stairs" then
		for i = 0, H - 1 do
			for x = 0, W - 1 do out[#out + 1] = CFrame.new((x - (W - 1) / 2) * cell.X, (i + 0.5) * cell.Y, -i * cell.Z) end
		end
	elseif s == "Tower" then
		-- hollow square, W per side; each side is turned to face out
		local half = W * cell.X / 2
		for y = 0, H - 1 do
			for side = 0, 3 do
				local rot = CFrame.Angles(0, side * math.pi / 2, 0)
				for x = 0, W - 1 do
					out[#out + 1] = rot * CFrame.new((x - (W - 1) / 2) * cell.X, (y + 0.5) * cell.Y, -half)
				end
			end
		end
	elseif s == "Ring" then
		local n = c.count
		local r = math.max(n * cell.X / (2 * math.pi), 2)
		for i = 0, n - 1 do
			local a = i / n * math.pi * 2
			out[#out + 1] = CFrame.new(0, cell.Y * 0.5, -r) * CFrame.new(math.sin(a) * r, 0, math.cos(a) * r) * CFrame.Angles(0, a, 0)
		end
	elseif s == "Dome" or s == "Ball" then
		local n = c.count
		local area = n * cell.X * cell.Y * (s == "Dome" and 2 or 1)
		local r = math.max(math.sqrt(area / (4 * math.pi)), 2.5)
		local golden = math.pi * (3 - math.sqrt(5))
		local total = s == "Dome" and n * 2 or n
		local centre = Vector3.new(0, s == "Dome" and 0 or r, -r)
		for i = 0, total - 1 do
			local y = 1 - (i / math.max(total - 1, 1)) * 2
			if s == "Ball" or y >= 0 then
				local rad = math.sqrt(math.max(0, 1 - y * y))
				local a = golden * i
				local p = centre + Vector3.new(math.cos(a) * rad, y, math.sin(a) * rad) * r
				out[#out + 1] = CFrame.lookAt(p, centre)
				if #out >= n then break end
			end
		end
	elseif s == "Pyramid" then
		local lvl = 0
		for size = W, 1, -1 do
			for z = 0, size - 1 do
				for x = 0, size - 1 do
					out[#out + 1] = CFrame.new((x - (size - 1) / 2) * cell.X, (lvl + 0.5) * cell.Y, -(z + (W - size) / 2) * cell.Z - W * cell.Z / 2)
				end
			end
			lvl = lvl + 1
		end
	elseif s == "Bridge to crosshair" then
		local me = F.root()
		if me and origin then
			local from = me.Position - Vector3.new(0, 3, 0)
			local to = origin.Position
			local d = to - from
			local n = math.max(1, math.ceil(d.Magnitude / cell.Z))
			local rel = origin:Inverse()
			for i = 0, n - 1 do
				local p = from + d * ((i + 0.5) / n)
				for x = 0, W - 1 do
					local cf = CFrame.lookAt(p, p + d) * CFrame.new((x - (W - 1) / 2) * cell.X, 0, 0)
					out[#out + 1] = rel * cf
				end
			end
		end
	elseif s == "Cage" then
		-- 4 walls + roof round a 1 x 1 cell centre (the origin is the caged player's feet)
		local inner = math.max(cell.X, 4)
		local n = math.max(2, math.ceil(inner / cell.X) + 1)
		local half = n * cell.X / 2
		local rows = math.max(2, math.ceil(7 / cell.Y))
		for y = 0, rows - 1 do
			for side = 0, 3 do
				local rot = CFrame.Angles(0, side * math.pi / 2, 0)
				for x = 0, n - 1 do out[#out + 1] = rot * CFrame.new((x - (n - 1) / 2) * cell.X, (y + 0.5) * cell.Y - 3, -half) end
			end
		end
		for z = 0, n - 1 do
			for x = 0, n - 1 do
				out[#out + 1] = CFrame.new((x - (n - 1) / 2) * cell.X, rows * cell.Y - 3 + cell.Y * 0.5, (z - (n - 1) / 2) * cell.Z)
			end
		end
	end
	return out
end

-- the origin at the crosshair: on the ground point you look at, facing away from you (yaw only), turned by `turn`
local function crosshairOrigin(turn)
	local cam = workspace.CurrentCamera.CFrame
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	local ex = { lp.Character, workspace.CurrentCamera }
	local mine = __import("game/net").myToys()
	if mine then ex[#ex + 1] = mine end
	p.FilterDescendantsInstances = ex
	local hit = workspace:Raycast(cam.Position, cam.LookVector * 300, p)
	local pos = hit and hit.Position or (cam.Position + cam.LookVector * 30)
	local look = Vector3.new(cam.LookVector.X, 0, cam.LookVector.Z)
	look = look.Magnitude > 0.01 and look.Unit or Vector3.new(0, 0, -1)
	return CFrame.lookAt(pos, pos + look) * CFrame.Angles(0, math.rad(turn or 0), 0)
end

local function toyCell(name, spacing)
	-- a toy of that name if you have one (real size), else a 2-stud guess
	for _, m in ipairs(Puppet.mine()) do
		if m.Name == name then
			local e = Puppet.entry(m)
			if e then return e.size * spacing, e end
		end
	end
	return Vector3.new(2, 2, 2) * spacing, nil
end

-- PREVIEW ----------------------------------------------------------------------------------------------------------------------------
local ghosts, gfolder = {}, nil
local function ghost(i)
	local g = ghosts[i]
	if g then return g end
	g = Instance.new("Part")
	g.Name = "ScrdsxBuildGhost"
	g.Anchored, g.CanCollide, g.CanQuery, g.CanTouch, g.CastShadow = true, false, false, false, false
	g.Material = Enum.Material.ForceField
	g.Parent = gfolder
	ghosts[i] = g
	return g
end
local function hideGhosts(from)
	for i = from, #ghosts do if ghosts[i].Transparency ~= 1 then ghosts[i].Transparency = 1 end end
end

-- BUILDS -----------------------------------------------------------------------------------------------------------------------------
-- build = { id, ctl, rel = { CFrame }, origin = CFrame, follow = player | nil, toy, shape }
local nextId = 0
local bcfg -- the Builder's settings
local function startBuild(toy, rel, origin, follow, label)
	nextId = nextId + 1
	local b = { id = "build" .. nextId, rel = rel, origin = origin, follow = follow, toy = toy, label = label }
	b.ctl = Puppet.new(b.id, { solid = true })
	local have = Puppet.free(b.id, toy, not bcfg or bcfg.world)
	local list = {}
	for i = 1, math.min(#have, #rel) do list[i] = have[i] end
	b.ctl:set(list)
	b.ctl:drive(function(i, e)
		local cf = b.rel[i]
		if not cf then return nil end
		local o = b.origin
		if b.follow then
			local r = b.follow.Character and b.follow.Character:FindFirstChild("HumanoidRootPart")
			if r then o = CFrame.new(r.Position) * CFrame.Angles(0, select(2, b.origin:ToEulerAnglesYXZ()), 0) end
		end
		return Puppet.flat(e, o * cf)
	end)
	Build.builds[#Build.builds + 1] = b
	local missing = #rel - #list
	if missing > 0 then
		b.spawning = true
		task.spawn(function()
			-- out of room: delete spare toys of yours first (Toy tools > Delete spare toys), then spawn the rest
			if Config.get("toymagnet", "autoDelete") ~= false then Puppet.makeRoom(toy, missing) end
			local got, why = Puppet.spawn(toy, missing)
			if #got > 0 then b.ctl:add(got) end
			if why then State.notify("Builder: " .. tostring(why) .. (" (%d/%d toys)"):format(#b.ctl.list, #rel), "warn", 4) end
			task.wait(4)
			b.spawning = false
		end)
	end
	State.notify(("Building <b>%s</b>: %d toys"):format(label, #rel), "good", 2)
	return b
end

-- keep builds whole: toys that got destroyed or stolen for good are replaced (free ones first, then spawned)
local topping = false
Scheduler.heartbeat("builds.topup", function()
	if topping then return end
	for _, b in ipairs(Build.builds) do
		local missing = #b.rel - #b.ctl.list
		if missing > 0 then
			local add = {}
			for _, m in ipairs(Puppet.free(b.id, b.toy, not bcfg or bcfg.world)) do
				if #add >= missing then break end
				if not table.find(b.ctl.list, m) then add[#add + 1] = m end
			end
			if #add > 0 then b.ctl:add(add) end
			missing = missing - #add
			if missing > 0 and not b.spawning then
				b.spawning, topping = true, true
				task.spawn(function()
					if Config.get("toymagnet", "autoDelete") ~= false then Puppet.makeRoom(b.toy, missing) end
					local got = Puppet.spawn(b.toy, missing)
					if #got > 0 then b.ctl:add(got) end
					task.wait(4)
					b.spawning, topping = false, false
				end)
				return
			end
		end
	end
end, 0.5)

function Build.releaseAll()
	for _, b in ipairs(Build.builds) do b.ctl:release() end
	table.clear(Build.builds)
end

local function lastBuild() return Build.builds[#Build.builds] end

-- SAVE / LOAD ------------------------------------------------------------------------------------------------------------------------
local function cfToArr(cf) return { cf:GetComponents() } end
local function arrToCf(a) return CFrame.new(table.unpack(a)) end
local function saveBuild(name)
	local b = lastBuild()
	if not b then return false, "build something first" end
	if not (writefile and makefolder) then return false, "executor can't write files" end
	U.ensureDir(BUILD_DIR)
	local data = { toy = b.toy, shape = b.label, rel = {} }
	for i, cf in ipairs(b.rel) do data.rel[i] = cfToArr(cf) end
	local file = BUILD_DIR .. "/" .. name:gsub("[^%w%-_ ]", "") .. ".json"
	local ok, err = pcall(writefile, file, U.Http:JSONEncode(data))
	return ok, ok and file or tostring(err)
end
local function listBuilds()
	local out = {}
	if not (listfiles and isfolder) then return out end
	local ok, files = pcall(function() return isfolder(BUILD_DIR) and listfiles(BUILD_DIR) or {} end)
	if not ok then return out end
	for _, f in ipairs(files) do
		local n = f:match("([^/\\]+)%.json$")
		if n then out[#out + 1] = n end
	end
	table.sort(out)
	return out
end
local function loadBuild(name, turn)
	if not readfile then return false, "executor can't read files" end
	local ok, raw = pcall(readfile, BUILD_DIR .. "/" .. name .. ".json")
	if not ok then return false, "no such build" end
	local ok2, data = pcall(U.Http.JSONDecode, U.Http, raw)
	if not ok2 or type(data) ~= "table" or type(data.rel) ~= "table" then return false, "broken file" end
	local rel = {}
	for i, a in ipairs(data.rel) do rel[i] = arrToCf(a) end
	startBuild(data.toy, rel, crosshairOrigin(turn), nil, name)
	return true
end

-- TARGET -----------------------------------------------------------------------------------------------------------------------------
local function pickTarget()
	local name = Config.get("target", "player")
	local plr = name and U.Players:FindFirstChild(name)
	if plr and plr ~= lp then return plr end
	local okA, Aim = pcall(__import, "aim/aim")
	if okA and Aim and Aim.target then return Aim.target.plr end
	return nil
end

-- BUILDER FEATURE --------------------------------------------------------------------------------------------------------------------
Features.add({
	id = "builder", page = "toys", section = "Builder", name = "Builder",
	desc = "Walls, stairs, towers, domes, bridges and cages out of toys",
	long = "Pick a shape and a toy, aim, press Build: it spawns the toys it needs and holds them in place for as long as the build is up (taken toys get claimed back). Preview shows the ghost of the build at your crosshair. Cage traps the Players-tab target (or your Aim target) and can follow them. Builds far from you are harder to hold: the claim grab is reach-limited.",
	keywords = "build builder wall stairs tower dome ring pyramid bridge cage platform save load",
	settings = {
		{ key = "shape", type = "choice", name = "Shape", options = SHAPES, default = "Wall" },
		{ key = "toy", type = "choice", name = "Toy", options = function() return TD.names(true) end, label = TD.pretty, default = "PalletLightBrown" },
		{ key = "width", type = "slider", name = "Width", min = 1, max = 12, step = 1, default = 4 },
		{ key = "height", type = "slider", name = "Height / depth / steps", min = 1, max = 16, step = 1, default = 3 },
		{ key = "count", type = "slider", name = "Toys (ring / dome / ball)", min = 4, max = 60, step = 1, default = 16 },
		{ key = "spacing", type = "slider", name = "Spacing", min = 0.6, max = 2.5, step = 0.05, suffix = "x", default = 1 },
		{ key = "turn", type = "slider", name = "Turn", min = 0, max = 345, step = 15, suffix = "°", default = 0 },
		{ key = "preview", type = "toggle", name = "Preview at crosshair", default = true },
		{ key = "world", type = "toggle", name = "Use loose map toys of that kind too", default = true },
		{ key = "follow", type = "toggle", name = "Cage follows the player", default = true },
		{ key = "key", type = "keybind", name = "Build key", default = "None" },
		{ type = "button", name = "Build at crosshair", run = function(c) Build.build(c) end },
		{ type = "button", name = "Cage the target", run = function(c, ctx)
			local plr = pickTarget()
			if not plr then ctx.notify("Pick someone on the Players tab first", "warn", 2.5); return end
			local r = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
			if not r then ctx.notify("They have no character", "warn", 2); return end
			local cell = toyCell(c.toy, c.spacing)
			local shape = c.shape
			c.shape = "Cage"
			local rel = layout(c, cell)
			c.shape = shape
			startBuild(c.toy, rel, CFrame.new(r.Position), c.follow and plr or nil, "Cage on " .. plr.DisplayName)
		end },
		{ type = "button", name = "Undo last build", run = function(_, ctx)
			local b = table.remove(Build.builds)
			if b then b.ctl:release(); ctx.notify("Let go of " .. b.label, "info", 2) end
		end },
		{ type = "button", name = "Let go of every build", danger = true, run = function(_, ctx) Build.releaseAll(); ctx.notify("Released every build", "info", 2) end },
		{ type = "header", name = "Saved builds" },
		{ key = "saveName", type = "text", name = "Save as", placeholder = "my fort", default = "" },
		{ type = "button", name = "Save last build", run = function(c, ctx)
			local name = c.saveName ~= "" and c.saveName or ("build " .. os.date("%H%M%S"))
			local ok, res = saveBuild(name)
			ctx.notify(ok and ("Saved to " .. res) or res, ok and "good" or "bad", 3)
		end },
		{ key = "load", type = "choice", name = "Saved", options = listBuilds, default = "" },
		{ type = "button", name = "Load at crosshair", run = function(c, ctx)
			if c.load == "" then ctx.notify("Pick a saved build", "warn", 2); return end
			local ok, why = loadBuild(c.load, c.turn)
			if not ok then ctx.notify(why, "bad", 3) end
		end },
		{ type = "info", name = "Up now", get = function()
			if #Build.builds == 0 then return "nothing built" end
			local parts = {}
			for _, b in ipairs(Build.builds) do parts[#parts + 1] = ("%s %d/%d"):format(b.label, b.ctl.owned, #b.rel) end
			return table.concat(parts, "\n")
		end },
	},
	status = function(c) return c.enabled and (#Build.builds .. " up") or "" end,
	start = function(c)
		bcfg = c
		gfolder = U.new("Folder", { Name = "ScrdsxBuildGhosts", Parent = workspace.CurrentCamera })
		Scheduler.render("builder.preview", function()
			if not (c.enabled and c.preview) or c.shape == "Cage" then hideGhosts(1); return end
			local cell, e = toyCell(c.toy, c.spacing)
			local origin = crosshairOrigin(c.turn)
			local rel = layout(c, cell, origin)
			local size = e and e.size or Vector3.new(2, 2, 2)
			for i, cf in ipairs(rel) do
				local g = ghost(i)
				g.Size = size
				g.CFrame = origin * cf
				if g.Transparency ~= 0.55 then g.Transparency = 0.55 end
				g.Color = Theme.c.accent
			end
			hideGhosts(#rel + 1)
		end, 20)
		maid:give(U.UIS.InputBegan:Connect(function(i, gpe)
			if gpe or not c.enabled or State.menuOpen or Keys.typing() then return end
			if Keys.matches(i, c.key) then Build.build(c) end
		end))
	end,
	onToggle = function(on) if not on then hideGhosts(1) end end,
	stop = function()
		Build.releaseAll()
		if gfolder then gfolder:Destroy(); gfolder = nil end
		table.clear(ghosts)
	end,
})

function Build.build(c)
	local cell = toyCell(c.toy, c.spacing)
	local origin = crosshairOrigin(c.turn)
	local rel = layout(c, cell, origin)
	if #rel == 0 then State.notify("Nothing to build", "warn", 2); return end
	local room = TD.room(c.toy)
	local have = #Puppet.free("x", c.toy, c.world)
	if room and room + have < #rel and Config.get("toymagnet", "autoDelete") == false then
		State.notify(("That needs %d toys; you have %d and room for %d more (turn on Delete spare toys)"):format(#rel, have, room), "warn", 4)
	end
	startBuild(c.toy, rel, origin, nil, c.shape)
end

-- TOY STORM --------------------------------------------------------------------------------------------------------------------------
local storm = Puppet.new("storm", { solid = true })
local stormT = 0
Features.add({
	id = "toystorm", page = "toys", section = "Attack", name = "Toy storm",
	desc = "Your toys orbit, ram or rain on a player",
	long = "Every free toy you've spawned goes after the Players-tab target (or your Aim target): Orbit spins them round the player fast enough to knock them flying, Ram fires them straight through, Rain drops them from above, Crush squeezes them in. No player grab, so none of the grab flags.",
	keywords = "toy storm orbit ram rain attack fling toys",
	settings = {
		{ key = "mode", type = "choice", name = "Mode", options = { "Orbit", "Ram", "Rain", "Crush" }, default = "Orbit" },
		{ key = "speed", type = "slider", name = "Speed", min = 20, max = 600, step = 10, suffix = " studs/s", default = 160 },
		{ key = "radius", type = "slider", name = "Orbit radius", min = 2, max = 20, step = 0.5, suffix = " studs", default = 5 },
		{ key = "max", type = "slider", name = "Max toys", min = 1, max = 60, step = 1, default = 20 },
		{ type = "info", name = "Toys", get = function() return ("%d in the storm, %d held"):format(#storm.list, storm.owned) end },
	},
	status = function(c) return c.enabled and (c.mode .. " " .. storm.owned) or "" end,
	start = function(c)
		local lastSet = 0
		Scheduler.heartbeat("toystorm", function(dt)
			if not c.enabled then return end
			stormT = stormT + dt
			local plr = pickTarget()
			local r = plr and plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
			if not r then storm:drive(nil); return end
			if os.clock() - lastSet > 1 then
				lastSet = os.clock()
				local list = Puppet.free("storm")
				while #list > c.max do table.remove(list) end
				storm:set(list)
			end
			local tp = r.Position
			local mode = c.mode
			storm:drive(function(i, e, n)
				local p = e.root.Position
				if mode == "Orbit" then
					local a = stormT * c.speed / math.max(c.radius, 1) + i / n * math.pi * 2
					local want = tp + Vector3.new(math.cos(a) * c.radius, math.sin(stormT * 3 + i) * 1.5, math.sin(a) * c.radius)
					local tangent = Vector3.new(-math.sin(a), 0, math.cos(a)) * c.speed
					return CFrame.new(want), tangent, Vector3.new(0, 40, 0)
				elseif mode == "Ram" then
					local d = tp - p
					if d.Magnitude < 3 then return nil end
					return CFrame.new(p), d.Unit * c.speed, Vector3.new(30, 30, 0)
				elseif mode == "Rain" then
					local a = i * 2.399
					local over = tp + Vector3.new(math.cos(a) * 3, 25 + (i % 5) * 4, math.sin(a) * 3)
					if p.Y < tp.Y - 2 or (p - over).Magnitude > 60 then return CFrame.new(over), Vector3.new(0, -c.speed, 0) end
					return nil
				else -- Crush
					local a = i / n * math.pi * 2
					local rr = 1.5 + math.abs(math.sin(stormT * 4)) * c.radius
					return CFrame.lookAt(tp + Vector3.new(math.cos(a) * rr, (i % 3 - 1) * 1.5, math.sin(a) * rr), tp), (tp - p) * 6
				end
			end)
		end, 60)
	end,
	onToggle = function(on) if not on then storm:release() end end,
	stop = function() storm:release() end,
})

-- BOMB RAIN --------------------------------------------------------------------------------------------------------------------------
-- bombs are toys (BombEvents.BombReplicator in the dump: explode on impact over ~20 studs/s, radius ~10, some destroy themselves).
-- Spawn them, claim them, park them above the target, then drive them down hard.
local BOMBS = { "BombMissile", "BombBalloon", "BombDarkMatter", "FireworkMissile", "FireworkSmokeBomb" }
local bombs = Puppet.new("bombs", { solid = true })
local bombPhase = {}
Features.add({
	id = "bombrain", page = "toys", section = "Attack", name = "Bomb rain",
	desc = "Spawns bombs over your target and slams them down",
	long = "Spawns the bomb toy you pick (you have to own it), parks each one above the Players-tab / Aim target and fires it straight down so it blows up on them. Keeps going while it's on, deleting spare toys for room if Toy tools allows it.",
	keywords = "bomb explode explosion rain missile nuke",
	settings = {
		{ key = "bomb", type = "choice", name = "Bomb", options = BOMBS, label = TD.pretty, default = "BombMissile" },
		{ key = "count", type = "slider", name = "Bombs at once", min = 1, max = 12, step = 1, default = 4 },
		{ key = "height", type = "slider", name = "Drop height", min = 8, max = 80, step = 2, suffix = " studs", default = 24 },
		{ key = "speed", type = "slider", name = "Drop speed", min = 30, max = 400, step = 10, suffix = " studs/s", default = 160 },
	},
	status = function(c) return c.enabled and (c.bomb .. " " .. bombs.owned) or "" end,
	start = function(c)
		local spawning = false
		Scheduler.heartbeat("bombrain", function()
			if not c.enabled then return end
			local plr = pickTarget()
			local r = plr and plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
			if not r then bombs:drive(nil); return end
			-- keep `count` bombs in play
			local list = {}
			for _, m in ipairs(bombs.list) do if m.Parent then list[#list + 1] = m end end
			for _, m in ipairs(Puppet.free("bombs", c.bomb)) do
				if #list >= c.count then break end
				if not table.find(list, m) then list[#list + 1] = m end
			end
			bombs:set(list)
			if #list < c.count and not spawning then
				spawning = true
				task.spawn(function()
					if Config.get("toymagnet", "autoDelete") ~= false then Puppet.makeRoom(c.bomb, c.count - #list) end
					local _, why = Puppet.spawn(c.bomb, c.count - #list, function() return not c.enabled end)
					if why then State.notify("Bomb rain: " .. tostring(why), "warn", 3) end
					task.wait(1)
					spawning = false
				end)
			end
			local tp = r.Position
			bombs:drive(function(i, e, n)
				local a = i / math.max(n, 1) * math.pi * 2
				local over = tp + Vector3.new(math.cos(a) * 2, c.height, math.sin(a) * 2)
				local ph = bombPhase[e.model] or "park"
				if ph == "park" then
					if (e.root.Position - over).Magnitude < 3 then bombPhase[e.model] = "drop" end
					return CFrame.lookAt(over, tp)
				end
				if e.root.Position.Y < tp.Y - 6 then bombPhase[e.model] = "park" end
				return CFrame.lookAt(e.root.Position, tp), (tp - e.root.Position).Unit * c.speed
			end)
		end, 30)
	end,
	onToggle = function(on) if not on then bombs:release(); table.clear(bombPhase) end end,
	stop = function() bombs:release() end,
})

-- MAGNET / CLEAN-UP ------------------------------------------------------------------------------------------------------------------
local magnet = Puppet.new("magnet")
Features.add({
	id = "toymagnet", page = "toys", section = "Spawn", name = "Toy tools", toggle = false,
	desc = "Bring all your toys to you, or let go of everything",
	long = "Magnet pulls every free toy you've spawned into a neat pile in front of you (handy before a build). Let go of everything stops the rig, builds, storm and pins from holding toys.",
	keywords = "magnet bring toys pile release",
	settings = {
		{ key = "autoDelete", type = "toggle", name = "Delete spare toys when the limit is full", default = true },
		{ type = "button", name = "Magnet: bring my toys", run = function(_, ctx)
			local list = Puppet.free("magnet")
			if #list == 0 then ctx.notify("No free toys", "warn", 2); return end
			magnet:set(list)
			local origin = crosshairOrigin(0)
			local me = F.root()
			if me then origin = CFrame.new(me.Position + me.CFrame.LookVector * 8 - Vector3.new(0, 2, 0)) * me.CFrame.Rotation end
			local cols = math.ceil(math.sqrt(#list))
			magnet:drive(function(i, e)
				local x, z = (i - 1) % cols, math.floor((i - 1) / cols)
				return Puppet.flat(e, origin * CFrame.new((x - (cols - 1) / 2) * 3, e.size.Y / 2 + 0.5, -z * 3))
			end)
			ctx.notify(("Pulling %d toys"):format(#list), "good", 2)
			task.delay(3, function() magnet:release() end)
		end },
		{ type = "button", name = "Let go of everything", danger = true, run = function(_, ctx)
			Build.releaseAll()
			Puppet.releaseAll()
			for _, id in ipairs({ "toyrig", "toystorm", "bombrain" }) do
				local f = Features.byId[id]
				if f and f.cfg.enabled then Config.set(id, "enabled", false) end
			end
			ctx.notify("Let go of every toy", "info", 2)
		end },
		{ type = "info", name = "Claims", get = function()
			return ("%d claimed, %d refused, %d spare toys deleted"):format(Puppet.stats.claims, Puppet.stats.fails, Puppet.stats.deleted or 0)
		end },
	},
})

Features.onUnload(function() maid:clean(); Build.releaseAll(); Puppet.releaseAll() end)

return Build
