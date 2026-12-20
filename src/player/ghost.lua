-- Ghost (desync): the server and everyone else see your character somewhere you are not.
-- How: your client owns your character's physics, and what it replicates is the state after Heartbeat. So every Heartbeat the real
-- CFrame / velocity is saved and a fake one written; the next frame, before anything renders or simulates (BindToRenderStep at
-- priority First), the real one is put back. Locally you move normally; the network only ever carries the fake.
--   Underground  others see you buried under the floor: their mouse can't reach you, so they can't grab you
--   Sky          same idea, floating high above you
--   Freeze       others see you stand still where you turned it on (looks like you lagged out)
--   Jitter       you twitch around inside a radius (looks like a horrible connection)
--   Spin         your shown body spins fast
-- The marker is a local outline of where the server thinks you are (only you see it).
local U = __import("core/util")
local Features = __import("core/features")
local F = __import("game/ftap")
local Theme = __import("ui/theme")

local RS = U.RunService
local BIND = "ScrdsxFlingGhost"
local Ghost = { fake = nil, forcedUntil = 0 }
local cfg
local hb
local saved -- { root, cf, vel, ang, fake }
local freezeAt
local spin = 0
local marker

local function buildMarker()
	if marker then return end
	local p = Instance.new("Part")
	p.Name = "ScrdsxGhost"
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Size = Vector3.new(2, 5, 1)
	p.Transparency = 1
	local h = Instance.new("Highlight")
	h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	h.FillTransparency = 0.8
	h.OutlineTransparency = 0.1
	h.FillColor = Theme.c.accent
	h.OutlineColor = Theme.c.accent
	h.Adornee = p
	h.Parent = p
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(120, 18)
	bb.StudsOffset = Vector3.new(0, 3.4, 0)
	bb.AlwaysOnTop = true
	bb.Parent = p
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Font = Theme.semi
	l.TextSize = 12
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextStrokeTransparency = 0.5
	l.Text = "server sees you here"
	l.Parent = bb
	p.Parent = workspace.CurrentCamera
	marker = p
end
local function freeMarker()
	if marker then marker:Destroy(); marker = nil end
end

local function fakeFor(real, dt)
	local mode = cfg.mode
	if mode == "Underground" then return real - Vector3.new(0, cfg.depth, 0) end
	if mode == "Sky" then return real + Vector3.new(0, cfg.height, 0) end
	if mode == "Freeze" then
		freezeAt = freezeAt or real
		return freezeAt
	end
	if mode == "Jitter" then
		local r = cfg.radius
		return real + Vector3.new((math.random() * 2 - 1) * r, math.random() * r * 0.5, (math.random() * 2 - 1) * r)
	end
	if mode == "Spin" then
		spin = (spin + dt * cfg.spinSpeed) % (math.pi * 2)
		return real * CFrame.Angles(0, spin, 0)
	end
	return real
end

local function fakeVel(real)
	local v = cfg.velocity
	if v == "Zero" then return Vector3.zero end
	if v == "Chaos" then
		local d = Vector3.new(math.random() * 2 - 1, math.random() * 2 - 1, math.random() * 2 - 1)
		if d.Magnitude < 1e-3 then d = Vector3.yAxis end
		return d.Unit * cfg.chaos
	end
	return real
end

local function active()
	return cfg.enabled or os.clock() < Ghost.forcedUntil
end

local function onHeartbeat(dt)
	if not active() then
		if marker then marker.Parent = nil end
		return
	end
	local ok, _, r = F.alive()
	if not ok or r.Anchored or F.held() then return end -- a part we don't own can't be faked
	local real = r.CFrame
	local fake = fakeFor(real, dt)
	saved = { root = r, cf = real, vel = r.AssemblyLinearVelocity, ang = r.AssemblyAngularVelocity, fake = fake }
	r.CFrame = fake
	r.AssemblyLinearVelocity = fakeVel(saved.vel)
	if cfg.mode == "Spin" then r.AssemblyAngularVelocity = Vector3.new(0, cfg.spinSpeed, 0) end
	Ghost.fake = fake
	if cfg.marker then
		buildMarker()
		marker.CFrame = fake
		if marker.Parent ~= workspace.CurrentCamera then marker.Parent = workspace.CurrentCamera end
	elseif marker then marker.Parent = nil end
