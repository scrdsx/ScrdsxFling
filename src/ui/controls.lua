-- Setting controls. Controls.build(parent, spec, section, ctx) makes one control bound to Config[section][spec.key]:
--   toggle   { key, type = "toggle", name }
--   slider   { key, type = "slider", name, min, max, step, suffix }
--   choice   { key, type = "choice", name, options = {..} or function() return {..} end, label = fn(value) -> text }
--   keybind  { key, type = "keybind", name }
--   color    { key, type = "color", name }
--   text     { key, type = "text", name, placeholder }
--   chips    { type = "chips", name, keys = { {key, label}, .. } }   (a row of on/off pills)
--   button   { type = "button", name, run = function(cfg, ctx) end, danger }
--   info     { type = "info", name, get = function(cfg) return "text" end }   (refreshed while it's on screen)
--   header   { type = "header", name }
-- Every control follows Config changes made elsewhere (profile load, hotkeys), so the UI never shows a stale value.
-- Look: Herbata's dark silver. Inputs are 30 tall, radius 8, elem fill + hairline; everything that changes eases.
-- Never give a child a scale height inside an AutomaticSize frame: the frame then grows without end.
local U = __import("core/util")
local Config = __import("core/config")
local Keys = __import("core/keys")
local Theme = __import("ui/theme")

local new, corner, tween = U.new, U.corner, U.tween
local Quint = Enum.EasingStyle.Quint
local Controls = {}

local IN_H, R = 30, 8 -- input height, input corner radius

local function label(parent, text, size, token, font, align)
	local l = new("TextLabel", {
		BackgroundTransparency = 1, Text = text or "", TextSize = size or 13, Font = font or Theme.font,
		TextXAlignment = align or Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = parent,
	})
	Theme.bind(l, "TextColor3", token or "text")
	return l
end
Controls.label = label

local function row(parent, h)
	return new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, h), Parent = parent })
end
local function stroke(parent, token)
	local st = U.stroke(Theme.c[token or "stroke"]); st.Parent = parent
	Theme.bind(st, "Color", token or "stroke")
	return st
end
local function title(parent, text)
	return label(parent, text, 12.5, "text")
end

-- hover: fill eases to `hot`, the hairline brightens
local function hoverable(btn, idle, hot, st)
	btn.MouseEnter:Connect(function()
		tween(btn, 0.15, { BackgroundColor3 = Theme.c[hot] })
		if st then tween(st, 0.15, { Color = Theme.c.strokeHi }) end
	end)
	btn.MouseLeave:Connect(function()
		tween(btn, 0.2, { BackgroundColor3 = Theme.c[idle] })
		if st then tween(st, 0.2, { Color = Theme.c.stroke }) end
	end)
end
-- a small press-in on click
local function pressable(btn)
	local sc = new("UIScale", { Parent = btn })
	btn.MouseButton1Down:Connect(function() tween(sc, 0.08, { Scale = 0.97 }) end)
	btn.MouseButton1Up:Connect(function() tween(sc, 0.16, { Scale = 1 }) end)
	btn.MouseLeave:Connect(function() tween(sc, 0.16, { Scale = 1 }) end)
end

-- SWITCH (also used by the feature rows) --------------------------------------------------------------------------------------------
function Controls.switch(parent, pos, anchor)
	-- pill switch 38x20: track eases to the accent, knob slides across
	local track = new("TextButton", { Size = UDim2.fromOffset(38, 20), Position = pos, AnchorPoint = anchor or Vector2.zero, AutoButtonColor = false,
		Text = "", BorderSizePixel = 0, Parent = parent }, { corner(10) })
	local st = U.stroke(Theme.c.stroke); st.Parent = track
	local knob = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Size = UDim2.fromOffset(14, 14), Position = UDim2.new(0, 3, 0.5, 0), BorderSizePixel = 0,
		Parent = track }, { corner(7) })
	local on = false
	local sw = { button = track }
	local function paint(animate)
		local tc = on and Theme.c.accent or Theme.c.elem
		local kc = on and Theme.c.onAccent or Theme.c.knobOff
		local kp = on and UDim2.new(0, 21, 0.5, 0) or UDim2.new(0, 3, 0.5, 0)
		local sc = on and Theme.c.accent or Theme.c.stroke
		if animate then
			tween(track, 0.2, { BackgroundColor3 = tc }, Quint); tween(knob, 0.2, { BackgroundColor3 = kc, Position = kp }, Quint)
			tween(st, 0.2, { Color = sc })
		else
			track.BackgroundColor3, knob.BackgroundColor3, knob.Position, st.Color = tc, kc, kp, sc
		end
	end
	function sw.set(v, animate) on = v == true; paint(animate) end
	Theme.onChange(function() paint(false) end)
	paint(false)
	return sw
