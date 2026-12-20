-- Maid: collects connections, instances, threads and cleanup functions, and releases them all at once (newest first).
local Maid = {}
Maid.__index = Maid

function Maid.new() return setmetatable({ _items = {} }, Maid) end

function Maid:give(x)
	self._items[#self._items + 1] = x
	return x
end

local function release(x)
	local t = typeof(x)
	if t == "RBXScriptConnection" then x:Disconnect()
	elseif t == "Instance" then x:Destroy()
	elseif t == "thread" then task.cancel(x)
	elseif t == "function" then x()
	elseif t == "table" then
		if x.Destroy then x:Destroy() elseif x.clean then x:clean() end
	end
end

function Maid:clean()
	local items = self._items
	for i = #items, 1, -1 do
		pcall(release, items[i])
		items[i] = nil
	end
end
Maid.Destroy = Maid.clean

return Maid
