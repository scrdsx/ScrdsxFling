-- Setting controls for the settings drawer. Controls.build(parent, spec, section, ctx) makes one control bound to Config[section][spec.key]:
--   toggle   { key, type = "toggle", name }
--   slider   { key, type = "slider", name, min, max, step, suffix }
--   choice   { key, type = "choice", name, options = {..} or function() return {..} end }
--   keybind  { key, type = "keybind", name }
--   color    { key, type = "color", name }
--   text     { key, type = "text", name, placeholder }
--   chips    { type = "chips", name, keys = { {key, label}, .. } }   (a row of on/off pills)
--   button   { type = "button", name, run = function(cfg, ctx) end, danger }
--   info     { type = "info", name, get = function(cfg) return "text" end }   (refreshed while the drawer shows it)
--   header   { type = "header", name }
-- Every control follows Config changes made elsewhere (profile load, hotkeys), so the UI never shows a stale value.
local U = __import("core/util")
local Config = __import("core/config")
local Keys = __import("core/keys")
local Theme = __import("ui/theme")

local new, corner, tween = U.new, U.corner, U.tween
local Controls = {}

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

local function hoverable(btn, idle, hot)
	btn.MouseEnter:Connect(function() tween(btn, 0.12, { BackgroundColor3 = Theme.c[hot] }) end)
	btn.MouseLeave:Connect(function() tween(btn, 0.12, { BackgroundColor3 = Theme.c[idle] }) end)
end

-- SWITCH (also used by the feature rows) --------------------------------------------------------------------------------------------
function Controls.switch(parent, pos, anchor)
	-- Herbata's pill switch: 36x18, track lifts to the accent when on, knob grey -> white
	local track = new("TextButton", { Size = UDim2.fromOffset(36, 18), Position = pos, AnchorPoint = anchor or Vector2.zero, AutoButtonColor = false,
		Text = "", BorderSizePixel = 0, Parent = parent }, { corner(9) })
	local st = U.stroke(Theme.c.stroke); st.Parent = track
	local knob = new("Frame", { Size = UDim2.fromOffset(12, 12), Position = UDim2.fromOffset(3, 3), BorderSizePixel = 0, Parent = track }, { corner(6) })
	local on = false
	local sw = { button = track }
	local function paint(animate)
		local tc = on and Theme.c.accent or Theme.c.elem
		local kc = on and Color3.new(1, 1, 1) or Theme.c.knobOff
		local kp = on and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3)
		st.Color = on and Theme.c.strokeHi or Theme.c.stroke
		if animate then
			tween(track, 0.16, { BackgroundColor3 = tc }); tween(knob, 0.16, { BackgroundColor3 = kc, Position = kp })
		else
			track.BackgroundColor3, knob.BackgroundColor3, knob.Position = tc, kc, kp
		end
	end
	function sw.set(v, animate) on = v == true; paint(animate) end
	Theme.onChange(function() paint(false) end)
	paint(false)
	return sw
end