end

-- TOGGLE -----------------------------------------------------------------------------------------------------------------------------
local function toggle(parent, spec, sec)
	local f = row(parent, 26)
	local b = new("TextButton", { Size = UDim2.new(1, -50, 1, 0), BackgroundTransparency = 1, Text = "", Parent = f })
	local l = title(f, spec.name); l.Size = UDim2.new(1, -50, 1, 0)
	local sw = Controls.switch(f, UDim2.new(1, 0, 0.5, 0), Vector2.new(1, 0.5))
	sw.set(Config.get(sec, spec.key))
	local function flip() Config.set(sec, spec.key, not Config.get(sec, spec.key)) end
	sw.button.MouseButton1Click:Connect(flip)
	b.MouseButton1Click:Connect(flip)
	Config.on(sec, spec.key, function(v) sw.set(v, true) end)
	return f
end

-- SLIDER -----------------------------------------------------------------------------------------------------------------------------
local function fmt(v, step, suffix)
	local dec = 0
	if step < 1 then dec = math.min(3, math.ceil(-math.log10(step) - 1e-9)) end
	return (dec > 0 and string.format("%." .. dec .. "f", v) or tostring(math.floor(v + 0.5))) .. (suffix or "")
end

local function slider(parent, spec, sec, ctx)
	local mn, mx, step = spec.min or 0, spec.max or 100, spec.step or 1
	local f = row(parent, 44)
	local l = title(f, spec.name); l.Size = UDim2.new(1, -86, 0, 20)
	-- value pill (type a number into it)
	local pill = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.fromOffset(0, 20),
		AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, Parent = f }, { corner(6), U.pad(7, 7, 0, 0) })
	Theme.bind(pill, "BackgroundColor3", "elem")
	local val = new("TextBox", { Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, Font = Theme.semi, TextSize = 11.5,
		TextXAlignment = Enum.TextXAlignment.Center, ClearTextOnFocus = false, Text = "", Parent = pill })
	Theme.bind(val, "TextColor3", "text")
	local hit = new("TextButton", { Position = UDim2.fromOffset(0, 26), Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1, Text = "", Parent = f })
	local track = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.new(1, 0, 0, 4), BorderSizePixel = 0, Parent = hit },
		{ corner(2) })
	Theme.bind(track, "BackgroundColor3", "elem")
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BorderSizePixel = 0, Parent = track }, { corner(2) })
	Theme.bind(fill, "BackgroundColor3", "accent")
	local knob = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(14, 14), BorderSizePixel = 0,
		Parent = track }, { corner(7) })
	knob.BackgroundColor3 = Color3.new(1, 1, 1)
	local kst = U.stroke(Color3.new(0, 0, 0), 0.6, 1); kst.Parent = knob

	local dragging = false
	local function show(v)
		local a = mx > mn and (v - mn) / (mx - mn) or 0
		a = math.clamp(a, 0, 1)
		if dragging then
			fill.Size = UDim2.fromScale(a, 1); knob.Position = UDim2.fromScale(a, 0.5)
		else
			tween(fill, 0.18, { Size = UDim2.fromScale(a, 1) }, Quint); tween(knob, 0.18, { Position = UDim2.fromScale(a, 0.5) }, Quint)
		end
		if not val:IsFocused() then val.Text = fmt(v, step, spec.suffix) end
	end
	local function setFromAlpha(a)
		local v = mn + math.clamp(a, 0, 1) * (mx - mn)
		v = math.clamp(U.round(v, step), mn, mx)
		Config.set(sec, spec.key, v)
	end
	local function fromX(x) setFromAlpha((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1)) end
	hit.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = true; fromX(i.Position.X)
			tween(knob, 0.12, { Size = UDim2.fromOffset(17, 17) }, Quint)
		end
	end)
	hit.MouseEnter:Connect(function() if not dragging then tween(knob, 0.12, { Size = UDim2.fromOffset(16, 16) }, Quint) end end)
	hit.MouseLeave:Connect(function() if not dragging then tween(knob, 0.15, { Size = UDim2.fromOffset(14, 14) }, Quint) end end)
	ctx.give(U.UIS.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then fromX(i.Position.X) end
	end))
	ctx.give(U.UIS.InputEnded:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) then
			dragging = false
			tween(knob, 0.15, { Size = UDim2.fromOffset(14, 14) }, Quint)
		end
	end))
	val.FocusLost:Connect(function()
		local n = tonumber((val.Text:gsub("[^%d%.%-]", "")))
		if n then Config.set(sec, spec.key, math.clamp(U.round(n, step), mn, mx)) end
		show(Config.get(sec, spec.key))
	end)
	Config.on(sec, spec.key, show)
	show(Config.get(sec, spec.key))
	return f
