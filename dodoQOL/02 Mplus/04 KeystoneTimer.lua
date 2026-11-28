-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

local DEBUG_PREVIEW = false -- true: 로그인 시 쐐기 밖에서 타이머 블록 미리보기 (디버깅용)

local PLUS_TWO_RATIO = 0.8
local PLUS_THREE_RATIO = 0.6
local CHALLENGERS_PERIL_AFFIX_ID = 152

-- 블록 BOTTOMLEFT 기준 고정 위치 (숫자 폭 변화로 움찔거림 방지)
local DEATH_X, DEATH_Y = 86, 56                            -- 죽음으로 잃은 시간
local COUNTDOWN2_X, COUNTDOWN3_X, COUNTDOWN_Y = 92, 140, 30 -- +2 / +3 남은 시간

-- 색상 (dodo.Colors 팔레트)
local COLOR_IN_TIME = dodo.ColorsPrimarySoft.SoftGreen -- +2/+3 달성 가능, 틱, 결과 +2/+3
local COLOR_PASSED  = dodo.ColorsPrimary.White         -- 지나간 틱
local COLOR_PLUS2   = dodo.ColorsPrimary.Gray          -- +2 남은 시간
local COLOR_PLUS1   = dodo.ColorsPrimary.Gold          -- 결과 +1
local COLOR_LOST    = dodo.ColorsPrimarySoft.SoftRed   -- 시간 초과, 죽음 시간
local COLOR_BG      = dodo.ColorsPrimary.Black         -- 결과창 배경

-- ==============================
-- 캐싱
-- ==============================
local AbbreviateNumbers = AbbreviateNumbers
local C_ChallengeMode = C_ChallengeMode
local C_Scenario = C_Scenario
local C_ScenarioInfo = C_ScenarioInfo
local C_Timer = C_Timer
local CreateAbbreviateConfig = CreateAbbreviateConfig
local CreateFrame = CreateFrame
local GetWorldElapsedTime = GetWorldElapsedTime
local hooksecurefunc = hooksecurefunc
local InCombatLockdown = InCombatLockdown
local ipairs = ipairs
local IsInInstance = IsInInstance
local issecretvalue = issecretvalue
local math_floor = math.floor
local math_max = math.max
local pairs = pairs
local SecondsToClock = SecondsToClock
local select = select
local string_format = string.format
local tonumber = tonumber
local UnitCanAttack = UnitCanAttack
local UnitExists = UnitExists
local UnitPlayerControlled = UnitPlayerControlled
local UnitThreatSituation = UnitThreatSituation
local wipe = wipe

-- ==============================
-- 기능 1: 로컬 상태
-- ==============================
local tick2, tick3 = nil, nil
local death_text = nil
local countdown2, countdown3 = nil, nil
local pull_text = nil     -- 기능 8 결과 "+x.xx%" (secret 문자열일 수 있음 → 표시만)
local pull_est_text = nil -- 기능 8 결과 "(y.yy%)" (secret 문자열일 수 있음 → 표시만)

local function is_master_enabled()
    return dodo.QOLIsEnabled("enableKeystoneTimer")
end

local function is_feature_enabled(key)
    return dodo.QOLIsEnabled("enableKeystoneTimer") and dodoDB[key] ~= false
end

-- ==============================
-- 기능 2: 적 병력 바 디자인 리스킨 (ObjectiveTrackerProgressBarTemplate 스타일)
-- ==============================
local DECOR_KEYS = { "BarFrame", "BarFrame2", "BarFrame3", "BarGlow", "Sheen", "Starburst" }

local function apply_bar_style(progressBar)
    local statusBar = progressBar.Bar
    if not statusBar then return end

    if not progressBar._dd_borderLeft then
        local borderLeft = statusBar:CreateTexture(nil, "ARTWORK")
        borderLeft:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-BarBorder")
        borderLeft:SetSize(15, 24)
        borderLeft:SetTexCoord(0.007843, 0.043137, 0.193548, 0.774193)
        borderLeft:SetPoint("LEFT", statusBar, "LEFT", -3, 0)

        local borderRight = statusBar:CreateTexture(nil, "ARTWORK")
        borderRight:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-BarBorder")
        borderRight:SetSize(15, 24)
        borderRight:SetTexCoord(0.043137, 0.007843, 0.193548, 0.774193)
        borderRight:SetPoint("RIGHT", statusBar, "RIGHT", 3, 0)

        local borderMid = statusBar:CreateTexture(nil, "ARTWORK")
        borderMid:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-BarBorder")
        borderMid:SetTexCoord(0.113726, 0.1490196, 0.193548, 0.774193)
        borderMid:SetPoint("TOPLEFT", borderLeft, "TOPRIGHT", 0, 0)
        borderMid:SetPoint("BOTTOMRIGHT", borderRight, "BOTTOMLEFT", 0, 0)

        progressBar._dd_borderLeft = borderLeft
        progressBar._dd_borderRight = borderRight
        progressBar._dd_borderMid = borderMid
    end

    for _, key in ipairs(DECOR_KEYS) do
        local tex = statusBar[key]
        if tex then tex:Hide() end
    end

    progressBar._dd_borderLeft:Show()
    progressBar._dd_borderRight:Show()
    progressBar._dd_borderMid:Show()