-- TOGGLE -----------------------------------------------------------------------------------------------------------------------------
local function toggle(parent, spec, sec)
	local f = row(parent, 28)
	local l = label(f, spec.name, 13, "text"); l.Size = UDim2.new(1, -46, 1, 0)
	local sw = Controls.switch(f, UDim2.new(1, 0, 0.5, 0), Vector2.new(1, 0.5))
	sw.set(Config.get(sec, spec.key))
	sw.button.MouseButton1Click:Connect(function() Config.set(sec, spec.key, not Config.get(sec, spec.key)) end)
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
	local f = row(parent, 40)
	local l = label(f, spec.name, 13, "text"); l.Size = UDim2.new(1, -80, 0, 18)
	local val = new("TextBox", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.fromOffset(76, 18), BackgroundTransparency = 1,
		Font = Theme.semi, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Right, ClearTextOnFocus = false, Text = "", Parent = f })
	Theme.bind(val, "TextColor3", "accentText")
	local hit = new("TextButton", { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1, Text = "", Parent = f })
	local track = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.new(1, 0, 0, 3), BorderSizePixel = 0, Parent = hit }, { corner(2) })
	Theme.bind(track, "BackgroundColor3", "elem")
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BorderSizePixel = 0, Parent = track }, { corner(2) })
	Theme.bind(fill, "BackgroundColor3", "accent")
	local knob = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(12, 12), BorderSizePixel = 0, Parent = track }, { corner(6) })
	knob.BackgroundColor3 = Color3.new(1, 1, 1)

	local function show(v)
		local a = mx > mn and (v - mn) / (mx - mn) or 0
		a = math.clamp(a, 0, 1)
		fill.Size = UDim2.fromScale(a, 1)
		knob.Position = UDim2.fromScale(a, 0.5)
		if not val:IsFocused() then val.Text = fmt(v, step, spec.suffix) end
	end
	local function setFromAlpha(a)
		local v = mn + math.clamp(a, 0, 1) * (mx - mn)
		v = math.clamp(U.round(v, step), mn, mx)
		Config.set(sec, spec.key, v)
	end
	local dragging = false
	local function fromX(x) setFromAlpha((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1)) end
	hit.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = true; fromX(i.Position.X)
			tween(knob, 0.1, { Size = UDim2.fromOffset(14, 14) })
		end
	end)
	ctx.give(U.UIS.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then fromX(i.Position.X) end
	end))
	ctx.give(U.UIS.InputEnded:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) then
			dragging = false
			tween(knob, 0.1, { Size = UDim2.fromOffset(12, 12) })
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

