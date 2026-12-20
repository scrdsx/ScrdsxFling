-- Chams: a Highlight on each player model (the engine draws it, through walls). Roblox only renders ~31 Highlights at once, so the
-- nearest players get them. Re-sorted twice a second.
local U = __import("core/util")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local F = __import("game/ftap")
local Units = __import("game/units")
local Theme = __import("ui/theme")

local MAX = 28
local folder
local lights = {} -- model -> Highlight
local cfg

local function free(m)
	local h = lights[m]
	if h then lights[m] = nil; pcall(h.Destroy, h) end
end
local function clear() for m in pairs(lights) do free(m) end end

local order = {}
local function update()
	if not cfg.enabled then return end
	local me = F.root()
	if not me then return end
	table.clear(order)
	for _, u in ipairs(Units.list) do
		if Units.ok(u) and u.hum.Health > 0 then
			local d = (u.root.Position - me.Position).Magnitude
			if d <= cfg.maxDist then order[#order + 1] = { u = u, d = d } end
		end
	end
	table.sort(order, function(a, b) return a.d < b.d end)
	local keep = {}
	for i = 1, math.min(#order, MAX) do
		local u = order[i].u
		keep[u.model] = true
		local h = lights[u.model]
		if not h then
			h = U.new("Highlight", { DepthMode = Enum.HighlightDepthMode.AlwaysOnTop, Adornee = u.model, Parent = folder })
			lights[u.model] = h
		end
		local col = cfg.colors == "Accent" and Theme.c.accent or cfg.color
		if h.FillColor ~= col then h.FillColor = col end
		if h.OutlineColor ~= col then h.OutlineColor = col end
		local ft, ot = cfg.fill / 100, cfg.outline / 100
		if h.FillTransparency ~= ft then h.FillTransparency = ft end
		if h.OutlineTransparency ~= ot then h.OutlineTransparency = ot end
	end
	for m in pairs(lights) do if not keep[m] then free(m) end end
end

return Features.add({
	id = "chams", page = "visuals", section = "Players", name = "Chams",
	desc = "Glowing silhouettes through walls",
	long = "Puts an engine Highlight on the nearest players (Roblox draws at most ~31 at once). Cheap, and readable at any distance.",
	keywords = "chams highlight glow silhouette",
	settings = {
		{ key = "colors", type = "choice", name = "Colour", options = { "Accent", "Custom" }, default = "Accent" },
		{ key = "color", type = "color", name = "Custom colour", default = Color3.fromRGB(245, 190, 70) },
		{ key = "fill", type = "slider", name = "Fill transparency", min = 0, max = 100, step = 5, suffix = "%", default = 65 },
		{ key = "outline", type = "slider", name = "Outline transparency", min = 0, max = 100, step = 5, suffix = "%", default = 0 },
		{ key = "maxDist", type = "slider", name = "Max distance", min = 50, max = 3000, step = 50, suffix = " studs", default = 1000 },
	},
	status = function(c)
		if not c.enabled then return "" end
		local n = 0
		for _ in pairs(lights) do n = n + 1 end
		return n .. " lit"
	end,
	start = function(c)
		cfg = c
		folder = U.new("Folder", { Name = tostring(math.random(1e6, 9e6)), Parent = U.guiParent() })
		Scheduler.heartbeat("chams", update, 2)
	end,
	onToggle = function(on) if on then update() else clear() end end,
	stop = function()
		clear()
		if folder then folder:Destroy(); folder = nil end
	end,
})
