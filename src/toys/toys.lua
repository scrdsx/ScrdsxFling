-- Toys tab: spawner, spawn loop, clear-my-toys, toy ESP. Pin (build) lives in fling/grab and shows on this tab too.
-- Spawn = MenuToys.SpawnToyRemoteFunction:InvokeServer(name, cameraCFrame, RotateOrientPart.Orientation), answers "SpawnedToy",
-- "LeaveThePlot" (you're standing in someone's plot) or "YouDontOwnToy". Your toys live in workspace.<you>SpawnedInToys; the server
-- caps them with LocalPlayer.ToysLimitCap / UsedToyPoints. Destroy = MenuToys.DestroyToy:FireServer(toyModel).
local U = __import("core/util")
local Config = __import("core/config")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local State = __import("core/state")
local F = __import("game/ftap")
local Net = __import("game/net")
local Hand = __import("fling/hand")
local Overlay = __import("ui/overlay")
local Theme = __import("ui/theme")
local TD = __import("game/toydata")

local lp = U.lp
local cfg

local function spawnCF(where)
	local cam = workspace.CurrentCamera.CFrame
	if where == "At crosshair" then
		local p = RaycastParams.new()
		p.FilterType = Enum.RaycastFilterType.Exclude
		p.FilterDescendantsInstances = { lp.Character, workspace.CurrentCamera }
		local hit = workspace:Raycast(cam.Position, cam.LookVector * 400, p)
		if hit then
			-- a camera standing 8 studs back from the spot, looking at it (the game spawns in front of the camera it gets)
			local pos = hit.Position - cam.LookVector * 8 + Vector3.new(0, 2, 0)
			return CFrame.lookAt(pos, hit.Position)
		end
	end
	return cam
end

local function spawn(ctx)
	local name = cfg.toy
	if not name or name == "(none found)" then ctx.notify("Pick a toy first", "warn", 2); return end
	task.spawn(function()
		local ok, res = Net.spawnToy(name, spawnCF(cfg.where))
		TD.learn(name, res)
		if ok then ctx.notify("Spawned <b>" .. name .. "</b>", "good", 1.5)
		elseif res == "YouDontOwnToy" then ctx.notify("You don't own " .. name, "bad", 3)
		elseif res == "LeaveThePlot" then ctx.notify("Leave the plot you're standing in first", "warn", 3)
		else ctx.notify("Spawn failed: " .. tostring(res), "bad", 3) end
	end)
end

local function limitText()
	local used, cap = lp:FindFirstChild("UsedToyPoints"), lp:FindFirstChild("ToysLimitCap")
	if used and cap then return ("%s / %s toy points"):format(tostring(used.Value), tostring(cap.Value)) end
	return "limit unknown"
end

Features.add({
	id = "spawner", page = "toys", section = "Spawn", name = "Toy spawner", toggle = false,
	desc = "Spawn any toy you own, anywhere you look",
	long = "Spawns through the game's own toy menu remote. \"At crosshair\" sends a camera position next to the spot you look at, so the toy lands there instead of in front of you (the server may refuse far spots).",
	keywords = "toy spawn spawner build items",
	settings = {
		{ key = "ownedOnly", type = "toggle", name = "Only toys I own", default = true },
		{ key = "toy", type = "choice", name = "Toy", options = function() return TD.names(cfg and cfg.ownedOnly) end, label = TD.pretty, default = "PalletLightBrown" },
		{ type = "info", name = "About it", get = function(c)
			local i = TD.info(c.toy)
			if not i then return "not in the catalog" end
			return ("%s  ·  %s coins  ·  %s toy points  ·  %s\n%s"):format(tostring(i.FakeName), tostring(i.Price), tostring(i.SpacePoints),
				TD.isOwned(c.toy) and "owned" or (TD.owned and "not owned" or "ownership unknown"), tostring(i.Description or ""))
		end },
		{ key = "where", type = "choice", name = "Spawn", options = { "In front", "At crosshair" }, default = "In front" },
		{ type = "button", name = "Spawn", run = function(_, ctx) spawn(ctx) end },
		{ type = "button", name = "Clear my toys", danger = true, run = function(_, ctx)
			local folder = Net.myToys()
			local rem = Net.ev("MenuToys.DestroyToy")
			if not (folder and rem) then ctx.notify("No toys / no destroy remote", "warn", 2); return end
			local n = 0
			for _, m in ipairs(folder:GetChildren()) do
				if m:IsA("Model") then pcall(rem.FireServer, rem, m); n = n + 1 end
			end
			ctx.notify(("Asked the server to remove %d toys"):format(n), "good", 2)
		end },
		{ type = "info", name = "Toy limit", get = limitText },
	},
	status = function(c) return c.toy or "" end,
	start = function(c) cfg = c end,
})

