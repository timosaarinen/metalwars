local _, MW = ...
local Quest = {}
MW.QuestBox = Quest

-- A small translucent, draggable box with the active quest. It can replace Blizzard's objective tracker.
local WIDTH = 230

local function questID(value)
    if MW:IsPlain(value) and type(value) == "number" and value > 0 then
        local index = MW:Read(C_QuestLog.GetLogIndexForQuestID, value)
        if index ~= nil then return value end
    end
end

-- The super-tracked quest, else the last one that progressed, else the first watched, else the first in the log.
function Quest:ActiveQuest()
    local log = C_QuestLog
    if not log then return end
    local id = C_SuperTrack and questID(MW:Read(C_SuperTrack.GetSuperTrackedQuestID))
    if id then return id end
    id = questID(self.lastProgress)
    if id then return id end
    local watched = MW:Read(log.GetNumQuestWatches)
    if type(watched) == "number" and watched > 0 then
        id = questID(MW:Read(log.GetQuestIDForQuestWatchIndex, 1))
        if id then return id end
    end
    local entries = MW:Read(log.GetNumQuestLogEntries)
    if type(entries) ~= "number" then return end
    for i = 1, entries do
        local info = MW:Read(log.GetInfo, i)
        if type(info) == "table" and MW:IsPlain(info.isHeader) and info.isHeader == false
            and MW:IsPlain(info.isHidden) and not info.isHidden then
            id = questID(info.questID)
            if id then return id end
        end
    end
end

local function objectiveLines(id)
    local log = C_QuestLog
    if MW:Read(log.IsFailed, id) == true then return { "|cffff5050Failed|r" } end
    if MW:Read(log.ReadyForTurnIn, id) == true or MW:Read(log.IsComplete, id) == true then
        return { "|cff60ff60Ready to turn in|r" }
    end
    local lines = {}
    local objectives = MW:Read(log.GetQuestObjectives, id)
    if type(objectives) == "table" then
        for _, objective in ipairs(objectives) do
            local text = type(objective) == "table" and objective.text
            if MW:IsPlain(text) and type(text) == "string" and text ~= "" then
                local done = MW:IsPlain(objective.finished) and objective.finished == true
                lines[#lines + 1] = (done and "|cff8a8a8a" or "|cffe8e8e8") .. "- " .. text:gsub("|", "||") .. "|r"
            end
        end
    end
    return lines
end

function Quest:Refresh()
    local f = self.frame
    if not f then return end
    local id = MW.db.quest.shown and C_QuestLog and self:ActiveQuest()
    if not id then
        f:Hide()
        return
    end
    local title = MW:Read(C_QuestLog.GetTitleForQuestID, id)
    f.title:SetText(type(title) == "string" and title ~= "" and title or ("Quest " .. id))
    f.body:SetText(table.concat(objectiveLines(id), "\n"))
    f:SetHeight(18 + f.title:GetStringHeight() + f.body:GetStringHeight())
    f:Show()
end

function Quest:ResetPosition()
    local f = self.frame
    f:ClearAllPoints()
    f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -60, -240)
end

-- Blizzard's tracker holds secure quest-item buttons, so it is only hidden or restored out of combat.
function Quest:ApplyBlizzardTracker()
    local tracker = ObjectiveTrackerFrame
    if not tracker then return end
    if MW:IsInCombat() then
        self.trackerPending = true
        return
    end
    self.trackerPending = nil
    local hide = MW.db.quest.shown and MW.db.quest.hideBlizzard
    if hide then
        if tracker:IsShown() then tracker:Hide() end
    elseif self.hidTracker and not tracker:IsShown() then
        tracker:Show()
    end
    self.hidTracker = hide
    if not self.trackerHooked then
        self.trackerHooked = true
        -- Blizzard re-shows its tracker on quest updates and Edit Mode changes.
        tracker:HookScript("OnShow", function()
            if MW.db.quest.shown and MW.db.quest.hideBlizzard then self:ApplyBlizzardTracker() end
        end)
    end
end

function Quest:Init()
    if self.frame then return end
    if type(MW.db.quest) ~= "table" then MW.db.quest = {} end
    local db = MW.db.quest
    if type(db.shown) ~= "boolean" then db.shown = true end
    if type(db.hideBlizzard) ~= "boolean" then db.hideBlizzard = true end

    local f = CreateFrame("Frame", "MetalWarsQuestBox", UIParent, "BackdropTemplate")
    self.frame = f
    f:SetSize(WIDTH, 40)
    f:SetFrameStrata("LOW")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
    f:SetBackdropColor(0, 0, 0, 0.22)
    self:ResetPosition()
    if type(db.x) == "number" and type(db.y) == "number" then
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "CENTER", db.x, db.y)
    end
    f:SetScript("OnDragStart", function() f:StartMoving() end)
    f:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local x, y = f:GetCenter()
        local ux, uy = UIParent:GetCenter()
        db.x, db.y = x - ux, y - uy
    end)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 8, -6)
    title:SetWidth(WIDTH - 16)
    title:SetJustifyH("LEFT")
    local body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    body:SetWidth(WIDTH - 16)
    body:SetJustifyH("LEFT")
    f.title, f.body = title, body
    f:Hide()

    for _, event in ipairs({
        "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED", "SUPER_TRACKING_CHANGED", "QUEST_WATCH_UPDATE",
        "QUEST_ACCEPTED", "QUEST_REMOVED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
    }) do
        f:RegisterEvent(event)
    end
    f:SetScript("OnEvent", function(_, event, id)
        if (event == "QUEST_WATCH_UPDATE" or event == "QUEST_ACCEPTED") and MW:IsPlain(id) then
            self.lastProgress = id
        end
        if event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then
            if self.trackerPending or event == "PLAYER_ENTERING_WORLD" then self:ApplyBlizzardTracker() end
        end
        self:Refresh()
    end)
    self:ApplyBlizzardTracker()
    self:Refresh()
end

function Quest:Command(args)
    local db = MW.db.quest
    if args == "blizzard" then
        db.hideBlizzard = not db.hideBlizzard
        MW:Print("Blizzard quest tracker " .. (db.hideBlizzard and "hidden while the quest box is on." or "shown."))
    elseif args == "reset" then
        db.x, db.y = nil, nil
        self:ResetPosition()
        MW:Print("Quest box position reset.")
    else
        db.shown = not db.shown
        MW:Print("Quest box " .. (db.shown and "on." or "off; Blizzard's tracker is back."))
    end
    self:ApplyBlizzardTracker()
    self:Refresh()
end
