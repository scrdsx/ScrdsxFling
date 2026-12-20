-- On-screen HUD, Herbata look (dark translucent cards, thin stroke, muted labels, white values, accent highlights):
--   Watermark   a pill: logo · Scrdsx · you · ping · fps · players (· clock)
--   Status      ghost / held / holding / aim / reach / toy points / server flags / position, under the pill
--   Keybinds    every bound key with its feature and an on/off pill; drag it anywhere
--   Target      who your aim / Players-tab target is: avatar, name, distance, held / ragdoll / friend / reach chips
--   Module list features that are on, down the right edge
local U = __import("core/util")
local Config = __import("core/config")
local Features = __import("core/features")
local Scheduler = __import("core/scheduler")
local Keys = __import("core/keys")
local Theme = __import("ui/theme")
local Overlay = __import("ui/overlay")
local Icons = __import("core/icons")

local new = U.new
local lp = U.lp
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

-- BUILDING BLOCKS --------------------------------------------------------------------------------------------------------------------
local function card(parent, radius)
	local f = new("Frame", { Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, BorderSizePixel = 0, BackgroundTransparency = 0.18,
		Parent = parent }, { U.corner(radius or 10) })
	Theme.bind(f, "BackgroundColor3", "bg")
	local st = U.stroke(Theme.c.stroke, 0.1); st.Parent = f; Theme.bind(st, "Color", "stroke")
	return f
end
local function text(parent, size, colorKey, font, order)
	local l = new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromOffset(0, size + 6), AutomaticSize = Enum.AutomaticSize.X, RichText = true,
		Font = font or Theme.font, TextSize = size, Text = "", LayoutOrder = order or 0, TextXAlignment = Enum.TextXAlignment.Left, Parent = parent })
	Theme.bind(l, "TextColor3", colorKey or "text")
	return l
end
local function hlist(parent, pad)
	return new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, pad or 6), SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center, Parent = parent })
end
local function vlist(parent, pad)
	return new("UIListLayout", { Padding = UDim.new(0, pad or 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = parent })
end
local function icon(parent, idx, size, order, colorKey)
	local holder = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(size, size), LayoutOrder = order or 0, Parent = parent })
	local img = Icons.Make(holder, idx, size, UDim2.fromOffset(0, 0))
	if img then Theme.bind(img, "ImageColor3", colorKey or "sub") end
	return holder
end
local function sep(parent, order)
	local s = new("Frame", { Size = UDim2.fromOffset(1, 14), BorderSizePixel = 0, LayoutOrder = order, Parent = parent })
	Theme.bind(s, "BackgroundColor3", "stroke")
	return s
end

-- drag a HUD card (works with the menu open, when the mouse is free); position kept in the feature's config
local dragConns = {}
local function draggable(frame, sec, defAnchor, defPos)
	local dragging, start, origin
	frame.Active = true
	dragConns[#dragConns + 1] = frame.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging, start, origin = true, i.Position, frame.AbsolutePosition
		end
	end)
	dragConns[#dragConns + 1] = U.UIS.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local p = origin + Vector2.new(i.Position.X - start.X, i.Position.Y - start.Y)
			frame.AnchorPoint = Vector2.zero
			frame.Position = UDim2.fromOffset(p.X, p.Y)
		end
	end)
	dragConns[#dragConns + 1] = U.UIS.InputEnded:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) then
			dragging = false
			Config.set(sec, "x", math.floor(frame.AbsolutePosition.X))
			Config.set(sec, "y", math.floor(frame.AbsolutePosition.Y))
		end
	end)
	local function place()
		local x, y = Config.get(sec, "x"), Config.get(sec, "y")
		if type(x) == "number" and type(y) == "number" and x >= 0 and y >= 0 then
			frame.AnchorPoint, frame.Position = Vector2.zero, UDim2.fromOffset(x, y)
		else
			frame.AnchorPoint, frame.Position = defAnchor, defPos
		end
	end
	place()
	return place
end