end

-- CHOICE: segmented pills for up to 3 short options, a dropdown otherwise ------------------------------------------------------------
local function optionsOf(spec)
	local o = spec.options
	if type(o) == "function" then o = o() end
	return type(o) == "table" and o or {}
end

-- segmented: one highlight slides between the options
local function segmented(parent, spec, sec, opts)
	local f = row(parent, 24 + IN_H)
	local l = title(f, spec.name); l.Size = UDim2.new(1, 0, 0, 20)
	local bar = new("Frame", { Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 0, IN_H), BorderSizePixel = 0, Parent = f }, { corner(R) })
	Theme.bind(bar, "BackgroundColor3", "elem")
	stroke(bar)
	local n = #opts
	local sel = new("Frame", { Position = UDim2.new(0, 3, 0, 3), Size = UDim2.new(1 / n, -6, 1, -6), BorderSizePixel = 0, Parent = bar }, { corner(R - 2) })
	Theme.bind(sel, "BackgroundColor3", "hover")
	stroke(sel, "strokeHi")
	local btns = {}
	local function paint(animate)
		local cur = Config.get(sec, spec.key)
		for i, o in ipairs(opts) do
			local on = o == cur
			tween(btns[o], animate and 0.18 or 0, { TextColor3 = on and Theme.c.text or Theme.c.sub })
			if on then
				local pos = UDim2.new((i - 1) / n, 3, 0, 3)
				if animate then tween(sel, 0.25, { Position = pos }, Quint) else sel.Position = pos end
			end
		end
	end
	for i, o in ipairs(opts) do
		local b = new("TextButton", { Position = UDim2.new((i - 1) / n, 0, 0, 0), Size = UDim2.new(1 / n, 0, 1, 0), AutoButtonColor = false, Text = o,
			Font = Theme.semi, TextSize = 12, BackgroundTransparency = 1, ZIndex = 2, Parent = bar })
		b.MouseButton1Click:Connect(function() Config.set(sec, spec.key, o) end)
		btns[o] = b
	end
	Config.on(sec, spec.key, function() paint(true) end)
	Theme.onChange(function() paint(false) end)
	paint(false)
	return f
end

