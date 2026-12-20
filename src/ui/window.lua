-- The menu. Layout:
--   header   logo, "Scrdsx" over "FLING THINGS AND PEOPLE", search in the middle, "N active", version pill (accent), minimise, close
--   sidebar  filled pill tabs with icons; the open tab is an accent gradient. Account block at the bottom.
--   content  two columns of section cards. A card = accent bar + section title, then one row per feature:
--            name, live status, hotkey chip, chevron (settings), switch. Click the row to toggle, the chevron (or right click) to
--            open its settings right under it. A hint line at the bottom shows what the hovered feature does.
--   search   matches across every tab, grouped by tab.
-- Toasts sit bottom-centre.
local U = __import("core/util")
local Config = __import("core/config")
local Maid = __import("core/maid")
local Keys = __import("core/keys")
local Theme = __import("ui/theme")
local Controls = __import("ui/controls")
local Icons = __import("core/icons")
local Logo = __import("core/logo")

local new, corner, tween, pad = U.new, U.corner, U.tween, U.pad
local label = Controls.label

local HEAD, SIDE, GAP = 54, 196, 12
local ROW_H = 34

local Window = {}
Window.__index = Window

local function hair(parent, props)
	local f = new("Frame", props or {})
	f.BorderSizePixel = 0
	f.Parent = parent
	Theme.bind(f, "BackgroundColor3", "stroke")
	return f
end
local function stroke(parent, token, transp)
	local st = U.stroke(Theme.c[token or "stroke"], transp); st.Parent = parent
	Theme.bind(st, "Color", token or "stroke")
	return st
end
local function icon(parent, index, size, pos, token)
	local ok, img = pcall(Icons.Make, parent, index, size, pos)
	if ok and img then Theme.bind(img, "ImageColor3", token or "sub"); return img end
	return nil
end
local function vlist(parent, padding)
	return new("UIListLayout", { Padding = UDim.new(0, padding or 0), SortOrder = Enum.SortOrder.LayoutOrder, Parent = parent })
end
-- accent gradient (top-left a little brighter -> bottom-right a little darker)
local function accentFill(f)
	local g = new("UIGradient", { Rotation = 25, Parent = f })
	local function paint()
		local a = Theme.c.accent
		g.Color = ColorSequence.new(a:Lerp(Color3.new(1, 1, 1), 0.12), a:Lerp(Color3.new(0, 0, 0), 0.22))
	end
	paint()
	Theme.onChange(paint)
	return g
end

function Window.new(opts)
	local self = setmetatable({
		maid = Maid.new(), pages = {}, pageById = {}, cards = {}, current = nil, query = "", visible = true, capturing = false,
		scale = 1, userScale = 1,
	}, Window)
	local maid = self.maid

	local gui = maid:give(U.screen(50))
	self.gui = gui
	self.backdrop = new("Frame", { Name = "Dim", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.55,
		BorderSizePixel = 0, ZIndex = 0, Parent = gui })
	local holder = new("Frame", { Name = "Root", Size = UDim2.fromOffset(940, 600), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1, Parent = gui })
	self.holder = holder
	self.uiScale = new("UIScale", { Parent = holder })
	new("TextButton", { Modal = true, BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Parent = holder })

	for i = 1, 3 do
		new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 5), Size = UDim2.new(1, i * 10, 1, i * 10),
			BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.8 + i * 0.05, BorderSizePixel = 0, ZIndex = 0, Parent = holder }, { corner(16 + i * 4) })
	end
	local root = new("Frame", { Name = "Window", Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, ClipsDescendants = true, Parent = holder }, { corner(16) })
	Theme.bind(root, "BackgroundColor3", "bg")
	stroke(root, "accentLine", 0.35)
	self.root = root

	self:_buildHeader(opts)
	self:_buildSidebar()
	self:_buildContent()
	self:_bindDrag()
	self:_autoScale()

	maid:give(task.spawn(function()
		while true do
			task.wait(0.25)
			if self.visible then self:_tick() end
		end
	end))
	return self
