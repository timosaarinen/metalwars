-- Lifecycle regression harness, not a replacement for live Forever validation.
-- Run from the repository root: lua tests/test_addon.lua
local MW, frames, checks = {}, {}, 0
local state = {class = "WARRIOR", combat = false, dead = false, wsg = false}
local function check(value, message) assert(value, message); checks = checks + 1 end
local function opaque()
    local value = newproxy(true)
    local function forbidden() error("opaque client value was inspected") end
    for _, name in ipairs({"__index", "__newindex", "__tostring", "__add", "__sub", "__lt", "__le", "__eq"}) do
        getmetatable(value)[name] = forbidden
    end
    return value
end
local secret, duration = opaque(), opaque()
local ready = {IsActive = function() return false end}
local recharging = {IsActive = function() return true end}
local restricted = {IsActive = function() return secret end}
function issecretvalue(value) return rawequal(value, secret) end

-- Only this explicit visual-method whitelist is inert. Missing APIs fail loudly.
local Frame = {}
for name in ("SetSize ClearAllPoints SetFrameStrata SetClampedToScreen SetMovable EnableMouse " ..
    "RegisterForDrag SetBackdrop SetBackdropColor SetBackdropBorderColor StopMovingOrSizing " ..
    "SetHeight SetWidth SetJustifyH SetJustifyV SetAllPoints SetDrawEdge SetHideCountdownNumbers " ..
    "SetDesaturated SetDrawSwipe SetDrawBling SetColorTexture SetTexCoord SetSpacing SetOwner SetSpellByID AddLine " ..
    "SetMinimumCountdownDuration SetDuration SetFromAlpha SetToAlpha SetLooping"):gmatch("%S+") do
    Frame[name] = function() end
end
function Frame:SetScript(name, callback) self.scripts[name] = callback end
function Frame:RegisterEvent(name) self.events[name] = true end
function Frame:RegisterUnitEvent(name, unit) self.events[name] = true; self.unit = unit end
function Frame:UnregisterEvent(name) self.events[name] = nil end
function Frame:SetText(value) self.text = value end
function Frame:SetTextHeight(height) self.textHeight = height end
function Frame:GetStringHeight() return 12 end
function Frame:HookScript(name, callback)
    local previous = self.scripts[name]
    self.scripts[name] = function(...)
        if previous then previous(...) end
        callback(...)
    end
end
function Frame:GetHeight() return 800 end
function Frame:SetTextColor(...) self.color = {...} end
function Frame:GetFont() return "Fonts\\FRIZQT__.TTF", 20, "" end
function Frame:SetFont(_, size) self.textHeight = size; return true end
function Frame:SetAlpha(value) self.alpha = value end
function Frame:SetAlphaFromBoolean(value, on, off)
    self.alphaInput = value
    if not issecretvalue(value) then self:SetAlpha(value and on or off) end
end
function Frame:SetPoint(...) self.point = {...} end
function Frame:CreateAnimationGroup() return setmetatable({plays = 0}, {__index = Frame}) end
function Frame:CreateAnimation(kind)
    assert(kind == "Alpha")
    return setmetatable({}, {__index = Frame})
end
function Frame:Play() self.plays = self.plays + 1; self.playing = true end
function Frame:Stop() self.playing = false end
function Frame:IsPlaying() return self.playing == true end
function Frame:SetTexture(value) self.textureValue = value end
function Frame:GetCenter() return 0, 0 end
function Frame:StartMoving() self.moving = true end
function Frame:EnableKeyboard(value) self.keyboard = value end
function Frame:SetPropagateKeyboardInput(value)
    assert(not state.combat, "keyboard propagation changed in combat")
    self.propagate = value
end
function Frame:Clear() self.duration = nil end
function Frame:SetCooldownFromDurationObject(value)
    assert(rawequal(value, duration) or value == ready or value == recharging or value == restricted,
        "cooldown received an unexpected value")
    self.duration = value
end
function Frame:IsShown() return self.shown end
function Frame:SetShown(value)
    local changed = self.shown ~= value
    self.shown = value
    local callback = self.scripts[value and "OnShow" or "OnHide"]
    if changed and callback then callback(self) end
