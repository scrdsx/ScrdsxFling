-- Fling Things and People network layer. Every name and argument here comes from the 2026-12-20 dump (place 6961824067, version 6005),
-- read out of Workspace.<you>.GrabbingScript, HumanoidStateTypeByGettingFlung, StopVelocity and MenuAndToysNavigation:
--   grab    GrabEvents.CreateGrabLine:FireServer(part, offsetCFrame)     offset = hit point in the part's space
--           GrabEvents.ExtendGrabLine:FireServer(distance)               camera -> hit point, clamped 3..reach
--           GrabEvents.SetNetworkOwner:FireServer(part, camera.CFrame)
--   release GrabEvents.DestroyGrabLine:FireServer(part)
--   throw   no remote: the client sets Velocity on every BasePart of the model, |v| clamped to 50..100 (750 / mass + 15)
--   escape  CharacterEvents.Struggle:FireServer()                        server sends Struggle("Bind"/"Unbind") to allow it
--   held    LocalPlayer.IsHeld (BoolValue), HeldTimer, Struggled; Humanoid.Ragdolled (BoolValue)
--   reach   20 studs, 30 with the FartherReach gamepass (LocalPlayer.FartherReach BoolValue)
--   toys    MenuToys.SpawnToyRemoteFunction:InvokeServer(name, camera.CFrame, RotateOrientPart.Orientation)
--           -> "SpawnedToy" | "LeaveThePlot" | "YouDontOwnToy"
--   server corrections (its anti-cheat): GameCorrectionEvents.GameCorrectionsNotify(reason) with reasons
--           NonsenseGrab, GotMovedQuickly, GotTeleported, TeleportedOtherPlayer, MovedOtherPlayerTooQuickly, Flying;
--           StopAllVelocity() zeroes your parts, TeleportToGround(cf) moves you (both applied by YOUR client: StopVelocity script)
-- The grab rig: while you hold something the game parents a "GrabParts" model to workspace; GrabParts.GrabPart.WeldConstraint.Part1
-- is the held part.
local U = __import("core/util")

local lp = U.lp
local Net = {}

local function ev(path)
	local o = U.RS
	for name in path:gmatch("[^%.]+") do
		o = o and o:FindFirstChild(name)
	end
	return o
end
Net.ev = ev

local function fire(path, ...)
	local r = ev(path)
	if not r then return false end
	return (pcall(r.FireServer, r, ...))
end

function Net.reach()
	local fr = lp:FindFirstChild("FartherReach")
	return (fr and fr.Value == true) and 30 or 20
end

-- the camera CFrame the server gets with the grab. "from" lets callers stand the camera somewhere else (looking at the part).
function Net.camFor(part, from)
	local cam = workspace.CurrentCamera
	local pos = from or cam.CFrame.Position
	if (part.Position - pos).Magnitude < 0.05 then return cam.CFrame end
	return CFrame.lookAt(pos, part.Position)
end

-- the same three calls the game makes, in the same order
function Net.grab(part, camCF, hitOffset)
	if not (part and part.Parent) then return false end
	camCF = camCF or Net.camFor(part)
	local dist = math.clamp((part.Position - camCF.Position).Magnitude, 3, math.max(Net.reach(), 3))
	local ok = fire("GrabEvents.CreateGrabLine", part, hitOffset or CFrame.new())
	fire("GrabEvents.ExtendGrabLine", dist)
	return fire("GrabEvents.SetNetworkOwner", part, camCF) and ok
end

function Net.release(part)
	return fire("GrabEvents.DestroyGrabLine", part)
end

function Net.extend(dist)
	return fire("GrabEvents.ExtendGrabLine", dist)
end

function Net.struggle()
	return fire("CharacterEvents.Struggle")
end

function Net.isHeld()
	local v = lp:FindFirstChild("IsHeld")
	return v ~= nil and v.Value == true
end

function Net.heldValue(plr)
	local v = plr and plr:FindFirstChild("IsHeld")
	return v ~= nil and v.Value == true
end

function Net.ragdolled(model)
	local h = model and model:FindFirstChildOfClass("Humanoid")
	local r = h and h:FindFirstChild("Ragdolled")
	return r ~= nil and r.Value == true
end

-- what the GAME's own grab is holding right now (nil when nothing)
function Net.gameHeld()
	local gp = workspace:FindFirstChild("GrabParts")
	local g = gp and gp:FindFirstChild("GrabPart")
	local w = g and g:FindFirstChild("WeldConstraint")
	return w and w.Part1 or nil
end

-- every BasePart the game's throw would push: the whole model unless the part sits directly in workspace
function Net.throwParts(part)
	local m = part.Parent
	if m and m:IsA("Model") and m ~= workspace then
		local out = {}
		for _, p in ipairs(m:GetChildren()) do
			if p:IsA("BasePart") then out[#out + 1] = p end
		end
		return out
	end
	return { part }
end

-- TOYS -------------------------------------------------------------------------------------------------------------------------------
function Net.spawnToy(name, camCF)
	local rf = ev("MenuToys.SpawnToyRemoteFunction")
	if not rf then return false, "no spawn remote" end
	local orient = workspace:FindFirstChild("RotateOrientPart")
	local ok, res = pcall(rf.InvokeServer, rf, name, camCF or workspace.CurrentCamera.CFrame, orient and orient.Orientation or Vector3.zero)
	if not ok then return false, tostring(res) end
	return res == "SpawnedToy", tostring(res)
end

function Net.myToys()
	return workspace:FindFirstChild(lp.Name .. "SpawnedInToys")
end

-- toy names, read from ReplicatedStorage.MenuToys.MenuToysData at runtime (cached)
local toyNames
function Net.toyNames()
	if toyNames then return toyNames end
	local out, seen = {}, {}
	local function add(n)
		if type(n) == "string" and n ~= "" and not seen[n] then seen[n] = true; out[#out + 1] = n end
	end
	local mod = ev("MenuToys.MenuToysData")
	local ok, data = pcall(function() return mod and require(mod) end)
	if ok and type(data) == "table" then
		for _, fname in ipairs({ "GetMenuAllToysData", "GetAllToysSortedByName" }) do
			local f = data[fname]
			if type(f) == "function" then
				local ok2, res = pcall(f)
				if ok2 and type(res) == "table" then
					for k, v in pairs(res) do
						if type(k) == "string" then add(k)
						elseif type(v) == "string" then add(v)
						elseif type(v) == "table" then add(v.Name or v.name or v.ToyName) end
					end
				end
			end
			if #out > 0 then break end
		end
	end
	-- fallback: the toy buttons in the menu are named after the toys
	if #out == 0 then
		local gui = lp:FindFirstChild("PlayerGui")
		local menu = gui and gui:FindFirstChild("MenuGui")
		if menu then
			for _, d in ipairs(menu:GetDescendants()) do
				if d:IsA("GuiButton") and d.Parent and d.Parent:IsA("Frame") and d:FindFirstChild("LowResImage") then add(d.Parent.Name) end
			end
		end
	end
	table.sort(out, function(a, b) return a:lower() < b:lower() end)
	if #out > 0 then toyNames = out end
	return #out > 0 and out or { "(none found)" }
end

-- CORRECTIONS ------------------------------------------------------------------------------------------------------------------------
Net.CORRECTION_TEXT = {
	NonsenseGrab = "grab didn't make sense (range / line of sight)",
	GotMovedQuickly = "you moved too fast",
	GotTeleported = "you teleported",
	TeleportedOtherPlayer = "you teleported another player",
	MovedOtherPlayerTooQuickly = "you moved another player too fast",
	Flying = "you were flying",
}

return Net
