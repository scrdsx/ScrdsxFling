-- Player ESP: box, name, health bar, distance / weapon, state flags, tracers, off-screen arrows. GUI frames, no Drawing library.
-- Cost control:
--   * per frame: two WorldToViewportPoint calls per drawn player and only the property writes whose value changed
--   * 5x a second: the slow reads (role, weapon, flags, armour, visibility raycast) and the text they produce
--   * entries are pooled per model and destroyed when the model leaves
-- Colours: accent for everyone, friends mint, your Players-tab target red.
local U = __import("core/util")
local Config = __import("core/config")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local F = __import("game/ftap")
local Net = __import("game/net")
local Units = __import("game/units")
local Overlay = __import("ui/overlay")
local Theme = __import("ui/theme")
local Grab = __import("fling/grab")
local Target, Aim -- imported after us; looked up at start

local new = U.new
local V2 = Vector2.new
local layer -- Frame holding every ESP element
local entries = {} -- model -> entry
local cfg

local FLAG_COLOR = {
	FRIEND = Color3.fromRGB(110, 214, 160), TARGET = Color3.fromRGB(255, 92, 110), ["IN YOUR HANDS"] = Color3.fromRGB(255, 200, 90),
	HELD = Color3.fromRGB(255, 140, 90), AIM = Color3.fromRGB(120, 190, 255),
	SITTING = Color3.fromRGB(170, 170, 170), RAGDOLL = Color3.fromRGB(255, 150, 70),
}
local FRIEND_COL, TARGET_COL = FLAG_COLOR.FRIEND, FLAG_COLOR.TARGET

local function canSee(part, model, from)
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	p.FilterDescendantsInstances = { model, U.lp.Character, workspace.CurrentCamera }
	return workspace:Raycast(from, part.Position - from, p) == nil
end
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)

local function text(parent, size, align)
	return new("TextLabel", { BackgroundTransparency = 1, Font = Theme.semi, TextSize = size, TextColor3 = WHITE, TextStrokeTransparency = 0.45,
		TextStrokeColor3 = BLACK, TextXAlignment = align or Enum.TextXAlignment.Center, Size = UDim2.fromOffset(200, size + 2), Parent = parent })
end

