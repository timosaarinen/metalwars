local _, MW = ...

-- Paladin indicators: blinking SEAL and AURA warnings, the seal timer and the current aura letter.
-- Include the cast and buff variants of Forever's low-level Seal of Fury.
local sealIDs = {
    [20154] = true, [21084] = true, [21082] = true,
    [1311647] = true, [1311649] = true, [1311654] = true, [1311656] = true,
    [20375] = true, [20164] = true, [20165] = true, [20166] = true,
}
-- First ranks of Devotion, Retribution, Concentration, Shadow, Frost and Fire Resistance, and Sanctity Aura.
-- The order is each aura's clock position on the inner circle, clockwise from twelve o'clock.
local auraOrder = { 465, 7294, 19746, 19876, 19888, 19891, 20218 }
local auraLetters = { "D", "R", "C", "Sh", "Fr", "Fi", "Sa" }
local auraIDs = {}
for _, id in ipairs(auraOrder) do auraIDs[id] = true end
local AURA_CIRCLE_RADIUS = 52
-- Used for a seal cast in combat until its real duration has been read from the aura out of combat.
local DEFAULT_SEAL_DURATION = 30

-- Names find every learned rank; absence is proven only for ranks we can name.
local function familySpells(staticIDs)
    local names, ids, nameOf = {}, {}, {}
    for id in pairs(staticIDs) do
        ids[id] = true
        local name = C_Spell and MW:Read(C_Spell.GetSpellName, id)
        if type(name) == "string" and name ~= "" then
            names[name] = true
            nameOf[id] = name
        end
    end
    local spells = { names = names, ids = ids, nameOf = nameOf, learned = 0, complete = false }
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
                    nameOf[id] = name
                    spells.learned = spells.learned + 1
                end
            end
        end
    end
    spells.complete = true
    return spells
end

local function auraTimeLeft(aura, now)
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

local function auraFacts(aura)
    local duration, id = aura.duration, aura.spellId
    if not MW:IsPlain(duration) or type(duration) ~= "number" or duration <= 0 or duration > 3600 then duration = nil end
    if not MW:IsPlain(id) or type(id) ~= "number" then id = nil end
    return duration, id
end

-- Query each spell of a family directly: an unrelated restricted buff says nothing about it.
-- A public nil from these lookups proves absence only for an aura the client reports as public.
-- Returns false for none, a table {remaining, name, duration, id} when found, or nil plus a reason.
local function readFamily(spells)
    local auras, secrets = C_UnitAuras, C_Secrets
    if not auras or not auras.GetPlayerAuraBySpellID then return nil, "aura API unavailable" end
    if not secrets or not secrets.ShouldSpellAuraBeSecret then return nil, "aura secrecy API unavailable" end
    local now = GetTime()
    local restricted, best
    local function inspect(key, ok, aura)
        if not ok then
            restricted = restricted or ("lookup failed: " .. key)
        elseif not MW:IsPlain(aura) or (aura ~= nil and type(aura) ~= "table") then
            restricted = restricted or ("lookup restricted: " .. key)
        elseif aura then
            local timed, left = pcall(auraTimeLeft, aura, now)
            left = timed and type(left) == "number" and left or nil
            -- Overlapping seals can leave the outgoing aura active beside the fresh one.
            if not best or (left and (not best.remaining or left > best.remaining)) then
                local known, duration, id = pcall(auraFacts, aura)
                best = {
                    remaining = left,
                    name = type(key) == "string" and key or spells.nameOf[key],
                    duration = known and duration or nil,
                    id = type(key) == "number" and key or (known and id or nil),
                }
            end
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
    if best then return best end
    if restricted then return nil, "auras restricted by the client (" .. restricted .. ")" end
    if not spells.complete then return nil, "spell names or spellbook unavailable" end
    return false
end

local function flag(fn, ...)
    local value = MW:Read(fn, ...)
    if value == nil then return "?" end
    return tostring(value)
end

