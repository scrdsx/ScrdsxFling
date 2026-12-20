-- The menu: Herbata's colours and calm look, two columns of section cards per tab.
--   header   logo, name, version pill | "N active" pill, search, close. Hairline under it.
--   sidebar  plain rows (icon, name, count); one highlight (panel fill + accent bar) slides to the open tab.
--   content  two columns of section cards (one per feature section). Each feature is a row: name, live status, hotkey chip,
--            chevron, switch. Click the row to toggle; the chevron (or right click) slides its settings open under it.
--   motion   the window fades + scales in and out, tabs cross-fade with a small rise, settings expand and collapse in height,
--            hovers and the "on" dot ease. Fades use a CanvasGroup only while animating, so text stays sharp the rest of the time.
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
local Quint, Sine = Enum.EasingStyle.Quint, Enum.EasingStyle.Sine

local HEAD, SIDE, GAP = 56, 200, 12
local ROW_H, TAB_H, TAB_GAP = 48, 34, 3

local Window = {}
Window.__index = Window

local function hair(parent, props)
	local f = new("Frame", props or {})
	f.BorderSizePixel = 0
	f.Parent = parent
	Theme.bind(f, "BackgroundColor3", "stroke")
	return f
end
local function stroke(parent, token)
	local st = U.stroke(Theme.c[token or "stroke"]); st.Parent = parent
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

-- Fade `inst` through a CanvasGroup: it is moved into `group` for the animation and back to `home` afterwards.
local function fadeThrough(self, key, inst, home, group, show, dur, offset)
	self.fadeTok = self.fadeTok or {}
	local tok = {}
	self.fadeTok[key] = tok
	inst.Parent = group
	group.Visible = true
	group.GroupTransparency = show and 1 or 0
	if offset then group.Position = show and offset or UDim2.new() end
	tween(group, dur, { GroupTransparency = show and 0 or 1, Position = (show or not offset) and UDim2.new() or offset }, Quint)
	task.delay(dur + 0.02, function()
		if self.fadeTok[key] ~= tok then return end
		inst.Parent = home
		group.Visible = false
	end)
end

