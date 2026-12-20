-- Settings page: menu look and keys, profiles, performance, script.
local U = __import("core/util")
local Config = __import("core/config")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local Theme = __import("ui/theme")

local Settings = {}
local win -- set by main through Settings.attach

Features.add({
	id = "menu", page = "settings", section = "Menu", name = "Menu", toggle = false,
	desc = "Theme, colours, size and the menu key",
	long = "How the menu looks and opens. The theme sets the accent and background tint; pick a custom accent after it if you want.",
	keywords = "theme color accent scale size key blur",
	settings = {
		{ key = "key", type = "keybind", name = "Open / close menu", default = "RightShift" },
		{ key = "theme", type = "choice", name = "Theme", options = Theme.PRESET_NAMES, default = "Silver" },
		{ key = "accent", type = "color", name = "Accent", default = Theme.PRESETS[1].accent },
		{ key = "scale", type = "slider", name = "Size", min = 60, max = 160, step = 5, suffix = "%", default = 100 },
		{ key = "blur", type = "toggle", name = "Blur the game behind the menu", default = true },
		{ key = "dim", type = "toggle", name = "Dim the game behind the menu", default = true },
		{ key = "notifications", type = "toggle", name = "Notifications", default = true },
		{ key = "hotkeyToasts", type = "toggle", name = "Notify on hotkey toggles", default = true },
	},
	status = function(c) return c.theme end,
})

local profileName = ""
Features.add({
	id = "profiles", page = "settings", section = "Menu", name = "Profiles", toggle = false,
	desc = "Save and load your settings",
	long = "Profiles are saved in your executor workspace (ScrdsxFling/profiles). The last profile you saved or loaded loads by itself next time.",
	keywords = "config profile save load",
	settings = {
		{ key = "pick", type = "choice", name = "Profile", options = function() return Config.list() end, default = "default" },
		{ key = "name", type = "text", name = "New profile name", placeholder = "e.g. legit", default = "" },
		{ type = "button", name = "Save", run = function(c, ctx)
			local name = Config.clean(c.name ~= "" and c.name or c.pick)
			if name == "" then ctx.notify("Type a profile name first", "warn"); return end
			if Config.save(name) then
				Config.setLastProfile(name)
				Config.set("profiles", "pick", name)
				Config.set("profiles", "name", "")
				ctx.notify("Saved profile <b>" .. name .. "</b>", "good")
			else ctx.notify("Could not save: this executor has no file access", "bad") end
		end },
		{ type = "button", name = "Load", run = function(c, ctx)
			local name = c.pick
			if Config.load(name) then
				Config.setLastProfile(name)
				Config.set("profiles", "pick", name) -- load reset it to the default
				ctx.notify("Loaded profile <b>" .. name .. "</b>", "good")
			else ctx.notify("No profile called " .. name, "bad") end
		end },
		{ type = "button", name = "Delete", danger = true, run = function(c, ctx)
			if Config.delete(c.pick) then ctx.notify("Deleted " .. c.pick, "good"); Config.set("profiles", "pick", "default")
			else ctx.notify("Could not delete " .. c.pick, "bad") end
		end },
		{ key = "autosave", type = "toggle", name = "Auto-save changes to this profile", default = true },
		{ type = "info", name = "Storage", get = function()
			return Config.Available and ("ScrdsxFling/profiles  ·  " .. #Config.list() .. " saved") or "no file access in this executor: settings last until you leave"
		end },
	},
	status = function(c) return c.pick end,
})

Features.add({
	id = "perf", page = "settings", section = "Script", name = "Performance", toggle = false,
	desc = "What every running part costs per frame",
	long = "Average Lua time per call of each running job. Everything here runs from one shared loop; parts that are switched off cost close to nothing.",
	keywords = "fps lag performance cost",
	settings = {
		{ type = "info", name = "Jobs", mono = true, get = function()
			local lines = {}
			for i, j in ipairs(Scheduler.report()) do
				if i > 14 then break end
				lines[#lines + 1] = ("%-14s %6.3f ms%s%s"):format(j.name, j.ms, j.hz and ("  @" .. j.hz .. "Hz") or "", j.err and "  ERR" or "")
			end
			return table.concat(lines, "\n")
		end },
	},
	status = function() return ("%.2f ms"):format(Scheduler.totalMs()) end,
})

Features.add({
	id = "script", page = "settings", section = "Script", name = "Script", toggle = false,
	desc = "Version, rejoin, unload",
	long = "Unload removes every hook, tag, overlay and the menu, and puts changed prompts back the way the game had them.",
	keywords = "unload rejoin version update",
	settings = {
		{ type = "info", name = "Version", get = function()
			local env = getgenv and getgenv() or _G
			return ("%s  ·  commit %s"):format(tostring(env.SFlingVersion or "dev"), tostring(env.SFlingCommit or "local"))
		end },
		{ type = "button", name = "Rejoin this server", run = function()
			game:GetService("TeleportService"):TeleportToPlaceInstance(game.PlaceId, game.JobId, U.lp)
		end },
		{ type = "button", name = "Unload", danger = true, run = function() if Settings.unload then Settings.unload() end end },
	},
})

-- apply the look whenever its settings change
local function applyTheme()
	local c = Config.section("menu")
	local p = Theme.preset(c.theme)
	Theme.apply(p.bg, c.accent)
end

function Settings.attach(window, unload)
	win = window
	Settings.unload = unload
	local c = Config.section("menu")
	Config.on("menu", "theme", function(name)
		-- a new theme brings its own accent (not while a profile loads: its own accent wins)
		if not Config.applying then Config.set("menu", "accent", Theme.preset(name).accent) end
		applyTheme()
	end)
	Config.on("menu", "accent", applyTheme)
	Config.on("menu", "scale", function(v) win:setUserScale(v / 100) end)
	Config.on("menu", "notifications", function(v) win.notifyMuted = not v end)
	applyTheme()
	win:setUserScale(c.scale / 100)
	win.notifyMuted = not c.notifications
	win.dim = c.dim
	win.backdrop.Visible = win.visible and c.dim
	Config.on("menu", "dim", function(v) win.dim = v; win.backdrop.Visible = win.visible and v end)
end

return Settings