end

local function remove_bar_style(progressBar)
    local statusBar = progressBar.Bar
    if not statusBar then return end

    for _, key in ipairs(DECOR_KEYS) do
        local tex = statusBar[key]
        if tex then tex:Show() end
    end

    if progressBar._dd_borderLeft then progressBar._dd_borderLeft:Hide() end
    if progressBar._dd_borderRight then progressBar._dd_borderRight:Hide() end
    if progressBar._dd_borderMid then progressBar._dd_borderMid:Hide() end
end

-- OnGet도 바 생성/재사용마다 발생 → 펜딩 큐 배치 처리로 클로저 GC 제거
local pending_style_bars = {}
local is_style_scheduled = false

local function process_style_bars()
    -- defer: LayoutContents 실행 중 inline taint 전파 방지
    is_style_scheduled = false
    local styleOn = is_feature_enabled("useKeystoneTimerBarStyle")
    for bar in pairs(pending_style_bars) do
        if styleOn then
            apply_bar_style(bar)
        else
            remove_bar_style(bar)
        end
    end
    wipe(pending_style_bars)
end

local function on_progress_bar_on_get(self, isNew, criteriaIndex)
    pending_style_bars[self] = true
    if not is_style_scheduled then
        is_style_scheduled = true
        C_Timer.After(0, process_style_bars)
    end
end

-- ==============================
-- 기능 3: 적 세력 퍼센트 소수점 2자리
-- ==============================
-- 블리자드 percentage 인자(quantity)는 정수로 반올림된 값 -> quantityString 원본 수치를
-- totalQuantity로 직접 나눠 재계산 (AngryKeystones 방식)
--
-- SetValue는 킬마다 발생 → 펜딩 큐 배치 처리로 클로저 GC 제거
local pending_pct_bars = {}
local is_pct_scheduled = false
local pct_label = nil                 -- 마지막으로 칠한 블리자드 병력 % 라벨
local pct_base_text = nil             -- "42.50%"
local pct_current, pct_total = nil, nil

local pull_fs, est_fs = nil, nil -- 기능 8 전용 글자 (블리자드 라벨엔 기준 % 만)
local pull_fs_bar = nil          -- pull_fs가 붙어 있는 바

-- 블리자드 라벨 "42.50%" (가운데) + 바 오른쪽 "+8.33%" + 라벨 아래 "(50.83%)"
local function paint_pct_label()
    if not (pct_label and pct_base_text) then return end
    pct_label:SetText(pct_base_text)

    if pull_text then
        local bar = pct_label:GetParent()
        if not pull_fs then
            pull_fs = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium") -- 블리자드 Label과 같은 글꼴
            pull_fs:SetJustifyH("RIGHT")
            est_fs = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            est_fs:SetJustifyH("CENTER")
        end
        -- 진행 바는 블리자드 풀에서 재사용 → 라벨의 바가 바뀌면 옮김
        if pull_fs_bar ~= bar then
            pull_fs:SetParent(bar)
            est_fs:SetParent(bar)
            pull_fs:ClearAllPoints()
            pull_fs:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
            est_fs:ClearAllPoints()
            est_fs:SetPoint("TOP", pct_label, "BOTTOM", 0, -4)
            pull_fs_bar = bar
        end
        pull_fs:SetText(pull_text)
        est_fs:SetText(pull_est_text)
        pull_fs:Show()
        est_fs:Show()
    elseif pull_fs then
        pull_fs:Hide()
        est_fs:Hide()
    end
end

local function process_pct_bars()
    -- defer: ScenarioObjectiveTracker:LayoutContents 실행 중 SetValue hook이 taint를 전파해
    -- ShouldShowMawBuffs → GetAuraDataByIndex 실패하는 문제 방지 (C_Timer.After로 chain 끊기)
    is_pct_scheduled = false
    if not is_feature_enabled("useKeystoneTimerPercent") then
        wipe(pending_pct_bars); return
    end
    if not (C_ChallengeMode.IsChallengeModeActive and C_ChallengeMode.IsChallengeModeActive()) then
        wipe(pending_pct_bars); return
    end

    local numCriteria = select(3, C_Scenario.GetStepInfo())
    if not numCriteria or issecretvalue(numCriteria) then
        wipe(pending_pct_bars); return
    end

    local pct_text
    for criteriaIndex = 1, numCriteria do
        local criteriaInfo = C_ScenarioInfo.GetCriteriaInfo(criteriaIndex)
        if criteriaInfo and criteriaInfo.isWeightedProgress then
            local quantityString = criteriaInfo.quantityString
            local currentQuantity = quantityString and not issecretvalue(quantityString) and tonumber(quantityString:match("%d+"))
            local totalQuantity = criteriaInfo.totalQuantity
            if currentQuantity and totalQuantity and not issecretvalue(totalQuantity) and totalQuantity > 0 then
                pct_text = string_format("%.2f%%", currentQuantity / totalQuantity * 100)
                pct_current, pct_total = currentQuantity, totalQuantity
            end
            break
        end
    end

    if pct_text then
        pct_base_text = pct_text
        for bar in pairs(pending_pct_bars) do
            if bar.Bar and bar.Bar.Label then
                pct_label = bar.Bar.Label
                paint_pct_label()
            end
        end
    end
    wipe(pending_pct_bars)