function Window.new(opts)
	local self = setmetatable({
		maid = Maid.new(), pages = {}, pageById = {}, cards = {}, current = nil, query = "", visible = true, capturing = false,
		scale = 1, userScale = 1, sideY = 0, fadeTok = {},
	}, Window)
	local maid = self.maid

	local gui = maid:give(U.screen(50))
	self.gui = gui
	self.backdrop = new("Frame", { Name = "Dim", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.55,
		BorderSizePixel = 0, ZIndex = 0, Parent = gui })
	local holder = new("Frame", { Name = "Root", Size = UDim2.fromOffset(960, 610), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1, Parent = gui })
	self.holder = holder
	self.uiScale = new("UIScale", { Parent = holder })
	-- a Modal button frees the mouse while the menu is open (the game locks it in shoulder view)
	new("TextButton", { Modal = true, BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Parent = holder })

	local root = new("Frame", { Name = "Window", Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, ClipsDescendants = true, Parent = holder }, { corner(16) })
	Theme.bind(root, "BackgroundColor3", "bg")
	stroke(root, "strokeHi")
	self.root = root
	self.rootFade = new("CanvasGroup", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = holder })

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
function Window:_buildHeader(opts)
	local head = new("Frame", { Size = UDim2.new(1, 0, 0, HEAD), BackgroundTransparency = 1, Parent = self.root })
	self.head = head
	Logo.Make(head, 26, UDim2.fromOffset(20, 15))
	local brand = new("Frame", { Position = UDim2.fromOffset(56, 0), Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
		Parent = head })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 10), Parent = brand })
	local name = label(brand, "Scrdsx", 17, "text", Theme.semi); name.Size = UDim2.fromOffset(0, 22)
	name.AutomaticSize = Enum.AutomaticSize.X; name.TextTruncate = Enum.TextTruncate.None
	local ver = new("Frame", { Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, Parent = brand }, { corner(10), pad(8, 8, 0, 0) })
	Theme.bind(ver, "BackgroundColor3", "panel"); stroke(ver)
	local vl = label(ver, "Fling Things and People  " .. (opts.version or ""), 10.5, "sub", Theme.font, Enum.TextXAlignment.Center)
	vl.Size = UDim2.fromOffset(0, 20); vl.AutomaticSize = Enum.AutomaticSize.X; vl.TextTruncate = Enum.TextTruncate.None

	-- close
	local close = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -16, 0.5, 0), Size = UDim2.fromOffset(28, 28), AutoButtonColor = false,
		Text = "", BorderSizePixel = 0, Parent = head }, { corner(14) })
	Theme.bind(close, "BackgroundColor3", "panel")
	local cx = label(close, "×", 18, "sub", Theme.font, Enum.TextXAlignment.Center); cx.Size = UDim2.fromScale(1, 1)
	close.MouseEnter:Connect(function() tween(close, 0.15, { BackgroundColor3 = Theme.c.hover }); tween(cx, 0.15, { TextColor3 = Theme.c.text }) end)
	close.MouseLeave:Connect(function() tween(close, 0.15, { BackgroundColor3 = Theme.c.panel }); tween(cx, 0.15, { TextColor3 = Theme.c.sub }) end)
	close.MouseButton1Click:Connect(function() self:setVisible(false) end)

	-- search (widens a little while you type in it)
	local sb = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -54, 0.5, 0), Size = UDim2.fromOffset(220, 30), BorderSizePixel = 0,
		Parent = head }, { corner(15) })
	Theme.bind(sb, "BackgroundColor3", "panel")
	local sbSt = stroke(sb)
	local g = label(sb, "⌕", 15, "dim", Theme.font, Enum.TextXAlignment.Center); g.Position = UDim2.fromOffset(6, 0); g.Size = UDim2.fromOffset(22, 30)
	local box = new("TextBox", { Position = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -40, 1, 0), BackgroundTransparency = 1, Font = Theme.font, TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left, PlaceholderText = "Search features...", ClearTextOnFocus = false, Text = "", Parent = sb })
	Theme.bind(box, "TextColor3", "text"); Theme.bind(box, "PlaceholderColor3", "dim")
	box.Focused:Connect(function()
		tween(sbSt, 0.18, { Color = Theme.c.strokeHi }); tween(sb, 0.25, { Size = UDim2.fromOffset(260, 30) })
	end)
	box.FocusLost:Connect(function()
		tween(sbSt, 0.18, { Color = Theme.c.stroke })
		if box.Text == "" then tween(sb, 0.25, { Size = UDim2.fromOffset(220, 30) }) end
	end)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		self.query = box.Text:lower():gsub("^%s+", ""):gsub("%s+$", "")
		self:_filter(true)
	end)
	self.search = box

	-- "N active" (sits left of the search box and moves with it)
	local act = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(0, -10, 0.5, 0), Size = UDim2.fromOffset(0, 24),
		AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, Parent = sb }, { corner(12), pad(10, 10, 0, 0) })
	Theme.bind(act, "BackgroundColor3", "panel"); stroke(act)
	local al = label(act, "0 active", 11.5, "sub", Theme.font, Enum.TextXAlignment.Center)
	al.Size = UDim2.fromOffset(0, 24); al.AutomaticSize = Enum.AutomaticSize.X; al.TextTruncate = Enum.TextTruncate.None
	self.activeLabel = al

	hair(self.root, { Position = UDim2.fromOffset(0, HEAD), Size = UDim2.new(1, 0, 0, 1) })
end