end
function Frame:Show() self:SetShown(true) end
function Frame:Hide() self:SetShown(false) end
local function frame()
    local value = setmetatable({scripts = {}, events = {}, shown = true}, {__index = Frame})
    frames[#frames + 1] = value
    return value
end
function Frame:CreateTexture() return frame() end
function Frame:CreateFontString() return frame() end
function CreateFrame(_, _, parent)
    local value = frame()
    value.parent = parent
    return value
end
UIParent, GameTooltip = frame(), frame()
local tickers = {}
function GetTime() return 0 end
C_Timer = {NewTicker = function(interval, callback)
    tickers[#tickers + 1] = {interval = interval, callback = callback}
    return {}
end}
local messages = {}
SlashCmdList, DEFAULT_CHAT_FRAME = {}, {AddMessage = function(_, message)
    assert(type(message) == "string")
    messages[#messages + 1] = message
end}
function GetInstanceInfo() return "Warsong Gulch", state.wsg and "pvp" or "none", 0, "", 0, 0, false, state.wsg and 489 or 0 end
function UnitClass() return "Class", state.class end
function UnitLevel() return state.level or 19 end
function GetBuildInfo() return "1.60.1", "70959", "", 16001 end
function UnitFactionGroup() return state.faction or "Alliance" end
function GetNumBattlefieldFlagPositions() return #state.flags end
state.flags = {}
C_Map = {
    GetBestMapForUnit = function() return 1460 end,
    GetPlayerMapPosition = function() return {GetXY = function() return 0.25, 0.5 end} end,
    GetMapArtLayers = function() return {{layerWidth = 300, layerHeight = 192, tileWidth = 256, tileHeight = 256}} end,
    GetMapArtLayerTextures = function() return {101, 102} end,
}
C_PvP = {GetBattlefieldFlagPosition = function(index, mapID)
    assert(mapID == 1460, "flag lookup did not use the current UI map")
    return unpack(state.flags[index])
end}
function GetCurrentKeyBoardFocus() return state.focus end
function UnitAffectingCombat() return state.combat end
function UnitIsDeadOrGhost(unit)
    if unit == "target" then return state.targetDead end
    return state.dead
end
function UnitExists(unit) return unit == "target" and state.hasTarget end
function UnitCanAttack(attacker, target)
    assert(attacker == "player" and target == "target")
    return state.attackable
end
function InCombatLockdown() return state.combat end
local known = {[100] = true, [72] = true, [1044] = true, [498] = true}
C_SpellBook = {IsSpellKnown = function(id) return known[id] or false end}
C_Spell = {GetSpellTexture = function() return 134400 end, GetSpellCooldownDuration = function() return duration end}
local function fire(event, ...)
    for _, value in ipairs(frames) do
        if value.events[event] and value.scripts.OnEvent then value.scripts.OnEvent(value, event, ...) end
    end
end
for line in io.lines("addon/MetalWars/MetalWars.toc") do
    if line:match("%.lua$") then assert(loadfile("addon/MetalWars/" .. line))("MetalWars", MW) end
end
fire("ADDON_LOADED", "AnotherAddon")
check(MW.db == nil, "initialized for another addon")
fire("ADDON_LOADED", "MetalWars")
check(type(SlashCmdList.METALWARS) == "function" and MW.db.bestScore == 0, "initialization failed")
MW:Command("status")
check(table.concat(messages, "\n"):find("Addon build ID release", 1, true), "status omitted the loaded addon build ID")
check(not MW.HUD.frame:IsShown(), "automatic HUD shown outside WSG")
check(MW.HUD.icons[1].spellID == 100 and MW.HUD.icons[2].spellID == nil, "spellbook filtering failed")
check(rawequal(MW.HUD.icons[1].cooldown.duration, duration), "opaque duration was not forwarded")
check(not MW.SpellRing.frame:IsShown(), "spell ring rendered without a target")

local map = MW.HUD.map
MW:Command("map")
check(MW.HUD.frame:IsShown() and map.frame:IsShown() and map.flag:IsShown() and map.player:IsShown() and
    map.status.text:find("WSG preview", 1, true), "map preview did not show labeled sample positions")
MW:Command("map")
check(not map.frame:IsShown(), "map preview toggle did not hide map")
MW:Command("auto")
state.wsg = true; fire("PLAYER_ENTERING_WORLD")
check(MW.inWSG and MW.HUD.frame:IsShown(), "WSG entry did not show HUD")
check(map.frame:IsShown() and #map.tiles == 2 and map.player:IsShown(), "WSG map art or player marker missing")
check(not map.flag:IsShown(), "flag shown when client reported no positions")
state.flags = {{0.4, 0.6, 137218}, {0.25, 0.75, 137200}}
map.frame.scripts.OnUpdate(map.frame, 0.5)
check(map.flag:IsShown() and map.flag.textureValue == 137200, "flag lookup selected the wrong faction")
state.faction = "Horde"; MW.HUD:RefreshMap()
check(map.flag.textureValue == 137218, "Horde flag lookup selected the wrong faction")
state.flags = {{secret, 0.6, 137218}, {0.25, 0.75, 137200}}
MW.HUD:RefreshMap()
check(not map.flag:IsShown(), "unreadable position retained a flag pin")
state.faction, state.flags = nil, {}
local function play()
    MW.Game:Toggle(); MW.Game:Resume()
    check(MW.Game.frame:IsShown() and MW.Game.frame.keyboard, "game did not capture deliberate resume")
end
local function released(message)
    check(not MW.Game.frame:IsShown() and not MW.Game.frame.keyboard and MW.Game.model.paused, message)
end
MW.Game:Toggle()
check(MW.Game.model.paused and not MW.Game.frame.keyboard, "opening game captured keyboard")
MW.Game:Resume()
fire("UNIT_COMBAT", "party1", "WOUND", secret)
fire("UNIT_COMBAT", secret)
check(MW.Game.frame:IsShown() and MW.Game.frame.keyboard, "unrelated unit interrupted game")
fire("UNIT_COMBAT", "player", "WOUND", secret); released("player combat did not release keyboard")
play(); state.combat = true; fire("PLAYER_REGEN_DISABLED"); released("combat entry did not release keyboard")
MW.Game:Toggle(); released("game opened in combat")
state.combat = false; fire("PLAYER_REGEN_ENABLED")
play(); state.dead = true; fire("PLAYER_DEAD"); released("death did not release keyboard")
MW.Game:Toggle(); released("game opened while dead")
state.dead = false; fire("PLAYER_ALIVE")
play(); fire("CHAT_MSG_BG_SYSTEM_HORDE", secret); released("WSG objective did not interrupt")
state.wsg = false; fire("PLAYER_ENTERING_WORLD")
play(); fire("CHAT_MSG_BG_SYSTEM_NEUTRAL", secret)
check(MW.Game.frame:IsShown(), "objective message interrupted outside WSG")
state.wsg = true; fire("ZONE_CHANGED_NEW_AREA"); released("world transition retained controls")
MW:Command("hide"); fire("SPELLS_CHANGED")
check(not MW.HUD.frame:IsShown(), "manual HUD hide was lost on spell refresh")
MW:Command("auto"); check(MW.HUD.frame:IsShown(), "auto HUD did not return inside WSG")
state.wsg = false; fire("PLAYER_ENTERING_WORLD")
check(not MW.HUD.frame:IsShown(), "auto HUD did not hide outside WSG")
check(not map.frame:IsShown(), "WSG map stayed open outside WSG")
MW:Command("show"); check(MW.HUD.frame:IsShown(), "manual HUD show failed")
for _, frame in ipairs(frames) do
    if frame.scripts.OnDragStart then
        frame.scripts.OnDragStart()
        if MW.HUD.frame.moving then break end
    end
end
check(MW.HUD.frame.moving, "HUD could not be dragged out of combat")

state.wsg = true; fire("PLAYER_ENTERING_WORLD")
local getDuration = C_Spell.GetSpellCooldownDuration
for _, unavailable in ipairs({function() error("restricted") end, function() return secret end}) do
    C_Spell.GetSpellCooldownDuration = unavailable; fire("SPELL_UPDATE_COOLDOWN")
    check(MW.HUD.icons[1].status.text == "?" and MW.HUD.icons[1].cooldown.duration == nil, "restricted cooldown retained misleading data")
end
C_Spell.GetSpellCooldownDuration = nil; fire("SPELL_UPDATE_COOLDOWN")
check(MW.HUD.icons[1].status.text == "?", "missing cooldown API did not degrade safely")
C_Spell.GetSpellCooldownDuration = getDuration
known[100] = secret; fire("SPELLS_CHANGED")
check(MW.HUD.icons[1].spellID == nil, "secret known-spell result was interpreted")
state.class = "PALADIN"; fire("PLAYER_ENTERING_WORLD"); fire("SPELLS_CHANGED")
check(MW.HUD.icons[1].spellID == 1044 and MW.HUD.icons[6].spellID == 498, "paladin learned-rank lookup failed")
local combatAPI, deadAPI, lockdownAPI = UnitAffectingCombat, UnitIsDeadOrGhost, InCombatLockdown
UnitAffectingCombat = function() return secret end
MW.Game:Toggle(); released("secret combat state allowed keyboard capture")
UnitAffectingCombat = nil; MW.Game:Toggle(); released("missing combat API allowed keyboard capture")
UnitAffectingCombat = combatAPI; InCombatLockdown = nil
MW.Game:Toggle(); released("missing lockdown API allowed keyboard capture")
InCombatLockdown = lockdownAPI; UnitIsDeadOrGhost = nil
MW.Game:Toggle(); released("missing death API allowed keyboard capture")
UnitIsDeadOrGhost = deadAPI
play(); state.focus = {}; MW.Game.frame.scripts.OnUpdate(MW.Game.frame, 0.1)
check(MW.Game.model.paused and not MW.Game.frame.keyboard, "chat focus retained keyboard capture")
state.focus = nil; MW.Game:Resume(); MW.Game:KeyDown("P")
check(not MW.Game.frame.keyboard and MW.Game.frame.propagate == false, "pause key leaked to a WoW binding")
MW.Game:Resume(); MW.Game:KeyDown("ESCAPE")
check(not MW.Game.frame:IsShown() and not MW.Game.frame.keyboard and MW.Game.frame.propagate == false,
    "close key leaked to a WoW binding")
play(); MW.Game.model:Reset()
MW.Game.model.piece = {kind = 4, rotation = 1, x = 4, y = 0}
MW.Game.model.board[2][4] = 1
MW.Game:KeyDown("SPACE")
check(MW.Game.model.over and not MW.Game.frame.keyboard and MW.Game.frame.propagate == false,
    "game-over drop key leaked to a WoW binding")

-- Localized spell families include learned ranks and a future rank.
Enum = {SpellBookSpellBank = {Player = 0}, SpellBookItemType = {Spell = 1, FutureSpell = 2}}
local names = {
    [133] = "Boule de feu", [116] = "Éclair de givre", [2136] = "Trait de feu",
    [100] = "Charge", [5176] = "Wrath", [853] = "Hammer of Justice", [3044] = "Arcane Shot",
}
local function entry(id, name, level, future)
    return {spellID = id, name = name, itemType = future and 2 or 1, isOffSpec = false, level = level}
end
local book = {
    entry(143, names[133], 6), entry(133, names[133], 1), entry(145, names[133], 12, true),
    entry(2136, names[2136], 6), entry(205, names[116], 8),
}
C_Spell.GetSpellName = function(id) return names[id] end
C_SpellBook.GetNumSpellBookSkillLines = function() return 1 end
C_SpellBook.GetSpellBookSkillLineInfo = function() return {itemIndexOffset = 0, numSpellBookItems = #book} end
C_SpellBook.GetSpellBookItemInfo = function(slot) return book[slot] end
C_SpellBook.GetSpellBookItemLevelLearned = function(slot) return book[slot].level end

local ranges = {[143] = true, [2136] = true, [205] = false}
local usability = {[143] = true, [2136] = true, [205] = true}
local durations = {[143] = ready, [2136] = recharging, [205] = ready}
local function getRange(id, unit)
    assert(unit == "target")
    return ranges[id]
end
C_Spell.IsSpellInRange = getRange
C_Spell.SpellHasRange = function(id) return id ~= state.zeroRangeSpell end
C_Spell.IsSpellUsable = function(id) return usability[id] end
C_Spell.GetSpellTexture = function(id) return 100000 + id end
C_Spell.GetSpellCooldownDuration = function(id, ignoreGCD)
    assert(ignoreGCD == true, "spell ring included the GCD")
    return durations[id]
end
state.class, state.level, state.wsg = "MAGE", 10, false
fire("PLAYER_ENTERING_WORLD")
local ring = MW.SpellRing
local fireball, fireBlast, frostbolt = unpack(ring.slots)
check(not ring.frame:IsShown() and ring.count == 3, "learned Mage spells did not populate the ring")
check(fireball.spellID == 143 and fireball.texture.textureValue == 100143,
    "Fireball did not use the highest learned rank and its native icon")
check(fireball.point[5] > 0 and fireBlast.point[4] > 0 and frostbolt.point[4] < 0,
    "Mage slots did not form a circle")

state.hasTarget, state.attackable, state.targetDead = true, true, false
fire("PLAYER_TARGET_CHANGED")
check(ring.frame:IsShown() and fireball:IsShown() and fireball.texture.alpha == 0.42,
    "in-range Fireball did not appear with the default opacity")
check(fireBlast:IsShown() and fireBlast.texture.alpha == 0 and fireBlast.cooldown.duration == recharging,
    "cooling down spell did not swap the icon for a native countdown")
check(not frostbolt:IsShown(), "out-of-range spell was shown")

local function tickRing() ring.frame.scripts.OnUpdate(ring.frame, 0.2) end
ranges[205] = true
tickRing()
tickRing()
check(frostbolt:IsShown() and frostbolt.pulse.plays == 1, "entering range did not pulse once")
usability[205] = false
tickRing()
check(frostbolt.texture.alpha == 0, "unusable spell retained its ready icon")
usability[205] = secret
tickRing()
check(frostbolt.texture.alpha == 0, "restricted usability was treated as ready")
ranges[205] = secret
tickRing()
check(not frostbolt:IsShown(), "restricted range showed a slot")
C_Spell.IsSpellInRange = nil
tickRing()
check(not fireball:IsShown() and not fireBlast:IsShown(), "missing range API retained visible slots")
C_Spell.IsSpellInRange = getRange
tickRing()
durations[2136] = ready
fire("SPELL_UPDATE_COOLDOWN")
check(fireBlast.texture.alpha == 0.42 and fireBlast.cooldown.duration == ready, "cooldown completion did not restore the icon")
durations[2136] = restricted
fire("SPELL_UPDATE_COOLDOWN")
check(rawequal(fireBlast.texture.alphaInput, secret) and fireBlast.cooldown.duration == restricted,
    "restricted cooldown did not stay inside native widgets")
durations[2136] = nil
fire("SPELL_UPDATE_COOLDOWN")
check(fireBlast.texture.alpha == 0 and fireBlast.cooldown.duration == nil, "missing cooldown was shown as ready")
C_Spell.GetSpellCooldown = function() return {isActive = false} end
fire("SPELL_UPDATE_COOLDOWN")
check(fireBlast.texture.alpha == 0.42, "public inactive cooldown did not restore the icon")

MW:Command("ring alpha 0.6")
MW:Command("ring radius 120")
MW:Command("ring offset 12 -50")
check(fireball.texture.alpha == 0.6 and fireball.point[5] == 120
    and ring.frame.point[4] == 12 and ring.frame.point[5] == -50, "ring settings did not update live")
MW:Command("ring alpha 7")
check(MW.db.ring.alpha == 0.6, "invalid opacity was stored")
MW:Command("ring reset")
check(fireball.texture.alpha == 0.42 and next(MW.db.ring) == nil, "reset did not restore the ring layout")
MW:Command("ring")
fire("SPELLS_CHANGED")
check(MW.db.rangeDisabled and not ring.frame:IsShown(), "ring toggle did not stay off")
MW:Command("range")
check(not MW.db.rangeDisabled and ring.frame:IsShown(), "range alias did not restore automatic visibility")

state.attackable = false
fire("PLAYER_TARGET_CHANGED")
check(not fireball:IsShown() and not fireBlast:IsShown(), "ring displayed spells against a friendly target")
state.attackable, state.targetDead = true, true
tickRing()
check(not fireball:IsShown(), "ring displayed a spell against a dead target")
state.targetDead = false
tickRing()
check(fireball:IsShown(), "ring did not recover when target became valid")
state.hasTarget = false
fire("PLAYER_TARGET_CHANGED")
check(not ring.frame:IsShown(), "clearing target did not clear and suspend the ring")

for _, profile in ipairs({{"WARRIOR", 100}, {"DRUID", 5176}, {"PALADIN", 853}, {"HUNTER", 3044}}) do
    local class, id = unpack(profile)
    state.class, state.hasTarget = class, true
    book = {entry(id, names[id], 1)}
    ranges[id], usability[id], durations[id] = true, true, ready
    fire("PLAYER_ENTERING_WORLD")
    check(ring.count == 1 and ring.slots[1].spellID == id and ring.slots[1]:IsShown()
        and not ring.slots[2]:IsShown(), class .. " profile did not replace Mage slots")
end
state.zeroRangeSpell = 3044
fire("SPELLS_CHANGED")
check(ring.count == 0 and not ring.frame:IsShown(), "spell without a range was displayed")

local escape = MW.EscapePrompt
local controls, equipped = {}, {}
local uses = {[101] = 438273, [102] = 5579, [103] = 99999}
local itemDurations = {}
local racialID, racialDuration
C_LossOfControl = {
    GetActiveLossOfControlDataCount = function() return #controls end,
    GetActiveLossOfControlData = function(index) return controls[index] end,
}
C_Item = {
    GetItemSpell = function(id) return "Use", uses[id] end,
    GetItemIconByID = function(id) return id + 1000 end,
    GetItemCooldown = function(id) return 0, itemDurations[id] or 0, true end,
}
function GetInventoryItemID(unit, slot)
    assert(unit == "player")
    return equipped[slot]
end
C_SpellBook.IsSpellKnown = function(id) return id == racialID end
C_Spell.GetSpellTexture = function(id) return id + 1000 end
C_Spell.GetSpellCooldownDuration = function(_, ignoreGCD)
    assert(ignoreGCD, "escape readiness included the GCD")
    return racialDuration
end
local function expectEscape(icon, message)
    check(escape.frame:IsShown() == (icon ~= nil)
        and (not icon or escape.texture.textureValue == icon), message)
end
local function control(kind, id)
    controls = {{locType = kind, spellID = id, timeRemaining = 3}}
    fire("LOSS_OF_CONTROL_ADDED", "player")
end
racialID, racialDuration, equipped[13] = 7744, ready, 101
control("FEAR_MECHANIC", 5782)
expectEscape(8744, "Will of the Forsaken did not take priority on fear")
control("POSSESS", 605)
expectEscape(8744, "Will of the Forsaken did not take priority on charm")
control("CONFUSE", 700)
expectEscape(8744, "sleep reported as confuse did not show Will of the Forsaken")
table.insert(controls, 1, {locType = "STUN", spellID = 853})
fire("LOSS_OF_CONTROL_UPDATE", "player")
expectEscape(8744, "a trinketable effect masked a breakable racial effect")
table.remove(controls, 1)
racialDuration = recharging
fire("SPELL_UPDATE_COOLDOWN")
expectEscape(1101, "trinket did not replace a racial on cooldown")
racialDuration = ready
for _, effect in ipairs({{"STUN", 853}, {"CONFUSE", 118}, {"CONFUSE", 6770}, {"ROOT", 339}}) do
    control(unpack(effect))
    expectEscape(1101, "trinket did not cover " .. effect[1])
end
for _, kind in ipairs({"SILENCE", "DISARM", "SCHOOL_INTERRUPT", secret}) do
    control(kind, secret)
    expectEscape(nil, "unbreakable or restricted control produced an alert")
end
racialID, equipped[13], equipped[14] = nil, 102, 103
control("CONFUSE", 118)
expectEscape(nil, "legacy or unrelated trinket was recommended for polymorph")
control("STUN", secret)
expectEscape(1102, "public stun type did not work with a secret spell ID")
itemDurations[102] = secret
fire("BAG_UPDATE_COOLDOWN")
expectEscape(nil, "restricted item cooldown was treated as ready")
C_Spell.GetItemCooldown = function() return {isActive = false, isEnabled = true} end
fire("BAG_UPDATE_COOLDOWN")
expectEscape(1102, "public item cooldown flags did not recover trinket readiness")
C_Spell.GetItemCooldown = nil
equipped[14] = 101
fire("PLAYER_EQUIPMENT_CHANGED", 14)
expectEscape(1101, "ready trinket in the second slot was missed")
racialID = 1259718
fire("SPELLS_CHANGED")
expectEscape(1260718, "human racial did not take priority on stun")
racialID, equipped = 20589, {}
control("ROOT", 339)
expectEscape(21589, "Escape Artist required an equipped trinket")
racialID = 20594
control("CONFUSE", 2094)
expectEscape(21594, "Stoneform did not recognise Blind")
state.dead = true
fire("PLAYER_DEAD")
expectEscape(nil, "escape prompt lingered after death")
state.dead = false
fire("PLAYER_ALIVE")
expectEscape(21594, "escape prompt did not recover after revival")
MW:Command("escape")
expectEscape(nil, "escape toggle did not hide the prompt")
MW:Command("escape")
expectEscape(21594, "escape toggle did not restore the prompt")
controls = {}
fire("LOSS_OF_CONTROL_UPDATE", "player")
expectEscape(nil, "escape prompt lingered after effect removal")

racialID, racialDuration, equipped[13] = 7744, ready, 101
ActionButton1 = {action = 1, bindingAction = "ACTIONBUTTON1", IsVisible = function() return true end}
ActionButton2 = {action = 2, bindingAction = "ACTIONBUTTON2", IsVisible = function() return true end}
local binding = "SHIFT-F"
function GetBindingKey(command)
    if command == "ACTIONBUTTON1" then return binding end
    if command == "ACTIONBUTTON2" then return "F" end
end
function GetBindingText(key) return key end
function GetActionInfo(slot)
    if slot == 1 then return "spell", 7744 end
    if slot == 2 then return "item", 101 end
    if slot == 3 then return "macro", 23 end
end
function GetMacroBody() return "#showtooltip\r\n/use 13" end

MW:Command("escape test")
expectEscape(8744, "fear preview did not use the racial")
check(escape.hotkey.text == "SHIFT-F", "racial preview missed the action binding")
binding = nil
fire("UPDATE_BINDINGS")
check(escape.hotkey.text == "", "removed binding left a stale label")
MW:Command("escape test stun")
expectEscape(1101, "stun preview did not use the equipped trinket")
check(escape.hotkey.text == "F", "trinket preview missed the item binding")
ActionButton2.action = 3
fire("ACTIONBAR_PAGE_CHANGED")
check(escape.hotkey.text == "F", "trinket preview missed the slot macro binding")
for _, value in ipairs(frames) do
    if value.events.LOSS_OF_CONTROL_ADDED then value.scripts.OnUpdate(value, 3) end
end
expectEscape(nil, "preview did not time out")
MW:Command("escape test stun")
control("FEAR", 5782)
expectEscape(8744, "real crowd control did not replace preview")
controls = {}
fire("LOSS_OF_CONTROL_UPDATE", "player")
expectEscape(nil, "preview returned after real crowd control ended")

-- Seal indicator: aura reads out of combat, own-cast estimate in combat.
local now, auras, secretAuras = 100, {}, {}
function GetTime() return now end
names[20154], names[1311649] = "Seal of Righteousness", "Localized Fury"
book[#book + 1] = entry(20288, names[20154], 18)
C_Secrets = {
    ShouldSpellAuraBeSecret = function(id) return secretAuras[id] or false end,
    ShouldUnitSpellCastBeSecret = function(unit) assert(unit == "player"); return false end,
}
local function playerAura(id) return auras[id] end
local function auraByName(unit, name, filter)
    assert(unit == "player" and filter == "HELPFUL")
    return auras[name]
end
C_UnitAuras = {GetAuraDataByIndex = function() return secret end,
    GetPlayerAuraBySpellID = playerAura, GetAuraDataBySpellName = auraByName}
state.attackable, state.combat = true, false
fire("PLAYER_REGEN_ENABLED")
-- The class changed to paladin after ADDON_LOADED; the indicator must have started then.
local paladin = MW.paladinFrame
check(paladin, "paladin indicators did not start when the class became readable")
local sealTicker = tickers[#tickers]
check(sealTicker and sealTicker.interval <= 1, "seal state is not refreshed at least every second")
local function tick() sealTicker.callback() end
local function cast(id) fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", id) end
fire("SPELLS_CHANGED")
local sealLabel = paladin and paladin.sealLabel
local function red() return sealLabel.color[1] == 1 and sealLabel.color[2] < 0.5 end
local function gray() return sealLabel.color[1] < 1 and sealLabel.color[1] == sealLabel.color[3] end
check(sealLabel and sealLabel.text == "SEAL" and red() and sealLabel.blink.playing,
    "restricted unrelated buffs or late class hid the blinking seal warning")
auras[20288] = {spellId = 20288, name = secret, expirationTime = 108, duration = 20}
fire("UNIT_AURA", "player")
check(sealLabel.text == "8" and sealLabel.textHeight == 20 and not red() and not gray() and not sealLabel.blink.playing,
    "small white seal timer was not shown")
check(MW.db.sealDurations[names[20154]] == 20, "seal duration was not learned from the aura")
now = 104
tick()
check(sealLabel.text == "4.0", "readable seal countdown was not shown")
local height = sealLabel.textHeight
now = 107
tick()
check(sealLabel.text == "1.0" and sealLabel.textHeight > height, "countdown did not grow")
-- Clicking the seal off may produce no usable event; the timer must catch it.
auras[20288] = nil
tick()
check(sealLabel.text == "SEAL" and sealLabel.textHeight == 32 and red(), "timer missed a removed seal")

-- In combat the indicator never reads auras and counts down on its own clock.
now = 110
auras[20288] = {spellId = 20288, expirationTime = 130, duration = 20}
tick()
check(sealLabel.text == "20", "seal timer before combat was not shown")
state.combat = true
fire("PLAYER_REGEN_DISABLED")
local function noAuraRead() error("aura data read in combat") end
C_UnitAuras.GetPlayerAuraBySpellID, C_UnitAuras.GetAuraDataBySpellName = noAuraRead, noAuraRead
now = 126
tick()
check(sealLabel.text == "4.0" and MW.sealStatus:match("combat estimate"), "combat estimate did not count down")
now = 131
tick()
check(sealLabel.text == "SEAL" and red(), "combat estimate did not expire into the warning")
cast(20288)
check(sealLabel.text == "20", "seal cast in combat did not restart the timer with the learned duration")
cast(853)
check(sealLabel.text == "20", "non-seal cast changed the seal estimate")
cast(secret)
check(sealLabel.text == "20", "restricted non-seal cast discarded the estimate")
local castLog = table.concat(MW:LogLines(), "\n")
check(castLog:match("%[cast%] 20288 Seal of Righteousness") and castLog:match("%[cast%] 853 Hammer of Justice")
    and castLog:match("%[cast%] restricted spell ID"), "player casts were not logged")
cast(1311649)
check(sealLabel.text == "30", "unlearned seal did not use the default duration")
C_Secrets.ShouldUnitSpellCastBeSecret = function() return true end
cast(secret)
check(sealLabel.text == "?" and gray(), "a possibly hidden seal cast kept a stale estimate")
cast(20288)
fire("PLAYER_DEAD")
check(sealLabel.text == "" and MW.sealStatus:match("no seal; dead"), "seal warning shown while dead")
fire("PLAYER_ALIVE")
tick()
check(sealLabel.text == "SEAL", "death did not clear the seal")
state.combat = false
fire("PLAYER_REGEN_ENABLED")
C_UnitAuras.GetPlayerAuraBySpellID, C_UnitAuras.GetAuraDataBySpellName = playerAura, auraByName
auras = {}
tick()
check(sealLabel.text == "SEAL" and MW.sealStatus:match("aura read"), "aura reads did not resume after combat")

-- Restricted aura data out of combat keeps the estimate instead of hiding the timer.
auras[20288] = {spellId = 20288, expirationTime = now + 12, duration = 20}
tick()
secretAuras[20288] = true
tick()
check(sealLabel.text == "12" and MW.sealStatus:match("estimate; auras restricted"), "restricted read dropped the estimate")
now = now + 13
tick()
check(sealLabel.text == "SEAL", "restricted estimate did not expire")
secretAuras[20288] = nil
auras[20288] = {spellId = 20288, expirationTime = secret}
tick()
check(sealLabel.text == "?" and gray(), "active seal with restricted expiration was not shown as unknown")
-- A secret table passes issecretvalue but throws when indexed.
local locked = setmetatable({}, {__index = function() error("secret table indexed") end})
function canaccesstable(value) return value ~= locked end
auras = {[21082] = locked}
tick()
check(sealLabel.text == "?" and MW.sealStatus:match("restricted"), "secret aura table was indexed")
canaccesstable = nil
now = 100
auras = {
    [1311649] = {spellId = 1311649, expirationTime = 108},
    [21082] = {spellId = 21082, expirationTime = secret, auraInstanceID = 42},
}
local objectRemaining = 20
C_UnitAuras.GetAuraDuration = function(unit, id)
    assert(unit == "player" and id == 42)
    return {GetRemainingDuration = function() return objectRemaining end}
end
tick()
check(sealLabel.text == "20", "outgoing seal masked a fresh seal during overlap")
auras[1311649] = nil
objectRemaining = 2.5
tick()
check(sealLabel.text == "2.5", "public duration object did not recover the countdown")
objectRemaining = secret
tick()
check(sealLabel.text == "?", "restricted duration object produced a countdown")
auras = {}
tick()
check(sealLabel.text == "SEAL" and sealLabel.textHeight == 32, "warning did not reset after seal removal")
-- An unexpected failure must clear the display instead of freezing the last text.
local clock = GetTime
GetTime = function() error("clock failed") end
tick()
check(sealLabel.text == "" and MW.sealStatus:match("^error"), "failed refresh left stale seal text")
GetTime = clock
tick()
check(sealLabel.text == "SEAL", "seal warning did not recover after an error")
local lineInfo = C_SpellBook.GetSpellBookSkillLineInfo
C_SpellBook.GetSpellBookSkillLineInfo = function() return secret end
fire("SPELLS_CHANGED")
check(sealLabel.text == "SEAL", "restricted rescan discarded the complete seal rank list")
C_SpellBook.GetSpellBookSkillLineInfo = lineInfo
fire("PLAYER_ENTERING_WORLD")
check(MW.paladinFrame == paladin and #tickers == 1, "paladin indicators were created twice")
state.attackable = false
fire("PLAYER_TARGET_CHANGED")
check(sealLabel.text == "", "seal warning remained on a nonattackable target")
auras[20288] = {spellId = 20288, expirationTime = 120}
tick()
check(sealLabel.text == "20", "seal timer was hidden without an attackable target")
auras = {}
tick()

-- Paladin aura: blinking AURA warning when none is active, big letter for the current aura.
names[465], names[7294] = "Devotion Aura", "Retribution Aura"
book[#book + 1] = entry(10290, names[465], 10)
book[#book + 1] = entry(7294, names[7294], 16)
local auraLabel, iconFrame, auraLetter = paladin.auraLabel, paladin.iconFrame, paladin.auraLetter
fire("SPELLS_CHANGED")
check(auraLabel.text == "AURA" and auraLabel.blink.playing and not iconFrame.shown, "missing aura warning did not blink")
check(sealLabel.blink.playing == false or sealLabel.text == "SEAL", "seal blink state is inconsistent")
auras[10290] = {spellId = 10290, expirationTime = 0}
tick()
check(auraLabel.text == "" and not auraLabel.blink.playing and iconFrame.shown and auraLetter.text == "D"
    and auraLetter.textHeight == 40
    and MW.auraStatus:match("Devotion Aura active"), "learned aura rank was not shown as the current aura")
check(iconFrame.alpha < 1, "current aura letter is not transparent")
check(iconFrame.point[2] == MW.SpellRing.frame and iconFrame.point[4] == 0 and iconFrame.point[5] > 0,
    "Devotion Aura was not placed at twelve o'clock inside the spell ring")
state.combat = true
fire("PLAYER_REGEN_DISABLED")
C_UnitAuras.GetPlayerAuraBySpellID, C_UnitAuras.GetAuraDataBySpellName = noAuraRead, noAuraRead
cast(7294)
check(auraLetter.text == "R" and MW.auraStatus:match("Retribution Aura active %[combat estimate%]"),
    "aura cast in combat did not switch the current aura")
check(iconFrame.point[2] == MW.SpellRing.frame and iconFrame.point[4] > 30 and iconFrame.point[5] > 0,
    "Retribution Aura was not placed at its own position inside the spell ring")
check(table.concat(MW:LogLines(), "\n"):match("%[cast%] 7294 Retribution Aura"), "aura cast was not logged")
C_Secrets.ShouldUnitSpellCastBeSecret = function() return true end
cast(secret)
check(not iconFrame.shown and auraLabel.text == "" and MW.auraStatus:match("unknown"),
    "a possibly hidden aura cast kept a stale aura")
C_Secrets.ShouldUnitSpellCastBeSecret = function() return false end
state.combat = false
fire("PLAYER_REGEN_ENABLED")
C_UnitAuras.GetPlayerAuraBySpellID, C_UnitAuras.GetAuraDataBySpellName = playerAura, auraByName
auras = {}
state.dead = true
tick()
check(auraLabel.text == "" and MW.auraStatus:match("dead"), "aura warning shown while dead")
state.dead = false
tick()
check(auraLabel.text == "AURA" and auraLabel.blink.playing, "aura warning did not return after resurrection")
auras[names[465]] = {expirationTime = 0}
tick()
check(iconFrame.shown and MW.auraStatus:match("Devotion Aura active %[aura read%]"), "aura found by name was missed")
auras[names[465]] = nil
auras[7294] = {spellId = 7294, expirationTime = 0}
tick()
check(auraLetter.text == "R", "aura change out of combat was not read")
auras = {}
local learnedBook = book
book = {}
fire("SPELLS_CHANGED")
check(auraLabel.text == "" and MW.auraStatus:match("no aura learned"), "aura warning shown without a learned aura")
book = learnedBook
fire("SPELLS_CHANGED")
check(auraLabel.text == "AURA", "aura warning did not return with learned auras")

-- Quest box: shows only the active quest and replaces Blizzard's objective tracker out of combat.
local quests = {
    [101] = {title = "Kobold Camp Cleanup", objectives = {{text = "Kobold Vermin slain: 3/10", finished = false}}},
    [102] = {title = "Wolves Across the Border", objectives = {
        {text = "Tough Wolf Meat: 8/8", finished = true}, {text = "Wolf Fang: 1|2", finished = false}}},
}
local questOrder, superTracked = {101, 102}, nil
C_SuperTrack = {GetSuperTrackedQuestID = function() return superTracked end}
C_QuestLog = {
    GetLogIndexForQuestID = function(id) for i, value in ipairs(questOrder) do if value == id then return i end end end,
    GetNumQuestWatches = function() return 0 end,
    GetNumQuestLogEntries = function() return #questOrder + 1, #questOrder end,
    GetInfo = function(i)
        if i == 1 then return {isHeader = true, title = "Elwynn Forest"} end
        return {questID = questOrder[i - 1], isHeader = false, isHidden = false}
    end,
    GetTitleForQuestID = function(id) return quests[id] and quests[id].title end,
    GetQuestObjectives = function(id) return quests[id] and quests[id].objectives end,
    ReadyForTurnIn = function(id) return quests[id] and quests[id].ready or false end,
    IsComplete = function(id) return quests[id] and quests[id].ready or false end,
    IsFailed = function() return false end,
}
ObjectiveTrackerFrame = frame()
local box = MW.QuestBox.frame
state.combat = false
fire("PLAYER_REGEN_ENABLED")
fire("PLAYER_ENTERING_WORLD")
check(box.shown and box.title.text == "Kobold Camp Cleanup" and box.body.text:match("Kobold Vermin slain: 3/10"),
    "quest box did not show the first quest in the log")
check(not ObjectiveTrackerFrame.shown, "Blizzard's quest tracker was not hidden")
fire("QUEST_WATCH_UPDATE", 102)
check(box.title.text == "Wolves Across the Border" and box.body.text:match("8a8a8a%- Tough Wolf Meat")
    and box.body.text:match("Wolf Fang: 1||2"), "quest box did not follow the quest that progressed")
superTracked = 101
fire("SUPER_TRACKING_CHANGED")
check(box.title.text == "Kobold Camp Cleanup", "quest box did not follow the super-tracked quest")
quests[101].ready = true
fire("QUEST_LOG_UPDATE")
check(box.body.text:match("Ready to turn in"), "completed quest was not shown as ready")
ObjectiveTrackerFrame:Show()
check(not ObjectiveTrackerFrame.shown, "Blizzard re-showed its tracker over the quest box")
state.combat = true
fire("PLAYER_REGEN_DISABLED")
ObjectiveTrackerFrame:Show()
check(ObjectiveTrackerFrame.shown, "Blizzard's tracker was hidden in combat")
state.combat = false
fire("PLAYER_REGEN_ENABLED")
check(not ObjectiveTrackerFrame.shown, "Blizzard's tracker was not hidden after combat")
box.scripts.OnDragStop(box)
check(type(MW.db.quest.x) == "number" and type(MW.db.quest.y) == "number", "quest box position was not saved")
MW:Command("quest")
check(not box.shown and ObjectiveTrackerFrame.shown, "turning the quest box off did not restore Blizzard's tracker")
MW:Command("quest")
check(box.shown and not ObjectiveTrackerFrame.shown, "turning the quest box on did not replace Blizzard's tracker")
MW:Command("quest blizzard")
check(box.shown and ObjectiveTrackerFrame.shown, "/mw quest blizzard did not restore Blizzard's tracker")
MW:Command("quest blizzard")
questOrder, superTracked = {}, nil
MW.QuestBox.lastProgress = nil
fire("QUEST_REMOVED", 101)
check(not box.shown, "quest box stayed visible with an empty quest log")

-- The diagnostic log is bounded, ordered oldest first and printable.
local logged = MW:LogLines()
local loggedText = table.concat(logged, "\n")
check(loggedText:match("%[seal%] no seal; no attackable target") and loggedText:match("%[aura%] no aura; warning shown"),
    "seal and aura transitions were not logged")
for i = 1, 620 do MW:Log("test", i .. string.rep("x", 300)) end
logged = MW:LogLines()
check(#logged == 500 and #logged[1] == 200 and logged[1]:match("%[test%] 121x")
    and logged[500]:match("%[test%] 620x"), "log ring buffer lost order or bounds")
local printed = #messages
MW:Command("dump 5")
check(#messages == printed + 6 and messages[#messages]:match("620x"), "/mw dump did not print the latest lines")
MW:Command("dump clear")
check(#MW:LogLines() == 0, "/mw dump clear kept log lines")

C_Spell.GetSpellName = function(id) return names[id] end
names[679], names[879], names[20271] = "Holy Strike", "Exorcism", "Judgement"
book = {
    entry(678, names[679], 12), entry(679, names[679], 6), entry(879, names[879], 20),
    entry(853, names[853], 8), entry(20271, names[20271], 4),
}
state.class = "PALADIN"
fire("PLAYER_ENTERING_WORLD")
check(ring.count == 3 and ring.slots[2].spellID == 678 and ring.slots[3].spellID == 853,
    "Paladin ring did not replace Exorcism and select the learned Holy Strike rank")
check(ring.slots[2].point[4] > 0 and ring.slots[2].point[5] < 0 and ring.slots[3].point[4] < 0,
    "Paladin ring did not put Holy Strike bottom right and Justice in Exorcism's position")

print("Addon lifecycle: " .. checks .. " checks passed")