end

-- HEADER -----------------------------------------------------------------------------------------------------------------------------
local function headButton(parent, txt, x, onClick)
	local b = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, x, 0.5, 0), Size = UDim2.fromOffset(30, 30), AutoButtonColor = false,
		Text = "", BorderSizePixel = 0, Parent = parent }, { corner(8) })
	Theme.bind(b, "BackgroundColor3", "panel")
	stroke(b)
	local t = label(b, txt, 16, "sub", Theme.font, Enum.TextXAlignment.Center); t.Size = UDim2.fromScale(1, 1)
	b.MouseEnter:Connect(function() tween(b, 0.12, { BackgroundColor3 = Theme.c.hover }); t.TextColor3 = Theme.c.text end)
	b.MouseLeave:Connect(function() tween(b, 0.12, { BackgroundColor3 = Theme.c.panel }); t.TextColor3 = Theme.c.sub end)
	b.MouseButton1Click:Connect(onClick)
	return b
end

function Window:_buildHeader(opts)
	local head = new("Frame", { Size = UDim2.new(1, 0, 0, HEAD), BackgroundTransparency = 1, Parent = self.root })
	self.head = head
	Logo.Make(head, 30, UDim2.fromOffset(16, 12))
	local name = label(head, "Scrdsx", 18, "text", Theme.bold); name.Position = UDim2.fromOffset(54, 9); name.Size = UDim2.fromOffset(150, 22)
	local sub = label(head, "FLING THINGS AND PEOPLE", 9.5, "accentText", Theme.semi); sub.Position = UDim2.fromOffset(55, 30); sub.Size = UDim2.fromOffset(180, 12)

	headButton(head, "×", -14, function() self:setVisible(false) end)
	headButton(head, "–", -50, function() self:setVisible(false) end)

	-- version pill in the accent
	local ver = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -88, 0.5, 0), Size = UDim2.fromOffset(0, 30), AutomaticSize = Enum.AutomaticSize.X,
		BorderSizePixel = 0, Parent = head }, { corner(8), pad(10, 12, 0, 0) })
	Theme.bind(ver, "BackgroundColor3", "accentSoft")
	stroke(ver, "accentLine")
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 6), Parent = ver })
	local vi = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(14, 14), Parent = ver })
	icon(vi, 13, 14, UDim2.fromOffset(0, 0), "accent")
	local vl = label(ver, (opts.version or ""):upper(), 11.5, "accentText", Theme.semi); vl.Size = UDim2.fromOffset(0, 30)
	vl.AutomaticSize = Enum.AutomaticSize.X; vl.TextTruncate = Enum.TextTruncate.None

	-- active count
	local act = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -196, 0.5, 0), Size = UDim2.fromOffset(0, 30),
		AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, Parent = head }, { corner(8), pad(10, 10, 0, 0) })
	Theme.bind(act, "BackgroundColor3", "panel"); stroke(act)
	local al = label(act, "0 active", 11.5, "sub", Theme.font, Enum.TextXAlignment.Center)
	al.Size = UDim2.fromOffset(0, 30); al.AutomaticSize = Enum.AutomaticSize.X; al.TextTruncate = Enum.TextTruncate.None
	self.activeLabel = al

	-- search (centre)
	local sb = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 40, 0.5, 0), Size = UDim2.fromOffset(250, 30), BorderSizePixel = 0,
		Parent = head }, { corner(8) })
	Theme.bind(sb, "BackgroundColor3", "panel")
	local sbSt = stroke(sb)
	local g = label(sb, "⌕", 15, "dim", Theme.font, Enum.TextXAlignment.Center); g.Position = UDim2.fromOffset(6, 0); g.Size = UDim2.fromOffset(22, 30)
	local box = new("TextBox", { Position = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -40, 1, 0), BackgroundTransparency = 1, Font = Theme.font, TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left, PlaceholderText = "Search features...", ClearTextOnFocus = false, Text = "", Parent = sb })
	Theme.bind(box, "TextColor3", "text"); Theme.bind(box, "PlaceholderColor3", "dim")
	box.Focused:Connect(function() sbSt.Color = Theme.c.accentLine end)
	box.FocusLost:Connect(function() sbSt.Color = Theme.c.stroke end)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		self.query = box.Text:lower():gsub("^%s+", ""):gsub("%s+$", "")
		self:_filter()
	end)
	self.search = box

	hair(self.root, { Position = UDim2.fromOffset(0, HEAD), Size = UDim2.new(1, 0, 0, 1) })