local function segmented(parent, spec, sec, opts)
	local f = row(parent, 50)
	local l = label(f, spec.name, 13, "text"); l.Size = UDim2.new(1, 0, 0, 18)
	local bar = new("Frame", { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, 0, 0, 28), BorderSizePixel = 0, Parent = f }, { corner(6), U.pad(2, 2, 2, 2) })
	Theme.bind(bar, "BackgroundColor3", "elem")
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 2), Parent = bar })
	local btns = {}
	local function paint()
		local cur = Config.get(sec, spec.key)
		for o, b in pairs(btns) do
			local on = o == cur
			b.BackgroundTransparency = on and 0 or 1
			b.TextColor3 = on and Theme.c.accentText or Theme.c.sub
		end
	end
	for _, o in ipairs(opts) do
		local b = new("TextButton", { Size = UDim2.new(1 / #opts, -2 * (#opts - 1) / #opts, 1, 0), AutoButtonColor = false, Text = o, Font = Theme.semi,
			TextSize = 12, BorderSizePixel = 0, Parent = bar }, { corner(5) })
		Theme.bind(b, "BackgroundColor3", "accentSoft")
		b.MouseButton1Click:Connect(function() Config.set(sec, spec.key, o) end)
		btns[o] = b
	end
	Config.on(sec, spec.key, paint)
	Theme.onChange(paint)
	paint()
	return f
end

-- long lists (the toy catalog is 220 entries) get a search box and a scrolling list capped at ~10 rows.
-- spec.label(value) -> display text (optional); the stored value stays the raw option.
local function dropdown(parent, spec, sec)
	local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 50), AutomaticSize = Enum.AutomaticSize.Y, Parent = parent })
	new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = f })
	local l = label(f, spec.name, 13, "text"); l.Size = UDim2.new(1, 0, 0, 18); l.LayoutOrder = 1
	local head = new("TextButton", { Size = UDim2.new(1, 0, 0, 28), AutoButtonColor = false, Text = "", BorderSizePixel = 0, LayoutOrder = 2, Parent = f }, { corner(6) })
	Theme.bind(head, "BackgroundColor3", "elem")
	hoverable(head, "elem", "hover")
	local cur = label(head, "", 13, "text"); cur.Position = UDim2.fromOffset(10, 0); cur.Size = UDim2.new(1, -34, 1, 0)
	cur.TextTruncate = Enum.TextTruncate.AtEnd
	local arrow = label(head, "▾", 13, "sub", Theme.semi, Enum.TextXAlignment.Center); arrow.AnchorPoint = Vector2.new(1, 0)
	arrow.Position = UDim2.new(1, -4, 0, 0); arrow.Size = UDim2.fromOffset(24, 28)
	local box = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BorderSizePixel = 0, Visible = false, LayoutOrder = 3,
		Parent = f }, { corner(6), U.pad(3, 3, 3, 3) })
	Theme.bind(box, "BackgroundColor3", "panel")
	local st = U.stroke(Theme.c.stroke); st.Parent = box; Theme.bind(st, "Color", "stroke")
	new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder, Parent = box })
	local search = new("TextBox", { Size = UDim2.new(1, 0, 0, 26), BorderSizePixel = 0, Font = Theme.font, TextSize = 12, ClearTextOnFocus = false,
		PlaceholderText = "search...", Text = "", TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 1, Visible = false, Parent = box },
		{ corner(5), U.pad(8, 8, 0, 0) })
	Theme.bind(search, "BackgroundColor3", "elem"); Theme.bind(search, "TextColor3", "text"); Theme.bind(search, "PlaceholderColor3", "dim")
	local list = new("ScrollingFrame", { Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y, LayoutOrder = 2, Parent = box })
	Theme.bind(list, "ScrollBarImageColor3", "strokeHi")
	local lay = new("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
	local function text(o) return spec.label and tostring(spec.label(o)) or tostring(o) end

	local function fill()
		for _, c in ipairs(list:GetChildren()) do if c:IsA("GuiObject") then c:Destroy() end end
		local value = Config.get(sec, spec.key)
		local opts = optionsOf(spec)
		search.Visible = #opts > 12
		local q = search.Text:lower()
		local n = 0
		for _, o in ipairs(opts) do
			local t = text(o)
			if q == "" or t:lower():find(q, 1, true) or tostring(o):lower():find(q, 1, true) then
				n = n + 1
				local b = new("TextButton", { Size = UDim2.new(1, -4, 0, 26), AutoButtonColor = false, Text = "", BorderSizePixel = 0, LayoutOrder = n, Parent = list }, { corner(5) })
				b.BackgroundColor3 = o == value and Theme.c.accentSoft or Theme.c.panel
				hoverable(b, o == value and "accentSoft" or "panel", "hover")
				local tl = label(b, t, 13, o == value and "accentText" or "text"); tl.Position = UDim2.fromOffset(8, 0); tl.Size = UDim2.new(1, -16, 1, 0)
				tl.TextTruncate = Enum.TextTruncate.AtEnd
				b.MouseButton1Click:Connect(function() Config.set(sec, spec.key, o); box.Visible = false; arrow.Text = "▾" end)
			end
		end
		if n == 0 then
			local e = label(list, "  (nothing here)", 12, "dim"); e.Size = UDim2.new(1, 0, 0, 24)
		end
		list.Size = UDim2.new(1, 0, 0, math.min(math.max(n, 1), 10) * 27)
	end
	search:GetPropertyChangedSignal("Text"):Connect(function() if box.Visible then fill() end end)
	head.MouseButton1Click:Connect(function()
		if box.Visible then box.Visible = false; arrow.Text = "▾"; return end
		search.Text = ""
		fill()
		box.Visible = true; arrow.Text = "▴"
	end)
	local _ = lay
	local function show(v) cur.Text = v == nil and "" or text(v) end
	Config.on(sec, spec.key, show)
	show(Config.get(sec, spec.key))
	return f
end

local function choice(parent, spec, sec)
	local opts = type(spec.options) == "table" and spec.options or nil
	if opts and #opts <= 3 then
		local total = 0
		for _, o in ipairs(opts) do total = total + #o end
		if total <= 22 then return segmented(parent, spec, sec, opts) end
	end
	return dropdown(parent, spec, sec)
end

-- KEYBIND ----------------------------------------------------------------------------------------------------------------------------
local function keybind(parent, spec, sec, ctx)
	local f = row(parent, 28)
	local l = label(f, spec.name, 13, "text"); l.Size = UDim2.new(1, -96, 1, 0)
	local b = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(88, 24), AutoButtonColor = false,
		Font = Theme.semi, TextSize = 12, Text = "", BorderSizePixel = 0, Parent = f }, { corner(5) })
	Theme.bind(b, "BackgroundColor3", "elem")
	hoverable(b, "elem", "hover")
	local listening, conn = false, nil
	local function show(v)
		if listening then return end
		b.Text = v == "None" and "none" or Keys.label(v)
		b.TextColor3 = v == "None" and Theme.c.dim or Theme.c.text
	end
	b.MouseButton1Click:Connect(function()
		if listening then return end
		listening = true
		b.Text = "press a key"; b.TextColor3 = Theme.c.accentText
		ctx.capturing(true)
		task.wait() -- skip the click that opened it
		conn = U.UIS.InputBegan:Connect(function(input)
			local name
			if input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.Backspace then name = "None"
			else name = Keys.fromInput(input) end
			if not name then return end
			conn:Disconnect()
			listening = false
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
	Color3.fromRGB(255, 255, 255), Color3.fromRGB(245, 190, 70), Color3.fromRGB(255, 140, 60), Color3.fromRGB(255, 86, 102),
	Color3.fromRGB(255, 110, 200), Color3.fromRGB(168, 128, 255), Color3.fromRGB(96, 150, 255), Color3.fromRGB(80, 210, 240),
	Color3.fromRGB(80, 220, 160), Color3.fromRGB(170, 230, 90),
}
local function color(parent, spec, sec)
	local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), AutomaticSize = Enum.AutomaticSize.Y, Parent = parent })
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = f })
	local top = row(f, 28); top.LayoutOrder = 1
	local l = label(top, spec.name, 13, "text"); l.Size = UDim2.new(1, -40, 1, 0)
	local sw = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(32, 20), AutoButtonColor = false,
		Text = "", BorderSizePixel = 0, Parent = top }, { corner(5) })
	local swSt = U.stroke(Theme.c.strokeHi); swSt.Parent = sw; Theme.bind(swSt, "Color", "strokeHi")
	local pal = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false, LayoutOrder = 2, Parent = f })
	local grid = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = pal })
	new("UIGridLayout", { CellSize = UDim2.fromOffset(22, 22), CellPadding = UDim2.fromOffset(5, 5), Parent = grid })
	for _, c in ipairs(SWATCHES) do
		local s = new("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = c, BorderSizePixel = 0, Parent = grid }, { corner(5) })
		s.MouseButton1Click:Connect(function() Config.set(sec, spec.key, c) end)
	end
	local hex = new("TextBox", { Position = UDim2.fromOffset(0, 60), Size = UDim2.new(1, 0, 0, 26), BorderSizePixel = 0, Font = Theme.mono, TextSize = 12,
		ClearTextOnFocus = false, PlaceholderText = "#rrggbb", Text = "", Parent = pal }, { corner(5), U.pad(8, 8, 0, 0) })
	Theme.bind(hex, "BackgroundColor3", "elem"); Theme.bind(hex, "TextColor3", "text"); Theme.bind(hex, "PlaceholderColor3", "dim")
	hex.FocusLost:Connect(function()
		local c = U.fromHex(hex.Text)
		if c then Config.set(sec, spec.key, c) end
		hex.Text = "#" .. U.hex(Config.get(sec, spec.key))
	end)
	sw.MouseButton1Click:Connect(function() pal.Visible = not pal.Visible end)
	local function show(c)
		if typeof(c) ~= "Color3" then return end
		sw.BackgroundColor3 = c
		if not hex:IsFocused() then hex.Text = "#" .. U.hex(c) end
	end
	Config.on(sec, spec.key, show)
	show(Config.get(sec, spec.key))
	return f
end

-- TEXT -------------------------------------------------------------------------------------------------------------------------------
local function text(parent, spec, sec)
	local f = row(parent, 50)
	local l = label(f, spec.name, 13, "text"); l.Size = UDim2.new(1, 0, 0, 18)
	local box = new("TextBox", { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, 0, 0, 28), BorderSizePixel = 0, Font = Theme.font, TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false, PlaceholderText = spec.placeholder or "", Text = "", Parent = f }, { corner(6), U.pad(10, 10, 0, 0) })
	Theme.bind(box, "BackgroundColor3", "elem"); Theme.bind(box, "TextColor3", "text"); Theme.bind(box, "PlaceholderColor3", "dim")
	box.FocusLost:Connect(function() Config.set(sec, spec.key, box.Text) end)
	Config.on(sec, spec.key, function(v) if not box:IsFocused() then box.Text = tostring(v or "") end end)
	box.Text = tostring(Config.get(sec, spec.key) or "")
	return f
