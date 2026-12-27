-- SpellWisp
-- A small light that flies to the slot of whatever you cast on the gamepad crossbar, and on the
-- Paddle Pages slots if that addon is installed. Visual only: it never delays a cast and never
-- touches a protected frame. /wisp lists the commands.

local MEDIA = "Interface\\AddOns\\SpellWisp\\media\\"
local GLOW, STAR, RING = MEDIA .. "wisp-glow", MEDIA .. "wisp-star", MEDIA .. "wisp-ring"
local SMOKE, BEAM = MEDIA .. "wisp-smoke", MEDIA .. "wisp-beam"

local MODES = { "dart", "glide", "orbit", "comet", "blink" }
local TRAIL_LIFE = { dart = 0.22, glide = 0.45, orbit = 0.34, comet = 0.30, blink = 0.30 }
local DEFAULTS = { on = true, theme = "light", mode = "comet", speed = 0.16, size = 1, color = true, follow = true }

local NUM_TRAIL, NUM_SPARKS, NUM_RINGS, NUM_TICKS = 70, 60, 6, 40
local NUM_PUFFS, NUM_BEAMS, NUM_MOTES, MOTE_TAIL = 90, 7, 4, 9
local HISTORY = 256
local STEP = 0.004            -- motion is simulated in small steps so fast flights still curve
local RETURN_AFTER = 0.6      -- seconds it stays on a slot, or on a released page, so a cast is seen landing
local REST_RADIUS = 0.26      -- of the slot size; the small circle it makes in the middle of a page
local CAST_RADIUS = 0.74      -- of the slot size; the wisp and the ring it draws share it
local STOP_GRACE = 0.12       -- seconds to wait after a cast stops for word that it went off
local BIG_COOLDOWN, BIG_CAST = 60, 4 -- seconds; spells at or above either get the big effect

-- Trail color and how its sparks drift (vertical speed, sideways spread).
local BROKEN = { 1, 0.24, 0.16, drift = -95, spread = 10 }

-- Loose bits a theme can throw around.
local BITS = {
	smoke = { file = SMOKE, blend = "BLEND", color = { 0.14, 0.10, 0.09 }, spin = 1 },
	ash = { file = SMOKE, blend = "BLEND", color = { 0.62, 0.59, 0.57 }, spin = 1 },
	beam = { file = BEAM, blend = "ADD", color = { 0.14, 0.92, 0.80 }, spin = 0, radial = true },
	mote = { file = GLOW, blend = "ADD", color = { 0.45, 1, 0.85 }, spin = 0, sway = 10 },
}

-- A theme changes only the look; motion and timing are shared.
--   plain: color when no spell sets one     halo, glow, core, star: size and strength of the light
--   trail: how long the trail lasts         rise, curl: how it drifts
--   shed, hit, broken: bits given off all the time, on a hit, and when a cast is broken
--   beams: soft rays, faint rings and circling motes
local THEMES = { "light", "ember", "spirit" }
local LOOKS = {
	light = { plain = { 1, 0.80, 0.36, drift = -14, spread = 10 }, trail = 1, halo = 38, glow = 0.55, core = 13, star = 1 },
	ember = { plain = { 1, 0.40, 0.08, drift = 62, spread = 15 }, trail = 1.5, rise = 46, curl = 18, cool = { 0.85, 0.08, 0.02 },
		halo = 72, glow = 0.85, core = 32, star = 0.25, tint = { 1, 0.78, 0.42 }, flicker = 0.22, sparks = 2.6,
		shed = { kind = BITS.smoke, chance = 0.22, from = 7, to = 20, alpha = 0.38, rise = 42, life = 0.9 },
		hit = { kind = BITS.smoke, n = 5, speed = 50, from = 9, to = 24, alpha = 0.45, rise = 48, life = 0.8 },
		broken = { kind = BITS.ash, step = 1, speed = 22, from = 7, to = 17, alpha = 0.85, rise = -16, life = 1 } },
	spirit = { plain = { 0.08, 0.86, 0.74, drift = 14, spread = 20 }, trail = 1.6, rise = 3, curl = 12, cool = { 0.04, 0.42, 0.50 },
		halo = 62, glow = 0.75, core = 19, star = 0.2, flicker = 0.07, sparks = 1.3, beams = true,
		hit = { kind = BITS.beam, n = 8, speed = 45, from = 50, to = 115, alpha = 0.9, life = 0.42 },
		broken = { kind = BITS.mote, step = 2, speed = 65, from = 10, to = 5, alpha = 0.9, rise = -45, life = 0.9 } },
}

local ELEMENTS = {
	{ { "fire", "flame", "pyro", "scorch", "immolat", "burn", "lava", "ember", "incinerat", "hellfire" },
		{ 1, 0.45, 0.14, drift = 38, spread = 12 } },
	{ { "frost", "ice", "blizzard", "cold", "chill", "water" }, { 0.35, 0.80, 1, drift = -20, spread = 8 } },
	{ { "lightning", "thunder", "shock", "storm" }, { 0.45, 0.62, 1, drift = 0, spread = 46 } },
	{ { "shadow", "curse", "corruption", "drain", "death", "doom", "mind", "plague" },
		{ 0.62, 0.36, 1, drift = 12, spread = 14 } },
	{ { "arcane", "polymorph", "evocation", "blink" }, { 1, 0.42, 0.92, drift = 4, spread = 22 } },
	{ { "heal", "renew", "rejuv", "regrowth", "wild", "nature", "poison", "venom", "sting", "wrath", "thorns" },
		{ 0.42, 1, 0.42, drift = 16, spread = 14 } },
}

local sqrt, sin, cos, pi = math.sqrt, math.sin, math.cos, math.pi
local min, max, random = math.min, math.max, math.random

local db                      -- SpellWispDB
local root                    -- unprotected frame that holds every texture
local head, trail, sparks, rings, ticks = {}, {}, {}, {}, {}
local puffs = {}              -- loose bits a theme throws around
local beams, halos, motes = {}, {}, {} -- for a theme with "beams"
local slots = { L = {}, R = {} }
local clock = 0

local x, y, vx, vy = 0, 0, 0, 0
local angle, placed, fade = 0, false, 0
local home                    -- the button or resting spot it is on, or flying to
local flight                  -- { t, dur, x0, y0, vx0, vy0, impact, big }
local cast                    -- { guid, from, to, channel, big, id, p, stopped }
local stun                    -- 1 -> 0 after a cast is broken: dull and sagging
local sent                    -- { guid, btn, hit } of the last spell sent
local pending                 -- slot pressed while another cast is still going
local dive                    -- 1 -> 0 right after a cast goes off
local look = LOOKS.light
local color = look.plain
local heldSide                -- paddle page being held, "L" or "R"
local activePage              -- "L", "R" or a native bar: the page in use right now
local moveAt                  -- when to move over to it
local pressed, pressedAt = nil, 0
local rests = {}              -- page -> its resting spot, between the D-pad and the face buttons
local nextLook = 0
local demo