-- WATERMARK PILL ---------------------------------------------------------------------------------------------------------------------
local pill
Features.add({
	id = "watermark", page = "settings", section = "Interface", name = "Watermark", default = true,
	desc = "Scrdsx · you · ping · fps · players pill",
	settings = {
		{ key = "where", type = "choice", name = "Position", options = { "Top left", "Top centre", "Top right" }, default = "Top left" },
		{ key = "clock", type = "toggle", name = "Show the time", default = false },
		{ key = "hideName", type = "toggle", name = "Hide my name", default = false },
	},
	start = function(cfg)
		pill = card(Overlay.gui(), 999)
		pill.Visible = cfg.enabled
		U.pad(12, 14, 6, 6).Parent = pill
		hlist(pill, 8)
		icon(pill, 7, 15, 1, "accent")
		local brand = text(pill, 13, "text", Theme.semi, 2)
		brand.Text = "Scrdsx"
		sep(pill, 3)
		local who = text(pill, 13, "sub", Theme.font, 4)
		sep(pill, 5)
		icon(pill, 19, 13, 6)
		local ping = text(pill, 13, "text", Theme.font, 7)
		icon(pill, 7, 13, 8)
		local fps = text(pill, 13, "text", Theme.font, 9)
		icon(pill, 2, 13, 10)
		local players = text(pill, 13, "text", Theme.font, 11)
		local clockSep = sep(pill, 12)
		local clock = text(pill, 13, "sub", Theme.font, 13)
		local function place()
			local w = cfg.where
			if w == "Top centre" then pill.AnchorPoint, pill.Position = Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 10)
			elseif w == "Top right" then pill.AnchorPoint, pill.Position = Vector2.new(1, 0), UDim2.new(1, -14, 0, 10)
			else pill.AnchorPoint, pill.Position = Vector2.new(0, 0), UDim2.fromOffset(16, 62) end
		end
		place()
		Config.on("watermark", "where", place)
		Scheduler.heartbeat("watermark", function()
			if not cfg.enabled then return end
			local dim = U.hex(Theme.c.sub)
			who.Text = cfg.hideName and "hidden" or lp.Name
			ping.Text = ('%d <font color="#%s">ms</font>'):format(Hud.ping, dim)
			fps.Text = ('%d <font color="#%s">fps</font>'):format(Hud.fps, dim)
			players.Text = ('%d <font color="#%s">players</font>'):format(#U.Players:GetPlayers(), dim)
			clockSep.Visible, clock.Visible = cfg.clock, cfg.clock
			if cfg.clock then clock.Text = os.date("%H:%M") end
		end, 2)
	end,
	onToggle = function(on) if pill then pill.Visible = on end end,
	stop = function() if pill then pill:Destroy(); pill = nil end end,
})

