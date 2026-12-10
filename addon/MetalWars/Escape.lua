local _, MW = ...
local Prompt = {}
MW.EscapePrompt = Prompt

local mechanics = {
    CHARM = "CHARM", POSSESS = "CHARM", SLEEP = "SLEEP",
    FEAR = "FEAR", FEAR_MECHANIC = "FEAR", HORROR = "HORROR",
    STUN = "STUN", STUN_MECHANIC = "STUN", ROOT = "ROOT", SNARE = "SNARE",
    CONFUSE = "CONFUSE", DISORIENT = "CONFUSE", INCAPACITATE = "CONFUSE",
    POLYMORPH = "POLYMORPH", SAP = "CONFUSE",
}

-- Forever can report several distinct spell mechanics under the same LoC type.
local bySpell = {}
for mechanic, ids in pairs({
    SLEEP = { 700, 1090, 2637, 18657, 18658, 15822, 24360, 24335, 26180, 1215753 },
    CHARM = { 6358, 13181, 26740 },
    HORROR = { 6789, 17925, 17926 },
    POLYMORPH = { 118, 12824, 12825, 12826, 28271, 28272 },
    CONFUSE = { 6770, 2070, 11297, 2094, 447563 },
    TURN = { 2878, 5627, 10326 },
    ROOT = { 27868 },
}) do
    for _, id in ipairs(ids) do bySpell[id] = mechanic end
end
local poison = { [2094] = true, [447563] = true, [24335] = true, [26180] = true, [1215753] = true }
local racials = {
    { id = 7744, removes = { CHARM = true, FEAR = true, SLEEP = true } },
    { id = 1259718, removes = { STUN = true } },
    { id = 20589, removes = { ROOT = true, SNARE = true } },
    { id = 20594, removes = {}, dispel = true },
}
local trinkets = {
    [438273] = true, [443630] = true, [474386] = true,
    [5579] = { ROOT = true, SNARE = true, STUN = true },
    [23273] = { CHARM = true, FEAR = true, POLYMORPH = true },
    [23274] = { FEAR = true, POLYMORPH = true, SNARE = true },
    [23276] = { FEAR = true, POLYMORPH = true, STUN = true },
    [23277] = { CHARM = true, FEAR = true, STUN = true },
}
local trinketSlots = { 13, 14 }
local actionBars = {
    "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
    "MultiBarLeftButton", "MultiBarRightButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button",
}

local function matchesAction(button, kind, id, slot)
    if not MW:IsPlain(button.action) or type(button.action) ~= "number" then return false end
    local ok, actionType, actionID = pcall(GetActionInfo, button.action)
    if not ok or not MW:IsPlain(actionType) or not MW:IsPlain(actionID) then return false end
    if actionType == kind and actionID == id then return true end
    if actionType == "macro" and slot then
        local body = MW:Read(GetMacroBody, actionID)
        if type(body) == "string" then
            body = body:gsub("^%s*#showtooltip[^\r\n]*[\r\n]+", "")
            return tonumber(body:match("^%s*/use[ \t]+(%d+)%s*$")) == slot
        end
    end
    return false
end

local function actionHotkey(kind, id, slot)
    if not GetActionInfo or not GetBindingKey or not GetBindingText then return "" end
    for _, prefix in ipairs(actionBars) do
        for i = 1, 12 do
            local name = prefix .. i
            local button = _G[name]
            if button and button:IsVisible() and matchesAction(button, kind, id, slot) then
                -- Match the binding lookup used by Blizzard's action buttons.
                local key = button.bindingAction and MW:Read(GetBindingKey, button.bindingAction)
                key = key or MW:Read(GetBindingKey, "CLICK " .. name .. ":LeftButton")
                if key then
                    local text = MW:Read(GetBindingText, key, 1)
                    if text and text ~= "" then return text end
                end
            end
        end
    end
    return ""
end

