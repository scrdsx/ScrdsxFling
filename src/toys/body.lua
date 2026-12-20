-- Toy rig: your own toys become body parts everyone sees. Long legs (stilts that walk with you, and you stand on top of them),
-- long arms, halo, orbit ring, wings, tail, grab shield. Built on toys/puppet (claim with the real grab, then drive the CFrame).
local U = __import("core/util")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local State = __import("core/state")
local F = __import("game/ftap")
local TD = __import("game/toydata")
local Puppet = __import("toys/puppet")

local lp = U.lp
local Body = {}
local ctl = Puppet.new("rig")

local STYLES = { "Long legs", "Long legs + arms", "Long arms", "Spider", "Halo", "Orbit", "Wings", "Tail", "Grab shield" }

-- how many toys a style needs, given the toy's length
local function segs(len, seg) return math.max(1, math.ceil(len / math.max(seg * 0.92, 0.5))) end
local function need(c, seg)
	local s = c.style
	if s == "Long legs" then return segs(c.legs, seg) * 2
	elseif s == "Long legs + arms" then return segs(c.legs, seg) * 2 + segs(c.arms, seg) * 2
	elseif s == "Long arms" then return segs(c.arms, seg) * 2
	elseif s == "Spider" then return segs(c.legs, seg) * 8 -- 8 legs, 2 joints each, shares the leg length
	elseif s == "Tail" then return segs(c.arms, seg)
	else return c.count end
end

-- STATE --------------------------------------------------------------------------------------------------------------------------------
local phase, t, baseHip, raised = 0, 0, nil, false
local trail = {} -- root positions for the tail

local function setHip(h, on, legLen)
	if on then
		if baseHip == nil then baseHip = h.HipHeight end
		local legDefault = h.RigType == Enum.HumanoidRigType.R15 and 0 or 2
		h.HipHeight = baseHip + legLen - legDefault
		raised = true
	elseif raised and baseHip ~= nil then
		h.HipHeight = baseHip
		raised = false
	end
end

-- a limb from `a` along unit `dir`, `len` studs, `k` segments; returns the segment CFrame for index j (1..k)
local function limbCF(a, dir, len, k, j, up)
	local c = a + dir * (len * (j - 0.5) / k)
	return CFrame.lookAt(c, c + dir, up)
end

-- swing direction in the root's frame: angle around the root's right axis (+ = forward)
local function swing(rootCF, ang, side)
	local d = Vector3.new(side or 0, -math.cos(ang), -math.sin(ang))
	return rootCF:VectorToWorldSpace(d.Unit)
end