-- long lists (the toy catalog is 220 entries) get a search box and a scrolling list capped at 9 rows.
-- spec.label(value) -> display text (optional); the stored value stays the raw option.
local function dropdown(parent, spec, sec)
	local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = parent })
	new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = f })
	local l = title(f, spec.name); l.Size = UDim2.new(1, 0, 0, 20); l.LayoutOrder = 1
	local head = new("TextButton", { Size = UDim2.new(1, 0, 0, IN_H), AutoButtonColor = false, Text = "", BorderSizePixel = 0, LayoutOrder = 2, Parent = f }, { corner(R) })
	Theme.bind(head, "BackgroundColor3", "elem")
	local hst = stroke(head)
	hoverable(head, "elem", "hover", hst)
	local cur = label(head, "", 12.5, "text"); cur.Position = UDim2.fromOffset(11, 0); cur.Size = UDim2.new(1, -40, 1, 0)
	local arrow = label(head, "›", 16, "sub", Theme.semi, Enum.TextXAlignment.Center); arrow.AnchorPoint = Vector2.new(1, 0.5)
	arrow.Position = UDim2.new(1, -6, 0.5, 0); arrow.Size = UDim2.fromOffset(22, 22); arrow.Rotation = 90

	local box = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BorderSizePixel = 0, Visible = false, LayoutOrder = 3,
		Parent = f }, { corner(R), U.pad(4, 4, 4, 4) })
	Theme.bind(box, "BackgroundColor3", "elem")
	stroke(box, "strokeHi")
	new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = box })
	local search = new("TextBox", { Size = UDim2.new(1, 0, 0, 28), BorderSizePixel = 0, Font = Theme.font, TextSize = 12, ClearTextOnFocus = false,
		PlaceholderText = "Search...", Text = "", TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 1, Visible = false, Parent = box },
		{ corner(6), U.pad(9, 9, 0, 0) })
	Theme.bind(search, "BackgroundColor3", "panel"); Theme.bind(search, "TextColor3", "text"); Theme.bind(search, "PlaceholderColor3", "dim")
	local list = new("ScrollingFrame", { Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y, LayoutOrder = 2, Parent = box })
	Theme.bind(list, "ScrollBarImageColor3", "strokeHi")
	new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
	local function text(o) return spec.label and tostring(spec.label(o)) or tostring(o) end
	local ROW = 28

	local function close()
		box.Visible = false
		tween(arrow, 0.2, { Rotation = 90 }, Quint)
		tween(hst, 0.2, { Color = Theme.c.stroke })
	end
	local function fill()
		for _, c in ipairs(list:GetChildren()) do if c:IsA("GuiObject") then c:Destroy() end end
		local value = Config.get(sec, spec.key)
		local opts = optionsOf(spec)
		search.Visible = #opts > 10
		local q = search.Text:lower()
		local n = 0
		for _, o in ipairs(opts) do
			local t = text(o)
			if q == "" or t:lower():find(q, 1, true) or tostring(o):lower():find(q, 1, true) then
				n = n + 1
				local on = o == value
				local b = new("TextButton", { Size = UDim2.new(1, -4, 0, ROW), AutoButtonColor = false, Text = "", BorderSizePixel = 0, LayoutOrder = n,
					BackgroundTransparency = on and 0 or 1, Parent = list }, { corner(6) })
				b.BackgroundColor3 = Theme.c.hover
				b.MouseEnter:Connect(function() tween(b, 0.12, { BackgroundTransparency = 0 }) end)
				b.MouseLeave:Connect(function() if not on then tween(b, 0.15, { BackgroundTransparency = 1 }) end end)
				local tl = label(b, t, 12.5, on and "text" or "sub", on and Theme.semi or Theme.font); tl.Position = UDim2.fromOffset(9, 0)
				tl.Size = UDim2.new(1, -36, 1, 0)
				if on then
					local ck = label(b, "✓", 13, "accent", Theme.semi, Enum.TextXAlignment.Center); ck.AnchorPoint = Vector2.new(1, 0)
					ck.Position = UDim2.new(1, -6, 0, 0); ck.Size = UDim2.fromOffset(20, ROW)
				end
				b.MouseButton1Click:Connect(function() Config.set(sec, spec.key, o); close() end)
			end
		end
		if n == 0 then
			local e = label(list, "Nothing here", 12, "dim", Theme.font, Enum.TextXAlignment.Center); e.Size = UDim2.new(1, 0, 0, ROW)
		end
		list.Size = UDim2.new(1, 0, 0, math.min(math.max(n, 1), 9) * (ROW + 2))
	end
	search:GetPropertyChangedSignal("Text"):Connect(function() if box.Visible then fill() end end)
	head.MouseButton1Click:Connect(function()
		if box.Visible then close(); return end
		search.Text = ""
		fill()
		box.Visible = true
		tween(arrow, 0.2, { Rotation = 270 }, Quint)
		tween(hst, 0.2, { Color = Theme.c.strokeHi })
	end)
	local function show(v) cur.Text = (v == nil or v == "") and "None" or text(v) end
	Config.on(sec, spec.key, show)
	show(Config.get(sec, spec.key))
	return f