-- SIDEBAR ----------------------------------------------------------------------------------------------------------------------------
function Window:_buildSidebar()
	local side = new("Frame", { Position = UDim2.fromOffset(0, HEAD + 1), Size = UDim2.new(0, SIDE, 1, -(HEAD + 1)), BackgroundTransparency = 1, Parent = self.root })
	hair(self.root, { Position = UDim2.fromOffset(SIDE, HEAD + 1), Size = UDim2.new(0, 1, 1, -(HEAD + 1)) })
	-- the sliding highlight sits under the tab rows
	local sel = new("Frame", { Position = UDim2.fromOffset(12, 10), Size = UDim2.new(1, -24, 0, TAB_H), BorderSizePixel = 0, Visible = false, Parent = side },
		{ corner(9) })
	Theme.bind(sel, "BackgroundColor3", "panel")
	local selBar = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(3, 14), BorderSizePixel = 0,
		Parent = sel }, { corner(2) })
	Theme.bind(selBar, "BackgroundColor3", "accent")
	self.sel, self.selBar = sel, selBar

	local list = new("Frame", { Position = UDim2.fromOffset(12, 10), Size = UDim2.new(1, -24, 1, -90), BackgroundTransparency = 1, Parent = side })
	vlist(list, TAB_GAP)
	self.sideList = list
	self.sections, self.sectionCount = {}, 0

	-- account block
	local acc = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 12, 1, -12), Size = UDim2.new(1, -24, 0, 56), BorderSizePixel = 0,
		Parent = side }, { corner(12) })
	Theme.bind(acc, "BackgroundColor3", "panel"); stroke(acc)
	local av = new("ImageLabel", { Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(36, 36), BorderSizePixel = 0, Parent = acc }, { corner(18) })
	Theme.bind(av, "BackgroundColor3", "elem")
	pcall(function() av.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(U.lp.UserId) end)
	local nm = label(acc, U.lp.DisplayName, 12.5, "text", Theme.semi); nm.Position = UDim2.fromOffset(54, 10); nm.Size = UDim2.new(1, -62, 0, 18)
	local st = label(acc, "", 10.5, "sub"); st.Position = UDim2.fromOffset(54, 28); st.Size = UDim2.new(1, -62, 0, 16); st.RichText = true
	self.statusLabel = st
end

function Window:_section(name)
	local s = self.sections[name]
	if s then return s end
	local base = self.sectionCount * 100
	local h = self.sectionCount == 0 and 22 or 34
	local l = label(self.sideList, name, 9.5, "dim", Theme.semi)
	l.Size = UDim2.new(1, 0, 0, h); l.TextYAlignment = Enum.TextYAlignment.Bottom; l.LayoutOrder = base
	pad(10, 0, 0, 6).Parent = l
	self.sideY = self.sideY + h + TAB_GAP
	self.sectionCount = self.sectionCount + 1
	s = { base = base, n = 0 }
	self.sections[name] = s
	return s
end