end

local function on_progress_bar_set_value(self)
    if not is_feature_enabled("useKeystoneTimerPercent") then return end
    pending_pct_bars[self] = true
    if not is_pct_scheduled then
        is_pct_scheduled = true
        C_Timer.After(0, process_pct_bars)
    end
end

-- ==============================
-- 기능 4: +2 / +3 시간 틱마커
-- ==============================
local function calculate_bonus_timers(timeLimit, affixes)
    local plusTwoT = (timeLimit or 0) * PLUS_TWO_RATIO
    local plusThreeT = (timeLimit or 0) * PLUS_THREE_RATIO

    if not timeLimit or timeLimit <= 0 then
        return plusTwoT, plusThreeT
    end

    if affixes then
        for _, affixID in ipairs(affixes) do
            if not issecretvalue(affixID) and affixID == CHALLENGERS_PERIL_AFFIX_ID then
                local oldTimer = timeLimit - 90
                if oldTimer > 0 then
                    plusTwoT = oldTimer * PLUS_TWO_RATIO + 90
                    plusThreeT = oldTimer * PLUS_THREE_RATIO + 90
                end
                break
            end
        end
    end

    return plusTwoT, plusThreeT
end

local function create_tick_marks(statusBar)
    if tick2 then return end

    tick2 = statusBar:CreateTexture(nil, "OVERLAY")
    tick2:SetAtlas("honorsystem-bar-frame-exhaustiontick", false)
    tick2:SetSize(14, 21)
    tick2:Hide()

    tick3 = statusBar:CreateTexture(nil, "OVERLAY")
    tick3:SetAtlas("honorsystem-bar-frame-exhaustiontick", false)
    tick3:SetSize(14, 21)
    tick3:Hide()
end

-- ==============================
-- 기능 5: 완료 후 최종 시간 표시
-- ==============================
local result_frame = nil

local function hide_result()
    if result_frame then
        result_frame:Hide()
    end
end

local function get_or_create_result_frame()
    if result_frame then return result_frame end

    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(200, 28)
    f:SetFrameStrata("HIGH")

    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(f)
    bg:SetColorTexture(COLOR_BG.r, COLOR_BG.g, COLOR_BG.b, 0.75)

    f.timeText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.timeText:SetPoint("LEFT", f, "LEFT", 10, 0)

    f.statusText = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.statusText:SetPoint("RIGHT", f, "RIGHT", -10, 0)

    f:Hide()

    result_frame = f
    return f
end

local function show_completion_result(elapsedTime, timeLimit, affixes)
    if not is_master_enabled() then return end
    if not elapsedTime or not timeLimit then return end
    if issecretvalue(elapsedTime) or issecretvalue(timeLimit) or timeLimit <= 0 then return end

    local block = ScenarioObjectiveTracker and ScenarioObjectiveTracker.ChallengeModeBlock
    local f = get_or_create_result_frame()

    if block and block:IsShown() then
        local x, y = block:GetCenter()
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
    else
        f:ClearAllPoints()
        f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -220, -350)
    end

    local plusTwoT, plusThreeT = calculate_bonus_timers(timeLimit, affixes)

    local statusStr, c
    if elapsedTime <= plusThreeT then
        statusStr = "+3"
        c = COLOR_IN_TIME
    elseif elapsedTime <= plusTwoT then
        statusStr = "+2"
        c = COLOR_IN_TIME
    elseif elapsedTime <= timeLimit then
        statusStr = "+1"
        c = COLOR_PLUS1
    else
        statusStr = "시간 초과"
        c = COLOR_LOST
    end

    f.timeText:SetText(SecondsToClock(elapsedTime))
    f.timeText:SetTextColor(c.r, c.g, c.b)
    f.statusText:SetText(statusStr)
    f.statusText:SetTextColor(c.r, c.g, c.b)
    f:Show()
end

local function on_challenge_mode_completed()
    local block = ScenarioObjectiveTracker and ScenarioObjectiveTracker.ChallengeModeBlock
    if not block or not block.timerID then return end

    local _, elapsedTime = GetWorldElapsedTime(block.timerID)
    local timeLimit = block.timeLimit
    local _, affixes = C_ChallengeMode.GetActiveKeystoneInfo()

    show_completion_result(elapsedTime, timeLimit, affixes)
end

-- ==============================
-- 기능 6: 죽음으로 잃은 시간 (레벨과 어픽스 사이)
-- ==============================
local function anchor_death_text(block)
    if not death_text then return end
    death_text:ClearAllPoints()
    death_text:SetPoint("BOTTOMLEFT", block, "BOTTOMLEFT", DEATH_X, DEATH_Y)
end

