-- Protection: anti-grab, anti-ragdoll, anti-void, anti-fling.
-- Protection: anti-grab, anti-correction, anti-ragdoll, anti-void, anti-fling. Game facts in game/net.lua.
local U = __import("core/util")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local State = __import("core/state")
local Maid = __import("core/maid")
local F = __import("game/ftap")
local Units = __import("game/units")
local Ghost = __import("player/ghost")
local Net = __import("game/net")

local lp = U.lp
local maid = Maid.new()
local Protect = { grabbed = false, grabs = 0 }

-- last place we stood on something solid, used by anti-void and "snap back"
local safe = { cf = nil, at = 0 }
Scheduler.heartbeat("protect.safe", function()
	local ok, h, r = F.alive()
	if not ok or Protect.grabbed or F.held() or Net.isHeld() then return end
	if h.FloorMaterial ~= Enum.Material.Air and r.Position.Y > F.voidY() + 60 and r.AssemblyLinearVelocity.Magnitude < 80 then
		safe.cf, safe.at = r.CFrame, os.clock()
	end
end, 4)

-- ANTI-GRAB --------------------------------------------------------------------------------------------------------------------------
-- Held = LocalPlayer.IsHeld (the game's own flag, set by the server), backed up by "someone else owns our root".
-- The game's escape is CharacterEvents.Struggle:FireServer() (HumanoidStateTypeByGettingFlung "doStruggle"); while you're held it
-- also sets Humanoid.Sit and turns jumping off.
local lastStruggle, preGrab = 0, nil
Features.add({
	id = "antigrab", page = "player", section = "Protection", name = "Anti-grab",
	desc = "Breaks free the moment someone picks you up",
	long = "Spams the game's own Struggle escape while you're held, and the instant you're free kills the throw velocity and can put you back where you were grabbed. Ghost (Underground) stops grabs before they happen.",
	keywords = "antigrab grab struggle protect fling throw escape",
	settings = {
		{ key = "rate", type = "slider", name = "Struggles per second", min = 2, max = 30, step = 1, default = 12 },
		{ key = "cancelThrow", type = "toggle", name = "Kill throw velocity when released", default = true },
		{ key = "snapBack", type = "toggle", name = "Walk back to where you were grabbed", default = false },
		{ key = "ghost", type = "toggle", name = "Ghost for 2 s after you get free", default = true },
		{ key = "toast", type = "toggle", name = "Notify on grab", default = true },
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
			local held = Net.isHeld() or F.held()
			local now = os.clock()
			if held and not Protect.grabbed then
				Protect.grabbed = true
				Protect.grabs = Protect.grabs + 1
				preGrab = safe.cf
				if c.toast then State.notify("<b>Grabbed</b> - struggling", "warn", 1.5) end
			end
			if held then
				if now - lastStruggle > 1 / c.rate then
					lastStruggle = now
					Net.struggle()
				end
				return
			end
			if Protect.grabbed then
				Protect.grabbed = false
				if c.cancelThrow and F.owns(r) then
					r.AssemblyLinearVelocity = Vector3.zero
					r.AssemblyAngularVelocity = Vector3.zero
				end
				if c.snapBack and preGrab then h:MoveTo(preGrab.Position) end
				pcall(h.ChangeState, h, Enum.HumanoidStateType.GettingUp)
				if c.ghost then Ghost.force(2) end
			end
		end)
	end,
})

-- ANTI-CORRECTION --------------------------------------------------------------------------------------------------------------------
-- The server's anti-cheat answers through GameCorrectionEvents: GameCorrectionsNotify(reason) shows a banner, StopAllVelocity()
-- and TeleportToGround(cf) are carried out by YOUR client (the StopVelocity script in your character). Blocking those two client
-- listeners means the server can flag you but can't freeze or move you.
local corr = { count = 0, last = "none", log = {} }
Protect.corrections = corr
local blocked = {}
local function setBlocked(on)
	for _, name in ipairs({ "GameCorrectionEvents.StopAllVelocity", "GameCorrectionEvents.TeleportToGround" }) do
		local r = Net.ev(name)
		if r and getconnections then
			local ok, list = pcall(getconnections, r.OnClientEvent)
			if ok and type(list) == "table" then
				for _, conn in ipairs(list) do
					if on then
						if pcall(function() conn:Disable() end) then blocked[conn] = true end
					elseif blocked[conn] then
						pcall(function() conn:Enable() end)
						blocked[conn] = nil
					end
				end
			end
		end
	end
end
Features.add({
	id = "anticorrect", page = "player", section = "Protection", name = "Anti-correction",
	desc = "The server can't freeze you or teleport you back",
	long = "Turns off the two game listeners that carry out the server's corrections (StopAllVelocity, TeleportToGround) and logs every flag the server raises (NonsenseGrab, Flying, GotTeleported, MovedOtherPlayerTooQuickly...) so you can see which feature tripped it.",
	keywords = "anticheat correction teleport freeze flags log",
	settings = {
		{ key = "block", type = "toggle", name = "Block freeze / teleport-back", default = true },
		{ key = "toast", type = "toggle", name = "Notify every server flag", default = true },
		{ type = "info", name = "Last flags", mono = true, get = function()
			if #corr.log == 0 then return "none yet" end
			return table.concat(corr.log, "\n")
		end },
	},
	status = function(c) return c.enabled and (corr.count .. " flags") or "" end,
	start = function(c)
		task.spawn(function()
			local n = U.RS:WaitForChild("GameCorrectionEvents", 30)
			n = n and n:WaitForChild("GameCorrectionsNotify", 10)
			if not n then return end
			maid:give(n.OnClientEvent:Connect(function(reason)
				corr.count = corr.count + 1
				corr.last = tostring(reason)
				table.insert(corr.log, 1, os.date("%H:%M:%S") .. "  " .. corr.last)
				if #corr.log > 8 then table.remove(corr.log) end
				if c.enabled and c.toast then
					State.notify(("<b>Server flag</b>: %s"):format(Net.CORRECTION_TEXT[corr.last] or corr.last), "bad", 4)
				end
			end))
		end)
		-- the StopVelocity script lives in the character: block its new connections after every respawn
		maid:give(lp.CharacterAdded:Connect(function()
			task.wait(2)
			if c.enabled and c.block then setBlocked(true) end
		end))
		__import("core/config").on("anticorrect", "block", function(v) if c.enabled then setBlocked(v) end end)
	end,
	onToggle = function(on, c) setBlocked(on and c.block) end,
	stop = function() setBlocked(false) end,
})

-- KICK GUARD ------------------------------------------------------------------------------------------------------------------------
-- A kick from the SERVER can't be stopped from the client. What can be done: block kicks that the game's own LocalScripts ask for
-- (LocalPlayer:Kick() from a client anti-cheat), and write down every kick with what was running, so the cause can be found.
local kickLog = { blocked = 0, last = "none" }
Protect.kicks = kickLog
local kickHooked = false
local function hookKick(c)
	if kickHooked or not (hookmetamethod and getnamecallmethod and checkcaller) then return end
	kickHooked = true
	local cc = newcclosure or function(f) return f end
	local old
	old = hookmetamethod(game, "__namecall", cc(function(self, ...)
		if self == lp and not checkcaller() and getnamecallmethod() == "Kick" and c.enabled and c.block then
			kickLog.blocked = kickLog.blocked + 1
			kickLog.last = tostring((...))
			task.defer(State.notify, "<b>Kick guard</b>: blocked a client kick (" .. kickLog.last .. ")", "warn", 5)
			return nil
		end
		return old(self, ...)
	end))
	if hookfunction then
		pcall(function()
			local oldKick
			oldKick = hookfunction(lp.Kick, cc(function(self, ...)
				if self == lp and not checkcaller() and c.enabled and c.block then
					kickLog.blocked = kickLog.blocked + 1
					kickLog.last = tostring((...))
					return nil
				end
				return oldKick(self, ...)
			end))
		end)
	end
end
local function writeKick(msg)
	if not writefile then return end
	local on = {}
	for _, f in ipairs(Features.list) do if f.toggle and f.cfg.enabled then on[#on + 1] = f.name end end
	local lines = {
		os.date("%Y-%m-%d %H:%M:%S") .. "  kicked: " .. tostring(msg),
		"  on: " .. table.concat(on, ", "),
		"  server flags this session: " .. corr.count .. " (last: " .. table.concat(corr.log, " | ") .. ")",
		"",
	}
	pcall(function()
		U.ensureDir(U.DIR)
		local file = U.DIR .. "/kicks.txt"
		local old = (isfile and isfile(file) and readfile(file)) or ""
		writefile(file, table.concat(lines, "\n") .. "\n" .. old)
	end)
end
Features.add({
	id = "kickguard", page = "player", section = "Protection", name = "Kick guard", default = true,
	desc = "Blocks client-side kicks and logs every kick to a file",
	long = "Stops the game's own client scripts from kicking you (LocalPlayer:Kick). Kicks done by the server can't be blocked from the client; those get written to ScrdsxFling/kicks.txt with what you had on and the server flags that came before, so we can see which feature trips it.",
	keywords = "kick ban guard anticheat log",
	settings = {
		{ key = "block", type = "toggle", name = "Block client kicks", default = true },
		{ key = "log", type = "toggle", name = "Write kicks to ScrdsxFling/kicks.txt", default = true },
		{ type = "info", name = "Blocked", get = function() return kickLog.blocked .. " (last: " .. kickLog.last .. ")" end },
	},
	status = function(c) return c.enabled and (kickLog.blocked > 0 and (kickLog.blocked .. " blocked") or "armed") or "" end,
	start = function(c)
		hookKick(c)
		maid:give(game:GetService("GuiService").ErrorMessageChanged:Connect(function(msg)
			if msg and msg ~= "" and c.log then writeKick(msg) end
		end))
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
	long = "Stands you back up whenever your humanoid flops (unless someone is holding you). The game's own ragdoll is a server flag (Humanoid.Ragdolled) with server-side joints, so a hard ragdoll from a hit can still knock you over for a moment.",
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
	if not ok or F.held() or Net.isHeld() then return end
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
