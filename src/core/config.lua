-- Settings store. Each feature owns a section: a plain table that features read directly (no lookups in hot paths).
--   Config.define(sec, key, default)    registers a setting and fills in its default
--   Config.section(sec)                 the live table (read it every frame if you like)
--   Config.set(sec, key, value)         writes + notifies listeners
--   Config.on(sec, key, fn)             fn(value) after every change
-- Profiles live in the executor workspace:  ScrdsxFling/profiles/<name>.json   and   ScrdsxFling/profile.txt  (the last one used).
-- Only values that differ from the defaults are written, so new versions can change defaults without old profiles pinning them.
local U = __import("core/util")

local Config = {}
local sections, defaults, listeners = {}, {}, {}
local PDIR = U.DIR .. "/profiles"
local LAST = U.DIR .. "/profile.txt"

Config.Available = (writefile and readfile and isfile) ~= nil

function Config.section(sec)
	local s = sections[sec]
	if not s then s = {}; sections[sec] = s; defaults[sec] = {} end
	return s
end

function Config.define(sec, key, default)
	local s = Config.section(sec)
	defaults[sec][key] = default
	if s[key] == nil then s[key] = default end
end

function Config.get(sec, key) return Config.section(sec)[key] end

function Config.on(sec, key, fn)
	local k = sec .. "." .. key
	listeners[k] = listeners[k] or {}
	table.insert(listeners[k], fn)
end

function Config.set(sec, key, value)
	local s = Config.section(sec)
	if s[key] == value then return end
	s[key] = value
	local l = listeners[sec .. "." .. key]
	if l then for _, fn in ipairs(l) do task.spawn(fn, value) end end
end

-- JSON can't hold Color3 / KeyCode: tag them
local function encode(v)
	local t = typeof(v)
	if t == "Color3" then return { __c = U.hex(v) } end
	if t == "EnumItem" then return { __e = tostring(v.EnumType), __n = v.Name } end
	return v
end
local function decode(v)
	if type(v) == "table" then
		if v.__c then return U.fromHex(v.__c) end
		if v.__e and v.__n then
			local ok, item = pcall(function() return Enum[v.__e][v.__n] end)
			return ok and item or nil
		end
	end
	return v
end

local function same(a, b)
	if typeof(a) == "Color3" and typeof(b) == "Color3" then return U.hex(a) == U.hex(b) end
	return a == b
end

function Config.snapshot()
	local out = {}
	for sec, s in pairs(sections) do
		for key, v in pairs(s) do
			if not same(v, defaults[sec][key]) then
				out[sec] = out[sec] or {}
				out[sec][key] = encode(v)
			end
		end
	end
	return out
end

-- reset everything to defaults, then apply a snapshot (unknown keys are ignored).
-- Config.applying is true meanwhile, so listeners that derive one setting from another can stay out of the way.
function Config.apply(snap)
	Config.applying = true
	for sec, s in pairs(sections) do
		for key in pairs(s) do
			local v = snap and snap[sec] and snap[sec][key]
			local dv = defaults[sec][key]
			local nv = dv
			if v ~= nil then
				local d = decode(v)
				if d ~= nil and typeof(d) == typeof(dv) then nv = d end
			end
			Config.set(sec, key, nv)
		end
	end
	Config.applying = false
end

function Config.clean(name)
	name = tostring(name or ""):gsub("[^%w _%-]", ""):gsub("^%s+", ""):gsub("%s+$", "")
	return name:sub(1, 32)
end

local function path(name) return PDIR .. "/" .. name .. ".json" end

function Config.list()
	local out = {}
	if not listfiles then return out end
	U.ensureDir(U.DIR); U.ensureDir(PDIR)
	local ok, files = pcall(listfiles, PDIR)
	if not ok or type(files) ~= "table" then return out end
	for _, f in ipairs(files) do
		local n = tostring(f):match("([^/\\]+)%.json$")
		if n then out[#out + 1] = n end
	end
	table.sort(out, function(a, b) return a:lower() < b:lower() end)
	return out
end

function Config.save(name)
	if not Config.Available or name == "" then return false end
	U.ensureDir(U.DIR); U.ensureDir(PDIR)
	local ok, json = pcall(function() return U.Http:JSONEncode({ v = 2, values = Config.snapshot() }) end)
	return ok and U.write(path(name), json)
end

function Config.load(name)
	local raw = U.read(path(name))
	if not raw then return false end
	local ok, data = pcall(function() return U.Http:JSONDecode(raw) end)
	if not ok or type(data) ~= "table" then return false end
	Config.apply(type(data.values) == "table" and data.values or {})
	return true
end

function Config.delete(name)
	if not delfile then return false end
	return (pcall(delfile, path(name)))
end

function Config.lastProfile()
	local r = U.read(LAST)
	r = r and Config.clean(r) or ""
	return r ~= "" and r or "default"
end
function Config.setLastProfile(name)
	U.ensureDir(U.DIR)
	U.write(LAST, name)
end

return Config