end

-- SIDEBAR ----------------------------------------------------------------------------------------------------------------------------
function Window:_buildSidebar()
	local side = new("Frame", { Position = UDim2.fromOffset(0, HEAD + 1), Size = UDim2.new(0, SIDE, 1, -(HEAD + 1)), BorderSizePixel = 0, Parent = self.root })
	Theme.bind(side, "BackgroundColor3", "bgLow")
	hair(self.root, { Position = UDim2.fromOffset(SIDE, HEAD + 1), Size = UDim2.new(0, 1, 1, -(HEAD + 1)) })
	local list = new("ScrollingFrame", { Position = UDim2.fromOffset(10, 8), Size = UDim2.new(1, -20, 1, -82), BackgroundTransparency = 1, BorderSizePixel = 0,
		ScrollBarThickness = 0, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Parent = side })
	vlist(list, 5)
	self.sideList = list
	self.sections, self.sectionCount = {}, 0

	local acc = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 10, 1, -10), Size = UDim2.new(1, -20, 0, 54), BorderSizePixel = 0,
		Parent = side }, { corner(10) })
	Theme.bind(acc, "BackgroundColor3", "panel"); stroke(acc)
	local av = new("ImageLabel", { Position = UDim2.fromOffset(9, 9), Size = UDim2.fromOffset(36, 36), BorderSizePixel = 0, Parent = acc }, { corner(18) })
	Theme.bind(av, "BackgroundColor3", "elem")
	local avs = stroke(av, "accent"); avs.Thickness = 1.5
	pcall(function() av.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(U.lp.UserId) end)
	local nm = label(acc, U.lp.DisplayName, 12.5, "text", Theme.semi); nm.Position = UDim2.fromOffset(53, 9); nm.Size = UDim2.new(1, -60, 0, 18)
	local st = label(acc, "", 10.5, "sub"); st.Position = UDim2.fromOffset(53, 27); st.Size = UDim2.new(1, -60, 0, 16); st.RichText = true
	self.statusLabel = st
end

function Window:_section(name)
	local s = self.sections[name]
	if s then return s end
	local base = self.sectionCount * 100
	local l = label(self.sideList, name, 9.5, "dim", Theme.semi)
	l.Size = UDim2.new(1, 0, 0, self.sectionCount == 0 and 16 or 26); l.TextYAlignment = Enum.TextYAlignment.Bottom; l.LayoutOrder = base
	pad(8, 0, 0, 2).Parent = l
	self.sectionCount = self.sectionCount + 1
	s = { base = base, n = 0 }
	self.sections[name] = s
	return s
end

