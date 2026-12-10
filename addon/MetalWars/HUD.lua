local _, MW = ...
local HUD = {}
MW.HUD = HUD
local MAP_WIDTH, MAP_HEIGHT = 352, 174
local PREVIEW_MAP_ID = 1460
local FLAG_TEXTURE = { Alliance = 137200, Horde = 137218 }

local function coordinate(value)
    return MW:IsPlain(value) and type(value) == "number" and value >= 0 and value <= 1
end

local function flagPosition(mapID)
    local faction = MW:Read(UnitFactionGroup, "player")
    local texture = type(faction) == "string" and FLAG_TEXTURE[faction]
    local count = MW:Read(GetNumBattlefieldFlagPositions)
    local getPosition = C_PvP and C_PvP.GetBattlefieldFlagPosition
    if not texture or type(count) ~= "number" or not getPosition then return end
    for index = 1, math.min(count, 8) do
        local ok, x, y, icon = pcall(getPosition, index, mapID)
        if ok and MW:IsPlain(icon) and icon == texture and coordinate(x) and coordinate(y) then
            return x, y, texture
        end
    end
end

local function text(parent, font, x, y, width)
    local label = parent:CreateFontString(nil, "OVERLAY", font)
    label:SetPoint("TOPLEFT", x, y)
    label:SetWidth(width)
    label:SetJustifyH("LEFT")
    return label
end

local function button(parent, label, callback)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(108, 23)
    b:SetText(label)
    b:SetScript("OnClick", callback)
    return b
end

function HUD:RefreshMapArt(mapID)
    local map = self.map
    map.mapID = mapID
    map.width, map.height = MAP_WIDTH, MAP_HEIGHT
    for _, tile in ipairs(map.tiles) do tile:Hide() end
    map.canvas:SetSize(map.width, map.height)
    if not mapID then return end

    local layers = MW:Read(C_Map and C_Map.GetMapArtLayers, mapID)
    local layer = type(layers) == "table" and layers[1]
    if not layer then return end
    local w, h = layer.layerWidth, layer.layerHeight
    local tw, th = layer.tileWidth, layer.tileHeight
    if w <= 0 or h <= 0 or tw <= 0 or th <= 0 then return end
    local cols, rows = math.ceil(w / tw), math.ceil(h / th)
    local textures = MW:Read(C_Map.GetMapArtLayerTextures, mapID, 1)
    if type(textures) ~= "table" or #textures < cols * rows or cols * rows > 32 then return end

    local scale = math.min(MAP_WIDTH / w, MAP_HEIGHT / h)
    map.width, map.height = w * scale, h * scale
    map.canvas:SetSize(map.width, map.height)
    for index = 1, cols * rows do
        local x, y = ((index - 1) % cols) * tw, math.floor((index - 1) / cols) * th
        local tileWidth, tileHeight = math.min(tw, w - x), math.min(th, h - y)
        local tile = map.tiles[index] or map.canvas:CreateTexture(nil, "ARTWORK")
        map.tiles[index] = tile
        tile:SetTexture(textures[index])
        tile:SetTexCoord(0, tileWidth / tw, 0, tileHeight / th)
        tile:ClearAllPoints()
        tile:SetPoint("TOPLEFT", map.canvas, "TOPLEFT", x * scale, -y * scale)
        tile:SetSize(tileWidth * scale, tileHeight * scale)
        tile:Show()
    end
end

local function placeMarker(map, marker, x, y)
    if not coordinate(x) or not coordinate(y) then marker:Hide(); return end
    marker:ClearAllPoints()
    marker:SetPoint("CENTER", map.canvas, "TOPLEFT", x * map.width, -y * map.height)
    marker:Show()
end

