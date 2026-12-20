-- Puppet: drives your own spawned toys to positions every frame. The Toy rig (long legs, arms, halo, wings...), the Builder and the
-- Toy storm all sit on top of it.
-- How it holds a toy: the game's grab hands a part's physics to you (GrabEvents.SetNetworkOwner); the game's own throw proves you keep
-- it after DestroyGrabLine (it writes Velocity after releasing). So a toy is claimed with one real grab cycle (Hand.take, then
-- release) and from then on its CFrame is written directly while you own it. If the server or another player takes it back, it is
-- queued and claimed again - one claim at a time, never while you're holding something yourself.
local U = __import("core/util")
local Scheduler = __import("core/scheduler")
local F = __import("game/ftap")
local Net = __import("game/net")
local TD = __import("game/toydata")
local Hand = __import("fling/hand")

local lp = U.lp
local Puppet = { claims = {}, stats = { claims = 0, fails = 0, deleted = 0 } }

-- TOY SHAPE ------------------------------------------------------------------------------------------------------------------------
-- entry = { model, root, fix, len, thick }: fix turns a target CFrame (segment centre, -Z along the limb) into the root CFrame that
-- lays the toy's LONGEST side along -Z, centred on the target.
local entries = setmetatable({}, { __mode = "k" })
local function rootOf(m)
	if m.PrimaryPart and not m.PrimaryPart.Anchored then return m.PrimaryPart end
	local best, vol = nil, -1
	for _, p in ipairs(m:GetDescendants()) do
		if p:IsA("BasePart") and not p.Anchored then
			local v = p.Size.X * p.Size.Y * p.Size.Z
			if v > vol then best, vol = p, v end
		end
	end
	return best
end
function Puppet.entry(m)
	local e = entries[m]
	if e and e.root and e.root.Parent == nil then e = nil end
	if e then return e end
	local root = rootOf(m)
	if not root then return nil end
	local ok, bcf, size = pcall(m.GetBoundingBox, m)
	if not ok then bcf, size = root.CFrame, root.Size end
	local offset = root.CFrame:ToObjectSpace(bcf)
	local R
	if size.X >= size.Y and size.X >= size.Z then R = CFrame.Angles(0, math.pi / 2, 0)
	elseif size.Y >= size.Z then R = CFrame.Angles(-math.pi / 2, 0, 0)
	else R = CFrame.identity end
	local dims = { size.X, size.Y, size.Z }
	table.sort(dims)
	e = { model = m, root = root, fix = R * offset:Inverse(), len = dims[3], thick = dims[2], size = size, offset = offset }
	entries[m] = e
	return e
end

-- the root CFrame that puts the toy's bounding box at `cf` without turning it
function Puppet.flat(e, cf) return cf * e.offset:Inverse() end