function Window:addPage(p)
	local idx = #self.pages + 1
	local sec = self:_section(p.section or "MODULES")
	sec.n = sec.n + 1
	local page = { id = p.id, name = p.name, subtitle = p.subtitle or "", iconIndex = p.icon, index = idx, count = 0, groups = {}, weight = { 0, 0 },
		y = self.sideY }
	self.sideY = self.sideY + TAB_H + TAB_GAP
	self.pages[idx] = page
	self.pageById[p.id] = page

	local b = new("TextButton", { Size = UDim2.new(1, 0, 0, TAB_H), AutoButtonColor = false, Text = "", BorderSizePixel = 0, BackgroundTransparency = 1,
		LayoutOrder = sec.base + sec.n, Parent = self.sideList }, { corner(9) })
	Theme.bind(b, "BackgroundColor3", "panel")
	local ic = p.icon and icon(b, p.icon, 15, UDim2.fromOffset(13, 9), "sub")
	local t = label(b, p.name, 12.5, "sub", Theme.font); t.Position = UDim2.fromOffset(ic and 38 or 14, 0); t.Size = UDim2.new(1, -80, 1, 0)
	local c = label(b, "", 11.5, "dim", Theme.font, Enum.TextXAlignment.Right); c.AnchorPoint = Vector2.new(1, 0)
	c.Position = UDim2.new(1, -12, 0, 0); c.Size = UDim2.fromOffset(30, TAB_H)
	page.btn, page.text, page.iconImg, page.countLabel = b, t, ic, c
	b.MouseButton1Click:Connect(function() self:setPage(p.id) end)
	b.MouseEnter:Connect(function()
		if self.current == page then return end
		tween(b, 0.15, { BackgroundTransparency = 0.6 }); tween(t, 0.15, { TextColor3 = Theme.c.text })
	end)
	b.MouseLeave:Connect(function()
		if self.current == page then return end
		tween(b, 0.15, { BackgroundTransparency = 1 }); tween(t, 0.15, { TextColor3 = Theme.c.sub })
	end)

	-- this tab's content: a header (shown while searching) + two columns of section cards
	local holder = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false,
		LayoutOrder = idx, Parent = self.pagesHolder })
	vlist(holder, 10)
	local ph = label(holder, p.name, 12, "sub", Theme.semi); ph.Size = UDim2.new(1, 0, 0, 16); ph.LayoutOrder = 0; ph.Visible = false
	pad(2, 0, 0, 0).Parent = ph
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
	local first = self.current == nil
	if self.current == page and self.query == "" then return end
	self.current = page
	for _, p in ipairs(self.pages) do
		local on = p == page
		tween(p.btn, 0.15, { BackgroundTransparency = 1 })
		tween(p.text, 0.2, { TextColor3 = on and Theme.c.text or Theme.c.sub })
		p.text.Font = on and Theme.semi or Theme.font
		if p.iconImg then tween(p.iconImg, 0.2, { ImageColor3 = on and Theme.c.text or Theme.c.sub }) end
	end
	-- slide the highlight to the tab; its accent bar stretches on the way
	local to = UDim2.new(0, 12, 0, 10 + page.y)
	if first or not self.sel.Visible then
		self.sel.Visible = true
		self.sel.Position = to
	else
		tween(self.sel, 0.28, { Position = to }, Quint)
		self.selBar.Size = UDim2.fromOffset(3, 22)
		tween(self.selBar, 0.35, { Size = UDim2.fromOffset(3, 14) }, Quint)
	end
	if self.query ~= "" then self.search.Text = "" end
	self:_filter(false)
	self.grid.CanvasPosition = Vector2.zero
	if not first then self:_pageFade() end
end

-- CONTENT ----------------------------------------------------------------------------------------------------------------------------
function Window:_buildContent()
	local content = new("Frame", { Position = UDim2.fromOffset(SIDE + 1, HEAD + 1), Size = UDim2.new(1, -(SIDE + 1), 1, -(HEAD + 1)), BackgroundTransparency = 1,
		ClipsDescendants = true, Parent = self.root })
	self.content = content
	local grid = new("ScrollingFrame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y, Parent = content })
	Theme.bind(grid, "ScrollBarImageColor3", "strokeHi")
	pad(18, 18, 18, 18).Parent = grid
	vlist(grid, 16)
	self.grid = grid
	self.gridFade = new("CanvasGroup", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = content })

	-- page header: title, subtitle, "N features · M on"
	local ph = new("Frame", { Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, LayoutOrder = 0, Parent = grid })
	self.pageTitle = label(ph, "", 20, "title", Theme.semi); self.pageTitle.Size = UDim2.new(1, -170, 0, 26)
	self.pageSub = label(ph, "", 12, "sub"); self.pageSub.Position = UDim2.fromOffset(0, 26); self.pageSub.Size = UDim2.new(1, -170, 0, 18)
	local cnt = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(0, 26),
		AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, Parent = ph }, { corner(13), pad(11, 11, 0, 0) })
	Theme.bind(cnt, "BackgroundColor3", "panel"); stroke(cnt)
	self.pageCount = label(cnt, "", 11.5, "sub", Theme.font, Enum.TextXAlignment.Center); self.pageCount.Size = UDim2.fromOffset(0, 26)
	self.pageCount.AutomaticSize = Enum.AutomaticSize.X; self.pageCount.TextTruncate = Enum.TextTruncate.None; self.pageCount.RichText = true

	local pages = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 1, Parent = grid })
	vlist(pages, 22)
	self.pagesHolder = pages
	self.empty = label(grid, "Nothing here.", 12.5, "dim", Theme.font, Enum.TextXAlignment.Center)
	self.empty.Size = UDim2.new(1, 0, 0, 60); self.empty.LayoutOrder = 2; self.empty.Visible = false
end

function Window:_pageFade()
	fadeThrough(self, "grid", self.grid, self.content, self.gridFade, true, 0.22, UDim2.fromOffset(0, 10))