function HUD:RefreshMap()
    local map = self.map
    if not MW.inWSG then
        if not self.previewMap then return end
        local previewID = self.lastWSGMapID or PREVIEW_MAP_ID
        if previewID ~= map.mapID then self:RefreshMapArt(previewID) end
        map.flag:SetTexture(FLAG_TEXTURE.Alliance)
        placeMarker(map, map.flag, 0.62, 0.36)
        placeMarker(map, map.player, 0.34, 0.67)
        map.status:SetText("WSG preview")
        return
    end
    local mapID = MW:Read(C_Map and C_Map.GetBestMapForUnit, "player")
    if type(mapID) ~= "number" or mapID <= 0 then mapID = nil end
    if mapID then self.lastWSGMapID = mapID end
    if mapID ~= map.mapID then self:RefreshMapArt(mapID) end
    local x, y, texture
    local playerX, playerY
    if mapID then
        x, y, texture = flagPosition(mapID)
        local player = MW:Read(C_Map.GetPlayerMapPosition, mapID, "player")
        if player then
            local ok
            ok, playerX, playerY = pcall(function() return player:GetXY() end)
            if not ok then playerX, playerY = nil, nil end
        end
    end
    if texture then map.flag:SetTexture(texture) end
    placeMarker(map, map.flag, x, y)
    placeMarker(map, map.player, playerX, playerY)
    map.status:SetText((texture and "Our flag" or "Flag position unknown") ..
        (map.player:IsShown() and "   |cff7ce7ffâ€¢ You|r" or ""))
end

function HUD:InitMap(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(MAP_WIDTH, MAP_HEIGHT + 24)
    local canvas = CreateFrame("Frame", nil, frame)
    canvas:SetPoint("TOP", frame, "TOP", 0, -20)
    canvas:SetSize(MAP_WIDTH, MAP_HEIGHT)
    local background = canvas:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0.12, 0.16, 0.15, 1)
    local flag = canvas:CreateTexture(nil, "OVERLAY")
    flag:SetSize(20, 20)
    local player = canvas:CreateTexture(nil, "OVERLAY")
    player:SetSize(6, 6)
    player:SetColorTexture(0.48, 0.91, 1, 1)
    self.map = {
        frame = frame, canvas = canvas, flag = flag, player = player, tiles = {},
        width = MAP_WIDTH, height = MAP_HEIGHT,
        status = text(frame, "GameFontHighlightSmall", 0, 0, MAP_WIDTH),
    }
    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, delta)
        if not MW.inWSG then return end
        elapsed = elapsed + delta
        if elapsed < 0.5 then return end
        elapsed = 0
        self:RefreshMap()
    end)
    frame:Hide()
end

function HUD:ResetPosition()
    local f = self.frame
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", -210, 170)
end

function HUD:Init()
    if self.frame then return end
    local f = CreateFrame("Frame", "MetalWarsHUD", UIParent, "BackdropTemplate")
    self.frame = f
    f:SetSize(376, 62)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    f:SetBackdropColor(0.055, 0.06, 0.07, 0.96)
    f:SetBackdropBorderColor(0.5, 0.3, 0.18, 1)
    self:ResetPosition()
    local pos = MW.db.position
    if type(pos) == "table" and type(pos.x) == "number" and type(pos.y) == "number" then
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "CENTER", pos.x, pos.y)
    end

    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    header:SetHeight(30)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() if not MW:IsInCombat() then f:StartMoving() end end)
    header:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local x, y = f:GetCenter()
        local ux, uy = UIParent:GetCenter()
        MW.db.position = { x = x - ux, y = y - uy }
    end)
    text(header, "GameFontNormal", 12, -9, 300):SetText("|cffea9650MetalWars|r  /  Warsong Gulch")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetSize(28, 28)
    close:SetScript("OnClick", function() MW.forceHUD = false; f:Hide() end)

    self.buttons = {
        button(f, "Flagstack", function() MW.Game:Toggle() end),
        button(f, "Map preview", function() MW:Command("map") end),
        button(f, "Auto HUD", function() MW.forceHUD = nil; HUD:Refresh() end),
    }
    self.previewButton = self.buttons[2]

    self.icons = {}
    for i = 1, 6 do
        local icon = CreateFrame("Button", nil, f)
        icon:SetSize(40, 40)
        icon:SetPoint("TOPLEFT", 14 + (i - 1) * 59, -34)
        icon.texture = icon:CreateTexture(nil, "ARTWORK")
        icon.texture:SetAllPoints()
        icon.cooldown = CreateFrame("Cooldown", nil, icon, "CooldownFrameTemplate")
        icon.cooldown:SetAllPoints()
        icon.cooldown:SetDrawEdge(true)
        icon.cooldown:SetHideCountdownNumbers(false)
        icon.label = icon:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        icon.label:SetPoint("TOP", icon, "BOTTOM", 0, -3)
        icon.label:SetWidth(57)
        icon.status = icon:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        icon.status:SetPoint("CENTER")
        icon:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if self.spellID then GameTooltip:SetSpellByID(self.spellID)
            else GameTooltip:SetText(self.entry.label .. " â€” not learned") end
            GameTooltip:Show()
        end)
        icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.icons[i] = icon
    end
    f:SetScript("OnShow", function() HUD:RefreshCooldowns() end)
    self:InitMap(f)
    self:RefreshSpells()
    self:Refresh()
