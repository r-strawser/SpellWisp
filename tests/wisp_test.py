"""Runs SpellWisp.lua against a small fake client, with and without Paddle Pages.
Run: python tests/wisp_test.py"""
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
from lupa.lua51 import LuaRuntime

FOLDER = Path(__file__).resolve().parent.parent / "SpellWisp"

CLIENT = r'''
now = 100
function GetTime() return now end
function print() end
SlashCmdList = {}
if PADDLES then PaddlePagesDB = {} end
textures, frames = {}, {}

local M = {}
M.__index = M
function M:SetPoint(_, _, _, x, y) assert(x == nil or (x == x and math.abs(x) < 1e5), "bad position") self.x, self.y = x, y end
function M:SetSize(w, h) assert(w > 0 and (h or w) > 0, "size 0 shows the whole image in the game") assert(w == w and w >= 0 and h == h and h >= 0, "bad size") self.w, self.h = w, h end
function M:SetAlpha(a) self.a = a end
function M:SetVertexColor(r, g, b) self.r, self.g, self.b = r, g, b end
function M:SetTexture(f) self.file = f end
function M:SetBlendMode(b) self.blend = b end
function M:SetRotation(a) assert(a == a) self.rot = a end
function M:SetAllPoints() end
function M:SetFrameStrata() end
function M:SetTexCoord(...) self.tc = { ... } end
function M:Show() self.shown = true end
function M:Hide() self.shown = false end
function M:SetShown(v) self.shown = v and true or false end
function M:IsShown() return self.shown ~= false end
function M:GetParent() return self.parent end
function M:GetID() return self.id or 0 end
function M:GetAttribute(k) return self.attrs and self.attrs[k] end
function M:IsVisible() return self.shown ~= false end
function M:GetCenter() return self.cx, self.cy end
function M:GetWidth() return self.w or 30 end
function M:GetEffectiveScale() return self.scale or 1 end
function M:RegisterEvent(e) self.events[e] = true end
function M:RegisterUnitEvent(e) self.events[e] = true end
function M:UnregisterEvent(e) self.events[e] = nil end
function M:SetScript(n, f) self.scripts[n] = f end
function M:HookScript(n, f) self.scripts[n] = f end
function M:CreateTexture(_, layer, _, above) local t = setmetatable({ a = 1, layer = layer, above = above }, M) textures[#textures + 1] = t return t end
function CreateFrame(_, name)
  local f = setmetatable({ events = {}, scripts = {} }, M)
  frames[#frames + 1] = f
  if name then _G[name] = f end
  return f
end
UIParent = CreateFrame()

local offs = { { 0, 18 }, { 1, 0 }, { 0, -18 }, { -1, 0 } }
local function Slot(name, cx, cy, i)
  local b = CreateFrame("Button", name)
  local o = offs[(i - 1) % 4 + 1]
  b.cx, b.cy = cx + (i <= 4 and -57 or 57) + o[1] * (i <= 4 and 35 or 30), cy + o[2]
  return b
end
for _, p in ipairs(PADDLES and { { "PPLeft", "L", 130 }, { "PPRight", "R", 630 } } or {}) do
  for i = 1, 8 do
    local b = Slot(p[1] .. i, p[3], 90, i)
    b.side, b.index, b.data = p[2], i, { t = "spell", id = (p[2] == "L" and 0 or 10) + i }
  end
end
if PADDLES then
  CreateFrame("Button", "PaddlePagesLeftTrigger")
  CreateFrame("Button", "PaddlePagesRightTrigger")
end

actions = {}
-- Each bar keeps its action slot in a different place, to cover every way the client may do it.
local function Bar(first, dy, how)
  local bar = { Left = {}, Right = {} }
  for i = 1, 8 do
    local b = Slot(nil, 380, 90 + dy, i)
    local slot = first + i
    if how == "action" then b.action = slot elseif how == "attr" then b.attrs = { action = slot }
    elseif how == "id" then b.id = slot else b.pageUnitSlotID = i b.id = i end
    actions[slot] = { "spell", 100 + slot }
    bar[i <= 4 and "Left" or "Right"]["ActionButton" .. (i - 1) % 4 + 1] = b
  end
  return bar
end
native = { topBar = Bar(0, 0, "action"), leftBar = Bar(8, 120, "attr"), rightBar = Bar(200, 240, "id"), bottomBar = Bar(300, 360, "util") }
GamepadActionBarBindingUtil = { GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID = function(page, i) return 300 + (page - 1) * 50 + i end }
page = 1
unit = { actionBars = native, activeBar = native.topBar, GetCurrentPage = function() return page end }
GamepadMainActionBarFrame = { PageUnit = unit }
C_Timer = { After = function(_, f) f() end }
function GetActionInfo(a) if actions[a] then return actions[a][1], actions[a][2] end end

names = { [2] = "Frostbolt", [3] = "Fireball", [5] = "Pyroblast", [12] = "Shadow Bolt", [102] = "Fire Blast", [900] = "Frostbolt" }
castMS = { [3] = 2000, [5] = 6000, [12] = 1500 }
C_Spell = {
  GetSpellName = function(id) return names[id] or ("Spell " .. id) end,
  GetSpellInfo = function(id) return { castTime = castMS[id] or 0 } end,
}
function GetSpellBaseCooldown(id) return id == 8 and 120000 or 0 end
casting = nil
function UnitCastingInfo() if casting then return "x", nil, nil, casting[1] * 1000, casting[2] * 1000 end end
function UnitChannelInfo() if casting then return "x", nil, nil, casting[1] * 1000, casting[2] * 1000 end end

assert(loadfile(WISP_PATH))("SpellWisp", {})
local loader = frames[#frames]
loader.scripts.OnEvent(loader, "PLAYER_ENTERING_WORLD")
wisp = SpellWisp
assert(wisp and SpellWispDB, "did not start")

function event(e, ...)
  assert(wisp.events[e], "not registered: " .. e)
  if e == "UNIT_SPELLCAST_START" then -- the game adds a cast bar id after the spell id
    local guid, id = ...
    return wisp.scripts.OnEvent(wisp, e, "player", guid, id, "CastBar-0000")
  end
  wisp.scripts.OnEvent(wisp, e, "player", ...)
end
function sent(guid, id) event("UNIT_SPELLCAST_SENT", "target", guid, id) end
function press(b) b.scripts.PreClick(b, "LeftButton", true) end
function hold(side, v) local t = _G["PaddlePages" .. side .. "Trigger"] t.scripts.OnAttributeChanged(t, "held", v) end
function cmd(s) SlashCmdList.SPELLWISP(s) end
function run(t, dt)
  dt = dt or 1 / 60
  for _ = 1, math.floor(t / dt + 0.5) do now = now + dt wisp.scripts.OnUpdate(wisp, dt) end
end
-- The bright core is the last full-alpha overlay glow created before the two companions.
core = textures[#textures - 2]
function dist(b) return math.sqrt((core.x - b.cx) ^ 2 + (core.y - b.cy) ^ 2) end
function near(b, why) assert(dist(b) < 40, why .. ": " .. dist(b) .. " px away") end
function visible(file) local n = 0 for _, t in ipairs(textures) do if t.shown and t.file:find(file) then n = n + 1 end end return n end
'''

