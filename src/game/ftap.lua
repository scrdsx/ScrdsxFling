-- Fling Things and People helpers that don't depend on any game remote name.
-- The one signal everything leans on: BasePart.ReceiveAge. It is 0 while THIS client simulates the part (we are its network owner)
-- and grows while the part's physics comes from someone else. In FTAP whoever grabs something becomes its owner, so:
--   * our own root with ReceiveAge > 0  -> someone else is holding us
--   * any part with ReceiveAge == 0     -> we own it right now (holding it, or just threw it), so velocity / CFrame we write replicates
-- isnetworkowner() is used instead when the executor has it.
local U = __import("core/util")

local lp = U.lp
local F = {}

function F.char() return lp.Character end
function F.hum()
	local c = lp.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end
function F.root()
	local c = lp.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end
function F.alive()
	local h, r = F.hum(), F.root()
	return h ~= nil and r ~= nil and h.Health > 0, h, r
end

local hasIsOwner = type(isnetworkowner) == "function"
function F.owns(part)
	if not (part and part.Parent) then return false end
	if hasIsOwner then
		local ok, r = pcall(isnetworkowner, part)
		if ok then return r == true end
	end
	return part.ReceiveAge == 0
end

-- someone else simulates our character = we are held (or the server took us: seats, anchored spawn). Anchored roots don't count.
function F.held()
	local r = F.root()
	if not r or r.Anchored then return false end
	return not F.owns(r)
end

-- the root part of whatever assembly a part belongs to (a toy's main part, a character's HumanoidRootPart)
function F.assembly(part)
	if not part then return nil end
	local ok, root = pcall(function() return part.AssemblyRootPart end)
	return ok and root or part
end

-- character model + player a part belongs to (nil for toys)
function F.ownerOf(part)
	local m = part and part:FindFirstAncestorOfClass("Model")
	while m do
		local plr = U.Players:GetPlayerFromCharacter(m)
		if plr then return plr, m end
		m = m.Parent and m.Parent:FindFirstAncestorOfClass("Model")
	end
	return nil
end

function F.isMine(part)
	local c = lp.Character
	return c ~= nil and part:IsDescendantOf(c)
end

-- every RemoteEvent / RemoteFunction in ReplicatedStorage whose name contains one of the words (case-insensitive). Name search only:
-- if the game renames it, the feature reports "not found" instead of firing something random.
local remoteCache = {}
function F.findRemote(...)
	local words = { ... }
	local key = table.concat(words, "|")
	local c = remoteCache[key]
	if c and c.Parent then return c end
	for _, d in ipairs(U.RS:GetDescendants()) do
		if d:IsA("RemoteEvent") or d:IsA("UnreliableRemoteEvent") then
			local n = d.Name:lower()
			for _, w in ipairs(words) do
				if n:find(w, 1, true) then remoteCache[key] = d; return d end
			end
		end
	end
	return nil
end

-- what the mouse is on, ignoring our own character
function F.mouseTarget(maxDist)
	local cam = workspace.CurrentCamera
	local m = U.UIS:GetMouseLocation()
	local ray = cam:ViewportPointToRay(m.X, m.Y)
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	p.FilterDescendantsInstances = { lp.Character }
	local hit = workspace:Raycast(ray.Origin, ray.Direction * (maxDist or 600), p)
	return hit and hit.Instance, hit and hit.Position
end

-- closest other living player root within range of a point
function F.nearestPlayers(pos, range, skip)
	local out = {}
	for _, plr in ipairs(U.Players:GetPlayers()) do
		if plr ~= lp and not (skip and skip(plr)) then
			local c = plr.Character
			local r = c and c:FindFirstChild("HumanoidRootPart")
			local h = c and c:FindFirstChildOfClass("Humanoid")
			if r and h and h.Health > 0 then
				local d = (r.Position - pos).Magnitude
				if d <= range then out[#out + 1] = { plr = plr, root = r, d = d } end
			end
		end
	end
	table.sort(out, function(a, b) return a.d < b.d end)
	return out
end

function F.playerNames()
	local out = {}
	for _, plr in ipairs(U.Players:GetPlayers()) do
		if plr ~= lp then out[#out + 1] = plr.Name end
	end
	table.sort(out, function(a, b) return a:lower() < b:lower() end)
	if #out == 0 then out[1] = "(nobody)" end
	return out
end

function F.voidY()
	return workspace.FallenPartsDestroyHeight
end

return F