function Window:addPage(p)
	local idx = #self.pages + 1
	local sec = self:_section(p.section or "FEATURES")
	sec.n = sec.n + 1
	local page = { id = p.id, name = p.name, subtitle = p.subtitle or "", iconIndex = p.icon, index = idx, count = 0, groups = {}, weight = { 0, 0 } }
	self.pages[idx] = page
	self.pageById[p.id] = page

	local b = new("TextButton", { Size = UDim2.new(1, 0, 0, 38), AutoButtonColor = false, Text = "", BorderSizePixel = 0,
		LayoutOrder = sec.base + sec.n, Parent = self.sideList }, { corner(9) })
	Theme.bind(b, "BackgroundColor3", "panel")
	local bst = stroke(b)
	local fill = new("Frame", { Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, Visible = false, BackgroundColor3 = Color3.new(1, 1, 1), Parent = b }, { corner(9) })
	accentFill(fill)
	local ic = p.icon and icon(b, p.icon, 16, UDim2.fromOffset(13, 11), "sub")
	if ic then ic.ZIndex = 2 end
	local t = label(b, p.name, 13, "sub", Theme.semi); t.Position = UDim2.fromOffset(ic and 40 or 14, 0); t.Size = UDim2.new(1, -78, 1, 0); t.ZIndex = 2
	local c = label(b, "", 11, "dim", Theme.font, Enum.TextXAlignment.Right); c.AnchorPoint = Vector2.new(1, 0)
	c.Position = UDim2.new(1, -12, 0, 0); c.Size = UDim2.fromOffset(30, 38); c.ZIndex = 2
	page.btn, page.text, page.fill, page.iconImg, page.countLabel, page.stroke = b, t, fill, ic, c, bst
	b.MouseButton1Click:Connect(function() self:setPage(p.id) end)
	b.MouseEnter:Connect(function() if self.current ~= page then tween(b, 0.12, { BackgroundColor3 = Theme.c.hover }) end end)
	b.MouseLeave:Connect(function() if self.current ~= page then tween(b, 0.12, { BackgroundColor3 = Theme.c.panel }) end end)

	-- this tab's content: a header (shown while searching) + two columns
	local holder = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false,
		LayoutOrder = idx, Parent = self.pagesHolder })
	vlist(holder, 8)
	local ph = label(holder, p.name:upper(), 11, "accentText", Theme.semi); ph.Size = UDim2.new(1, 0, 0, 16); ph.LayoutOrder = 0; ph.Visible = false
	local cols = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 1, Parent = holder })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder, Parent = cols })
	page.cols = {}
	for i = 1, 2 do
		local col = new("Frame", { Size = UDim2.new(0.5, -GAP / 2, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = i, Parent = cols })
		vlist(col, GAP)
		page.cols[i] = col
	end
	page.holder, page.header = holder, ph
	return page
end

function Window:setPage(id)
	local page = self.pageById[id]
	if not page then return end
	self.current = page
	for _, p in ipairs(self.pages) do
		local on = p == page
		p.fill.Visible = on
		p.stroke.Color = on and Theme.c.accentLine or Theme.c.stroke
		p.btn.BackgroundColor3 = Theme.c.panel
		p.text.TextColor3 = on and Theme.c.onAccent or Theme.c.sub
		p.countLabel.TextColor3 = on and Theme.c.onAccent or Theme.c.dim
		if p.iconImg then p.iconImg.ImageColor3 = on and Theme.c.onAccent or Theme.c.sub end
	end
	if self.query ~= "" then self.search.Text = "" end
	self:_filter()
	self.grid.CanvasPosition = Vector2.zero
end

-- CONTENT ----------------------------------------------------------------------------------------------------------------------------
function Window:_buildContent()
	local content = new("Frame", { Position = UDim2.fromOffset(SIDE + 1, HEAD + 1), Size = UDim2.new(1, -(SIDE + 1), 1, -(HEAD + 1)), BackgroundTransparency = 1,
		ClipsDescendants = true, Parent = self.root })
	self.content = content
	local grid = new("ScrollingFrame", { Size = UDim2.new(1, 0, 1, -28), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Parent = content })
	Theme.bind(grid, "ScrollBarImageColor3", "accentLine")
	pad(14, 16, 14, 16).Parent = grid
	self.grid = grid
	local pages = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = grid })
	vlist(pages, 18)
	self.pagesHolder = pages
	self.empty = label(content, "Nothing here.", 12.5, "dim", Theme.font, Enum.TextXAlignment.Center)
	self.empty.Position = UDim2.fromOffset(0, 40); self.empty.Size = UDim2.new(1, 0, 0, 20); self.empty.Visible = false

	-- hint line
	hair(content, { Position = UDim2.new(0, 0, 1, -28), Size = UDim2.new(1, 0, 0, 1) })
	local hint = label(content, "", 11, "dim"); hint.Position = UDim2.new(0, 16, 1, -27); hint.Size = UDim2.new(1, -32, 0, 26); hint.RichText = true
	self.hint = hint
