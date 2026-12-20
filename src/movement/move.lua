-- Movement: speed, fly, noclip, infinite jump, click teleport.
-- Fling Things and People's anti-cheat (from the dump): the server checks your position. When it doesn't like it, it fires RRACGuardEvent
-- ("lock" or "blocked", seconds) and the game shows "Actions paused - your position could not be checked" - you can't loot or use
-- prompts until it runs out; "clear" ends it. The thresholds are server-side and not in the dump, so the AC watcher tells you when
-- you tripped it: lower speed / fly speed until it stays quiet.
local U = __import("core/util")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local Keys = __import("core/keys")
local State = __import("core/state")
local Maid = __import("core/maid")

local lp = U.lp
local maid = Maid.new()

local function hum()
	local ch = lp.Character
	return ch and ch:FindFirstChildOfClass("Humanoid"), ch and ch:FindFirstChild("HumanoidRootPart")
end

-- SPEED ----------------------------------------------------------------------------------------------------------------------------
-- adds distance along your move direction each frame (the game's own WalkSpeed / sprint stays untouched)
Features.add({
	id = "speed", page = "movement", section = "Move", name = "Speed",
	desc = "Run faster than the game lets you",
	long = "Pushes you along the direction you walk, on top of normal running. ",
	keywords = "speed walkspeed fast run",
	settings = {
		{ key = "extra", type = "slider", name = "Extra speed", min = 2, max = 120, step = 2, suffix = " studs/s", default = 14 },
		{ key = "hold", type = "keybind", name = "Only while held (none = always)", default = "None" },
	},
	status = function(c) return c.enabled and ("+" .. c.extra) or "" end,
	start = function(c)
		Scheduler.heartbeat("speed", function(dt)
			if not c.enabled or (c.hold ~= "None" and not Keys.isDown(c.hold)) or Keys.typing() then return end
			local h, root = hum()
			if not (h and root) or h.Health <= 0 then return end
			local dir = h.MoveDirection
			if dir.Magnitude < 0.05 then return end
			root.CFrame = root.CFrame + dir.Unit * c.extra * math.min(dt, 0.1)
		end)
	end,
})

-- FLY ------------------------------------------------------------------------------------------------------------------------------
local flying = false
Features.add({
	id = "fly", page = "movement", section = "Move", name = "Fly",
	desc = "WASD to fly, Space up, Ctrl down",
	long = "Flies where the camera looks. Space goes up, Left Ctrl goes down. The server flags \"Flying\" (see Anti-correction), so keep it short.",
	keywords = "fly flight air",
	settings = {
		{ key = "speed", type = "slider", name = "Fly speed", min = 10, max = 200, step = 5, suffix = " studs/s", default = 50 },
	},
	status = function(c) return c.enabled and (c.speed .. " studs/s") or "" end,
	start = function(c)
		Scheduler.heartbeat("fly", function()
			if not c.enabled then
				if flying then
					flying = false
					local h = hum()
					if h then pcall(h.ChangeState, h, Enum.HumanoidStateType.Freefall) end
				end
				return
			end
			local h, root = hum()
			if not (h and root) or h.Health <= 0 then return end
			flying = true
			local cam = workspace.CurrentCamera
			local move = Vector3.zero
			if not Keys.typing() then
				local look, right = cam.CFrame.LookVector, cam.CFrame.RightVector
				if U.UIS:IsKeyDown(Enum.KeyCode.W) then move = move + look end
				if U.UIS:IsKeyDown(Enum.KeyCode.S) then move = move - look end
				if U.UIS:IsKeyDown(Enum.KeyCode.D) then move = move + right end
				if U.UIS:IsKeyDown(Enum.KeyCode.A) then move = move - right end
				if U.UIS:IsKeyDown(Enum.KeyCode.Space) then move = move + Vector3.yAxis end
				if U.UIS:IsKeyDown(Enum.KeyCode.LeftControl) then move = move - Vector3.yAxis end
			end
			root.AssemblyLinearVelocity = move.Magnitude > 0 and move.Unit * c.speed or Vector3.zero
		end)
	end,
})

-- NOCLIP ---------------------------------------------------------------------------------------------------------------------------
local touched = setmetatable({}, { __mode = "k" })
local function restoreCollide()
	for p, v in pairs(touched) do pcall(function() p.CanCollide = v end) end
	table.clear(touched)
end
Features.add({
	id = "noclip", page = "movement", section = "Move", name = "Noclip",
	desc = "Walk through walls and doors",
	long = "Turns collision off on your character every physics step. Walking through a locked door gets you inside without opening it; the anti-cheat may still flag big jumps in position.",
	keywords = "noclip walls phase",
	start = function(c)
		maid:give(U.RunService.Stepped:Connect(function()
			if not c.enabled then return end
			local ch = lp.Character
			if not ch then return end
			for _, p in ipairs(ch:GetDescendants()) do
				if p:IsA("BasePart") and p.CanCollide then
					if touched[p] == nil then touched[p] = true end
					p.CanCollide = false
				end
			end
		end))
	end,
	onToggle = function(on) if not on then restoreCollide() end end,
	stop = restoreCollide,
})

-- INFINITE JUMP --------------------------------------------------------------------------------------------------------------------
Features.add({
	id = "infjump", page = "movement", section = "Move", name = "Infinite jump",
	desc = "Jump again in mid-air",
	keywords = "jump air climb",
	start = function(c)
		maid:give(U.UIS.JumpRequest:Connect(function()
			if not c.enabled then return end
			local h = hum()
			if h and h.Health > 0 then pcall(h.ChangeState, h, Enum.HumanoidStateType.Jumping) end
		end))
	end,
})

-- CLICK TP ---------------------------------------------------------------------------------------------------------------------------
Features.add({
	id = "clicktp", page = "movement", section = "Move", name = "Click teleport",
	desc = "Hold the key and click to teleport there",
	keywords = "teleport tp click",
	settings = {
		{ key = "mod", type = "keybind", name = "Hold this + click", default = "LeftControl" },
	},
	start = function(c)
		maid:give(U.UIS.InputBegan:Connect(function(i, gpe)
			if gpe or not c.enabled or State.menuOpen or i.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
			if c.mod ~= "None" and not Keys.isDown(c.mod) then return end
			local _, root = hum()
			if not root then return end
			local cam = workspace.CurrentCamera
			local m = U.UIS:GetMouseLocation()
			local ray = cam:ViewportPointToRay(m.X, m.Y)
			local p = RaycastParams.new()
			p.FilterType = Enum.RaycastFilterType.Exclude
			p.FilterDescendantsInstances = { lp.Character }
			local hit = workspace:Raycast(ray.Origin, ray.Direction * 2000, p)
			if hit then
				root.CFrame = CFrame.new(hit.Position + Vector3.new(0, 3.2, 0)) * root.CFrame.Rotation
				root.AssemblyLinearVelocity = Vector3.zero
			end
		end))
	end,
})

Features.onUnload(function()
	maid:clean()
	restoreCollide()
	if flying then
		local h = hum()
		if h then pcall(h.ChangeState, h, Enum.HumanoidStateType.Freefall) end
	end
end)

return true