TESTS = r'''
local out = {}
local function ok(s) out[#out + 1] = s end
local top = native.topBar
local function S(i)
  if PADDLES then return _G["PPLeft" .. i] end
  return native.leftBar[i <= 4 and "Left" or "Right"]["ActionButton" .. (i - 1) % 4 + 1]
end
local function ID(i) return PADDLES and i or 108 + i end
local function use(guid, i) if PADDLES then press(S(i)) end sent(guid, ID(i)) end
if not PADDLES then
  for i = 1, 8 do names[108 + i], castMS[108 + i] = names[i], castMS[i] end
end
local bits = { ember = "smoke", spirit = "beam" }
-- Spirit always shows two faint rings of its own; any beyond those come from a hit.
local function hits() return visible("ring") - (THEME == "spirit" and 2 or 0) end
local function strays() return visible("smoke") + visible("beam") end
run(1)
assert(strays() == 0, "the default theme is only light")
cmd("theme " .. THEME) run(2) assert(SpellWispDB.theme == THEME)
if bits[THEME] then assert(visible(bits[THEME]) > 0, "shows its own bits") else assert(strays() == 0) end
-- the middle of a page, clear of every slot
local function middle(cx, cy) return math.sqrt((core.x - cx) ^ 2 + (core.y - cy) ^ 2) < 14 end
local function on(bar) return middle(380, bar.Left.ActionButton2.cy) end
assert(on(top), "starts in the middle of the native bar")

for _, mode in ipairs({ "dart", "glide", "orbit", "comet", "blink" }) do
  cmd(mode)
  for _, i in ipairs({ 2, 8, 4, 6, 1 }) do
    local b = S(i)
    use("g" .. mode .. i, i) run(0.36)
    near(b, mode .. " reaches slot " .. i)
  end
  -- mashing: redirected before it lands
  use("m1", 2) run(0.05) use("m2", 7) run(0.4)
  near(S(7), mode .. " redirects mid-flight")
  -- a slow frame rate must not break it
  use("s", 4) run(0.5, 0.1)
  near(S(4), mode .. " at 10 fps")
end
ok("all five motions reach the slot, redirect, and survive 10 fps")

cmd("comet")
sent("n1", 102) run(0.5)
near(top.Left.ActionButton2, "native spell")
sent("n2", 114) run(0.5)
near(native.leftBar.Right.ActionButton2, "native spell on another layer")
if PADDLES then
  press(PPLeft1) run(0.05) sent("n3", 102) run(0.5)
  near(top.Left.ActionButton2, "a paddle press that did not cast must not steal a native cast")
end
run(1) assert(on(top), "back to the middle after a cast")
sent("n4", 12345) run(0.5)
assert(on(top), "a spell on no slot leaves it alone")
sent("n5", 900) run(0.5)
near(S(2), "another rank of a page spell")
ok("native bar, other layers, ranks, unknown spells")

if PADDLES then
hold("Right", 1) run(0.6)
assert(middle(630, 90), "holding a paddle brings it to the middle of that page")
press(PPRight4) sent("rh", 14) run(0.4) near(PPRight4, "out to the slot") run(1)
assert(middle(630, 90), "and back to the middle while the paddle is still held")
hold("Right", 0) run(1.5)
assert(core.x > 260 and core.x < 500, "goes back to the native bar after release, x=" .. core.x)
end
if PADDLES then ok("follows the held paddle and returns") end

-- fluid between all six pages, with no cast at all
for _, mode in ipairs({ "dart", "glide", "orbit", "comet", "blink" }) do
  cmd(mode)
  for _, name in ipairs({ "leftBar", "rightBar", "bottomBar", "leftBar" }) do
    unit.activeBar = native[name] run(0.5) assert(on(native[name]), mode .. ": holding a trigger should move it to " .. name)
  end
  if PADDLES then
    hold("Left", 1) run(0.5) assert(core.x < 260 and core.y < 150, "native layer to paddle page")
    hold("Left", 0) run(1.2) assert(on(native.leftBar), "paddle released with the trigger still held")
  end
  unit.activeBar = native.topBar run(0.3) assert(on(native.leftBar), "stays a moment after the trigger is released")
  run(1) assert(on(native.topBar), "then goes back to the base bar")
end
cmd("comet")
-- casts on every bar, however the client stores the slot
for name, id in pairs({ topBar = 103, leftBar = 113, rightBar = 303, bottomBar = 403 }) do
  unit.activeBar = native[name] run(0.4) sent("b" .. id, id) run(0.4)
  near(name == "leftBar" and native[name].Right.ActionButton1 or native[name].Left.ActionButton3, "cast on " .. name)
end
-- turning the crossbar's own page changes what a slot holds
page = 2 actions[352] = { "spell", 777 } unit.activeBar = native.bottomBar run(0.4) sent("pg", 777) run(0.4)
near(native.bottomBar.Left.ActionButton2, "second crossbar page") page = 1
-- a quick tap: trigger, cast, release all at once still lands and is seen
unit.activeBar = native.rightBar sent("tap", 306) run(0.02) unit.activeBar = native.topBar run(0.45)
near(native.rightBar.Right.ActionButton2, "quick tap lands") run(1) assert(on(native.topBar), "and returns")
-- trigger released during a cast: stays until it ends
castMS[301] = 2000 unit.activeBar = native.rightBar run(0.4) sent("rc", 301) run(0.05) casting = { now, now + 2 }
event("UNIT_SPELLCAST_START", "rc", 301) unit.activeBar = native.topBar run(1.9) near(native.rightBar.Left.ActionButton1, "stays with the cast")
event("UNIT_SPELLCAST_SUCCEEDED", "rc", 301) casting = nil run(1.5) assert(on(native.topBar), "returns after the cast")
-- a stance bar takes the base bar's place
local anchor, stance = CreateFrame(), CreateFrame()
stance.parent, stance.Left, stance.Right = anchor, native.leftBar.Left, native.leftBar.Right
unit.TopCenteredAnchor, unit.overrideBars, unit.activeBar = anchor, { stance }, stance
run(1.5) assert(on(native.leftBar), "stance bar") unit.TopCenteredAnchor, unit.overrideBars, unit.activeBar = nil, nil, native.topBar
run(1.5) assert(on(native.topBar))
cmd("follow") unit.activeBar = native.leftBar run(1) assert(on(native.topBar), "follow off: stays put")
use("fo", 2) run(0.4) near(S(2), "follow off: still goes to casts") run(1)
assert(middle(PADDLES and 130 or 380, S(2).cy), "follow off: rests in the middle of the page last used")
cmd("follow") run(0.5) assert(on(native.leftBar), "follow on again") unit.activeBar = native.topBar run(1.5)
cmd("diag")
ok((PADDLES and "all six pages" or "all four layers") .. ": triggers, casts, crossbar pages, stance, quick taps")

-- hard cast: circles, then goes off
use("c1", 3) run(0.1)
casting = { now, now + 2 }
event("UNIT_SPELLCAST_START", "c1", 3) run(1)
near(S(3), "circles the casting slot")
assert(hits() == 0, "no hit before the cast ends")
event("UNIT_SPELLCAST_SUCCEEDED", "other", 777) run(0.02)
assert(hits() == 0, "another spell going off does not end the cast")
run(0.94) event("UNIT_SPELLCAST_STOP", "c1", 3) run(0.05) -- some clients send STOP first
event("UNIT_SPELLCAST_SUCCEEDED", "c1", 3) run(0.05)
assert(hits() >= 1, "hit when the cast goes off")
event("UNIT_SPELLCAST_STOP", "c1", 3) casting = nil run(0.4)
near(S(3), "lingers after a long cast") run(1.5)
assert(on(top), "then goes back to the native bar")

-- queued spell during a cast waits for it
use("c2", 3) run(0.1) casting = { now, now + 2 }
event("UNIT_SPELLCAST_START", "c2", 3) run(1.7)
use("q", 6) run(0.2) near(S(3), "stays with the cast")
event("UNIT_SPELLCAST_SUCCEEDED", "c2", 3) casting = nil run(0.5) near(S(6), "then goes to the queued spell")
run(1)

-- one lap takes exactly the cast time, for any length and motion: top, right, bottom, left, top
local function at(b, clockwise, why)
  local a = math.pi / 2 - clockwise * 2 * math.pi
  local r = 30 * 0.74
  local d = math.sqrt((core.x - b.cx - math.cos(a) * r) ^ 2 + (core.y - b.cy - math.sin(a) * r) ^ 2)
  assert(d < 6, why .. ": off by " .. d .. " px")
end
for _, mode in ipairs({ "dart", "glide", "orbit", "comet", "blink" }) do
  cmd(mode)
  for _, len in ipairs({ 1.5, 3, 6 }) do
    use("t" .. mode .. len, 3) run(0.05) casting = { now, now + len }
    event("UNIT_SPELLCAST_START", "t" .. mode .. len, 3)
    local start = now
    for q = 1, 3 do run(start + len * q / 4 - now) at(S(3), q / 4, mode .. " " .. len .. "s cast, quarter " .. q) end
    run(start + len - now) at(S(3), 1, mode .. " " .. len .. "s cast, end")
    event("UNIT_SPELLCAST_SUCCEEDED", "t" .. mode .. len, 3) casting = nil run(1)
  end
end
cmd("comet")
ok("one lap = the cast time (1.5s, 3s, 6s, all motions)")

-- pushback: the lap slides back to the new time
use("d", 3) run(0.05) casting = { now, now + 2 }
event("UNIT_SPELLCAST_START", "d", 3) run(1) casting = { now - 0.5, now + 1.5 }
event("UNIT_SPELLCAST_DELAYED", "d", 3) run(0.5) at(S(3), 0.5, "pushback")
-- broken casts: shatters, no hit, and the ring is gone. With and without an INTERRUPTED event.
local function shards()
  local n = 0 for _, t in ipairs(textures) do if t.shown and t.r and math.abs(t.g - 0.62) < 1e-6 and math.abs(t.b - 0.58) < 1e-6 then n = n + 1 end end return n end
assert(shards() == 0)
event("UNIT_SPELLCAST_INTERRUPTED", "d", 3) casting = nil run(0.03)
assert(shards() >= 8 and hits() == 0 and core.a < 0.5, "interrupted: shards, no hit, dull")
event("UNIT_SPELLCAST_STOP", "d", 3) run(1.2)
assert(core.a == 1 and shards() == 0, "recovers: " .. core.a .. ", " .. shards())
use("c3", 3) run(0.1) casting = { now, now + 2 }
event("UNIT_SPELLCAST_START", "c3", 3) run(1)
event("UNIT_SPELLCAST_STOP", "c3", 3) casting = nil run(0.05)
assert(shards() == 0, "waits a moment after STOP") run(0.15)
assert(shards() >= 8 and hits() == 0, "stopped cast shatters, no hit")
-- casting again right away clears it
use("c4", 6) run(0.4) near(S(6), "back in action") assert(core.a == 1)
run(1)
-- a button pressed again during the cast must not cut the broken effect short
use("c5", 3) run(0.1) casting = { now, now + 2 }
event("UNIT_SPELLCAST_START", "c5", 3) run(1) use("spam", 6) run(0.1)
event("UNIT_SPELLCAST_INTERRUPTED", "c5", 3) casting = nil run(0.2)
assert(core.a < 0.8 and shards() >= 8, "pressed during the cast: still shows the break")
near(S(3), "stays on the broken slot") run(1.5)
ok("pushback, interrupted, cancelled")

-- a cast-time spell made instant by a proc still hits
use("p", 5) run(0.05) event("UNIT_SPELLCAST_SUCCEEDED", "p", 5) run(0.2)
assert(hits() >= 1, "proc instant should hit")
run(1)

-- a mount on a crossbar button is stored as a mount, not as a spell
local kept = actions[4]
actions[4] = { "summonmount", 3130 }
C_MountJournal = { GetMountInfoByID = function(id) if id == 3130 then return "Companion", 5000 end end }
sent("mt", 5000) run(0.05) casting = { now, now + 1.5 }
event("UNIT_SPELLCAST_START", "mt", 5000) run(0.8)
near(native.topBar.Left.ActionButton4, "circles the mount button")
event("UNIT_SPELLCAST_SUCCEEDED", "mt", 5000) casting = nil run(2.5)
actions[4], C_MountJournal = kept, nil

-- channel
use("ch", 7) casting = { now, now + 3 }
event("UNIT_SPELLCAST_CHANNEL_START", nil, 7) run(0.75) at(S(7), 0.75, "a channel goes round the other way")
run(2.2)
assert(core.shown, "the light stays lit")
near(S(7), "channel") event("UNIT_SPELLCAST_CHANNEL_STOP", nil, 7) casting = nil run(1)
ok("casts, queue, cancel, proc, channel")

-- unreadable ("secret") values in combat: arithmetic or comparison on these errors
local SECRET = setmetatable({}, { __lt = function() error("compared") end, __sub = function() error("math") end })
issecretvalue = function(v) return v == SECRET end
if PADDLES then
  press(PPRight2) sent(SECRET, SECRET) run(0.4) near(PPRight2, "secret spell id still follows the press")
else
  sent(SECRET, SECRET) run(0.4) use(SECRET, 2) run(0.4) near(S(2), "secret cast id")
end
local ci = UnitCastingInfo
UnitCastingInfo = function() return "x", nil, nil, SECRET, SECRET end
event("UNIT_SPELLCAST_START", SECRET, SECRET) run(0.5)
event("UNIT_SPELLCAST_SUCCEEDED", SECRET, SECRET) run(0.05)
assert(hits() >= 1, "secret cast still goes off")
UnitCastingInfo, issecretvalue = ci, nil
run(1)
ok("secret values")

-- bars hidden: fades out; back: returns
local all = {}
for _, f in ipairs(frames) do if f.cx then all[#all + 1] = f end end
for _, f in ipairs(all) do f.shown = false end
run(1) assert(wisp.a == 0, "fades out with no bars")
for _, f in ipairs(all) do f.shown = true end
run(1) assert(wisp.a == 1, "comes back")
local crossbar = GamepadMainActionBarFrame
GamepadMainActionBarFrame = nil run(0.1)
use("z", 2) run(0.5)
if PADDLES then near(PPLeft2, "works without the native crossbar") else GamepadMainActionBarFrame = crossbar end
ok("hidden bars, no native crossbar")

for _, mode in ipairs({ "1", "next", "next", "next", "next" }) do cmd(mode) cmd("demo") run(24) cmd("demo") end
cmd("theme nope") assert(SpellWispDB.theme == THEME, "unknown theme ignored")
cmd("theme") assert(SpellWispDB.theme ~= THEME, "theme alone switches") cmd("theme light") run(0.1)
local left = "" for _, t in ipairs(textures) do if t.shown and not t.file:find("glow") and not t.file:find("star") then left = left .. " " .. t.file:match("[^\\]+$") end end assert(strays() == 0, "left behind after switching:" .. left)
cmd("speed 9") assert(SpellWispDB.speed == 0.6) cmd("size 1") cmd("color") cmd("follow") cmd("")
cmd("off") assert(wisp.shown == false) cmd("on") assert(wisp.shown == true)
ok("demo and commands")
for k in pairs(_G) do assert(k ~= "_", "leaked global _") end
for _, t in ipairs(textures) do assert(t.file:find("^Interface\\AddOns\\SpellWisp\\media\\wisp%-"), "image path: " .. t.file) end
if PADDLES then assert(next(PaddlePagesDB) == nil, "wrote into Paddle Pages settings")
else assert(PaddlePagesDB == nil and PPLeft1 == nil, "made Paddle Pages globals") end
return table.concat(out, "\n")
'''


