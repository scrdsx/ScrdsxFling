-- Scrdsx Fling - entry point. Fling Things and People.
-- Order: unload any running copy -> register features -> load your last profile -> build the menu -> start everything.
local env = getgenv and getgenv() or _G
if type(env.SFlingUnload) == "function" then pcall(env.SFlingUnload) end

local U = __import("core/util")
local Config = __import("core/config")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local Keys = __import("core/keys")
local State = __import("core/state")
local Units = __import("game/units")
local F = __import("game/ftap")
local Theme = __import("ui/theme")
local Overlay = __import("ui/overlay")
local Window = __import("ui/window")

-- features register themselves on import; this order is the order of the rows
for _, m in ipairs({
	"player/ghost", "player/protect",
	"fling/grab", "aim/aim", "fling/target", "toys/toys", "toys/body", "toys/build", "world/auto", "world/server",
	"visuals/esp", "visuals/chams",
	"movement/move",
	"menu/settings", "menu/hud",
}) do __import(m) end
local Settings = __import("menu/settings")
local Hud = __import("menu/hud")

-- profile
local profile = Config.lastProfile()
Config.load(profile)
Config.set("profiles", "pick", profile)

-- menu
local version = tostring(env.SFlingVersion or "dev")
local win = Window.new({ version = "v" .. version })
State.notify = function(text, kind, secs) win:notify(text, kind, secs) end
for _, p in ipairs({
	{ id = "player", name = "Player", icon = 10, subtitle = "Ghost desync and protection - nobody grabs you" },
	{ id = "aim", name = "Aim", icon = 4, subtitle = "Grab aimbot, trigger grab, silent long-range grab, aimed throws" },
	{ id = "fling", name = "Fling", icon = 14, subtitle = "Strength, fling aura and how the custom grab carries" },
	{ id = "players", name = "Players", icon = 2, subtitle = "Pick someone: fling, bring, void, sky, loop, spectate" },
	{ id = "toys", name = "Toys", icon = 13, subtitle = "Spawner, toy rig (long legs, wings...), builder, toy storm, pin, toy ESP" },
	{ id = "auto", name = "Auto", icon = 6, subtitle = "Slot auto-spin, plots, barriers, anti-AFK" },
	{ id = "server", name = "Server", icon = 16, subtitle = "Hop, rejoin, join and grab alerts" },
	{ id = "visuals", name = "Visuals", icon = 3, subtitle = "Players through walls" },
	{ id = "movement", name = "Movement", icon = 7, subtitle = "Speed, fly, noclip, click teleport" },
	{ id = "settings", name = "Settings", icon = 9, section = "CLIENT", subtitle = "Menu, profiles, interface and performance" },
}) do win:addPage(p) end
for _, f in ipairs(Features.list) do win:addFeature(f) end
win:setPage("player")

-- status bar
local Ghost = __import("player/ghost")
local Protect = __import("player/protect")
local Hand = __import("fling/hand")
local Net = __import("game/net")
local Aim = __import("aim/aim")
local Hud = __import("menu/hud")
win:setStatusSource(function()
	local parts = {}
	if Net.isHeld() or F.held() then parts[#parts + 1] = '<font color="#ff5c6e"><b>HELD</b></font>' end
	if Ghost.active() then parts[#parts + 1] = ('<font color="#%s"><b>GHOST</b></font>'):format(U.hex(Theme.c.accent)) end
	local held = Hand.anyHeld()
	if held then parts[#parts + 1] = "holding " .. held.Name end
	if Aim.target then parts[#parts + 1] = "aim " .. Aim.target.plr.DisplayName end
	parts[#parts + 1] = "reach " .. Net.reach()
	if Protect.corrections.count > 0 then parts[#parts + 1] = ('<font color="#ff9646">%d flags</font>'):format(Protect.corrections.count) end
	parts[#parts + 1] = Hud.fps .. " fps  " .. Hud.ping .. " ms"
	return table.concat(parts, '  <font color="#5e6478">·</font>  ')
end)

-- blur behind the menu (optional)
local blur
local function syncBlur()
	local on = win.visible and Config.get("menu", "blur")
	if on and not (blur and blur.Parent) then
		blur = U.new("BlurEffect", { Name = "ScrdsxBlur", Size = 0, Parent = game:GetService("Lighting") })
	end
	if blur then U.tween(blur, 0.2, { Size = on and 12 or 0 }) end
end
win.onVisible = function(v)
	State.menuOpen = v
	syncBlur()
end
Config.on("menu", "blur", syncBlur)

-- unload
local alive = true
local function unload()
	if not alive then return end
	alive = false
	Features.stopAll()
	Scheduler.stop()
	Units.stop()
	Overlay.destroy()
	if blur then pcall(blur.Destroy, blur) end
	win:destroy()
	if env.SFlingUnload == unload then env.SFlingUnload = nil end
end
env.SFlingUnload = unload
Settings.attach(win, unload)

-- start
Units.start()
Features.startAll(function(name, fn)
	local ok, err = pcall(fn)
	if not ok then
		warn("[Scrdsx Fling] " .. name .. " failed to start: " .. tostring(err))
		win:notify(name .. " failed to start (F9 for details)", "bad", 6)
	end
end)
Scheduler.start()
State.menuOpen = true

-- keys: menu key, then each feature's toggle key. Ignored while typing or while a keybind control is waiting for a key.
local function onKey(input, gpe)
	if not alive or win.capturing or Keys.typing() then return end
	if Keys.matches(input, Config.get("menu", "key")) then win:toggle(); return end
	if gpe then return end
	for _, f in ipairs(Features.list) do
		if f.toggle and Keys.matches(input, f.cfg.hotkey) then
			local on = not f.cfg.enabled
			Config.set(f.id, "enabled", on)
			if Config.get("menu", "hotkeyToasts") then
				win:notify(('%s <font color="#%s">%s</font>'):format(f.name, U.hex(on and Theme.c.good or Theme.c.bad), on and "on" or "off"), on and "good" or "warn", 1.6)
			end
		end
	end
end
win.maid:give(U.UIS.InputBegan:Connect(onKey))

-- auto-save the current profile when something changed (checked every 10 s, written only on change)
task.spawn(function()
	local last = U.Http:JSONEncode(Config.snapshot())
	while alive do
		task.wait(10)
		if alive and Config.get("profiles", "autosave") and Config.Available then
			local now = U.Http:JSONEncode(Config.snapshot())
			if now ~= last then
				local name = Config.lastProfile()
				if Config.save(name) then Config.setLastProfile(name) end
				last = now
			end
		end
	end
end)

win:notify(('<b>Scrdsx Fling</b> v%s loaded  ·  %s opens the menu  ·  profile <b>%s</b>'):format(version, Keys.label(Config.get("menu", "key")), profile), "good", 5)