local function racialReady(id)
    local info = MW:Read(C_Spell.GetSpellCooldown, id)
    if type(info) == "table" then
        local enabled, active = info.isEnabled, info.isActive
        if MW:IsPlain(enabled) then
            if enabled == false then return false end
            if enabled == true and MW:IsPlain(active) and active == false then return true end
        end
    end
    local duration = MW:Read(C_Spell.GetSpellCooldownDuration, id, true)
    if duration then
        -- Only a public false confirms readiness. A missing duration is ambiguous.
        local active = MW:Read(function() return duration:IsActive() end)
        return active == false
    end
    return false
end

local function trinketReady(itemID)
    if C_Item.GetItemCooldown then
        local ok, start, duration, enabled = pcall(C_Item.GetItemCooldown, itemID)
        if ok and MW:IsPlain(start) and MW:IsPlain(duration) and MW:IsPlain(enabled)
            and type(start) == "number" and type(duration) == "number" and type(enabled) == "boolean" then
            return duration == 0 and enabled
        end
    end
    local info = MW:Read(C_Spell and C_Spell.GetItemCooldown, itemID)
    if type(info) ~= "table" then return false end
    local active, enabled = info.isActive, info.isEnabled
    return MW:IsPlain(active) and MW:IsPlain(enabled) and active == false and enabled == true
end

local function itemSpell(itemID)
    if not C_Item.GetItemSpell then return nil end
    local ok, _, id = pcall(C_Item.GetItemSpell, itemID)
    if ok and MW:IsPlain(id) then return id end
end

local function removableDebuff(data, id)
    if poison[id] then return true end
    local instanceID = data.auraInstanceID
    if not (C_UnitAuras and MW:IsPlain(instanceID) and type(instanceID) == "number") then return false end
    local aura = MW:Read(C_UnitAuras.GetAuraDataByAuraInstanceID, "player", instanceID)
    if type(aura) ~= "table" or not MW:IsPlain(aura.dispelName) then return false end
    return aura.dispelName == "Poison" or aura.dispelName == "Disease"
end

local function coversEffect(removes, effects)
    if removes == true then return true end
    for effect in pairs(removes) do
        if effects[effect] then return true end
    end
    return false
end

local function choose(getData, count)
    local book, spell = C_SpellBook, C_Spell
    local racial
    for _, candidate in ipairs(racials) do
        if spell and book and MW:Read(book.IsSpellKnown, candidate.id) == true then
            racial = candidate
            break
        end
    end
    local effects = {}
    for i = 1, count do
        local data = MW:Read(getData, i)
        if type(data) == "table" and MW:IsPlain(data.locType) and mechanics[data.locType] then
            local remaining = data.timeRemaining
            if not MW:IsPlain(remaining) or type(remaining) ~= "number" or remaining > 0 then
                local id = MW:IsPlain(data.spellID) and data.spellID or nil
                local mechanic = bySpell[id] or mechanics[data.locType]
                if racial and (racial.removes[mechanic] or (racial.dispel and removableDebuff(data, id)))
                    and racialReady(racial.id) then
                    local icon = MW:Read(spell.GetSpellTexture, racial.id)
                    if icon then return icon, "spell", racial.id end
                end
                effects[mechanic] = true
            end
        end
    end
    if not C_Item or not next(effects) then return end
    effects.FEAR = effects.FEAR or effects.HORROR or effects.TURN
    for _, slot in ipairs(trinketSlots) do
        local itemID = MW:Read(GetInventoryItemID, "player", slot)
        local removes = itemID and trinkets[itemSpell(itemID)]
        if removes and coversEffect(removes, effects) and trinketReady(itemID) then
            local icon = MW:Read(C_Item.GetItemIconByID, itemID)
            if icon then return icon, "item", itemID, slot end
        end
    end
end

function Prompt:Refresh()
    local api = C_LossOfControl
    local count
    local enabled = not MW.db.escapeDisabled and not MW:IsDead()
    if enabled and api then
        count = MW:Read(api.GetActiveLossOfControlDataCount)
    end
    self.watching = type(count) == "number" and count > 0
    if not enabled or self.watching or (self.preview and MW:IsInCombat()) then
        self.preview = nil
    end
    local icon, kind, id, slot
    if self.watching then
        icon, kind, id, slot = choose(api.GetActiveLossOfControlData, count)
    elseif self.preview then
        icon, kind, id, slot = choose(self.preview.getData, 1)
    end
    if icon and icon ~= self.icon then
        self.texture:SetTexture(icon)
        self.pulse:Stop()
        self.pulse:Play()
    end
    self.hotkey:SetText(icon and actionHotkey(kind, id, slot) or "")
    self.icon = icon
    self.frame:SetShown(not not icon)