end

local function choice(parent, spec, sec)
	local opts = type(spec.options) == "table" and spec.options or nil
	if opts and #opts <= 3 then
		local total = 0
		for _, o in ipairs(opts) do total = total + #o end
		if total <= 24 then return segmented(parent, spec, sec, opts) end
	end
	return dropdown(parent, spec, sec)
end

-- KEYBIND ----------------------------------------------------------------------------------------------------------------------------
local function keybind(parent, spec, sec, ctx)
	local f = row(parent, 28)
	local l = title(f, spec.name); l.Size = UDim2.new(1, -110, 1, 0)
	local b = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(0, 26),
		AutomaticSize = Enum.AutomaticSize.X, AutoButtonColor = false, Font = Theme.semi, TextSize = 11.5, Text = "", BorderSizePixel = 0, Parent = f },
		{ corner(7), U.pad(11, 11, 0, 0) })
	new("UISizeConstraint", { MinSize = Vector2.new(64, 26), Parent = b })
	Theme.bind(b, "BackgroundColor3", "elem")
	local st = stroke(b)
	hoverable(b, "elem", "hover", st)
	local listening, conn = false, nil
	local function show(v)
		if listening then return end
		b.Text = v == "None" and "None" or Keys.label(v)
		b.TextColor3 = v == "None" and Theme.c.dim or Theme.c.text
	end
	b.MouseButton1Click:Connect(function()
		if listening then return end
		listening = true
		b.Text = "Press a key..."; b.TextColor3 = Theme.c.accentText
		tween(st, 0.15, { Color = Theme.c.accent })
		ctx.capturing(true)
		task.wait() -- skip the click that opened it
		conn = U.UIS.InputBegan:Connect(function(input)
			local name
			if input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.Backspace then name = "None"
			else name = Keys.fromInput(input) end
			if not name then return end
			conn:Disconnect()
			listening = false
			tween(st, 0.2, { Color = Theme.c.stroke })
			Config.set(sec, spec.key, name)
			show(name)
			task.delay(0.1, function() ctx.capturing(false) end)
		end)
	end)
	Config.on(sec, spec.key, show)
	show(Config.get(sec, spec.key))
	return f
end