local function castMayHide(spells)
    local secrets = C_Secrets
    if not secrets or not secrets.ShouldUnitSpellCastBeSecret then return true end
    for id in pairs(spells.ids) do
        if MW:Read(secrets.ShouldUnitSpellCastBeSecret, "player", id) ~= false then return true end
    end
    return false
end

local function blinkingLabel(parent, x, y)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(240, 80)
    holder:SetPoint("CENTER", parent, "CENTER", x, y)
    local label = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    label:SetPoint("CENTER")
    local blink = holder:CreateAnimationGroup()
    blink:SetLooping("BOUNCE")
    local fade = blink:CreateAnimation("Alpha")
    fade:SetDuration(0.45)
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.2)
    label.blink, label.fontFile = blink, label:GetFont()
    return label
end

-- Render at the real size: SetTextHeight only stretches the base glyphs.
local function setLabelSize(label, size)
    if size == label.fontSize then return end
    label.fontSize = size
    if type(label.fontFile) == "string" and label:SetFont(label.fontFile, size, "THICKOUTLINE") then return end
    label:SetTextHeight(size)
end

local colors = { warning = {1, 0.15, 0.15}, timer = {1, 1, 1}, unknown = {0.6, 0.6, 0.6} }

-- Class can be unreadable at ADDON_LOADED, so Core calls this again on PLAYER_ENTERING_WORLD.
function MW:InitPaladinIndicators()
    if self.class ~= "PALADIN" or self.paladinFrame then return end
    if type(self.db.sealDurations) ~= "table" then self.db.sealDurations = {} end
    local durations = self.db.sealDurations
    local frame = CreateFrame("Frame", nil, UIParent)
    self.paladinFrame = frame
    frame:SetSize(240, 160)
    frame:SetFrameStrata("HIGH")
    frame:EnableMouse(false)
    local sealLabel = blinkingLabel(frame, 0, 0)
    local auraLabel = blinkingLabel(frame, 0, 48)
    -- The current aura shows as a big translucent letter inside the spell ring, at its own clock position.
    local iconFrame = CreateFrame("Frame", nil, UIParent)
    iconFrame:SetSize(60, 48)
    iconFrame:SetFrameStrata("MEDIUM")
    iconFrame:EnableMouse(false)
    iconFrame:SetAlpha(0.55)
    local auraLetter = iconFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    auraLetter:SetPoint("CENTER")
    auraLetter:SetTextColor(1, 0.85, 0.3)
    auraLetter.fontFile = auraLetter:GetFont()
    setLabelSize(auraLetter, 40)
    iconFrame:Hide()
    frame.sealLabel, frame.auraLabel, frame.auraLetter, frame.iconFrame = sealLabel, auraLabel, auraLetter, iconFrame
    local function anchor()
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", UIParent, "TOP", 0, -UIParent:GetHeight() * 0.25)
    end
    local families, iconSlot
    local function placeIcon(name)
        local slot = 0
        for i, id in ipairs(auraOrder) do
            if name and families.aura.spells.nameOf[id] == name then slot = i end
        end
        auraLetter:SetText(auraLetters[slot] or "A")
        if slot == iconSlot then return end
        iconSlot = slot
        local x, y = 0, 0
        if slot > 0 then
            local angle = 2 * math.pi * (slot - 1) / #auraOrder
            x, y = math.sin(angle) * AURA_CIRCLE_RADIUS, math.cos(angle) * AURA_CIRCLE_RADIUS
        end
        -- Follow the spell ring's center, which /mw ring offset can move, even while the ring is hidden.
        local ring = MW.SpellRing and MW.SpellRing.frame
        iconFrame:ClearAllPoints()
        if ring then
            iconFrame:SetPoint("CENTER", ring, "CENTER", x, y)
        else
            iconFrame:SetPoint("CENTER", UIParent, "CENTER", x, y - 42)
        end
    end

    families = {
        seal = { spells = familySpells(sealIDs), static = sealIDs },
        aura = { spells = familySpells(auraIDs), static = auraIDs },
    }
    local scanned = GetTime()
    local function rescan()
        scanned = GetTime()
        for key, family in pairs(families) do
            local fresh = familySpells(family.static)
            -- Ranks change only at a trainer; a restricted rescan must not discard a complete list.
            if fresh.complete or not family.spells.complete then family.spells = fresh end
            local count = 0
            for _ in pairs(fresh.ids) do count = count + 1 end
            local summary = "spell scan " .. (fresh.complete and "complete" or "incomplete") .. ", " .. count ..
                " IDs, " .. fresh.learned .. " learned; using " .. (family.spells == fresh and "new" or "previous") .. " list"
            if summary ~= family.summary then
                family.summary = summary
                MW:Log(key, summary)
            end
        end
    end

    -- Models: aura reads set them out of combat; in combat our own casts and the clock advance them.
    -- Judgement does not consume a seal in Forever. A dispel or cancelled aura in combat is seen after combat.
    local seal, aura = { known = false }, { known = false }
    local function forget(model, key, reason)
        if model.known then MW:Log(key, "state unknown: " .. reason) end
        model.known, model.expires, model.id, model.name = false, nil, nil, nil
    end
    local function learn(name, duration)
        if name and duration and durations[name] ~= duration then
            durations[name] = duration
            MW:Log("seal", "learned duration " .. name .. " = " .. duration .. "s")
        end
    end
    local function sealCast(id)
        local name = families.seal.spells.nameOf[id]
        local learned = name and durations[name]
        local valid = type(learned) == "number" and learned > 0 and learned <= 3600
        seal.known, seal.expires = true, GetTime() + (valid and learned or DEFAULT_SEAL_DURATION)
        MW:Log("seal", "cast " .. tostring(name or id) .. "; estimate " ..
            (valid and learned .. "s learned" or DEFAULT_SEAL_DURATION .. "s default"))
    end
    local function setAura(id, name)
        aura.known, aura.id, aura.name = true, id, name
    end

    local function read(family, model, key, now)
        if MW:IsInCombat() then return "combat estimate" end
        local found, reason = readFamily(family.spells)
        if found == false then
            model.known, model.expires, model.id, model.name = true, nil, nil, nil
            return "aura read"
        elseif found then
            if key == "seal" then
                learn(found.name, found.duration)
                if not found.remaining then
                    model.known, model.expires = false, nil
                    return "active; expiration unavailable or restricted"
                end
                model.known, model.expires = true, now + found.remaining
            elseif not model.known or model.id ~= found.id or model.name ~= found.name then
                setAura(found.id, found.name)
            end
            return "aura read"
        end
        return "estimate; " .. reason
    end

    -- Never read aura data in combat; it is restricted there.
    local function sealState(now)
        local source = read(families.seal, seal, "seal", now)
        if not seal.known then return "seal state unknown [" .. source .. "]", "?", 20, "unknown" end
        local left = seal.expires and seal.expires - now
        if not left or left <= 0 then
            -- The timer always shows; the warning needs an attackable target.
            if MW:Read(UnitCanAttack, "player", "target") ~= true then
                return "no seal; no attackable target [" .. source .. "]"
            end
            if MW:IsDead() then return "no seal; dead or state unavailable [" .. source .. "]" end
            return "no seal; warning shown [" .. source .. "]", "SEAL", 32, "warning"
        end
        if left >= 5 then
            return "seal timer shown [" .. source .. "]", string.format("%d", math.ceil(left)), 20, "timer"
        end
        return "seal countdown shown [" .. source .. "]", string.format("%.1f", left),
            math.floor(32 + (5 - left) * 6.4), "timer"
    end
    local function auraState(now)
        local source = read(families.aura, aura, "aura", now)
        if not aura.known then return "aura state unknown [" .. source .. "]" end
        if aura.id or aura.name then return "aura " .. tostring(aura.name or aura.id) .. " active [" .. source .. "]" end
        if families.aura.spells.learned == 0 then return "no aura learned [" .. source .. "]" end
        if MW:IsDead() then return "no aura; dead or state unavailable [" .. source .. "]" end
        return "no aura; warning shown [" .. source .. "]", "AURA", 32, "warning"
    end

    local lastStatus = {}
    local function show(key, label, ok, status, display, height, kind)
        if not ok then
            -- Never leave stale text behind after a failed read.
            status, display = "error: " .. tostring(status), nil
        end
        MW[key .. "Status"] = status
        if status ~= lastStatus[key] then
            lastStatus[key] = status
            MW:Log(key, status .. " (combat " .. flag(InCombatLockdown) .. ", auras secret " ..
                flag(C_Secrets and C_Secrets.ShouldAurasBeSecret) .. ")")
        end
        if height then setLabelSize(label, height) end
        local color = colors[kind] or colors.timer
        label:SetTextColor(color[1], color[2], color[3])
        label:SetText(display or "")
        if kind == "warning" then
            if not label.blink:IsPlaying() then label.blink:Play() end
        elseif label.blink:IsPlaying() then
            label.blink:Stop()
        end
    end
    local function refresh()
        -- Everything that can fail runs protected, so a failure clears the display instead of freezing it.
        local clock, now = pcall(GetTime)
        if not clock then now = nil end
        if now and (not families.seal.spells.complete or not families.aura.spells.complete) and now - scanned >= 1 then
            pcall(rescan)
        end
        show("seal", sealLabel, pcall(sealState, now))
        show("aura", auraLabel, pcall(auraState, now))
        if aura.known and (aura.name or aura.id) then
            placeIcon(aura.name)
            iconFrame:Show()
        else
            iconFrame:Hide()
        end
    end

    local function playerCast(spellID)
        -- Every player cast is logged so combat estimates can be checked afterwards.
        if MW:IsPlain(spellID) then
            local name = families.seal.spells.nameOf[spellID] or families.aura.spells.nameOf[spellID]
                or (C_Spell and MW:Read(C_Spell.GetSpellName, spellID))
            MW:Log("cast", tostring(spellID) .. " " .. tostring(name or "?") .. " (combat " .. flag(InCombatLockdown) .. ")")
            if families.seal.spells.nameOf[spellID] then sealCast(spellID) end
            if families.aura.spells.nameOf[spellID] then
                setAura(spellID, families.aura.spells.nameOf[spellID])
                MW:Log("aura", "cast " .. tostring(aura.name))
            end
            return
        end
        local hideSeal, hideAura = castMayHide(families.seal.spells), castMayHide(families.aura.spells)
        MW:Log("cast", "restricted spell ID (combat " .. flag(InCombatLockdown) .. "); hidden seal " ..
            tostring(hideSeal) .. ", hidden aura " .. tostring(hideAura))
        if hideSeal then forget(seal, "seal", "restricted cast might have been a seal") end
        if hideAura then forget(aura, "aura", "restricted cast might have been an aura") end
    end

    for _, event in ipairs({
        "PLAYER_TARGET_CHANGED", "UNIT_AURA", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED",
        "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED", "PLAYER_DEAD",
    }) do
        frame:RegisterEvent(event)
    end
    frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    frame:SetScript("OnEvent", function(_, event, unit, _, spellID)
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            playerCast(spellID)
        elseif event == "PLAYER_DEAD" then
            -- Seals end on death; whether an aura survives is read again after resurrection.
            seal.known, seal.expires = true, nil
            forget(aura, "aura", "player died")
            MW:Log("seal", "player died; seal cleared")
        elseif event == "UNIT_AURA" and (not MW:IsPlain(unit) or unit ~= "player") then
            return
        end
        if event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
            anchor()
        end
        if event == "SPELLS_CHANGED" or event == "PLAYER_ENTERING_WORLD" then rescan() end
        refresh()
    end)
    -- A timer keeps state current even when no event arrives (restricted UNIT_AURA payloads are dropped).
    if C_Timer and C_Timer.NewTicker then
        self.paladinTicker = C_Timer.NewTicker(0.1, refresh)
    else
        MW:Log("seal", "C_Timer.NewTicker unavailable; refreshing on events only")
    end
    anchor()
    refresh()
end
