-- ==============================
-- Inspired
-- ==============================
-- EXBOSS (https://www.curseforge.com/wow/addons/exboss)
-- 던전 부가 기믹 (우두머리 타임라인 밖의 던전 전용 표시)
--   1) 루비 생명의 웅덩이 - 카이락카와 에크하트 스톰베인: 변화의 바람 방향 (발생 횟수 % 4)
--   2) 날로라크의 소굴 - 거센 바람: 1넴 처치 후 ~ 2넴 전투 시작 전 경고 타이머

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

-- ==============================
-- 캐싱
-- ==============================
local C_Spell     = C_Spell
local CreateFrame = CreateFrame
local UIParent    = UIParent

-- ==============================
-- 기능 1: 루비 생명의 웅덩이 - 바람 방향
-- ==============================
local ENCOUNTER_ID = 2623
local WIND_SPELL   = 381517 -- 변화의 바람
local ICON_SIZE    = 64
-- 위, 왼쪽, 아래, 오른쪽 순서
local ARROW_ICONS  = { 450907, 450906, 450905, 450908 }

local anchor_frame = nil
local arrow_tex    = nil
local wind_count   = 0
local shown_id     = nil

local function hide_arrow()
    shown_id = nil
    if anchor_frame then anchor_frame:Hide() end
end

local function show_arrow(index, temp_id)
    if not anchor_frame then return end
    shown_id = temp_id
    arrow_tex:SetTexture(ARROW_ICONS[index])
    anchor_frame:Show()
end

-- 06 Text.lua 매칭 콜백
local function on_match(kind, temp_id, entry)
    if kind == "clear" then
        wind_count = 0
        hide_arrow()
        return
    end
    if dodo.Encounter.Context.encounterID ~= ENCOUNTER_ID then return end
    if kind == "match" then
        if not entry or entry.spellID ~= WIND_SPELL then return end
        wind_count = wind_count + 1
        show_arrow(((wind_count - 1) % 4) + 1, temp_id)
    elseif kind == "release" then
        if shown_id and shown_id == temp_id then hide_arrow() end
    end
end

dodo.Encounter.RegisterMatchCallback(on_match)

local function show_preview()
    if anchor_frame then show_arrow(1, nil) end
end

local function hide_preview()
    hide_arrow()
end

-- ==============================
-- 기능 2: 날로라크의 소굴 - 거센 바람
-- ==============================
-- 1넴 처치 후(bossProgressIndex == 2) 2넴 시작 전까지, ENCOUNTER_WARNING 마다 타이머를 새로 시작
local HARSH_INSTANCE = 2825
local HARSH_SPELL    = 1252825
local HARSH_DURATION = 50

local harsh_seq = 0
local harsh_key = nil

local function stop_harsh_winds()
    if harsh_key then
        dodo.Encounter.HideTextAlert(harsh_key)
        harsh_key = nil
    end
end

local function start_harsh_winds()
    local Context = dodo.Encounter.Context
    if Context.instanceID ~= HARSH_INSTANCE or Context.instanceType ~= "party" then return end
    if Context.bossProgressIndex ~= 2 or Context.isBossEncounter then return end
    stop_harsh_winds()
    -- 같은 키 재사용 시 이전 숨김 타이머가 새 알림을 지우므로 시작마다 새 키
    harsh_seq = harsh_seq + 1
    harsh_key = "harshWinds" .. harsh_seq
    dodo.Encounter.ShowTextAlert(harsh_key, C_Spell.GetSpellTexture(HARSH_SPELL),
        C_Spell.GetSpellName(HARSH_SPELL) or "거센 바람", nil, "Other", HARSH_DURATION)
end

local harsh_frame = CreateFrame("Frame")

local function on_harsh_event(_, event)
    if event == "ENCOUNTER_WARNING" then
        start_harsh_winds()
    else -- ENCOUNTER_START
        stop_harsh_winds()
    end
end
harsh_frame:SetScript("OnEvent", on_harsh_event)

-- 날로라크의 소굴 안, 모듈 활성일 때만 이벤트 등록
local function on_context(_)
    local Context = dodo.Encounter.Context
    if dodo.Encounter.IsEnabled() and Context.inInstance and Context.instanceID == HARSH_INSTANCE then
        harsh_frame:RegisterEvent("ENCOUNTER_WARNING")
        harsh_frame:RegisterEvent("ENCOUNTER_START")
    else
        harsh_frame:UnregisterAllEvents()
        stop_harsh_winds()
    end
end

dodo.Encounter.RegisterContextCallback(on_context)

-- ==============================
-- 이벤트 핸들러
-- ==============================
local extras_frame = CreateFrame("Frame")

local function on_event(self, event)
    if event == "PLAYER_LOGIN" then
        local LEM = LibStub("LibEditMode")
        local _dp = { point="TOP", relativePoint="TOP", xOfs=0, yOfs=-120 }
        local _sv = dodoDB.editMode and dodoDB.editMode["EncounterWindArrow"]
        local _pt = (_sv and _sv.point) and _sv or _dp
        anchor_frame = CreateFrame("Frame", "dodoEditModeEncounterWindArrow", UIParent)
        anchor_frame:SetSize(ICON_SIZE, ICON_SIZE)
        anchor_frame:SetPoint(_pt.point, UIParent, _pt.relativePoint or _pt.point, _pt.xOfs or 0, _pt.yOfs or 0)
        anchor_frame:SetFrameStrata("HIGH")
        anchor_frame:EnableMouse(false)
        anchor_frame:Hide()
        arrow_tex = anchor_frame:CreateTexture(nil, "ARTWORK")
        arrow_tex:SetAllPoints(anchor_frame)
        LEM:AddFrame(anchor_frame, function(_, _, p, x, y)
            dodoDB.editMode = dodoDB.editMode or {}
            dodoDB.editMode["EncounterWindArrow"] = { point=p, relativeTo="UIParent", relativePoint=p, xOfs=x, yOfs=y }
        end, { point=_pt.point, x=_pt.xOfs or 0, y=_pt.yOfs or 0 }, "바람 방향")
        LEM:RegisterCallback("enter", show_preview)
        LEM:RegisterCallback("exit", hide_preview)
        if LEM:IsInEditMode() then show_preview() end
        self:UnregisterEvent("PLAYER_LOGIN")
    end
end

extras_frame:RegisterEvent("PLAYER_LOGIN")
extras_frame:SetScript("OnEvent", on_event)