def client(paddles=True):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.globals().WISP_PATH = str(FOLDER / "SpellWisp.lua")
    lua.globals().PADDLES = paddles
    lua.execute(CLIENT)
    return lua


THEMES = ("light", "ember", "spirit")


def check(run):
    theme, paddles = run
    lua = client(paddles)
    lua.globals().THEME = theme
    try:
        return lua.execute(TESTS)
    except Exception as e:
        raise RuntimeError(f"{theme} {label(paddles)}: {e}") from None


def label(paddles):
    return "with Paddle Pages" if paddles else "without Paddle Pages"


def check_toc():
    toc = (FOLDER / "SpellWisp.toc").read_text(encoding="utf-8")
    lines = [line.strip() for line in toc.splitlines()]
    for need in ("## Interface: 16001", "## SavedVariables: SpellWispDB", "## OptionalDeps: PaddlePages",
                 "## IconTexture: Interface\\AddOns\\SpellWisp\\media\\icon"):
        assert need in lines, f"SpellWisp.toc lacks '{need}'"
    for line in lines:
        if line and not line.startswith("#"):
            assert (FOLDER / line).is_file(), f"SpellWisp.toc lists a missing file: {line}"


if __name__ == "__main__":
    try:
        check_toc()
        runs = [(theme, paddles) for paddles in (True, False) for theme in THEMES]
        with ProcessPoolExecutor(10) as pool:
            for (theme, paddles), result in zip(runs, pool.map(check, runs)):
                print(f"--- {theme}, {label(paddles)}\n{result}")
        images = sorted(f.name for f in (FOLDER / "media").iterdir())
        wanted = sorted(f"wisp-{n}.tga" for n in ("glow", "star", "ring", "smoke", "beam"))
        wanted = sorted(wanted + ["icon.tga"])
        assert images == wanted, f"media holds {images}"
        print("\nWISP TEST PASSED")
    except Exception as e:
        print("WISP TEST FAILED:", e)
        sys.exit(1)