local function on_update_death_count(block)
    if not is_feature_enabled("useKeystoneTimerDeath") then
        if death_text then death_text:Hide() end
        return
    end

    if not death_text then
        death_text = block:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        death_text:SetJustifyH("LEFT")
        death_text:SetWordWrap(false)
        death_text:SetTextColor(COLOR_LOST.r, COLOR_LOST.g, COLOR_LOST.b)
        death_text:Hide()
    end

    -- 블리자드 UpdateDeathCount가 self.timeLost에 저장한 값 사용
    local timeLost = block.timeLost
    if not timeLost or issecretvalue(timeLost) or timeLost <= 0 then
        death_text:Hide()
        return
    end

    anchor_death_text(block)
    death_text:SetText("+" .. SecondsToClock(timeLost))
    death_text:Show()
end

local function on_set_up_affixes(block)
    if is_feature_enabled("useKeystoneTimerDeath") then anchor_death_text(block) end
end

-- ==============================
-- 기능 7: +2 / +3 남은 시간 텍스트 (블리자드 타이머 우측)
-- ==============================
local function create_countdowns(block)
    if countdown2 then return end

    countdown2 = block:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    countdown2:SetJustifyH("LEFT")
    countdown2:SetTextColor(COLOR_PLUS2.r, COLOR_PLUS2.g, COLOR_PLUS2.b)
    countdown2:SetPoint("BOTTOMLEFT", block, "BOTTOMLEFT", COUNTDOWN2_X, COUNTDOWN_Y)
    countdown2:Hide()

    countdown3 = block:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    countdown3:SetJustifyH("LEFT")
    countdown3:SetTextColor(COLOR_IN_TIME.r, COLOR_IN_TIME.g, COLOR_IN_TIME.b)
    countdown3:SetPoint("BOTTOMLEFT", block, "BOTTOMLEFT", COUNTDOWN3_X, COUNTDOWN_Y)
    countdown3:Hide()
end

-- 지난 단계는 텍스트를 비워서 숨김
local function paint_countdown(fs, margin)
    if margin > 0 then
        local text = SecondsToClock(margin)
        if text ~= fs._lastText then
            fs:SetText(text)
            fs._lastText = text
        end
        fs:Show()
    elseif fs._lastText ~= "" then
        fs:SetText("")
        fs._lastText = ""
        fs:Hide()
    end
end

local function hide_countdowns()
    if countdown3 then countdown3:SetText(""); countdown3._lastText = ""; countdown3:Hide() end
    if countdown2 then countdown2:SetText(""); countdown2._lastText = ""; countdown2:Hide() end
end

local function on_challenge_mode_activate(self, timerID, elapsedTime, timeLimit)
    hide_result()
    if not is_feature_enabled("useKeystoneTimerTick") then
        if tick2 then tick2:Hide() end
        if tick3 then tick3:Hide() end
        hide_countdowns()
        return
    end

    local statusBar = self.StatusBar
    create_tick_marks(statusBar)
    create_countdowns(self)
    countdown3._lastText = nil
    countdown2._lastText = nil

    if not timeLimit or issecretvalue(timeLimit) or timeLimit <= 0 then
        self._dd_plusTwoElapsed = nil
        self._dd_plusThreeElapsed = nil
        tick2:Hide()
        tick3:Hide()
        hide_countdowns()
        return
    end

    local _, affixes = C_ChallengeMode.GetActiveKeystoneInfo()
    local plusTwoT, plusThreeT = calculate_bonus_timers(timeLimit, affixes)
    self._dd_plusTwoElapsed = plusTwoT
    self._dd_plusThreeElapsed = plusThreeT

    local barW = statusBar:GetWidth()
    local r2 = (timeLimit - plusTwoT) / timeLimit
    local r3 = (timeLimit - plusThreeT) / timeLimit

    tick2:SetVertexColor(COLOR_IN_TIME.r, COLOR_IN_TIME.g, COLOR_IN_TIME.b)
    tick2:ClearAllPoints()
    tick2:SetPoint("CENTER", statusBar, "LEFT", barW * r2, 2)
    tick2:Show()

    tick3:SetVertexColor(COLOR_IN_TIME.r, COLOR_IN_TIME.g, COLOR_IN_TIME.b)
    tick3:ClearAllPoints()
    tick3:SetPoint("CENTER", statusBar, "LEFT", barW * r3, 2)
    tick3:Show()

    if elapsedTime and not issecretvalue(elapsedTime) then
        paint_countdown(countdown3, plusThreeT - elapsedTime)
        paint_countdown(countdown2, plusTwoT - elapsedTime)
    end
end

local function on_challenge_mode_update_time(self, elapsedTime)
    if not is_feature_enabled("useKeystoneTimerTick") then return end
    if not self._dd_plusThreeElapsed then return end
    if not elapsedTime or issecretvalue(elapsedTime) then return end

    if countdown3 then
        paint_countdown(countdown3, self._dd_plusThreeElapsed - elapsedTime)
        paint_countdown(countdown2, self._dd_plusTwoElapsed - elapsedTime)
    end

    if tick3 and elapsedTime > self._dd_plusThreeElapsed then
        tick3:SetVertexColor(COLOR_PASSED.r, COLOR_PASSED.g, COLOR_PASSED.b)
    end
    if tick2 and elapsedTime > self._dd_plusTwoElapsed then
        tick2:SetVertexColor(COLOR_PASSED.r, COLOR_PASSED.g, COLOR_PASSED.b)
    end
end

