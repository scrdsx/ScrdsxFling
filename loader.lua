-- Scrdsx Solutions loader: fetches each module from src/ and runs them. No bundle needed.
-- Set getgenv().SFlingBase to the folder URL (ending in /) that holds loader.lua and src/.
-- Set getgenv().SFlingLocal = "ScrdsxFling/" to read from the executor workspace instead.
local env = getgenv and getgenv() or _G
local BASE = env.SFlingBase or "https://raw.githubusercontent.com/scrdsx/ScrdsxFling/main/"
local LOCAL = env.SFlingLocal
local MODULES = { "aim/aim", "core/config", "core/features", "core/icons", "core/keys", "core/logo", "core/maid", "core/scheduler", "core/state", "core/util", "fling/grab", "fling/hand", "fling/target", "game/ftap", "game/net", "game/toydata", "game/units", "menu/hud", "menu/settings", "movement/move", "player/ghost", "player/protect", "toys/body", "toys/build", "toys/puppet", "toys/toys", "ui/controls", "ui/overlay", "ui/theme", "ui/window", "visuals/chams", "visuals/esp", "world/auto", "world/server", "main" } -- written by build.py (every file in src/); main last

-- raw.githubusercontent.com caches files for ~5 minutes (and some executors cache on top), so a plain
-- fetch can hand back an old release. Pin to the latest commit SHA instead: those URLs never go stale.
-- The update watcher and "Update now" always use the BRANCH (main), even when you started from a commit-pinned link,
-- so pressing "Update now" in Settings always gets the newest version and you never have to change the script again.
local POLL_BASE = BASE
do
	local o, r = BASE:match("raw%.githubusercontent%.com/([^/]+)/([^/]+)/")
	if o then POLL_BASE = ("https://raw.githubusercontent.com/%s/%s/main/"):format(o, r) end
end
local commit
if not LOCAL then
	local owner, repo, branch = BASE:match("raw%.githubusercontent%.com/([^/]+)/([^/]+)/([^/]+)/")
	if owner then
		local ok, body = pcall(function()
			return game:HttpGet(("https://api.github.com/repos/%s/%s/commits/%s"):format(owner, repo, branch))
		end)
		if ok then
			local okj, data = pcall(function() return game:GetService("HttpService"):JSONDecode(body) end)
			if okj and type(data) == "table" and type(data.sha) == "string" then
				commit = data.sha
				BASE = ("https://raw.githubusercontent.com/%s/%s/%s/"):format(owner, repo, commit)
			end
		end
	end
end
env.SFlingCommit = commit and commit:sub(1, 7) or "unpinned"

local sources, cache = {}, {}

-- version check support: main.lua polls this to notice a new release
local function fetchVersion()
	local v
	if LOCAL then v = readfile(LOCAL .. "version.txt")
	else v = game:HttpGet(POLL_BASE .. "version.txt?t=" .. os.time()) end
	return (v:gsub("%s+", ""))
end
env.SFlingFetchVersion = fetchVersion
local okv, ver
if commit then okv, ver = pcall(function() return (game:HttpGet(BASE .. "version.txt"):gsub("%s+", "")) end)
else okv, ver = pcall(fetchVersion) end
env.SFlingVersion = okv and ver or "unknown"
env.SFlingReload = function() -- re-run this loader (used by "Update now")
	if LOCAL then return loadstring(readfile(LOCAL .. "loader.lua"))() end
	env.SFlingBase = POLL_BASE -- the new loader resolves the latest commit itself
	return loadstring(game:HttpGet(POLL_BASE .. "loader.lua?t=" .. os.time()))()
end

-- request() yields instead of blocking, so all modules download at the same time; HttpGet (blocking) is the fallback
local function httpGet(url)
	if type(request) == "function" then
		local ok, res = pcall(request, { Url = url, Method = "GET" })
		if ok and type(res) == "table" and res.StatusCode == 200 and type(res.Body) == "string" and #res.Body > 0 then return res.Body end
	end
	return game:HttpGet(url)
end

local function fetch(name)
	local path = "src/" .. name .. ".lua"
	if LOCAL then return readfile(LOCAL .. path) end
	return httpGet(BASE .. path .. "?t=" .. os.time()) -- bust caches while developing
end

local function req(name)
	if cache[name] == nil then
		local src = sources[name]
		assert(src, "unknown module: " .. tostring(name))
		-- inject `__import` on the first line so error line numbers stay correct (never shadow Roblox's require)
		local fn, err = loadstring("local __import = ...;" .. src, "=" .. name)
		assert(fn, name .. ": " .. tostring(err))
		cache[name] = fn(req)
		if cache[name] == nil then cache[name] = true end
	end
	return cache[name]
end

local pending, failed = #MODULES, nil
for _, name in ipairs(MODULES) do
	task.spawn(function()
		local ok, res = pcall(fetch, name)
		if ok and type(res) == "string" then sources[name] = res else failed = failed or (name .. ": " .. tostring(res)) end
		pending = pending - 1
	end)
end
local t0 = os.clock()
while pending > 0 and os.clock() - t0 < 60 do task.wait() end
assert(not failed and pending == 0, "failed to load " .. tostring(failed or "(timeout)"))

return req("main")
