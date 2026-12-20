-- Protection: anti-grab, anti-ragdoll, anti-void, anti-fling.
-- "Grabbed" = someone else owns our root's physics (see game/ftap F.held). That is how a grab moves you in FTAP; the struggle remote is
-- looked up by name ("struggle") and only fired if the game has one, never guessed.
local U = __import("core/util")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local State = __import("core/state")
local Maid = __import("core/maid")
local F = __import("game/ftap")
local Units = __import("game/units")
local Ghost = __import("player/ghost")

local lp = U.lp
local maid = Maid.new()
local Protect = { grabbed = false, grabs = 0 }

-- last place we stood on something solid, used by anti-void and "snap back"
local safe = { cf = nil, at = 0 }
Scheduler.heartbeat("protect.safe", function()
	local ok, h, r = F.alive()
	if not ok or Protect.grabbed or F.held() then return end
	if h.FloorMaterial ~= Enum.Material.Air and r.Position.Y > F.voidY() + 60 and r.AssemblyLinearVelocity.Magnitude < 80 then
		safe.cf, safe.at = r.CFrame, os.clock()
	end
end, 4)

-- ANTI-GRAB --------------------------------------------------------------------------------------------------------------------------
local heldSince, lastStruggle, preGrab = 0, 0, nil
Features.add({
	id = "antigrab", page = "player", section = "Protection", name = "Anti-grab",
	desc = "Fights back when someone picks you up",
	long = "Notices the moment another player owns your body (that's what a grab is). It spams the game's struggle remote if it has one, and the instant you're free again it kills the throw velocity and can put you back where you stood. Ghost (Underground) stops grabs before they happen.",
	keywords = "antigrab grab struggle protect fling throw",
	settings = {
		{ key = "struggle", type = "toggle", name = "Spam the game's struggle remote", default = true },
		{ key = "cancelThrow", type = "toggle", name = "Kill throw velocity when released", default = true },
		{ key = "snapBack", type = "toggle", name = "Teleport back to where you were grabbed", default = true },
		{ key = "ghost", type = "toggle", name = "Ghost for 2 s after you get free", default = true },
		{ key = "toast", type = "toggle", name = "Notify on grab", default = true },
		{ type = "info", name = "Struggle remote", get = function()
			local r = F.findRemote("struggle")
			return r and r:GetFullName() or "none found in ReplicatedStorage"
		end },
	},
	status = function(c)
		if not c.enabled then return "" end
		return Protect.grabbed and "HELD" or (Protect.grabs .. " grabs")
	end,
	start = function(c)
		Scheduler.heartbeat("antigrab", function()
			if not c.enabled then Protect.grabbed = false; return end
			local ok, h, r = F.alive()
			if not ok then Protect.grabbed = false; return end
			local held = F.held()
			local now = os.clock()
			if held and not Protect.grabbed then
				Protect.grabbed, heldSince = true, now
				Protect.grabs = Protect.grabs + 1
				preGrab = safe.cf
				if c.toast then State.notify("<b>Grabbed</b> - fighting it", "warn", 1.5) end
			end
			if held then
				if c.struggle and now - lastStruggle > 0.08 then
					lastStruggle = now
					local rem = F.findRemote("struggle")
					if rem then pcall(rem.FireServer, rem) end
				end
				pcall(function() h.Sit = false end)
				return
			end
			if Protect.grabbed then
				-- we own ourselves again
				Protect.grabbed = false
				if c.cancelThrow then
					r.AssemblyLinearVelocity = Vector3.zero
					r.AssemblyAngularVelocity = Vector3.zero
				end
				if c.snapBack and preGrab then r.CFrame = preGrab end
				pcall(h.ChangeState, h, Enum.HumanoidStateType.GettingUp)
				if c.ghost then Ghost.force(2) end
			end
		end)
	end,
})

-- ANTI-RAGDOLL -----------------------------------------------------------------------------------------------------------------------
local RAG = { Enum.HumanoidStateType.Ragdoll, Enum.HumanoidStateType.FallingDown }
local ragConn
local function setRag(h, enabled)
	for _, s in ipairs(RAG) do pcall(h.SetStateEnabled, h, s, enabled) end