end

function Window:_hint(spec)
	if spec then
		self.hint.Text = ('<font color="#%s"><b>%s</b></font>  ·  %s'):format(U.hex(Theme.c.text), spec.name, spec.desc or "")
	elseif self.current then
		self.hint.Text = self.current.subtitle .. "   ·   click a row to toggle it, › opens its settings"
	end
end

function Window:_ctx()
	if self.ctx then return self.ctx end
	self.ctx = {
		give = function(x) return self.maid:give(x) end,
		capturing = function(v) self.capturing = v end,
		notify = function(text, kind, secs) self:notify(text, kind, secs) end,
		window = self,
	}
	return self.ctx
end

-- SECTION CARDS ----------------------------------------------------------------------------------------------------------------------
function Window:_group(page, name)
	local g = page.groups[name]
	if g then return g end
	local col = page.weight[1] <= page.weight[2] and 1 or 2
	page.weight[col] = page.weight[col] + 1.5 -- the header counts too
	local card = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BorderSizePixel = 0,
		LayoutOrder = #page.cols[col]:GetChildren(), Parent = page.cols[col] }, { corner(12), pad(10, 10, 10, 10) })
	Theme.bind(card, "BackgroundColor3", "panel")
	stroke(card)
	vlist(card, 2)
	local head = new("Frame", { Size = UDim2.new(1, 0, 0, 26), BackgroundTransparency = 1, LayoutOrder = 0, Parent = card })
	local bar = new("Frame", { Position = UDim2.fromOffset(2, 6), Size = UDim2.fromOffset(3, 14), BorderSizePixel = 0, Parent = head }, { corner(2) })
	Theme.bind(bar, "BackgroundColor3", "accent")
	local t = label(head, name, 13, "title", Theme.semi); t.Position = UDim2.fromOffset(13, 0); t.Size = UDim2.new(1, -16, 1, 0)
	g = { card = card, n = 0, col = col }
	page.groups[name] = g
	return g
end