local hx, hy, ht, hn = {}, {}, {}, 0 -- where it has been (ring buffer)
local nextSpark, nextRing, nextPuff = 1, 1, 1
local sparkDebt = 0

local function say(...) print("|cff66ccffSpellWisp|r", ...) end

local function IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) end

-- Cast ids can be missing or secret; only a readable mismatch counts as a different cast.
local function OtherCast(a, b)
	if a == nil or b == nil or IsSecret(a) or IsSecret(b) then return false end
	return a ~= b
end

---------------------------------------------------------------------------
-- Finding the slot that was used
---------------------------------------------------------------------------
local function SpellName(id)
	if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
	return (GetSpellInfo(id))
end

-- Same spell, or another rank of it.
local function SameSpell(a, b)
	if not a or not b or IsSecret(a) or IsSecret(b) then return false end
	if a == b then return true end
	local na, nb = SpellName(a), SpellName(b)
	if IsSecret(na) or IsSecret(nb) then return false end
	return na ~= nil and na == nb
end

local function ItemSpellID(item)
	local f = (C_Item and C_Item.GetItemSpell) or GetItemSpell
	if f then return (select(2, f(item))) end
end

local function PageSlotSpell(btn)
	local d = btn.data
	if not d then return nil end
	if d.t == "spell" then return d.id end
	if d.t == "item" then return ItemSpellID(d.id) end
	if d.t == "macro" and GetMacroSpell then return (GetMacroSpell(d.name)) end
end

local function NativeUnit()
	local main = GamepadMainActionBarFrame
	return main and main.PageUnit
end

-- The native crossbar is four bars: base, LT, RT and LT + RT. A stance or possess bar can take one's place.
local LAYERS = { { "Top", "topBar" }, { "Left", "leftBar" }, { "Right", "rightBar" }, { "Bottom", "bottomBar" } }

local function NativeBar(unit, layer)
	local anchor = unit[layer[1] .. "CenteredAnchor"]
	if anchor then
		for _, bar in ipairs(unit.overrideBars or {}) do
			if bar:GetParent() == anchor and bar:IsShown() then return bar end
		end
	end
	return (unit.actionBars and unit.actionBars[layer[2]]) or (anchor and anchor.Bar)
end

-- The native bar in use, and whether it is the base one (no trigger held).
local function ActiveBar()
	local unit = NativeUnit()
	if not unit then return nil, true end
	for i = 2, 4 do
		local bar = NativeBar(unit, LAYERS[i])
		if bar and (unit.activeBar == bar or (unit.activeBar == nil and bar.actionBarScaledUp)) then return bar, false end
	end
	return NativeBar(unit, LAYERS[1]), true
end

local barButtons, pageOf = {}, {}

