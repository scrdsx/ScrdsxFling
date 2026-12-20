-- The Hand: our own grab, built on the game's real grab calls (game/net) instead of the game's GrabbingScript.
--   Hand.grab(part)  fires CreateGrabLine / ExtendGrabLine / SetNetworkOwner like the game does, waits until the server hands the
--                    part's physics to us, then holds it in front of the camera by VELOCITY (never CFrame jumps: the server flags
--                    "TeleportedOtherPlayer" / "MovedOtherPlayerTooQuickly", so the carry speed is capped)
--   Hand.throw(vel)  releases (DestroyGrabLine) and then writes the throw velocity for a few frames while we still own it, the same
--                    order the game's own throw uses (endGrab first, then Velocity)
-- Also the shared helpers: target picking inside a screen FOV, the ballistic solve for aimed throws, and push().
local U = __import("core/util")
local Config = __import("core/config")
local Scheduler = __import("core/scheduler")
local F = __import("game/ftap")
local Net = __import("game/net")

local RS = U.RunService
local lp = U.lp
local Hand = { part = nil, root = nil, dist = 10, busy = false, lost = 0 }

for k, v in pairs({ carrySpeed = 70, maxHold = 40, spoof = true }) do Config.define("handcfg", k, v) end -- the "Custom grab" entry on the Fling tab
local cfg = Config.section("handcfg")
Hand.cfg = cfg

-- write a velocity on a set of parts for `secs`, every frame we own them
function Hand.push(parts, vel, secs, ang)
	if typeof(parts) == "Instance" then parts = { parts } end
	local t0 = os.clock()
	while os.clock() - t0 < secs do
		local any = false
		for _, p in ipairs(parts) do
			if p.Parent and F.owns(p) then
				any = true
				p.AssemblyLinearVelocity = vel
				if ang then p.AssemblyAngularVelocity = ang end
			end
		end
		if not any and os.clock() - t0 > 0.05 then break end
		RS.Heartbeat:Wait()
	end
end

function Hand.waitOwn(part, secs)
	local t0 = os.clock()
	while os.clock() - t0 < secs do
		if part.Parent and F.owns(part) then return true end
		RS.Heartbeat:Wait()
	end
	return part.Parent ~= nil and F.owns(part)
end

-- camera CFrame to send: the real one when the part is in reach, otherwise (spoof on) one standing just inside reach, looking at it
function Hand.camCF(part)
	local cam = workspace.CurrentCamera.CFrame
	local reach = Net.reach()
	local d = (part.Position - cam.Position).Magnitude
	if d <= reach - 1 or not cfg.spoof then return Net.camFor(part) end
	local dir = (cam.Position - part.Position)
	dir = dir.Magnitude > 0.01 and dir.Unit or Vector3.yAxis
	return Net.camFor(part, part.Position + dir * (reach - 4))
end

-- grab and wait for ownership; true on success
function Hand.take(part, secs)
	if not (part and part.Parent) then return false, "nothing there" end
	if part.Anchored then return false, "it's anchored" end
	Net.grab(part, Hand.camCF(part))
	if Hand.waitOwn(part, secs or 0.6) then return true end
	Net.release(part)
	return false, "server didn't hand it over (too far, or someone else has it)"
end

function Hand.grab(part)
	if Hand.part then Hand.drop() end
	local ok, why = Hand.take(part)
	if not ok then return false, why end
	Hand.part = part
	Hand.root = F.assembly(part)
	local cam = workspace.CurrentCamera.CFrame.Position
	Hand.dist = math.clamp((part.Position - cam).Magnitude, 5, cfg.maxHold)
	return true
end

function Hand.drop()
	local p = Hand.part
	Hand.part, Hand.root = nil, nil
	if p then Net.release(p) end
	return p
end

function Hand.throw(vel, ang)
	local p = Hand.part
	if not p then return false end
	local parts = Net.throwParts(p)
	Hand.drop()
	task.spawn(Hand.push, parts, vel, 0.18, ang)
	return true
end

function Hand.holding() return Hand.part ~= nil end

-- what is held, by us or by the game's own grab
function Hand.anyHeld()
	return Hand.part or Net.gameHeld()
end