-- COLOR ------------------------------------------------------------------------------------------------------------------------------
local SWATCHES = {
	Color3.fromRGB(255, 255, 255), Color3.fromRGB(194, 200, 210), Color3.fromRGB(245, 190, 70), Color3.fromRGB(255, 140, 60),
	Color3.fromRGB(255, 86, 102), Color3.fromRGB(255, 110, 200), Color3.fromRGB(168, 128, 255), Color3.fromRGB(96, 150, 255),
	Color3.fromRGB(80, 210, 240), Color3.fromRGB(80, 220, 160), Color3.fromRGB(170, 230, 90),
}
local function color(parent, spec, sec)
	local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = parent })
	new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = f })
	local top = row(f, 26); top.LayoutOrder = 1
	local l = title(top, spec.name); l.Size = UDim2.new(1, -50, 1, 0)
	local sw = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(40, 22), AutoButtonColor = false,
		Text = "", BorderSizePixel = 0, Parent = top }, { corner(7) })
	stroke(sw, "strokeHi")
	pressable(sw)
	local pal = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false, LayoutOrder = 2, Parent = f })
	new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = pal })
	local grid = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1, Parent = pal })
	new("UIGridLayout", { CellSize = UDim2.fromOffset(24, 24), CellPadding = UDim2.fromOffset(6, 6), Parent = grid })
	local rings = {}
	for _, c in ipairs(SWATCHES) do
		local s = new("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = c, BorderSizePixel = 0, Parent = grid }, { corner(12) })
		local ring = U.stroke(Color3.new(1, 1, 1), 1, 2); ring.Parent = s
		rings[#rings + 1] = { ring = ring, c = c }
		s.MouseButton1Click:Connect(function() Config.set(sec, spec.key, c) end)
	end
	local hex = new("TextBox", { Size = UDim2.new(1, 0, 0, IN_H), BorderSizePixel = 0, Font = Theme.mono, TextSize = 12, LayoutOrder = 2,
		ClearTextOnFocus = false, PlaceholderText = "#rrggbb", Text = "", Parent = pal }, { corner(R), U.pad(10, 10, 0, 0) })
	Theme.bind(hex, "BackgroundColor3", "elem"); Theme.bind(hex, "TextColor3", "text"); Theme.bind(hex, "PlaceholderColor3", "dim")
	stroke(hex)
	hex.FocusLost:Connect(function()
		local c = U.fromHex(hex.Text)
		if c then Config.set(sec, spec.key, c) end
		hex.Text = "#" .. U.hex(Config.get(sec, spec.key))
	end)
	sw.MouseButton1Click:Connect(function() pal.Visible = not pal.Visible end)
	local function show(c)
		if typeof(c) ~= "Color3" then return end
		tween(sw, 0.18, { BackgroundColor3 = c })
		for _, r in ipairs(rings) do
			tween(r.ring, 0.15, { Transparency = U.hex(r.c) == U.hex(c) and 0 or 1 })
		end
		if not hex:IsFocused() then hex.Text = "#" .. U.hex(c) end
	end
	Config.on(sec, spec.key, show)
	show(Config.get(sec, spec.key))
	return f
end

-- TEXT -------------------------------------------------------------------------------------------------------------------------------
local function text(parent, spec, sec)
	local f = row(parent, 24 + IN_H)
	local l = title(f, spec.name); l.Size = UDim2.new(1, 0, 0, 20)
	local box = new("TextBox", { Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 0, IN_H), BorderSizePixel = 0, Font = Theme.font, TextSize = 12.5,
		TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false, PlaceholderText = spec.placeholder or "", Text = "", Parent = f },
		{ corner(R), U.pad(11, 11, 0, 0) })
	Theme.bind(box, "BackgroundColor3", "elem"); Theme.bind(box, "TextColor3", "text"); Theme.bind(box, "PlaceholderColor3", "dim")
	local st = stroke(box)
	box.Focused:Connect(function() tween(st, 0.15, { Color = Theme.c.accent }) end)
	box.FocusLost:Connect(function()
		tween(st, 0.2, { Color = Theme.c.stroke })
		Config.set(sec, spec.key, box.Text)
	end)
	Config.on(sec, spec.key, function(v) if not box:IsFocused() then box.Text = tostring(v or "") end end)
	box.Text = tostring(Config.get(sec, spec.key) or "")
	return f
end

-- CHIPS ------------------------------------------------------------------------------------------------------------------------------
local function chips(parent, spec, sec)
	local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = parent })
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = f })
	local l = title(f, spec.name); l.Size = UDim2.new(1, 0, 0, 20); l.LayoutOrder = 1
	local wrap = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2, Parent = f })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Wraps = true, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = wrap })
	for i, k in ipairs(spec.keys) do
		local b = new("TextButton", { Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X, AutoButtonColor = false, Font = Theme.semi, TextSize = 11.5,
			Text = k[2], BorderSizePixel = 0, LayoutOrder = i, Parent = wrap }, { corner(13), U.pad(12, 12, 0, 0) })
		local st = U.stroke(Theme.c.stroke); st.Parent = b
		pressable(b)
		local function paint(animate)
			local on = Config.get(sec, k[1]) == true
			local t = animate and 0.18 or 0
			tween(b, t, { BackgroundColor3 = on and Theme.c.accentSoft or Theme.c.elem, TextColor3 = on and Theme.c.text or Theme.c.sub })
			tween(st, t, { Color = on and Theme.c.accentLine or Theme.c.stroke })
		end
		b.MouseButton1Click:Connect(function() Config.set(sec, k[1], not Config.get(sec, k[1])) end)
		Config.on(sec, k[1], function() paint(true) end)
		Theme.onChange(function() paint(false) end)
		paint(false)
	end
	return f