end

function HUD:RefreshSpells()
    if not self.frame then return end
    local profile = MW.Classes[MW.class]
    for i, icon in ipairs(self.icons) do
        local entry = profile and profile.spells[i]
        if entry then
            icon.entry = entry
            icon.spellID = MW:KnownSpell(entry)
            icon.texture:SetTexture(MW:Read(C_Spell and C_Spell.GetSpellTexture,
                icon.spellID or entry.ids[1]) or 134400)
            icon.texture:SetDesaturated(not icon.spellID)
            icon.texture:SetAlpha(icon.spellID and 1 or 0.35)
            icon.label:SetText(entry.label)
            icon:Show()
        else
            icon:Hide()
        end
    end
    self:RefreshCooldowns()
end

function HUD:RefreshCooldowns()
    if not self.icons then return end
    for _, icon in ipairs(self.icons) do
        if icon.entry then
            icon.cooldown:Clear()
            icon.status:SetText(icon.spellID and "" or "â€”")
            if icon.spellID then
                local getDuration = C_Spell and C_Spell.GetSpellCooldownDuration
                local ok, duration = false, nil
                if getDuration then ok, duration = pcall(getDuration, icon.spellID, true) end
                if ok and MW:IsPlain(duration) then
                    if duration then
                        -- Pass the opaque object straight to Blizzard's widget.
                        -- Never compare, subtract or format hidden timing values.
                        local drawn = pcall(icon.cooldown.SetCooldownFromDurationObject, icon.cooldown, duration)
                        if not drawn then icon.status:SetText("?") end
                    end
                else
                    icon.status:SetText("?")
                end
            end
        end
    end
end

function HUD:Refresh()
    if not self.frame then return end
    local height = MW.Classes[MW.class] and 130 or 62
    local visible = MW.forceHUD
    if visible == nil then visible = MW.inWSG end
    local showMap = visible and (MW.inWSG or self.previewMap) or false
    self.previewButton:SetShown(not MW.inWSG)
    self.previewButton:SetText(self.previewMap and "Hide preview" or "Map preview")
    for i, control in ipairs(self.buttons) do
        control:SetPoint("TOPLEFT", 12 + (i - 1) * 118, 31 - height)
    end
    self.map.frame:SetPoint("TOPLEFT", 12, -height)
    self.frame:SetHeight(showMap and height + MAP_HEIGHT + 28 or height)
    if showMap then self:RefreshMap() end
    self.map.frame:SetShown(showMap)
    self.frame:SetShown(visible)
    self:RefreshCooldowns()
end

-- The spell ring shares this TOC entry for live development reloads.
local Ring = {}
MW.SpellRing = Ring

local layoutDefaults = { alpha = 0.42, size = 38, radius = 102, x = 0, y = -42 }
local layoutLimits = { alpha = {0.1, 1}, size = {20, 72}, radius = {60, 250}, x = {-500, 500}, y = {-400, 400} }

local function layoutValue(key, value)
    local limits = layoutLimits[key]
    if type(value) == "number" and value >= limits[1] and value <= limits[2] then return value end
end