Features.add({
	id = "spawnloop", page = "toys", section = "Spawn", name = "Spawn loop",
	desc = "Keeps spawning the picked toy",
	long = "Spawns the Toy spawner's toy every few seconds until you hit the toy limit (the server refuses past it).",
	keywords = "spawn loop spam toys",
	settings = {
		{ key = "every", type = "slider", name = "Every", min = 0.3, max = 10, step = 0.1, suffix = " s", default = 1 },
	},
	start = function(c)
		local last = 0
		Scheduler.heartbeat("spawnloop", function()
			if not c.enabled or os.clock() - last < c.every or not cfg then return end
			last = os.clock()
			task.spawn(function() TD.learn(cfg.toy, select(2, Net.spawnToy(cfg.toy, spawnCF(cfg.where)))) end)
		end, 10)
	end,
})

-- TOY ESP ----------------------------------------------------------------------------------------------------------------------------
local layer, tags = nil, {}
local function tag(m)
	local t = tags[m]
	if t then return t end
	t = U.new("TextLabel", { AnchorPoint = Vector2.new(0.5, 1), Size = UDim2.fromOffset(200, 14), BackgroundTransparency = 1, Font = Theme.semi,
		TextSize = 11, TextStrokeTransparency = 0.5, TextColor3 = Color3.new(1, 1, 1), Visible = false, Parent = layer })
	tags[m] = t
	return t
end
local function clearTags()
	for _, t in pairs(tags) do t:Destroy() end
	table.clear(tags)
end
Features.add({
	id = "toyesp", page = "toys", section = "See", name = "Toy ESP",
	desc = "Names every spawned toy and whose it is",
	long = "Labels the toys players have spawned (workspace.<name>SpawnedInToys) through walls. Yours in the accent colour, ones someone is holding in red.",
	keywords = "toy esp items labels",
	settings = {
		{ key = "range", type = "slider", name = "Range", min = 20, max = 1000, step = 20, suffix = " studs", default = 250 },
		{ key = "mine", type = "toggle", name = "Include mine", default = true },
	},
	start = function(c)
		layer = U.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = Overlay.gui() })
		local list = {}
		local lastScan = 0
		Scheduler.render("toyesp", function()
			if not c.enabled then return end
			local now = os.clock()
			if now - lastScan > 1 then
				lastScan = now
				table.clear(list)
				for _, f in ipairs(workspace:GetChildren()) do
					local owner = f:IsA("Folder") and f.Name:match("^(.+)SpawnedInToys$")
					if owner and (c.mine or owner ~= lp.Name) then
						for _, m in ipairs(f:GetChildren()) do
							if m:IsA("Model") then list[#list + 1] = { m = m, owner = owner } end
						end
					end
				end
				local live = {}
				for _, e in ipairs(list) do live[e.m] = true end
				for m, t in pairs(tags) do if not live[m] then t:Destroy(); tags[m] = nil end end
			end
			local cam = workspace.CurrentCamera
			local me = F.root()
			local from = me and me.Position or cam.CFrame.Position
			local held = Hand.anyHeld()
			for _, e in ipairs(list) do
				local m = e.m
				local t = tag(m)
				local pp = m.Parent and (m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart"))
				local show = false
				if pp then
					local d = (pp.Position - from).Magnitude
					if d <= c.range then
						local sp, on = cam:WorldToViewportPoint(pp.Position)
						if on and sp.Z > 0 then
							show = true
							t.Position = UDim2.fromOffset(sp.X, sp.Y)
							local txt = ("%s  <%s>  %dm"):format(m.Name, e.owner, d)
							if t.Text ~= txt then t.Text = txt end
							local col = (held and held:IsDescendantOf(m)) and Theme.c.bad or (e.owner == lp.Name and Theme.c.accent or Color3.new(1, 1, 1))
							if t.TextColor3 ~= col then t.TextColor3 = col end
						end
					end
				end
				if t.Visible ~= show then t.Visible = show end
			end
		end, 30)
	end,
	onToggle = function(on) if not on then clearTags() end end,
	stop = function()
		clearTags()
		if layer then layer:Destroy(); layer = nil end
	end,
})

local _ = { Config, State }
return true
