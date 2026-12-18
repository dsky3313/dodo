-- ==============================
-- Inspired
-- ==============================
-- EXBOSS (https://www.curseforge.com/wow/addons/exboss)

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

dodo.Encounter = {}

-- NeverSecret → 비교 허용
dodo.Encounter.ENCOUNTER_SOURCE = (Enum and Enum.EncounterTimelineEventSource and Enum.EncounterTimelineEventSource.Encounter) or 0
dodo.Encounter.STATE_FINISHED   = (Enum and Enum.EncounterTimelineEventState  and Enum.EncounterTimelineEventState.Finished)   or 2
dodo.Encounter.STATE_CANCELED   = (Enum and Enum.EncounterTimelineEventState  and Enum.EncounterTimelineEventState.Canceled)   or 3

-- ==============================
-- 캐싱
-- ==============================
local C_ChallengeMode    = C_ChallengeMode
local C_CVar            = C_CVar
local C_EncounterEvents = C_EncounterEvents
local C_Map              = C_Map
local C_ScenarioInfo    = C_ScenarioInfo
local C_Timer           = C_Timer
local CreateFrame       = CreateFrame
local GetInstanceInfo   = GetInstanceInfo
local GetMinimapZoneText = GetMinimapZoneText
local IsInInstance      = IsInInstance
local GetCVar           = GetCVar
local SetCVar           = SetCVar
local ipairs            = ipairs
local pairs             = pairs
local tonumber          = tonumber
local tostring          = tostring
local type              = type

-- ==============================
-- 기능: CVar 보장 & 활성화 확인
-- ==============================
local function ensure_encounter_warnings()
    local cvar = C_CVar and C_CVar.GetCVar and C_CVar.GetCVar("encounterWarningsEnabled")
                 or (GetCVar and GetCVar("encounterWarningsEnabled"))
    if cvar == "0" then
        if C_CVar and C_CVar.SetCVar then C_CVar.SetCVar("encounterWarningsEnabled", "1")
        elseif SetCVar then SetCVar("encounterWarningsEnabled", "1") end
    end
end
dodo.Encounter.EnsureWarnings = ensure_encounter_warnings

function dodo.Encounter.IsEnabled()
    return dodoDB.enableEncounter ~= false
end

-- ==============================
-- SpellMap 공유 캐시 (Sound + TimelineColor 양쪽 공유, PLAYER_ENTERING_WORLD마다 리셋)
-- ==============================
local _spell_map = nil

function dodo.Encounter.GetSpellMap()
    if _spell_map then return _spell_map end
    _spell_map = {}
    if C_EncounterEvents and C_EncounterEvents.GetEventList and C_EncounterEvents.GetEventInfo then
        for _, id in ipairs(C_EncounterEvents.GetEventList()) do
            local info = C_EncounterEvents.GetEventInfo(id)
            if info and info.spellID and info.spellID ~= 0 then
                local t = _spell_map[info.spellID]
                if not t then t = {}; _spell_map[info.spellID] = t end
                t[#t + 1] = id
            end
        end
    end
    return _spell_map
end

function dodo.Encounter.ResetSpellMap()
    _spell_map = nil
end

-- ==============================
-- 던전 우두머리 이벤트 (05 Sound / 05 TimelineColor 공용)
-- 인스턴스 ID 의 모든 우두머리 events 를 encounterID 오름차순으로 이어 붙여 반환 (없으면 nil)
-- ==============================
function dodo.Encounter.GetDungeonEvents(instance_id)
    local bosses = dodo.Encounter.BossData[instance_id]
    if not bosses then return nil end
    local ids = {}
    for encounter_id in pairs(bosses) do ids[#ids + 1] = encounter_id end
    table.sort(ids)
    local out = {}
    for _, encounter_id in ipairs(ids) do
        local events = bosses[encounter_id].events
        if events then
            for _, event in ipairs(events) do out[#out + 1] = event end
        end
    end
    return out
end

-- ==============================
-- 공통 컨텍스트 (05 Sound / 06 Text / 05 TimelineColor / 03 TrashCD 공용)
-- 모듈마다 IsInInstance / GetInstanceInfo / ENCOUNTER_* 를 따로 호출하던 것을 여기서 한 번만 갱신
-- 이벤트는 파일 로드 시점에 등록: 뒤에 로드되는 모듈의 PLAYER_ENTERING_WORLD 보다 먼저 갱신되도록
-- ==============================
dodo.Encounter.Context = {
    inInstance        = false,
    instanceType      = "none",
    instanceID        = 0,
    mapID             = 0,
    zoneText          = "",
    bossProgressIndex = 0, -- 1 = 첫 우두머리 전, 2 = 두 번째 전 ... (0 = 알 수 없음)
    inMythicPlus      = false,
    isBossEncounter   = false,
    encounterID       = 0,
}
local Context = dodo.Encounter.Context

-- 이름표 유닛 토큰 정규화 ("nameplate12" 만 통과)
function dodo.Encounter.NormalizeNameplateUnit(unit)
    if type(unit) ~= "string" then return nil end
    local index = unit:match("^nameplate(%d+)$")
    if not index then return nil end
    return "nameplate" .. index
end

-- 컨텍스트가 바뀔 때 호출할 콜백: fn(event, old_in_instance)
local context_callbacks = {}

function dodo.Encounter.RegisterContextCallback(fn)
    if type(fn) == "function" then context_callbacks[#context_callbacks + 1] = fn end
end

local function fire_context_callbacks(event, old_in_instance)
    for i = 1, #context_callbacks do context_callbacks[i](event, old_in_instance) end
end

local function refresh_context()
    local _, _, difficulty_id, _, _, _, _, instance_id = GetInstanceInfo()
    local zone_text = tostring(GetMinimapZoneText() or "")
    zone_text = zone_text:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")

    local in_instance, instance_type = IsInInstance()
    Context.inInstance   = in_instance == true
    Context.instanceType = instance_type or "none"
    Context.instanceID   = tonumber(instance_id) or 0
    Context.mapID        = tonumber(C_Map.GetBestMapForUnit("player")) or 0
    Context.zoneText     = zone_text
    Context.inMythicPlus = Context.inInstance and Context.instanceType == "party"
        and (tonumber(difficulty_id) == 8 or (tonumber(C_ChallengeMode.GetActiveChallengeMapID()) or 0) > 0)
end

-- 우두머리 진행도: 시나리오 criteria 중 우두머리 처치 수 + 1
local CRITERIA_TYPE_DEFEAT_DUNGEON_BOSS = 165
local BOSS_PROGRESS_DELAY = 1.0
local boss_progress_pending = false

local function refresh_boss_progress()
    boss_progress_pending = false
    if not Context.inInstance or (Context.instanceType ~= "party" and Context.instanceType ~= "scenario") then
        Context.bossProgressIndex = 0
        return
    end
    local killed, boss_count, nil_count = 0, 0, 0
    for index = 1, 16 do
        local info = C_ScenarioInfo.GetCriteriaInfo(index)
        if info then
            nil_count = 0
            if tonumber(info.criteriaType) == CRITERIA_TYPE_DEFEAT_DUNGEON_BOSS then
                boss_count = boss_count + 1
                if info.completed == true then killed = killed + 1 end
            end
        else
            nil_count = nil_count + 1
            if nil_count >= 3 then break end
        end
    end
    Context.bossProgressIndex = boss_count > 0 and (killed + 1) or 0
end

local function schedule_boss_progress_refresh()
    if boss_progress_pending then return end
    boss_progress_pending = true
    C_Timer.After(BOSS_PROGRESS_DELAY, refresh_boss_progress)
end

local context_frame = CreateFrame("Frame")

local CONTEXT_EVENTS = {
    "PLAYER_ENTERING_WORLD",
    "ZONE_CHANGED",
    "ZONE_CHANGED_INDOORS",
    "ZONE_CHANGED_NEW_AREA",
    "NEW_WMO_CHUNK",
    "CHALLENGE_MODE_START",
    "CHALLENGE_MODE_RESET",
    "CHALLENGE_MODE_COMPLETED",
}

local BOSS_EVENTS = {
    BOSS_KILL                = true,
    CRITERIA_UPDATE          = true,
    ENCOUNTER_END            = true,
    ENCOUNTER_START          = true,
    SCENARIO_CRITERIA_UPDATE = true,
    SCENARIO_UPDATE          = true,
}

local function on_context_event(self, event, arg1)
    if BOSS_EVENTS[event] then
        if event == "ENCOUNTER_START" then
            Context.isBossEncounter = true
            Context.encounterID = tonumber(arg1) or 0
        elseif event == "ENCOUNTER_END" then
            Context.isBossEncounter = false
            Context.encounterID = 0
        end
        schedule_boss_progress_refresh()
        return
    end
    local old_in_instance = Context.inInstance
    refresh_context()
    if event == "PLAYER_ENTERING_WORLD" then schedule_boss_progress_refresh() end
    fire_context_callbacks(event, old_in_instance)
end
context_frame:SetScript("OnEvent", on_context_event)

-- 모듈 활성화 상태에 맞춰 컨텍스트 이벤트 등록/해제 (설정 토글 / 로그인 시 호출)
function dodo.Encounter.ApplyContext()
    if dodo.Encounter.IsEnabled() then
        for _, event in ipairs(CONTEXT_EVENTS) do context_frame:RegisterEvent(event) end
        for event in pairs(BOSS_EVENTS) do context_frame:RegisterEvent(event) end
        local old_in_instance = Context.inInstance
        refresh_context()
        schedule_boss_progress_refresh()
        fire_context_callbacks("PLAYER_ENTERING_WORLD", old_in_instance)
    else
        context_frame:UnregisterAllEvents()
        fire_context_callbacks("APPLY", Context.inInstance)
    end
end

-- ==============================
-- 이벤트 핸들러
-- ==============================
local initFrame = CreateFrame("Frame")

local function on_event(self, event, arg1)
    if event == "PLAYER_LOGIN" then
        if dodoDB.enableEncounter == nil then dodoDB.enableEncounter = true end
        if dodo.Encounter.IsEnabled() then ensure_encounter_warnings() end
        dodo.Encounter.ApplyContext()
        self:UnregisterEvent("PLAYER_LOGIN")
    elseif event == "PLAYER_ENTERING_WORLD" then
        dodo.Encounter.ResetSpellMap()
    end
end

initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
initFrame:SetScript("OnEvent", on_event)

-- 파일 로드 시점에 컨텍스트 이벤트 등록 (dodoDB 는 의존 애드온 dodo 가 이미 로드함)
dodo.Encounter.ApplyContext()
