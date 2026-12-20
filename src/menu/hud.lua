-- On-screen HUD: watermark (top-left) and the list of features that are on (top-right).
local U = __import("core/util")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local Keys = __import("core/keys")
local Theme = __import("ui/theme")
local Overlay = __import("ui/overlay")

local new = U.new
local Hud = { fps = 0, ping = 0 }

-- fps / ping, shared with the menu status bar
local frames, since = 0, os.clock()
Scheduler.heartbeat("hud.fps", function()
	frames = frames + 1
	local now = os.clock()
	if now - since >= 1 then
		Hud.fps = math.floor(frames / (now - since) + 0.5)
		frames, since = 0, now
		pcall(function() Hud.ping = math.floor(game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue() + 0.5) end)
	end
end)

-- Herbata's in-game HUD look: small muted labels with white values on a very translucent dark card (top-left), and a right-edge
-- module list of right-aligned names with a muted suffix, no plates.
local function card(parent)
	local f = new("Frame", { Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, BorderSizePixel = 0, BackgroundTransparency = 0.35,
		Parent = parent }, { U.corner(10), U.pad(12, 14, 9, 9) })
	Theme.bind(f, "BackgroundColor3", "bg")
	local st = U.stroke(Theme.c.stroke, 0.2); st.Parent = f; Theme.bind(st, "Color", "stroke")
	return f
end

-- WATERMARK (info block) -------------------------------------------------------------------------------------------------------------
local mark
Features.add({
	id = "watermark", page = "settings", section = "Interface", name = "Info block", default = true,
	desc = "Name, fps, ping and your ghost / grab state, top-left",
	settings = {
		{ key = "pos", type = "toggle", name = "Show position", default = false },
	},
	start = function(cfg)
		local f = card(Overlay.gui())
		f.Position = UDim2.fromOffset(16, 62) -- under the Roblox top bar
		f.Visible = cfg.enabled
		local l = new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, RichText = true,
			Font = Theme.font, TextSize = 12, LineHeight = 1.15, TextXAlignment = Enum.TextXAlignment.Left, Text = "", Parent = f })
		Theme.bind(l, "TextColor3", "text")
		mark = f
		Scheduler.heartbeat("watermark", function()
			if not cfg.enabled then return end
			local dim = U.hex(Theme.c.sub)
			local function row(k, v) return ('<font color="#%s">%s</font>  %s'):format(dim, k, v) end
			local Ghost = __import("player/ghost")
			local Protect = __import("player/protect")
			local lines = {
				('<b>Scrdsx</b> Fling  <font color="#%s">%s</font>'):format(dim, U.lp.Name),
				row("FPS", Hud.fps) .. '   ' .. row("Ping", Hud.ping .. " ms"),
			}
			local st = {}
			if Ghost.active() then st[#st + 1] = ('<font color="#%s">ghost</font>'):format(U.hex(Theme.c.accent)) end
			if Protect.grabbed then st[#st + 1] = '<font color="#ff5c6e">held</font>' end
			lines[#lines + 1] = row("State", #st > 0 and table.concat(st, " · ") or "normal")
			if Protect.corrections and Protect.corrections.count > 0 then
				lines[#lines + 1] = row("Flags", ('<font color="#ff9646">%d</font>  %s'):format(Protect.corrections.count, Protect.corrections.last))
			end
			if cfg.pos then
				local r = U.lp.Character and U.lp.Character:FindFirstChild("HumanoidRootPart")
				if r then
					local p = r.Position
					lines[#lines + 1] = row("XYZ", ("%d  %d  %d"):format(p.X, p.Y, p.Z))
				end
			end
			local text = table.concat(lines, "\n")
			if l.Text ~= text then l.Text = text end
		end, 2)
	end,
	onToggle = function(on) if mark then mark.Visible = on end end,
	stop = function() if mark then mark:Destroy(); mark = nil end end,
})

-- MODULE LIST ------------------------------------------------------------------------------------------------------------------------
local listFrame
local HIDE = { watermark = true, activelist = true }
Features.add({
	id = "activelist", page = "settings", section = "Interface", name = "Module list", default = true,
	desc = "Features that are on, down the right edge",
	settings = {
		{ key = "suffix", type = "toggle", name = "Show live info after the name", default = true },
		{ key = "keys", type = "toggle", name = "Show hotkeys", default = false },
	},
	start = function(cfg)
		listFrame = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 62), Size = UDim2.fromOffset(320, 0),
			AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = cfg.enabled, Parent = Overlay.gui() })
		new("UIListLayout", { Padding = UDim.new(0, 1), HorizontalAlignment = Enum.HorizontalAlignment.Right, SortOrder = Enum.SortOrder.LayoutOrder, Parent = listFrame })
		local items = {}
		Scheduler.heartbeat("activelist", function()
			if not cfg.enabled then return end
			local dim = U.hex(Theme.c.sub)
			local want, order = {}, {}
			for _, f in ipairs(Features.list) do
				if f.toggle and f.cfg.enabled and not HIDE[f.id] then
					local extra = ""
					if cfg.suffix and f.status then
						local ok, st = pcall(f.status, f.cfg)
						if ok and st and st ~= "" then extra = " " .. tostring(st) end
					end
					if cfg.keys and f.cfg.hotkey and f.cfg.hotkey ~= "None" then extra = extra .. " [" .. Keys.label(f.cfg.hotkey) .. "]" end
					local text = f.name .. (extra ~= "" and ('<font color="#%s">%s</font>'):format(dim, extra) or "")
					want[f.id] = text
					order[#order + 1] = { id = f.id, len = #f.name + #extra }
				end
			end
			table.sort(order, function(a, b) return a.len > b.len end) -- longest on top, the classic staircase
			for id, it in pairs(items) do
				if not want[id] then it:Destroy(); items[id] = nil end
			end
			for i, o in ipairs(order) do
				local it = items[o.id]
				if not it then
					it = new("TextLabel", { Size = UDim2.fromOffset(0, 18), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, RichText = true,
						Font = Theme.font, TextSize = 13, TextStrokeTransparency = 0.7, TextXAlignment = Enum.TextXAlignment.Right, Parent = listFrame })
					Theme.bind(it, "TextColor3", "text")
					items[o.id] = it
				end
				it.LayoutOrder = i
				if it.Text ~= want[o.id] then it.Text = want[o.id] end
			end
		end, 4)
	end,
	onToggle = function(on) if listFrame then listFrame.Visible = on end end,
	stop = function() if listFrame then listFrame:Destroy(); listFrame = nil end end,
})

return Hud
