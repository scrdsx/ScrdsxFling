-- ScrdsxFling probe for Fling Things and People. Run it, then within 40 seconds:
--   1. grab a toy and throw it   2. grab a player   3. let someone grab you (or get hit by a thrown toy)
-- It records the remotes the game fires and receives, value / attribute changes on you, and when your body's physics owner changes,
-- then copies the report to the clipboard and writes ScrdsxFling/probe_<time>.txt.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local lp = Players.LocalPlayer
local SECS = 40
local out = {}
local t0 = os.clock()
local function log(s) out[#out + 1] = s end
local function stamp() return ("%6.2f"):format(os.clock() - t0) end

local function describe(v, depth)
	depth = depth or 0
	local t = typeof(v)
	if t == "Instance" then return v.ClassName .. "<" .. v:GetFullName() .. ">" end
	if t == "CFrame" then local p = v.Position; return ("CFrame(%.1f,%.1f,%.1f)"):format(p.X, p.Y, p.Z) end
	if t == "Vector3" then return ("V3(%.1f,%.1f,%.1f)"):format(v.X, v.Y, v.Z) end
	if t == "string" then return ("%q"):format(#v > 80 and v:sub(1, 80) .. "..." or v) end
	if t == "table" then
		if depth > 1 then return "{...}" end
		local parts, n = {}, 0
		for k, x in pairs(v) do
			n = n + 1
			if n > 8 then parts[#parts + 1] = "..."; break end
			parts[#parts + 1] = tostring(k) .. "=" .. describe(x, depth + 1)
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	return tostring(v)
end
local function args(...)
	local n = select("#", ...)
	local a = { ... }
	for i = 1, n do a[i] = describe(a[i]) end
	return table.concat(a, ", ")
end

-- STATIC ------------------------------------------------------------------------------------------------------------------------
log("== ScrdsxFling probe  place " .. game.PlaceId .. "  job " .. game.JobId .. "  " .. os.date("%Y-%m-%d %H:%M:%S"))
log("executor: " .. (identifyexecutor and table.concat({ identifyexecutor() }, " ") or "?")
	.. "  hookmetamethod=" .. tostring(hookmetamethod ~= nil) .. "  isnetworkowner=" .. tostring(isnetworkowner ~= nil))
log("FallenPartsDestroyHeight " .. workspace.FallenPartsDestroyHeight .. "  gravity " .. workspace.Gravity)

log("\n== remotes in ReplicatedStorage")
local remotes = {}
for _, d in ipairs(RS:GetDescendants()) do
	if d:IsA("RemoteEvent") or d:IsA("UnreliableRemoteEvent") or d:IsA("RemoteFunction") or d:IsA("BindableEvent") then
		log(d.ClassName .. "  " .. d:GetFullName())
		if d:IsA("RemoteEvent") or d:IsA("UnreliableRemoteEvent") then remotes[#remotes + 1] = d end
	end
end

local function dumpTree(root, maxDepth, label)
	log("\n== " .. label)
	local function walk(o, depth)
		local attrs = {}
		for k, v in pairs(o:GetAttributes()) do attrs[#attrs + 1] = k .. "=" .. describe(v) end
		local val = o:IsA("ValueBase") and ("  = " .. describe(o.Value)) or ""
		log(string.rep("  ", depth) .. o.Name .. " [" .. o.ClassName .. "]" .. val .. (#attrs > 0 and ("  @" .. table.concat(attrs, " ")) or ""))
		if depth < maxDepth then for _, c in ipairs(o:GetChildren()) do walk(c, depth + 1) end end
	end
	walk(root, 0)
end
dumpTree(lp, 2, "your Player")
if lp.Character then dumpTree(lp.Character, 2, "your Character") end

log("\n== workspace top level")
for _, c in ipairs(workspace:GetChildren()) do
	log(c.Name .. " [" .. c.ClassName .. "]  children " .. #c:GetChildren())
end
log("\n== PlayerScripts / PlayerGui top level")
for _, root in ipairs({ lp:FindFirstChild("PlayerScripts"), lp:FindFirstChild("PlayerGui") }) do
	if root then for _, c in ipairs(root:GetChildren()) do log(root.Name .. "/" .. c.Name .. " [" .. c.ClassName .. "]") end end
end

-- LIVE --------------------------------------------------------------------------------------------------------------------------
log("\n== live (" .. SECS .. " s)")
local conns = {}
local alive = true

-- outgoing
local old
if hookmetamethod and getnamecallmethod and checkcaller then
	local wrap = newcclosure or function(f) return f end
	local count = 0
	old = hookmetamethod(game, "__namecall", wrap(function(self, ...)
		if alive and not checkcaller() then
			local m = getnamecallmethod()
			if (m == "FireServer" or m == "InvokeServer") and count < 400 then
				count = count + 1
				local m1 = UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) and "[M1]" or "    "
				local ok, s = pcall(args, ...)
				log(stamp() .. " OUT " .. m1 .. " " .. self:GetFullName() .. ":" .. m .. "(" .. (ok and s or "?") .. ")")
			end
		end
		return old(self, ...)
	end))
else
	log("no hookmetamethod: outgoing calls not recorded")
end

-- incoming
for _, r in ipairs(remotes) do
	conns[#conns + 1] = r.OnClientEvent:Connect(function(...)
		local ok, s = pcall(args, ...)
		log(stamp() .. " IN  " .. r:GetFullName() .. "(" .. (ok and s or "?") .. ")")
	end)
end

-- mouse
conns[#conns + 1] = UIS.InputBegan:Connect(function(i, gpe)
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.MouseButton2 or i.KeyCode ~= Enum.KeyCode.Unknown then
		log(stamp() .. " KEY down " .. (i.KeyCode ~= Enum.KeyCode.Unknown and i.KeyCode.Name or i.UserInputType.Name) .. (gpe and " (gui)" or ""))
	end
end)
conns[#conns + 1] = UIS.InputEnded:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.MouseButton2 then
		log(stamp() .. " KEY up   " .. i.UserInputType.Name)
	end
end)

-- changes on you
local function watch(root, label)
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("ValueBase") then
			conns[#conns + 1] = d:GetPropertyChangedSignal("Value"):Connect(function()
				log(stamp() .. " VAL " .. label .. ":" .. d:GetFullName() .. " = " .. describe(d.Value))
			end)
		end
	end
	conns[#conns + 1] = root.DescendantAdded:Connect(function(d)
		log(stamp() .. " ADD " .. label .. ":" .. d:GetFullName() .. " [" .. d.ClassName .. "]")
	end)
	conns[#conns + 1] = root.DescendantRemoving:Connect(function(d)
		log(stamp() .. " DEL " .. label .. ":" .. d.Name .. " [" .. d.ClassName .. "]")
	end)
	conns[#conns + 1] = root.AttributeChanged:Connect(function(k)
		log(stamp() .. " ATR " .. label .. "@" .. k .. " = " .. describe(root:GetAttribute(k)))
	end)
end
watch(lp, "Player")
if lp.Character then watch(lp.Character, "Char") end
local hum = lp.Character and lp.Character:FindFirstChildOfClass("Humanoid")
if hum then
	conns[#conns + 1] = hum.StateChanged:Connect(function(a, b) log(stamp() .. " HUM " .. a.Name .. " -> " .. b.Name) end)
end
conns[#conns + 1] = workspace.ChildAdded:Connect(function(c) log(stamp() .. " WS+ " .. c.Name .. " [" .. c.ClassName .. "]") end)
conns[#conns + 1] = workspace.ChildRemoved:Connect(function(c) log(stamp() .. " WS- " .. c.Name .. " [" .. c.ClassName .. "]") end)

-- physics owner of our root (ReceiveAge 0 = we simulate it)
local wasOwner
conns[#conns + 1] = RunService.Heartbeat:Connect(function()
	local r = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
	if not r then return end
	local own = r.ReceiveAge == 0
	if isnetworkowner then pcall(function() own = isnetworkowner(r) end) end
	if own ~= wasOwner then
		wasOwner = own
		log(stamp() .. " OWN root " .. (own and "ours" or ("NOT ours (ReceiveAge " .. ("%.2f"):format(r.ReceiveAge) .. ")")) .. "  vel " .. describe(r.AssemblyLinearVelocity))
	end
end)

print("[ScrdsxFling probe] recording for " .. SECS .. " s: grab + throw a toy, grab a player, get grabbed")
pcall(function()
	game:GetService("StarterGui"):SetCore("SendNotification", { Title = "Fling probe", Text = "Recording " .. SECS .. " s: grab a toy, a player, get grabbed", Duration = 6 })
end)
task.wait(SECS)
alive = false
for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end

local text = table.concat(out, "\n")
if setclipboard then pcall(setclipboard, text) end
pcall(function()
	if makefolder and not (isfolder and isfolder("ScrdsxFling")) then makefolder("ScrdsxFling") end
	writefile("ScrdsxFling/probe_" .. os.time() .. ".txt", text)
end)
print("[ScrdsxFling probe] done: " .. #out .. " lines, copied to clipboard")
pcall(function()
	game:GetService("StarterGui"):SetCore("SendNotification", { Title = "Fling probe", Text = "Done - report copied (" .. #out .. " lines)", Duration = 6 })
end)