-- STATUS CARD ------------------------------------------------------------------------------------------------------------------------
local statusCard
Features.add({
	id = "statuscard", page = "settings", section = "Interface", name = "Status card", default = true,
	desc = "Ghost / held / holding / aim / toy points / server flags, under the watermark",
	settings = {
		{ key = "pos", type = "toggle", name = "Show position", default = false },
		{ key = "toys", type = "toggle", name = "Show toy points", default = true },
	},
	start = function(cfg)
		statusCard = card(Overlay.gui(), 10)
		U.pad(12, 14, 8, 8).Parent = statusCard
		statusCard.Visible = cfg.enabled
		local l = text(statusCard, 12, "text")
		l.AutomaticSize = Enum.AutomaticSize.XY
		l.Size = UDim2.fromOffset(0, 0)
		l.LineHeight = 1.2
		Scheduler.render("statuscard.place", function()
			if pill and pill.Visible then
				statusCard.AnchorPoint = pill.AnchorPoint
				statusCard.Position = pill.Position + UDim2.fromOffset(0, pill.AbsoluteSize.Y + 6)
			else
				statusCard.AnchorPoint, statusCard.Position = Vector2.zero, UDim2.fromOffset(16, 62)
			end
		end, 10)
		Scheduler.heartbeat("statuscard", function()
			if not cfg.enabled then return end
			local dim = U.hex(Theme.c.sub)
			local acc = U.hex(Theme.c.accent)
			local function row(k, v) return ('<font color="#%s">%s</font>  %s'):format(dim, k, v) end
			local Ghost = __import("player/ghost")
			local Protect = __import("player/protect")
			local Net = __import("game/net")
			local Hand = __import("fling/hand")
			local lines = {}
			local st = {}
			if Ghost.active() then st[#st + 1] = ('<font color="#%s">ghost</font>'):format(acc) end
			if Net.isHeld() or Protect.grabbed then st[#st + 1] = '<font color="#ff5c6e">held</font>' end
			lines[#lines + 1] = row("State", #st > 0 and table.concat(st, " · ") or "normal")
			local held = Hand.anyHeld()
			if held then lines[#lines + 1] = row("Holding", held.Name) end
			local okA, Aim = pcall(__import, "aim/aim")
			if okA and Aim and Aim.target then lines[#lines + 1] = row("Aim", ('<font color="#%s">%s</font>'):format(acc, Aim.target.plr.DisplayName)) end
			lines[#lines + 1] = row("Reach", Net.reach() .. " studs")
			if cfg.toys then
				local u, cap = __import("game/toydata").limit()
				if u and cap then lines[#lines + 1] = row("Toys", ("%s / %s pts"):format(u, cap)) end
			end
			if Protect.corrections and Protect.corrections.count > 0 then
				lines[#lines + 1] = row("Flags", ('<font color="#ff9646">%d</font>  %s'):format(Protect.corrections.count, Protect.corrections.last))
			end
			if cfg.pos then
				local r = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
				if r then
					local p = r.Position
					lines[#lines + 1] = row("XYZ", ("%d  %d  %d"):format(p.X, p.Y, p.Z))
				end
			end
			local t = table.concat(lines, "\n")
			if l.Text ~= t then l.Text = t end
		end, 4)
	end,
	onToggle = function(on) if statusCard then statusCard.Visible = on end end,
	stop = function() if statusCard then statusCard:Destroy(); statusCard = nil end end,
})

-- KEYBINDS ---------------------------------------------------------------------------------------------------------------------------
-- every feature hotkey + every keybind setting that isn't "None"
local function bindings()
	local out = {}
	for _, f in ipairs(Features.list) do
		local c = f.cfg
		if c.hotkey and c.hotkey ~= "None" then
			out[#out + 1] = { name = f.name, key = c.hotkey, on = f.toggle and c.enabled, toggle = f.toggle }
		end
		for _, s in ipairs(f.settings or {}) do
			if s.type == "keybind" and s.key and c[s.key] and c[s.key] ~= "None" then
				local nm = (s.name or ""):gsub(" key$", ""):gsub("^Key$", "")
				out[#out + 1] = { name = f.name .. (nm ~= "" and ("  ·  " .. nm:lower()) or ""), key = c[s.key], on = f.toggle and c.enabled, toggle = f.toggle }
			end
		end
	end
	return out
end
local kb
local KB_ANCHOR, KB_POS = Vector2.new(1, 0.5), UDim2.new(1, -14, 0.5, 0)
local placeKb
Features.add({
	id = "keybindlist", page = "settings", section = "Interface", name = "Keybinds panel", default = true,
	desc = "Your bound keys with on / off state; drag it with the menu open",
	settings = {
		{ key = "onlyOn", type = "toggle", name = "Only features that are on", default = false },
		{ type = "button", name = "Reset position", run = function()
			Config.set("keybindlist", "x", -1); Config.set("keybindlist", "y", -1)
			if placeKb then placeKb() end
		end },
	},
	defaults = { x = -1, y = -1 },
	start = function(cfg)
		kb = card(Overlay.gui(), 10)
		kb.AutomaticSize = Enum.AutomaticSize.Y
		kb.Size = UDim2.fromOffset(230, 0)
		kb.Visible = cfg.enabled
		U.pad(10, 10, 8, 10).Parent = kb
		vlist(kb, 5)
		-- header: icon + title on the left, count badge on the right (manual layout)
		local head = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20), LayoutOrder = 0, Parent = kb })
		local ic = icon(head, 17, 14, 0, "accent")
		ic.Position = UDim2.fromOffset(0, 3)
		local title = text(head, 13, "text", Theme.semi)
		title.Position = UDim2.fromOffset(20, 0)
		title.Size = UDim2.fromOffset(0, 20)
		title.Text = "Keybinds"
		local badge = new("TextLabel", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(24, 16),
			Font = Theme.semi, TextSize = 11, Text = "0", BorderSizePixel = 0, Parent = head }, { U.corner(8) })
		Theme.bind(badge, "BackgroundColor3", "elem"); Theme.bind(badge, "TextColor3", "sub")
		local rows = {}
		placeKb = draggable(kb, "keybindlist", KB_ANCHOR, KB_POS)
		Scheduler.heartbeat("keybindlist", function()
			if not cfg.enabled then return end
			local shown = {}
			for _, b in ipairs(bindings()) do
				if not cfg.onlyOn or b.on then shown[#shown + 1] = b end
			end
			badge.Text = tostring(#shown)
			for i = 1, math.max(#shown, #rows) do
				local b, r = shown[i], rows[i]
				if b and not r then
					r = {}
					r.frame = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = i, Parent = kb })
					r.name = new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(1, -96, 1, 0), Font = Theme.font, TextSize = 12,
						TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = r.frame })
					Theme.bind(r.name, "TextColor3", "text")
					r.key = new("TextLabel", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -38, 0.5, 0), Size = UDim2.fromOffset(52, 18),
						Font = Theme.semi, TextSize = 11, BorderSizePixel = 0, Parent = r.frame }, { U.corner(5) })
					Theme.bind(r.key, "BackgroundColor3", "elem"); Theme.bind(r.key, "TextColor3", "accentText")
					r.sw = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(30, 16), BorderSizePixel = 0,
						Parent = r.frame }, { U.corner(8) })
					r.dot = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Size = UDim2.fromOffset(12, 12), BorderSizePixel = 0, Parent = r.sw }, { U.corner(6) })
					rows[i] = r
				end
				if b then
					r.frame.Visible = true
					r.name.Text = b.name
					r.key.Text = Keys.label(b.key)
					r.sw.Visible = b.toggle == true
					r.sw.BackgroundColor3 = b.on and Theme.c.accent or Theme.c.elem
					r.dot.Position = b.on and UDim2.new(1, -14, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
					r.dot.BackgroundColor3 = b.on and Color3.new(1, 1, 1) or Theme.c.sub
				elseif r then
					r.frame.Visible = false
				end
			end
		end, 6)
	end,
	onToggle = function(on) if kb then kb.Visible = on end end,
	stop = function() if kb then kb:Destroy(); kb = nil end end,
})

-- TARGET CARD ------------------------------------------------------------------------------------------------------------------------
local thumbs = {}
local function thumb(uid)
	local t = thumbs[uid]
	if t ~= nil then return t or nil end
	thumbs[uid] = false
	task.spawn(function()
		local ok, img = pcall(U.Players.GetUserThumbnailAsync, U.Players, uid, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
		thumbs[uid] = ok and img or false
	end)
	return nil
end
local tcard
Features.add({
	id = "targetcard", page = "settings", section = "Interface", name = "Target card", default = true,
	desc = "Avatar, name, distance and state of your target; drag it with the menu open",
	settings = {
		{ type = "button", name = "Reset position", run = function() Config.set("targetcard", "x", -1); Config.set("targetcard", "y", -1) end },
	},
	defaults = { x = -1, y = -1 },
	start = function(cfg)
		tcard = card(Overlay.gui(), 12)
		tcard.Visible = false
		U.pad(8, 14, 8, 8).Parent = tcard
		hlist(tcard, 10)
		local av = new("ImageLabel", { Size = UDim2.fromOffset(44, 44), BorderSizePixel = 0, LayoutOrder = 1, Parent = tcard }, { U.corner(22) })
		Theme.bind(av, "BackgroundColor3", "elem")
		local col = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, LayoutOrder = 2, Parent = tcard })
		vlist(col, 1)
		local nm = text(col, 14, "text", Theme.semi, 1)
		local sub = text(col, 12, "sub", Theme.font, 2)
		local chips = text(col, 11, "text", Theme.semi, 3)
		local place = draggable(tcard, "targetcard", Vector2.new(0.5, 1), UDim2.new(0.5, 0, 1, -120))
		Config.on("targetcard", "x", function() place() end)
		Scheduler.heartbeat("targetcard", function()
			if not cfg.enabled then tcard.Visible = false; return end
			local plr
			local okA, Aim = pcall(__import, "aim/aim")
			if okA and Aim and Aim.target then plr = Aim.target.plr end
			if not plr then
				local n = Config.get("target", "player")
				plr = n and U.Players:FindFirstChild(n) or nil
				if plr == lp then plr = nil end
			end
			local r = plr and plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
			tcard.Visible = r ~= nil
			if not r then return end
			local me = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
			local d = me and (r.Position - me.Position).Magnitude or 0
			nm.Text = plr.DisplayName
			sub.Text = ("@%s  ·  %d studs"):format(plr.Name, d)
			local Net = __import("game/net")
			local F = __import("game/ftap")
			local c = {}
			if F.owns(r) then c[#c + 1] = '<font color="#ffc85a">IN YOUR HANDS</font>'
			elseif Net.heldValue(plr) then c[#c + 1] = '<font color="#ff8c5a">HELD</font>' end
			if Net.ragdolled(plr.Character) then c[#c + 1] = '<font color="#b48cff">RAGDOLL</font>' end
			local okG, Grab = pcall(__import, "fling/grab")
			if okG and Grab and Grab.isFriend(plr) then c[#c + 1] = '<font color="#6ed6a0">FRIEND</font>' end
			if d <= Net.reach() then c[#c + 1] = ('<font color="#%s">IN REACH</font>'):format(U.hex(Theme.c.accent))
			else c[#c + 1] = ('<font color="#%s">OUT OF REACH</font>'):format(U.hex(Theme.c.sub)) end
			chips.Text = table.concat(c, "   ")
			local img = thumb(plr.UserId)
			if img and av.Image ~= img then av.Image = img end
		end, 10)
	end,
	onToggle = function(on) if tcard and not on then tcard.Visible = false end end,
	stop = function() if tcard then tcard:Destroy(); tcard = nil end end,
})

-- MODULE LIST ------------------------------------------------------------------------------------------------------------------------
local listFrame
local HIDE = { watermark = true, activelist = true, statuscard = true, keybindlist = true, targetcard = true }
Features.add({
	id = "activelist", page = "settings", section = "Interface", name = "Module list", default = true,
	desc = "Features that are on, down the right edge",
	settings = {
		{ key = "suffix", type = "toggle", name = "Show live info after the name", default = true },
		{ key = "keys", type = "toggle", name = "Show hotkeys", default = false },
		{ key = "bar", type = "toggle", name = "Accent bar + backing", default = true },
	},
	start = function(cfg)
		listFrame = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 62), Size = UDim2.fromOffset(320, 0),
			AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = cfg.enabled, Parent = Overlay.gui() })
		new("UIListLayout", { Padding = UDim.new(0, 0), HorizontalAlignment = Enum.HorizontalAlignment.Right, SortOrder = Enum.SortOrder.LayoutOrder, Parent = listFrame })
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
					want[f.id] = f.name .. (extra ~= "" and ('<font color="#%s">%s</font>'):format(dim, extra) or "")
					order[#order + 1] = { id = f.id, len = #f.name + #extra }
				end
			end
			table.sort(order, function(a, b) return a.len > b.len end) -- longest on top, the classic staircase
			for id, it in pairs(items) do
				if not want[id] then it.frame:Destroy(); items[id] = nil end
			end
			for i, o in ipairs(order) do
				local it = items[o.id]
				if not it then
					it = {}
					it.frame = new("Frame", { Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, Parent = listFrame })
					Theme.bind(it.frame, "BackgroundColor3", "bg")
					it.lbl = new("TextLabel", { Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, RichText = true,
						Font = Theme.font, TextSize = 13, TextStrokeTransparency = 0.8, TextXAlignment = Enum.TextXAlignment.Right, Parent = it.frame }, { U.pad(8, 9, 0, 0) })
					Theme.bind(it.lbl, "TextColor3", "text")
					it.bar = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0, 2, 1, 0), BorderSizePixel = 0, Parent = it.frame })
					Theme.bind(it.bar, "BackgroundColor3", "accent")
					items[o.id] = it
				end
				it.frame.LayoutOrder = i
				it.bar.Visible = cfg.bar
				it.frame.BackgroundTransparency = cfg.bar and 0.4 or 1
				if it.lbl.Text ~= want[o.id] then it.lbl.Text = want[o.id] end
			end
		end, 4)
	end,
	onToggle = function(on) if listFrame then listFrame.Visible = on end end,
	stop = function() if listFrame then listFrame:Destroy(); listFrame = nil end end,
})

Features.onUnload(function()
	for _, c in ipairs(dragConns) do c:Disconnect() end
end)

return Hud