end

-- CHIPS ------------------------------------------------------------------------------------------------------------------------------
local function chips(parent, spec, sec)
	local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20), AutomaticSize = Enum.AutomaticSize.Y, Parent = parent })
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = f })
	local l = label(f, spec.name, 13, "text"); l.Size = UDim2.new(1, 0, 0, 18); l.LayoutOrder = 1
	local wrap = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2, Parent = f })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Wraps = true, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = wrap })
	for i, k in ipairs(spec.keys) do
		local b = new("TextButton", { Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X, AutoButtonColor = false, Font = Theme.semi, TextSize = 12,
			Text = k[2], BorderSizePixel = 0, LayoutOrder = i, Parent = wrap }, { corner(13), U.pad(12, 12, 0, 0) })
		local st = U.stroke(Theme.c.stroke); st.Parent = b
		local function paint()
			local on = Config.get(sec, k[1]) == true
			b.BackgroundColor3 = on and Theme.c.accentSoft or Theme.c.elem
			b.TextColor3 = on and Theme.c.accentText or Theme.c.sub
			st.Color = on and Theme.c.accentLine or Theme.c.stroke
		end
		b.MouseButton1Click:Connect(function() Config.set(sec, k[1], not Config.get(sec, k[1])) end)
		Config.on(sec, k[1], paint)
		Theme.onChange(paint)
		paint()
	end
	return f
