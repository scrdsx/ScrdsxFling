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
-- A layout is a list of slots relative to the origin (origin = ground point, -Z = away from you):
--   slot = { cf, n = "Z" (standing panel, like a wall) | "Y" (lying tile, like a floor), gx, gy (grid position, for patterns) }
-- V is the cell of a standing panel (X along the wall, Y up, Z thickness), T the cell of a lying tile (X across, Y thickness, Z along).
-- Every toy is turned so its thinnest side faces out of the surface and its longest side runs along X: pallets make flush panels.
local SHAPES = { "Wall", "Floor", "Stairs", "Spiral stairs", "Tower", "House", "Ring wall", "Dome", "Ball", "Pyramid", "Bridge to crosshair", "Cage" }
local MIXES = { "One toy", "Two toys", "Three toys", "Any free toys" }
local PATTERNS = { "Alternate", "Checker", "Rows", "Columns", "Border", "Random" }
local ANIMS = { "Fly in", "Drop in", "Snap" }

local function layout(c, V, T, origin)
	local out = {}
	local function add(cf, n, gx, gy) out[#out + 1] = { cf = cf, n = n, gx = gx or #out, gy = gy or 0 } end
	local W, H, s = c.width, c.height, c.shape
	local rise = math.max(T.Y, 0.9)
	local function box(half, rows, door)
		-- four walls round the origin, each side facing out; door = leave a gap in the front (+Z) wall
		local doorRows = math.min(rows - 1, math.max(1, math.ceil(6 / V.Y)))
		for y = 0, rows - 1 do
			for side = 0, 3 do
				local rot = CFrame.Angles(0, side * math.pi / 2, 0)
				for x = 0, W - 1 do
					local gap = door and side == 2 and y < doorRows and math.abs(x - (W - 1) / 2) < 0.75
					if not gap then add(rot * CFrame.new((x - (W - 1) / 2) * V.X, (y + 0.5) * V.Y, -half), "Z", side * W + x, y) end
				end
			end
		end
	end
	local function roof(half, y0)
		local nx, nz = math.max(1, math.ceil(half * 2 / T.X)), math.max(1, math.ceil(half * 2 / T.Z))
		for z = 0, nz - 1 do
			for x = 0, nx - 1 do add(CFrame.new((x - (nx - 1) / 2) * T.X, y0 + T.Y * 0.5, (z - (nz - 1) / 2) * T.Z), "Y", x, z) end
		end
	end

	if s == "Wall" then
		for y = 0, H - 1 do
			for x = 0, W - 1 do add(CFrame.new((x - (W - 1) / 2) * V.X, (y + 0.5) * V.Y, 0), "Z", x, y) end
		end
	elseif s == "Floor" then
		for z = 0, H - 1 do
			for x = 0, W - 1 do add(CFrame.new((x - (W - 1) / 2) * T.X, T.Y * 0.5, -(z + 0.5) * T.Z), "Y", x, z) end
		end
	elseif s == "Stairs" then
		for i = 0, H - 1 do
			for x = 0, W - 1 do add(CFrame.new((x - (W - 1) / 2) * T.X, i * rise + T.Y * 0.5, -(i + 0.5) * T.Z), "Y", x, i) end
		end
	elseif s == "Spiral stairs" then
		-- c.count steps round a post in front of the crosshair, long side pointing out from the middle
		local rm = 1 + T.X / 2
		local da = T.Z / rm
		local centre = CFrame.new(0, 0, -(rm + T.X / 2 + 1))
		for i = 0, c.count - 1 do
			add(centre * CFrame.Angles(0, i * da, 0) * CFrame.new(rm, i * rise + T.Y * 0.5, 0), "Y", i, 0)
		end
	elseif s == "Tower" then
		box(W * V.X / 2 + V.Z / 2, H, false)
	elseif s == "House" then
		local half = W * V.X / 2 + V.Z / 2
		box(half, H, true)
		roof(half + V.Z / 2, H * V.Y)
	elseif s == "Ring wall" then
		local n = c.count
		local r = math.max(n * V.X / (2 * math.pi), 2)
		for y = 0, H - 1 do
			for i = 0, n - 1 do
				local a = i / n * math.pi * 2
				add(CFrame.new(math.sin(a) * r, (y + 0.5) * V.Y, math.cos(a) * r) * CFrame.Angles(0, a, 0), "Z", i, y)
			end
		end
	elseif s == "Dome" or s == "Ball" then
		local n = c.count
		local area = n * V.X * V.Y * (s == "Dome" and 2 or 1)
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
				add(CFrame.lookAt(p, centre), "Z", #out, math.floor((1 - y) * 4))
				if #out >= n then break end
			end
		end
	elseif s == "Pyramid" then
		local lvl = 0
		for size = W, 1, -1 do
			for z = 0, size - 1 do
				for x = 0, size - 1 do
					add(CFrame.new((x - (size - 1) / 2) * T.X, lvl * rise + T.Y * 0.5, -(z - (size - 1) / 2) * T.Z - W * T.Z / 2), "Y", x, lvl)
				end
			end
			lvl = lvl + 1
		end
	elseif s == "Bridge to crosshair" then
		local me = F.root()
		if me and origin then
			local from = me.Position - Vector3.new(0, 3, 0)
			local d = origin.Position - from
			local n = math.max(1, math.ceil(d.Magnitude / T.Z))
			local rel = origin:Inverse()
			for i = 0, n - 1 do
				local p = from + d * ((i + 0.5) / n)
				for x = 0, W - 1 do add(rel * CFrame.lookAt(p, p + d) * CFrame.new((x - (W - 1) / 2) * T.X, 0, 0), "Y", x, i) end
			end
		end
	elseif s == "Cage" then
		-- the origin is the caged player's feet; walls start a little below them
		local n = math.max(2, math.ceil(5 / V.X))
		local half = n * V.X / 2
		local rows = math.max(2, math.ceil(7 / V.Y))
		for y = 0, rows - 1 do
			for side = 0, 3 do
				local rot = CFrame.Angles(0, side * math.pi / 2, 0)
				for x = 0, n - 1 do add(rot * CFrame.new((x - (n - 1) / 2) * V.X, (y + 0.5) * V.Y - 3, -half), "Z", side * n + x, y) end
			end
		end
		roof(half, rows * V.Y - 3)
	end
	return out
end

-- turn a toy (bounding box `size`) into a panel: thinnest side along the surface normal, longest along X (mid if `flip`).
-- Returns the rotation (bounding box -> slot) and the turned size.
local function panel(size, normal, flip)
	local L = { { 1, size.X }, { 2, size.Y }, { 3, size.Z } }
	table.sort(L, function(a, b) return a[2] < b[2] end)
	local thin, mid, long = L[1], L[2], L[3]
	if flip then mid, long = long, mid end
	local N = normal == "Y" and Vector3.yAxis or Vector3.zAxis
	local M = normal == "Y" and Vector3.zAxis or Vector3.yAxis
	local dirs = {}
	dirs[long[1]], dirs[thin[1]], dirs[mid[1]] = Vector3.xAxis, N, M
	if dirs[1]:Cross(dirs[2]):Dot(dirs[3]) < 0 then dirs[mid[1]] = -M end
	local R = CFrame.fromMatrix(Vector3.zero, dirs[1], dirs[2], dirs[3])
	local ext = normal == "Y" and Vector3.new(long[2], thin[2], mid[2]) or Vector3.new(long[2], mid[2], thin[2])
	return R, ext
end

-- bounding box of one toy of that kind: one you have, one on the map, else a guess (then the preview says so)
local sizes = {}
local function kindSize(name)
	if sizes[name] then return sizes[name], true end
	for _, m in ipairs(Puppet.mine()) do
		if m.Name == name then
			local e = Puppet.entry(m)
			if e then sizes[name] = e.size; return e.size, true end
		end
	end
	for _, m in ipairs(Puppet.world(name)) do
		local e = Puppet.entry(m)
		if e then sizes[name] = e.size; return e.size, true end
	end
	return Vector3.new(4, 1, 4), false
end

-- which kinds a build uses. "Any free toys" = the kinds you have lying around (most first, nothing bigger than 14 studs), plus
-- the Toy setting as the one it spawns when they run out.
local anyCache, anyAt = nil, 0
local function freeKinds(world)
	if anyCache and os.clock() - anyAt < 1 then return anyCache end
	local count = {}
	for _, m in ipairs(Puppet.free("builder.scan", nil, world)) do count[m.Name] = (count[m.Name] or 0) + 1 end
	local list = {}
	for name, n in pairs(count) do
		local size = kindSize(name)
		if math.max(size.X, size.Y, size.Z) <= 14 then list[#list + 1] = { name = name, n = n } end
	end
	table.sort(list, function(a, b) return a.n > b.n end)
	anyCache, anyAt = list, os.clock()
	return list
end
local function kindsOf(c)
	local k = { c.toy }
	local function push(name) if name and name ~= "" and not table.find(k, name) then k[#k + 1] = name end end
	if c.mix == "Two toys" or c.mix == "Three toys" then push(c.toy2) end
	if c.mix == "Three toys" then push(c.toy3) end
	local avail
	if c.mix == "Any free toys" then
		k, avail = {}, {}
		for i, e in ipairs(freeKinds(c.world)) do
			if i > 4 then break end
			k[#k + 1] = e.name
			avail[e.name] = e.n
		end
		push(c.toy)
	end
	return k, avail
end

local function assign(slots, kinds, pattern, avail, spawnKind)
	local k = #kinds
	local mx, my = 0, 0
	for _, s in ipairs(slots) do mx, my = math.max(mx, s.gx), math.max(my, s.gy) end
	local rng = Random.new(1337)
	for i, s in ipairs(slots) do
		local idx = 1
		if k > 1 then
			if pattern == "Checker" then idx = (s.gx + s.gy) % k + 1
			elseif pattern == "Rows" then idx = s.gy % k + 1
			elseif pattern == "Columns" then idx = s.gx % k + 1
			elseif pattern == "Border" then
				local edge = s.gx == 0 or s.gx == mx or s.gy == 0 or s.gy == my
				idx = edge and 1 or (k >= 3 and ((s.gx + s.gy) % 2 == 0 and 2 or 3) or 2)
			elseif pattern == "Random" then idx = rng:NextInteger(1, k)
			else idx = (i - 1) % k + 1 end
		end
		s.kind = kinds[idx]
	end
	-- "Any free toys": don't ask for more of a kind than there is; the rest is the kind it can spawn
	if avail then
		local left = table.clone(avail)
		for _, s in ipairs(slots) do
			if (left[s.kind] or 0) > 0 then
				left[s.kind] = left[s.kind] - 1
			else
				local best, bn = nil, 0
				for name, n in pairs(left) do if n > bn then best, bn = name, n end end
				if best then s.kind = best; left[best] = bn - 1 else s.kind = spawnKind end
			end
		end
	end
end

-- everything a build (or its preview) needs: slots with their toy kind and turn, the kinds, and each kind's size
local function plan(c, origin, shape)
	local kinds, avail = kindsOf(c)
	local rot, V, T = {}, Vector3.zero, Vector3.zero
	local guessed = false
	for _, name in ipairs(kinds) do
		local size, real = kindSize(name)
		guessed = guessed or not real
		local Rz, ez = panel(size, "Z", c.flip)
		local Ry, ey = panel(size, "Y", c.flip)
		rot[name] = { Z = Rz, Y = Ry, size = size }
		V = Vector3.new(math.max(V.X, ez.X), math.max(V.Y, ez.Y), math.max(V.Z, ez.Z))
		T = Vector3.new(math.max(T.X, ey.X), math.max(T.Y, ey.Y), math.max(T.Z, ey.Z))
	end
	local cc = shape and setmetatable({ shape = shape }, { __index = c }) or c
	local slots = layout(cc, V * c.spacing, T * c.spacing, origin)
	assign(slots, kinds, c.pattern, avail, c.toy)
	for _, s in ipairs(slots) do s.R = rot[s.kind][s.n] end
	return slots, kinds, rot, guessed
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
local function kindColour(i)
	local a = Theme.c.accent
	if i == 2 then return a:Lerp(Color3.new(1, 1, 1), 0.55) end
	if i == 3 then return a:Lerp(Color3.fromRGB(90, 160, 255), 0.6) end
	if i >= 4 then return a:Lerp(Color3.fromRGB(120, 230, 160), 0.6) end
	return a
end

-- BUILDS -----------------------------------------------------------------------------------------------------------------------------
-- build = { id, ctl, slots, kinds, rot, origin, follow, label, any, world, anim, at = { [model] = slot }, held = { [slot] = model }, fx }
local nextId = 0

local FLY, DROP = 0.6, 0.45

local function slotOrigin(b)
	if b.follow then
		local r = b.follow.Character and b.follow.Character:FindFirstChild("HumanoidRootPart")
		if r then return CFrame.new(r.Position) * CFrame.Angles(0, select(2, b.origin:ToEulerAnglesYXZ()), 0) end
	end
	return b.origin
end

-- put free toys into empty slots; returns { kind = how many are still missing }
local function fill(b)
	for i, m in pairs(b.held) do
		if not m.Parent or not table.find(b.ctl.list, m) then b.held[i] = nil; b.at[m] = nil; b.fx[m] = nil end
	end
	local pools, used, added, missing = {}, {}, {}, {}
	local function pool(kind)
		if not pools[kind] then pools[kind] = Puppet.free(b.id, b.any and nil or kind, b.world) end
		return pools[kind]
	end
	for i, s in ipairs(b.slots) do
		if not b.held[i] then
			local got
			for _, m in ipairs(pool(b.any and "*" or s.kind)) do
				if not used[m] and not b.at[m] and (m.Name == s.kind or (b.any and b.rot[m.Name])) then got = m; break end
			end
			if got then
				used[got] = true
				if got.Name ~= s.kind then s.kind = got.Name; s.R = b.rot[got.Name][s.n] end
				b.held[i], b.at[got] = got, i
				added[#added + 1] = got
			else
				missing[s.kind] = (missing[s.kind] or 0) + 1
			end
		end
	end
	if #added > 0 then b.ctl:add(added) end
	return missing
end

local function spawnMissing(b, missing)
	if b.spawning or not next(missing) then return end
	b.spawning = true
	task.spawn(function()
		local note
		for want, n in pairs(missing) do
			if b.dead then break end
			local kind = b.any and b.spawnKind or want
			-- out of room: delete spare toys of yours first (other kinds first), then spawn the rest
			if Config.get("toymagnet", "autoDelete") ~= false then Puppet.makeRoom(kind, n) end
			local _, why = Puppet.spawn(kind, n, function() return b.dead end)
			if why then note = why end
			if not b.dead then fill(b) end
		end
		if note and not b.warned then
			b.warned = true
			State.notify(("Builder: %s (%d/%d toys)"):format(tostring(note), #b.ctl.list, #b.slots), "warn", 4)
		end
		task.wait(3)
		b.spawning = false
	end)
end

local function startBuild(slots, kinds, rot, origin, follow, label, opts)
	opts = opts or {}
	nextId = nextId + 1
	local b = { id = "build" .. nextId, slots = slots, kinds = kinds, rot = rot, origin = origin, follow = follow, label = label,
		any = opts.any, spawnKind = opts.spawnKind or kinds[1], world = opts.world ~= false, anim = opts.anim or "Fly in",
		at = {}, held = {}, fx = {} }
	b.ctl = Puppet.new(b.id, { solid = true })
	b.ctl:set({})
	b.ctl:drive(function(_, e)
		local i = b.at[e.model]
		local s = i and b.slots[i]
		if not s then return nil end
		local target = Puppet.flat(e, slotOrigin(b) * s.cf * s.R)
		if b.anim == "Snap" then return target end
		local fx = b.fx[e.model]
		local now = os.clock()
		if not fx then
			local from = e.root.CFrame
			if b.anim == "Drop in" then from = target + Vector3.new(0, 12 + (i % 4) * 2, 0) end
			fx = { from = from, t0 = now + math.min((i - 1) * 0.025, 0.9), d = (from.Position - target.Position).Magnitude }
			b.fx[e.model] = fx
		end
		if fx.done then return target end
		local dur = b.anim == "Drop in" and DROP or FLY
		local a = (now - fx.t0) / dur
		if a <= 0 then return fx.from end
		if a >= 1 then fx.done = true; return target end
		if b.anim == "Drop in" then return fx.from:Lerp(target, a * a) end
		local k = 1 - (1 - a) ^ 4
		return fx.from:Lerp(target, k) + Vector3.new(0, math.sin(a * math.pi) * math.min(8, fx.d * 0.35), 0)
	end)
	Build.builds[#Build.builds + 1] = b
	spawnMissing(b, fill(b))
	local mix = #kinds > 1 and (" from %d kinds"):format(#kinds) or ""
	State.notify(("Building <b>%s</b>: %d toys%s"):format(label, #slots, mix), "good", 2)
	return b
end

-- keep builds whole: toys that got destroyed or stolen for good are replaced (free ones first, then spawned)
Scheduler.heartbeat("builds.topup", function()
	for _, b in ipairs(Build.builds) do
		if #b.ctl.list < #b.slots then spawnMissing(b, fill(b)) end
	end
end, 0.5)

local function endBuild(b)
	b.dead = true
	b.ctl:release()
end
function Build.releaseAll()
	for _, b in ipairs(Build.builds) do endBuild(b) end
	table.clear(Build.builds)
end

local function lastBuild() return Build.builds[#Build.builds] end

-- SAVE / LOAD ------------------------------------------------------------------------------------------------------------------------
-- v2: { v = 2, label, kinds, slots = { { cf = 12 numbers (slot turn baked in), kind } } }. v1 files ({ toy, rel }) still load.
local function cfToArr(cf) return { cf:GetComponents() } end
local function arrToCf(a) return CFrame.new(table.unpack(a)) end
local function saveBuild(name)
	local b = lastBuild()
	if not b then return false, "build something first" end
	if not (writefile and makefolder) then return false, "executor can't write files" end
	U.ensureDir(BUILD_DIR)
	local data = { v = 2, label = b.label, kinds = b.kinds, slots = {} }
	for i, s in ipairs(b.slots) do data.slots[i] = { cf = cfToArr(s.cf * s.R), kind = s.kind } end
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
local function loadBuild(c, name)
	if not readfile then return false, "executor can't read files" end
	local ok, raw = pcall(readfile, BUILD_DIR .. "/" .. name .. ".json")
	if not ok then return false, "no such build" end
	local ok2, data = pcall(U.Http.JSONDecode, U.Http, raw)
	if not ok2 or type(data) ~= "table" then return false, "broken file" end
	local slots, kinds, rot = {}, {}, {}
	local function kind(k)
		if not rot[k] then kinds[#kinds + 1] = k; rot[k] = { Z = CFrame.identity, Y = CFrame.identity, size = kindSize(k) } end
	end
	if type(data.slots) == "table" then
		for i, s in ipairs(data.slots) do kind(s.kind); slots[i] = { cf = arrToCf(s.cf), kind = s.kind, n = "Z", R = CFrame.identity } end
	elseif type(data.rel) == "table" and data.toy then
		kind(data.toy)
		for i, a in ipairs(data.rel) do slots[i] = { cf = arrToCf(a), kind = data.toy, n = "Z", R = CFrame.identity } end
	else
		return false, "broken file"
	end
	startBuild(slots, kinds, rot, crosshairOrigin(c.turn), nil, name, { world = c.world, anim = c.anim })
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
local function toyOptions()
	local t = table.clone(TD.names(true))
	table.insert(t, 1, "")
	return t
end
local function toyLabel(v) return v == "" and "None" or TD.pretty(v) end

Features.add({
	id = "builder", page = "toys", section = "Builder", name = "Builder",
	desc = "Walls, houses, stairs, towers, domes, bridges and cages out of toys",
	long = "Pick a shape, aim, press Build. Toys are laid as flush panels (thin side out) and fly into place one after another. Mix up to three kinds in a pattern, or use Any free toys to build from whatever you have lying around. Missing toys are spawned (deleting spare ones if you're at the limit) and stolen or destroyed ones are replaced. Cage traps the Players-tab target and can follow them.",
	keywords = "build builder wall house stairs spiral tower dome ring pyramid bridge cage platform mix pattern save load",
	settings = {
		{ key = "shape", type = "choice", name = "Shape", options = SHAPES, default = "Wall" },
		{ key = "mix", type = "choice", name = "Toys", options = MIXES, default = "One toy" },
		{ key = "toy", type = "choice", name = "Main toy", options = function() return TD.names(true) end, label = TD.pretty, default = "PalletLightBrown" },
		{ key = "toy2", type = "choice", name = "Second toy", options = toyOptions, label = toyLabel, default = "" },
		{ key = "toy3", type = "choice", name = "Third toy", options = toyOptions, label = toyLabel, default = "" },
		{ key = "pattern", type = "choice", name = "Pattern", options = PATTERNS, default = "Alternate" },
		{ key = "anim", type = "choice", name = "Animation", options = ANIMS, default = "Fly in" },
		{ key = "flip", type = "toggle", name = "Turn toys 90° in the surface", default = false },
		{ key = "width", type = "slider", name = "Width", min = 1, max = 12, step = 1, default = 4 },
		{ key = "height", type = "slider", name = "Height / depth / steps", min = 1, max = 16, step = 1, default = 3 },
		{ key = "count", type = "slider", name = "Toys (ring / dome / ball / spiral)", min = 4, max = 60, step = 1, default = 16 },
		{ key = "spacing", type = "slider", name = "Spacing", min = 0.8, max = 2.5, step = 0.02, suffix = "x", default = 1.02 },
		{ key = "turn", type = "slider", name = "Turn", min = 0, max = 345, step = 15, suffix = "°", default = 0 },
		{ key = "preview", type = "toggle", name = "Preview at crosshair", default = true },
		{ key = "world", type = "toggle", name = "Use loose map toys too", default = true },
		{ key = "follow", type = "toggle", name = "Cage follows the player", default = true },
		{ key = "key", type = "keybind", name = "Build key", default = "None" },
		{ type = "button", name = "Build at crosshair", run = function(c) Build.build(c) end },
		{ type = "button", name = "Cage the target", run = function(c, ctx)
			local plr = pickTarget()
			if not plr then ctx.notify("Pick someone on the Players tab first", "warn", 2.5); return end
			local r = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
			if not r then ctx.notify("They have no character", "warn", 2); return end
			local origin = CFrame.new(r.Position)
			local slots, kinds, rot = plan(c, origin, "Cage")
			startBuild(slots, kinds, rot, origin, c.follow and plr or nil, "Cage on " .. plr.DisplayName,
				{ any = c.mix == "Any free toys", spawnKind = c.toy, world = c.world, anim = c.anim })
		end },
		{ type = "button", name = "Undo last build", run = function(_, ctx)
			local b = table.remove(Build.builds)
			if b then endBuild(b); ctx.notify("Let go of " .. b.label, "info", 2) end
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
			local ok, why = loadBuild(c, c.load)
			if not ok then ctx.notify(why, "bad", 3) end
		end },
		{ type = "info", name = "Up now", get = function()
			if #Build.builds == 0 then return "nothing built" end
			local parts = {}
			for _, b in ipairs(Build.builds) do parts[#parts + 1] = ("%s %d/%d"):format(b.label, b.ctl.owned, #b.slots) end
			return table.concat(parts, "\n")
		end },
	},
	status = function(c) return c.enabled and (#Build.builds .. " up") or "" end,
	start = function(c)

		gfolder = U.new("Folder", { Name = "ScrdsxBuildGhosts", Parent = workspace.CurrentCamera })
		Scheduler.render("builder.preview", function()
			if not (c.enabled and c.preview) or c.shape == "Cage" then hideGhosts(1); return end
			local origin = crosshairOrigin(c.turn)
			local slots, kinds, rot = plan(c, origin)
			local colour = {}
			for i, k in ipairs(kinds) do colour[k] = kindColour(i) end
			for i, s in ipairs(slots) do
				local g = ghost(i)
				g.Size = rot[s.kind].size
				g.CFrame = origin * s.cf * s.R
				g.Color = colour[s.kind]
				if g.Transparency ~= 0.55 then g.Transparency = 0.55 end
			end
			hideGhosts(#slots + 1)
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
	local origin = crosshairOrigin(c.turn)
	local slots, kinds, rot, guessed = plan(c, origin)
	if #slots == 0 then State.notify("Nothing to build", "warn", 2); return end
	startBuild(slots, kinds, rot, origin, nil, c.shape, { any = c.mix == "Any free toys", spawnKind = c.toy, world = c.world, anim = c.anim })
	-- the layout used a guessed size for a kind nobody has yet: redo it once the first one exists
	if guessed then
		local b = lastBuild()
		task.delay(2.5, function()
			if b.dead then return end
			table.clear(sizes)
			local s2, k2, r2 = plan(c, b.origin)
			if #s2 == #b.slots then
				for i, s in ipairs(s2) do b.slots[i].cf, b.slots[i].R, b.slots[i].n = s.cf, r2[b.slots[i].kind] and r2[b.slots[i].kind][s.n] or s.R, s.n end
				b.rot = r2
				for _, k in ipairs(k2) do if not table.find(b.kinds, k) then b.kinds[#b.kinds + 1] = k end end
			end
		end)
	end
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