end

function Window:_hint() end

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
		LayoutOrder = #page.cols[col]:GetChildren(), Parent = page.cols[col] }, { corner(14), pad(6, 6, 6, 6) })
	Theme.bind(card, "BackgroundColor3", "panel")
	local st = stroke(card)
	vlist(card, 0)
	local head = new("Frame", { Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, LayoutOrder = 0, Parent = card })
	local t = label(head, name, 13, "title", Theme.semi); t.Position = UDim2.fromOffset(10, 0); t.Size = UDim2.new(1, -60, 1, 0)
	local chip = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(0, 18),
		AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, Parent = head }, { corner(9), pad(7, 7, 0, 0) })
	Theme.bind(chip, "BackgroundColor3", "elem")
	local n = label(chip, "", 10.5, "sub", Theme.semi, Enum.TextXAlignment.Center); n.Size = UDim2.fromOffset(0, 18)
	n.AutomaticSize = Enum.AutomaticSize.X; n.TextTruncate = Enum.TextTruncate.None
	hair(head, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 10, 1, 0), Size = UDim2.new(1, -20, 0, 1) })
	g = { card = card, n = 0, col = col, count = n, stroke = st }
	page.groups[name] = g
	return g
end

-- FEATURE ROWS -----------------------------------------------------------------------------------------------------------------------
-- row (48): [on bar] name / one-line description ............ status  [key]  ›  (switch)
function Window:addFeature(spec)
	local page = self.pageById[spec.page]
	assert(page, "feature " .. spec.id .. " is on unknown page " .. tostring(spec.page))
	page.count = page.count + 1
	page.countLabel.Text = tostring(page.count)
	local g = self:_group(page, spec.section or "General")
	g.n = g.n + 1
	g.count.Text = tostring(g.n)
	page.weight[g.col] = page.weight[g.col] + 1.4

	local block = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = g.n, Parent = g.card })
	vlist(block, 0)
	if g.n > 1 then hair(block, { Size = UDim2.new(1, -20, 0, 1), Position = UDim2.fromOffset(10, 0), LayoutOrder = 0, BackgroundTransparency = 0.5 }) end
	local row = new("TextButton", { Size = UDim2.new(1, 0, 0, ROW_H), AutoButtonColor = false, Text = "", BorderSizePixel = 0, BackgroundTransparency = 1,
		LayoutOrder = 1, Parent = block }, { corner(10) })
	Theme.bind(row, "BackgroundColor3", "hover")

	local hasSettings = #spec.settings > (spec.toggle and 1 or 0) or spec.long ~= nil
	local rightW = (spec.toggle and 46 or 0) + (hasSettings and 30 or 0)
	local textW = -(rightW + 110)
	-- the accent bar on the left grows in when the feature is on
	local bar = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 3, 0.5, 0), Size = UDim2.fromOffset(3, 0), BorderSizePixel = 0,
		Parent = row }, { corner(2) })
	Theme.bind(bar, "BackgroundColor3", "accent")
	local name = label(row, spec.name, 13, "text", Theme.semi); name.Position = UDim2.fromOffset(12, 7); name.Size = UDim2.new(1, textW, 0, 18)
	local desc = label(row, spec.desc or "", 11, "dim"); desc.Position = UDim2.fromOffset(12, 25); desc.Size = UDim2.new(1, textW, 0, 16)
	local status = label(row, "", 11, "sub", Theme.font, Enum.TextXAlignment.Right); status.AnchorPoint = Vector2.new(1, 0)
	status.Position = UDim2.new(1, -(rightW + 8), 0, 0); status.Size = UDim2.new(0, 100, 1, 0)
	local keyChip = new("TextLabel", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -(rightW + 4), 0.5, 0), Size = UDim2.fromOffset(0, 20),
		AutomaticSize = Enum.AutomaticSize.X, Font = Theme.semi, TextSize = 10.5, Text = "", BorderSizePixel = 0, Visible = false, Parent = row },
		{ corner(6), pad(7, 7, 0, 0) })
	Theme.bind(keyChip, "BackgroundColor3", "elem"); Theme.bind(keyChip, "TextColor3", "sub")

	local c = { spec = spec, block = block, row = row, status = status, page = page, group = g, open = false,
		hay = (spec.name .. " " .. (spec.desc or "") .. " " .. (spec.section or "") .. " " .. (spec.keywords or "")):lower() }

	if hasSettings then
		local chev = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -(spec.toggle and 50 or 8), 0.5, 0), Size = UDim2.fromOffset(26, 26),
			AutoButtonColor = false, BackgroundTransparency = 1, BorderSizePixel = 0, Text = "", Parent = row }, { corner(8) })
		Theme.bind(chev, "BackgroundColor3", "elem")
		local arrow = label(chev, "›", 17, "sub", Theme.semi, Enum.TextXAlignment.Center); arrow.Size = UDim2.fromScale(1, 1)
		arrow.Position = UDim2.fromOffset(0, -1)
		chev.MouseEnter:Connect(function() tween(chev, 0.15, { BackgroundTransparency = 0 }) end)
		chev.MouseLeave:Connect(function() tween(chev, 0.15, { BackgroundTransparency = 1 }) end)
		chev.MouseButton1Click:Connect(function() self:_expand(c, not c.open) end)
		c.chev, c.arrow = chev, arrow
	end

	local lastOn
	local function paint(animate)
		local on = spec.toggle and spec.cfg.enabled == true
		if on ~= lastOn then
			lastOn = on
			local t = animate and 0.25 or 0
			tween(bar, t, { Size = UDim2.fromOffset(3, on and 22 or 0) }, Quint)
			tween(name, t, { TextColor3 = on and Theme.c.text or Theme.c.text:Lerp(Theme.c.sub, 0.25) }, Quint)
		end
		local hk = spec.cfg.hotkey
		keyChip.Visible = hk ~= nil and hk ~= "None"
		if keyChip.Visible then keyChip.Text = Keys.label(hk) end
		local chipW = keyChip.Visible and (keyChip.AbsoluteSize.X / math.max(self.uiScale.Scale, 0.1) + 8) or 0
		status.Position = UDim2.new(1, -(rightW + 8 + chipW), 0, 0)
	end
	Theme.onChange(function() lastOn = nil; paint(false) end)
	if spec.toggle then
		local sw = Controls.switch(row, UDim2.new(1, -10, 0.5, 0), Vector2.new(1, 0.5))
		sw.set(spec.cfg.enabled)
		sw.button.MouseButton1Click:Connect(function() Config.set(spec.id, "enabled", not spec.cfg.enabled) end)
		Config.on(spec.id, "enabled", function(v) sw.set(v, true); paint(true) end)
		row.MouseButton1Click:Connect(function() Config.set(spec.id, "enabled", not spec.cfg.enabled) end)
	else
		row.MouseButton1Click:Connect(function() if hasSettings then self:_expand(c, not c.open) end end)
	end
	if spec.cfg.hotkey ~= nil then Config.on(spec.id, "hotkey", function() task.defer(paint, false) end) end
	row.MouseButton2Click:Connect(function() if hasSettings then self:_expand(c, not c.open) end end)
	row.MouseEnter:Connect(function() tween(row, 0.15, { BackgroundTransparency = 0.45 }); tween(desc, 0.15, { TextColor3 = Theme.c.sub }) end)
	row.MouseLeave:Connect(function() tween(row, 0.2, { BackgroundTransparency = 1 }); tween(desc, 0.2, { TextColor3 = Theme.c.dim }) end)
	paint(false)
	task.defer(paint, false)
	table.insert(self.cards, c)
	-- panel-style features (no switch, a few settings) start open
	if not spec.toggle and hasSettings and #spec.settings <= 4 then task.defer(function() self:_expand(c, true, true) end) end
	return c
