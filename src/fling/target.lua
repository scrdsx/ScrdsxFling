-- Players tab: pick one player and fling / bring / void / loop-fling / spectate / go to them.
-- Fling / Bring / Void / Sky use the game's real grab calls through the Hand (fling/hand); Go to and Spectate need nothing.
local U = __import("core/util")
local Config = __import("core/config")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local State = __import("core/state")
local F = __import("game/ftap")
local Grab = __import("fling/grab")

local Target = {}
local cfg

local function picked()
	local name = cfg and cfg.player
	return name and U.Players:FindFirstChild(name)
end
Target.picked = picked

local function run(mode, ctx)
	local plr = picked()
	if not (plr and plr:IsA("Player")) then ctx.notify("Pick a player first", "warn", 2); return end
	task.spawn(function()
		local ok, why = Grab.act(plr, mode, { power = cfg.power, approach = cfg.approach })
		local VERB = { fling = "Flung", bring = "Brought", void = "Voided", sky = "Launched" }
		if ok then ctx.notify(("%s <b>%s</b>"):format(VERB[mode] or "Did", plr.DisplayName), "good", 2)
		else ctx.notify(tostring(why), "bad", 4) end
	end)
end

local spectating
local function spectate(plr)
	local cam = workspace.CurrentCamera
	local h = plr and plr.Character and plr.Character:FindFirstChildOfClass("Humanoid")
	if h then cam.CameraSubject = h; spectating = plr; return true end
	local mine = F.hum()
	if mine then cam.CameraSubject = mine end
	spectating = nil
	return false
end

Features.add({
	id = "target", page = "players", section = "Target", name = "Target", toggle = false,
	desc = "One player: fling, bring, void, spectate, go to",
	long = "Pick a player, then use the buttons. Fling / Bring / Void / Sky grab them with the game's own grab calls. Your reach is 20 studs: further than that, \"Go to them first\" hops you next to them and back (the server may log GotTeleported), or the Custom grab long-range spoof tries it from where you stand.",
	keywords = "player target fling bring void kill spectate goto teleport",
	settings = {
		{ key = "player", type = "choice", name = "Player", options = F.playerNames, default = "(nobody)" },
		{ key = "power", type = "slider", name = "Fling power", min = 200, max = 6000, step = 100, suffix = " studs/s", default = 2000 },
		{ key = "approach", type = "toggle", name = "Go to them first when out of reach (then come back)", default = false },
		{ type = "button", name = "Fling", run = function(_, ctx) run("fling", ctx) end },
		{ type = "button", name = "Bring to me", run = function(_, ctx) run("bring", ctx) end },
		{ type = "button", name = "Send to the void", danger = true, run = function(_, ctx) run("void", ctx) end },
		{ type = "button", name = "Launch to the sky", run = function(_, ctx) run("sky", ctx) end },
		{ type = "button", name = "Go to them", run = function(_, ctx)
			local plr = picked()
			local r = plr and plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
			local ok, _, me = F.alive()
			if r and ok then me.CFrame = r.CFrame * CFrame.new(0, 0, 4) else ctx.notify("Can't reach them", "bad", 2) end
		end },
		{ type = "button", name = "Spectate / stop", run = function(_, ctx)
			if spectating then spectate(nil); ctx.notify("Back to you", "info", 1.5); return end
			if spectate(picked()) then ctx.notify("Spectating " .. spectating.DisplayName, "info", 2) else ctx.notify("Pick a player first", "warn", 2) end
		end },
		{ type = "info", name = "Them", get = function()
			local plr = picked()
			if not plr then return "nobody picked" end
			local r = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
			local me = F.root()
			local d = (r and me) and math.floor((r.Position - me.Position).Magnitude) .. " studs away" or "no character"
			local Net = __import("game/net")
			return ("%s (@%s)  ·  %s%s%s"):format(plr.DisplayName, plr.Name, d, Grab.isFriend(plr) and "  ·  friend" or "",
				Net.heldValue(plr) and "  ·  being held" or "")
		end },
	},
	status = function(c) return c.player ~= "(nobody)" and c.player or "" end,
	start = function(c)
		cfg = c
		-- the picked player left: forget them
		U.Players.PlayerRemoving:Connect(function(plr)
			if c.player == plr.Name then Config.set("target", "player", "(nobody)") end
			if spectating == plr then spectate(nil) end
		end)
	end,
	stop = function() if spectating then spectate(nil) end end,
})

Features.add({
	id = "loopfling", page = "players", section = "Target", name = "Loop fling",
	desc = "Keeps flinging your target every few seconds",
	long = "Flings the picked player again and again (same settings as the Fling button). Stops by itself when they leave.",
	keywords = "loop fling target repeat annoy",
	settings = {
		{ key = "every", type = "slider", name = "Every", min = 0.5, max = 10, step = 0.5, suffix = " s", default = 2 },
		{ key = "mode", type = "choice", name = "Do what", options = { "Fling", "Void", "Sky", "Bring" }, default = "Fling" },
	},
	status = function(c) return c.enabled and (cfg and cfg.player or "") or "" end,
	start = function(c)
		local last = 0
		Scheduler.heartbeat("loopfling", function()
			if not c.enabled or Grab.busy or os.clock() - last < c.every then return end
			last = os.clock()
			local plr = picked()
			if not (plr and plr:IsA("Player")) then return end
			task.spawn(Grab.act, plr, c.mode:lower(), { power = cfg.power, approach = cfg.approach })
		end, 10)
	end,
})

local _ = State
return Target
