-- Every other player's character on the map, with its parts cached.
-- Units.list is an array of unit records, kept current by events (no per-frame scans):
--   { model, plr (nil for NPCs), name, npc, hum, root, head, torso }
-- Parts are re-resolved by Units.refresh(u) when one goes missing (respawn, streaming).
local U = __import("core/util")
local Maid = __import("core/maid")
local lp = U.lp

local Units = { list = {}, byModel = {} }
local maid = Maid.new()

local function torsoOf(m) return m:FindFirstChild("UpperTorso") or m:FindFirstChild("Torso") or m:FindFirstChild("HumanoidRootPart") end

function Units.refresh(u)
	local m = u.model
	u.hum = m:FindFirstChildOfClass("Humanoid")
	u.root = m:FindFirstChild("HumanoidRootPart")
	u.head = m:FindFirstChild("Head")
	u.torso = torsoOf(m)
	return u.hum ~= nil and u.root ~= nil
end

-- true when the cached parts are still in the model
function Units.ok(u)
	local m = u.model
	if not m.Parent then return false end
	if not (u.root and u.root.Parent == m and u.hum and u.hum.Parent == m) then
		return Units.refresh(u)
	end
	return true
end

local function rebuild()
	local l = Units.list
	table.clear(l)
	for _, u in pairs(Units.byModel) do l[#l + 1] = u end
end

local function add(m, plr)
	if Units.byModel[m] or m == lp.Character or not m:IsA("Model") then return end
	local u = { model = m, plr = plr, name = plr and plr.DisplayName or m.Name, npc = plr == nil }
	Units.refresh(u)
	Units.byModel[m] = u
	rebuild()
	-- drop it when it leaves the world
	local c
	c = m.AncestryChanged:Connect(function(_, parent)
		if parent then return end
		c:Disconnect()
		if Units.byModel[m] == u then Units.byModel[m] = nil; rebuild() end
	end)
end

local function watchPlayer(plr)
	if plr == lp then return end
	if plr.Character then add(plr.Character, plr) end
	maid:give(plr.CharacterAdded:Connect(function(ch) add(ch, plr) end))
end

function Units.start()
	for _, plr in ipairs(U.Players:GetPlayers()) do watchPlayer(plr) end
	maid:give(U.Players.PlayerAdded:Connect(watchPlayer))
	maid:give(U.Players.PlayerRemoving:Connect(function(plr)
		for m, u in pairs(Units.byModel) do
			if u.plr == plr then Units.byModel[m] = nil end
		end
		rebuild()
	end))
	maid:give(workspace.ChildAdded:Connect(function(c)
		-- a character that streamed back in comes back without a CharacterAdded
		task.defer(function()
			local plr = c.Parent and U.Players:GetPlayerFromCharacter(c)
			if plr and plr ~= lp then add(c, plr) end
		end)
	end))
end

function Units.stop()
	maid:clean()
	table.clear(Units.byModel)
	table.clear(Units.list)
end

return Units