-- FEATURE ROWS -----------------------------------------------------------------------------------------------------------------------
function Window:addFeature(spec)
	local page = self.pageById[spec.page]
	assert(page, "feature " .. spec.id .. " is on unknown page " .. tostring(spec.page))
	page.count = page.count + 1
	page.countLabel.Text = tostring(page.count)
	local g = self:_group(page, spec.section or "General")
	g.n = g.n + 1
	page.weight[g.col] = page.weight[g.col] + 1

	local block = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = g.n, Parent = g.card })
	vlist(block, 0)
	local row = new("TextButton", { Size = UDim2.new(1, 0, 0, ROW_H), AutoButtonColor = false, Text = "", BorderSizePixel = 0, BackgroundTransparency = 1,
		LayoutOrder = 1, Parent = block }, { corner(7) })
	Theme.bind(row, "BackgroundColor3", "hover")
	if g.n > 1 then hair(row, { Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -16, 0, 1), BackgroundTransparency = 0.4 }) end

	local hasSettings = #spec.settings > (spec.toggle and 1 or 0) or spec.long ~= nil
	local rightW = (spec.toggle and 44 or 0) + (hasSettings and 26 or 0)
	local name = label(row, spec.name, 13, "text", Theme.font); name.Position = UDim2.fromOffset(8, 0); name.Size = UDim2.new(0.55, 0, 1, 0)
	local status = label(row, "", 11, "dim", Theme.font, Enum.TextXAlignment.Right); status.AnchorPoint = Vector2.new(1, 0)
	status.Position = UDim2.new(1, -(rightW + 8), 0, 0); status.Size = UDim2.new(0.45, -(rightW + 8), 1, 0)
	local keyChip = new("TextLabel", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -(rightW + 6), 0.5, 0), Size = UDim2.fromOffset(0, 18),
		AutomaticSize = Enum.AutomaticSize.X, Font = Theme.semi, TextSize = 10.5, Text = "", BorderSizePixel = 0, Visible = false, Parent = row },
		{ corner(5), pad(6, 6, 0, 0) })
	Theme.bind(keyChip, "BackgroundColor3", "elem"); Theme.bind(keyChip, "TextColor3", "accentText")

	local c = { spec = spec, block = block, row = row, status = status, page = page, group = g, open = false,
		hay = (spec.name .. " " .. (spec.desc or "") .. " " .. (spec.section or "") .. " " .. (spec.keywords or "")):lower() }

	local chev
	if hasSettings then
		chev = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -(spec.toggle and 46 or 4), 0.5, 0), Size = UDim2.fromOffset(22, 22),
			AutoButtonColor = false, Text = "›", Font = Theme.semi, TextSize = 17, BackgroundTransparency = 1, BorderSizePixel = 0, Parent = row }, { corner(6) })
		Theme.bind(chev, "TextColor3", "sub"); Theme.bind(chev, "BackgroundColor3", "elem")
		chev.MouseEnter:Connect(function() chev.BackgroundTransparency = 0 end)
		chev.MouseLeave:Connect(function() chev.BackgroundTransparency = 1 end)
		chev.MouseButton1Click:Connect(function() self:_expand(c, not c.open) end)
	end
	c.chev = chev

	local function paint()
		local on = spec.toggle and spec.cfg.enabled
		name.Font = on and Theme.semi or Theme.font
		name.TextColor3 = on and Theme.c.accentText or Theme.c.text
		local hk = spec.cfg.hotkey
		keyChip.Visible = hk ~= nil and hk ~= "None"
		if keyChip.Visible then keyChip.Text = Keys.label(hk) end
		status.Position = UDim2.new(1, -(rightW + 8 + (keyChip.Visible and (keyChip.AbsoluteSize.X + 6) or 0)), 0, 0)
	end
	Theme.onChange(paint)
	if spec.toggle then
		local sw = Controls.switch(row, UDim2.new(1, -6, 0.5, 0), Vector2.new(1, 0.5))
		sw.set(spec.cfg.enabled)
		sw.button.MouseButton1Click:Connect(function() Config.set(spec.id, "enabled", not spec.cfg.enabled) end)
		Config.on(spec.id, "enabled", function(v) sw.set(v, true); paint() end)
		row.MouseButton1Click:Connect(function() Config.set(spec.id, "enabled", not spec.cfg.enabled) end)
	else
		row.MouseButton1Click:Connect(function() if hasSettings then self:_expand(c, not c.open) end end)
	end
	if spec.cfg.hotkey ~= nil then Config.on(spec.id, "hotkey", function() task.defer(paint) end) end
	row.MouseButton2Click:Connect(function() if hasSettings then self:_expand(c, not c.open) end end)
	row.MouseEnter:Connect(function() tween(row, 0.1, { BackgroundTransparency = 0.35 }); self:_hint(spec) end)
	row.MouseLeave:Connect(function() tween(row, 0.1, { BackgroundTransparency = 1 }); self:_hint(nil) end)
	task.defer(paint)
	c.paint = paint
	table.insert(self.cards, c)
	-- panel-style features (no switch, a few settings) start open
	if not spec.toggle and hasSettings and #spec.settings <= 4 then task.defer(function() self:_expand(c, true) end) end
	return c
end

