-- Key names as stored in settings: a KeyCode name ("E", "LeftAlt"), "MouseButton1/2/3", or "None".
local UIS = game:GetService("UserInputService")

local Keys = {}

local MOUSE = {
	MouseButton1 = Enum.UserInputType.MouseButton1,
	MouseButton2 = Enum.UserInputType.MouseButton2,
	MouseButton3 = Enum.UserInputType.MouseButton3,
}
local SHORT = { MouseButton1 = "LMB", MouseButton2 = "RMB", MouseButton3 = "MMB", LeftShift = "LShift", RightShift = "RShift",
	LeftControl = "LCtrl", RightControl = "RCtrl", LeftAlt = "LAlt", RightAlt = "RAlt", None = "none" }

-- the stored name for an input, or nil if it isn't a bindable key / button
function Keys.fromInput(input)
	for name, t in pairs(MOUSE) do
		if input.UserInputType == t then return name end
	end
	if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode ~= Enum.KeyCode.Unknown then
		return input.KeyCode.Name
	end
	return nil
end

function Keys.matches(input, name)
	if not name or name == "None" then return false end
	local m = MOUSE[name]
	if m then return input.UserInputType == m end
	return input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode.Name == name
end

function Keys.isDown(name)
	if not name or name == "None" then return false end
	local m = MOUSE[name]
	if m then return UIS:IsMouseButtonPressed(m) end
	local ok, kc = pcall(function() return Enum.KeyCode[name] end)
	return ok and kc and UIS:IsKeyDown(kc) or false
end

function Keys.label(name)
	return SHORT[name] or tostring(name)
end

-- true while the player is typing (chat, a text box)
function Keys.typing()
	return UIS:GetFocusedTextBox() ~= nil
end

return Keys
