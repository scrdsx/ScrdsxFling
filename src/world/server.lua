-- Server tab: rejoin, server hop (smallest / random / biggest), copy a join script, join / leave alerts, "who grabbed me" alerts.
local U = __import("core/util")
local Features = __import("core/features")
local State = __import("core/state")
local Maid = __import("core/maid")
local Net = __import("game/net")

local lp = U.lp
local maid = Maid.new()
local TS = game:GetService("TeleportService")

local function rejoin()
	if #U.Players:GetPlayers() <= 1 then TS:Teleport(game.PlaceId, lp)
	else TS:TeleportToPlaceInstance(game.PlaceId, game.JobId, lp) end
end

local function servers()
	local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Desc&limit=100&excludeFullGames=true"):format(game.PlaceId)
	local ok, raw = pcall(function() return game:HttpGet(url) end)
	if not ok then return nil, "couldn't fetch the server list" end
	local ok2, data = pcall(U.Http.JSONDecode, U.Http, raw)
	if not ok2 or type(data) ~= "table" or type(data.data) ~= "table" then return nil, "server list was empty" end
	local out = {}
	for _, s in ipairs(data.data) do
		if s.id ~= game.JobId and tonumber(s.playing) and tonumber(s.maxPlayers) and s.playing < s.maxPlayers then out[#out + 1] = s end
	end
	return out
end

local function hop(mode, ctx)
	task.spawn(function()
		local list, why = servers()
		if not list or #list == 0 then ctx.notify(why or "no other servers", "warn", 3); return end
		local pick
		if mode == "Smallest" then
			table.sort(list, function(a, b) return a.playing < b.playing end); pick = list[1]
		elseif mode == "Biggest" then
			table.sort(list, function(a, b) return a.playing > b.playing end); pick = list[1]
		else pick = list[math.random(1, #list)] end
		ctx.notify(("Hopping to a server with %d players"):format(pick.playing), "info", 3)
		pcall(TS.TeleportToPlaceInstance, TS, game.PlaceId, pick.id, lp)
	end)
end

Features.add({
	id = "server", page = "server", section = "Server", name = "Server", toggle = false,
	desc = "Rejoin, hop servers, copy a join link",
	keywords = "rejoin server hop join copy",
	settings = {
		{ key = "mode", type = "choice", name = "Hop to", options = { "Smallest", "Random", "Biggest" }, default = "Smallest" },
		{ type = "button", name = "Server hop", run = function(c, ctx) hop(c.mode, ctx) end },
		{ type = "button", name = "Rejoin this server", run = function() rejoin() end },
		{ type = "button", name = "Copy join script", run = function(_, ctx)
			local s = ('game:GetService("TeleportService"):TeleportToPlaceInstance(%d, "%s")'):format(game.PlaceId, game.JobId)
			if setclipboard then setclipboard(s); ctx.notify("Copied", "good", 1.5) else ctx.notify("No clipboard in this executor", "warn", 2) end
		end },
		{ type = "info", name = "This server", get = function()
			return ("%d / %d players  ·  up %d min"):format(#U.Players:GetPlayers(), U.Players.MaxPlayers, math.floor(workspace.DistributedGameTime / 60))
		end },
	},
})

Features.add({
	id = "joinalerts", page = "server", section = "Alerts", name = "Join / leave alerts",
	desc = "A toast when someone joins or leaves",
	settings = { { key = "friends", type = "toggle", name = "Only friends", default = false } },
	start = function(c)
		local function ok(plr)
			if not c.friends then return true end
			local s, f = pcall(lp.IsFriendsWith, lp, plr.UserId)
			return s and f
		end
		maid:give(U.Players.PlayerAdded:Connect(function(plr)
			if c.enabled and ok(plr) then State.notify(("<b>%s</b> joined"):format(plr.DisplayName), "info", 3) end
		end))
		maid:give(U.Players.PlayerRemoving:Connect(function(plr)
			if c.enabled and ok(plr) then State.notify(("<b>%s</b> left"):format(plr.DisplayName), "info", 3) end
		end))
	end,
})

-- who grabbed me: GrabEvents.CreateGrabLine:OnClientEvent(player, part, offset) is the server telling everyone about a grab line
-- (seen in the dump's remote log); if the part is ours, that player has us.
Features.add({
	id = "grabalerts", page = "server", section = "Alerts", name = "Grab alerts",
	desc = "Tells you who grabbed you (and your toys)",
	settings = { { key = "toys", type = "toggle", name = "Also when someone grabs my toys", default = false } },
	start = function(c)
		task.spawn(function()
			local ge = U.RS:WaitForChild("GrabEvents", 30)
			local cg = ge and ge:WaitForChild("CreateGrabLine", 10)
			if not cg then return end
			maid:give(cg.OnClientEvent:Connect(function(plr, part)
				if not c.enabled or typeof(plr) ~= "Instance" or plr == lp or typeof(part) ~= "Instance" then return end
				if lp.Character and part:IsDescendantOf(lp.Character) then
					State.notify(("<b>%s</b> grabbed you"):format(plr.DisplayName), "warn", 2.5)
				elseif c.toys then
					local mine = Net.myToys()
					if mine and part:IsDescendantOf(mine) then State.notify(("%s grabbed your %s"):format(plr.DisplayName, part.Parent and part.Parent.Name or "toy"), "info", 2) end
				end
			end))
		end)
	end,
})

Features.onUnload(function() maid:clean() end)
return true