-- the settings under a row, built the first time it opens
function Window:_buildSettings(c)
	local spec = c.spec
	local f = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false, LayoutOrder = 2,
		Parent = c.block }, { pad(12, 6, 6, 10) })
	local line = new("Frame", { Position = UDim2.new(0, -4, 0, 0), Size = UDim2.new(0, 1, 1, 0), BorderSizePixel = 0, Parent = f })
	Theme.bind(line, "BackgroundColor3", "accentLine")
	vlist(f, 8)
	local order = 0
	local function nextOrder() order = order + 1; return order end
	if spec.long then
		local l = label(f, spec.long, 11, "sub"); l.Size = UDim2.new(1, 0, 0, 0); l.AutomaticSize = Enum.AutomaticSize.Y
		l.TextWrapped = true; l.TextTruncate = Enum.TextTruncate.None; l.LayoutOrder = nextOrder()
	end
	local lives = {}
	local ctx = setmetatable({ live = function(fn) lives[#lives + 1] = fn end }, { __index = self:_ctx() })
	for _, s in ipairs(spec.settings) do
		local ok, el = pcall(Controls.build, f, s, spec.id, ctx)
		if ok and el then el.LayoutOrder = nextOrder()
		elseif not ok then warn("[Scrdsx Fling] control " .. spec.id .. "." .. tostring(s.key or s.name) .. ": " .. tostring(el)) end
	end
	c.settingsFrame, c.lives = f, lives
end

function Window:_expand(c, open)
	if open and not c.settingsFrame then self:_buildSettings(c) end
	c.open = open
	if c.settingsFrame then c.settingsFrame.Visible = open end
	if c.chev then
		c.chev.Rotation = open and 90 or 0
		c.chev.TextColor3 = open and Theme.c.accent or Theme.c.sub
	end
	if open then for _, fn in ipairs(c.lives) do pcall(fn) end end
end

-- jump to a feature and open its settings
function Window:select(spec)
	for _, c in ipairs(self.cards) do
		if c.spec == spec then
			if self.query ~= "" then self.search.Text = "" end
			if not self.current or self.current.id ~= spec.page then self:setPage(spec.page) end
			self:_expand(c, true)
			task.defer(function()
				local y = c.block.AbsolutePosition.Y - self.grid.AbsolutePosition.Y + self.grid.CanvasPosition.Y - 20
				self.grid.CanvasPosition = Vector2.new(0, math.max(0, y))
			end)
			return
		end
	end
end

-- FILTER / LIVE TEXT -----------------------------------------------------------------------------------------------------------------
function Window:_filter()
	local q = self.query
	local total = 0
	local pageHits, groupHits = {}, {}
	for _, c in ipairs(self.cards) do
		local show
		if q ~= "" then show = c.hay:find(q, 1, true) ~= nil
		else show = self.current ~= nil and c.spec.page == self.current.id end
		c.block.Visible = show
		if show then
			total = total + 1
			pageHits[c.page] = true
			groupHits[c.group] = true
		end
	end
	for _, p in ipairs(self.pages) do
		p.holder.Visible = pageHits[p] == true
		p.header.Visible = q ~= ""
		for _, g in pairs(p.groups) do g.card.Visible = groupHits[g] == true end
	end
	self.empty.Text = q ~= "" and ("Nothing matches \"" .. q .. "\"") or "Nothing here."
	self.empty.Visible = total == 0
	self:_hint(nil)
end

function Window:_tick()
	local active = 0
	for _, c in ipairs(self.cards) do
		if c.spec.toggle and c.spec.cfg.enabled then active = active + 1 end
		if c.block.Visible then
			if c.spec.status then
				local ok, s = pcall(c.spec.status, c.spec.cfg)
				s = ok and tostring(s or "") or "error"
				if c.status.Text ~= s then c.status.Text = s end
			end
			if c.open and c.lives then for _, fn in ipairs(c.lives) do pcall(fn) end end
		end
	end
	self.activeLabel.Text = active .. " active"
	if self.statusFn then
		local ok, s = pcall(self.statusFn)
		if ok and s and self.statusLabel.Text ~= s then self.statusLabel.Text = s end
	end
end

function Window:setStatusSource(fn) self.statusFn = fn end

-- VISIBILITY / DRAG / SCALE ----------------------------------------------------------------------------------------------------------
function Window:setVisible(v)
	self.visible = v
	self.backdrop.Visible = v and self.dim ~= false
	if v then
		self.holder.Visible = true
		self.uiScale.Scale = self.scale * 0.97
		tween(self.uiScale, 0.18, { Scale = self.scale }, Enum.EasingStyle.Quint)
		self:_tick()
	else
		self.holder.Visible = false
	end
	if self.onVisible then pcall(self.onVisible, v) end
end

function Window:toggle() self:setVisible(not self.visible) end

-- about 72% x 80% of the screen, capped at 1020 x 640, never below 780 x 480 (then the whole window scales down)
function Window:_autoScale()
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1600, 900)
	local us = self.userScale
	local w = math.clamp(vp.X * 0.72 / us, 780, 1020)
	local h = math.clamp(vp.Y * 0.8 / us, 480, 640)
	local fit = math.min(1, vp.X * 0.96 / (w * us), vp.Y * 0.92 / (h * us))
	self.holder.Size = UDim2.fromOffset(w, h)
	self.scale = us * fit
	self.uiScale.Scale = self.scale
	if not self.vpConn and cam then
		self.vpConn = self.maid:give(cam:GetPropertyChangedSignal("ViewportSize"):Connect(function() self:_autoScale() end))
	end
end

function Window:setUserScale(s)
	self.userScale = math.clamp(s, 0.6, 1.6)
	self:_autoScale()
end

function Window:_bindDrag()
	local dragging, start, origin
	self.head.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
		dragging, start, origin = true, input.Position, self.holder.Position
	end)
	self.maid:give(U.UIS.InputChanged:Connect(function(input)
		if not dragging then return end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
		local d = input.Position - start
		self.holder.Position = UDim2.new(origin.X.Scale, origin.X.Offset + d.X, origin.Y.Scale, origin.Y.Offset + d.Y)
	end))
	self.maid:give(U.UIS.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then dragging = false end
	end))