end

-- BUTTON / INFO / HEADER -------------------------------------------------------------------------------------------------------------
local function button(parent, spec, sec, ctx)
	local b = new("TextButton", { Size = UDim2.new(1, 0, 0, 32), AutoButtonColor = false, Font = Theme.semi, TextSize = 12.5, Text = spec.name,
		TextTruncate = Enum.TextTruncate.AtEnd, BorderSizePixel = 0, Parent = parent }, { corner(R), U.pad(8, 8, 0, 0) })
	Theme.bind(b, "BackgroundColor3", "elem")
	Theme.bind(b, "TextColor3", spec.danger and "bad" or "text")
	local st = stroke(b)
	hoverable(b, "elem", "hover", st)
	pressable(b)
	b.MouseButton1Click:Connect(function()
		local ok, err = pcall(spec.run, Config.section(sec), ctx)
		if not ok then ctx.notify(spec.name .. " failed: " .. tostring(err), "bad") end
	end)
	return b
end

-- info row: small accent bar, "Name   value" (value refreshed while it's on screen)
local function info(parent, spec, sec, ctx)
	local f = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BorderSizePixel = 0, Parent = parent },
		{ corner(R), U.pad(14, 10, 8, 8) })
	Theme.bind(f, "BackgroundColor3", "elem")
	local bar = new("Frame", { Position = UDim2.new(0, -8, 0, 1), Size = UDim2.fromOffset(2, 14), BorderSizePixel = 0, Parent = f }, { corner(1) })
	Theme.bind(bar, "BackgroundColor3", "accent")
	local t = label(f, "", 12, "text", spec.mono and Theme.mono or Theme.font)
	t.Size = UDim2.new(1, 0, 0, 0); t.AutomaticSize = Enum.AutomaticSize.Y; t.TextWrapped = true; t.TextTruncate = Enum.TextTruncate.None
	t.RichText = true; t.TextYAlignment = Enum.TextYAlignment.Top
	ctx.live(function()
		local ok, s = pcall(spec.get, Config.section(sec))
		s = ok and tostring(s or "") or ("error: " .. tostring(s))
		if spec.name then s = ('<font color="#%s">%s</font>   %s'):format(U.hex(Theme.c.sub), spec.name, s) end
		if t.Text ~= s then t.Text = s end
	end)
	return f
end

local function header(parent, spec)
	local f = row(parent, 24)
	local l = label(f, spec.name:upper(), 10.5, "dim", Theme.semi); l.Size = UDim2.new(0, 0, 1, 0); l.AutomaticSize = Enum.AutomaticSize.X
	l.TextYAlignment = Enum.TextYAlignment.Bottom; l.TextTruncate = Enum.TextTruncate.None
	local line = new("Frame", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, 0, 1, -6), Size = UDim2.new(1, -(#spec.name * 7 + 18), 0, 1),
		BorderSizePixel = 0, Parent = f })
	Theme.bind(line, "BackgroundColor3", "stroke")
	return f
end

local BUILD = { toggle = toggle, slider = slider, choice = choice, keybind = keybind, color = color, text = text, chips = chips,
	button = button, info = info, header = header }

function Controls.build(parent, spec, sec, ctx)
	local fn = BUILD[spec.type]
	assert(fn, "unknown control type " .. tostring(spec.type))
	return fn(parent, spec, sec, ctx)
end

return Controls