local function BarButtons(bar)
	local list = barButtons[bar]
	if list then return list end
	list = {}
	for _, group in ipairs({ bar.Left or false, bar.Right or false }) do
		for i = 1, 4 do list[#list + 1] = group and group["ActionButton" .. i] or nil end
	end
	if #list == 0 and bar.GetActionButtonByIndex then
		for i = 1, 8 do list[#list + 1] = bar:GetActionButtonByIndex(i) end
	end
	for _, b in ipairs(list) do pageOf[b] = bar end
	if #list > 0 then barButtons[bar] = list end
	return list
end

-- Calls fn(button) for each native crossbar button, the active bar first, until it returns true.
local function EachNative(fn)
	local unit = NativeUnit()
	if not unit then return nil end
	local active = ActiveBar()
	local function Try(bar)
		for _, b in ipairs(BarButtons(bar)) do
			if fn(b) then return b end
		end
	end
	local found = active and Try(active)
	for i = 1, 4 do
		if found then return found end
		local bar = NativeBar(unit, LAYERS[i])
		if bar and bar ~= active then found = Try(bar) end
	end
	return found
end

-- What a native button holds. Depending on the bar, its action slot is a field, an attribute,
-- worked out from the page shown, or the button's id.
local function NativeAction(btn)
	local function Info(slot)
		slot = not IsSecret(slot) and tonumber(slot)
		if not slot or slot <= 0 then return nil end
		local kind, id, sub = GetActionInfo(slot)
		if IsSecret(kind) or IsSecret(id) then return nil end
		return kind, id, sub
	end
	local kind, id, sub = Info(btn.action)
	if not kind and btn.GetAttribute then kind, id, sub = Info(btn:GetAttribute("action")) end
	local util, unit = GamepadActionBarBindingUtil, NativeUnit()
	if not kind and util and util.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID and btn.pageUnitSlotID then
		kind, id, sub = Info(util.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID(unit:GetCurrentPage(), btn.pageUnitSlotID))
	end
	-- Low ids are plain button numbers, not action slots.
	if not kind and btn.GetID and btn:GetID() > 120 then kind, id, sub = Info(btn:GetID()) end
	return kind, id, sub
end

local function NativeSlotSpell(btn)
	local kind, id, sub = NativeAction(btn)
	if kind == "spell" or (kind == "macro" and sub == "spell") then return id end
	if kind == "item" then return ItemSpellID(id) end
	if kind == "summonmount" and C_MountJournal then return (select(2, C_MountJournal.GetMountInfoByID(id))) end
	if kind == "macro" and GetMacroSpell then return (GetMacroSpell(id)) end
end

local function Visible(btn) return btn and btn:IsVisible() end

local function FindSlot(spellID)
	-- A paddle slot pressed just now, unless it plainly holds something else. Covers macros too.
	if pressed and clock - pressedAt < 0.4 and Visible(pressed) then
		local ok, id = pcall(PageSlotSpell, pressed)
		if not ok or not id or IsSecret(spellID) or pressed.data.t == "macro" or SameSpell(id, spellID) then
			return pressed
		end
	end
	local function Match(read)
		return function(b)
			local ok, id = pcall(read, b)
			return ok and Visible(b) and SameSpell(id, spellID)
		end
	end
	local native = EachNative(Match(NativeSlotSpell))
	if native then return native end
	local onPage = Match(PageSlotSpell)
	for _, side in ipairs({ "L", "R" }) do
		for _, b in ipairs(slots[side]) do
			if onPage(b) then return b end
		end
	end
end

local function PageOf(btn) return btn and (btn.side or pageOf[btn]) end

local function PageButtons(page) return slots[page] or BarButtons(page) end

-- The middle of a page. Stands in for a button, so the wisp can fly to it like to any slot.
local function PageHome(page)
	local rest = rests[page]
	if not rest then
		rest = { buttons = PageButtons(page) }
		function rest:IsVisible()
			for _, b in ipairs(self.buttons) do
				if Visible(b) then return true end
			end
			return false
		end
		if #rest.buttons == 0 then return nil end -- not built yet
		rests[page], pageOf[rest] = rest, page
	end
	return Visible(rest) and rest or nil
end

-- Follow the page in use: at once when a paddle or trigger is held, after a moment on the way back.
local function WatchPage()
	local bar, base = ActiveBar()
	local page = heldSide or bar
	if page ~= activePage then
		activePage = page
		moveAt = clock + ((heldSide or not base) and 0 or RETURN_AFTER)
	end
end

---------------------------------------------------------------------------
-- What the spell looks like
---------------------------------------------------------------------------
local function CastSeconds(id)
	if IsSecret(id) then return 0 end
	local ms
	if C_Spell and C_Spell.GetSpellInfo then
		local info = C_Spell.GetSpellInfo(id)
		ms = info and info.castTime
	else
		ms = select(4, GetSpellInfo(id))
	end
	if not ms or IsSecret(ms) then return 0 end
	return ms / 1000
end

local function IsBig(id)
	if IsSecret(id) then return false end
	local cd = GetSpellBaseCooldown and GetSpellBaseCooldown(id)
	if cd and not IsSecret(cd) and cd >= BIG_COOLDOWN * 1000 then return true end
	return CastSeconds(id) >= BIG_CAST
end

-- There is no simple way to read a spell's school, so this goes by its name (English only).
local function ColorOf(id)
	if not db.color or IsSecret(id) then return look.plain end
	local name = SpellName(id)
	if not name or IsSecret(name) then return look.plain end
	name = name:lower()
	for _, e in ipairs(ELEMENTS) do
		for _, word in ipairs(e[1]) do
			if name:find(word, 1, true) then return e[2] end
		end
	end
	return look.plain
end

---------------------------------------------------------------------------
-- Effects
---------------------------------------------------------------------------
-- Center and size of a button in UIParent units. Read every frame: the native bars move and resize.
local function Where(btn)
	if btn.buttons then
		local sx, sy, size, n = 0, 0, 0, 0
		for _, b in ipairs(btn.buttons) do
			local bx, by, w = Where(b)
			if bx then sx, sy, size, n = sx + bx, sy + by, size + w, n + 1 end
		end
		if n == 0 then return nil end
		return sx / n, sy / n, size / n
	end
	local bx, by = btn:GetCenter()
	if not bx or IsSecret(bx) then return nil end
	local s = btn:GetEffectiveScale() / UIParent:GetEffectiveScale()
	return bx * s, by * s, btn:GetWidth() * s
end

local function Spark(px, py, sx, sy, life, size, tint)
	local p = sparks[nextSpark]
	nextSpark = nextSpark % NUM_SPARKS + 1
	p.x, p.y, p.vx, p.vy, p.life, p.age, p.size = px, py, sx, sy, life, 0, size
	local c = tint or color
	p.c = c
	p.tex:SetVertexColor(0.5 + c[1] / 2, 0.5 + c[2] / 2, 0.5 + c[3] / 2)
	p.tex:Show()
end

local function Puff(px, py, sx, sy, life, from, to, alpha, rise, delay, kind)
	local p = puffs[nextPuff]
	nextPuff = nextPuff % NUM_PUFFS + 1
	p.x, p.y, p.vx, p.vy, p.life, p.age = px, py, sx, sy, life, -(delay or 0)
	p.from, p.to, p.alpha, p.rise, p.turn = from, to, alpha, rise, random() * 6
	p.kind = kind
	if kind.radial then p.turn = math.atan2(sy, sx) end
	p.tex:SetTexture(kind.file)
	p.tex:SetBlendMode(kind.blend)
	local c = kind.color
	p.tex:SetVertexColor(c[1], c[2], c[3])
end

-- One bit thrown outward at angle a, as a theme's hit or broken entry describes it.
local function Throw(k, px, py, a, force)
	local v = k.speed * (0.7 + 0.6 * random()) * (force or 1)
	Puff(px, py, cos(a) * v, sin(a) * v, k.life * (0.75 + 0.5 * random()),
		k.from, k.to, k.alpha, k.rise, nil, k.kind)
end

local function Ring(px, py, from, to, life, alpha, delay)
	local r = rings[nextRing]
	nextRing = nextRing % NUM_RINGS + 1
	r.x, r.y, r.from, r.to, r.life, r.age, r.alpha = px, py, from, to, life, -(delay or 0), alpha
	r.tex:SetVertexColor(color[1], color[2], color[3])
	r.tex:SetShown(not delay)
end

local function Put(tex, px, py, size, alpha)
	tex:SetPoint("CENTER", root, "BOTTOMLEFT", px, py)
	size = max(0.1, size) -- a size of 0 would show the image at its full size
	tex:SetSize(size, size)
	tex:SetAlpha(max(0, min(1, alpha)))
end

local function Hit(btn, big)
	local cx, cy, size = Where(btn)
	if not cx then return end
	Ring(cx, cy, size * 0.9, size * (big and 3.4 or 1.9), big and 0.45 or 0.32, big and 1 or 0.8)
	if big then Ring(cx, cy, size * 0.6, size * 2.3, 0.3, 0.9) end
	head.flash.x, head.flash.y, head.flash.size = cx, cy, size * (big and 2.6 or 1.9)
	head.flash.t = 1
	if look.hit then
		local n = look.hit.n * (big and 2 or 1)
		for i = 1, n do
			local a = (i + random() * 0.5) * 2 * pi / n
			Throw(look.hit, cx + cos(a) * size * 0.45, cy + sin(a) * size * 0.45, a, big and 1.4)
		end
	end
	for _ = 1, (big and 22 or 8) * (look.sparks and 2 or 1) do
		local a, v = random() * 2 * pi, (big and 90 or 45) * (0.5 + random())
		Spark(cx + cos(a) * size * 0.45, cy + sin(a) * size * 0.45, cos(a) * v, sin(a) * v,
			0.3 + random() * 0.3, 3 + random() * 3)
	end
end

-- How much of the cast is done, 0 to 1. Holds still once the cast has stopped, and slides
-- back instead of jumping when a hit delays the cast.
local function Progress(dt)
	if not cast.stopped then
		local p = max(0, min(1, (clock - cast.from) / max(0.1, cast.to - cast.from)))
		if p < cast.p then p = max(p, cast.p - 3 * dt) end
		cast.p = p
	end
	return cast.p
end

-- A cast goes round clockwise from the top and fills the ring. A channel goes back the other way and drains it.
local function Filled(c)
	if c.channel then return 1 - c.p end
	return c.p
end

local function RingAngle(p) return pi / 2 - 2 * pi * p end

---------------------------------------------------------------------------
-- Motion
---------------------------------------------------------------------------
local function Remember()
	local last = (hn - 1) % HISTORY + 1
	if hn > 0 and (hx[last] - x) ^ 2 + (hy[last] - y) ^ 2 < 0.6 then return end
	hn = hn + 1
	local i = (hn - 1) % HISTORY + 1
	hx[i], hy[i], ht[i] = x, y, clock
end

local function Go(btn, impact, big, slow)
	if not btn then return end
	if not placed then
		local cx, cy = Where(btn)
		if not cx then return end
		x, y, placed = cx, cy, true
	end
	if btn == home and not flight then
		if impact then Hit(btn, big) end
		return
	end
	local cx, cy, size = Where(btn)
	home, dive = btn, nil
	flight = { t = 0, dur = db.speed * (slow and 1.6 or 1), x0 = x, y0 = y, vx0 = vx, vy0 = vy,
		impact = impact, big = big, side = random() < 0.5 and -1 or 1 }
	if not cx then return end
	-- Come in on the near side of the slot instead of flying across it.
	-- A spell with a cast time starts its lap at the top.
	angle = (impact or slow) and math.atan2(y - cy, x - cx) or pi / 2
	if db.mode == "blink" then
		Ring(x, y, 4, size * 0.9, 0.25, 0.7)
		flight.t = flight.dur
	end
end

local function Arrive(f)
	flight = nil
	if f.impact and not cast then Hit(home, f.big) end
end

local function Advance(dt, cx, cy, size)
	-- At rest: a slow, breathing orbit. Casting: one lap that takes exactly as long as the cast.
	local radius, speed = size * ((home.buttons and REST_RADIUS or CAST_RADIUS) + 0.07 * sin(clock * 2.7)), 2.6 + 0.8 * sin(clock * 1.3)
	if stun then
		stun = stun - dt / 0.7
		if stun <= 0 then stun = nil else speed = speed * (1 - stun) end
	end
	if cast then
		local p = Progress(dt)
		radius, speed, angle = size * CAST_RADIUS, 0, RingAngle(cast.channel and 1 - cast.p or cast.p)
	elseif dive then
		dive = dive - dt / 0.3
		if dive <= 0 then dive = nil else radius = radius * (1 - sin(dive * pi) * 0.95) end
	end
	angle = angle + speed * dt
	local ox, oy = cx + cos(angle) * radius, cy + sin(angle) * radius
	if stun then oy = oy - size * 0.35 * sin(stun * pi) end
	local px, py = x, y

	if cast and not flight then
		-- On the ring: stay right at the tip of it, whatever the motion.
		local k = min(1, dt * 45)
		x, y = x + (ox - x) * k, y + (oy - y) * k
		vx, vy = (x - px) / dt, (y - py) / dt
		return
	end

	if db.mode == "comet" then
		-- A spring that overshoots a little and settles; it can be redirected at any moment.
		local w = 3.4 / (flight and flight.dur or db.speed)
		vx = vx + (w * w * (ox - x) - 1.05 * w * vx) * dt
		vy = vy + (w * w * (oy - y) - 1.05 * w * vy) * dt
		x, y = x + vx * dt, y + vy * dt
		if flight then
			flight.t = flight.t + dt
			if (x - cx) ^ 2 + (y - cy) ^ 2 < size * size * 0.7 or flight.t > flight.dur * 3 then Arrive(flight) end
		end
		return
	end

	if flight then
		local f = flight
		f.t = f.t + dt
		local u = min(1, f.t / f.dur)
		local dx, dy = ox - f.x0, oy - f.y0
		if db.mode == "dart" then
			local k = u - 1
			local e = 1 + 2.3 * k * k * k + 1.3 * k * k -- eases out past the end, then back
			x, y = f.x0 + dx * e, f.y0 + dy * e
		elseif db.mode == "orbit" then
			-- Leaves along its old orbit and joins the new one along its direction of travel.
			local dist = sqrt(dx * dx + dy * dy)
			local v0 = max(1, sqrt(f.vx0 * f.vx0 + f.vy0 * f.vy0))
			local m0x, m0y = f.vx0 / v0 * dist * 1.1, f.vy0 / v0 * dist * 1.1
			local m1x, m1y = -sin(angle) * dist * 1.1, cos(angle) * dist * 1.1
			local e = u * (1.4 - 0.4 * u)
			local e2, e3 = e * e, e * e * e
			local a, b, c, d = 2 * e3 - 3 * e2 + 1, e3 - 2 * e2 + e, 3 * e2 - 2 * e3, e3 - e2
			x = a * f.x0 + b * m0x + c * ox + d * m1x
			y = a * f.y0 + b * m0y + c * oy + d * m1y
		else
			local e = u * u * (3 - 2 * u)
			local bow = f.side * 0.8 * e * (1 - e)
			x, y = f.x0 + dx * e - dy * bow, f.y0 + dy * e + dx * bow
		end
		if u >= 1 then x, y = ox, oy Arrive(f) end
	else
		x, y = ox, oy
	end
	vx, vy = (x - px) / dt, (y - py) / dt
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local function DrawTrail(scale)
	local life = (TRAIL_LIFE[db.mode] or 0.3) * look.trail
	-- Length of the part still alive, so the dots can be spread evenly over it.
	local length, first = 0, max(1, hn - HISTORY + 2)
	local lx, ly, n = x, y, hn
	while n >= first do
		local i = (n - 1) % HISTORY + 1
		if clock - ht[i] > life then break end
		length = length + sqrt((hx[i] - lx) ^ 2 + (hy[i] - ly) ^ 2)
		lx, ly, n = hx[i], hy[i], n - 1
	end
	local stop = n
	local gap = max(1.6, length / NUM_TRAIL)
	local used, want, walked = 0, gap, 0
	lx, ly, n = x, y, hn
	local lt = clock
	while n > stop and used < NUM_TRAIL do
		local i = (n - 1) % HISTORY + 1
		local sx, sy = hx[i] - lx, hy[i] - ly
		local seg = sqrt(sx * sx + sy * sy)
		while seg > 0 and want <= walked + seg and used < NUM_TRAIL do
			local k = (want - walked) / seg
			local left = 1 - (clock - (lt + (ht[i] - lt) * k)) / life
			if left > 0 then
				used = used + 1
				local t, size = trail[used], (4 + 11 * left) * scale
				local px, py = lx + sx * k, ly + sy * k
				local age = (1 - left) * life
				if look.rise then
					px = px + sin(py * 0.09 + clock * 3 + age * 9) * age * look.curl
					py = py + age * look.rise
				end
				Put(t, px, py, size, left * left * min(1, 2.6 * gap / size))
				local c, cool = color, color == look.plain and look.cool
				if cool then
					t:SetVertexColor(cool[1] + (c[1] - cool[1]) * left, cool[2] + (c[2] - cool[2]) * left, cool[3] + (c[3] - cool[3]) * left)
				else
					t:SetVertexColor(c[1], c[2], c[3])
				end
				t:Show()
			end
			want = want + gap
		end
		walked, lx, ly, lt, n = walked + seg, hx[i], hy[i], ht[i], n - 1
	end
	for i = used + 1, trail.used or 0 do
		trail[i]:Hide()
	end
	trail.used = used
	return length
end

local function DrawEffects(dt)
	for _, p in ipairs(sparks) do
		if p.life then
			p.age = p.age + dt
			if p.age >= p.life then
				p.life = nil
				p.tex:Hide()
			else
				p.vx, p.vy = p.vx * (1 - 2.5 * dt), p.vy + (p.c.drift - p.vy) * 2.5 * dt
				p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
				local left = 1 - p.age / p.life
				Put(p.tex, p.x, p.y, p.size * (0.5 + 0.5 * left), left)
			end
		end
	end
	for _, p in ipairs(puffs) do
		if p.life then
			p.age = p.age + dt
			local u = p.age / p.life
			if u >= 1 then
				p.life = nil
				p.tex:Hide()
			elseif u >= 0 then
				if p.rise then
					p.vx, p.vy = p.vx * (1 - 2.5 * dt), p.vy + (p.rise - p.vy) * 2.5 * dt
				end
				p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
				local sway = p.kind.sway and sin(p.turn + p.age * 4) * p.kind.sway * min(p.age, 0.5) or 0
				Put(p.tex, p.x + sway, p.y, p.from + (p.to - p.from) * u, p.alpha * min(1, u * 6) * (1 - u * u))
				p.tex:SetRotation(p.turn + p.age * p.kind.spin)
				p.tex:Show()
			end
		end
	end
	for _, r in ipairs(rings) do
		if r.life then
			r.age = r.age + dt
			local u = r.age / r.life
			if u < 0 then
				r.tex:Hide()
			elseif u >= 1 then
				r.life = nil
				r.tex:Hide()
			else
				local e = 1 - (1 - u) ^ 3
				Put(r.tex, r.x, r.y, r.from + (r.to - r.from) * e, r.alpha * (1 - u))
				r.tex:Show()
			end
		end
	end
	local f = head.flash
	if f.t then
		f.t = f.t - dt / 0.28
		if f.t <= 0 then
			f.t = nil
			f.tex:Hide()
		elseif f.t <= 1 then
			f.tex:SetVertexColor(0.5 + color[1] / 2, 0.5 + color[2] / 2, 0.5 + color[3] / 2)
			Put(f.tex, f.x, f.y, f.size, 0.8 * f.t * f.t)
			f.tex:Show()
		end
	end
end

local function DrawTicks(cx, cy, size)
	if not cast then
		if ticks.on then
			for _, t in ipairs(ticks) do t:Hide() end
			ticks.on = false
		end
		return
	end
	local p = Filled(cast)
	for i, t in ipairs(ticks) do
		local a = RingAngle((i - 0.5) / NUM_TICKS)
		local lit = min(1, max(0, p * NUM_TICKS - i + 1))
		Put(t, cx + cos(a) * size * CAST_RADIUS, cy + sin(a) * size * CAST_RADIUS,
			size * (0.13 + 0.12 * lit), 0.10 + 0.75 * lit)
		t:SetVertexColor(0.4 + color[1] * 0.6, 0.4 + color[2] * 0.6, 0.4 + color[3] * 0.6)
		t:Show()
	end
	ticks.on = true
end

-- Uneven rays that sway, fade in and out and stream backward in flight.
local function DrawBeams(scale, fast, charge, dull)
	local back = math.atan2(-vy, -vx)
	for i, t in ipairs(beams) do
		local a = i * 2 * pi / NUM_BEAMS + 0.7 * sin(i * 5.3) + clock * 0.22 + 0.16 * sin(clock * 0.9 + i * 1.9)
		local swell = 0.5 + 0.5 * sin(clock * (0.9 + 0.13 * i) + i * 2.4)
		local behind = cos(a - back)
		local reach = (20 + 9 * (i % 3) + 10 * swell) * (1 + fast * behind) * (1 + 0.35 * charge)
		Put(t, x, y, 2 * max(6, reach) * scale, (0.25 + 0.6 * swell) * dull)
		t:SetRotation(a)
		t:SetVertexColor(color[1], color[2], color[3])
		t:Show()
	end
	for i, t in ipairs(halos) do
		Put(t, x, y, (24 + 20 * i + 3 * sin(clock * 1.6 + i)) * scale, (0.21 - 0.05 * i) * (1 - 0.7 * fast) * dull)
		t:SetVertexColor(color[1], color[2], color[3])
		t:Show()
	end
	for i = 1, NUM_MOTES do
		local way = i % 2 == 0 and 1 or -1
		for j = 1, MOTE_TAIL do
			-- Each mote is a dot with a short tail along the tilted circle it flies.
			local a = way * (clock * (1.3 + 0.25 * i) - (j - 1) * 0.065) + i * 1.8
			local r, lean = (17 + 4 * i) * scale, i * 0.8
			local ex, ey = cos(a) * r, sin(a) * r * 0.55
			local t = motes[(i - 1) * MOTE_TAIL + j]
			local left = 1 - (j - 1) / MOTE_TAIL
			Put(t, x + ex * cos(lean) - ey * sin(lean), y + ex * sin(lean) + ey * cos(lean), (2.5 + 3.5 * left) * scale, left * left * dull)
			t:SetVertexColor(0.5 + color[1] / 2, 0.5 + color[2] / 2, 0.5 + color[3] / 2)
			t:Show()
		end
	end
end

local function DrawHead(cx, cy, size, scale)
	local fast = min(1, sqrt(vx * vx + vy * vy) / 900)
	local pulse = 1 + 0.10 * sin(clock * 7.3) + 0.05 * sin(clock * 17)
	local charge = cast and cast.p or 0 -- brighter the closer the cast is to going off
	local dull = stun and 1 - 0.75 * stun or 1
	if look.flicker then
		pulse = pulse + look.flicker * (sin(clock * 11) * 0.5 + sin(clock * 23.7) * 0.3 + sin(clock * 3.1) * 0.6)
	end
	if look.beams then DrawBeams(scale, fast, charge, dull) end
	Put(head.halo, x, y, look.halo * scale * pulse + 16 * charge * scale, (look.glow + 0.25 * charge) * dull)
	Put(head.core, x, y, look.core * scale * (1 + 0.25 * fast + 0.3 * charge), dull)
	head.core:SetShown(look.core > 0)
	Put(head.star, x, y, (24 + 18 * charge) * scale * pulse, (0.45 + 0.5 * charge) * dull * look.star)
	head.halo:SetVertexColor(color[1], color[2], color[3])
	head.star:SetVertexColor(0.5 + color[1] / 2, 0.5 + color[2] / 2, 0.5 + color[3] / 2)
	-- Big casts: two companions circle opposite it and close in, meeting it as the cast goes off.
	local split = cast and cast.big and not flight
	for i = 1, 2 do
		local t = head[i]
		if split then
			local a = angle + (i == 1 and 1 or -1) * (1 - cast.p) * 2 * pi / 3
			local r = size * (CAST_RADIUS + 0.22 * sin(cast.p * pi))
			local px, py = cx + cos(a) * r, cy + sin(a) * r
			Put(t, px, py, 24 * scale * pulse, 0.95)
			t:SetVertexColor(0.4 + color[1] * 0.6, 0.4 + color[2] * 0.6, 0.4 + color[3] * 0.6)
			if random() < 0.4 then Spark(px, py, 0, 0, 0.3, 4) end
		end
		t:SetShown(split and true or false)
	end
end

---------------------------------------------------------------------------
-- Casts
---------------------------------------------------------------------------
-- The cast was broken: the part of the ring that was filled shatters and falls.
local function Shatter()
	local cx, cy, size = Where(home)
	if not cx then return end
	local p = Filled(cast)
	for i = 1, NUM_TICKS do
		if i <= p * NUM_TICKS + 1 then
			local a, v = RingAngle((i - 0.5) / NUM_TICKS), 25 + random() * 55
			local px, py = cx + cos(a) * size * CAST_RADIUS, cy + sin(a) * size * CAST_RADIUS
			if look.broken then
				if i % look.broken.step == 0 then Throw(look.broken, px, py, a) end
				if i % 2 == 0 then Spark(px, py, cos(a) * v, sin(a) * v + 15, 0.4 + random() * 0.3, 7, BROKEN) end
			else
				Spark(px, py, cos(a) * v, sin(a) * v + 25, 0.5 + random() * 0.4, 7 + random() * 4, BROKEN)
			end
		end
	end
	stun = 1
end

local function Finish(success)
	if not cast then return end
	local big = cast.big
	if not success then
		Shatter()
		pending = nil -- a button pressed during a broken cast never went off
	end
	cast = nil
	moveAt = clock + RETURN_AFTER -- linger on the slot, then go to the middle of the page in use
	if success then
		flight = nil
		Hit(home, true)
		if big then
			local cx, cy, size = Where(home)
			if cx then Ring(cx, cy, size, size * 4.6, 0.6, 0.7) end
		end
		dive = 1
	end
	if pending then
		local p = pending
		pending = nil
		if clock - p.at < 1.5 then
			color, stun = p.color, nil
			Go(p.btn, p.impact, p.big)
		end
	end
end

local function Used(btn, spellID, guid)
	if not btn then return end
	moveAt = clock + RETURN_AFTER
	local impact, big, c = CastSeconds(spellID) == 0, IsBig(spellID), ColorOf(spellID)
	sent = { guid = guid, btn = btn, hit = impact, big = big }
	if cast then
		pending = { btn = btn, at = clock, guid = guid, impact = impact, big = big, color = c }
		return
	end
	color, stun = c, nil
	Go(btn, impact, big)
end

-- When the current cast ends, from the game if readable, else from the spell's normal cast time.
local function CastTimes(channel, spellID)
	local _, _, _, from, to = (channel and UnitChannelInfo or UnitCastingInfo)("player")
	if from and to and not IsSecret(from) and not IsSecret(to) then return from / 1000, to / 1000 end
	local seconds = CastSeconds(spellID)
	return clock, clock + (seconds > 0 and seconds or channel and 3 or 1.5)
end

local handlers = {}
function handlers.UNIT_SPELLCAST_SENT(_, _, guid, spellID)
	Used(FindSlot(spellID), spellID, guid)
end
local function Begin(guid, spellID, channel)
	if pending and not OtherCast(pending.guid, guid) then
		local p = pending
		pending, cast, color = nil, nil, p.color
		Go(p.btn, false, p.big)
	end
	local slot
	if sent and not OtherCast(sent.guid, guid) then slot = sent.btn else slot = FindSlot(spellID) end
	if not slot then return end
	if slot ~= home then
		color = ColorOf(spellID)
		Go(slot, false)
	end
	-- If the game hides the spell id, use the one on the slot.
	local id = spellID
	if IsSecret(id) then
		local ok, own = pcall(slot.side and PageSlotSpell or NativeSlotSpell, slot)
		if ok and own then id = own end
	end
	local from, to = CastTimes(channel, id)
	if sent then sent.hit = true end
	stun = nil
	cast = { guid = guid, from = from, to = to, channel = channel, big = IsBig(id), id = id, p = 0 }
end
-- Both events carry more after the spell id (a cast bar id), so only these two values are read.
function handlers.UNIT_SPELLCAST_START(_, guid, spellID)
	Begin(guid, spellID, false)
end
function handlers.UNIT_SPELLCAST_CHANNEL_START(_, guid, spellID)
	Begin(guid, spellID, true)
end
function handlers.UNIT_SPELLCAST_DELAYED()
	if cast and not cast.stopped then cast.from, cast.to = CastTimes(cast.channel, cast.id) end
end
handlers.UNIT_SPELLCAST_CHANNEL_UPDATE = handlers.UNIT_SPELLCAST_DELAYED
function handlers.UNIT_SPELLCAST_SUCCEEDED(_, guid)
	if cast and not cast.channel and not OtherCast(cast.guid, guid) then
		Finish(true)
	elseif cast and pending and pending.guid and not OtherCast(pending.guid, guid) then
		Hit(pending.btn, pending.big) -- an instant used during the cast: mark it, stay with the cast
		pending = nil
	elseif not cast and sent and not sent.hit and not OtherCast(sent.guid, guid) then
		sent.hit = true -- normally has a cast time, but this one was instant (a proc)
		if flight then flight.impact, flight.big = true, sent.big else Hit(sent.btn, sent.big) end
	end
end
function handlers.UNIT_SPELLCAST_STOP(_, guid)
	-- Also fires for a cast that went off, so wait a moment for SUCCEEDED before calling it broken.
	if cast and not cast.channel and not cast.stopped and not OtherCast(cast.guid, guid) then
		cast.stopped = clock
	end
end
function handlers.UNIT_SPELLCAST_INTERRUPTED(_, guid)
	if cast and not cast.channel and not OtherCast(cast.guid, guid) then Finish(false) end
end
function handlers.UNIT_SPELLCAST_CHANNEL_STOP()
	if cast and cast.channel then Finish(clock >= cast.to - 0.3) end
end

---------------------------------------------------------------------------
-- Demo: plays on every page by itself, so motions can be compared without casting
---------------------------------------------------------------------------
local function DemoTick()
	if clock < demo.at then return end
	if demo.casting then
		Finish(not demo.broken)
		demo.casting, demo.at = nil, clock + 1.2
		return
	end
	demo.n = demo.n + 1
	if not demo.list or demo.n % 4 == 0 then
		local lists = {}
		local function Add(buttons)
			local list = {}
			for _, b in ipairs(buttons) do if Visible(b) then list[#list + 1] = b end end
			if #list > 1 then lists[#lists + 1] = list end
		end
		Add(slots.L)
		local unit = NativeUnit()
		for i = 1, unit and 4 or 0 do
			local bar = NativeBar(unit, LAYERS[i])
			if bar then Add(BarButtons(bar)) end
		end
		Add(slots.R)
		if #lists == 0 then demo = nil say("demo stopped: the panels are hidden") return end
		demo.page = (demo.page or 0) % #lists + 1
		demo.list = lists[demo.page]
	end
	local btn
	repeat btn = demo.list[random(#demo.list)] until btn ~= home
	color = db.color and demo.n % 2 == 0 and ELEMENTS[random(#ELEMENTS)][2] or look.plain
	local long = demo.n % 6 == 0
	Go(btn, not long)
	demo.at = clock + 0.35 + random() * 0.5
	if long then
		demo.casts = (demo.casts or 0) + 1
		demo.broken = demo.casts % 3 == 2 -- every third cast gets interrupted
		cast = { from = clock, to = clock + 2.5, big = demo.casts % 3 == 0, p = 0 }
		demo.casting, demo.at = true, clock + (demo.broken and 1.6 or 2.5)
	end
end

---------------------------------------------------------------------------
-- Frame loop
---------------------------------------------------------------------------
local function OnUpdate(_, dt)
	clock = GetTime()
	dt = min(dt, 0.1)
	if dt <= 0 then return end
	if demo then DemoTick() end
	if cast and cast.stopped and clock - cast.stopped > STOP_GRACE then Finish(false) end
	if cast and clock > cast.to + 1.5 then Finish(false) end -- the game never said how it ended
	if not demo then
		if db.follow then WatchPage() end
		if moveAt and clock >= moveAt and not cast and not (flight and flight.impact) then
			local page = db.follow and activePage or PageOf(home)
			local to = page and PageHome(page)
			if to and to ~= home then color = look.plain Go(to, false, false, true) end
			if to then moveAt = nil end -- else its slots are not up yet: keep trying
		end
	end
	-- Its slot is gone (Gamepad UI off, bars hidden): move to one that is showing, or fade out.
	if not Visible(home) and clock >= nextLook then
		nextLook = clock + 0.3
		cast, pending, flight = nil, nil, nil
		home = nil
		local bar = ActiveBar()
		Go(bar and PageHome(bar) or PageHome("L"), false, false, true)
	end
	local cx, cy, size
	if Visible(home) then cx, cy, size = Where(home) end
	fade = max(0, min(1, fade + (cx and dt or -dt) * 4))
	root:SetAlpha(fade)
	if not cx then
		if fade == 0 then placed = false end
		return
	end

	local steps = math.ceil(dt / STEP)
	local now = clock
	for i = 1, steps do
		clock = now - dt + dt * i / steps
		Advance(dt / steps, cx, cy, size)
		Remember()
	end
	clock = now

	local scale = db.size
	local length = DrawTrail(scale)
	DrawHead(cx, cy, size, scale)
	DrawTicks(cx, cy, size)
	-- Sparks shed along the way: a few at rest, many in flight.
	sparkDebt = min(6, sparkDebt + dt * (7 + length * 0.35) * (look.sparks or 1))
	while sparkDebt >= 1 do
		sparkDebt = sparkDebt - 1
		local s = color.spread
		Spark(x + random() * 6 - 3, y + random() * 6 - 3, vx * 0.06 + (random() - 0.5) * 2 * s,
			vy * 0.06 + (random() - 0.5) * 2 * s, 0.35 + random() * 0.45, 2 + random() * 3)
		if look.shed and random() < look.shed.chance then
			local k = look.shed
			Puff(x + random() * 10 - 5, y + random() * 6 - 3, random() * 30 - 15, 0, k.life * (0.7 + random() * 0.6),
				k.from * scale, k.to * scale, k.alpha, k.rise, nil, k.kind)
		end
	end
	DrawEffects(dt)
end

---------------------------------------------------------------------------
-- Setup and commands
---------------------------------------------------------------------------
local function Texture(file, layer, blend, above)
	local t = root:CreateTexture(nil, layer or "ARTWORK", nil, above or 0)
	t:SetTexture(file)
	t:SetBlendMode(blend or "ADD")
	t:Hide()
	return t
end

local function Build()
	root = CreateFrame("Frame", "SpellWisp", UIParent)
	root:SetAllPoints()
	root:SetFrameStrata("HIGH")
	root:Hide()
	for i = 1, NUM_TRAIL do trail[i] = Texture(GLOW, "BACKGROUND") end
	for i = 1, NUM_PUFFS do puffs[i] = { tex = Texture(SMOKE, "BORDER", "BLEND") } end
	for i = 1, NUM_BEAMS do beams[i] = Texture(BEAM) end
	for i = 1, 2 do halos[i] = Texture(RING) end
	for i = 1, NUM_MOTES * MOTE_TAIL do motes[i] = Texture(GLOW) end
	for i = 1, NUM_TICKS do ticks[i] = Texture(GLOW) end
	for i = 1, NUM_SPARKS do sparks[i] = { tex = Texture(GLOW) } end
	for i = 1, NUM_RINGS do rings[i] = { tex = Texture(RING) } end
	head.flash = { tex = Texture(GLOW) }
	head.halo, head.star, head.core = Texture(GLOW, "BACKGROUND"), Texture(STAR, "OVERLAY"), Texture(GLOW, "OVERLAY")
	head[1], head[2] = Texture(GLOW, "OVERLAY"), Texture(GLOW, "OVERLAY")
	head.halo:Show() head.star:Show() head.core:Show()

	-- Paddle Pages, if present: its two extra pages and the triggers that hold them.
	for side, prefix in pairs(_G.PPLeft1 and { L = "PPLeft", R = "PPRight" } or {}) do
		for i = 1, 8 do
			local b = _G[prefix .. i]
			slots[side][i] = b
			b:HookScript("PreClick", function(self, _, down)
				if down then pressed, pressedAt = self, GetTime() end
			end)
		end
		_G["PaddlePages" .. (side == "L" and "Left" or "Right") .. "Trigger"]:HookScript("OnAttributeChanged",
			function(_, name, value)
				if name ~= "held" then return end
				if value == 1 then heldSide = side elseif heldSide == side then heldSide = nil end
			end)
	end
	root:SetScript("OnUpdate", OnUpdate)
	root:SetScript("OnEvent", function(_, event, ...)
		clock = GetTime()
		if db.on and not demo then handlers[event](...) end
	end)
	for event in pairs(handlers) do pcall(root.RegisterUnitEvent, root, event, "player") end
	root:SetShown(db.on)
end

local function SetTheme(name)
	db.theme = LOOKS[name] and name or "light"
	look = LOOKS[db.theme]
	color = look.plain
	for _, list in ipairs({ beams, halos, motes, ticks }) do
		for _, t in ipairs(list) do t:Hide() end
	end
	local tint = look.tint or { 1, 1, 1 }
	head.core:SetVertexColor(tint[1], tint[2], tint[3])
	for _, p in ipairs(puffs) do
		p.life = nil
		p.tex:Hide()
	end
end

local function Status()
	say(db.on and "on" or "off", "| theme:", db.theme, "| motion:", db.mode, "| travel:", db.speed .. "s", "| size:", db.size,
		"| colors:", db.color and "on" or "off", "| follow pages:", db.follow and "on" or "off")
end

local function Reset()
	flight, cast, pending, dive, stun, demo = nil, nil, nil, nil, nil, nil
	moveAt = GetTime()
end

-- What it can see of the native crossbar, for when it does not go where it should.
local function Diag()
	local unit = NativeUnit()
	if not unit then say("native crossbar not found") return end
	local active, base = ActiveBar()
	for i, layer in ipairs(LAYERS) do
		local bar = NativeBar(unit, layer)
		local shown, filled = 0, 0
		for _, b in ipairs(bar and BarButtons(bar) or {}) do
			if Visible(b) then shown = shown + 1 end
			local ok, id = pcall(NativeSlotSpell, b)
			if ok and id then filled = filled + 1 end
		end
		say(({ "base", "LT", "RT", "LT+RT" })[i], bar and "found" or "MISSING", "| buttons showing:", shown,
			"| spells read:", filled, bar and bar == active and "| ACTIVE" or "")
	end
	say("activeBar set:", tostring(unit.activeBar ~= nil), "| base:", tostring(base), "| paddle held:", tostring(heldSide))
end

SLASH_SPELLWISP1 = "/wisp"
SlashCmdList["SPELLWISP"] = function(msg)
	if not db then return end
	local cmd, arg = (msg or ""):lower():match("^(%S*)%s*(.-)$")
	local value = tonumber(arg)
	local picked
	for i, mode in ipairs(MODES) do
		if cmd == mode or cmd == tostring(i) then picked = mode end
		if cmd == "next" and db.mode == mode then picked = picked or MODES[i % #MODES + 1] end
	end
	if picked then
		db.mode, flight = picked, nil
	elseif cmd == "theme" then
		local pick = LOOKS[arg] and arg
		for i, name in ipairs(THEMES) do
			if not pick and arg == "" and db.theme == name then pick = THEMES[i % #THEMES + 1] end
		end
		if not pick then say("themes:", table.concat(THEMES, ", ")) return end
		SetTheme(pick)
	elseif cmd == "on" or cmd == "off" then
		db.on = cmd == "on"
		Reset()
		root:SetShown(db.on)
	elseif cmd == "speed" and value then
		db.speed = max(0.05, min(0.6, value))
	elseif cmd == "size" and value then
		db.size = max(0.5, min(2.5, value))
	elseif cmd == "color" then
		db.color, color = not db.color, look.plain
	elseif cmd == "follow" then
		db.follow = not db.follow
		activePage = nil
	elseif cmd == "diag" then
		-- Delayed, so a trigger can be held while it reads.
		say("reading the native bars in 3 seconds: hold LT or RT now")
		C_Timer.After(3, Diag)
		return
	elseif cmd == "demo" then
		local was = demo
		Reset()
		if not was then
			db.on = true
			root:Show()
			demo = { n = 0, at = GetTime() + 0.3 }
		end
		say("demo", demo and "on (/wisp demo again to stop)" or "off")
		return
	else
		say("/wisp demo  watch it play by itself")
		say("/wisp 1-5 or next  motion: 1 dart, 2 glide, 3 orbit, 4 comet, 5 blink")
		say("/wisp theme  switch theme: " .. table.concat(THEMES, ", "))
		say("/wisp speed 0.05-0.6  |  /wisp size 0.5-2.5  |  /wisp color  |  /wisp follow  |  /wisp on|off  |  /wisp diag")
	end
	Status()
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_ENTERING_WORLD")
loader:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_ENTERING_WORLD")
	SpellWispDB = SpellWispDB or {}
	db = SpellWispDB
	for k, v in pairs(DEFAULTS) do
		if db[k] == nil then db[k] = v end
	end
	clock = GetTime()
	Build()
	SetTheme(db.theme)
end)