end

-- TOASTS (bottom-centre) -------------------------------------------------------------------------------------------------------------
function Window:notify(text, kind, secs)
	if self.notifyMuted and kind ~= "bad" then return end
	if not self.toasts then
		local g = self.maid:give(U.screen(60))
		local area = new("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -90), Size = UDim2.fromOffset(440, 300),
			BackgroundTransparency = 1, Parent = g })
		new("UIListLayout", { Padding = UDim.new(0, 6), VerticalAlignment = Enum.VerticalAlignment.Bottom, HorizontalAlignment = Enum.HorizontalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder, Parent = area })
		self.toasts, self.toastN = area, 0
	end
	self.toastN = self.toastN + 1
	local card = new("Frame", { Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, BorderSizePixel = 0, BackgroundTransparency = 1,
		LayoutOrder = self.toastN, Parent = self.toasts }, { corner(10), pad(14, 14, 8, 8) })
	Theme.bind(card, "BackgroundColor3", "bg")
	local st = stroke(card, "accentLine")
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 9),
		Parent = card })
	local dot = new("Frame", { Size = UDim2.fromOffset(6, 6), BorderSizePixel = 0, BackgroundTransparency = 1, Parent = card }, { corner(3) })
	dot.BackgroundColor3 = kind == "bad" and Theme.c.bad or kind == "warn" and Theme.c.warn or kind == "good" and Theme.c.good or Theme.c.accent
	local l = new("TextLabel", { Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1, Font = Theme.font, TextSize = 12,
		RichText = true, TextTransparency = 1, Text = text, Parent = card })
	Theme.bind(l, "TextColor3", "text")
	new("UISizeConstraint", { MaxSize = Vector2.new(400, 200), Parent = l })
	st.Transparency = 1
	tween(card, 0.2, { BackgroundTransparency = 0.08 }); tween(l, 0.2, { TextTransparency = 0 })
	tween(dot, 0.2, { BackgroundTransparency = 0 }); tween(st, 0.2, { Transparency = 0 })
	task.delay(secs or 3, function()
		if not card.Parent then return end
		tween(card, 0.25, { BackgroundTransparency = 1 }); tween(l, 0.25, { TextTransparency = 1 })
		tween(dot, 0.25, { BackgroundTransparency = 1 }); tween(st, 0.25, { Transparency = 1 })
		task.wait(0.26)
		card:Destroy()
	end)
end

function Window:destroy()
	self.maid:clean()
end

return Window