end

function Prompt:Command(input)
    if input == "" then
        MW.db.escapeDisabled = not MW.db.escapeDisabled
        self:Refresh()
        MW:Print(MW.db.escapeDisabled and "Escape prompt hidden." or "Escape prompt enabled.")
        return
    end
    local effect = input == "test" and "fear" or input:match("^test%s+(%a+)$")
    if effect ~= "fear" and effect ~= "stun" then
        MW:Print("Usage /mw escape test [fear|stun]")
        return
    end
    if MW.db.escapeDisabled or MW:IsDead() or MW:IsInCombat() then
        MW:Print("Enable the escape prompt and be alive and out of combat to test it.")
        return
    end
    local data = {locType = effect:upper()}
    self.preview = {remaining = 3, getData = function() return data end}
    self:Refresh()
    if not self.preview then
        MW:Print("The live escape prompt takes priority during crowd control.")
    elseif not self.icon then
        self.preview = nil
        MW:Print("No ready escape for the test " .. effect .. ".")
    else
        MW:Print("Previewing the escape prompt for " .. effect .. ".")
    end
end

function Prompt:Init()
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(80, 80)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 140)
    frame:SetFrameStrata("HIGH")
    frame:EnableMouse(false)
    local texture = frame:CreateTexture(nil, "ARTWORK")
    texture:SetAllPoints()
    texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local hotkey = frame:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    hotkey:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)
    local pulse = frame:CreateAnimationGroup()
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetDuration(0.24)
    fade:SetFromAlpha(0.5)
    fade:SetToAlpha(1)
    self.frame, self.texture, self.pulse, self.hotkey = frame, texture, pulse, hotkey
    frame:Hide()

    local events = CreateFrame("Frame")
    for _, event in ipairs({
        "LOSS_OF_CONTROL_ADDED", "LOSS_OF_CONTROL_UPDATE", "PLAYER_ENTERING_WORLD",
        "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "SPELLS_CHANGED",
        "SPELL_UPDATE_COOLDOWN", "BAG_UPDATE_COOLDOWN", "PLAYER_EQUIPMENT_CHANGED",
        "ITEM_DATA_LOAD_RESULT", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
        "UPDATE_BINDINGS", "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_MACROS",
    }) do
        events:RegisterEvent(event)
    end
    events:SetScript("OnEvent", function(_, event, unit)
        if (event == "LOSS_OF_CONTROL_ADDED" or event == "LOSS_OF_CONTROL_UPDATE")
            and (not MW:IsPlain(unit) or unit ~= "player") then return end
        if event == "PLAYER_ENTERING_WORLD" then self.preview = nil end
        if C_Item and C_Item.RequestLoadItemDataByID
            and (event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_EQUIPMENT_CHANGED") then
            for _, slot in ipairs(trinketSlots) do
                local itemID = MW:Read(GetInventoryItemID, "player", slot)
                if itemID and not itemSpell(itemID) then pcall(C_Item.RequestLoadItemDataByID, itemID) end
            end
        end
        self:Refresh()
    end)
    local elapsed = 0
    events:SetScript("OnUpdate", function(_, delta)
        if self.preview then
            self.preview.remaining = self.preview.remaining - delta
            if self.preview.remaining <= 0 then
                self.preview = nil
                self:Refresh()
            end
        end
        if not self.watching and not self.preview then return end
        elapsed = elapsed + delta
        if elapsed < 0.15 then return end
        elapsed = 0
        self:Refresh()
    end)
    self:Refresh()
end

-- Include the cast and buff variants of Forever's low-level Seal of Fury.
local sealIDs = {
    [20154] = true, [21084] = true, [21082] = true,
    [1311647] = true, [1311649] = true, [1311654] = true, [1311656] = true,
    [20375] = true, [20164] = true, [20165] = true, [20166] = true,
}

-- Seal names find every learned rank; absence is proven only for ranks we can name.
local function sealSpells()
    local names, ids = {}, {}
    for id in pairs(sealIDs) do
        ids[id] = true
        local name = C_Spell and MW:Read(C_Spell.GetSpellName, id)
        if type(name) == "string" and name ~= "" then names[name] = true end
    end
    local spells = { names = names, ids = ids, complete = false }
    local book = C_SpellBook
    if not next(names) or not book or not Enum or not Enum.SpellBookSpellBank or not Enum.SpellBookItemType then
        return spells
    end
    local count = MW:Read(book.GetNumSpellBookSkillLines)
    if type(count) ~= "number" then return spells end
    local bank = Enum.SpellBookSpellBank.Player
    for i = 1, count do
        local line = MW:Read(book.GetSpellBookSkillLineInfo, i)
        local offset, size = type(line) == "table" and line.itemIndexOffset, type(line) == "table" and line.numSpellBookItems
        if not MW:IsPlain(offset) or not MW:IsPlain(size) or type(offset) ~= "number" or type(size) ~= "number" then
            return spells
        end
        for slot = offset + 1, offset + size do
            local ok, item = pcall(book.GetSpellBookItemInfo, slot, bank)
            if not ok or not MW:IsPlain(item) or (item ~= nil and type(item) ~= "table") then return spells end
            if item then
                local name, kind, id = item.name, item.itemType, item.spellID
                if not MW:IsPlain(name) or not MW:IsPlain(kind) or not MW:IsPlain(id) then return spells end
                if names[name] and kind == Enum.SpellBookItemType.Spell and type(id) == "number" then
                    ids[id] = true
                end
            end
        end
    end
    spells.complete = true
    return spells
end

local function sealTimeLeft(aura, now)
    local expiration = aura.expirationTime
    if MW:IsPlain(expiration) and type(expiration) == "number" and expiration > 0 then
        return expiration - now
    end
    local instanceID = aura.auraInstanceID
    if not MW:IsPlain(instanceID) or type(instanceID) ~= "number" then return end
    local duration = MW:Read(C_UnitAuras.GetAuraDuration, "player", instanceID)
    if duration then
        local remaining = MW:Read(function() return duration:GetRemainingDuration() end)
        if type(remaining) == "number" then return remaining end
    end
end

-- Query each seal directly: an unrelated restricted buff says nothing about seals.
-- A public nil from these lookups proves absence only for an aura the client reports as public.
local function readSeal(spells)
    local auras, secrets = C_UnitAuras, C_Secrets
    if not auras or not auras.GetPlayerAuraBySpellID then return nil, "aura API unavailable" end
    if not secrets or not secrets.ShouldSpellAuraBeSecret then return nil, "aura secrecy API unavailable" end
    local now = GetTime()
    local restricted, found, remaining
    local function inspect(key, ok, aura)
        if not ok then
            restricted = restricted or ("lookup failed: " .. key)
        elseif not MW:IsPlain(aura) or (aura ~= nil and type(aura) ~= "table") then
            restricted = restricted or ("lookup restricted: " .. key)
        elseif aura then
            found = true
            local timed, left = pcall(sealTimeLeft, aura, now)
            -- Overlapping seals can leave the outgoing aura active beside the fresh one.
            if timed and type(left) == "number" and (not remaining or left > remaining) then remaining = left end
        end
    end
    for id in pairs(spells.ids) do
        if MW:Read(secrets.ShouldSpellAuraBeSecret, id) == false then
            inspect(id, pcall(auras.GetPlayerAuraBySpellID, id))
        else
            restricted = restricted or ("aura secret: " .. id)
        end
    end
    if auras.GetAuraDataBySpellName then
        for name in pairs(spells.names) do
            inspect(name, pcall(auras.GetAuraDataBySpellName, "player", name, "HELPFUL"))
        end
    end
    if remaining then return remaining end
    if found then return nil, "seal active; expiration unavailable or restricted" end
    if restricted then return nil, "seal auras restricted by the client (" .. restricted .. ")" end
    if not spells.complete then return nil, "seal spell names or spellbook unavailable" end
    return false
end

local function flag(fn, ...)
    local value = MW:Read(fn, ...)
    if value == nil then return "?" end
    return tostring(value)
end

-- Class can be unreadable at ADDON_LOADED, so Core calls this again on PLAYER_ENTERING_WORLD.
function MW:InitSealIndicator()
    if self.class ~= "PALADIN" or self.sealFrame then return end
    local frame = CreateFrame("Frame", nil, UIParent)
    self.sealFrame = frame
    frame:SetSize(200, 80)
    frame:SetFrameStrata("HIGH")
    frame:EnableMouse(false)
    local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    frame.label = label
    label:SetPoint("CENTER")
    -- Render at the real size: SetTextHeight only stretches the base glyphs.
    local fontFile = label:GetFont()
    local fontSize
    local function setSize(size)
        if size == fontSize then return end
        fontSize = size
        if type(fontFile) == "string" and label:SetFont(fontFile, size, "THICKOUTLINE") then return end
        label:SetTextHeight(size)
    end
    local function anchor()
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", UIParent, "TOP", 0, -UIParent:GetHeight() * 0.25)
    end
    local spells, scanned = sealSpells(), GetTime()
    local function rescan()
        local fresh = sealSpells()
        scanned = GetTime()
        -- Ranks change only at a trainer; a restricted rescan must not discard a complete list.
        if fresh.complete or not spells.complete then spells = fresh end
        local count = 0
        for _ in pairs(fresh.ids) do count = count + 1 end
        MW:Log("seal", "spell scan " .. (fresh.complete and "complete" or "incomplete") .. ", " .. count ..
            " IDs; using " .. (spells == fresh and "new" or "previous") .. " list")
    end
    local function indicator()
        if not spells.complete and GetTime() - scanned >= 1 then rescan() end
        local left, reason = readSeal(spells)
        if left == nil then
            -- An active seal with a restricted expiration still shows that the indicator is alive.
            if reason:match("^seal active") then return reason, "?", 20, false end
            return reason
        end
        -- The timer always shows; the warning needs an attackable target.
        if left == false then
            if MW:Read(UnitCanAttack, "player", "target") ~= true then
                return "no seal; no attackable target or target state unavailable"
            end
            return "no seal; warning shown", "SEAL", 32, true
        end
        if left <= 0 then return "waiting for expired seal to clear" end
        if left >= 5 then return "seal timer shown", string.format("%d", math.ceil(left)), 20, false end
        return "seal countdown shown", string.format("%.1f", left), math.floor(32 + (5 - left) * 6.4), false
    end
    local lastStatus
    local function refresh()
        local ok, status, display, height, warning = pcall(indicator)
        if not ok then
            -- Never leave stale text behind after a failed read.
            status, display = "error: " .. tostring(status), nil
        end
        MW.sealStatus = status
        if status ~= lastStatus then
            lastStatus = status
            MW:Log("seal", status .. " (combat " .. flag(InCombatLockdown) .. ", auras secret " ..
                flag(C_Secrets and C_Secrets.ShouldAurasBeSecret) .. ")")
        end
        if height then setSize(height) end
        if warning then label:SetTextColor(1, 0.15, 0.15) else label:SetTextColor(1, 1, 1) end
        label:SetText(display or "")
    end
    for _, event in ipairs({
        "PLAYER_TARGET_CHANGED", "UNIT_AURA", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED",
        "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED",
    }) do
        frame:RegisterEvent(event)
    end
    frame:SetScript("OnEvent", function(_, event, unit)
        if event == "UNIT_AURA" and (not MW:IsPlain(unit) or unit ~= "player") then return end
        if event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
            anchor()
        end
        if event == "SPELLS_CHANGED" or event == "PLAYER_ENTERING_WORLD" then rescan() end
        refresh()
    end)
    -- A timer keeps state current even when no event arrives (restricted UNIT_AURA payloads are dropped).
    if C_Timer and C_Timer.NewTicker then
        self.sealTicker = C_Timer.NewTicker(0.1, refresh)
    else
        MW:Log("seal", "C_Timer.NewTicker unavailable; refreshing on events only")
    end
    anchor()
    refresh()
end
