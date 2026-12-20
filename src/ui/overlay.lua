-- Drawing on screen without the Drawing library (works on every executor): one ScreenGui for all overlays, plus small primitives that
-- only write a property when its value changed (property writes are the expensive part of GUI overlays).
local U = __import("core/util")

local Overlay = {}
local gui

function Overlay.gui()
	if not (gui and gui.Parent) then gui = U.screen(10) end
	return gui
end

function Overlay.destroy()
	if gui then pcall(function() gui:Destroy() end); gui = nil end
end

-- FOV ring: ring:update(visible, radius, centre, colour)
function Overlay.ring(thickness)
	local f = U.new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1, Visible = false, Parent = Overlay.gui() }, { U.corner(9999) })
	local st = U.stroke(Color3.new(1, 1, 1), 0.3, thickness or 1); st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border; st.Parent = f
	local last = {}
	local ring = {}
	function ring.update(visible, radius, centre, colour)
		if last.v ~= visible then f.Visible = visible; last.v = visible end
		if not visible then return end
		local r = math.floor(radius + 0.5)
		if last.r ~= r then f.Size = UDim2.fromOffset(r * 2, r * 2); last.r = r end
		local x, y = math.floor(centre.X + 0.5), math.floor(centre.Y + 0.5)
		if last.x ~= x or last.y ~= y then f.Position = UDim2.fromOffset(x, y); last.x, last.y = x, y end
		if last.c ~= colour then st.Color = colour; last.c = colour end
	end
	function ring.destroy() f:Destroy() end
	return ring
end

-- a straight line from a to b (a 1-px frame rotated about its centre)
function Overlay.setLine(f, a, b, thickness)
	local d = b - a
	local len = d.Magnitude
	f.Size = UDim2.fromOffset(len, thickness or 1)
	f.Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2)
	f.Rotation = math.deg(math.atan2(d.Y, d.X))
end

function Overlay.line(parent, color)
	return U.new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0, BackgroundColor3 = color or Color3.new(1, 1, 1), Visible = false,
		Parent = parent or Overlay.gui() })
end

-- the point aim / FOV measure from: screen centre (Fling Things and People shoots along the camera) or the mouse when it is free
function Overlay.aimCenter(useMouse)
	local cam = workspace.CurrentCamera
	local vs = cam.ViewportSize
	if useMouse and U.UIS.MouseBehavior ~= Enum.MouseBehavior.LockCenter then return U.UIS:GetMouseLocation() end
	return Vector2.new(vs.X / 2, vs.Y / 2)
end

return Overlay