local function makeSlot(parent)
    local slot = CreateFrame("Frame", nil, parent)
    local texture = slot:CreateTexture(nil, "ARTWORK")
    texture:SetAllPoints()
    texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local cooldown = CreateFrame("Cooldown", nil, slot, "CooldownFrameTemplate")
    cooldown:SetAllPoints()
    cooldown:EnableMouse(false)
    cooldown:SetDrawSwipe(false)
    cooldown:SetDrawEdge(false)
    cooldown:SetDrawBling(false)
    cooldown:SetHideCountdownNumbers(false)
    cooldown:SetMinimumCountdownDuration(0)
    cooldown:Show()

    local pulse = slot:CreateAnimationGroup()
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetDuration(0.24)
    fade:SetFromAlpha(0.5)
    fade:SetToAlpha(1)
    slot.texture, slot.cooldown, slot.pulse = texture, cooldown, pulse
    slot:Hide()
    return slot
end

function Ring:Init()
    local f = CreateFrame("Frame", "MetalWarsSpellRing", UIParent)
    f:SetSize(1, 1)
    f:SetFrameStrata("MEDIUM")
    f:Hide()
    self.frame, self.slots = f, {}
    local elapsed = 0
    f:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed < 0.10 then return end
        elapsed = 0
        self:Update()
    end)
end

local paladinSlotAngles = { 0, 120, 240, 180 }

function Ring:Layout()
    local saved = MW.db.ring
    local function value(key)
        return layoutValue(key, saved[key]) or layoutDefaults[key]
    end
    local size, radius, alpha = value("size"), value("radius"), value("alpha")
    self.frame:ClearAllPoints()
    self.frame:SetPoint("CENTER", UIParent, "CENTER", value("x"), value("y"))
    for i = 1, self.count do
        local slot = self.slots[i]
        local angle = 2 * math.pi * (i - 1) / self.count
        if MW.class == "PALADIN" then
            angle = math.rad(paladinSlotAngles[slot.candidateIndex])
        end
        slot:ClearAllPoints()
        slot:SetPoint("CENTER", self.frame, "CENTER", math.sin(angle) * radius, math.cos(angle) * radius)
        slot:SetSize(size, size)
        slot.iconAlpha = alpha
    end
end

local function learnedRingSpells(candidates)
    local byName, spells = {}, {}
    local spell, book = C_Spell, C_SpellBook
    if not spell or not book or not Enum or not Enum.SpellBookSpellBank or not Enum.SpellBookItemType then
        return spells
    end
    for i, id in ipairs(candidates) do
        local name = MW:Read(spell.GetSpellName, id)
        if type(name) == "string" and name ~= "" then byName[name] = i end
    end
    local count = MW:Read(book.GetNumSpellBookSkillLines)
    if type(count) ~= "number" then return spells end
    local bank = Enum.SpellBookSpellBank.Player
    for i = 1, count do
        local line = MW:Read(book.GetSpellBookSkillLineInfo, i)
        local offset = line and line.itemIndexOffset
        local size = line and line.numSpellBookItems
        if MW:IsPlain(offset) and MW:IsPlain(size) and type(offset) == "number" and type(size) == "number" then
            for slot = offset + 1, offset + size do
                local item = MW:Read(book.GetSpellBookItemInfo, slot, bank)
                local index = item and MW:IsPlain(item.name) and byName[item.name]
                if index and MW:IsPlain(item.itemType) and item.itemType == Enum.SpellBookItemType.Spell
                    and MW:IsPlain(item.isOffSpec) and item.isOffSpec == false
                    and MW:IsPlain(item.spellID) and type(item.spellID) == "number" then
                    local level = MW:Read(book.GetSpellBookItemLevelLearned, slot, bank)
                    local current = spells[index]
                    if type(level) == "number" and (not current or level >= current.level) then
                        spells[index] = { id = item.spellID, level = level }
                    end
                end
            end
        end
    end
    return spells
end