end

-- BUTTON / INFO / HEADER -------------------------------------------------------------------------------------------------------------
local function button(parent, spec, sec, ctx)
	local b = new("TextButton", { Size = UDim2.new(1, 0, 0, 30), AutoButtonColor = false, Font = Theme.semi, TextSize = 13, Text = spec.name,
		BorderSizePixel = 0, Parent = parent }, { corner(6) })
	Theme.bind(b, "BackgroundColor3", "elem")
	Theme.bind(b, "TextColor3", spec.danger and "bad" or "text")
	hoverable(b, "elem", "hover")
	b.MouseButton1Click:Connect(function()
		local ok, err = pcall(spec.run, Config.section(sec), ctx)
		if not ok then ctx.notify(spec.name .. " failed: " .. tostring(err), "bad") end
	end)
	return b
end

-- info row: accent bar on the left, "Name  value" (value refreshed while it's on screen)
local function info(parent, spec, sec, ctx)
	local f = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BorderSizePixel = 0, Parent = parent }, { corner(6), U.pad(12, 10, 7, 7) })
	Theme.bind(f, "BackgroundColor3", "row")
	local bar = new("Frame", { Position = UDim2.new(0, -12, 0, -3), Size = UDim2.new(0, 3, 1, 6), BorderSizePixel = 0, Parent = f }, { corner(2) })
	Theme.bind(bar, "BackgroundColor3", "accent")
	local t = label(f, "", 12, "text", spec.mono and Theme.mono or Theme.font)
	t.Size = UDim2.new(1, 0, 0, 0); t.AutomaticSize = Enum.AutomaticSize.Y; t.TextWrapped = true; t.TextTruncate = Enum.TextTruncate.None
	t.RichText = true; t.TextYAlignment = Enum.TextYAlignment.Top
	ctx.live(function()
		local ok, s = pcall(spec.get, Config.section(sec))
		s = ok and tostring(s or "") or ("error: " .. tostring(s))
		if spec.name then s = ('<font color="#%s">%s:</font>  %s'):format(U.hex(Theme.c.sub), spec.name, s) end
		if t.Text ~= s then t.Text = s end
	end)
	return f
end

local function header(parent, spec)
	local f = row(parent, 22)
	local l = label(f, spec.name:upper(), 11, "dim", Theme.semi); l.Size = UDim2.new(1, 0, 1, 0); l.TextYAlignment = Enum.TextYAlignment.Bottom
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