end
local function hookHum(c)
	if ragConn then ragConn:Disconnect(); ragConn = nil end
	local h = F.hum()
	if not h then return end
	setRag(h, not c.enabled)
	ragConn = h.StateChanged:Connect(function(_, new)
		if not c.enabled then return end
		if new == Enum.HumanoidStateType.Ragdoll or new == Enum.HumanoidStateType.FallingDown or new == Enum.HumanoidStateType.Physics then
			if not F.held() then pcall(h.ChangeState, h, Enum.HumanoidStateType.GettingUp) end
		end
	end)
end
Features.add({
	id = "antiragdoll", page = "player", section = "Protection", name = "Anti-ragdoll",
	desc = "Get straight back up after a hit",
	long = "Turns off the ragdoll / falling-down states on your humanoid and stands you up whenever the game flops you (unless someone is holding you).",
	keywords = "ragdoll knock stand up",
	start = function(c)
		hookHum(c)
		maid:give(lp.CharacterAdded:Connect(function(ch)
			ch:WaitForChild("Humanoid", 10)
			hookHum(c)
		end))
		Scheduler.heartbeat("antiragdoll", function()
			if not c.enabled then return end
			local h = F.hum()
			if h and h.PlatformStand and not F.held() then h.PlatformStand = false end
		end, 10)
	end,
	onToggle = function(on)
		local h = F.hum()
		if h then setRag(h, not on) end
	end,
	stop = function()
		if ragConn then ragConn:Disconnect(); ragConn = nil end
		local h = F.hum()
		if h then setRag(h, true) end
	end,
})

-- ANTI-VOID + ANTI-FLING -------------------------------------------------------------------------------------------------------------
-- checked on Stepped (before physics, after Ghost has put the real values back), so a fake ghost velocity never trips it
local stats = { voids = 0, flings = 0 }
Features.add({
	id = "antivoid", page = "player", section = "Protection", name = "Anti-void",
	desc = "Pulls you back before you fall out of the map", default = true,
	long = "When you drop close to the kill height, you're put back on the last ground you stood on with no velocity.",
	keywords = "void fall kill height safe",
	settings = {
		{ key = "margin", type = "slider", name = "Rescue this far above the kill height", min = 10, max = 200, step = 5, suffix = " studs", default = 40 },
	},
	status = function(c) return c.enabled and (stats.voids .. " saves") or "" end,
})
Features.add({
	id = "antifling", page = "player", section = "Protection", name = "Anti-fling",
	desc = "Stops you flying off when something launches you",
	long = "Caps your speed when it jumps past the limit (and you're not the one flying), and can turn collisions off with other players so their spinning bodies can't touch you.",
	keywords = "antifling velocity collide spin",
	settings = {
		{ key = "limit", type = "slider", name = "Speed limit", min = 60, max = 600, step = 10, suffix = " studs/s", default = 160 },
		{ key = "noCollide", type = "toggle", name = "No collision with other players", default = true },
	},
	status = function(c) return c.enabled and (stats.flings .. " stopped") or "" end,
})

local function stepped()
	local void = Features.byId.antivoid.cfg
	local fling = Features.byId.antifling.cfg
	if not (void.enabled or fling.enabled) then return end
	local ok, _, r = F.alive()
	if not ok or F.held() then return end
	if void.enabled and r.Position.Y < F.voidY() + void.margin and safe.cf then
		r.CFrame = safe.cf
		r.AssemblyLinearVelocity, r.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
		stats.voids = stats.voids + 1
		State.notify("Saved you from the void", "good", 1.5)
		return
	end
	if fling.enabled then
		local flying = Features.byId.fly and Features.byId.fly.cfg.enabled
		local v = r.AssemblyLinearVelocity
		if not flying and v.Magnitude > fling.limit then
			r.AssemblyLinearVelocity = v.Unit * math.min(fling.limit * 0.25, 40)
			r.AssemblyAngularVelocity = Vector3.zero
			stats.flings = stats.flings + 1
		end
		if r.AssemblyAngularVelocity.Magnitude > 40 and not Ghost.active() then r.AssemblyAngularVelocity = Vector3.zero end
		if fling.noCollide then
			for _, u in ipairs(Units.list) do
				local m = u.model
				if m.Parent then
					for _, p in ipairs(m:GetChildren()) do
						if p:IsA("BasePart") and p.CanCollide then p.CanCollide = false end
					end
				end
			end
		end
	end
end
maid:give(U.RunService.Stepped:Connect(function() pcall(stepped) end))

Features.onUnload(function()
	maid:clean()
	if ragConn then ragConn:Disconnect(); ragConn = nil end
end)

return Protect
