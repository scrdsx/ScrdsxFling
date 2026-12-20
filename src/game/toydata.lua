-- Toy catalog + what you own, from the game's own data (dump, place version 6005):
--   ReplicatedStorage.MenuToys.MenuToysData (ModuleScript): GetMenuAllToysData() -> { [toyName] = { FakeName, Price, Description,
--     SpacePoints, ... } } - 220 toys. SpacePoints is what a spawned toy costs against your limit.
--   LocalPlayer.ToysLimitCap / UsedToyPoints: the limit and what you've used.
--   DataEvents.DataRemoteEvent:OnClientEvent(data) - data.OwnedToys is the list of toy names you own (MenuAndToysNavigation reads it
--     there). It only fires on join / purchase, so on load we look for the table the menu script already received (getgc) and then
--     keep listening.
local U = __import("core/util")

local lp = U.lp
local TD = { owned = nil, ownedSource = "unknown" }

local catalog, names
function TD.catalog()
	if catalog then return catalog end
	local mod = U.RS:FindFirstChild("MenuToys") and U.RS.MenuToys:FindFirstChild("MenuToysData")
	local ok, data = pcall(function() return mod and require(mod) end)
	local out = {}
	if ok and type(data) == "table" and type(data.GetMenuAllToysData) == "function" then
		local ok2, all = pcall(data.GetMenuAllToysData)
		if ok2 and type(all) == "table" then
			for k, v in pairs(all) do
				if type(k) == "string" and type(v) == "table" then out[k] = v end
			end
		end
	end
	if next(out) then catalog = out end
	return out
end

function TD.info(name) return TD.catalog()[name] end
function TD.pretty(name)
	local i = TD.info(name)
	return i and i.FakeName and (i.FakeName .. "  ·  " .. name) or tostring(name)
end
function TD.points(name)
	local i = TD.info(name)
	return i and tonumber(i.SpacePoints) or 5
end

local function setOwned(list, src)
	if type(list) ~= "table" then return end
	local set = {}
	for k, v in pairs(list) do
		if type(v) == "string" then set[v] = true elseif type(k) == "string" and v then set[k] = true end
	end
	if next(set) then TD.owned, TD.ownedSource = set, src end
end

-- the menu script's copy of the last DataRemoteEvent payload
local function scanGc()
	if type(getgc) ~= "function" then return end
	local ok, gc = pcall(getgc, true)
	if not ok or type(gc) ~= "table" then return end
	for _, t in ipairs(gc) do
		if type(t) == "table" then
			local ok2, o = pcall(rawget, t, "OwnedToys")
			if ok2 and type(o) == "table" and #o > 0 then setOwned(o, "game data"); return end
		end
	end
end

task.spawn(function()
	local de = U.RS:WaitForChild("DataEvents", 30)
	local r = de and de:WaitForChild("DataRemoteEvent", 10)
	if r then
		r.OnClientEvent:Connect(function(data)
			if type(data) == "table" and data.OwnedToys then setOwned(data.OwnedToys, "game data") end
		end)
	end
	scanGc()
end)

-- spawn answers teach us too
function TD.learn(name, result)
	if result == "SpawnedToy" then
		TD.owned = TD.owned or {}
		TD.owned[name] = true
	elseif result == "YouDontOwnToy" and TD.owned then
		TD.owned[name] = nil
	end
end

function TD.isOwned(name)
	if TD.owned then return TD.owned[name] == true end
	local i = TD.info(name)
	return i ~= nil and tonumber(i.Price) == 0
end

-- names, owned first, then by display name
function TD.names(ownedOnly)
	names = {}
	for k in pairs(TD.catalog()) do
		-- until we know what you own, "owned only" shows everything (spawn answers fill it in)
		if not ownedOnly or not TD.owned or TD.isOwned(k) then names[#names + 1] = k end
	end
	table.sort(names, function(a, b)
		local oa, ob = TD.isOwned(a), TD.isOwned(b)
		if oa ~= ob then return oa end
		local fa, fb = TD.pretty(a), TD.pretty(b)
		return fa < fb
	end)
	return names
end

function TD.limit()
	local used, cap = lp:FindFirstChild("UsedToyPoints"), lp:FindFirstChild("ToysLimitCap")
	return used and tonumber(used.Value) or nil, cap and tonumber(cap.Value) or nil
end

-- how many more of `name` fit under the limit (nil when the limit is unknown)
function TD.room(name)
	local used, cap = TD.limit()
	if not (used and cap) then return nil end
	return math.max(0, math.floor((cap - used) / math.max(TD.points(name), 1)))
end

return TD
