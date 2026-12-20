-- Toy rig: your toys become body parts everyone sees.
--   Long legs (mommy long legs): two-bone legs (thigh + shin with a knee) whose feet are PLANTED on the ground and step when you
--   move - you stand on top of them. Arms can walk on the ground too, hang, or point where you look.
--   Spider: 8 planted legs with knees up. Halo, Orbit, Wings, Tail, Grab shield.
-- Built on toys/puppet (claim with the real grab, then drive the CFrame every frame).
local U = __import("core/util")
local Config = __import("core/config")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local State = __import("core/state")
local F = __import("game/ftap")
local Net = __import("game/net")
local TD = __import("game/toydata")
local Puppet = __import("toys/puppet")

local lp = U.lp
local Body = {}
local ctl = Puppet.new("rig")

local STYLES = { "Long legs", "Long legs + arms", "Long arms", "Spider", "Halo", "Orbit", "Wings", "Tail", "Grab shield" }

-- segments per limb for a toy of length `seg`; IK limbs need at least 2 (one per bone)
local function segs(len, seg) return math.max(2, math.ceil(len / math.max(seg * 0.92, 0.5))) end
local function need(c, seg)
	local s = c.style
	if s == "Long legs" then return segs(c.legs, seg) * 2
	elseif s == "Long legs + arms" then return segs(c.legs, seg) * 2 + segs(c.arms, seg) * 2
	elseif s == "Long arms" then return segs(c.arms, seg) * 2
	elseif s == "Spider" then return segs(c.legs, seg) * 8
	elseif s == "Tail" then return segs(c.arms, seg)
	else return c.count end
end

-- GEOMETRY ---------------------------------------------------------------------------------------------------------------------------
local function limbCF(a, dir, len, k, j, up)
	local c = a + dir * (len * (j - 0.5) / k)
	if math.abs(dir:Dot(up)) > 0.98 then up = Vector3.xAxis end
	return CFrame.lookAt(c, c + dir, up)