function Ring:RefreshSpells()
    if not self.frame then self:Init() end
    local candidates = MW.RingSpells[MW.class] or {}
    local learned = learnedRingSpells(candidates)
    self.count = 0
    for i in ipairs(candidates) do
        local entry = learned[i]
        if entry and MW:Read(C_Spell.SpellHasRange, entry.id) == true then
            local icon = MW:Read(C_Spell.GetSpellTexture, entry.id)
            if icon then
                self.count = self.count + 1
                local slot = self.slots[self.count] or makeSlot(self.frame)
                self.slots[self.count] = slot
                slot.spellID, slot.candidateIndex = entry.id, i
                slot.texture:SetTexture(icon)
            end
        end
    end
    self:Layout()
    self:RefreshTarget()
end

local function readCooldown(slot)
    local duration = MW:Read(C_Spell.GetSpellCooldownDuration, slot.spellID, true)
    slot.duration, slot.cooldownInactive = duration, false
    if duration then
        if pcall(slot.cooldown.SetCooldownFromDurationObject, slot.cooldown, duration, true) then return end
    else
        -- Some client calls can omit the duration. Require positive evidence of readiness.
        local info = MW:Read(C_Spell.GetSpellCooldown, slot.spellID)
        if type(info) == "table" then
            local active = info.isActive
            slot.cooldownInactive = MW:IsPlain(active) and active == false
        end
    end
    slot.cooldown:Clear()
end

local function drawIcon(slot)
    if MW:Read(C_Spell.IsSpellUsable, slot.spellID) == true then
        if slot.duration then
            local ok, active = pcall(function() return slot.duration:IsActive() end)
            -- The texture consumes the boolean directly, including on restricted durations.
            if ok and pcall(slot.texture.SetAlphaFromBoolean, slot.texture, active, 0, slot.iconAlpha) then return end
        elseif slot.cooldownInactive then
            slot.texture:SetAlpha(slot.iconAlpha)
            return
        end
    end
    slot.texture:SetAlpha(0)
end

function Ring:Update(refreshCooldowns)
    local valid = not MW:IsDead()
        and MW:Read(UnitCanAttack, "player", "target") == true
        and MW:Read(UnitIsDeadOrGhost, "target") == false
    for i = 1, self.count do
        local slot = self.slots[i]
        local inRange = valid and MW:Read(C_Spell and C_Spell.IsSpellInRange, slot.spellID, "target") == true
        if inRange then
            if refreshCooldowns or not slot.inRange then readCooldown(slot) end
            drawIcon(slot)
            slot:Show()
            if slot.inRange == false and not refreshCooldowns then slot.pulse:Play() end
        elseif slot.inRange ~= false then
            slot.pulse:Stop()
            slot:Hide()
        end
        slot.inRange = inRange
    end
end

function Ring:RefreshTarget()
    if not self.frame then return end
    for _, slot in ipairs(self.slots) do
        slot.pulse:Stop()
        slot:Hide()
        slot.inRange = nil
    end
    local watch = self.count > 0 and not MW.db.rangeDisabled and MW:Read(UnitExists, "target") == true
    self.frame:SetShown(watch)
    if watch then self:Update(true) end
end

function Ring:RefreshCooldowns()
    if self.frame and self.frame:IsShown() then self:Update(true) end
end

function Ring:Command(input)
    local option, first, second = input:match("^(%S*)%s*(%S*)%s*(%S*)$")
    local saved = MW.db.ring
    if option == "" then
        MW.db.rangeDisabled = not MW.db.rangeDisabled
        self:RefreshTarget()
        MW:Print(MW.db.rangeDisabled and "Spell ring hidden." or "Spell ring enabled.")
        return
    elseif option == "reset" and first == "" then
        MW.db.ring = {}
    elseif option == "offset" then
        local x, y = layoutValue("x", tonumber(first)), layoutValue("y", tonumber(second))
        if not x or not y then return end
        saved.x, saved.y = x, y
    elseif (option == "alpha" or option == "size" or option == "radius") and second == "" then
        local value = layoutValue(option, tonumber(first))
        if not value then return end
        saved[option] = value
    else
        return
    end
    self:Layout()
    self:RefreshCooldowns()
    MW:Print("Spell ring layout saved.")
end
