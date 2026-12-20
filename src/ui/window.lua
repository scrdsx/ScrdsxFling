-- The menu, laid out like Herbata's click GUI (gui/vector/Dashboard + ModuleCard + ModuleSettingsPane):
--   window   one rounded (18) near-black window, 1px faint border, no glow
--   header   56 tall: logo + name + version pill | "N active" pill, search, round close. Hairline under it.
--   sidebar  210 wide: "MODULES" section (icon, name, module count), "CLIENT" section (Settings).
--            Active row = filled + short accent bar on its left edge. Account block (avatar, name, live status) at the bottom.
--   content  page title + subtitle, "N modules" on the right, then a grid of cards: 3 columns, 2 while the settings pane is open.
--   card     92 tall, radius 12: title, two-line muted description, switch bottom-left, gear top-right.
--            Left click toggles (opens settings for cards without a switch), gear / right click opens the settings pane.
--   pane     slides in from the right: icon tile, name, "Page • N settings", close; description; one row per setting with hairlines.
-- Toasts sit bottom-centre like Herbata's.
local U = __import("core/util")
local Config = __import("core/config")
local Maid = __import("core/maid")
local Theme = __import("ui/theme")
local Controls = __import("ui/controls")
local Icons = __import("core/icons")
local Logo = __import("core/logo")

local new, corner, tween, pad = U.new, U.corner, U.tween, U.pad
local label = Controls.label

local W, H = 980, 620
local HEAD, SIDE, PANE = 56, 210, 350
local CARD_H, GAP = 92, 12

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

function Window.new(opts)
	local self = setmetatable({
		maid = Maid.new(), pages = {}, pageById = {}, cards = {}, current = nil, query = "", visible = true, capturing = false,
		scale = 1, userScale = 1, paneOpen = nil,
	}, Window)
	local maid = self.maid

	local gui = maid:give(U.screen(50))
	self.gui = gui
	-- Herbata dims the world behind the open GUI
	self.backdrop = new("Frame", { Name = "Dim", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.55,
		BorderSizePixel = 0, ZIndex = 0, Parent = gui })
	local holder = new("Frame", { Name = "Root", Size = UDim2.fromOffset(W, H), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1, Parent = gui })
	self.holder = holder
	self.uiScale = new("UIScale", { Parent = holder })
	-- a Modal button frees the mouse while the menu is open (the game locks it in shoulder view)
	new("TextButton", { Modal = true, BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Parent = holder })

	-- soft shadow
	for i = 1, 3 do
		new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 4), Size = UDim2.new(1, i * 8, 1, i * 8),
			BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.82 + i * 0.05, BorderSizePixel = 0, ZIndex = 0, Parent = holder }, { corner(18 + i * 4) })
	end
	local root = new("Frame", { Name = "Window", Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, BackgroundTransparency = 0.03, ClipsDescendants = true,
		Parent = holder }, { corner(18) })
	Theme.bind(root, "BackgroundColor3", "bg")
	stroke(root, "strokeHi")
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
function Window:_buildHeader(opts)
	local head = new("Frame", { Size = UDim2.new(1, 0, 0, HEAD), BackgroundTransparency = 1, Parent = self.root })
	self.head = head
	Logo.Make(head, 26, UDim2.fromOffset(20, 15))
	local brand = new("Frame", { Position = UDim2.fromOffset(54, 0), Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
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
	close.MouseEnter:Connect(function() tween(close, 0.12, { BackgroundColor3 = Theme.c.hover }); cx.TextColor3 = Theme.c.text end)
	close.MouseLeave:Connect(function() tween(close, 0.12, { BackgroundColor3 = Theme.c.panel }); cx.TextColor3 = Theme.c.sub end)
	close.MouseButton1Click:Connect(function() self:setVisible(false) end)

	-- search
	local sb = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -54, 0.5, 0), Size = UDim2.fromOffset(220, 30), BorderSizePixel = 0,
		Parent = head }, { corner(15) })
	Theme.bind(sb, "BackgroundColor3", "panel")
	local sbSt = stroke(sb)
	local g = label(sb, "⌕", 15, "dim", Theme.font, Enum.TextXAlignment.Center); g.Position = UDim2.fromOffset(6, 0); g.Size = UDim2.fromOffset(22, 30)
	local box = new("TextBox", { Position = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -40, 1, 0), BackgroundTransparency = 1, Font = Theme.font, TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left, PlaceholderText = "Search modules...", ClearTextOnFocus = false, Text = "", Parent = sb })
	Theme.bind(box, "TextColor3", "text"); Theme.bind(box, "PlaceholderColor3", "dim")
	box.Focused:Connect(function() sbSt.Color = Theme.c.strokeHi end)
	box.FocusLost:Connect(function() sbSt.Color = Theme.c.stroke end)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		self.query = box.Text:lower():gsub("^%s+", ""):gsub("%s+$", "")
		self:_filter()
	end)
	self.search = box

	-- "N active"
	local act = new("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -284, 0.5, 0), Size = UDim2.fromOffset(0, 24),
		AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, Parent = head }, { corner(12), pad(10, 10, 0, 0) })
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
	local list = new("Frame", { Position = UDim2.fromOffset(12, 10), Size = UDim2.new(1, -24, 1, -90), BackgroundTransparency = 1, Parent = side })
	new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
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
	local l = label(self.sideList, name, 9.5, "dim", Theme.semi)
	l.Size = UDim2.new(1, 0, 0, self.sectionCount == 0 and 24 or 36); l.TextYAlignment = Enum.TextYAlignment.Bottom; l.LayoutOrder = base
	pad(10, 0, 0, 6).Parent = l
	self.sectionCount = self.sectionCount + 1
	s = { base = base, n = 0 }
	self.sections[name] = s
	return s