end
-- k segments laid from A to B
local function chain(list, A, B, k, up)
	local d = B - A
	local L = d.Magnitude
	if L < 0.01 then d, L = Vector3.new(0, -0.01, 0), 0.01 end
	for j = 1, k do list[#list + 1] = limbCF(A, d / L, L, k, j, up) end
end
-- two-bone IK: joint between root H and end E with bone lengths a, b, bending toward `bend`. Returns joint, (clamped) end.
local function ik(H, E, a, b, bend)
	local d = E - H
	local len = d.Magnitude
	local maxL = a + b - 0.02
	if len > maxL then E = H + d.Unit * maxL; len = maxL end
	if len < 0.05 then return H + bend * a, E end
	local dir = d / len
	local x = (a * a - b * b + len * len) / (2 * len)
	local h = math.sqrt(math.max(a * a - x * x, 0))
	local bn = bend - dir * bend:Dot(dir)
	if bn.Magnitude < 1e-3 then bn = dir:Cross(Vector3.xAxis) end
	if bn.Magnitude < 1e-3 then bn = dir:Cross(Vector3.zAxis) end
	return H + dir * x + bn.Unit * h, E
end

-- ground under a point (your character and toys ignored)
local rayP = RaycastParams.new()
rayP.FilterType = Enum.RaycastFilterType.Exclude
local lastFilter = 0
local function ground(p, depth)
	if os.clock() - lastFilter > 1 then
		lastFilter = os.clock()
		local ex = { lp.Character, workspace.CurrentCamera }
		local mine = Net.myToys()
		if mine then ex[#ex + 1] = mine end
		for _, m in ipairs(ctl.list) do ex[#ex + 1] = m end
		rayP.FilterDescendantsInstances = ex
	end
	local hit = workspace:Raycast(p + Vector3.new(0, 4, 0), Vector3.new(0, -(depth + 10), 0), rayP)
	return hit and hit.Position or (p - Vector3.new(0, depth, 0)), hit ~= nil
end

-- FOOT STEPPING ----------------------------------------------------------------------------------------------------------------------
-- feet[i] = { pos, from, to, t, stepping }. A foot stays planted until its ideal spot is more than `stride` away, then steps there
-- on an arc over `dur` seconds. `allowed(i)` keeps legs from all lifting at once.
local feet = {}
local function stepping(i) return feet[i] and feet[i].stepping end
local function foot(i, ideal, stride, dur, lift, allowed, dt)
	local f = feet[i]
	if not f then f = { pos = ideal, stepping = false, t = 0 }; feet[i] = f end
	if f.stepping then
		f.t = f.t + dt / dur
		if f.t >= 1 then
			f.stepping, f.pos = false, f.to
		else
			local s = f.t * f.t * (3 - 2 * f.t)
			return f.from:Lerp(f.to, s) + Vector3.new(0, math.sin(f.t * math.pi) * lift, 0)
		end
	end
	local off = (f.pos - ideal).Magnitude
	if off > stride * 4 then
		f.pos = ideal -- fell / teleported: snap
	elseif off > stride and allowed(i) then
		f.stepping, f.t, f.from, f.to = true, 0, f.pos, ideal
	end
	return f.pos
end

-- STATE ------------------------------------------------------------------------------------------------------------------------------
local t, phase, baseHip, raised = 0, 0, nil, false
local trail = {}

local function setHip(h, on, height)
	if on then
		if baseHip == nil then baseHip = h.HipHeight end
		local legDefault = h.RigType == Enum.HumanoidRigType.R15 and 0 or 2
		h.HipHeight = math.max(baseHip + height - legDefault, 0)
		raised = true
	elseif raised and baseHip ~= nil then
		h.HipHeight = baseHip
		raised = false
	end
end

local function kneeDir(c, cf, side)
	if c.knees == "Back" then return -cf.LookVector end
	if c.knees == "Out" then return (cf.RightVector * side + cf.LookVector * 0.3).Unit end
	if c.knees == "Up" then return Vector3.yAxis end
	return cf.LookVector
end

-- every slot's target CFrame (segment centre, -Z along the limb)
local function targets(c, root, seg, dt)
	local cf = root.CFrame
	local up = cf.LookVector
	local out = {}
	local vel = root.AssemblyLinearVelocity
	local flat = Vector3.new(vel.X, 0, vel.Z)
	local speed = flat.Magnitude
	local lead = 0.22 * c.swing / 100
	phase = phase + dt * speed / 6

	local function legs(len)
		local k = segs(len, seg)
		local k1 = math.ceil(k / 2)
		local stride = math.max(len * 0.32, 2)
		local dur = math.clamp(stride / math.max(speed, 6) * 0.9, 0.12, 0.5)
		for side = -1, 1, 2 do
			local idx = side < 0 and 1 or 2
			local hip = cf * Vector3.new(side * 0.5, -1, 0)
			local stance = cf.RightVector * side * (0.6 + len * 0.1)
			local ideal = ground(cf.Position + stance + flat * lead, len + 4)
			local other = side < 0 and 2 or 1
			local p = foot(idx, ideal, stride, dur, len * 0.14, function() return not stepping(other) end, dt)
			local knee, e = ik(hip, p, len / 2, len / 2, kneeDir(c, cf, side))
			chain(out, hip, knee, k1, up)
			chain(out, knee, e, k - k1, up)
		end
	end
	local function arms(len, mode)
		local k = segs(len, seg)
		local k1 = math.ceil(k / 2)
		local cam = workspace.CurrentCamera.CFrame
		for side = -1, 1, 2 do
			local sh = cf * Vector3.new(side * 1.5, 0.8, 0)
			if mode == "Point where I look" then
				local d = (cam.LookVector + cam.RightVector * side * 0.12).Unit
				chain(out, sh, sh + d * len, k, up)
			else
				local hand
				if mode == "Walk on them" then
					local idx = side < 0 and 3 or 4
					local stride = math.max(len * 0.3, 2)
					local dur = math.clamp(stride / math.max(speed, 6) * 0.9, 0.12, 0.5)
					local ideal = ground(cf * Vector3.new(side * (1.5 + len * 0.22), 0, -len * 0.45) + flat * lead, len + 8)
					local diag = side < 0 and 2 or 1 -- hands move with the opposite leg
					hand = foot(idx, ideal, stride, dur, len * 0.12, function() return not stepping(idx == 3 and 4 or 3) and not stepping(diag == 1 and 2 or 1) end, dt)
				else -- Hang
					local sw = math.sin(phase + (side > 0 and math.pi or 0)) * math.clamp(speed / 16, 0, 1) * 0.5
					hand = sh + cf:VectorToWorldSpace(Vector3.new(side * 0.15, -math.cos(sw), -math.sin(sw))) * len * 0.92
				end
				local elbow, e = ik(sh, hand, len / 2, len / 2, mode == "Walk on them" and (cf.RightVector * side + Vector3.yAxis).Unit or -cf.LookVector)
				chain(out, sh, elbow, k1, up)
				chain(out, elbow, e, k - k1, up)
			end
		end
	end

	local s = c.style
	if s == "Long legs" then legs(c.legs)
	elseif s == "Long legs + arms" then legs(c.legs); arms(c.arms, c.armMode)
	elseif s == "Long arms" then arms(c.arms, c.armMode == "Walk on them" and "Hang" or c.armMode)
	elseif s == "Spider" then
		local len = c.legs
		local k = segs(len, seg)
		local k1 = math.ceil(k / 2)
		local stride = math.max(len * 0.28, 2)
		local dur = math.clamp(stride / math.max(speed, 6) * 0.9, 0.12, 0.4)
		for i = 0, 7 do
			local yaw = math.rad(-60 + (i % 4) * 40) + (i >= 4 and math.pi or 0)
			local outV = cf:VectorToWorldSpace(Vector3.new(math.sin(yaw), 0, -math.cos(yaw))).Unit
			local hip = cf.Position + outV * 0.9
			local ideal = ground(cf.Position + outV * len * 0.75 + flat * lead, len)
			local group = (i + (i >= 4 and 1 or 0)) % 2
			local p = foot(10 + i, ideal, stride, dur, len * 0.12, function()
				for j = 0, 7 do
					if j ~= i and stepping(10 + j) and ((j + (j >= 4 and 1 or 0)) % 2) ~= group then return false end
				end
				return true
			end, dt)
			local knee, e = ik(hip, p, len / 2, len / 2, (Vector3.yAxis + outV * 0.3).Unit)
			chain(out, hip, knee, k1, Vector3.yAxis)
			chain(out, knee, e, k - k1, Vector3.yAxis)
		end
	elseif s == "Halo" or s == "Orbit" then
		local n = c.count
		local r = s == "Halo" and math.max(c.radius * 0.4, 1.5) or c.radius
		local y = s == "Halo" and 3.2 or 0
		local spin = t * c.spin / 60
		for i = 1, n do
			local a = spin + (i - 1) / n * math.pi * 2
			local p = cf.Position + Vector3.new(math.cos(a) * r, y + (s == "Orbit" and math.sin(a * 2 + t) * 0.6 or 0), math.sin(a) * r)
			out[#out + 1] = CFrame.lookAt(p, p + Vector3.new(-math.sin(a), 0, math.cos(a)))
		end
	elseif s == "Wings" then
		local per = math.max(1, math.floor(c.count / 2))
		local flap = math.sin(t * c.spin / 20) * 0.35
		for side = -1, 1, 2 do
			local base = cf * Vector3.new(side * 0.6, 0.6, 0.6)
			for j = 1, per do
				local spread = (j - 1) / math.max(per - 1, 1)
				local ang = math.rad(25 - spread * 55) + flap
				local d = cf:VectorToWorldSpace(Vector3.new(side * math.cos(ang), math.sin(ang), 0.35)).Unit
				out[#out + 1] = limbCF(base, d, c.radius * (1 - spread * 0.35), 1, 1, cf.LookVector)
			end
		end
	elseif s == "Tail" then
		local k = segs(c.arms, seg)
		local acc, idx, prev = 0, 1, cf * Vector3.new(0, -0.6, 0.6)
		for j = 1, k do
			local wantD = seg * 0.92 * j
			while idx < #trail and acc + (trail[idx + 1] - trail[idx]).Magnitude < wantD do
				acc = acc + (trail[idx + 1] - trail[idx]).Magnitude
				idx = idx + 1
			end
			local p = trail[math.min(idx + 1, #trail)] or (prev - cf.LookVector * seg)
			local mid = (prev + p) / 2
			out[#out + 1] = (p - prev).Magnitude > 0.05 and CFrame.lookAt(mid, p, Vector3.yAxis) or CFrame.new(mid)
			prev = p
		end
	elseif s == "Grab shield" then
		local n = c.count
		local r = math.max(c.radius * 0.5, 3)
		local golden = math.pi * (3 - math.sqrt(5))
		for i = 0, n - 1 do
			local y = 1 - (i / math.max(n - 1, 1)) * 2
			local rad = math.sqrt(math.max(0, 1 - y * y))
			local a = golden * i + t * c.spin / 120
			local p = cf.Position + Vector3.new(math.cos(a) * rad, y, math.sin(a) * rad) * r
			out[#out + 1] = CFrame.lookAt(p, cf.Position)
		end
	end
	return out
end

-- TOYS ---------------------------------------------------------------------------------------------------------------------------------
local lastFill, filling = 0, false
local function segLen()
	local e = ctl.list[1] and Puppet.entry(ctl.list[1])
	return e and e.len or 2
end
local function refill(c, force)
	if filling or (not force and os.clock() - lastFill < 6) then return end
	lastFill = os.clock()
	local only = c.source ~= "Any of my toys" and c.toy or nil
	local first = ctl.list[1] or Puppet.free("rig", only, c.world)[1]
	local e = first and Puppet.entry(first)
	local n = need(c, e and e.len or 2)
	local list = table.clone(ctl.list)
	if #list < n then
		for _, m in ipairs(Puppet.free("rig", only, c.world)) do
			if #list >= n then break end
			if not table.find(list, m) then list[#list + 1] = m end
		end
	end
	while #list > n do table.remove(list) end
	ctl:set(list)
	if #list < n and c.source == "Spawn what's needed" then
		filling = true
		task.spawn(function()
			local got, why = Puppet.spawn(c.toy, n - #list, function() return not c.enabled end)
			if #got > 0 then ctl:add(got) end
			if why then State.notify("Toy rig: " .. tostring(why), "warn", 3) end
			filling = false
		end)
	end
end

Features.add({
	id = "toyrig", page = "toys", section = "Toy rig", name = "Toy rig",
	desc = "Mommy long legs, spider, wings, halo... made of your toys",
	long = "Turns toys into body parts everyone sees. Long legs: real legs with knees whose feet stay planted on the ground and step as you walk, and you stand on top of them. Add arms that walk on the ground too (proper mommy long legs), hang, or point where you look. Spider = 8 legs. Grab shield = a ball of toys round you, so grab rays hit a toy instead of you. It uses your toys, map toys nearby if you allow it, and spawns the rest (deleting your spare toys if you're at the limit, see Toy tools).",
	keywords = "toy rig long legs mommy arms wings halo orbit tail spider shield stilts tall ik",
	settings = {
		{ key = "style", type = "choice", name = "Style", options = STYLES, default = "Long legs + arms" },
		{ key = "toy", type = "choice", name = "Toy to build it from", options = function() return TD.names(true) end, label = TD.pretty, default = "PalletLightBrown" },
		{ key = "source", type = "choice", name = "Toys", options = { "Spawn what's needed", "Only that toy (no spawning)", "Any of my toys" }, default = "Spawn what's needed" },
		{ key = "world", type = "toggle", name = "Use loose map toys too (no limit)", default = true },
		{ key = "legs", type = "slider", name = "Leg length", min = 4, max = 60, step = 1, suffix = " studs", default = 18 },
		{ key = "arms", type = "slider", name = "Arm / tail length", min = 3, max = 60, step = 1, suffix = " studs", default = 16 },
		{ key = "armMode", type = "choice", name = "Arms", options = { "Walk on them", "Hang", "Point where I look" }, default = "Walk on them" },
		{ key = "knees", type = "choice", name = "Knees bend", options = { "Forward", "Back", "Out", "Up" }, default = "Out" },
		{ key = "height", type = "slider", name = "Stand height (of leg length)", min = 30, max = 98, step = 2, suffix = "%", default = 82 },
		{ key = "raise", type = "toggle", name = "Stand on the legs (you get taller)", default = true },
		{ key = "swing", type = "slider", name = "Step ahead", min = 0, max = 200, step = 5, suffix = "%", default = 100 },
		{ key = "count", type = "slider", name = "Toys (halo / orbit / wings / shield)", min = 2, max = 40, step = 1, default = 10 },
		{ key = "radius", type = "slider", name = "Size (radius / wing span)", min = 2, max = 40, step = 1, suffix = " studs", default = 7 },
		{ key = "spin", type = "slider", name = "Spin / flap speed", min = 0, max = 400, step = 10, default = 90 },
		{ type = "button", name = "Refill toys now", run = function(c) refill(c, true) end },
		{ type = "info", name = "Toys", get = function(c)
			local u, cap = TD.limit()
			return ("%d in the rig, %d held, needs %d  ·  %s"):format(#ctl.list, ctl.owned, need(c, segLen()),
				u and cap and (u .. "/" .. cap .. " toy points") or "limit unknown")
		end },
	},
	status = function(c) return c.enabled and (c.style .. " " .. ctl.owned .. "/" .. #ctl.list) or "" end,
	start = function(c)
		Scheduler.heartbeat("toyrig", function(dt)
			if not c.enabled then return end
			local ok, h, root = F.alive()
			if not ok then return end
			t = t + dt
			local tp = root.CFrame * Vector3.new(0, -0.6, 0.6)
			if not trail[1] or (trail[1] - tp).Magnitude > 0.3 then
				table.insert(trail, 1, tp)
				if #trail > 300 then trail[#trail] = nil end
			end
			refill(c)
			local legsOn = c.style == "Long legs" or c.style == "Long legs + arms" or c.style == "Spider"
			local height = c.style == "Spider" and c.legs * 0.45 or c.legs * c.height / 100
			setHip(h, legsOn and c.raise and ctl.owned > 0, height)
			local tg = targets(c, root, segLen(), dt)
			ctl:drive(function(i, e)
				local cf = tg[i]
				return cf and cf * e.fix or nil
			end)
		end)
	end,
	onToggle = function(on, c)
		table.clear(feet)
		if on then
			lastFill = 0
			refill(c, true)
		else
			ctl:release()
			local _, h = F.alive()
			if h then setHip(h, false) end
			table.clear(trail)
		end
	end,
	stop = function()
		ctl:release()
		local _, h = F.alive()
		if h then setHip(h, false) end
	end,
})

-- the style / lengths changed: feet re-plant
for _, k in ipairs({ "style", "legs", "arms" }) do Config.on("toyrig", k, function() table.clear(feet); lastFill = 0 end) end
U.lp.CharacterAdded:Connect(function() baseHip, raised = nil, false; table.clear(feet) end)

return Body