end

-- the settings under a row: an inset panel inside a clipping wrapper whose height is animated.
-- Runs of buttons are laid out two per line.
function Window:_buildSettings(c)
	local spec = c.spec
	local wrap = new("Frame", { Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1, ClipsDescendants = true, Visible = false, LayoutOrder = 2,
		Parent = c.block })
	local outer = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = wrap },
		{ pad(4, 4, 2, 6) })
	local f = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BorderSizePixel = 0, Parent = outer },
		{ corner(10), pad(12, 12, 12, 12) })
	Theme.bind(f, "BackgroundColor3", "bgLow")
	stroke(f)
	vlist(f, 10)
	local order = 0
	local function nextOrder() order = order + 1; return order end
	if spec.long then
		local l = label(f, spec.long, 11.5, "sub"); l.Size = UDim2.new(1, 0, 0, 0); l.AutomaticSize = Enum.AutomaticSize.Y
		l.TextWrapped = true; l.TextTruncate = Enum.TextTruncate.None; l.LayoutOrder = nextOrder()
	end
	local lives = {}
	local ctx = setmetatable({ live = function(fn) lives[#lives + 1] = fn end }, { __index = self:_ctx() })
	local pair -- the current two-per-line holder for buttons
	for _, s in ipairs(spec.settings) do
		local parent = f
		if s.type == "button" then
			if not pair then
				pair = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = nextOrder(),
					Parent = f })
				new("UIGridLayout", { CellSize = UDim2.new(0.5, -4, 0, 32), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder,
					Parent = pair })
			end
			parent = pair
		else
			pair = nil
		end
		local ok, el = pcall(Controls.build, parent, s, spec.id, ctx)
		if ok and el then el.LayoutOrder = nextOrder()
		elseif not ok then warn("[Scrdsx Fling] control " .. spec.id .. "." .. tostring(s.key or s.name) .. ": " .. tostring(el)) end
	end
	c.wrap, c.inner, c.lives = wrap, outer, lives
	-- keep the wrapper as tall as its contents while open (a dropdown opening inside it, text wrapping, ...)
	outer:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if c.open and not c.animating then wrap.Size = UDim2.new(1, 0, 0, self:_innerHeight(c)) end
	end)