end

function Window:addPage(p)
	local idx = #self.pages + 1
	local sec = self:_section(p.section or "MODULES")
	sec.n = sec.n + 1
	local page = { id = p.id, name = p.name, subtitle = p.subtitle or "", iconIndex = p.icon, index = idx, count = 0 }
	self.pages[idx] = page
	self.pageById[p.id] = page

	local b = new("TextButton", { Size = UDim2.new(1, 0, 0, 34), AutoButtonColor = false, Text = "", BorderSizePixel = 0, BackgroundTransparency = 1,
		LayoutOrder = sec.base + sec.n, Parent = self.sideList }, { corner(9) })
	Theme.bind(b, "BackgroundColor3", "panel")
	local bar = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(3, 14), BorderSizePixel = 0,
		Visible = false, Parent = b }, { corner(2) })
	Theme.bind(bar, "BackgroundColor3", "accent")
	local ic = p.icon and icon(b, p.icon, 15, UDim2.fromOffset(13, 9), "sub")
	local t = label(b, p.name, 12.5, "sub", Theme.font); t.Position = UDim2.fromOffset(ic and 38 or 14, 0); t.Size = UDim2.new(1, -80, 1, 0)
	local c = label(b, "", 11.5, "dim", Theme.font, Enum.TextXAlignment.Right); c.AnchorPoint = Vector2.new(1, 0)
	c.Position = UDim2.new(1, -12, 0, 0); c.Size = UDim2.fromOffset(30, 34)
	page.btn, page.text, page.bar, page.iconImg, page.countLabel = b, t, bar, ic, c
	b.MouseButton1Click:Connect(function() self:setPage(p.id) end)
	b.MouseEnter:Connect(function() if self.current ~= page then tween(b, 0.12, { BackgroundTransparency = 0.5 }) end end)
	b.MouseLeave:Connect(function() if self.current ~= page then tween(b, 0.12, { BackgroundTransparency = 1 }) end end)
	return page
end

function Window:setPage(id)
	local page = self.pageById[id]
	if not page then return end
	self.current = page
	for _, p in ipairs(self.pages) do
		local on = p == page
		tween(p.btn, 0.15, { BackgroundTransparency = on and 0 or 1 })
		p.bar.Visible = on
		p.text.TextColor3 = on and Theme.c.text or Theme.c.sub
		p.text.Font = on and Theme.semi or Theme.font
		if p.iconImg then p.iconImg.ImageColor3 = on and Theme.c.text or Theme.c.sub end
	end
	if self.query ~= "" then self.search.Text = "" end
	self:_closePane()
	self:_filter()
	self.grid.CanvasPosition = Vector2.zero
end