-- ==============================
-- 기능 8: 끌어온 몹 병력 합 (병력 바 오른쪽 2줄 "+x.xx%" / "(합계%)")
-- ==============================
-- 몹별 병력(GetUnitCriteriaProgressValues)은 전투 중 secret → 산술/비교 금지.
-- StatusBar를 채움 끝에 체인 연결해 레이아웃 엔진이 합산 → GetRight()로 합계를 읽음 (MythicPlusPull 방식)
-- 주의사항/대안: 같은 폴더 "KeystoneTimer_PullEstimate.md"
local MAX_NAMEPLATES = 40
local PULL_TICK_RATE = 1
local PULL_BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"

local NAMEPLATE_UNITS, NAMEPLATE_TARGETS = {}, {}
for i = 1, MAX_NAMEPLATES do
    NAMEPLATE_UNITS[i] = "nameplate" .. i
    NAMEPLATE_TARGETS[i] = "nameplate" .. i .. "target"
end

local pull_bars = {}          -- StatusBar 풀 (재사용, 할당 0)
local pull_bar_count = 0
local pull_last_tex = nil     -- 끌어온 몹 합의 끝 (채움 텍스처)
local pull_est_tex = nil      -- 현재 병력까지 더한 끝
local pull_pending = false    -- 지난 틱에 쌓은 바 있음 → 이번 틱에 읽기
local pull_percent_cfg = {}   -- totalQuantity별 AbbreviateNumbers 설정 캐시

local function is_pull_enabled()
    return is_feature_enabled("useKeystoneTimerPull") and is_feature_enabled("useKeystoneTimerPercent")
end

local function acquire_pull_bar(total)
    pull_bar_count = pull_bar_count + 1
    local bar = pull_bars[pull_bar_count]
    if not bar then
        bar = CreateFrame("StatusBar") -- 부모 없음 → 배율 1, 화면 x=0 기준
        bar:SetStatusBarTexture(PULL_BAR_TEXTURE)
        bar:SetAlpha(0)
        pull_bars[pull_bar_count] = bar
    end
    bar:ClearAllPoints()
    bar:SetSize(total, 10)            -- 너비 = 필요 병력 → 채움 너비 = 병력 수
    bar:SetMinMaxValues(0, total)
    bar:Show()
    return bar
end

local function release_pull_bars()
    for i = 1, pull_bar_count do
        local bar = pull_bars[i]
        bar:Hide()
        bar:ClearAllPoints()
        bar:SetValue(0)
    end
    pull_bar_count = 0
end

local function get_percent_cfg(total)
    local cfg = pull_percent_cfg[total]
    if not cfg then
        cfg = {
            config = CreateAbbreviateConfig({
                {
                    breakpoint = 0.00001,
                    abbreviation = "",
                    significandDivisor = total / 10000,
                    fractionDivisor = 100,
                    abbreviationIsGlobal = false,
                },
            }),
        }
        pull_percent_cfg[total] = cfg
    end
    return cfg
end

-- 위협 목록에 있음(0~3) 또는 몹이 플레이어를 노림
local function is_unit_pulled(i)
    local unit = NAMEPLATE_UNITS[i]
    if not UnitExists(unit) or not UnitCanAttack("player", unit) then return false end
    local threat = UnitThreatSituation("player", unit)
    if not issecretvalue(threat) and threat then return true end
    local controlled = UnitPlayerControlled(NAMEPLATE_TARGETS[i])
    return not issecretvalue(controlled) and controlled == true
end

-- 다음 틱에 읽을 바 쌓기. 끌어온 몹 없으면 false
local function build_pull_bars()
    release_pull_bars()
    pull_pending = false
    if not (pct_total and pct_current) then return false end

    local main = acquire_pull_bar(pct_total)
    main:SetPoint("LEFT")
    main:SetValue(0)
    local prev = main:GetStatusBarTexture()

    local found = false
    for i = 1, MAX_NAMEPLATES do
        if is_unit_pulled(i) then
            local count = C_ScenarioInfo.GetUnitCriteriaProgressValues(NAMEPLATE_UNITS[i])
            if count then -- secret이어도 위젯 setter로만 전달
                local bar = acquire_pull_bar(pct_total)
                bar:SetPoint("LEFT", prev, "RIGHT", 0, 0)
                bar:SetValue(count)
                prev = bar:GetStatusBarTexture()
                found = true
            end
        end
    end
    if not found then
        release_pull_bars()
        return false
    end

    local est = acquire_pull_bar(pct_total)
    est:SetPoint("LEFT", prev, "RIGHT", 0, 0)
    est:SetValue(pct_current)

    pull_last_tex = prev
    pull_est_tex = est:GetStatusBarTexture()
    pull_pending = true
    return true
end

-- 지난 틱에 쌓은 바(레이아웃 완료)에서 합계 읽기 → 라벨 갱신 → 다음 틱용 바 쌓기
local function pull_tick()
    local text, est_text = nil, nil
    if pull_pending and pct_total then
        local pullRight = pull_last_tex:GetRight()
        local estRight = pull_est_tex:GetRight()
        if pullRight and estRight then
            local cfg = get_percent_cfg(pct_total)
            text = string_format("+%s%%", AbbreviateNumbers(pullRight, cfg))
            est_text = string_format("(%s%%)", AbbreviateNumbers(estRight, cfg))
        end
    end

    if not build_pull_bars() then text, est_text = nil, nil end
    pull_text = text
    pull_est_text = est_text
    paint_pct_label()