end

function Window:_innerHeight(c)
	local scale = c.row.AbsoluteSize.Y / ROW_H
	if scale <= 0 then scale = 1 end
	return math.floor(c.inner.AbsoluteSize.Y / scale + 0.5)
end

function Window:_expand(c, open, instant)
	local fresh = open and not c.wrap
	if fresh then self:_buildSettings(c) end
	c.open = open
	local tok = {}
	c.animTok = tok
	if c.chev then
		tween(c.chev, 0.25, { Rotation = open and 90 or 0 }, Quint)
		tween(c.arrow, 0.25, { TextColor3 = open and Theme.c.text or Theme.c.sub })
	end
	if not c.wrap then return end
	if open then
		for _, fn in ipairs(c.lives) do pcall(fn) end
		c.wrap.Visible = true
		c.animating = true
		task.spawn(function()
			if fresh then U.RunService.Heartbeat:Wait() end -- let the new controls lay out first
			if c.animTok ~= tok then return end
			local h = self:_innerHeight(c)
			local d = instant and 0 or math.clamp(0.18 + h / 1800, 0.2, 0.34)
			tween(c.wrap, d, { Size = UDim2.new(1, 0, 0, h) }, Quint)
			task.wait(d)
			if c.animTok ~= tok then return end
			c.animating = false
			c.wrap.Size = UDim2.new(1, 0, 0, self:_innerHeight(c))
		end)
	else
		c.animating = true
		local d = instant and 0 or 0.22
		tween(c.wrap, d, { Size = UDim2.new(1, 0, 0, 0) }, Quint)
		task.delay(d, function()
			if c.animTok ~= tok then return end
			c.animating = false
			c.wrap.Visible = false
		end)
	end
end

-- jump to a feature and open its settings
function Window:select(spec)
	for _, c in ipairs(self.cards) do
		if c.spec == spec then
			if self.query ~= "" then self.search.Text = "" end
			if not self.current or self.current.id ~= spec.page then self:setPage(spec.page) end
			self:_expand(c, true)
			task.delay(0.05, function()
				local y = c.block.AbsolutePosition.Y - self.grid.AbsolutePosition.Y
				local scale = c.row.AbsoluteSize.Y / ROW_H
				if scale <= 0 then scale = 1 end
				local target = math.max(0, self.grid.CanvasPosition.Y + y / scale - 24)
				tween(self.grid, 0.3, { CanvasPosition = Vector2.new(0, target) }, Quint)
			end)
			return
		end
	end
