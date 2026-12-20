-- Auto tab: slot machine auto-spin, plot claim / keep time / walk through barriers, anti-AFK.
-- From the dump (place version 6005):
--   workspace.Slots: 5 "Slots" machines, each with a SlotHandle model (BallOctagon / LightBall / Base parts). SlotEvents.SlotTime
--     fires your seconds-until-the-next-spin (SlotTimes LocalScript: <= 0 = "SPIN READY"); SlotEvents.SlotOutOfOrder(machine, bool).
--     The spin itself is the handle being grabbed and pulled - done here with the real grab calls (best guess: the server script
--     wasn't in the dump).
--   workspace.Plots.PlotN: PlotSign.Sign (one per member slot) with Plus.PlusGrabPart (join / claim) and Minus.MinusGrabPart (leave),
--     ThisPlotsOwners holds StringValues (Value = owner name) with a TimeRemainingNum IntValue; Barrier.PlotBarrier parts keep
--     non-members out. Buttons are pressed by grabbing them, like everything in this game.
--   DataRemoteEvent payload has Money (the coins shown top-right).
local U = __import("core/util")
local Config = __import("core/config")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local State = __import("core/state")
local Maid = __import("core/maid")
local F = __import("game/ftap")
local Net = __import("game/net")
local Hand = __import("fling/hand")

local lp = U.lp
local maid = Maid.new()
local Auto = { slotTime = nil, coins = nil, coinsStart = nil, spins = 0 }

-- coins (Money in the data payload)
task.spawn(function()
	local de = U.RS:WaitForChild("DataEvents", 30)
	local r = de and de:WaitForChild("DataRemoteEvent", 10)
	if r then
		maid:give(r.OnClientEvent:Connect(function(data)
			if type(data) == "table" and tonumber(data.Money) then
				Auto.coins = tonumber(data.Money)
				Auto.coinsStart = Auto.coinsStart or Auto.coins
			end
		end))
	end
end)

-- press a grab-button part: real grab cycle (camera spoofed inside reach), optionally standing next to it first
local function press(part, walk, hold)
	if not part then return false end
	local _, _, me = F.alive()
	local back
	if walk and me and (part.Position - me.Position).Magnitude > Net.reach() - 3 then
		back = me.CFrame
		me.CFrame = CFrame.new(part.Position + Vector3.new(0, 3, 0)) * CFrame.new(0, 0, 5)
		me.AssemblyLinearVelocity = Vector3.zero
		task.wait(0.15)
	end
	Net.grab(part, Hand.camCF(part))
	task.wait(hold or 0.25)
	if F.owns(part) then
		part.AssemblyLinearVelocity = Vector3.new(0, -40, 0) -- pull (levers)
		task.wait(0.15)
	end
	Net.release(part)
	if back and me.Parent then
		me.CFrame = back
		me.AssemblyLinearVelocity = Vector3.zero
	end
	return true
end
Auto.press = press

-- SLOTS ------------------------------------------------------------------------------------------------------------------------------
local outOfOrder = {}
local function machines()
	local f = workspace:FindFirstChild("Slots")
	local out = {}
	if not f then return out end
	for _, m in ipairs(f:GetChildren()) do
		local h = m:FindFirstChild("SlotHandle")
		if h and not outOfOrder[m] then out[#out + 1] = { m = m, handle = h } end
	end
	return out
end
local function handlePart(h)
	return h:FindFirstChild("BallOctagon") or h:FindFirstChild("LightBall") or h:FindFirstChildWhichIsA("BasePart")
end
local function nearestMachine()
	local me = F.root()
	local best, bd = nil, math.huge
	for _, e in ipairs(machines()) do
		local p = handlePart(e.handle)
		if p then
			local d = me and (p.Position - me.Position).Magnitude or 0
			if d < bd then best, bd = e, d end
		end
	end
	return best
end
local function spin(walk)
	local e = nearestMachine()
	if not e then return false, "no working slot machine" end
	Auto.spins = Auto.spins + 1
	return press(handlePart(e.handle), walk, 0.35)
end

Features.add({
	id = "autospin", page = "auto", section = "Coins", name = "Auto-spin",
	desc = "Pulls a slot machine the moment your spin is ready",
	long = "Listens to the game's own spin timer (SlotEvents.SlotTime) and pulls the nearest working slot handle with the real grab the second it hits 0. \"Go to the machine\" hops you over and back. The server side of the slot wasn't in the dump, so if pulls don't pay, tell me what the machine does when you pull it by hand.",
	keywords = "slot spin coins money auto farm",
	settings = {
		{ key = "walk", type = "toggle", name = "Go to the machine (and back)", default = true },
		{ type = "button", name = "Spin now", run = function(c, ctx)
			task.spawn(function()
				local ok, why = spin(c.walk)
				if not ok then ctx.notify(tostring(why), "warn", 2) end
			end)
		end },
		{ type = "info", name = "Next spin", get = function()
			if Auto.slotTime == nil then return "waiting for the timer" end
			if Auto.slotTime <= 0 then return "READY" end
			return ("%d:%02d"):format(math.floor(Auto.slotTime / 60), Auto.slotTime % 60)
		end },
		{ type = "info", name = "Coins", get = function()
			if not Auto.coins then return "unknown yet" end
			return ("%d  (+%d this session, %d spins)"):format(Auto.coins, Auto.coins - (Auto.coinsStart or Auto.coins), Auto.spins)
		end },
	},
	status = function() return Auto.slotTime and (Auto.slotTime <= 0 and "ready" or (Auto.slotTime .. "s")) or "" end,
	start = function(c)
		task.spawn(function()
			local se = U.RS:WaitForChild("SlotEvents", 30)
			if not se then return end
			local st = se:WaitForChild("SlotTime", 10)
			local oo = se:WaitForChild("SlotOutOfOrder", 10)
			if st then
				maid:give(st.OnClientEvent:Connect(function(secs)
					Auto.slotTime = tonumber(secs)
				end))
			end
			if oo then
				maid:give(oo.OnClientEvent:Connect(function(m, on) if typeof(m) == "Instance" then outOfOrder[m] = on == true or nil end end))
			end
		end)
		local busy, last = false, 0
		Scheduler.heartbeat("autospin", function()
			if not c.enabled or busy or Auto.slotTime == nil or Auto.slotTime > 0 or os.clock() - last < 6 then return end
			if Net.isHeld() or Hand.anyHeld() then return end
			busy, last = true, os.clock()
			task.spawn(function()
				spin(c.walk)
				busy = false
			end)
		end, 2)
	end,
})

-- PLOTS ------------------------------------------------------------------------------------------------------------------------------
local function plots()
	local f = workspace:FindFirstChild("Plots")
	local out = {}
	if not f then return out end
	for _, p in ipairs(f:GetChildren()) do
		if p:IsA("Model") and p:FindFirstChild("PlotSign") then out[#out + 1] = p end
	end
	table.sort(out, function(a, b) return a.Name < b.Name end)
	return out
end
local function owners(plot)
	local o = plot.PlotSign:FindFirstChild("ThisPlotsOwners")
	local out = {}
	if not o then return out end
	for _, v in ipairs(o:GetChildren()) do
		if v:IsA("StringValue") and v.Value ~= "" then
			local t = v:FindFirstChild("TimeRemainingNum")
			out[#out + 1] = { name = v.Value, time = t and t.Value or nil, value = v }
		end
	end
	return out
end
local function plusPart(plot)
	for _, d in ipairs(plot.PlotSign:GetDescendants()) do
		if d.Name == "PlusGrabPart" and d:IsA("BasePart") then return d end
	end
end
local function plotLabel(plot)
	local o = owners(plot)
	if #o == 0 then return plot.Name .. "  (free)" end
	return ("%s  (%s%s)"):format(plot.Name, o[1].name, #o > 1 and (" +" .. (#o - 1)) or "")
end
local function myPlot()
	for _, p in ipairs(plots()) do
		for _, o in ipairs(owners(p)) do
			if o.name == lp.Name then return p, o end
		end
	end
end
local function playersIn(plot)
	-- characters inside a plot are moved to workspace.PlotItems.PlayersInPlots; count the ones near this plot's sign
	local n = 0
	local pip = workspace:FindFirstChild("PlotItems") and workspace.PlotItems:FindFirstChild("PlayersInPlots")
	local sign = plusPart(plot)
	if pip and sign then
		for _, ch in ipairs(pip:GetChildren()) do
			local r = ch:FindFirstChild("HumanoidRootPart")
			if r and (r.Position - sign.Position).Magnitude < 120 then n = n + 1 end
		end
	end
	return n
end

local barrierSaved = {}
local function setBarriers(off)
	for _, p in ipairs(plots()) do
		local b = p:FindFirstChild("Barrier")
		if b then
			for _, part in ipairs(b:GetDescendants()) do
				if part:IsA("BasePart") then
					if off then
						if barrierSaved[part] == nil then barrierSaved[part] = part.CanCollide end
						part.CanCollide = false
					elseif barrierSaved[part] ~= nil then
						part.CanCollide = barrierSaved[part]
						barrierSaved[part] = nil
					end
				end
			end
		end
	end
end

Features.add({
	id = "plots", page = "auto", section = "Plots", name = "Plots", toggle = false,
	desc = "Claim a house plot from anywhere, see who owns what",
	long = "Plots are joined by grabbing the + button on their sign; this does that with the real grab (hopping you to the sign and back if you want). The list shows each plot's owner and how many players stand in it.",
	keywords = "plot claim house owner",
	settings = {
		{ key = "plot", type = "choice", name = "Plot", options = function()
			local o = {}
			for _, p in ipairs(plots()) do o[#o + 1] = p.Name end
			return o
		end, label = function(n)
			local p = workspace:FindFirstChild("Plots") and workspace.Plots:FindFirstChild(n)
			return p and plotLabel(p) or n
		end, default = "Plot1" },
		{ key = "walk", type = "toggle", name = "Go to the sign (and back)", default = true },
		{ type = "button", name = "Claim / join plot", run = function(c, ctx)
			local p = workspace:FindFirstChild("Plots") and workspace.Plots:FindFirstChild(c.plot)
			local part = p and plusPart(p)
			if not part then ctx.notify("Can't find that plot's sign", "bad", 2); return end
			task.spawn(function()
				press(part, c.walk)
				task.wait(0.6)
				local mine = myPlot()
				ctx.notify(mine and ("You're in <b>" .. mine.Name .. "</b>") or "Pressed + (no change yet - it may be taken)", mine and "good" or "warn", 3)
			end)
		end },
		{ type = "info", name = "This plot", get = function(c)
			local p = workspace:FindFirstChild("Plots") and workspace.Plots:FindFirstChild(c.plot)
			if not p then return "-" end
			local o = owners(p)
			local who = {}
			for _, e in ipairs(o) do who[#who + 1] = e.name .. (e.time and (" " .. e.time .. "s") or "") end
			return ("%s\n%d players inside"):format(#who > 0 and table.concat(who, ", ") or "AVAILABLE", playersIn(p))
		end },
		{ type = "info", name = "Yours", get = function()
			local p, o = myPlot()
			return p and ("%s  ·  %s s left"):format(p.Name, tostring(o.time or "?")) or "none"
		end },
	},
})

Features.add({
	id = "keepplot", page = "auto", section = "Plots", name = "Preserve time",
	desc = "Re-presses your plot's + before its timer runs out",
	long = "Your plot ownership has a timer (TimeRemainingNum on the sign). When it drops under the threshold this presses your plot's + button again with the real grab. If the game wants something else to refresh it, the timer shown here will keep falling - tell me.",
	keywords = "plot time keep preserve timer",
	settings = {
		{ key = "under", type = "slider", name = "Refresh when under", min = 5, max = 120, step = 5, suffix = " s", default = 30 },
		{ key = "walk", type = "toggle", name = "Go to the sign (and back)", default = false },
	},
	status = function()
		local p, o = myPlot()
		return p and (tostring(o.time or "?") .. "s") or "no plot"
	end,
	start = function(c)
		local last = 0
		Scheduler.heartbeat("keepplot", function()
			if not c.enabled or os.clock() - last < 8 then return end
			local p, o = myPlot()
			if not (p and o.time) or o.time > c.under then return end
			last = os.clock()
			task.spawn(press, plusPart(p), c.walk)
		end, 1)
	end,
})

Features.add({
	id = "nobarrier", page = "auto", section = "Plots", name = "Walk through barriers",
	desc = "Plot barriers stop blocking you",
	long = "Turns off collision on every plot's barrier walls on your side only. Your character's movement is yours, so you walk into any house plot. The server may still move you out (it moved you with RemovePlayerFromOtherPlots in the dump).",
	keywords = "barrier plot house glitch noclip enter",
	start = function(c)
		Scheduler.heartbeat("nobarrier", function() if c.enabled then setBarriers(true) end end, 0.5)
	end,
	onToggle = function(on) setBarriers(on) end,
	stop = function() setBarriers(false) end,
})

-- ANTI-AFK ---------------------------------------------------------------------------------------------------------------------------
Features.add({
	id = "antiafk", page = "auto", section = "Misc", name = "Anti-AFK", default = true,
	desc = "No 20-minute idle kick",
	start = function(c)
		local vu = game:GetService("VirtualUser")
		maid:give(lp.Idled:Connect(function()
			if not c.enabled then return end
			pcall(function()
				vu:CaptureController()
				vu:ClickButton2(Vector2.new())
			end)
		end))
	end,
})

Features.onUnload(function()
	maid:clean()
	setBarriers(false)
end)

local _ = { Config, State }
return Auto
