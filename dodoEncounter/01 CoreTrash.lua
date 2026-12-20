-- ==============================
-- Inspired
-- ==============================
-- EXBOSS (https://www.curseforge.com/wow/addons/exboss) TrashCD
-- 기반: 설정/컨텍스트 연결 · 데이터 접근 · 추론 규칙

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

dodo.Encounter.TrashCD = dodo.Encounter.TrashCD or {}
local TrashCD = dodo.Encounter.TrashCD

-- ==============================
-- [Core]
-- ==============================
do
local print = print
local rawset = rawset
local setmetatable = setmetatable
local tostring = tostring

TrashCD.Context = dodo.Encounter.Context -- 공통 컨텍스트는 01 CoreBoss 가 갱신
-- debug 는 대리 필드: /run dodo.Encounter.TrashCD.debug = true/false 하면 채팅창에 상태 안내 (읽기는 그대로 TrashCD.debug)
local _col = "|c" .. ((dodo.Colors and dodo.Colors.CharacterFrame and dodo.Colors.CharacterFrame.Enchant and dodo.Colors.CharacterFrame.Enchant.hex) or "ff00ff96")
local debug_on = false
setmetatable(TrashCD, {
    __index = function(_, key)
        if key == "debug" then return debug_on end
    end,
    __newindex = function(t, key, value)
        if key ~= "debug" then
            rawset(t, key, value)
            return
        end
        debug_on = value == true
        if debug_on then
            print("[" .. _col .. "dodo|r] 전투 데이터 수집 |cff00ff00켜짐|r - 우두머리 타임라인과 쫄CD를 기록합니다. (/reload 시 저장)")
        else
            print("[" .. _col .. "dodo|r] 전투 데이터 수집 |cffff0000꺼짐|r")
        end
    end,
})

-- 설정 기본값 (설정창은 추후 구현: dodoDB 값이 있으면 그것을, 없으면 이 값을 사용)
TrashCD.DEFAULTS = {
    enableEncounterTrashCD            = true,
    useEncounterTrashCDKeepReady      = true,  -- CD가 끝난 뒤에도 "준비됨" 아이콘 유지
    encounterTrashCDKeepReadySeconds  = 10,    -- 준비됨 유지 시간 (0 = 계속 유지)
    encounterTrashCDSide              = "left", -- 이름표 아이콘이 늘어나는 방향
    useEncounterTrashCDVoice          = false, -- 음성 알림 (음성 기능 연결 전까지 꺼둠)
    useEncounterTrashCDSound          = true,  -- 소리 알림 (예상 시전 시각)
    useEncounterTrashCDText           = true,  -- 문구 알림 (시전 5초 전)
    useEncounterTrashCDHideTankEvent  = false, -- 탱커 전용 이벤트를 비탱커 역할에서 숨김
    encounterTrashCDIconSize          = 26,    -- 이름표 아이콘 크기
    encounterTrashCDIconOffsetX       = 4,     -- 이름표 기준 가로 보정
    encounterTrashCDIconOffsetY       = 0,     -- 이름표 기준 세로 보정
    encounterTrashCDIconSpacing       = 1,     -- 아이콘 간격
    encounterTrashCDIconSort          = "fixed", -- 아이콘 순서: "time" 남은 시간 오름차순 / "fixed" 스킬별 고정 위치
}

function TrashCD.Get(key)
    local value = dodoDB[key]
    if value == nil then return TrashCD.DEFAULTS[key] end
    return value
end

function TrashCD.IsEnabled()
    return TrashCD.Get("enableEncounterTrashCD") ~= false and dodo.Encounter.IsEnabled()
end

-- 디버그 로그는 채팅 대신 dodoEncounterDumpDB.trashDebug 에 줄 단위로 저장
-- (/reload 또는 로그아웃 때 WTF\...\SavedVariables\dodoEncounter.lua 에 기록: 시각 / GetTime / 내용)
-- 인스턴스 한 번 = 로그 한 벌: trashDebug(이번) / trashDebugPrev(직전). 인스턴스 밖에서는 기록 안 함
local DEBUG_LOG_MAX = 50000 -- 이상 반복 대비 안전 상한 (37분 던전 약 13,500줄)
local DEBUG_LOG_TRIM = 5000 -- 가득 차면 오래된 줄을 이만큼 버림
local DEBUG_RUN_ROTATE_MIN = 500 -- 쐐기 시작 때 이보다 짧은 로그(돌 넣기 전)는 그대로 이어 씀
local debug_session_started = false

function TrashCD.DebugPrint(msg)
    if not TrashCD.debug then return end
    local Context = TrashCD.Context
    if not Context.inInstance then return end
    dodoEncounterDumpDB = dodoEncounterDumpDB or {}
    local db = dodoEncounterDumpDB
    local log = db.trashDebug
    -- trashDebugRun 은 저장됨: 던전 안 /reload·재접속은 이어 쓰고, 나갔다 들어오면 새 로그
    if type(log) ~= "table" or db.trashDebugRun ~= Context.instanceID then
        if type(log) == "table" and #log > 0 then db.trashDebugPrev = log end
        log = {}
        db.trashDebug = log
        db.trashDebugRun = Context.instanceID
        debug_session_started = false
    end
    local n = #log
    if n >= DEBUG_LOG_MAX then
        for i = 1, n - DEBUG_LOG_TRIM do log[i] = log[i + DEBUG_LOG_TRIM] end
        for i = n - DEBUG_LOG_TRIM + 1, n do log[i] = nil end
        n = n - DEBUG_LOG_TRIM
    end
    if not debug_session_started then
        debug_session_started = true
        n = n + 1
        log[n] = "=== " .. date("%Y-%m-%d %H:%M:%S") .. " ==="
    end
    log[n + 1] = string.format("%s %.1f %s", date("%H:%M:%S"), GetTime(), tostring(msg))
end

-- 컨텍스트(던전 진입/이탈, 쐐기 시작 등)가 바뀔 때 01 CoreBoss 가 호출
local function on_context_changed(event, old_in_instance)
    local Context = TrashCD.Context
    local db = dodoEncounterDumpDB
    if db and (not Context.inInstance
        or (event == "CHALLENGE_MODE_START" and db.trashDebug and #db.trashDebug > DEBUG_RUN_ROTATE_MIN)) then
        db.trashDebugRun = nil -- 다음 기록 때 새 로그 시작
    end
    local population = TrashCD.Population
    if population then
        if old_in_instance ~= Context.inInstance then
            population.OnInstanceChanged(Context.inInstance, old_in_instance)
        else
            population.SyncContext()
        end
        if event == "CHALLENGE_MODE_START" then population.OnMythicPlusRunStart() end
    end
    if TrashCD.State then TrashCD.State.UpdatePoll() end
    if TrashCD.OnContextChanged then TrashCD.OnContextChanged(event) end
end
dodo.Encounter.RegisterContextCallback(on_context_changed)

-- 설정창 연결용: 활성 상태가 바뀌면 컨텍스트를 다시 적용
dodo.EncounterApplyTrashCD = dodo.Encounter.ApplyContext
end

-- ==============================
-- [DataAPI]
-- ==============================
do

local Data = {}
TrashCD.Data = Data

-- ==============================
-- 캐싱
-- ==============================
local C_Map = C_Map
local C_Spell = C_Spell
local math_abs = math.abs
local next = next
local pairs = pairs
local string_gmatch = string.gmatch
local tonumber = tonumber
local tostring = tostring
local type = type

local Context = TrashCD.Context

local area_name_by_id = {}
local wmo_area_ids_by_name

function Data.GetCurrentZoneText()
    return Context.zoneText
end

-- ==============================
-- 데이터 루트 (03 DataTrash.lua)
-- ==============================
-- 인스턴스 ID → npcID → 몹 (식별 특징 + spells)
function Data.GetMobDataRoot()
    return dodo.Encounter.TrashData or {}
end

-- 던전 하나의 몹 목록 (배열, npcID 오름차순): 로드 후 변하지 않는 자료라 던전마다 1회만 만들어 캐시
local mob_list_by_instance = {}

function Data.GetMobList(instanceID)
    local id = tonumber(instanceID)
    local list = mob_list_by_instance[id]
    if list then return list end
    list = {}
    for _, mob in pairs(Data.GetMobDataRoot()[id] or {}) do list[#list + 1] = mob end
    table.sort(list, function(a, b) return a.npcID < b.npcID end)
    mob_list_by_instance[id] = list
    return list
end

-- ==============================
-- 지역 판별
-- ==============================
function Data.GetAreaInfoName(areaID)
    local id = tonumber(areaID)
    if not id or id <= 0 then return "" end
    if area_name_by_id[id] ~= nil then return area_name_by_id[id] end
    local name = tostring(C_Map.GetAreaInfo(id) or "")
    area_name_by_id[id] = name
    return name
end

-- WMOAreaTable 과 C_Map 지역표는 서로 다른 ID 체계.
-- Excel 에서 내보낸 모든 언어의 이름을 WMO ID 로 역조회 (한 언어만 맞아도 통과)
local function get_wmo_area_ids_by_name()
    if wmo_area_ids_by_name then return wmo_area_ids_by_name end
    local out = {}
    local names_by_id = dodo.Encounter.TrashWMOAreaNames
    for raw_id, name_set in pairs(type(names_by_id) == "table" and names_by_id or {}) do
        local area_id = tonumber(raw_id)
        if area_id and type(name_set) == "table" then
            for _, name in pairs(name_set) do
                if name ~= "" then
                    out[name] = out[name] or {}
                    out[name][area_id] = true
                end
            end
        end
    end
    wmo_area_ids_by_name = out
    return out
end

function Data.GetCurrentWMOAreaSet()
    local zone_text = Context.zoneText
    if zone_text == "" then return {} end
    return get_wmo_area_ids_by_name()[zone_text] or {}
end

function Data.IsCurrentPlacementID(id)
    local n = tonumber(id)
    if not n or n <= 0 then return false end
    if Context.mapID > 0 and Context.mapID == n then return true end
    if Context.zoneText == "" then return false end
    local area_name = Data.GetAreaInfoName(n)
    return area_name ~= "" and area_name == Context.zoneText
end

function Data.IsCurrentPlacementSetAllowed(mapSet)
    if type(mapSet) ~= "table" then return true end
    if Context.mapID <= 0 and Context.zoneText == "" then return true end
    for id in pairs(mapSet) do
        if Data.IsCurrentPlacementID(id) then return true end
    end
    return false
end

function Data.IsCurrentMapIDSetAllowed(mapSet)
    if type(mapSet) ~= "table" then return true end
    return Context.mapID > 0 and mapSet[Context.mapID] == true
end

function Data.IsCurrentMinimapAreaSetAllowed(areaSet)
    if type(areaSet) ~= "table" then return true end
    if Context.zoneText == "" then return false end
    for area_id in pairs(areaSet) do
        local area_name = Data.GetAreaInfoName(area_id)
        if area_name ~= "" and area_name == Context.zoneText then return true end
    end
    return false
end

function Data.IsCurrentWMOAreaSetAllowed(areaSet)
    if type(areaSet) ~= "table" then return true end
    local current_set = Data.GetCurrentWMOAreaSet()
    for area_id in pairs(areaSet) do
        if current_set[tonumber(area_id)] == true then return true end
    end
    return false
end

-- TrashData 의 키는 인스턴스 ID (GetInstanceInfo 8번째, 03 DataBoss 의 BossData 키와 동일)
-- TrashData 에 있는 던전(현재 시즌)일 때만 값을 돌려줌
function Data.GetCurrentTrashMapID()
    local instance_id = Context.instanceID
    if instance_id > 0 and type(Data.GetMobDataRoot()[instance_id]) == "table" then return instance_id end
    return nil
end

-- ==============================
-- 주문 정보
-- ==============================
function Data.GetSpellNameSafe(spellID)
    local sid = tonumber(spellID)
    if not sid then return nil end
    local name = C_Spell.GetSpellName(sid)
    return type(name) == "string" and name ~= "" and name or nil
end

function Data.GetSpellIconSafe(spellID)
    local sid = tonumber(spellID)
    if not sid then return nil end
    local info = C_Spell.GetSpellInfo(sid)
    return type(info) == "table" and info.iconID or nil
end

-- ==============================
-- 지속시간 / 몹 데이터 헬퍼 (InferenceRules / Layer1 / Layer2 / Calibration 공용)
-- ==============================
local function append_duration_values(out, value)
    if type(out) ~= "table" then return end
    if type(value) == "table" then
        for _, item in pairs(value) do append_duration_values(out, item) end
        return
    end
    if type(value) == "string" then
        for item in string_gmatch(value, "[^,;/|%s]+") do append_duration_values(out, item) end
        return
    end
    local n = tonumber(value)
    if n and n > 0 then
        for i = 1, #out do
            if math_abs(out[i] - n) <= 0.001 then return end
        end
        out[#out + 1] = n
    end
end
Data.AppendDurationValues = append_duration_values

function Data.GetCastTimeCandidates(spellData)
    local out = {}
    if type(spellData) ~= "table" then return out end
    append_duration_values(out, spellData.castTime)
    append_duration_values(out, spellData.castTimeExtra)
    return out
end

function Data.GetChannelTimeCandidates(spellData)
    local out = {}
    if type(spellData) ~= "table" then return out end
    append_duration_values(out, spellData.channelTime)
    append_duration_values(out, spellData.channelDuration)
    append_duration_values(out, spellData.channelTimeSet)
    return out
end

local function has_positive_duration_value(value)
    if type(value) == "table" then
        for _, item in pairs(value) do
            if has_positive_duration_value(item) then return true end
        end
        return false
    end
    if type(value) == "string" then
        for item in string_gmatch(value, "[^,;/|%s]+") do
            if (tonumber(item) or 0) > 0 then return true end
        end
        return false
    end
    return (tonumber(value) or 0) > 0
end
Data.HasPositiveDurationValue = has_positive_duration_value

-- 몹 하나 (식별 특징 + spells). CD 를 추적하지 않는 몹은 spells 가 없음
function Data.GetMobCDData(mapID, npcID)
    local mobs = Data.GetMobDataRoot()[tonumber(mapID)]
    return mobs and mobs[tonumber(npcID)] or nil
end

end

-- ==============================
-- [InferenceRules]
-- ==============================
do

local Rules = {}
TrashCD.InferenceRules = Rules

-- ==============================
-- 캐싱
-- ==============================
local pairs = pairs
local tonumber = tonumber
local tostring = tostring
local type = type

local default_layer1 = {}
local default_layer2 = {}
local defaults_built = false

-- ==============================
-- 규칙 정규화
-- ==============================
local function normalize_optional_boolean(value)
    if type(value) == "boolean" then return value end
    return nil
end

local function normalize_layer1_rule(rule)
    rule = type(rule) == "table" and rule or {}
    return {
        level = rule.level,
        power = rule.power,
        nonElite = rule.nonElite == true,
        isLieutenant = normalize_optional_boolean(rule.isLieutenant),
        hasCreatureFamily = normalize_optional_boolean(rule.hasCreatureFamily),
        coPresenceNPCIDs = type(rule.coPresenceNPCIDs) == "table" and rule.coPresenceNPCIDs or nil,
        hasCastSpell = rule.hasCastSpell == true,
        hasChannelSpell = rule.hasChannelSpell == true,
        cannotInterrupt = rule.cannotInterrupt == true,
        bossStages = tostring(rule.bossStages or rule.bossStage or rule.boss or ""),
    }
end

local function normalize_layer2_rule(rule)
    rule = type(rule) == "table" and rule or {}
    return {
        castRules = {},
        channelRules = {},
        firstCastRules = {},
        preCombatChanneling = rule.preCombatChanneling == true,
        noObservedCastExpected = rule.noObservedCastExpected == true,
        canCastSuccess = rule.canCastSuccess == true,
        canCastInterrupt = rule.canCastInterrupt == true,
        canChannelSuccess = rule.canChannelSuccess == true,
        canCastIntoChannel = rule.canCastIntoChannel == true,
    }
end

local function parse_duration_set(raw)
    if type(raw) ~= "string" or raw == "" then return {} end
    local out = {}
    for token in raw:gmatch("[0-9%.]+") do
        local value = tonumber(token)
        if value and value > 0 then out[#out + 1] = value end
    end
    return out
end

local function append_rule_duration(list, kind, duration, tolerance, first)
    if type(list) ~= "table" then return end
    duration = tonumber(duration)
    if not duration or duration <= 0 then return end
    for i = 1, #list do
        local row = list[i]
        if type(row) == "table"
            and tostring(row.kind or "") == tostring(kind or "")
            and tonumber(row.duration) == duration
            and (first == nil or tonumber(row.first) == tonumber(first)) then
            return
        end
    end
    list[#list + 1] = {
        kind = kind,
        duration = duration,
        tolerance = tolerance,
        first = first,
    }
end

-- ==============================
-- 기본 규칙 생성 (몹 데이터: 식별 특징 + 스킬 타이밍)
-- TrashData[인스턴스 ID][npcID] 의 특징 필드는 L1 규칙, 특징 + spells 는 L2 규칙의 재료
-- ==============================
local function build_default_layer1()
    local out = {}
    for map_id, mobs in pairs(TrashCD.Data.GetMobDataRoot()) do
        out[map_id] = {}
        for npc_id, mob in pairs(mobs) do out[map_id][npc_id] = normalize_layer1_rule(mob) end
    end
    return out
end

local function build_default_layer2()
    local Data = TrashCD.Data
    local out = {}
    for map_id, mobs in pairs(Data.GetMobDataRoot()) do
        out[map_id] = {}
        for npc_id, mob in pairs(mobs) do
            local entry = normalize_layer2_rule({})
            out[map_id][npc_id] = entry

            -- 특징 필드에서
            local cast_set = parse_duration_set(mob.castTimeSet)
            for j = 1, #cast_set do
                append_rule_duration(entry.castRules, "cast", cast_set[j], 0.20, nil)
            end
            local channel_set = parse_duration_set(mob.channelTimeSet)
            for j = 1, #channel_set do
                append_rule_duration(entry.channelRules, "channel", channel_set[j], 0.20, nil)
            end
            if mob.preCombatChanneling == true then entry.preCombatChanneling = true end
            if mob.noCastSkill == true and mob.hasCastSpell ~= true and mob.hasChannelSpell ~= true then
                entry.noObservedCastExpected = true
            end
            if mob.hasCastSpell == true then
                entry.canCastSuccess = true
                if mob.cannotInterrupt ~= true then entry.canCastInterrupt = true end
            end
            if mob.hasChannelSpell == true then entry.canChannelSuccess = true end
            if mob.hasCastSpell == true and mob.hasChannelSpell == true then entry.canCastIntoChannel = true end

            -- 스킬 타이밍(spells)에서
            for _, spell_row in pairs(mob.spells or {}) do
                local first = tonumber(spell_row.first)
                local cast_times = Data.GetCastTimeCandidates(spell_row)
                local channel_times = Data.GetChannelTimeCandidates(spell_row)
                if #cast_times > 0 then
                    for cast_index = 1, #cast_times do
                        local cast_time = cast_times[cast_index]
                        append_rule_duration(entry.castRules, "cast", cast_time, 0.20, nil)
                        if first and first > 0 then
                            append_rule_duration(entry.firstCastRules, "cast", cast_time, 2.0, first)
                        end
                    end
                    entry.canCastSuccess = true
                    if entry.canCastInterrupt ~= true then entry.canCastInterrupt = true end
                end
                if #channel_times > 0 then
                    for channel_index = 1, #channel_times do
                        append_rule_duration(entry.channelRules, "channel", channel_times[channel_index], 0.20, nil)
                    end
                    entry.canChannelSuccess = true
                end
                if #cast_times > 0 and #channel_times > 0 then entry.canCastIntoChannel = true end
            end
        end
    end
    return out
end

local function ensure_defaults()
    if defaults_built then return end
    default_layer1 = build_default_layer1()
    default_layer2 = build_default_layer2()
    defaults_built = true
end

-- ==============================
-- 조회
-- ==============================
function Rules.GetLayer1Rule(mapID, npcID)
    ensure_defaults()
    local map_row = default_layer1[tonumber(mapID)]
    local npc_row = type(map_row) == "table" and map_row[tonumber(npcID)] or nil
    return type(npc_row) == "table" and npc_row or nil
end

function Rules.GetLayer2Rule(mapID, npcID)
    ensure_defaults()
    local map_row = default_layer2[tonumber(mapID)]
    local npc_row = type(map_row) == "table" and map_row[tonumber(npcID)] or nil
    return type(npc_row) == "table" and npc_row or nil
end
end
