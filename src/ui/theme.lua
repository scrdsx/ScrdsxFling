-- Colour tokens + presets. Every themed property is registered with Theme.bind(instance, property, token), so switching preset or
-- accent re-colours the whole UI in one pass (weak table: destroyed instances drop out by themselves).
local Theme = {}

local function pickFont(name, fallback)
	local ok, f = pcall(function() return Enum.Font[name] end)
	return (ok and f) or fallback
end
Theme.font = pickFont("BuilderSansMedium", Enum.Font.Gotham)
Theme.semi = pickFont("BuilderSansBold", Enum.Font.GothamMedium)
Theme.bold = pickFont("BuilderSansExtraBold", Enum.Font.GothamBold)
Theme.mono = pickFont("RobotoMono", Enum.Font.Code)

-- Herbata's click-GUI palette: one neutral near-black window (#11141C), cards a faint white on top of it, hairline borders,
-- and a single accent spent only on what is switched on. Presets change the accent only.
local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end
local BG = rgb(17, 20, 28)
Theme.PRESETS = {
	{ name = "Gold", accent = rgb(240, 182, 48), bg = rgb(20, 17, 12) },
	{ name = "Silver", accent = rgb(194, 200, 210), bg = BG },
	{ name = "Blue", accent = rgb(110, 156, 255), bg = BG },
	{ name = "Violet", accent = rgb(160, 128, 255), bg = BG },
	{ name = "Mint", accent = rgb(110, 214, 160), bg = BG },
	{ name = "Rose", accent = rgb(255, 110, 130), bg = BG },
	{ name = "Amber", accent = rgb(240, 190, 96), bg = BG },
}
Theme.PRESET_NAMES = {}
for i, p in ipairs(Theme.PRESETS) do Theme.PRESET_NAMES[i] = p.name end

local WHITE = rgb(255, 255, 255)
-- white laid over a colour at alpha a (how Herbata's white-alpha surfaces look over the window)
local function over(c, a) return c:Lerp(WHITE, a) end

function Theme.build(bg, accent)
	local card = over(bg, 0.065)
	return {
		grad1 = accent, grad2 = accent,
		bg = bg,                               -- window
		bgLow = bg:Lerp(rgb(0, 0, 0), 0.18),   -- settings pane, window bottom
		panel = card,                          -- cards, search, pills
		row = card,
		hover = over(bg, 0.115),
		cardOn = card:Lerp(accent, 0.07),      -- a card whose feature is on
		elem = over(card, 0.12),               -- switch track off, slider track, inputs
		stroke = over(bg, 0.086),              -- hairlines, card borders
		strokeHi = over(bg, 0.14),             -- window border
		text = rgb(237, 239, 248),
		title = rgb(237, 239, 248):Lerp(accent:Lerp(WHITE, 0.35), 0.45),
		sub = rgb(155, 161, 181),
		dim = rgb(94, 100, 120),
		knobOff = rgb(180, 185, 194),
		accent = accent,
		accentText = accent:Lerp(WHITE, 0.2),
		accentSoft = bg:Lerp(accent, 0.13),
		accentLine = bg:Lerp(accent, 0.4),
		onAccent = (accent.R * 0.299 + accent.G * 0.587 + accent.B * 0.114) > 0.6 and rgb(20, 22, 27) or WHITE,
		good = rgb(110, 214, 150),
		warn = rgb(240, 186, 90),
		bad = rgb(255, 74, 94),
		shadow = rgb(0, 0, 0),
	}
end

Theme.c = Theme.build(Theme.PRESETS[1].bg, Theme.PRESETS[1].accent)

local bound = setmetatable({}, { __mode = "k" }) -- instance -> { prop = token }
local hooks = {}

function Theme.bind(inst, prop, token)
	local t = bound[inst]
	if not t then t = {}; bound[inst] = t end
	t[prop] = token
	inst[prop] = Theme.c[token]
	return inst
end

-- functions that redraw state-dependent colours (switch on/off etc.) after a palette change
function Theme.onChange(fn) hooks[#hooks + 1] = fn end

function Theme.apply(bg, accent)
	Theme.c = Theme.build(bg, accent)
	for inst, props in pairs(bound) do
		for prop, token in pairs(props) do
			pcall(function() inst[prop] = Theme.c[token] end)
		end
	end
	for _, fn in ipairs(hooks) do pcall(fn) end
end

function Theme.preset(name)
	for _, p in ipairs(Theme.PRESETS) do if p.name == name then return p end end
	return Theme.PRESETS[1]
end

return Theme
