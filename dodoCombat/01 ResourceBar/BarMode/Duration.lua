-- ==============================
-- Inspired
-- ==============================
-- ArcUI (https://www.curseforge.com/wow/addons/arc-ui)

-- ==============================
-- 설정 및 테이블
-- ==============================
local dodo = _G.dodo
local RB = dodo.ResourceBar

-- ==============================
-- 캐싱
-- ==============================
local C_Spell = C_Spell
local C_UnitAuras = C_UnitAuras
local Enum = Enum
local GetTime = GetTime
local ipairs = ipairs
local math_max = math.max
local pcall = pcall
local string_format = string.format

-- ==============================
-- 기능 2: 상태 업데이트
-- ==============================
local update_duration -- forward declaration

local function duration_tick()
    local bar2Frame = RB.bar2Frame
    if bar2Frame and bar2Frame.buffConfig and bar2Frame.buffConfig.barMode == "duration" then
        update_duration(bar2Frame)
    end
end

-- 10Hz 루프 티커 (dodo/Data/Tick.lua). 텍스트 갱신 + DurationObject를 못 받았을 때의 바 갱신
local durationTicker = dodo.LoopTicker(duration_tick, 1 / 10)

local function stop_ticker_and_hide(bar2Frame)
    if bar2Frame.countStack then bar2Frame.countStack:SetText("") end
    if bar2Frame.countDuration then bar2Frame.countDuration:SetText("0") end
    bar2Frame:SetValue(0, RB.smoothInterp)
    local tex = bar2Frame:GetStatusBarTexture()
    if tex then tex:SetAlpha(0) end
    durationTicker:Stop()
    bar2Frame._castTime = nil
    bar2Frame._knownDuration = nil
    bar2Frame._auraDuration = nil
end

-- 버프의 실제 남은 시간을 엔진이 직접 그림. 실패 시(전투 중 auraInstanceID가 secret 등) nil → 추정치 사용
local function apply_aura_duration(bar2Frame, item)
    local ok, dur = pcall(C_UnitAuras.GetAuraDuration, item.auraDataUnit, item.auraInstanceID)
    if ok and dur and pcall(bar2Frame.SetTimerDuration, bar2Frame, dur, RB.smoothInterp, Enum.StatusBarTimerDirection.RemainingTime) then
        bar2Frame._auraDuration = dur
        bar2Frame._cachedMax = nil -- 타이머가 바 범위를 바꾸므로 다음 SetMinMaxValues 강제
    else
        bar2Frame._auraDuration = nil
    end
end

-- ==============================
-- 기능 3: UI 및 이벤트 핸들러 등록
-- ==============================
local Mode = {}

function Mode:OnEnable(bar2Frame)
    bar2Frame:UnregisterEvent("RUNE_POWER_UPDATE")
    bar2Frame:UnregisterEvent("UNIT_POWER_UPDATE")
    bar2Frame:UnregisterEvent("UNIT_AURA")
    bar2Frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    self:Update(bar2Frame)
end

function Mode:OnDisable(bar2Frame)
    bar2Frame:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    durationTicker:Stop()
    bar2Frame._castTime = nil
    bar2Frame._knownDuration = nil
    bar2Frame._auraDuration = nil
    if bar2Frame.ticks then
        for _, tick in ipairs(bar2Frame.ticks) do tick:Hide() end
    end
end

function Mode:Update(bar2Frame)
    if not bar2Frame:IsShown() then return end
    if bar2Frame.runebars then
        for _, rb in ipairs(bar2Frame.runebars) do rb:Hide() end
    end
    if bar2Frame.countStack then bar2Frame.countStack:Show() end
    if bar2Frame.countDuration then bar2Frame.countDuration:Show() end

    if bar2Frame.ticks then
        for _, tick in ipairs(bar2Frame.ticks) do tick:Hide() end
    end

    local c = (bar2Frame.buffConfig and bar2Frame.buffConfig.color) or RB.cachedSpecColor
    bar2Frame:SetStatusBarColor(c.r, c.g, c.b, 1)

    local item = bar2Frame.viewerItem
    if item and item.auraDataCached then apply_aura_duration(bar2Frame, item) end
    update_duration(bar2Frame)
end

update_duration = function(bar2Frame)
    local item = bar2Frame.viewerItem
    if not item or not item.auraDataCached then
        stop_ticker_and_hide(bar2Frame)
        return
    end

    local tex = bar2Frame:GetStatusBarTexture()
    if tex then tex:SetAlpha(1) end

    local rem
    if not bar2Frame._auraDuration then
        local knownDur = (bar2Frame.buffConfig and bar2Frame.buffConfig.duration) or 20

        -- auraData 수치 필드는 타겟 디버프에서 전부 secret → UNIT_SPELLCAST_SUCCEEDED로 기록한 시각 사용
        -- 리로드 등으로 castTime 없으면 현재 시각 기준으로 추정 (약간 오차 있음)
        if not bar2Frame._castTime then
            bar2Frame._castTime = GetTime()
            bar2Frame._knownDuration = knownDur
        end

        local maxValue = bar2Frame._knownDuration or knownDur
        rem = bar2Frame._castTime + maxValue - GetTime()

        if bar2Frame._cachedMax ~= maxValue then
            bar2Frame._cachedMax = maxValue
            bar2Frame:SetMinMaxValues(0, maxValue)
        end

        if rem > 0 then
            bar2Frame:SetValue(rem, RB.smoothInterp)
        else
            stop_ticker_and_hide(bar2Frame)
            return
        end
    end

    -- 텍스트: CDM FontString은 secret이어도 SetText에는 전달 가능
    local remText
    if item.Cooldown and item.Cooldown.GetCountdownFontString then
        local cfs = item.Cooldown:GetCountdownFontString()
        remText = cfs and cfs:GetText()
    elseif item.Bar and item.Bar.Duration then
        remText = item.Bar.Duration:GetText()
    end
    if remText then
        bar2Frame.countDuration:SetText(remText)
    elseif bar2Frame._auraDuration then
        bar2Frame.countDuration:SetFormattedText("%.0f", bar2Frame._auraDuration:GetRemainingDuration())
    else
        bar2Frame.countDuration:SetText(string_format("%.0f", math_max(0, rem)))
    end

    if bar2Frame.countStack then bar2Frame.countStack:SetText("") end
    if not durationTicker:IsPlaying() then
        durationTicker:Play()
    end
    bar2Frame:Show()
end

function Mode:OnEvent(bar2Frame, event, ...)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        local unit, _, spellID = ...
        if unit == "player" then
            local config = bar2Frame.buffConfig
            if config and config.spellID then
                local baseID = C_Spell.GetBaseSpell(spellID)
                if spellID == config.spellID or baseID == config.spellID then
                    bar2Frame._castTime = GetTime()
                    bar2Frame._knownDuration = config.duration or 20
                end
            end
        end
    end
end

RB:RegisterMode("duration", Mode)