end

-- FILTER / LIVE TEXT -----------------------------------------------------------------------------------------------------------------
function Window:_filter(fromSearch)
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
	if q ~= "" then
		self.pageTitle.Text, self.pageSub.Text = "Search", "Everything matching \"" .. q .. "\""
	elseif self.current then
		self.pageTitle.Text, self.pageSub.Text = self.current.name, self.current.subtitle
	end
	self.shown = total
	self:_counts()
	if fromSearch then
		self.grid.CanvasPosition = Vector2.zero
		self:_pageFade()
	end
end

function Window:_counts()
	local on = 0
	for _, c in ipairs(self.cards) do
		if c.block.Visible and c.spec.toggle and c.spec.cfg.enabled then on = on + 1 end
	end
	local n = self.shown or 0
	local t = ('%d feature%s  <font color="#%s">·</font>  %d on'):format(n, n == 1 and "" or "s", U.hex(Theme.c.dim), on)
	if self.pageCount.Text ~= t then self.pageCount.Text = t end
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
	self:_counts()
	local a = active .. " active"
	if self.activeLabel.Text ~= a then self.activeLabel.Text = a end
	if self.statusFn then
		local ok, s = pcall(self.statusFn)
		if ok and s and self.statusLabel.Text ~= s then self.statusLabel.Text = s end
	end
end

function Window:setStatusSource(fn) self.statusFn = fn end

-- VISIBILITY / DRAG / SCALE ----------------------------------------------------------------------------------------------------------
function Window:setVisible(v)
	if v == self.visible and self.holder.Visible == v then return end
	self.visible = v
	local dimOn = self.dim ~= false
	if v then
		self.holder.Visible = true
		self.backdrop.Visible = dimOn
		self.backdrop.BackgroundTransparency = 1
		tween(self.backdrop, 0.25, { BackgroundTransparency = 0.55 }, Sine)
		self.uiScale.Scale = self.scale * 0.96
		tween(self.uiScale, 0.3, { Scale = self.scale }, Quint)
		fadeThrough(self, "root", self.root, self.holder, self.rootFade, true, 0.22)
		self:_tick()
	else
		tween(self.backdrop, 0.18, { BackgroundTransparency = 1 }, Sine)
		tween(self.uiScale, 0.18, { Scale = self.scale * 0.97 }, Quint)
		fadeThrough(self, "root", self.root, self.holder, self.rootFade, false, 0.16)
		local tok = self.fadeTok.root
		task.delay(0.18, function()
			if self.visible or self.fadeTok.root ~= tok then return end
			self.holder.Visible = false
			self.backdrop.Visible = false
		end)
	end
	if self.onVisible then pcall(self.onVisible, v) end
end

function Window:toggle() self:setVisible(not self.visible) end

-- Herbata's sizing: about 74% x 78% of the screen, capped at 1000 x 620, never below 780 x 480 (then it scales down instead).
function Window:_autoScale()
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1600, 900)
	local us = self.userScale
	local w = math.clamp(vp.X * 0.76 / us, 820, 1060)
	local h = math.clamp(vp.Y * 0.8 / us, 500, 660)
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
		-- keep at least the header on screen: the window's centre may move at most (screen - 120 px) / 2 from the middle
		local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1600, 900)
		local size = self.holder.AbsoluteSize
		local mx = math.max(0, (vp.X + size.X) / 2 - 140)
		local my = math.max(0, (vp.Y + size.Y) / 2 - 60)
		local x = math.clamp(origin.X.Offset + d.X, -mx, mx)
		local y = math.clamp(origin.Y.Offset + d.Y, -(vp.Y - size.Y) / 2 - 10, my)
		local goal = UDim2.new(origin.X.Scale, x, origin.Y.Scale, y)
		tween(self.holder, 0.08, { Position = goal }, Sine) -- a touch of smoothing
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
	local st = stroke(card, "strokeHi")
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