-- CONTENT ----------------------------------------------------------------------------------------------------------------------------
function Window:_buildContent()
	local content = new("Frame", { Position = UDim2.fromOffset(SIDE + 1, HEAD + 1), Size = UDim2.new(1, -(SIDE + 1), 1, -(HEAD + 1)), BackgroundTransparency = 1,
		ClipsDescendants = true, Parent = self.root })
	self.content = content

	local left = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = content })
	self.left = left
	self.pageTitle = label(left, "", 17, "title", Theme.semi); self.pageTitle.Position = UDim2.fromOffset(20, 16); self.pageTitle.Size = UDim2.new(1, -150, 0, 22)
	self.pageSub = label(left, "", 10.5, "sub"); self.pageSub.Position = UDim2.fromOffset(20, 38); self.pageSub.Size = UDim2.new(1, -150, 0, 16)
	self.pageCount = label(left, "", 11.5, "dim", Theme.font, Enum.TextXAlignment.Right); self.pageCount.AnchorPoint = Vector2.new(1, 0)
	self.pageCount.Position = UDim2.new(1, -20, 0, 16); self.pageCount.Size = UDim2.fromOffset(120, 22)

	local grid = new("ScrollingFrame", { Position = UDim2.fromOffset(0, 64), Size = UDim2.new(1, 0, 1, -64), BackgroundTransparency = 1, BorderSizePixel = 0,
		ScrollBarThickness = 2, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Parent = left })
	Theme.bind(grid, "ScrollBarImageColor3", "strokeHi")
	pad(16, 16, 3, 16).Parent = grid
	self.layout = new("UIGridLayout", { CellPadding = UDim2.fromOffset(GAP, GAP), SortOrder = Enum.SortOrder.LayoutOrder, Parent = grid })
	self.grid = grid
	self.empty = label(left, "Nothing here.", 12.5, "dim"); self.empty.Position = UDim2.fromOffset(20, 78); self.empty.Size = UDim2.new(1, -40, 0, 20)
	self.empty.Visible = false
	self:_columns(3)

	-- settings pane (slides in from the right edge of the content area)
	local pane = new("Frame", { Position = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0, PANE, 1, 0), BorderSizePixel = 0, Visible = false, Parent = content })
	Theme.bind(pane, "BackgroundColor3", "bgLow")
	hair(pane, { Size = UDim2.new(0, 1, 1, 0) })
	self.pane = pane
end

function Window:_columns(n)
	local off = -math.floor(GAP * (n - 1) / n + 0.5)
	self.layout.CellSize = UDim2.new(1 / n, off, 0, CARD_H)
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