local function newEntry(u)
	local root = new("Frame", { BackgroundTransparency = 1, Visible = false, Parent = layer })
	local e = { u = u, root = root, w = {} }
	-- box: outline frame with a black outer stroke for contrast
	e.box = new("Frame", { BackgroundTransparency = 1, Parent = root })
	e.boxIn = U.stroke(WHITE, 0, 1); e.boxIn.Parent = e.box
	e.boxOut = new("Frame", { AnchorPoint = V2(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, 2, 1, 2), BackgroundTransparency = 1, Parent = e.box })
	U.stroke(BLACK, 0.4, 1).Parent = e.boxOut
	-- corner style: 8 short bars
	e.corners = {}
	for i = 1, 8 do e.corners[i] = new("Frame", { BorderSizePixel = 0, BackgroundColor3 = WHITE, Visible = false, Parent = root }) end
	-- health bar
	e.hpBg = new("Frame", { BorderSizePixel = 0, BackgroundColor3 = BLACK, BackgroundTransparency = 0.35, Parent = root })
	e.hp = new("Frame", { AnchorPoint = V2(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, Parent = e.hpBg })
	e.armor = new("Frame", { BorderSizePixel = 0, BackgroundColor3 = Color3.fromRGB(120, 180, 255), Parent = root })
	e.name = text(root, 13)
	e.info = text(root, 11)
	e.flags = text(root, 10, Enum.TextXAlignment.Left)
	e.flags.RichText = true
	e.flags.TextYAlignment = Enum.TextYAlignment.Top
	e.tracer = Overlay.line(layer)
	e.arrow = new("TextLabel", { AnchorPoint = V2(0.5, 0.5), Size = UDim2.fromOffset(18, 18), BackgroundTransparency = 1, Text = "▲", Font = Theme.bold,
		TextSize = 16, TextStrokeTransparency = 0.4, Visible = false, Parent = layer })
	e.slowAt = 0
	entries[u.model] = e
	return e
end

local function freeEntry(m)
	local e = entries[m]
	if not e then return end
	entries[m] = nil
	e.root:Destroy(); e.tracer:Destroy(); e.arrow:Destroy()
end

-- write only on change
local function set(e, inst, prop, v)
	local key = inst
	local w = e.w[key]
	if not w then w = {}; e.w[key] = w end
	if w[prop] ~= v then inst[prop] = v; w[prop] = v end
end

local function colourFor(e)
	if cfg.colors == "Friends / target" then
		if e.target then return TARGET_COL end
		if e.friend then return FRIEND_COL end
	end
	return Theme.c.accent
end

local function slowRead(e, camPos, now)
	e.slowAt = now
	local u = e.u
	local m, plr = u.model, u.plr
	local tgt = Target and Target.picked()
	e.target = tgt ~= nil and tgt == plr
	e.friend = plr ~= nil and Grab.isFriend(plr)
	e.col = colourFor(e)
	if cfg.visibleTint and u.head and u.head.Parent then
		e.seen = canSee(u.head, m, camPos)
	else
		e.seen = nil
	end
	local f = {}
	if cfg.flags then
		if e.target then f[#f + 1] = "TARGET" end
		if e.friend then f[#f + 1] = "FRIEND" end
		if Aim and Aim.target and Aim.target.plr == plr then f[#f + 1] = "AIM" end
		if u.root and F.owns(u.root) then f[#f + 1] = "IN YOUR HANDS"
		elseif Net.heldValue(plr) then f[#f + 1] = "HELD" end
		if u.hum and u.hum.Sit then f[#f + 1] = "SITTING" end
		if Net.ragdolled(m) then f[#f + 1] = "RAGDOLL" end
	end
	for i, k in ipairs(f) do
		local c = FLAG_COLOR[k] or WHITE
		f[i] = ('<font color="#%s">%s</font>'):format(U.hex(c), k)
	end
	e.flagText = table.concat(f, "\n")
	e.armorF = 0
end

local function hide(e)
	set(e, e.root, "Visible", false); set(e, e.tracer, "Visible", false); set(e, e.arrow, "Visible", false)
	e.shown = false
end

local function placeCorners(e, x, y, w, h, col)
	local len = math.max(math.floor(math.min(w, h) * 0.25), 3)
	local c = e.corners
	local spots = {
		{ x, y, len, 1 }, { x, y, 1, len }, { x + w - len, y, len, 1 }, { x + w - 1, y, 1, len },
		{ x, y + h - 1, len, 1 }, { x, y + h - len, 1, len }, { x + w - len, y + h - 1, len, 1 }, { x + w - 1, y + h - len, 1, len },
	}
	for i = 1, 8 do
		local s = spots[i]
		local f = c[i]
		f.Position = UDim2.fromOffset(s[1], s[2])
		f.Size = UDim2.fromOffset(s[3], s[4])
		set(e, f, "BackgroundColor3", col)
		set(e, f, "Visible", true)
	end
end

local function arrow(e, cam, pos, col)
	local vs = cam.ViewportSize
	local centre = V2(vs.X / 2, vs.Y / 2)
	local rel = cam.CFrame:PointToObjectSpace(pos)
	local dir = V2(rel.X, -rel.Y)
	if dir.Magnitude < 1e-3 then dir = V2(0, 1) end
	dir = dir.Unit
	local r = math.min(vs.X, vs.Y) * 0.5 * (cfg.arrowRadius / 100)
	local p = centre + dir * r
	e.arrow.Position = UDim2.fromOffset(p.X, p.Y)
	e.arrow.Rotation = math.deg(math.atan2(dir.Y, dir.X)) + 90
	set(e, e.arrow, "TextColor3", col)
	set(e, e.arrow, "Visible", true)
end

local function draw(e, cam, myPos, now)
	local u = e.u
	if not Units.ok(u) or u.hum.Health <= 0 then hide(e); return end
	local rootPos = u.root.Position
	local dist = (rootPos - myPos).Magnitude
	if dist > cfg.maxDist then hide(e); return end
	if now - e.slowAt > 0.2 then slowRead(e, cam.CFrame.Position, now) end

	local col = e.col
	if e.seen == false then col = col:Lerp(Color3.fromRGB(90, 90, 90), 0.45) end
	local headTop = (u.head and u.head.Parent) and (u.head.Position + Vector3.new(0, u.head.Size.Y * 0.6, 0)) or (rootPos + Vector3.new(0, 2.6, 0))
	local foot = rootPos - Vector3.new(0, u.hum.HipHeight + u.root.Size.Y * 0.5 + 0.2, 0)
	local top, onA = cam:WorldToViewportPoint(headTop)
	local bot, onB = cam:WorldToViewportPoint(foot)
	if not (onA and onB) or top.Z <= 0 or bot.Z <= 0 then
		if not cfg.arrows then hide(e); return end
		set(e, e.root, "Visible", false); set(e, e.tracer, "Visible", false)
		arrow(e, cam, rootPos, col)
		e.shown = true
		return
	end
	e.shown = true
	set(e, e.arrow, "Visible", false)
	set(e, e.root, "Visible", true)

	local h = math.max(bot.Y - top.Y, 6)
	local w = h * 0.55
	local x, y = math.floor(top.X - w / 2 + 0.5), math.floor(top.Y + 0.5)
	w, h = math.floor(w + 0.5), math.floor(h + 0.5)

	-- box
	local style = cfg.box
	set(e, e.box, "Visible", style == "Full")
	if style == "Full" then
		e.box.Position = UDim2.fromOffset(x, y)
		e.box.Size = UDim2.fromOffset(w, h)
		set(e, e.boxIn, "Color", col)
	end
	if style == "Corners" then placeCorners(e, x, y, w, h, col)
	else
		for i = 1, 8 do set(e, e.corners[i], "Visible", false) end
	end

	-- health + armour bars (left of the box)
	set(e, e.hpBg, "Visible", cfg.health)
	if cfg.health then
		local hp = math.clamp(u.hum.Health / math.max(u.hum.MaxHealth, 1), 0, 1)
		e.hpBg.Position = UDim2.fromOffset(x - 5, y)
		e.hpBg.Size = UDim2.fromOffset(3, h)
		e.hp.Size = UDim2.fromScale(1, hp)
		set(e, e.hp, "BackgroundColor3", Color3.fromRGB(236, 96, 104):Lerp(Color3.fromRGB(110, 214, 150), hp))
	end
	local armorOn = cfg.health and e.armorF > 0
	set(e, e.armor, "Visible", armorOn)
	if armorOn then
		e.armor.Position = UDim2.fromOffset(x, y + h + 2)
		e.armor.Size = UDim2.fromOffset(math.max(math.floor(w * e.armorF), 1), 2)
	end

	-- texts
	local sz = cfg.textSize
	set(e, e.name, "Visible", cfg.names)
	if cfg.names then
		set(e, e.name, "TextSize", sz)
		set(e, e.name, "Text", e.u.name)
		set(e, e.name, "TextColor3", col)
		e.name.Position = UDim2.fromOffset(x + w / 2 - 100, y - sz - 4)
	end
	local info = {}
	if cfg.distance then info[#info + 1] = math.floor(dist) .. "m" end
	if cfg.healthText then info[#info + 1] = math.floor(u.hum.Health) .. " hp" end
	local infoText = table.concat(info, "  ·  ")
	set(e, e.info, "Visible", infoText ~= "")
	if infoText ~= "" then
		set(e, e.info, "TextSize", sz - 2)
		set(e, e.info, "Text", infoText)
		e.info.Position = UDim2.fromOffset(x + w / 2 - 100, y + h + (armorOn and 5 or 2))
	end
	set(e, e.flags, "Visible", e.flagText ~= "")
	if e.flagText ~= "" then
		set(e, e.flags, "Text", e.flagText)
		set(e, e.flags, "TextSize", sz - 3)
		e.flags.Position = UDim2.fromOffset(x + w + 4, y)
	end

	-- tracer
	local tr = cfg.tracers
	set(e, e.tracer, "Visible", tr ~= "Off")
	if tr ~= "Off" then
		local vs = cam.ViewportSize
		local from = tr == "Bottom" and V2(vs.X / 2, vs.Y) or (tr == "Mouse" and U.UIS:GetMouseLocation() or V2(vs.X / 2, vs.Y / 2))
		Overlay.setLine(e.tracer, from, V2(bot.X, bot.Y))
		set(e, e.tracer, "BackgroundColor3", col)
		set(e, e.tracer, "BackgroundTransparency", 0.35)
	end
end

local function frame()
	if not cfg.enabled then return end
	local cam = workspace.CurrentCamera
	if not cam then return end
	local me = F.root()
	local myPos = me and me.Position or cam.CFrame.Position
	local now = os.clock()
	for _, u in ipairs(Units.list) do
		local e = entries[u.model]
		if e then draw(e, cam, myPos, now)
		else draw(newEntry(u), cam, myPos, now) end
	end
	-- models that left
	for m in pairs(entries) do
		if not Units.byModel[m] then freeEntry(m) end
	end
end

local function clear()
	for m in pairs(entries) do freeEntry(m) end
end

return Features.add({
	id = "esp", page = "visuals", section = "Players", name = "Player ESP",
	desc = "Boxes, names, health and info through walls",
	long = "Draws every player through walls. Friends show mint, your Players-tab target red, everyone else in the accent colour. Flags: HELD (someone has them), IN YOUR HANDS, RAGDOLL, AIM (your aim target).",
	keywords = "esp wallhack box names health tracers",
	settings = {
		{ key = "box", type = "choice", name = "Box", options = { "Corners", "Full", "Off" }, default = "Corners" },
		{ key = "colors", type = "choice", name = "Colours", options = { "Accent", "Friends / target" }, default = "Friends / target" },
		{ type = "chips", name = "Show", keys = { { "names", "Name" }, { "health", "Health" }, { "distance", "Distance" }, { "healthText", "HP number" },
			{ "flags", "State flags" }, { "arrows", "Off-screen arrows" } } },
		{ key = "tracers", type = "choice", name = "Tracers", options = { "Off", "Bottom", "Center", "Mouse" }, default = "Off" },
		{ type = "chips", name = "Filter", keys = { { "visibleTint", "Grey behind walls" } } },
		{ key = "maxDist", type = "slider", name = "Max distance", min = 50, max = 3000, step = 50, suffix = " studs", default = 1500 },
		{ key = "textSize", type = "slider", name = "Text size", min = 10, max = 18, step = 1, default = 13 },
		{ key = "arrowRadius", type = "slider", name = "Arrow ring size", min = 20, max = 95, step = 5, suffix = "%", default = 45 },
		{ key = "rate", type = "slider", name = "Update rate (0 = every frame)", min = 0, max = 144, step = 6, suffix = " fps", default = 0 },
	},
	defaults = { names = true, health = true, distance = true, healthText = false, flags = true, arrows = true, visibleTint = false },
	status = function(c)
		if not c.enabled then return "" end
		local n = 0
		for _, e in pairs(entries) do if e.shown then n = n + 1 end end
		return n .. " drawn"
	end,
	start = function(c)
		cfg = c
		Target = __import("fling/target")
		Aim = __import("aim/aim")
		layer = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = Overlay.gui() })
		local job = Scheduler.render("esp", frame, c.rate > 0 and c.rate or nil)
		Config.on("esp", "rate", function(v) job.hz = v > 0 and v or nil end)
		-- colour mode / filters change what the slow pass computes: force it to rerun
		for _, k in ipairs({ "colors", "visibleTint", "flags" }) do
			Config.on("esp", k, function() for _, e in pairs(entries) do e.slowAt = 0 end end)
		end
	end,
	onToggle = function(on) if not on then clear() end end,
	stop = function()
		clear()
		if layer then layer:Destroy(); layer = nil end
	end,
})