-- carry: velocity toward the point in front of the camera, capped
Scheduler.heartbeat("hand", function()
	local p, root = Hand.part, Hand.root
	if not p then return end
	if not (p.Parent and root and root.Parent) then Hand.part, Hand.root = nil, nil; return end
	if not F.owns(root) then
		Hand.lost = Hand.lost + 1
		if Hand.lost > 20 then Hand.drop() end -- someone took it / the server took it back
		return
	end
	Hand.lost = 0
	local cam = workspace.CurrentCamera.CFrame
	local want = cam.Position + cam.LookVector * Hand.dist
	local delta = want - root.Position
	local v = delta * 12
	local cap = cfg.carrySpeed
	if v.Magnitude > cap then v = v.Unit * cap end
	root.AssemblyLinearVelocity = v
	root.AssemblyAngularVelocity = root.AssemblyAngularVelocity * 0.8
end)

function Hand.setDist(d)
	Hand.dist = math.clamp(d, 4, cfg.maxHold)
	Net.extend(math.min(Hand.dist, Net.reach()))
end

-- TARGETING ------------------------------------------------------------------------------------------------------------------------
-- player roots within `range` studs whose screen position is inside `fov` px of the crosshair (screen centre); closest to the
-- crosshair first. skip(plr) -> true leaves someone out.
function Hand.targets(fov, range, skip)
	local cam = workspace.CurrentCamera
	local vs = cam.ViewportSize
	local centre = Vector2.new(vs.X / 2, vs.Y / 2)
	local me = F.root()
	local from = me and me.Position or cam.CFrame.Position
	local out = {}
	for _, plr in ipairs(U.Players:GetPlayers()) do
		if plr ~= lp and not (skip and skip(plr)) then
			local c = plr.Character
			local r = c and c:FindFirstChild("HumanoidRootPart")
			local h = c and c:FindFirstChildOfClass("Humanoid")
			if r and h and h.Health > 0 then
				local d = (r.Position - from).Magnitude
				if d <= range then
					local sp, on = cam:WorldToViewportPoint(r.Position)
					if on and sp.Z > 0 then
						local px = (Vector2.new(sp.X, sp.Y) - centre).Magnitude
						if px <= fov then out[#out + 1] = { plr = plr, root = r, part = c:FindFirstChild("Torso") or r, d = d, px = px } end
					end
				end
			end
		end
	end
	table.sort(out, function(a, b) return a.px < b.px end)
	return out
end

-- the part under the crosshair, any distance (toys and players), ignoring us
function Hand.crosshairPart(range)
	local cam = workspace.CurrentCamera
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	p.FilterDescendantsInstances = { lp.Character, workspace.CurrentCamera, workspace:FindFirstChild("GrabParts") }
	local hit = workspace:Raycast(cam.CFrame.Position, cam.CFrame.LookVector * (range or 300), p)
	if hit and not hit.Instance.Anchored then return hit.Instance, hit.Position end
	return nil
end

-- BALLISTICS -----------------------------------------------------------------------------------------------------------------------
-- launch velocity of speed `speed` from `from` that lands on `to` (low arc), leading a target moving at `tvel`.
-- nil when the speed can't reach it (then callers just aim straight).
function Hand.solve(from, to, speed, tvel)
	local g = workspace.Gravity
	local target = to
	local vel
	for _ = 1, 3 do -- re-solve with the target moved by its velocity over the flight time
		local d = target - from
		local flat = Vector3.new(d.X, 0, d.Z)
		local x, y = flat.Magnitude, d.Y
		if x < 0.5 then return Vector3.new(0, speed, 0) end
		local v2 = speed * speed
		local disc = v2 * v2 - g * (g * x * x + 2 * y * v2)
		if disc < 0 then return nil end
		local ang = math.atan((v2 - math.sqrt(disc)) / (g * x))
		local dir = flat.Unit
		vel = dir * (speed * math.cos(ang)) + Vector3.new(0, speed * math.sin(ang), 0)
		if not tvel then break end
		local t = x / math.max(speed * math.cos(ang), 1)
		target = to + Vector3.new(tvel.X, 0, tvel.Z) * t
	end
	return vel
end

-- points along a throw (for the preview), `n` points `step` seconds apart
function Hand.arc(from, vel, n, step)
	local g = Vector3.new(0, -workspace.Gravity, 0)
	local pts = {}
	for i = 0, n - 1 do
		local t = i * step
		pts[#pts + 1] = from + vel * t + 0.5 * g * t * t
	end
	return pts
end

function Hand.stop()
	if Hand.part then pcall(Hand.drop) end
end

return Hand