-- CARDS ------------------------------------------------------------------------------------------------------------------------------
function Window:addFeature(spec)
	local page = self.pageById[spec.page]
	assert(page, "feature " .. spec.id .. " is on unknown page " .. tostring(spec.page))
	page.count = page.count + 1
	page.countLabel.Text = tostring(page.count)

	local card = new("TextButton", { AutoButtonColor = false, Text = "", BorderSizePixel = 0, Visible = false, LayoutOrder = #self.cards + 1, Parent = self.grid },
		{ corner(12) })
	Theme.bind(card, "BackgroundColor3", "panel")
	local st = stroke(card)
	new("Frame", { Position = UDim2.fromOffset(14, 0), Size = UDim2.new(1, -28, 0, 1), BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.94,
		BorderSizePixel = 0, Parent = card }) -- faint lit top edge
	local title = label(card, spec.name, 13.5, "title", Theme.semi); title.Position = UDim2.fromOffset(13, 11); title.Size = UDim2.new(1, -50, 0, 18)
	local desc = label(card, spec.desc or "", 11.5, "sub"); desc.Position = UDim2.fromOffset(13, 31); desc.Size = UDim2.new(1, -26, 0, 30)
	desc.TextWrapped = true; desc.TextYAlignment = Enum.TextYAlignment.Top
	local status = label(card, "", 10.5, "dim", Theme.font, Enum.TextXAlignment.Right); status.AnchorPoint = Vector2.new(1, 1)
	status.Position = UDim2.new(1, -13, 1, -10); status.Size = UDim2.new(1, -80, 0, 18)

	local c = { spec = spec, card = card, status = status, page = page,
		hay = (spec.name .. " " .. (spec.desc or "") .. " " .. (spec.section or "") .. " " .. (spec.keywords or "")):lower() }

	-- gear (bright only when there is something to set besides the toggle key)
	local hasSettings = #spec.settings > (spec.toggle and 1 or 0)
	local gear = new("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 8), Size = UDim2.fromOffset(24, 24), BackgroundTransparency = 1,
		AutoButtonColor = false, Text = "", Parent = card }, { corner(7) })
	Theme.bind(gear, "BackgroundColor3", "hover")
	local gi = icon(gear, 9, 14, UDim2.fromOffset(5, 5), hasSettings and "sub" or "dim")
	if not gi then local g = label(gear, "⚙", 14, hasSettings and "sub" or "dim", Theme.font, Enum.TextXAlignment.Center); g.Size = UDim2.fromScale(1, 1) end
	gear.MouseEnter:Connect(function() gear.BackgroundTransparency = 0 end)
	gear.MouseLeave:Connect(function() gear.BackgroundTransparency = 1 end)
	gear.MouseButton1Click:Connect(function() self:_openPane(c) end)

	local hovered = false
	local function paint()
		local on = spec.toggle and spec.cfg.enabled
		local base = on and Theme.c.cardOn or Theme.c.panel
		card.BackgroundColor3 = hovered and base:Lerp(Theme.c.hover, 0.75) or base
		st.Color = hovered and Theme.c.strokeHi or Theme.c.stroke
	end
	Theme.onChange(paint)

	if spec.toggle then
		local sw = Controls.switch(card, UDim2.new(0, 13, 1, -28))
		sw.set(spec.cfg.enabled)
		sw.button.MouseButton1Click:Connect(function() Config.set(spec.id, "enabled", not spec.cfg.enabled) end)
		Config.on(spec.id, "enabled", function(v) sw.set(v, true); paint() end)
		card.MouseButton1Click:Connect(function() Config.set(spec.id, "enabled", not spec.cfg.enabled) end)
	else
		local open = label(card, "Open  ›", 11.5, "sub", Theme.font); open.Position = UDim2.new(0, 13, 1, -30); open.Size = UDim2.fromOffset(80, 20)
		card.MouseButton1Click:Connect(function() self:_openPane(c) end)
	end
	card.MouseButton2Click:Connect(function() self:_openPane(c) end)
	card.MouseEnter:Connect(function() hovered = true; paint() end)
	card.MouseLeave:Connect(function() hovered = false; paint() end)
	paint()

	table.insert(self.cards, c)
	return c
end