-- MY TOYS ----------------------------------------------------------------------------------------------------------------------------
function Puppet.mine()
	local f = Net.myToys()
	local out = {}
	if not f then return out end
	for _, m in ipairs(f:GetChildren()) do
		if m:IsA("Model") and rootOf(m) then out[#out + 1] = m end
	end
	return out
end

-- loose toys that belong to the map (anyone can grab them, they don't count against your limit)
local WORLD = { "Pallets", "Furniture", "Food", "Cubes" }
function Puppet.world(name)
	local out = {}
	for _, fname in ipairs(WORLD) do
		local f = workspace:FindFirstChild(fname)
		if f then
			for _, m in ipairs(f:GetChildren()) do
				if m:IsA("Model") and (not name or m.Name == name) and rootOf(m) then out[#out + 1] = m end
			end
		end
	end
	return out
end

-- free = not used by another controller, not held by you or anyone else's grab; your own first, then (world) map toys nearest you
function Puppet.free(owner, name, world)
	local held = Hand.anyHeld()
	local out = {}
	local function ok(m)
		local c = Puppet.claims[m]
		return (c == nil or c == owner) and not (held and held:IsDescendantOf(m)) and (not name or m.Name == name)
	end
	for _, m in ipairs(Puppet.mine()) do
		if ok(m) then out[#out + 1] = m end
	end
	if world then
		local me = F.root()
		local w = {}
		for _, m in ipairs(Puppet.world(name)) do
			if ok(m) then
				local r = rootOf(m)
				-- skip ones another player is holding right now
				if r and not m:FindFirstChild("PartOwner", true) then w[#w + 1] = { m = m, d = me and (r.Position - me.Position).Magnitude or 0 } end
			end
		end
		table.sort(w, function(a, b) return a.d < b.d end)
		for _, e in ipairs(w) do out[#out + 1] = e.m end
	end
	return out
end

-- make room under the toy limit for `n` more of `name` by destroying your own toys nobody is using (other kinds first).
-- MenuToys.DestroyToy:FireServer(model) is what the game's toy list sends. Returns how many fit now.
function Puppet.makeRoom(name, n)
	local room = TD.room(name)
	if not room or room >= n then return room end
	local rem = U.RS:FindFirstChild("MenuToys") and U.RS.MenuToys:FindFirstChild("DestroyToy")
	if not rem then return room end
	local held = Hand.anyHeld()
	local spare = {}
	for _, m in ipairs(Puppet.mine()) do
		if Puppet.claims[m] == nil and not (held and held:IsDescendantOf(m)) then spare[#spare + 1] = m end
	end
	table.sort(spare, function(a, b) return (a.Name ~= name) and (b.Name == name) end)
	local need = (n - room) * TD.points(name)
	local freed = 0
	for _, m in ipairs(spare) do
		if freed >= need then break end
		pcall(rem.FireServer, rem, m)
		freed = freed + TD.points(m.Name)
		Puppet.stats.deleted = (Puppet.stats.deleted or 0) + 1
	end
	-- wait for the server to update UsedToyPoints
	local t0 = os.clock()
	while os.clock() - t0 < 1.5 do
		task.wait(0.1)
		local r = TD.room(name)
		if r and r >= n then return r end
	end
	return TD.room(name)
end

-- spawn `n` of `name` (in front of the camera), one by one; returns the new models. stop() -> true aborts.
local spawning = false
function Puppet.spawn(name, n, stop)
	local f = Net.myToys()
	local got, why = {}, nil
	if spawning then return got, "already spawning" end
	spawning = true
	for _ = 1, n do
		if stop and stop() then break end
		local room = TD.room(name)
		if room and room < 1 and __import("core/config").get("toymagnet", "autoDelete") ~= false then room = Puppet.makeRoom(name, 1) end
		if room and room < 1 then why = "toy limit reached"; break end
		f = f or Net.myToys()
		local added
		local conn = f and f.ChildAdded:Connect(function(c) if c.Name == name and not added then added = c end end)
		local ok, res = Net.spawnToy(name)
		TD.learn(name, res)
		if not ok then
			if conn then conn:Disconnect() end
			why = res == "YouDontOwnToy" and ("you don't own " .. name) or res == "LeaveThePlot" and "step out of the plot you're in" or res
			break
		end
		local t0 = os.clock()
		while not added and os.clock() - t0 < 2.5 do
			task.wait()
			f = f or Net.myToys()
			if f and not conn then conn = f.ChildAdded:Connect(function(c) if c.Name == name and not added then added = c end end) end
		end
		if conn then conn:Disconnect() end
		if added then got[#got + 1] = added end
		task.wait(0.12)
	end
	spawning = false
	return got, why
end

-- CLAIM QUEUE ------------------------------------------------------------------------------------------------------------------------
local queue, queued = {}, {}
local lastClaim, lastFail = 0, {}
local function want(e)
	if queued[e] or (lastFail[e] and os.clock() - lastFail[e] < 1.5) then return end
	queued[e] = true
	queue[#queue + 1] = e
end
local claiming = false
Scheduler.heartbeat("puppet.claim", function()
	if claiming or #queue == 0 or os.clock() - lastClaim < 0.12 then return end
	if Hand.part or Net.gameHeld() or Net.isHeld() then return end
	local e = table.remove(queue, 1)
	queued[e] = nil
	if not (e.root and e.root.Parent) or F.owns(e.root) then return end
	claiming, lastClaim = true, os.clock()
	task.spawn(function()
		local ok = Hand.take(e.root, 0.5)
		if ok then
			Net.release(e.root)
			Puppet.stats.claims = Puppet.stats.claims + 1
		else
			Puppet.stats.fails = Puppet.stats.fails + 1
			lastFail[e] = os.clock()
		end
		claiming = false
	end)
end)

-- CONTROLLER -------------------------------------------------------------------------------------------------------------------------
-- ctl = Puppet.new(id, opts{ solid })
-- ctl:set(models)              which toys it drives (claims them; releases ones no longer listed)
-- ctl:drive(fn, mode)          every Heartbeat: fn(i, entry, n) -> root CFrame [, linear vel, angular vel] (nil leaves it alone);
--                              mode "vel": fn returns a linear velocity [, angular] instead
-- ctl:release()                let everything go (restores collision, drops the claim)
local ctls = {}
local Ctl = {}
Ctl.__index = Ctl
function Puppet.new(id, opts)
	local c = setmetatable({ id = id, list = {}, saved = {}, opts = opts or {}, fn = nil, owned = 0 }, Ctl)
	ctls[id] = c
	return c
end

function Ctl:_collide(m, on)
	if self.opts.solid then return end
	for _, p in ipairs(m:GetDescendants()) do
		if p:IsA("BasePart") then
			if not on then
				if self.saved[p] == nil then self.saved[p] = p.CanCollide end
				p.CanCollide = false
			elseif self.saved[p] ~= nil then
				p.CanCollide = self.saved[p]
				self.saved[p] = nil
			end
		end
	end
end

function Ctl:set(models)
	local keep = {}
	for _, m in ipairs(models) do keep[m] = true end
	for _, m in ipairs(self.list) do
		if not keep[m] then
			if Puppet.claims[m] == self.id then Puppet.claims[m] = nil end
			if m.Parent then self:_collide(m, true) end
		end
	end
	self.list = {}
	for _, m in ipairs(models) do
		if Puppet.claims[m] == nil or Puppet.claims[m] == self.id then
			Puppet.claims[m] = self.id
			self.list[#self.list + 1] = m
			self:_collide(m, false)
		end
	end
end

function Ctl:add(models)
	local all = table.clone(self.list)
	for _, m in ipairs(models) do all[#all + 1] = m end
	self:set(all)
end

function Ctl:drive(fn, mode) self.fn, self.mode = fn, mode end
function Ctl:count() return #self.list end

function Ctl:release()
	self.fn = nil
	self:set({})
	table.clear(self.saved)
end

function Ctl:step()
	local fn = self.fn
	if not fn then return end
	local n = #self.list
	local owned, alive = 0, {}
	for i = 1, n do
		local m = self.list[i]
		if m.Parent then
			alive[#alive + 1] = m
			local e = Puppet.entry(m)
			if e then
				if F.owns(e.root) then
					owned = owned + 1
					local out, vel, ang = fn(#alive, e, n)
					if out then
						if self.mode == "vel" then
							e.root.AssemblyLinearVelocity = out
							if vel then e.root.AssemblyAngularVelocity = vel end
						else
							e.root.CFrame = out
							e.root.AssemblyLinearVelocity = vel or Vector3.zero
							e.root.AssemblyAngularVelocity = ang or Vector3.zero
						end
					end
				else
					want(e)
				end
			end
		elseif Puppet.claims[m] == self.id then
			Puppet.claims[m] = nil
		end
	end
	if #alive ~= n then self.list = alive end
	self.owned = owned
end

Scheduler.heartbeat("puppet.drive", function()
	for _, c in pairs(ctls) do c:step() end
end)

function Puppet.releaseAll()
	for _, c in pairs(ctls) do c:release() end
	table.clear(queue)
	table.clear(queued)
end

local _ = lp
return Puppet
