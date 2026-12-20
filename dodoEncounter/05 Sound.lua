-- ==============================
-- Inspired
-- ==============================
-- EXBOSS (https://www.curseforge.com/wow/addons/exboss)

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-doc-name, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

-- ==============================
-- 캐싱
-- ==============================
local C_EncounterEvents      = C_EncounterEvents
local CreateFrame            = CreateFrame
local GetSpecialization      = GetSpecialization
local GetSpecializationInfo  = GetSpecializationInfo
local PlaySoundFile          = PlaySoundFile
local UnitGroupRolesAssigned = UnitGroupRolesAssigned
local ipairs                 = ipairs
local select                 = select

-- ==============================
-- 기능 1: 로컬 상태 및 설정
-- ==============================
local SOUND_ROOT ="Interface\\AddOns\\dodo\\Media\\Sound\\Encounter\\"

---@class dodo.SoundData
---@field file    string 사운드 파일 경로
---@field channel string 재생 채널

---@alias dodo.SoundKey
---| "Adds"          # 쫄 소환
---| "AOE"           # 광역기
---| "CC"            # 군중 제어
---| "Dispel"       # 해제
---| "Dodge"         # 바닥 피하기
---| "Frontal"       # 전방
---| "Intermission"  # 사이페
---| "Interrupt"     # 차단
---| "Knockback"     # 넉백
---| "Marked"        # 대상 힐
---| "Phase"        # 페이즈 전환
---| "Pool"          # 바닥 유도
---| "Share"         # 같이 맞기
---| "Soak"          # 바닥 밟기
---| "Spread"        # 산개
---| "Tank"          # 탱커
---| "Wave"          # 파도

---@class dodo.EncounterEntry
---@field eventID integer
---@field role    dodo.EncounterRole
---@field sound   dodo.SoundKey|nil
---@field enable  boolean|nil

-- EncounterEventSoundTrigger:
--   0 = OnTextWarningShown  (미사용)
--   1 = OnTimelineEventFinished  (시전 시) ← 소리
--   2 = OnTimelineEventHighlight (미사용)
--
-- sound: edge-tts (ko-KR-SunHiNeural, 속도 +16%, 피치 +10Hz, 볼륨 +30%)
--   설치: python -m pip install edge-tts
--   생성: python -m edge_tts --voice ko-KR-SunHiNeural --rate=+16% --pitch=+10Hz --volume=+30% --text "바닥 피하기" --write-media Dodge.mp3
--   파일명 = SOUND_MAP 키, 문구 = 06 Text.lua SOUND_DEFAULT_TEXT
---@type table<dodo.SoundKey, dodo.SoundData>
local SOUND_MAP = {
    Adds         = { file = SOUND_ROOT .. "Adds.mp3",         channel = "Master" },
    AOE          = { file = SOUND_ROOT .. "AOE.mp3",          channel = "Master" },
    CC           = { file = SOUND_ROOT .. "CC.mp3",           channel = "Master" },
    Dispel       = { file = SOUND_ROOT .. "Dispel.mp3",      channel = "Master" },
    Dodge        = { file = SOUND_ROOT .. "Dodge.mp3",        channel = "Master" },
    Frontal      = { file = SOUND_ROOT .. "Frontal.mp3",      channel = "Master" },
    Intermission = { file = SOUND_ROOT .. "Intermission.mp3", channel = "Master" },
    Interrupt    = { file = SOUND_ROOT .. "Interrupt.mp3",    channel = "Master" },
    Knockback    = { file = SOUND_ROOT .. "Knockback.mp3",    channel = "Master" },
    Marked       = { file = SOUND_ROOT .. "Marked.mp3",       channel = "Master" },
    Phase        = { file = SOUND_ROOT .. "Phase.mp3",       channel = "Master" },
    Pool         = { file = SOUND_ROOT .. "Pool.mp3",         channel = "Master" },
    Share        = { file = SOUND_ROOT .. "Share.mp3",        channel = "Master" },
    Soak         = { file = SOUND_ROOT .. "Soak.mp3",         channel = "Master" },
    Spread       = { file = SOUND_ROOT .. "Spread.mp3",       channel = "Master" },
    Tank         = { file = SOUND_ROOT .. "Tank.mp3",         channel = "Master" },
    Wave         = { file = SOUND_ROOT .. "Wave.mp3",         channel = "Master" },
}

---@type dodo.EncounterEntry[]|nil
local current_events = nil
local applied_eids   = {}   -- 실제 적용한 encounterEventID 목록 (해제용)

-- ==============================
-- 기능 2: 소리 적용/해제
-- ==============================
local function get_sound(key)
    if not key then return nil end
    local mapped = dodoDB and dodoDB["soundEncounter" .. key]
    if mapped == "none" then return nil end
    return SOUND_MAP[mapped or key]
end

---@return nil
local function clear_sounds()
    if not (C_EncounterEvents and C_EncounterEvents.SetEventSound) then return end
    if not current_events then return end
    local et = EncounterTimeline
    if et then et:UnregisterEvent("ENCOUNTER_TIMELINE_STATE_UPDATED") end
    for _, eid in ipairs(applied_eids) do
        C_EncounterEvents.SetEventSound(eid, 0, nil)
        C_EncounterEvents.SetEventSound(eid, 1, nil)
        C_EncounterEvents.SetEventSound(eid, 2, nil)
    end
    if et then et:RegisterEvent("ENCOUNTER_TIMELINE_STATE_UPDATED") end
    applied_eids   = {}
    current_events = nil
end

---@return nil
local function apply_sounds()
    clear_sounds()
    if not dodo.Encounter.IsEnabled() then return end
    if dodoDB.enableEncounterSound == false then return end
    if not (C_EncounterEvents and C_EncounterEvents.SetEventSound) then return end

    local Context = dodo.Encounter.Context
    if not Context.inInstance or (Context.instanceType ~= "party" and Context.instanceType ~= "raid") then return end

    local all_events = dodo.Encounter.GetDungeonEvents(Context.instanceID)
    if not all_events then return end

    local raw_role = UnitGroupRolesAssigned("player")
    local role = raw_role
    local spec_role = nil
    if role == "NONE" then
        local si = GetSpecialization()
        if si then _, _, _, _, spec_role = GetSpecializationInfo(si) end
        role = spec_role or role
    end
    local is_dps = (role == "DAMAGER")

    local spell_map = dodo.Encounter.GetSpellMap()

    local et = EncounterTimeline
    if et then et:UnregisterEvent("ENCOUNTER_TIMELINE_STATE_UPDATED") end
    applied_eids = {}
    for _, entry in ipairs(all_events) do
        local eids = entry.eventID and { entry.eventID }
            or (entry.spellID and spell_map[entry.spellID])
        if eids then
            local sound1 = get_sound(entry.sound or entry.role)
            if is_dps and entry.role == "Tank" then sound1 = nil end
            for _, encounter_eid in ipairs(eids) do
                C_EncounterEvents.SetEventSound(encounter_eid, 0, nil)
                C_EncounterEvents.SetEventSound(encounter_eid, 1, sound1)
                C_EncounterEvents.SetEventSound(encounter_eid, 2, nil)
                applied_eids[#applied_eids + 1] = encounter_eid
            end
        end
    end
    if et then et:RegisterEvent("ENCOUNTER_TIMELINE_STATE_UPDATED") end
    current_events = all_events
end

dodo.EncounterApplySounds = apply_sounds

dodo.EncounterPlaySoundKey = function(key)
    if not key or key == "none" then return end
    local s = SOUND_MAP[key]
    if s then PlaySoundFile(s.file, s.channel) end
end

-- 쫄 스킬용: 소리 알림 설정 + 사용자 소리 교체(soundEncounter<키>)를 적용해 재생 (보스는 get_sound → SetEventSound)
function dodo.Encounter.PlaySound(key)
    if not dodo.Encounter.IsEnabled() then return end
    if dodoDB.enableEncounterSound == false then return end
    local s = get_sound(key)
    if s then PlaySoundFile(s.file, s.channel) end
end

-- ==============================
-- 이벤트 핸들러
-- ==============================
local sound_frame = CreateFrame("Frame")

---@param self Frame
---@param event string
---@param arg1  any
local function on_event(self, event, arg1)
    if event == "PLAYER_LOGIN" then
        if dodoDB.enableEncounterSound == nil then dodoDB.enableEncounterSound = true end
        local D = dodo.EC_DEFAULTS or {}
        for k, v in pairs(D) do
            if k:sub(1, 14) == "soundEncounter" and dodoDB[k] == nil then dodoDB[k] = v end
        end
        self:UnregisterEvent("PLAYER_LOGIN")
    elseif event == "PLAYER_ENTERING_WORLD" then
        apply_sounds()
    end
end

sound_frame:RegisterEvent("PLAYER_LOGIN")
sound_frame:RegisterEvent("PLAYER_ENTERING_WORLD")
sound_frame:SetScript("OnEvent", on_event)