-- the target CFrame (segment centre, -Z along the limb) for toy slot i of n
local function targets(c, root, seg, dt)
	local cf = root.CFrame
	local up = cf.LookVector
	local out = {}
	local vel = root.AssemblyLinearVelocity
	local speed = Vector3.new(vel.X, 0, vel.Z).Magnitude
	local amp = math.clamp(speed / 18, 0, 1) * 0.55 * c.swing / 100
	local function legs(len, list)
		local k = segs(len, seg)
		phase = phase + dt * speed / math.max(len * 0.55, 1) * 1.4
		for side = -1, 1, 2 do
			local hip = cf * Vector3.new(side * (0.5 + len * 0.05), -1, 0)
			local ang = amp * math.sin(phase + (side > 0 and math.pi or 0))
			local dir = swing(cf, ang, side * 0.08)
			for j = 1, k do list[#list + 1] = limbCF(hip, dir, len, k, j, up) end
		end
	end
	local function arms(len, list)
		local k = segs(len, seg)
		local cam = workspace.CurrentCamera.CFrame
		for side = -1, 1, 2 do
			local sh = cf * Vector3.new(side * 1.5, 0.8, 0)
			local dir
			if c.reach then
				dir = cam.LookVector + cam.RightVector * side * 0.12
				dir = dir.Unit
			else
				local ang = -amp * math.sin(phase + (side > 0 and math.pi or 0)) * 1.2
				dir = swing(cf, ang, side * 0.25)
			end
			for j = 1, k do list[#list + 1] = limbCF(sh, dir, len, k, j, up) end
		end
	end
	local s = c.style
	if s == "Long legs" then legs(c.legs, out)
	elseif s == "Long legs + arms" then legs(c.legs, out); arms(c.arms, out)
	elseif s == "Long arms" then arms(c.arms, out)
	elseif s == "Spider" then
		-- 8 legs: upper half goes out and up, lower half comes down to the ground
		local len = c.legs
		local k = segs(len, seg)
		local half = math.max(1, math.floor(k / 2))
		phase = phase + dt * speed / math.max(len * 0.5, 1) * 1.6
		for i = 0, 7 do
			local yaw = math.rad(-67.5 + (i % 4) * 45) + (i >= 4 and math.pi or 0)
			local out2 = cf:VectorToWorldSpace(Vector3.new(math.sin(yaw), 0, -math.cos(yaw) * 0.8)).Unit
			local lift = math.max(0, math.sin(phase + i * math.pi / 2)) * amp * 0.8
			local hip = cf.Position + out2 * 0.8
			local knee = hip + out2 * (len * 0.5) + Vector3.new(0, len * (0.32 + lift), 0)
			local foot = hip + out2 * (len * 0.85) - Vector3.new(0, len * 0.55 - lift * len * 0.3, 0)
			local d1, d2 = knee - hip, foot - knee
			for j = 1, half do out[#out + 1] = limbCF(hip, d1.Unit, d1.Magnitude, half, j, Vector3.yAxis) end
			for j = 1, k - half do out[#out + 1] = limbCF(knee, d2.Unit, d2.Magnitude, k - half, j, Vector3.yAxis) end
		end
	elseif s == "Halo" or s == "Orbit" then
		local n = c.count
		local r = s == "Halo" and math.max(c.radius * 0.4, 1.5) or c.radius
		local y = s == "Halo" and 3.2 or 0
		local spin = t * c.spin / 60
		for i = 1, n do
			local a = spin + (i - 1) / n * math.pi * 2
			local p = cf.Position + Vector3.new(math.cos(a) * r, y + (s == "Orbit" and math.sin(a * 2 + t) * 0.6 or 0), math.sin(a) * r)
			local tangent = Vector3.new(-math.sin(a), 0, math.cos(a))
			out[#out + 1] = CFrame.lookAt(p, p + tangent)
		end
	elseif s == "Wings" then
		local n = c.count
		local per = math.max(1, math.floor(n / 2))
		local flap = math.sin(t * c.spin / 20) * 0.35
		for side = -1, 1, 2 do
			local base = cf * Vector3.new(side * 0.6, 0.6, 0.6)
			for j = 1, per do
				local spread = (j - 1) / math.max(per - 1, 1) -- 0 = top feather, 1 = bottom
				local ang = math.rad(25 - spread * 55) + flap
				local d = cf:VectorToWorldSpace(Vector3.new(side * math.cos(ang), math.sin(ang), 0.35)).Unit
				local L = c.radius * (1 - spread * 0.35)
				out[#out + 1] = limbCF(base, d, L, 1, 1, cf.LookVector)
			end
		end
	elseif s == "Tail" then
		local k = segs(c.arms, seg)
		local hist = trail
		local acc, idx, prev = 0, 1, cf * Vector3.new(0, -0.6, 0.6)
		for j = 1, k do
			local wantD = seg * 0.92 * j
			while idx < #hist and acc + (hist[idx + 1] - hist[idx]).Magnitude < wantD do
				acc = acc + (hist[idx + 1] - hist[idx]).Magnitude
				idx = idx + 1
			end
			local p = hist[math.min(idx + 1, #hist)] or (prev + cf.LookVector * -seg)
			local mid = (prev + p) / 2
			if (p - prev).Magnitude > 0.05 then out[#out + 1] = CFrame.lookAt(mid, p, Vector3.yAxis) else out[#out + 1] = CFrame.new(mid) end
			prev = p
		end
	elseif s == "Grab shield" then
		-- a sphere of toys around you: other players' grab ray (from their camera) hits a toy first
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
local function refill(c, force)
	if filling or (not force and os.clock() - lastFill < 6) then return end
	lastFill = os.clock()
	local seg = 2
	local have = ctl.list
	local first = have[1] or Puppet.free("rig", c.source == "Any of my toys" and nil or c.toy)[1]
	local e = first and Puppet.entry(first)
	if e then seg = e.len end
	local n = need(c, seg)
	local list = table.clone(have)
	if #list < n then
		for _, m in ipairs(Puppet.free("rig", c.source == "Any of my toys" and nil or c.toy)) do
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

local cfg
Features.add({
	id = "toyrig", page = "toys", section = "Toy rig", name = "Toy rig",
	desc = "Long legs, long arms, wings, halo... made of your toys",
	long = "Turns your spawned toys into body parts everyone can see. Long legs = stilts that walk with you and lift you up to their height (mommy long legs). Spider = 8 legs. Grab shield = a ball of toys round you, so a grab ray from someone's camera hits a toy instead of you. It spawns the toys it needs (they count against your toy limit). Toys stay yours: if someone grabs one, it's claimed back.",
	keywords = "toy rig long legs mommy arms wings halo orbit tail spider shield stilts tall",
	settings = {
		{ key = "style", type = "choice", name = "Style", options = STYLES, default = "Long legs" },
		{ key = "toy", type = "choice", name = "Toy to build it from", options = function() return TD.names(true) end, label = TD.pretty, default = "PalletLightBrown" },
		{ key = "source", type = "choice", name = "Toys", options = { "Spawn what's needed", "Only that toy (no spawning)", "Any of my toys" }, default = "Spawn what's needed" },
		{ key = "legs", type = "slider", name = "Leg length", min = 4, max = 60, step = 1, suffix = " studs", default = 16 },
		{ key = "arms", type = "slider", name = "Arm / tail length", min = 3, max = 60, step = 1, suffix = " studs", default = 12 },
		{ key = "raise", type = "toggle", name = "Stand on the legs (you get taller)", default = true },
		{ key = "reach", type = "toggle", name = "Arms point where you look", default = false },
		{ key = "swing", type = "slider", name = "Walk swing", min = 0, max = 200, step = 5, suffix = "%", default = 100 },
		{ key = "count", type = "slider", name = "Toys (halo / orbit / wings / shield)", min = 2, max = 40, step = 1, default = 10 },
		{ key = "radius", type = "slider", name = "Size (radius / wing span)", min = 2, max = 40, step = 1, suffix = " studs", default = 7 },
		{ key = "spin", type = "slider", name = "Spin / flap speed", min = 0, max = 400, step = 10, default = 90 },
		{ type = "button", name = "Refill toys now", run = function(c) refill(c, true) end },
		{ type = "info", name = "Toys", get = function(c)
			local seg = ctl.list[1] and Puppet.entry(ctl.list[1]) and Puppet.entry(ctl.list[1]).len or 2
			return ("%d in the rig, %d held, needs %d  ·  %s"):format(#ctl.list, ctl.owned, need(c, seg), (function()
				local u, cap = TD.limit()
				return u and cap and (u .. "/" .. cap .. " toy points") or "limit unknown"
			end)())
		end },
	},
	status = function(c) return c.enabled and (c.style .. " " .. ctl.owned .. "/" .. #ctl.list) or "" end,
	start = function(c)
		cfg = c
		Scheduler.heartbeat("toyrig", function(dt)
			if not c.enabled then return end
			local ok, h, root = F.alive()
			if not ok then return end
			t = t + (dt or 1 / 60)
			local tp = root.CFrame * Vector3.new(0, -0.6, 0.6)
			if not trail[1] or (trail[1] - tp).Magnitude > 0.3 then
				table.insert(trail, 1, tp)
				if #trail > 300 then trail[#trail] = nil end
			end
			refill(c)
			local legsOn = c.style == "Long legs" or c.style == "Long legs + arms" or c.style == "Spider"
			local legLen = c.style == "Spider" and c.legs * 0.55 or c.legs
			setHip(h, legsOn and c.raise and ctl.owned > 0, legLen)
			local seg = ctl.list[1] and Puppet.entry(ctl.list[1]) and Puppet.entry(ctl.list[1]).len or 2
			local tg = targets(c, root, seg, dt or 1 / 60)
			ctl:drive(function(i, e)
				local cf = tg[i]
				if not cf then return nil end
				return cf * e.fix
			end)
		end)
	end,
	onToggle = function(on, c)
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

U.lp.CharacterAdded:Connect(function() baseHip, raised = nil, false end)

local _ = { lp, cfg }
return Body