-- SETTINGS PANE ----------------------------------------------------------------------------------------------------------------------
function Window:_buildPane(c)
	local spec = c.spec
	local f = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = self.pane })
	local tile = new("Frame", { Position = UDim2.fromOffset(16, 14), Size = UDim2.fromOffset(32, 32), BorderSizePixel = 0, Parent = f }, { corner(9) })
	Theme.bind(tile, "BackgroundColor3", "panel"); stroke(tile)
	if c.page.iconIndex then icon(tile, c.page.iconIndex, 16, UDim2.fromOffset(8, 8), "text") end
	local t = label(f, spec.name, 13.5, "title", Theme.semi); t.Position = UDim2.fromOffset(58, 14); t.Size = UDim2.new(1, -110, 0, 18)
	local n = #spec.settings + (spec.toggle and 1 or 0)
	local sub = label(f, c.page.name .. "  •  " .. n .. " setting" .. (n == 1 and "" or "s"), 10.5, "sub"); sub.Position = UDim2.fromOffset(58, 32)
	sub.Size = UDim2.new(1, -110, 0, 14)
	local close = new("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 16), Size = UDim2.fromOffset(28, 28), AutoButtonColor = false,
		Text = "", BorderSizePixel = 0, Parent = f }, { corner(14) })
	Theme.bind(close, "BackgroundColor3", "panel")
	local cx = label(close, "×", 17, "sub", Theme.font, Enum.TextXAlignment.Center); cx.Size = UDim2.fromScale(1, 1)
	close.MouseButton1Click:Connect(function() self:_closePane() end)

	local scroll = new("ScrollingFrame", { Position = UDim2.fromOffset(0, 58), Size = UDim2.new(1, 0, 1, -58), BackgroundTransparency = 1, BorderSizePixel = 0,
		ScrollBarThickness = 2, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Parent = f })
	Theme.bind(scroll, "ScrollBarImageColor3", "strokeHi")
	pad(16, 16, 4, 20).Parent = scroll
	new("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = scroll })
	local order = 0
	local function nextOrder() order = order + 1; return order end
	if spec.long or spec.desc then
		local l = label(scroll, spec.long or spec.desc, 11.5, "sub"); l.Size = UDim2.new(1, 0, 0, 0); l.AutomaticSize = Enum.AutomaticSize.Y
		l.TextWrapped = true; l.TextTruncate = Enum.TextTruncate.None; l.LayoutOrder = nextOrder()
	end
	local lives = {}
	local ctx = setmetatable({ live = function(fn) lives[#lives + 1] = fn end }, { __index = self:_ctx() })
	local list = {}
	if spec.toggle then list[1] = { key = "enabled", type = "toggle", name = "Enabled" } end
	for _, s in ipairs(spec.settings) do list[#list + 1] = s end
	for _, s in ipairs(list) do
		hair(scroll, { Size = UDim2.new(1, 0, 0, 1), LayoutOrder = nextOrder() })
		local ok, el = pcall(Controls.build, scroll, s, spec.id, ctx)
		if ok and el then el.LayoutOrder = nextOrder()
		elseif not ok then warn("[Scrdsx Fling] control " .. spec.id .. "." .. tostring(s.key or s.name) .. ": " .. tostring(el)) end
	end
	c.paneFrame, c.lives = f, lives
end

function Window:_openPane(c)
	if not c.paneFrame then self:_buildPane(c) end
	if self.paneOpen and self.paneOpen ~= c then self.paneOpen.paneFrame.Visible = false end
	self.paneOpen = c
	c.paneFrame.Visible = true
	for _, fn in ipairs(c.lives) do pcall(fn) end
	if not self.pane.Visible then
		self.pane.Visible = true
		self.pane.Position = UDim2.new(1, 0, 0, 0)
		tween(self.pane, 0.22, { Position = UDim2.new(1, -PANE, 0, 0) }, Enum.EasingStyle.Quint)
		self.left.Size = UDim2.new(1, -PANE, 1, 0)
		self:_columns(2)
	end
end

function Window:_closePane()
	if not self.paneOpen then return end
	self.paneOpen.paneFrame.Visible = false
	self.paneOpen = nil
	self.pane.Visible = false
	self.left.Size = UDim2.fromScale(1, 1)
	self:_columns(3)
end

-- open a feature's settings (and its page)
function Window:select(spec)
	for _, c in ipairs(self.cards) do
		if c.spec == spec then
			if self.query == "" and (not self.current or self.current.id ~= spec.page) then self:setPage(spec.page) end
			self:_openPane(c)
			return
		end
	end
end

-- FILTER / LIVE TEXT -----------------------------------------------------------------------------------------------------------------
function Window:_filter()
	local q, n = self.query, 0
	for _, c in ipairs(self.cards) do
		local show
		if q ~= "" then show = c.hay:find(q, 1, true) ~= nil
		else show = self.current ~= nil and c.spec.page == self.current.id end
		c.card.Visible = show
		if show then n = n + 1 end
	end
	if q ~= "" then
		self.pageTitle.Text, self.pageSub.Text = "Search", "Everything matching \"" .. q .. "\""
	elseif self.current then
		self.pageTitle.Text, self.pageSub.Text = self.current.name, self.current.subtitle
	end
	self.pageCount.Text = n .. " module" .. (n == 1 and "" or "s")
	self.empty.Text = q ~= "" and "No modules match that." or "Nothing here."
	self.empty.Visible = n == 0
end

function Window:_tick()
	local active = 0
	for _, c in ipairs(self.cards) do
		if c.spec.toggle and c.spec.cfg.enabled then active = active + 1 end
		if c.card.Visible and c.spec.status then
			local ok, s = pcall(c.spec.status, c.spec.cfg)
			s = ok and tostring(s or "") or "error"
			if c.status.Text ~= s then c.status.Text = s end
		end
	end
	self.activeLabel.Text = active .. " active"
	if self.paneOpen then for _, fn in ipairs(self.paneOpen.lives) do pcall(fn) end end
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

-- Herbata's sizing: about 74% x 78% of the screen, capped at 1000 x 620, never below 760 x 480 (then it scales down instead).
-- The UI scale is only your Menu scale setting; on small screens the window shrinks as a whole so nothing overlaps.
function Window:_autoScale()
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1600, 900)
	local us = self.userScale
	local w = math.clamp(vp.X * 0.74 / us, 760, 1000)
	local h = math.clamp(vp.Y * 0.78 / us, 480, 620)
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
