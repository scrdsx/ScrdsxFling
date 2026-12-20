-- Small shared helpers: services, instance building, tweens, colour / number formatting.
local Players = game:GetService("Players")

local U = {
	Players = Players,
	RunService = game:GetService("RunService"),
	UIS = game:GetService("UserInputService"),
	RS = game:GetService("ReplicatedStorage"),
	CS = game:GetService("CollectionService"),
	Http = game:GetService("HttpService"),
	TweenService = game:GetService("TweenService"),
	lp = Players.LocalPlayer,
	DIR = "ScrdsxFling", -- folder in the executor workspace
}

-- where our ScreenGuis go: the executor's hidden UI container when it has one
function U.guiParent()
	local ok, h = pcall(function() return gethui and gethui() end)
	if ok and h then return h end
	ok, h = pcall(function() return game:GetService("CoreGui") end)
	if ok and h then return h end
	return U.lp:WaitForChild("PlayerGui")
end

-- new("Frame", { Size = ..., Parent = ... }, { child1, child2 })
function U.new(class, props, children)
	local o = Instance.new(class)
	local parent
	if props then
		for k, v in pairs(props) do
			if k == "Parent" then parent = v else o[k] = v end
		end
	end
	if children then for _, c in ipairs(children) do c.Parent = o end end
	if parent then o.Parent = parent end -- parent last: one replication / layout pass
	return o
end

function U.corner(r) return U.new("UICorner", { CornerRadius = UDim.new(0, r) }) end
function U.stroke(color, transparency, thickness)
	return U.new("UIStroke", { Color = color, Transparency = transparency or 0, Thickness = thickness or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end
function U.pad(l, r, t, b)
	return U.new("UIPadding", { PaddingLeft = UDim.new(0, l or 0), PaddingRight = UDim.new(0, r or l or 0), PaddingTop = UDim.new(0, t or 0), PaddingBottom = UDim.new(0, b or t or 0) })
end

function U.tween(o, t, props, style, dir)
	local tw = U.TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quint, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

-- a ScreenGui with a random name in the hidden UI container
function U.screen(order)
	local g = U.new("ScreenGui", { Name = tostring(math.random(1e6, 9e6)), ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = order or 5,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling })
	pcall(function() if syn and syn.protect_gui then syn.protect_gui(g) end end)
	g.Parent = U.guiParent()
	return g
end

function U.hex(c)
	return string.format("%02x%02x%02x", math.floor(c.R * 255 + .5), math.floor(c.G * 255 + .5), math.floor(c.B * 255 + .5))
end
function U.fromHex(s)
	s = tostring(s or ""):gsub("[#%s]", "")
	if #s == 3 then s = s:sub(1, 1):rep(2) .. s:sub(2, 2):rep(2) .. s:sub(3, 3):rep(2) end
	if #s ~= 6 or not s:match("^%x+$") then return nil end
	return Color3.fromRGB(tonumber(s:sub(1, 2), 16), tonumber(s:sub(3, 4), 16), tonumber(s:sub(5, 6), 16))
end

function U.money(n)
	local neg = n < 0
	local s = tostring(math.floor(math.abs(n)))
	while true do
		local k
		s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
		if k == 0 then break end
	end
	return (neg and "-$" or "$") .. s
end

function U.round(v, step)
	step = step or 1
	return math.floor(v / step + 0.5) * step
end

-- file helpers that never throw
function U.ensureDir(path)
	pcall(function()
		if not makefolder then return end
		if isfolder and isfolder(path) then return end
		makefolder(path)
	end)
end
function U.write(path, data)
	if not writefile then return false end
	return (pcall(writefile, path, data))
end
function U.read(path)
	if not (readfile and isfile) then return nil end
	local ok, r = pcall(function() if isfile(path) then return readfile(path) end end)
	return ok and r or nil
end

return U