end

-- 파일 스코프 1회 생성 → 재사용 (2dodo Rule 15)
local pull_tick_frame = CreateFrame("Frame")
local pull_ticker = pull_tick_frame:CreateAnimationGroup()
pull_ticker:SetLooping("REPEAT")
pull_ticker:CreateAnimation("Animation"):SetDuration(PULL_TICK_RATE)
pull_ticker:SetScript("OnLoop", pull_tick)

local function start_pull()
    if not is_pull_enabled() then return end
    if not (C_ChallengeMode.IsChallengeModeActive and C_ChallengeMode.IsChallengeModeActive()) then return end
    if not pull_ticker:IsPlaying() then pull_ticker:Play() end
end

local function stop_pull()
    if pull_ticker:IsPlaying() then pull_ticker:Stop() end
    release_pull_bars()
    pull_pending = false
    if pull_text then
        pull_text = nil
        pull_est_text = nil
        paint_pct_label()
    end
end

-- ==============================
-- 디버그: 미리보기 (DEBUG_PREVIEW)
-- ==============================
-- 블리자드 ChallengeModeBlock 레이아웃 복제 (Blizzard_ScenarioObjectiveTracker.xml)
-- 실제 훅 함수(Activate/UpdateTime/UpdateDeathCount)로 칠해서 같은 코드 경로 확인
-- 주의: 틱/카운트다운/죽음 글자는 처음 만든 블록에 붙음 → 실제 키 전에 DEBUG_PREVIEW 끄고 /reload
local PREVIEW_TIME_LIMIT = 33 * 60
local PREVIEW_START = PREVIEW_TIME_LIMIT * PLUS_THREE_RATIO - 20 -- +3 20초 전부터 시작
local PREVIEW_SPEED = 1                                          -- 틱(1초)당 흐르는 시간
local PREVIEW_TIME_LOST = 15
local PREVIEW_AFFIX_COUNT = 3

local preview_block = nil
local preview_elapsed = 0
local preview_ticker = nil

local function create_preview_block()
    local b = CreateFrame("Frame", nil, UIParent)
    b:SetSize(251, 87)
    b:SetPoint("CENTER", UIParent, "CENTER", 0, 150)

    local bgBack = b:CreateTexture(nil, "BACKGROUND", nil, 0)
    bgBack:SetAtlas("ChallengeMode-TimerBG-Back", true)
    bgBack:SetPoint("BOTTOM", 0, 13)

    local bg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetAtlas("ChallengeMode-TimerBG", true)
    bg:SetPoint("BOTTOM", 0, 13)

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetAtlas("challengemode-timer")
    border:SetAllPoints(b)

    b.Level = b:CreateFontString(nil, "OVERLAY", "GameFontNormalMed2")
    b.Level:SetJustifyH("LEFT")
    b.Level:SetPoint("TOPLEFT", 28, -18)
    b.Level:SetText(string_format(CHALLENGE_MODE_POWER_LEVEL, 18))

    b.TimeLeft = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightHuge")
    b.TimeLeft:SetJustifyH("LEFT")
    b.TimeLeft:SetPoint("TOPLEFT", b.Level, "BOTTOMLEFT", 0, -8)

    b.StatusBar = CreateFrame("StatusBar", nil, b)
    b.StatusBar:SetSize(207, 13)
    b.StatusBar:SetPoint("BOTTOM", 0, 10)
    b.StatusBar:SetStatusBarTexture("ChallengeMode-TimerFill")
    b.StatusBar:SetMinMaxValues(0, PREVIEW_TIME_LIMIT)

    -- 어픽스 (SetUpAffixes 배치 그대로)
    local frameWidth, spacing, distance = 22, 4, -18
    local leftPoint = 28 + (spacing * (PREVIEW_AFFIX_COUNT - 1)) + (frameWidth * PREVIEW_AFFIX_COUNT)
    for i = 1, PREVIEW_AFFIX_COUNT do
        local ring = b:CreateTexture(nil, "OVERLAY")
        ring:SetAtlas("ChallengeMode-AffixRing-Sm")
        ring:SetSize(frameWidth, frameWidth)
        ring:SetPoint("TOPLEFT", b, "TOPRIGHT", -leftPoint + (i - 1) * (frameWidth + spacing), distance)
    end

    -- 블리자드 DeathCount (TOPLEFT → BOTTOMRIGHT -47, 43 / 20x16)
    local deathIcon = b:CreateTexture(nil, "ARTWORK")
    deathIcon:SetAtlas("poi-graveyard-neutral", true)
    deathIcon:SetPoint("LEFT", b, "BOTTOMRIGHT", -47, 35)
    local deathCount = b:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall2")
    deathCount:SetPoint("LEFT", deathIcon, "RIGHT", 1, 0)
    deathCount:SetText("3")
    b.timeLost = PREVIEW_TIME_LOST

    return b
end

