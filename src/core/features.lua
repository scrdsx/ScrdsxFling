-- Feature registry. A feature is a declarative spec; the UI and the config are built from it:
-- {
--   id = "aim", page = "combat", name = "Aimbot", desc = "one line",
--   toggle = true,                 -- false for settings-only entries (Targets, Profiles, ...)
--   default = false,               -- enabled by default?
--   settings = { { key, type = "toggle"|"slider"|"choice"|"keybind"|"color"|"text"|"chips"|"button"|"info"|"header", name, ... }, ... },
--   defaults = { key = value },     -- settings without their own control (the keys a "chips" control flips)
--   status = function(cfg) return "short live text" end,   -- shown on the row (optional)
--   start = function(cfg) end,     -- once, at load (register scheduler jobs here)
--   onToggle = function(on, cfg) end,
--   stop = function() end,         -- unload
-- }
-- Every toggleable feature also gets a "hotkey" setting (keybind, toggles the feature).
local Config = __import("core/config")

local Features = { list = {}, byId = {} }

function Features.add(spec)
	assert(spec.id and not Features.byId[spec.id], "feature id missing or duplicate: " .. tostring(spec.id))
	if spec.toggle == nil then spec.toggle = true end
	spec.settings = spec.settings or {}
	if spec.toggle then
		Config.define(spec.id, "enabled", spec.default == true)
		table.insert(spec.settings, { key = "hotkey", type = "keybind", name = "Toggle key", default = "None" })
	end
	for _, s in ipairs(spec.settings) do
		if s.key and s.default ~= nil then Config.define(spec.id, s.key, s.default) end
	end
	-- values with no control of their own (the keys of a "chips" control)
	if spec.defaults then
		for k, v in pairs(spec.defaults) do Config.define(spec.id, k, v) end
	end
	spec.cfg = Config.section(spec.id)
	table.insert(Features.list, spec)
	Features.byId[spec.id] = spec
	if spec.toggle and spec.onToggle then
		-- before startAll (e.g. the saved profile loading) a feature isn't running yet: startAll turns it on then
		Config.on(spec.id, "enabled", function(on)
			if Features.started then spec.onToggle(on, spec.cfg) end
		end)
	end
	return spec
end

function Features.setEnabled(id, on)
	Config.set(id, "enabled", on == true)
end

function Features.onPage(page)
	local out = {}
	for _, f in ipairs(Features.list) do if f.page == page then out[#out + 1] = f end end
	return out
end

-- every start() first (features may read each other's config), then switch on what the profile has enabled
function Features.startAll(safe)
	for _, f in ipairs(Features.list) do
		if f.start then safe(f.name, function() f.start(f.cfg) end) end
	end
	Features.started = true
	for _, f in ipairs(Features.list) do
		if f.toggle and f.onToggle and f.cfg.enabled then safe(f.name, function() f.onToggle(true, f.cfg) end) end
	end
end

-- module-level cleanup (connections a module made outside any one feature)
local unload = {}
function Features.onUnload(fn) unload[#unload + 1] = fn end

function Features.stopAll()
	for i = #Features.list, 1, -1 do
		local f = Features.list[i]
		if f.stop then pcall(f.stop) end
	end
	for i = #unload, 1, -1 do pcall(unload[i]) end
	table.clear(unload)
end

return Features