end

local function restore()
	local s = saved
	if not s then return end
	saved = nil
	local r = s.root
	if not r.Parent then return end
	-- keep anything another script moved us by after the fake was written
	local moved = s.fake:ToObjectSpace(r.CFrame)
	r.CFrame = s.cf * moved
	r.AssemblyLinearVelocity = s.vel
	r.AssemblyAngularVelocity = s.ang
end

local function connect()
	if hb then return end
	hb = RS.Heartbeat:Connect(onHeartbeat)
	RS:BindToRenderStep(BIND, Enum.RenderPriority.First.Value, restore)
end
local function disconnect()
	if hb then hb:Disconnect(); hb = nil end
	pcall(function() RS:UnbindFromRenderStep(BIND) end)
	restore()
	freeMarker()
	Ghost.fake = nil
end

-- turn the ghost on for a few seconds without touching the switch (used by anti-grab)
function Ghost.force(secs)
	Ghost.forcedUntil = math.max(Ghost.forcedUntil, os.clock() + secs)
	connect()
	task.delay(secs + 0.1, function()
		if not cfg.enabled and os.clock() >= Ghost.forcedUntil then disconnect() end
	end)
end

function Ghost.active() return hb ~= nil and active() end

Features.add({
	id = "ghost", page = "player", section = "Desync", name = "Ghost",
	desc = "Everyone else sees you somewhere you're not",
	long = "Desync. Your client sends the server a fake position every frame and puts the real one back before you see it. Underground / Sky make you impossible to click, so nobody can grab you (the game's grab is a ray from their camera). Freeze and Jitter make you look lagged out. Sky may get you a \"Flying\" server flag and Jitter a \"moved quickly\" one: turn on Anti-correction.",
	keywords = "desync invisible invincible lag fake position antigrab ghost",
	settings = {
		{ key = "mode", type = "choice", name = "What others see", options = { "Underground", "Sky", "Freeze", "Jitter", "Spin" }, default = "Underground" },
		{ key = "depth", type = "slider", name = "Underground depth", min = 4, max = 40, step = 1, suffix = " studs", default = 14 },
		{ key = "height", type = "slider", name = "Sky height", min = 10, max = 300, step = 5, suffix = " studs", default = 60 },
		{ key = "radius", type = "slider", name = "Jitter radius", min = 1, max = 25, step = 1, suffix = " studs", default = 6 },
		{ key = "spinSpeed", type = "slider", name = "Spin speed", min = 5, max = 120, step = 5, suffix = " rad/s", default = 50 },
		{ key = "velocity", type = "choice", name = "Velocity sent", options = { "Real", "Zero", "Chaos" }, default = "Zero" },
		{ key = "chaos", type = "slider", name = "Chaos velocity", min = 50, max = 3000, step = 50, suffix = " studs/s", default = 400 },
		{ key = "marker", type = "toggle", name = "Show where the server sees you", default = true },
		{ type = "button", name = "Re-freeze here", run = function(_, ctx)
			freezeAt = nil
			ctx.notify("Freeze point moved to where you stand", "good", 2)
		end },
	},
	status = function(c) return c.enabled and c.mode or "" end,
	start = function(c)
		cfg = c
		for _, k in ipairs({ "mode" }) do
			__import("core/config").on("ghost", k, function() freezeAt = nil end)
		end
	end,
	onToggle = function(on)
		freezeAt = nil
		if on then connect() elseif os.clock() >= Ghost.forcedUntil then disconnect() end
	end,
	stop = disconnect,
})

return Ghost
