-- ==============================
-- Inspired
-- ==============================
-- asPowerBar (https://www.curseforge.com/wow/addons/aspowerbar)

-- ==============================
-- 설정 및 테이블
-- ==============================
local dodo = _G.dodo
local RB = dodo.ResourceBar

-- ==============================
-- 캐싱
-- ==============================
local C_Timer = C_Timer
local CreateFrame = CreateFrame
local Enum = Enum
local GetRuneCooldown = GetRuneCooldown
local GetTime = GetTime
local ipairs = ipairs
local table = table
local UnitAffectingCombat = UnitAffectingCombat

-- ==============================
-- 기능 1: 로컬 상태 및 설정
-- ==============================
local runeTicker = nil
local in_combat = false

-- 죽음의 기사 룬 정렬 캐싱
local runeDataCache = {}
for i = 1, 6 do
    runeDataCache[i] = {
        runeIndex = i,
        startTime = 0,
        duration = 0,
        isReady = false,
        remaining = 0
    }
end
local runeSortOrder = { 1, 2, 3, 4, 5, 6 }

-- ==============================
-- 기능 2: 상태 업데이트
-- ==============================
local function compare_rune_order(a, b)
    local runeA = runeDataCache[a]
    local runeB = runeDataCache[b]
    if runeA.isReady and not runeB.isReady then
        return true
    elseif not runeA.isReady and runeB.isReady then
        return false
    end
    return runeA.remaining < runeB.remaining
end

local function collect_and_sort_rune_data()
    local now = GetTime()
    local hasRecharging = false

    for i = 1, 6 do
        local startTime, duration, runeIsReady = GetRuneCooldown(i)
        local remaining = 0

        if not runeIsReady and startTime and duration and duration > 0 then
            remaining = (startTime + duration) - now
            if remaining < 0 then remaining = 0 end
            hasRecharging = true
        end

        local entry = runeDataCache[i]
        entry.runeIndex = i
        entry.startTime = startTime
        entry.duration = duration
        entry.isReady = runeIsReady
        entry.remaining = remaining
    end

    for i = 1, 6 do
        runeSortOrder[i] = i
    end

    table.sort(runeSortOrder, compare_rune_order)

    return hasRecharging
end

local function get_update_interval()
    return in_combat and 0.1 or 0.5
end

local function rune_tick()
    local bar2Frame = RB.bar2Frame
    if bar2Frame and bar2Frame.buffConfig and bar2Frame.buffConfig.barMode == "rune" then
        local mode = RB.Modes["rune"]
        if mode then mode:Update(bar2Frame) end
    end
end

local function get_bar2_size()
    local db = dodoDB
    local width = (db and db.resourceBarWidth) or RB.barConfigs[1].width or 266
    local height2 = (db and db.resourceBarHeight2) or dodo.COMBAT_DEFAULTS.resourceBarHeight2 or 7
    return width, height2
end

-- ==============================
-- 기능 3: UI 및 이벤트 핸들러 등록
-- ==============================
local Mode = {}

function Mode:OnEnable(bar2Frame)
    in_combat = UnitAffectingCombat("player")
    bar2Frame:RegisterEvent("RUNE_POWER_UPDATE")
    bar2Frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    bar2Frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    bar2Frame:UnregisterEvent("UNIT_POWER_UPDATE")
    bar2Frame:UnregisterEvent("UNIT_AURA")
    self:Update(bar2Frame)
end

function Mode:OnDisable(bar2Frame)
    if runeTicker then
        runeTicker:Cancel()
        runeTicker = nil
    end
    bar2Frame:UnregisterEvent("PLAYER_REGEN_DISABLED")
    bar2Frame:UnregisterEvent("PLAYER_REGEN_ENABLED")
    if bar2Frame.runebars then
        for _, rb in ipairs(bar2Frame.runebars) do
            rb:Hide()
        end
    end
end

function Mode:Update(bar2Frame)
    local width, height2 = get_bar2_size()
    local sizeChanged = (bar2Frame._lastRBWidth ~= width or bar2Frame._lastRBHeight ~= height2)
    if sizeChanged then
        bar2Frame:SetSize(width, height2)
        bar2Frame._lastRBWidth = width
        bar2Frame._lastRBHeight = height2
    end

    local barWidth = width - 2
    local runeWidth = barWidth / 6

    if not bar2Frame.runebars then
        bar2Frame.runebars = {}
        for i = 1, 6 do
            local rb = CreateFrame("StatusBar", nil, bar2Frame, "ResourceBar2Template")
            rb:SetSize(runeWidth, height2)
            rb:SetPoint("LEFT", bar2Frame, "LEFT", (i - 1) * runeWidth, 0)
            bar2Frame.runebars[i] = rb
        end
    elseif sizeChanged then
        for i = 1, 6 do
            local rb = bar2Frame.runebars[i]
            rb:SetSize(runeWidth, height2)
            rb:SetPoint("LEFT", bar2Frame, "LEFT", (i - 1) * runeWidth, 0)
        end
    end
    if bar2Frame.countStack then bar2Frame.countStack:Hide() end
    if bar2Frame.countDuration then bar2Frame.countDuration:Hide() end
    bar2Frame:SetStatusBarColor(0, 0, 0, 0)

    local hasRecharging = collect_and_sort_rune_data()
    local c = (bar2Frame.buffConfig and bar2Frame.buffConfig.color) or RB.cachedSpecColor
    local now = GetTime()

    for i = 1, 6 do
        local runeIndex = runeSortOrder[i]
        local rune = runeDataCache[runeIndex]
        local rb = bar2Frame.runebars[i]
        rb:Show()

        if rune.isReady then
            rb:SetMinMaxValues(0, 1)
            rb:SetStatusBarColor(c.r, c.g, c.b)
            rb:SetValue(1)
        elseif rune.startTime and rune.duration and rune.duration > 0 then
            rb:SetMinMaxValues(0, rune.duration)
            rb:SetStatusBarColor(1, 1, 1)

            local elapsed = now - rune.startTime
            local progress = elapsed
            if progress < 0 then progress = 0 end
            if progress > rune.duration then progress = rune.duration end
            rb:SetValue(progress, Enum.StatusBarInterpolation.Immediate)
        else
            rb:SetMinMaxValues(0, 1)
            rb:SetStatusBarColor(c.r, c.g, c.b)
            rb:SetValue(0)
        end
    end

    if hasRecharging then
        if not runeTicker then
            runeTicker = C_Timer.NewTicker(get_update_interval(), rune_tick)
        end
    else
        if runeTicker then
            runeTicker:Cancel()
            runeTicker = nil
        end
    end
end

function Mode:OnEvent(bar2Frame, event, ...)
    if event == "RUNE_POWER_UPDATE" then
        self:Update(bar2Frame)
    elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
        -- 갱신 주기 변경 (전투 0.1초 / 비전투 0.5초): Update에서 티커 재생성
        in_combat = event == "PLAYER_REGEN_DISABLED"
        if runeTicker then runeTicker:Cancel(); runeTicker = nil end
        self:Update(bar2Frame)
    end
end

RB:RegisterMode("rune", Mode)