-- 블리자드 UpdateTime 복제 → 훅 함수 호출
local function preview_update_time()
    local b = preview_block
    local timeLeft = math_max(0, PREVIEW_TIME_LIMIT - preview_elapsed)
    b.StatusBar:SetValue(timeLeft)
    if timeLeft == 0 then
        b.TimeLeft:SetTextColor(RED_FONT_COLOR:GetRGB())
    else
        b.TimeLeft:SetTextColor(HIGHLIGHT_FONT_COLOR:GetRGB())
    end
    b.TimeLeft:SetText(SecondsToClock(timeLeft))
    on_challenge_mode_update_time(b, preview_elapsed)
end

-- 블리자드 Activate 순서 (UpdateDeathCount → UpdateTime → 훅)
local function preview_activate()
    preview_elapsed = PREVIEW_START
    on_update_death_count(preview_block)
    preview_update_time()
    on_challenge_mode_activate(preview_block, nil, preview_elapsed, PREVIEW_TIME_LIMIT)
end

-- 병력 바: 블리자드 ScenarioProgressBarTemplate 그대로 생성 → 기능 2/3/8 표시 확인
-- 전투 8초(끌어온 몹 합 표시) → 비전투 4초(끌어온 몹 처치, 병력 증가) 반복
local PREVIEW_PCT_TOTAL = 460
local PREVIEW_PCT_START = 196
local PREVIEW_PULL_COUNTS = { 12, 12, 8, 4 } -- 끌어온 몹별 병력 (가짜)
local PREVIEW_PULL_SUM = 36
local PREVIEW_COMBAT_TICKS = 8
local PREVIEW_CYCLE_TICKS = 12

local preview_bar = nil
local preview_pct_tick = 0

local function create_preview_bar()
    local p = CreateFrame("Frame", nil, preview_block, "ScenarioProgressBarTemplate")
    p:ClearAllPoints()
    p:SetPoint("TOP", preview_block, "BOTTOM", 0, -4)
    -- 블리자드 OnGet 처럼 아이콘 숨김 (OnGet은 시나리오 API 호출이라 직접 안 부름)
    p.Bar.Icon:Hide()
    p.Bar.IconBG:Hide()
    p:Show()
    return p
end

-- build_pull_bars 복제 (네임플레이트 대신 가짜 병력)
local function preview_build_pull_bars()
    release_pull_bars()
    local main = acquire_pull_bar(pct_total)
    main:SetPoint("LEFT")
    main:SetValue(0)
    local prev = main:GetStatusBarTexture()

    for _, count in ipairs(PREVIEW_PULL_COUNTS) do
        local bar = acquire_pull_bar(pct_total)
        bar:SetPoint("LEFT", prev, "RIGHT", 0, 0)
        bar:SetValue(count)
        prev = bar:GetStatusBarTexture()
    end

    local est = acquire_pull_bar(pct_total)
    est:SetPoint("LEFT", prev, "RIGHT", 0, 0)
    est:SetValue(pct_current)

    pull_last_tex = prev
    pull_est_tex = est:GetStatusBarTexture()
    pull_pending = true
end

-- 블리자드 SetValue → 기능 3 소수점 → 기능 8 (지난 틱 바에서 합계 읽기 → 다음 틱용 바 쌓기)
local function preview_pct_update()
    preview_pct_tick = preview_pct_tick % PREVIEW_CYCLE_TICKS + 1
    if preview_pct_tick == PREVIEW_COMBAT_TICKS + 1 then
        pct_current = pct_current + PREVIEW_PULL_SUM
        if pct_current >= pct_total then pct_current = PREVIEW_PCT_START end
    end

    local percentage = pct_current / pct_total * 100
    preview_bar:SetValue(math_floor(percentage))
    if not is_feature_enabled("useKeystoneTimerPercent") then return end

    pct_label = preview_bar.Bar.Label
    pct_base_text = string_format("%.2f%%", percentage)

    local text, est_text = nil, nil
    if is_pull_enabled() and preview_pct_tick <= PREVIEW_COMBAT_TICKS then
        if pull_pending then
            local pullRight = pull_last_tex:GetRight()
            local estRight = pull_est_tex:GetRight()
            if pullRight and estRight then
                local cfg = get_percent_cfg(pct_total)
                text = string_format("+%s%%", AbbreviateNumbers(pullRight, cfg))
                est_text = string_format("(%s%%)", AbbreviateNumbers(estRight, cfg))
            end
        end
        preview_build_pull_bars()
    else
        release_pull_bars()
        pull_pending = false
    end
    pull_text = text
    pull_est_text = est_text
    paint_pct_label()
end

local function preview_tick()
    preview_elapsed = preview_elapsed + PREVIEW_SPEED
    if preview_elapsed > PREVIEW_TIME_LIMIT + 10 then
        preview_activate() -- 시간 초과 10초 뒤 처음부터 반복
    else
        preview_update_time()
    end
    if preview_bar then preview_pct_update() end
end

if DEBUG_PREVIEW then
    preview_ticker = CreateFrame("Frame"):CreateAnimationGroup()
    preview_ticker:SetLooping("REPEAT")
    preview_ticker:CreateAnimation("Animation"):SetDuration(1)
    preview_ticker:SetScript("OnLoop", preview_tick)
end

local function start_preview()
    if not preview_block then preview_block = create_preview_block() end
    preview_block:Show()
    preview_activate()

    if not preview_bar and ScenarioTrackerProgressBarMixin then
        preview_bar = create_preview_bar()
        if is_feature_enabled("useKeystoneTimerBarStyle") then apply_bar_style(preview_bar) end
    end
    pct_total, pct_current = PREVIEW_PCT_TOTAL, PREVIEW_PCT_START
    preview_pct_tick = 0
    if preview_bar then preview_pct_update() end

    if not preview_ticker:IsPlaying() then preview_ticker:Play() end
end

-- ==============================
-- 상태 업데이트
-- ==============================
local init_frame = CreateFrame("Frame")

local function update_visual()
    local master = is_master_enabled()

    -- 마스터 OFF 시 이벤트 해제 (hooksecurefunc는 해제 불가 → 훅 내부 조기 return)
    if master then
        init_frame:RegisterEvent("CHALLENGE_MODE_COMPLETED")
        init_frame:RegisterEvent("CHALLENGE_MODE_RESET")
        init_frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    else
        init_frame:UnregisterEvent("CHALLENGE_MODE_COMPLETED")
        init_frame:UnregisterEvent("CHALLENGE_MODE_RESET")
        init_frame:UnregisterEvent("PLAYER_ENTERING_WORLD")
        hide_result()
    end

    local barStyleOn = is_feature_enabled("useKeystoneTimerBarStyle")
    local usedBars = ScenarioObjectiveTracker and ScenarioObjectiveTracker.usedProgressBars
    if usedBars then
        for _, progressBar in pairs(usedBars) do
            if barStyleOn then
                apply_bar_style(progressBar)
            else
                remove_bar_style(progressBar)
            end
        end
    end

    if not is_feature_enabled("useKeystoneTimerTick") then
        if tick2 then tick2:Hide() end
        if tick3 then tick3:Hide() end
        hide_countdowns()
    end

    if death_text and not is_feature_enabled("useKeystoneTimerDeath") then death_text:Hide() end

    -- 기능 8: 전투 중에만 티커 동작
    if is_pull_enabled() then
        init_frame:RegisterEvent("PLAYER_REGEN_DISABLED")
        init_frame:RegisterEvent("PLAYER_REGEN_ENABLED")
        if InCombatLockdown() then start_pull() end
    else
        init_frame:UnregisterEvent("PLAYER_REGEN_DISABLED")
        init_frame:UnregisterEvent("PLAYER_REGEN_ENABLED")
        stop_pull()
    end
end

local function initialize()
    if dodoDB.enableKeystoneTimer == nil then dodoDB.enableKeystoneTimer = true end
    if dodoDB.useKeystoneTimerBarStyle == nil then dodoDB.useKeystoneTimerBarStyle = true end
    if dodoDB.useKeystoneTimerPercent == nil then dodoDB.useKeystoneTimerPercent = true end
    if dodoDB.useKeystoneTimerTick == nil then dodoDB.useKeystoneTimerTick = true end
    if dodoDB.useKeystoneTimerDeath == nil then dodoDB.useKeystoneTimerDeath = true end
    if dodoDB.useKeystoneTimerPull == nil then dodoDB.useKeystoneTimerPull = true end
    local block = ScenarioObjectiveTracker and ScenarioObjectiveTracker.ChallengeModeBlock
    if block then
        hooksecurefunc(block, "Activate", on_challenge_mode_activate)
        hooksecurefunc(block, "UpdateTime", on_challenge_mode_update_time)
        hooksecurefunc(block, "UpdateDeathCount", on_update_death_count)
        hooksecurefunc(block, "SetUpAffixes", on_set_up_affixes)
    end

    if ScenarioTrackerProgressBarMixin then
        hooksecurefunc(ScenarioTrackerProgressBarMixin, "OnGet", on_progress_bar_on_get)
        hooksecurefunc(ScenarioTrackerProgressBarMixin, "SetValue", on_progress_bar_set_value)
    end

    update_visual()

    if DEBUG_PREVIEW then start_preview() end
end

-- ==============================
-- 이벤트 핸들러
-- ==============================
local function on_event(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == "dodoQOL" then
        dodoDB = dodoDB or {}
    elseif event == "PLAYER_LOGIN" then
        initialize()
        self:UnregisterEvent("PLAYER_LOGIN")
    elseif event == "PLAYER_REGEN_DISABLED" then
        start_pull()
    elseif event == "PLAYER_REGEN_ENABLED" then
        stop_pull()
    elseif event == "CHALLENGE_MODE_COMPLETED" then
        on_challenge_mode_completed()
    elseif event == "CHALLENGE_MODE_RESET" then
        hide_result()
    elseif event == "PLAYER_ENTERING_WORLD" then
        if not IsInInstance() then
            hide_result()
        end
    end
end

init_frame:RegisterEvent("ADDON_LOADED")
init_frame:RegisterEvent("PLAYER_LOGIN")
init_frame:SetScript("OnEvent", on_event)

-- ==============================
-- 공개 API
-- ==============================
dodo.KeystoneTimerUpdateVisual = update_visual
