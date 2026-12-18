-- ==============================
-- Inspired
-- ==============================
-- EXBOSS (https://www.curseforge.com/wow/addons/exboss) TrashCD
-- CD 계산: 타이머 메타 · 로컬 타이머 · 출력 · 일정 보정

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

dodo.Encounter.TrashCD = dodo.Encounter.TrashCD or {}
local TrashCD = dodo.Encounter.TrashCD

-- ==============================
-- [RuntimeConfig]
-- ==============================
do

local RuntimeConfig = {}
TrashCD.RuntimeConfig = RuntimeConfig

-- 쫄 CD 를 끄는 우두머리 전투 ID
local DISABLED_BOSS_ENCOUNTER_IDS = {
    [2001] = true,
}

-- ==============================
-- 캐싱
-- ==============================
local GetSpecialization = GetSpecialization
local GetSpecializationRole = GetSpecializationRole
local next = next
local tonumber = tonumber
local tostring = tostring
local type = type

local Context = TrashCD.Context

-- 탱커 전용 스킬(자료의 role) 판별용 문자열
local TANK_ROLE = "Tank"

-- ==============================
-- 우두머리 전투 중 비활성
-- ==============================
function RuntimeConfig.IsDisabledInBossEncounter(encounterID)
    local id = tonumber(encounterID)
    return id ~= nil and DISABLED_BOSS_ENCOUNTER_IDS[id] == true
end

function RuntimeConfig.IsDisabledInCurrentEncounter()
    if Context.isBossEncounter and RuntimeConfig.IsDisabledInBossEncounter(Context.encounterID) then
        return true
    end
    return false
end

-- ==============================
-- 역할 필터: 표시 시점에만 판단 (설정 값은 바꾸지 않음)
-- ==============================
function RuntimeConfig.ShouldSuppressEventForCurrentRole(spellData)
    if TrashCD.Get("useEncounterTrashCDHideTankEvent") ~= true then return false end
    if type(spellData) ~= "table" or spellData.role ~= TANK_ROLE then return false end
    local spec_index = GetSpecialization()
    local player_role = spec_index and GetSpecializationRole(spec_index) or nil
    return player_role ~= nil and player_role ~= "TANK"
end

function RuntimeConfig.IsRuntimeSpellAllowedForCurrentRole(runtime, spellID)
    local map_id = tonumber(runtime and runtime.matchedMapID)
    local npc_id = tonumber(runtime and runtime.matchedNPCID)
    local sid = tonumber(spellID)
    if not (map_id and npc_id and sid) then return true end
    local mob_data = TrashCD.Data.GetMobCDData(map_id, npc_id)
    local spell_data = mob_data and type(mob_data.spells) == "table" and mob_data.spells[sid] or nil
    return RuntimeConfig.ShouldSuppressEventForCurrentRole(spell_data) ~= true
end

-- ==============================
-- 타이머 메타 생성 (이름표 아이콘 전용)
-- 스킬별 설정은 자료(TrashData 스킬)의 필드를 그대로 사용: enable = false 인 스킬은 표시하지 않음
-- ==============================
function RuntimeConfig.BuildResolvedMeta(runtime, mobData, spellData, fallbackIconFileID)
    if type(runtime) ~= "table" or type(mobData) ~= "table" or type(spellData) ~= "table" then return nil end
    if RuntimeConfig.IsDisabledInCurrentEncounter() then return nil end
    if not TrashCD.IsEnabled() then return nil end

    local Data = TrashCD.Data
    local map_id = tonumber(runtime.matchedMapID) or tonumber(mobData.instanceID)
    local npc_id = tonumber(runtime.matchedNPCID) or tonumber(mobData.npcID)
    local spell_id = tonumber(spellData.spellID)
    if not (map_id and npc_id and spell_id) then return nil end

    if spellData.enable == false then return nil end
    if RuntimeConfig.ShouldSuppressEventForCurrentRole(spellData) then return nil end

    -- 주문 이름은 클라이언트 언어로 (자료의 이름은 중국어)
    local display_name = Data.GetSpellNameSafe(spell_id) or tostring(spell_id)

    return {
        mapID = map_id,
        npcID = npc_id,
        spellID = spell_id,
        displayName = display_name,
        showNameplate = true,
        sound = spellData.sound,
        text = spellData.text,
        nameplateSide = TrashCD.Get("encounterTrashCDSide") == "right" and "right" or "left",
        iconFileID = tonumber(spellData.iconFileID) or tonumber(fallbackIconFileID)
            or Data.GetSpellIconSafe(spell_id) or 136243,
    }
end

-- ==============================
-- 설정 변경 리비전: 값이 바뀌면 올려서 일정을 다시 계산하게 함 (설정창 연결 시 사용)
-- ==============================
local config_revision = 0

function RuntimeConfig.GetConfigRevision()
    return config_revision
end

function RuntimeConfig.BumpConfigRevision()
    config_revision = config_revision + 1
end
end

-- ==============================
-- [Timer]
-- ==============================
do

local Timer = {}
TrashCD.Timer = Timer

local TICK_INTERVAL = 0.10
local FIXED_TIMELINE_MARGIN = 0.20

-- ==============================
-- 캐싱
-- ==============================
local CreateFrame = CreateFrame
local GetTime = GetTime
local math_abs = math.abs
local math_floor = math.floor
local math_max = math.max
local pairs = pairs
local table_sort = table.sort
local tonumber = tonumber
local tostring = tostring
local type = type
local wipe = wipe

local active = {} -- timerID → timer
local next_timer_id = 1

local TEXT_LEAD = 5       -- 시전 몇 초 전부터 문구를 띄울지 (우두머리 타임라인 문구와 같음)

-- ==============================
-- 헬퍼
-- ==============================
local function notify_changed(runtime)
    if TrashCD.OnTimerChanged then TrashCD.OnTimerChanged(runtime) end
end

-- 문구/소리 (보스와 같은 표시: 06 Text 행, 05 Sound 소리 / 쫄 타이머는 이름표 관측으로 만들어짐)
-- 같은 스킬이 여러 마리면 문구 행(key = textKey)을 공유: 다른 타이머가 아직 표시 중이면 행을 유지
local function hide_text(timer)
    if timer.textShown ~= true then return end
    timer.textShown = false
    for _, other in pairs(active) do
        if other ~= timer and other.textKey == timer.textKey and other.textShown == true then return end
    end
    if dodo.Encounter.HideTextAlert then dodo.Encounter.HideTextAlert(timer.textKey) end
end

local function show_text(timer, remaining)
    if timer.alertText == nil and timer.alertSound == nil then return end
    if TrashCD.Get("useEncounterTrashCDText") ~= true then return end
    if not dodo.Encounter.ShowTextAlert then return end
    timer.textShown = true
    if TrashCD.debug then TrashCD.DebugPrint(string.format("text-show spell=%s remaining=%.1f", tostring(timer.spellID), remaining)) end
    dodo.Encounter.ShowTextAlert(timer.textKey, timer.iconFileID, timer.alertText, timer.alertSound, timer.role, remaining)
end

local function remove_timer(timer_id)
    local timer = active[timer_id]
    if not timer then return end
    hide_text(timer)
    if type(timer.trashRuntime) == "table" and tonumber(timer.spellID) then
        local by_spell = type(timer.trashRuntime.localTimerIDsBySpellID) == "table"
            and timer.trashRuntime.localTimerIDsBySpellID or nil
        if by_spell then by_spell[tonumber(timer.spellID)] = nil end
    end
    active[timer_id] = nil
end

local function get_fixed_combat_timeline_step(spell_data)
    local seq = type(spell_data) == "table" and type(spell_data.cd) == "table" and spell_data.cd or nil
    local step = seq and tonumber(seq[1]) or nil
    if step and step > 0 then return step end
    return nil
end

local function reset_timer_for_next_fixed_combat_timeline(timer, next_at, now)
    local delay = math_max(0.1, next_at - now)
    timer.baseCastTime = next_at
    timer.castTime = next_at
    timer.duration = math_max(delay, 30)
    timer.trashIconStartTime = now
    timer.trashIconDuration = delay
    timer.castFired = false
    timer.trashReadyAt = nil
end

-- 고정 전투 타임라인 주문: 만기가 되면 다음 주기로 넘겨서 계속 표시
local function advance_fixed_combat_timeline(timer, now)
    if type(timer) ~= "table" or timer.trashFixedCombatTimeline ~= true then return false end
    local step = get_fixed_combat_timeline_step(timer.trashSpellData)
    if not step then return false end
    local spell_id = tonumber(timer.spellID)
    local scheduled_at = tonumber(timer.castTime) or now
    local next_at = scheduled_at + step
    while next_at <= now + FIXED_TIMELINE_MARGIN do
        next_at = next_at + step
    end
    reset_timer_for_next_fixed_combat_timeline(timer, next_at, now)

    local runtime = type(timer.trashRuntime) == "table" and timer.trashRuntime or nil
    if runtime and spell_id then
        runtime.nextSpellStartAt = runtime.nextSpellStartAt or {}
        runtime.nextSpellAnchorAt = runtime.nextSpellAnchorAt or {}
        runtime.nextSpellStartAt[spell_id] = next_at
        runtime.nextSpellAnchorAt[spell_id] = tonumber(runtime.defaultAnchorAt) or tonumber(runtime.engagedAt) or now
    end
    return true
end

-- ==============================
-- 틱 (AnimationGroup 루프: 타이머가 있을 때만 재생)
-- ==============================
local tick_ticker

-- 준비 상태 유지: 설정 시간이 지나면 제거
local function keep_ready_or_remove(timer_id, timer, now)
    if TrashCD.Get("useEncounterTrashCDKeepReady") ~= true then
        remove_timer(timer_id)
        return true
    end
    local hide_after = math_max(0, tonumber(TrashCD.Get("encounterTrashCDKeepReadySeconds")) or 0)
    if hide_after > 0 and (now - timer.trashReadyAt) >= hide_after then
        remove_timer(timer_id)
        return true
    end
    return false
end

local function tick()
    local now = GetTime()
    local has_timer = false
    for timer_id, timer in pairs(active) do
        local runtime = timer.trashRuntime
        if timer.trashReadyAt ~= nil then
            -- 준비 완료 후 유지 중
            timer.castTime = now
            if keep_ready_or_remove(timer_id, timer, now) then
                notify_changed(runtime)
            else
                has_timer = true
            end
        elseif now >= timer.castTime then
            hide_text(timer) -- 소리는 실제 시전 시작 때 (Output.PlayRuntimeCastStartVoice)
            timer.castFired = true
            if advance_fixed_combat_timeline(timer, now) then
                has_timer = true
            else
                timer.trashReadyAt = timer.trashReadyAt or now
                timer.castTime = now
                if not keep_ready_or_remove(timer_id, timer, now) then has_timer = true end
            end
            notify_changed(runtime)
        else
            has_timer = true
            local remaining = timer.castTime - now
            if remaining > TEXT_LEAD then
                if timer.textShown == true then hide_text(timer) end
            elseif timer.textShown ~= true then
                show_text(timer, remaining)
            end
        end
    end
    if not has_timer then tick_ticker:Stop() end
end

local tick_frame = CreateFrame("Frame")
tick_ticker = tick_frame:CreateAnimationGroup()
tick_ticker:SetLooping("REPEAT")
tick_ticker:CreateAnimation("Animation"):SetDuration(TICK_INTERVAL)
tick_ticker:SetScript("OnLoop", tick)

local function ensure_ticker()
    if not tick_ticker:IsPlaying() then tick_ticker:Play() end
end

-- ==============================
-- 공개 API
-- ==============================
function Timer.Register(runtime, mobData, spellData, remaining, meta)
    if type(runtime) ~= "table" or type(mobData) ~= "table" or type(spellData) ~= "table" or type(meta) ~= "table" then
        return nil
    end
    local delay = tonumber(remaining)
    local spell_id = tonumber(spellData.spellID)
    if not delay or delay <= 0 or not spell_id then return nil end

    runtime.localTimerIDsBySpellID = runtime.localTimerIDsBySpellID or {}
    local now = GetTime()
    local timer_id = tonumber(runtime.localTimerIDsBySpellID[spell_id])
    local timer = timer_id and active[timer_id] or nil
    local is_new_timer = type(timer) ~= "table"

    if is_new_timer then
        timer_id = next_timer_id
        next_timer_id = timer_id + 1
        timer = {
            id = timer_id,
            spellID = spell_id,
            castFired = false,
        }
        active[timer_id] = timer
        runtime.localTimerIDsBySpellID[spell_id] = timer_id
    end

    local new_cast_time = now + delay
    local old_cast_time = tonumber(timer.castTime)
    local old_icon_start_time = tonumber(timer.trashIconStartTime)
    local reset_icon_cooldown = is_new_timer
        or old_icon_start_time == nil
        or timer.castFired == true
        or timer.trashReadyAt ~= nil
        or old_cast_time == nil
        or math_abs(new_cast_time - old_cast_time) > 0.75

    if TrashCD.debug then
        TrashCD.DebugPrint(string.format("timer-register spell=%d npc=%s new=%s delay=%.1f", spell_id,
            tostring(mobData.npcID), tostring(is_new_timer), delay))
    end
    timer.spellID = spell_id
    timer.iconFileID = tonumber(meta.iconFileID) or tonumber(spellData.iconFileID)
    timer.displayName = tostring(meta.displayName or spell_id)
    timer.baseCastTime = new_cast_time
    timer.castTime = new_cast_time
    timer.duration = math_max(delay, 30)
    if reset_icon_cooldown then
        timer.trashIconStartTime = now
        timer.trashIconDuration = delay
    else
        timer.trashIconDuration = math_max(0.1, new_cast_time - old_icon_start_time)
    end
    timer.castFired = false
    timer.trashReadyAt = nil
    timer.trashRuntime = runtime
    timer.trashNPCID = tonumber(mobData.npcID)
    timer.trashSpellData = spellData
    timer.trashFixedCombatTimeline = type(spellData) == "table" and spellData.fixedCombatTimeline == true
    timer.showNameplate = meta.showNameplate == true
    timer.role = spellData.role -- 이름표 아이콘 테두리 색 구분용 (Tank/Heal) + 문구 색
    timer.alertSound = meta.sound
    timer.alertText = meta.text
    timer.textKey = "trash" .. spell_id
    timer.nameplateSide = meta.nameplateSide == "left" and "left" or "right"

    ensure_ticker()
    notify_changed(runtime)
    return timer_id
end

function Timer.Get(runtime, spellID)
    if type(runtime) ~= "table" or type(spellID) ~= "number" then return nil end
    local sid = math_floor(spellID)
    local by_spell = type(runtime.localTimerIDsBySpellID) == "table" and runtime.localTimerIDsBySpellID or nil
    local timer_id = by_spell and tonumber(by_spell[sid]) or nil
    return timer_id and active[timer_id] or nil
end

function Timer.Cancel(runtime, spellID)
    if type(runtime) ~= "table" then return end
    local sid = tonumber(spellID)
    if not sid then return end
    local by_spell = type(runtime.localTimerIDsBySpellID) == "table" and runtime.localTimerIDsBySpellID or nil
    local timer_id = by_spell and tonumber(by_spell[sid]) or nil
    if timer_id then
        remove_timer(timer_id)
        notify_changed(runtime)
    end
end

local cancel_ids = {}

function Timer.CancelAll(runtime)
    if type(runtime) ~= "table" then return end
    local by_spell = type(runtime.localTimerIDsBySpellID) == "table" and runtime.localTimerIDsBySpellID or nil
    if type(by_spell) ~= "table" then return end
    local count = 0
    for _, timer_id in pairs(by_spell) do
        if tonumber(timer_id) then
            count = count + 1
            cancel_ids[count] = tonumber(timer_id)
        end
    end
    for i = 1, count do
        remove_timer(cancel_ids[i])
        cancel_ids[i] = nil
    end
    wipe(by_spell)
    notify_changed(runtime)
end

-- 실제 시전 성공이 관측되면 그 주문의 로컬 타이머는 종료
function Timer.HandleObservedCastSuccess(runtime, spellID)
    if type(runtime) ~= "table" then return end
    local sid = tonumber(spellID)
    if not sid then return end
    local by_spell = type(runtime.localTimerIDsBySpellID) == "table" and runtime.localTimerIDsBySpellID or nil
    local timer_id = by_spell and tonumber(by_spell[sid]) or nil
    local timer = timer_id and active[timer_id] or nil
    if type(timer) ~= "table" then return end
    timer.castFired = true
    remove_timer(timer_id)
    notify_changed(runtime)
end

-- 이름표 복구 시 이전 runtime 에 묶인 타이머를 새 runtime 으로 재연결
function Timer.Rebind(oldRuntime, newRuntime)
    if type(oldRuntime) ~= "table" or type(newRuntime) ~= "table" or oldRuntime == newRuntime then return 0 end
    local rebound = 0
    for _, timer in pairs(active) do
        if type(timer) == "table" and timer.trashRuntime == oldRuntime then
            timer.trashRuntime = newRuntime
            rebound = rebound + 1
        end
    end
    return rebound
end

local function compare_rows(a, b)
    local ar = tonumber(a and a.remaining) or 0
    local br = tonumber(b and b.remaining) or 0
    if ar == br then return (tonumber(a and a.spellID) or 0) < (tonumber(b and b.spellID) or 0) end
    return ar < br
end

-- 위치 고정 정렬: 남은 시간과 무관하게 spellID 오름차순 (스킬마다 자리가 항상 같음)
local function compare_rows_fixed(a, b)
    return (tonumber(a and a.spellID) or 0) < (tonumber(b and b.spellID) or 0)
end

-- 이름표 아이콘용 행 목록
-- encounterTrashCDIconSort: "time" = 남은 시간 오름차순 (기본) / "fixed" = 스킬별 고정 위치
function Timer.GetNameplateRows(runtime, now)
    if type(runtime) ~= "table" then return {} end
    now = tonumber(now) or GetTime()
    local out = {}
    for _, timer in pairs(active) do
        if type(timer) == "table"
            and timer.trashRuntime == runtime
            and timer.showNameplate == true
            and (timer.castFired ~= true or timer.trashReadyAt ~= nil) then
            out[#out + 1] = {
                spellID = tonumber(timer.spellID),
                iconFileID = tonumber(timer.iconFileID),
                displayName = tostring(timer.displayName or ""),
                remaining = math_max(0, tonumber(timer.castTime or now) - now),
                duration = math_max(0, tonumber(timer.trashIconDuration) or tonumber(timer.duration) or 0),
                startTime = tonumber(timer.trashIconStartTime),
                ready = (timer.trashReadyAt ~= nil),
                side = (tostring(timer.nameplateSide or "right") == "left") and "left" or "right",
                role = timer.role,
            }
        end
    end
    table_sort(out, TrashCD.Get("encounterTrashCDIconSort") == "fixed" and compare_rows_fixed or compare_rows)
    return out
end

function Timer.Reset()
    for _, timer in pairs(active) do
        if timer.textShown == true and dodo.Encounter.HideTextAlert then dodo.Encounter.HideTextAlert(timer.textKey) end
    end
    wipe(active)
    tick_ticker:Stop()
end
end

-- ==============================
-- [Output]
-- ==============================
do

local Output = {}
TrashCD.Output = Output

local SCRIPT_EVENT_MIN_DELAY = 0.20

-- ==============================
-- 캐싱
-- ==============================
local C_Spell = C_Spell
local math_floor = math.floor
local next = next
local pairs = pairs
local tonumber = tonumber
local tostring = tostring
local type = type

-- ==============================
-- 헬퍼
-- ==============================
local function get_runtime_mob_data(runtime)
    if type(runtime) ~= "table" then return nil end
    return TrashCD.Data.GetMobCDData(runtime.matchedMapID, runtime.matchedNPCID)
end

local function spell_matches_start_kind(spell_data, kind)
    if type(spell_data) ~= "table" then return false end
    kind = tostring(kind or "")
    local Data = TrashCD.Data
    local has_cast = Data.HasPositiveDurationValue(spell_data.castTime)
        or Data.HasPositiveDurationValue(spell_data.castTimeExtra)
        or Data.HasPositiveDurationValue(spell_data.castTimeSet)
    local has_channel = Data.HasPositiveDurationValue(spell_data.channelTime)
        or Data.HasPositiveDurationValue(spell_data.channelDuration)
        or Data.HasPositiveDurationValue(spell_data.channelTimeSet)
    if kind == "cast" then return has_cast == true end
    if kind == "channel" then return has_channel == true and has_cast ~= true end
    return false
end

local function get_spell_opening_cast_order(spell_data)
    local value = type(spell_data) == "table" and tonumber(spell_data.openingCastOrder or spell_data.castOrder) or nil
    if value and value > 0 then return math_floor(value + 0.5) end
    return nil
end

local function get_runtime_active_opening_cast_order(runtime)
    local value = type(runtime) == "table"
        and tonumber(runtime.activeCastObservedOrder or runtime.observedOpeningCastCount) or nil
    if value and value > 0 then return math_floor(value + 0.5) end
    return nil
end

local function collect_relevant_runtime_start_spells(runtime, kind)
    local mob_data = get_runtime_mob_data(runtime)
    local spells = type(mob_data) == "table" and type(mob_data.spells) == "table" and mob_data.spells or nil
    if not spells then return {} end
    local current_order = get_runtime_active_opening_cast_order(runtime)
    local matched = {}
    if current_order then
        for _, spell_data in pairs(spells) do
            if type(spell_data) == "table"
                and spell_matches_start_kind(spell_data, kind or runtime.activeCastKind)
                and get_spell_opening_cast_order(spell_data) == current_order then
                matched[#matched + 1] = spell_data
            end
        end
    end
    if #matched > 0 then return matched end
    local out = {}
    for _, spell_data in pairs(spells) do
        if type(spell_data) == "table" and spell_matches_start_kind(spell_data, kind or runtime.activeCastKind) then
            out[#out + 1] = spell_data
        end
    end
    return out
end

-- 현재 읽기에서 대상 적대 지문이 필요한 주문이 있는가 (Observation 이 샘플링 여부를 결정할 때 사용)
function Output.RuntimeNeedsTargetHostileFingerprint(runtime, kind)
    local spells = collect_relevant_runtime_start_spells(runtime, kind)
    for i = 1, #spells do
        local spell_data = spells[i]
        if type(spell_data) == "table"
            and type(spell_data.targetHostile) == "boolean"
            and spell_matches_start_kind(spell_data, kind or runtime.activeCastKind) then
            return true
        end
    end
    return false
end

local function has_runtime_timer_ids(runtime)
    if type(runtime) ~= "table" then return false end
    local by_spell = type(runtime.localTimerIDsBySpellID) == "table" and runtime.localTimerIDsBySpellID or nil
    return by_spell ~= nil and next(by_spell) ~= nil
end

-- ==============================
-- 타이머 등록 / 취소
-- ==============================
function Output.CancelRuntimeScriptEvents(runtime)
    if type(runtime) ~= "table" then return end
    if runtime._trashCachePendingRecovery == true then return end
    if not has_runtime_timer_ids(runtime) then return end
    TrashCD.Timer.CancelAll(runtime)
end

function Output.CancelRuntimeSpellScriptEvents(runtime, spellID)
    if type(runtime) ~= "table" then return end
    if runtime._trashCachePendingRecovery == true then return end
    local sid = tonumber(spellID)
    if not sid then return end
    TrashCD.Timer.Cancel(runtime, sid)
end

function Output.AddRuntimeScriptEvent(runtime, mobData, spellData, remaining, fallbackIcon)
    if not runtime or not mobData or not spellData then return end
    local RuntimeConfig = TrashCD.RuntimeConfig
    if RuntimeConfig.IsDisabledInCurrentEncounter() then return end
    local delay = tonumber(remaining)
    if not delay or delay < SCRIPT_EVENT_MIN_DELAY then return end

    local spell_id = tonumber(spellData.spellID)
    if not spell_id or spell_id <= 0 then return end
    local runtime_npc_id = tonumber(runtime.matchedNPCID)
    local mob_npc_id = tonumber(mobData.npcID)
    if not runtime_npc_id or not mob_npc_id or runtime_npc_id ~= mob_npc_id then return end

    local info = C_Spell.GetSpellInfo(spell_id)
    local meta = RuntimeConfig.BuildResolvedMeta(runtime, mobData, spellData,
        tonumber(spellData.iconFileID) or (info and tonumber(info.iconID)) or tonumber(fallbackIcon) or 136243)
    if type(meta) ~= "table" then return end

    TrashCD.Timer.Register(runtime, mobData, spellData, delay, meta)
end

-- 이름표 복구 시 타이머를 새 runtime 으로 재연결 (TrashCache 에서 호출)
function Output.RebindRuntime(oldRuntime, newRuntime)
    return TrashCD.Timer.Rebind(oldRuntime, newRuntime)
end

-- ==============================
-- 소리 (실제 시전/채널 시작을 관측한 순간)
-- 그 시전으로 추정된 스킬(runtime.activeSpellID)의 sound 를 재생. 추정이 둘 이상이라 애매하면 재생하지 않음
-- ==============================
local SOUND_DEDUPE = 1    -- 같은 스킬의 소리 중복 재생 방지 (초): 같은 몹이 여러 마리일 때
local last_sound_at = {}  -- spellID → 마지막 소리 재생 시각

function Output.PlayRuntimeCastStartVoice(runtime, kind)
    if TrashCD.Get("useEncounterTrashCDSound") ~= true then return false end
    if type(runtime) ~= "table" then return false end
    -- 시전에서 이어진 채널은 시전 시작 때 이미 재생했으므로 건너뜀 (순수 채널은 transitionCastStartAt 이 없어 그대로 재생)
    if kind == "channel" and runtime.transitionCastStartAt then return false end
    local npc_id = tonumber(runtime.identityLockedNPCID)
    local spell_id = tonumber(runtime.activeSpellID)
    local from_schedule = spell_id ~= nil
    if not spell_id and npc_id then
        -- 첫 시전: 신원이 시전으로 확정돼 아직 일정(nextSpellStartAt)이 없으므로 추정 스킬이 없음
        -- → 이 종류(시전/채널)의 스킬이 그 몹에 하나뿐이면 그 스킬로 확정
        local spells = collect_relevant_runtime_start_spells(runtime, kind)
        if #spells == 1 then spell_id = tonumber(spells[1].spellID) end
    end
    if TrashCD.debug then
        TrashCD.DebugPrint(string.format("sound-hook kind=%s lockedNPC=%s spell=%s fromSchedule=%s ambiguous=%s seq=%s",
            tostring(kind), tostring(npc_id), tostring(spell_id), tostring(from_schedule),
            tostring(runtime.activeSpellAmbiguous == true), tostring(runtime.activeCastSeq)))
    end
    if not (npc_id and spell_id) or runtime.activeSpellAmbiguous == true then return false end
    local seq = tonumber(runtime.activeCastSeq)
    if seq and tonumber(runtime._voicePlayedForSeq) == seq then return false end

    local Data = TrashCD.Data
    local mob_data = Data.GetMobCDData(tonumber(runtime.matchedMapID) or Data.GetCurrentTrashMapID(), npc_id)
    local spell_data = mob_data and type(mob_data.spells) == "table" and mob_data.spells[spell_id] or nil
    local meta = spell_data and TrashCD.RuntimeConfig.BuildResolvedMeta(runtime, mob_data, spell_data, nil) or nil
    if not (meta and meta.sound and dodo.Encounter.PlaySound) then return false end

    if seq then runtime._voicePlayedForSeq = seq end
    local now = GetTime()
    local last = last_sound_at[spell_id]
    if last and now - last < SOUND_DEDUPE then return false end
    last_sound_at[spell_id] = now
    dodo.Encounter.PlaySound(meta.sound)
    if TrashCD.debug then TrashCD.DebugPrint(string.format("sound-play spell=%d sound=%s", spell_id, tostring(meta.sound))) end
    return true
end
end

-- ==============================
-- [Calibration]
-- ==============================
do

local Calibration = {}
TrashCD.Calibration = Calibration

local SCRIPT_EVENT_HORIZON = 90.0
local SCRIPT_EVENT_MAX_OCCURRENCES = 12
local CAST_TIME_TOLERANCE = 0.20

-- ==============================
-- 캐싱
-- ==============================
local GetTime = GetTime
local issecretvalue = issecretvalue
local math_abs = math.abs
local math_floor = math.floor
local math_huge = math.huge
local math_min = math.min
local next = next
local pairs = pairs
local string_format = string.format
local table_concat = table.concat
local table_remove = table.remove
local table_sort = table.sort
local tonumber = tonumber
local tostring = tostring
local type = type

-- ==============================
-- 헬퍼
-- ==============================
local function get_cast_time_candidates(spell_data)
    return TrashCD.Data.GetCastTimeCandidates(spell_data)
end

local function get_channel_time_candidates(spell_data)
    return TrashCD.Data.GetChannelTimeCandidates(spell_data)
end

local function has_positive_duration_value(value)
    return TrashCD.Data.HasPositiveDurationValue(value)
end

-- secret 값이면 숫자로 쓰지 않음
local function safe_numeric_value(value)
    if issecretvalue(value) then return nil end
    return tonumber(value)
end

local function find_spell_data_by_id(mob_data, spell_id)
    local sid = safe_numeric_value(spell_id)
    if not sid or type(mob_data) ~= "table" or type(mob_data.spells) ~= "table" then return nil end
    local direct = mob_data.spells[sid]
    if type(direct) == "table" then return direct end
    for _, row in pairs(mob_data.spells) do
        if type(row) == "table" and safe_numeric_value(row.spellID) == sid then return row end
    end
    return nil
end

local function get_best_cast_time_delta(spell_data, observed_duration, composite_duration)
    local best_cast_time = nil
    local best_delta = math_huge
    local candidates = get_cast_time_candidates(spell_data)
    for i = 1, #candidates do
        local cast_time = candidates[i]
        local delta = math_abs(observed_duration - cast_time)
        if composite_duration then
            delta = math_min(delta, math_abs(composite_duration - cast_time))
        end
        if delta < best_delta then
            best_delta = delta
            best_cast_time = cast_time
        end
    end
    return best_delta, best_cast_time
end

local function spell_has_cast(spell_data)
    return has_positive_duration_value(spell_data.castTime)
        or has_positive_duration_value(spell_data.castTimeExtra)
        or has_positive_duration_value(spell_data.castTimeSet)
end

local function spell_has_channel(spell_data)
    if type(spell_data) ~= "table" then return false end
    return has_positive_duration_value(spell_data.channelTime)
        or has_positive_duration_value(spell_data.channelDuration)
        or has_positive_duration_value(spell_data.channelTimeSet)
end

function Calibration.IsSpellCastStartVoiceEligible(spell_data)
    if type(spell_data) ~= "table" then return false end
    return spell_has_cast(spell_data) or spell_has_channel(spell_data)
end

function Calibration.GetSpellCastStartVoiceKind(spell_data)
    if type(spell_data) ~= "table" then return nil end
    if spell_has_cast(spell_data) then return "cast" end
    if spell_has_channel(spell_data) then return "channel" end
    return nil
end

function Calibration.IsChannelRefreshOnInterruptible(spell_data)
    return type(spell_data) == "table" and spell_data.channelRefreshOnInterruptible == true
end

function Calibration.GetMobCDData(mapID, npcID)
    return TrashCD.Data.GetMobCDData(mapID, npcID)
end

function Calibration.GetCurrentTrashMapID()
    return TrashCD.Data.GetCurrentTrashMapID()
end

local function get_spell_opening_cast_order(spell_data)
    local value = type(spell_data) == "table" and tonumber(spell_data.openingCastOrder or spell_data.castOrder) or nil
    if value and value > 0 then return math_floor(value + 0.5) end
    return nil
end

local function get_runtime_active_opening_cast_order(runtime)
    local value = type(runtime) == "table"
        and tonumber(runtime.activeCastObservedOrder or runtime.observedOpeningCastCount) or nil
    if value and value > 0 then return math_floor(value + 0.5) end
    return nil
end

local function has_target_fingerprint(spell_data)
    return type(spell_data) == "table" and type(spell_data.targetExists) == "boolean"
end

local function has_target_api_fingerprint(spell_data)
    return type(spell_data) == "table" and type(spell_data.targetAPIExists) == "boolean"
end

local function has_target_hostile_fingerprint(spell_data)
    return type(spell_data) == "table" and type(spell_data.targetHostile) == "boolean"
end

local function is_cast_start_cd_mode(spell_data)
    return type(spell_data) == "table" and tostring(spell_data.cdMode or "") == "CAST_START"
end

local function spell_start_kind_matches(spell_data, kind)
    if type(spell_data) ~= "table" then return false end
    kind = tostring(kind or "")
    local has_cast = spell_has_cast(spell_data)
    local has_channel = spell_has_channel(spell_data)
    if kind == "cast" then return has_cast == true end
    if kind == "channel" then return has_channel == true and has_cast ~= true end
    return false
end

function Calibration.IsFixedCombatTimelineSpell(spell_data)
    return type(spell_data) == "table" and spell_data.fixedCombatTimeline == true
end

-- ==============================
-- 지문 매칭
-- (12.1 에서 구 시전 시작 지문 TargetUnit/TargetClear/TargetSwitch 는 폐기: 코드째 제외)
-- ==============================
local function collect_relevant_start_spells(mob_data, runtime, kind, cast_start_only)
    if type(mob_data) ~= "table" or type(mob_data.spells) ~= "table" then return {} end
    local current_order = get_runtime_active_opening_cast_order(runtime)
    local matched = {}
    if current_order then
        for _, spell_data in pairs(mob_data.spells) do
            if type(spell_data) == "table"
                and spell_start_kind_matches(spell_data, kind)
                and (cast_start_only ~= true or is_cast_start_cd_mode(spell_data))
                and get_spell_opening_cast_order(spell_data) == current_order then
                matched[#matched + 1] = spell_data
            end
        end
    end
    if #matched > 0 then return matched end
    local out = {}
    for _, spell_data in pairs(mob_data.spells) do
        if type(spell_data) == "table"
            and spell_start_kind_matches(spell_data, kind)
            and (cast_start_only ~= true or is_cast_start_cd_mode(spell_data)) then
            out[#out + 1] = spell_data
        end
    end
    return out
end

local function spell_fingerprints_match_runtime(spell_data, runtime)
    if has_target_fingerprint(spell_data)
        and type(runtime) == "table"
        and type(runtime.activeCastTargetExists) == "boolean"
        and spell_data.targetExists ~= runtime.activeCastTargetExists then
        return false
    end

    if has_target_api_fingerprint(spell_data)
        and type(runtime) == "table"
        and type(runtime.activeCastTargetAPIExists) == "boolean"
        and spell_data.targetAPIExists ~= runtime.activeCastTargetAPIExists then
        return false
    end

    if has_target_hostile_fingerprint(spell_data)
        and type(runtime) == "table"
        and type(runtime.activeCastTargetHostile) == "boolean"
        and spell_data.targetHostile ~= runtime.activeCastTargetHostile then
        return false
    end

    return true
end

local function describe_fingerprint_mismatch(spell_data, runtime)
    if type(spell_data) ~= "table" or type(runtime) ~= "table" then return nil end
    if has_target_fingerprint(spell_data)
        and type(runtime.activeCastTargetExists) == "boolean"
        and spell_data.targetExists ~= runtime.activeCastTargetExists then
        return string_format("targetExists expected=%s observed=%s",
            tostring(spell_data.targetExists), tostring(runtime.activeCastTargetExists))
    end

    if has_target_api_fingerprint(spell_data)
        and type(runtime.activeCastTargetAPIExists) == "boolean"
        and spell_data.targetAPIExists ~= runtime.activeCastTargetAPIExists then
        return string_format("targetAPIExists expected=%s observed=%s",
            tostring(spell_data.targetAPIExists), tostring(runtime.activeCastTargetAPIExists))
    end

    if has_target_hostile_fingerprint(spell_data)
        and type(runtime.activeCastTargetHostile) == "boolean"
        and spell_data.targetHostile ~= runtime.activeCastTargetHostile then
        return string_format("targetHostile expected=%s observed=%s",
            tostring(spell_data.targetHostile), tostring(runtime.activeCastTargetHostile))
    end

    return nil
end

local function get_observed_cast_start_spell(runtime, mob_data, kind)
    if type(runtime) ~= "table" or type(mob_data) ~= "table" or type(mob_data.spells) ~= "table" then
        return nil
    end
    local spell_data = find_spell_data_by_id(mob_data, safe_numeric_value(runtime.activeObservedSpellID))
    if type(spell_data) == "table"
        and is_cast_start_cd_mode(spell_data)
        and spell_start_kind_matches(spell_data, kind) then
        local relevant = collect_relevant_start_spells(mob_data, runtime, kind, true)
        for i = 1, #relevant do
            if relevant[i] == spell_data then return spell_data end
        end
        return nil
    end

    -- UNIT_SPELLCAST_START 는 현재 환경에서 쓸 수 있는 주문 ID 를 주지 않음.
    -- 「대상 적대 지문」이 명시된 CAST_START 주문은 그 지문으로 유일하게 확정해 정상적으로 CD 를 시작
    local relevant = collect_relevant_start_spells(mob_data, runtime, kind, true)
    local matched = nil
    for i = 1, #relevant do
        local candidate = relevant[i]
        if is_cast_start_cd_mode(candidate)
            and has_target_hostile_fingerprint(candidate)
            and spell_fingerprints_match_runtime(candidate, runtime) then
            if matched ~= nil then return nil end
            matched = candidate
        end
    end
    return matched
end

local function starts_cd_on_interrupted_channel(spell_data)
    return type(spell_data) == "table"
        and (spell_data.cdOnChannelInterrupt == true
            or spell_data.cdOnInterruptedChannel == true
            or spell_data.startCdOnInterruptedChannel == true)
end

-- 대기 중인 시작 지문이 필요한 값: 대상 존재 / 대상 API / 대상 적대
local function get_pending_start_fingerprint_needs(runtime, mob_data, kind)
    local needs_target = false
    local needs_target_api = false
    local needs_target_hostile = false
    if type(runtime) ~= "table" or type(mob_data) ~= "table" or type(mob_data.spells) ~= "table" then
        return needs_target, needs_target_api, needs_target_hostile
    end
    local relevant = collect_relevant_start_spells(mob_data, runtime, kind, true)
    for i = 1, #relevant do
        local spell_data = relevant[i]
        if type(spell_data) == "table" then
            if type(spell_data.targetExists) == "boolean" then needs_target = true end
            if type(spell_data.targetAPIExists) == "boolean" then needs_target_api = true end
            if type(spell_data.targetHostile) == "boolean" then needs_target_hostile = true end
        end
    end
    return needs_target, needs_target_api, needs_target_hostile
end

local function are_pending_start_fingerprints_resolved(runtime, mob_data, kind)
    local needs_target, needs_target_api, needs_target_hostile = get_pending_start_fingerprint_needs(runtime, mob_data, kind)
    if needs_target and type(runtime.activeCastTargetExists) ~= "boolean" then return false, "target" end
    if needs_target_api and type(runtime.activeCastTargetAPIExists) ~= "boolean" then return false, "target-api" end
    if needs_target_hostile and type(runtime.activeCastTargetHostile) ~= "boolean" then
        return false, "target-hostile"
    end
    return true, nil
end

-- ==============================
-- 가장 가까운 예약 주문
-- ==============================
local function find_nearest_scheduled_spell(runtime, mob_data, reference_at)
    if type(runtime) ~= "table" or type(mob_data) ~= "table" or type(mob_data.spells) ~= "table" then
        return nil, nil
    end
    reference_at = tonumber(reference_at) or GetTime()
    local best_spell = nil
    local best_delta = math_huge
    local best_reason = nil

    if type(runtime.nextSpellStartAt) == "table" then
        for spell_id, predicted_at in pairs(runtime.nextSpellStartAt) do
            local pn = tonumber(predicted_at)
            local spell_data = find_spell_data_by_id(mob_data, spell_id)
            if pn and type(spell_data) == "table" then
                local delta = math_abs(reference_at - pn)
                if delta < best_delta then
                    best_delta = delta
                    best_spell = spell_data
                    best_reason = string_format("nextSpellStartAt delta=%.2f", delta)
                end
            end
        end
    end

    local by_spell = type(runtime.localTimerIDsBySpellID) == "table" and runtime.localTimerIDsBySpellID or nil
    if type(by_spell) == "table" then
        for spell_id in pairs(by_spell) do
            local timer = TrashCD.Timer.Get(runtime, tonumber(spell_id))
            local spell_data = find_spell_data_by_id(mob_data, spell_id)
            local cast_time = type(timer) == "table" and tonumber(timer.castTime) or nil
            if cast_time and type(spell_data) == "table" then
                local delta = math_abs(reference_at - cast_time)
                if delta < best_delta then
                    best_delta = delta
                    best_spell = spell_data
                    best_reason = string_format("localTimer delta=%.2f", delta)
                end
            end
        end
    end

    return best_spell, best_reason
end

-- ==============================
-- 주문 발생 시각 계산
-- ==============================
function Calibration.BuildSpellOccurrences(spellData, anchorAt, now, startSeqIndex)
    local out = {}
    if type(spellData) ~= "table" then return out end
    local first = tonumber(spellData.first)
    if not first then return out end
    local occurrence_at = anchorAt + first
    local horizon_at = now + SCRIPT_EVENT_HORIZON
    local occurrences = 0
    local seq = type(spellData.cd) == "table" and spellData.cd or nil
    local seq_index = 1
    if type(seq) == "table" and #seq > 0 then
        seq_index = tonumber(startSeqIndex) or 1
        if seq_index < 1 or seq_index > #seq then seq_index = 1 end
    end

    while occurrence_at <= horizon_at and occurrences < SCRIPT_EVENT_MAX_OCCURRENCES do
        if occurrence_at > now + 0.20 then
            out[#out + 1] = {
                at = occurrence_at,
                nextSeqIndex = (type(seq) == "table" and #seq > 0) and seq_index or nil,
            }
            occurrences = occurrences + 1
        end
        if type(seq) ~= "table" or #seq == 0 then break end
        local step = tonumber(seq[seq_index])
        if not step or step <= 0 then break end
        occurrence_at = occurrence_at + step
        seq_index = seq_index + 1
        if seq_index > #seq then seq_index = 1 end
    end
    return out
end

function Calibration.GetSpellAnchor(runtime, spellData, defaultAnchorAt)
    local spell_id = tonumber(spellData and spellData.spellID)
    local spell_anchors = runtime and runtime.spellAnchors
    local spell_anchor = spell_id and type(spell_anchors) == "table" and spell_anchors[spell_id] or nil
    if type(spell_anchor) == "table" and tonumber(spell_anchor.anchorAt) then
        return tonumber(spell_anchor.anchorAt), tostring(spell_anchor.mode or "success"), tonumber(spell_anchor.nextSeqIndex) or 1
    end
    return tonumber(defaultAnchorAt) or GetTime(), "enter", 1
end

function Calibration.BuildRuntimeScheduleSignature(runtime, candidateNPCID, defaultAnchorAt)
    local parts = {
        tostring(tonumber(candidateNPCID) or 0),
        string_format("base=%.1f", tonumber(defaultAnchorAt) or 0),
        runtime and runtime.activeCastStartAt
            and string_format("active=%s@%.1f", tostring(runtime.activeCastKind or "?"), tonumber(runtime.activeCastStartAt) or 0)
            or "active=0",
        string_format("cfg=%d", TrashCD.RuntimeConfig.GetConfigRevision()),
    }
    local spell_parts = {}
    local spell_anchors = runtime and runtime.spellAnchors
    if type(spell_anchors) == "table" then
        for spell_id, row in pairs(spell_anchors) do
            if type(row) == "table" and tonumber(row.anchorAt) then
                spell_parts[#spell_parts + 1] = string_format("%d:%s:%.1f:%d",
                    tonumber(spell_id) or 0,
                    tostring(row.mode or "?"),
                    tonumber(row.anchorAt) or 0,
                    tonumber(row.nextSeqIndex) or 1)
            end
        end
    end
    table_sort(spell_parts)
    for i = 1, #spell_parts do
        parts[#parts + 1] = spell_parts[i]
    end
    return table_concat(parts, "|")
end

-- ==============================
-- 시전 → 채널 전환 / 성공 주문 추론
-- ==============================
-- 시전과 채널은 서로 다른 ID 를 가짐: 시전 시간이 맞는 알려진 2단계 주문만 신원을 채널로 이어갈 수 있음
function Calibration.ResolveCastChannelSpell(runtime, source, now)
    if type(source) ~= "table" or source.activeCastKind ~= "cast"
        or source.pendingInterrupted or not source.activeCastStartAt then
        return nil
    end
    if source.pendingSucceededAt and now - source.pendingSucceededAt > CAST_TIME_TOLERANCE then
        return nil
    end
    local mob_data = Calibration.GetMobCDData(runtime.matchedMapID, runtime.matchedNPCID)
    if type(mob_data) ~= "table" then return nil end
    local elapsed = now - source.activeCastStartAt
    local matched
    for _, spell in pairs(mob_data.spells or {}) do
        if spell_has_channel(spell)
            and (not source.activeSpellID or tonumber(spell.spellID) == tonumber(source.activeSpellID)) then
            local delta, duration = get_best_cast_time_delta(spell, elapsed)
            if duration and duration > 0 and delta <= CAST_TIME_TOLERANCE
                and not describe_fingerprint_mismatch(spell, source) then
                if matched then return nil end
                matched = spell
            end
        end
    end
    return matched
end

function Calibration.InferSucceededSpell(runtime, mobData, defaultAnchorAt, successAtOverride)
    if type(runtime) ~= "table" or type(mobData) ~= "table" or type(mobData.spells) ~= "table" then return nil end
    local start_at = tonumber(runtime.activeCastStartAt)
    local success_at = tonumber(successAtOverride) or tonumber(runtime.pendingSucceededAt)
    if not start_at or not success_at or success_at < start_at then return nil end
    local active_kind = tostring(runtime.activeCastKind or "cast")
    local observed_duration = success_at - start_at
    local transition_start_at = tonumber(runtime.transitionCastStartAt)
    local composite_duration = nil
    if transition_start_at and transition_start_at <= start_at and success_at >= transition_start_at then
        composite_duration = success_at - transition_start_at
    end
    local predicted_spell_id = tonumber(runtime.activeSpellID)
    local predicted_spell = find_spell_data_by_id(mobData, predicted_spell_id)
    if active_kind == "channel" then
        if type(predicted_spell) == "table" and spell_has_channel(predicted_spell) then
            return predicted_spell
        end
        local nearest_spell = find_nearest_scheduled_spell(runtime, mobData, start_at)
        if type(nearest_spell) == "table" and spell_has_channel(nearest_spell) then
            return nearest_spell
        end
        return nil
    end
    local best_spell = nil
    local best_score = math_huge
    for _, spell_data in pairs(mobData.spells) do
        if type(spell_data) == "table" then
            local spell_id = tonumber(spell_data.spellID)
            local first = tonumber(spell_data.first)
            local duration_delta, cast_time = get_best_cast_time_delta(spell_data, observed_duration, composite_duration)
            if spell_id and cast_time and cast_time > 0 and first ~= nil
                and not (active_kind == "cast" and spell_has_channel(spell_data)) then
                local fingerprint_mismatch = describe_fingerprint_mismatch(spell_data, runtime)
                if not fingerprint_mismatch
                    and spell_fingerprints_match_runtime(spell_data, runtime)
                    and duration_delta <= CAST_TIME_TOLERANCE then
                    local expected_start_at = runtime.nextSpellStartAt and runtime.nextSpellStartAt[spell_id] or nil
                    if not expected_start_at then
                        local anchor_at = Calibration.GetSpellAnchor(runtime, spell_data, defaultAnchorAt)
                        expected_start_at = tonumber(anchor_at) and (tonumber(anchor_at) + first) or nil
                    end
                    local expected_delta = expected_start_at and math_abs(start_at - expected_start_at) or 9999
                    local score = duration_delta * 100 + expected_delta
                    if score < best_score then
                        best_score = score
                        best_spell = spell_data
                    end
                end
            end
        end
    end
    return best_spell
end

local function interrupted_channel_timing_matches(spell_data, runtime, interrupted_at)
    if not starts_cd_on_interrupted_channel(spell_data) then return false end
    if tostring(runtime and runtime.activeCastKind or "") ~= "channel" then return false end
    if tostring(runtime and runtime.transitionCastKind or "") ~= "cast" then return false end
    local cast_start_at = tonumber(runtime.transitionCastStartAt)
    local channel_start_at = tonumber(runtime.activeCastStartAt)
    interrupted_at = tonumber(interrupted_at)
    if not cast_start_at or not channel_start_at or not interrupted_at or interrupted_at < channel_start_at then
        return false
    end
    local cast_time = tonumber(spell_data.castTime)
    if not cast_time or cast_time <= 0 then return false end
    local channel_elapsed = interrupted_at - channel_start_at
    local composite_elapsed = interrupted_at - cast_start_at
    local channel_times = get_channel_time_candidates(spell_data)
    if #channel_times == 0 then return false end
    for i = 1, #channel_times do
        local channel_time = channel_times[i]
        -- 중단될 때는 해당 채널에 진입했는지만 요구: 채널 전체 시간 종료까지는 요구하지 않음
        if channel_elapsed >= -CAST_TIME_TOLERANCE
            and channel_elapsed <= (channel_time + CAST_TIME_TOLERANCE)
            and math_abs((cast_time + channel_elapsed) - composite_elapsed) <= CAST_TIME_TOLERANCE then
            return true
        end
    end
    return false
end

local function infer_interrupted_channel_spell(runtime, mob_data, interrupted_at)
    if type(runtime) ~= "table" or type(mob_data) ~= "table" or type(mob_data.spells) ~= "table" then return nil end
    local active_spell = find_spell_data_by_id(mob_data, tonumber(runtime.activeSpellID))
    if type(active_spell) == "table" and interrupted_channel_timing_matches(active_spell, runtime, interrupted_at) then
        return active_spell
    end
    local best_spell = nil
    local best_score = math_huge
    local channel_start_at = tonumber(runtime.activeCastStartAt)
    interrupted_at = tonumber(interrupted_at)
    for _, spell_data in pairs(mob_data.spells) do
        if type(spell_data) == "table" and interrupted_channel_timing_matches(spell_data, runtime, interrupted_at) then
            local spell_id = tonumber(spell_data.spellID)
            local expected_at = spell_id and runtime.nextSpellStartAt and tonumber(runtime.nextSpellStartAt[spell_id]) or nil
            local score = expected_at and channel_start_at and math_abs(channel_start_at - expected_at) or 9999
            if score < best_score then
                best_score = score
                best_spell = spell_data
            end
        end
    end
    return best_spell
end

local function normalize_sequence_index(seq, seq_index)
    if type(seq) ~= "table" or #seq == 0 then return 1 end
    local index = tonumber(seq_index) or 1
    if index < 1 or index > #seq then return 1 end
    return index
end

local function get_following_sequence_index(seq, seq_index)
    if type(seq) ~= "table" or #seq == 0 then return 1 end
    local index = normalize_sequence_index(seq, seq_index) + 1
    if index > #seq then index = 1 end
    return index
end

-- ==============================
-- 관측된 시전 반영
-- ==============================
function Calibration.ApplyObservedCastAdvance(runtime, mobData, defaultAnchorAt, mode, successAtOverride)
    if type(runtime) ~= "table" or type(mobData) ~= "table" or type(mobData.spells) ~= "table" then return false end
    if mode == "success" then
        local succeeded_spell = Calibration.InferSucceededSpell(runtime, mobData, defaultAnchorAt, successAtOverride)
        if succeeded_spell and tonumber(succeeded_spell.spellID) and tonumber(succeeded_spell.first) then
            if is_cast_start_cd_mode(succeeded_spell) then return nil end
            local success_at = tonumber(successAtOverride) or tonumber(runtime.pendingSucceededAt) or GetTime()
            local observed_start_at = tonumber(runtime.transitionCastStartAt) or tonumber(runtime.activeCastStartAt)
            runtime.spellAnchors = runtime.spellAnchors or {}
            runtime.spellLastSucceededAt = runtime.spellLastSucceededAt or {}
            local seq = type(succeeded_spell.cd) == "table" and succeeded_spell.cd or nil
            runtime.spellAnchors[tonumber(succeeded_spell.spellID)] = {
                mode = "success",
                anchorAt = observed_start_at - tonumber(succeeded_spell.first),
                nextSeqIndex = normalize_sequence_index(seq, runtime.activeSpellNextSeqIndex),
            }
            runtime.spellLastSucceededAt[tonumber(succeeded_spell.spellID)] = success_at
            runtime.lastSucceededSpellID = tonumber(succeeded_spell.spellID)
            runtime.lastSucceededSpellName = TrashCD.Data.GetSpellNameSafe(succeeded_spell.spellID) or "?"
            return tonumber(succeeded_spell.spellID)
        end
        return nil
    end
    if mode == "interrupt" then
        local interrupted_at = tonumber(runtime.pendingInterruptedAt) or tonumber(successAtOverride) or GetTime()
        local interrupted_spell = infer_interrupted_channel_spell(runtime, mobData, interrupted_at)
        if interrupted_spell and tonumber(interrupted_spell.spellID) and tonumber(interrupted_spell.first) then
            local observed_start_at = tonumber(runtime.transitionCastStartAt) or tonumber(runtime.activeCastStartAt)
            runtime.spellAnchors = runtime.spellAnchors or {}
            runtime.spellLastSucceededAt = runtime.spellLastSucceededAt or {}
            local seq = type(interrupted_spell.cd) == "table" and interrupted_spell.cd or nil
            runtime.spellAnchors[tonumber(interrupted_spell.spellID)] = {
                mode = "channel_interrupt",
                anchorAt = observed_start_at - tonumber(interrupted_spell.first),
                nextSeqIndex = normalize_sequence_index(seq, runtime.activeSpellNextSeqIndex),
            }
            runtime.spellLastSucceededAt[tonumber(interrupted_spell.spellID)] = interrupted_at
            runtime.lastSucceededSpellID = tonumber(interrupted_spell.spellID)
            runtime.lastSucceededSpellName = TrashCD.Data.GetSpellNameSafe(interrupted_spell.spellID) or "?"
            return tonumber(interrupted_spell.spellID)
        end
        return nil
    end
    local spell_id = tonumber(runtime.activeSpellID)
    local predicted_at = tonumber(runtime.activeSpellPredictedAt)
    local observed_start_at = tonumber(runtime.activeCastStartAt)
    local base_anchor_at = tonumber(runtime.activeSpellAnchorAt) or tonumber(defaultAnchorAt)
    if spell_id and predicted_at and observed_start_at and base_anchor_at then
        local spell_data = mobData.spells[spell_id]
        local seq = type(spell_data) == "table" and type(spell_data.cd) == "table" and spell_data.cd or nil
        runtime.spellAnchors = runtime.spellAnchors or {}
        runtime.spellAnchors[spell_id] = {
            mode = tostring(mode or "observed"),
            anchorAt = base_anchor_at + (observed_start_at - predicted_at),
            nextSeqIndex = normalize_sequence_index(seq, runtime.activeSpellNextSeqIndex),
        }
        runtime.lastSucceededSpellID = spell_id
        runtime.lastSucceededSpellName = TrashCD.Data.GetSpellNameSafe(spell_id) or tostring(spell_id)
        return spell_id
    end
    return nil
end

local function build_queued_snapshot_runtime(runtime, snapshot)
    if type(runtime) ~= "table" or type(snapshot) ~= "table" then return nil end
    local proxy = {}
    for key, value in pairs(snapshot) do proxy[key] = value end
    proxy._nameplateUnit = runtime._nameplateUnit
    proxy.nextSpellStartAt = runtime.nextSpellStartAt
    proxy.nextSpellAnchorAt = runtime.nextSpellAnchorAt
    proxy.nextSpellSeqIndex = runtime.nextSpellSeqIndex
    proxy.spellAnchors = runtime.spellAnchors or {}
    proxy.spellLastSucceededAt = runtime.spellLastSucceededAt or {}
    return proxy
end

local function apply_snapshot_results_to_runtime(runtime, snapshot_runtime, success_at, advanced_spell_id, advanced_spell_ids)
    if type(runtime) ~= "table" or type(snapshot_runtime) ~= "table" then return end
    runtime.spellAnchors = snapshot_runtime.spellAnchors or runtime.spellAnchors
    runtime.spellLastSucceededAt = snapshot_runtime.spellLastSucceededAt or runtime.spellLastSucceededAt
    if success_at then runtime.lastSucceededAt = success_at end
    if advanced_spell_id or (type(advanced_spell_ids) == "table" and #advanced_spell_ids > 0) then
        runtime.lastSucceededSpellID = snapshot_runtime.lastSucceededSpellID or runtime.lastSucceededSpellID
        runtime.lastSucceededSpellName = snapshot_runtime.lastSucceededSpellName or runtime.lastSucceededSpellName
    end
end

local function append_advanced_spell_id(out, spell_id)
    local sid = tonumber(spell_id)
    if not sid then return out end
    out = type(out) == "table" and out or {}
    for i = 1, #out do
        if tonumber(out[i]) == sid then return out end
    end
    out[#out + 1] = sid
    return out
end

local function merge_advanced_spell_ids(out, spell_ids)
    if type(spell_ids) ~= "table" then return out end
    for i = 1, #spell_ids do
        out = append_advanced_spell_id(out, spell_ids[i])
    end
    return out
end

function Calibration.ApplyObservedStartAdvance(runtime, mobData, defaultAnchorAt)
    if type(runtime) ~= "table" or type(mobData) ~= "table" or type(mobData.spells) ~= "table" then return nil end
    local start_at = tonumber(runtime.pendingStartAdvanceAt) or tonumber(runtime.activeCastStartAt)
    local kind = tostring(runtime.pendingStartAdvanceKind or runtime.activeCastKind or "")
    if not start_at then return nil end

    local advanced_spell_ids = nil
    runtime.spellAnchors = runtime.spellAnchors or {}
    runtime.spellLastSucceededAt = runtime.spellLastSucceededAt or {}
    local observed_spell = get_observed_cast_start_spell(runtime, mobData, kind)
    if type(observed_spell) == "table" then
        local first = tonumber(observed_spell.first)
        local spell_id = tonumber(observed_spell.spellID)
        if first and spell_id then
            local seq = type(observed_spell.cd) == "table" and observed_spell.cd or nil
            runtime.spellAnchors[spell_id] = {
                mode = "cast_start",
                anchorAt = start_at - first,
                nextSeqIndex = normalize_sequence_index(seq, runtime.activeSpellNextSeqIndex),
            }
            runtime.spellLastSucceededAt[spell_id] = start_at
            runtime.lastSucceededAt = start_at
            runtime.lastSucceededSpellID = spell_id
            runtime.lastSucceededSpellName = TrashCD.Data.GetSpellNameSafe(observed_spell.spellID) or "?"
            return { spell_id }
        end
    end

    local relevant = collect_relevant_start_spells(mobData, runtime, kind, true)
    for i = 1, #relevant do
        local spell_data = relevant[i]
        if type(spell_data) == "table" and spell_fingerprints_match_runtime(spell_data, runtime) then
            local first = tonumber(spell_data.first)
            local spell_id = tonumber(spell_data.spellID)
            if first and spell_id then
                local seq = type(spell_data.cd) == "table" and spell_data.cd or nil
                runtime.spellAnchors[spell_id] = {
                    mode = "cast_start",
                    anchorAt = start_at - first,
                    nextSeqIndex = normalize_sequence_index(seq, runtime.activeSpellNextSeqIndex),
                }
                runtime.spellLastSucceededAt[spell_id] = start_at
                runtime.lastSucceededAt = start_at
                runtime.lastSucceededSpellID = spell_id
                runtime.lastSucceededSpellName = TrashCD.Data.GetSpellNameSafe(spell_data.spellID) or "?"
                advanced_spell_ids = advanced_spell_ids or {}
                advanced_spell_ids[#advanced_spell_ids + 1] = spell_id
            end
        end
    end

    return advanced_spell_ids
end

local function process_queued_pending_cast(runtime, snapshot, mob_data, default_anchor_at)
    if type(runtime) ~= "table" or type(snapshot) ~= "table" or type(mob_data) ~= "table" then
        return false, "bad-input", nil, nil
    end
    local snapshot_runtime = build_queued_snapshot_runtime(runtime, snapshot)
    if not snapshot_runtime then return false, "no-snapshot", nil, nil end

    local advanced_spell_ids = nil
    if snapshot_runtime.pendingStartAdvance == true then
        local kind = snapshot_runtime.pendingStartAdvanceKind or snapshot_runtime.activeCastKind
        local observed_start_spell = get_observed_cast_start_spell(snapshot_runtime, mob_data, kind)
        local fingerprints_ready, pending_reason = are_pending_start_fingerprints_resolved(snapshot_runtime, mob_data, kind)
        if not fingerprints_ready and not observed_start_spell then
            return false, pending_reason or "pending-start", nil, nil
        end
        advanced_spell_ids = Calibration.ApplyObservedStartAdvance(snapshot_runtime, mob_data, default_anchor_at)
    end

    local advanced_spell_id = nil
    local success_at = nil
    if (snapshot_runtime.pendingSucceeded or snapshot_runtime.pendingInterrupted) and snapshot_runtime.activeCastStartAt then
        local resolve_mode = snapshot_runtime.pendingInterrupted and "interrupt" or "success"
        success_at = tonumber(snapshot_runtime.pendingSucceededAt) or tonumber(snapshot_runtime.pendingInterruptedAt) or GetTime()
        if type(snapshot_runtime.pendingBehavior) == "string" and snapshot_runtime.pendingBehavior ~= "" then
            runtime.lastBehavior = snapshot_runtime.pendingBehavior
            runtime.lastBehaviorAt = success_at
            if snapshot_runtime.pendingBehavior == "cast_success" then
                runtime.sawCastSuccess = true
            elseif snapshot_runtime.pendingBehavior == "cast_interrupted" then
                runtime.sawCastInterrupted = true
            elseif snapshot_runtime.pendingBehavior == "channel_success" then
                runtime.sawChannelSuccess = true
            end
        end
        advanced_spell_id = Calibration.ApplyObservedCastAdvance(snapshot_runtime, mob_data, default_anchor_at,
            resolve_mode, success_at)
    end

    apply_snapshot_results_to_runtime(runtime, snapshot_runtime, success_at, advanced_spell_id, advanced_spell_ids)
    return true, nil, advanced_spell_id, advanced_spell_ids
end

-- ==============================
-- 일정 재구성
-- ==============================
local function rebuild_spell_schedule(runtime, mob_data, spell_data, default_anchor_at, now)
    if type(runtime) ~= "table" or type(mob_data) ~= "table" or type(spell_data) ~= "table" then return end
    local spell_id = tonumber(spell_data.spellID)
    if not spell_id then return end

    runtime.spellCastStartVoiceEligible = runtime.spellCastStartVoiceEligible or {}
    runtime.spellCastStartKindEligible = runtime.spellCastStartKindEligible or {}
    runtime.spellChannelRefreshOnInterruptible = runtime.spellChannelRefreshOnInterruptible or {}
    runtime.spellCastStartVoiceEligible[spell_id] = Calibration.IsSpellCastStartVoiceEligible(spell_data)
    runtime.spellCastStartKindEligible[spell_id] = Calibration.GetSpellCastStartVoiceKind(spell_data)
    runtime.spellChannelRefreshOnInterruptible[spell_id] = Calibration.IsChannelRefreshOnInterruptible(spell_data) == true or nil

    TrashCD.Output.CancelRuntimeSpellScriptEvents(runtime, spell_id)

    runtime.nextSpellStartAt = runtime.nextSpellStartAt or {}
    runtime.nextSpellAnchorAt = runtime.nextSpellAnchorAt or {}
    runtime.nextSpellSeqIndex = runtime.nextSpellSeqIndex or {}
    runtime.nextSpellStartAt[spell_id] = nil
    runtime.nextSpellAnchorAt[spell_id] = nil
    runtime.nextSpellSeqIndex[spell_id] = nil

    local fixed_combat_timeline = Calibration.IsFixedCombatTimelineSpell(spell_data)
    local succeeded_at = (not fixed_combat_timeline) and type(runtime.spellLastSucceededAt) == "table"
        and tonumber(runtime.spellLastSucceededAt[spell_id]) or nil
    local seq = type(spell_data.cd) == "table" and spell_data.cd or nil
    if succeeded_at and type(seq) == "table" and #seq > 0 then
        local _, _, next_seq_index = Calibration.GetSpellAnchor(runtime, spell_data, default_anchor_at)
        next_seq_index = normalize_sequence_index(seq, next_seq_index)
        local step = tonumber(seq[next_seq_index])
        if step and step > 0 then
            local next_at = succeeded_at + step
            if next_at > now + 0.20 then
                runtime.nextSpellStartAt[spell_id] = next_at
                runtime.nextSpellAnchorAt[spell_id] = succeeded_at
                runtime.nextSpellSeqIndex[spell_id] = get_following_sequence_index(seq, next_seq_index)
                TrashCD.Output.AddRuntimeScriptEvent(runtime, mob_data, spell_data, next_at - now, 136243)
                return "success"
            end
        end
    end

    local anchor_at, anchor_mode, anchor_seq_index = Calibration.GetSpellAnchor(runtime, spell_data, default_anchor_at)
    local times = Calibration.BuildSpellOccurrences(spell_data, anchor_at, now, anchor_seq_index)
    if #times > 0 then
        local first = times[1]
        runtime.nextSpellStartAt[spell_id] = tonumber(first and first.at)
        runtime.nextSpellAnchorAt[spell_id] = tonumber(anchor_at)
        runtime.nextSpellSeqIndex[spell_id] = tonumber(first and first.nextSeqIndex) or nil
    end

    local max_events = math_min(#times, 1)
    for i = 1, max_events do
        TrashCD.Output.AddRuntimeScriptEvent(runtime, mob_data, spell_data, tonumber(times[i] and times[i].at) - now, 136243)
    end

    return tostring(anchor_mode or "enter")
end

local function rebuild_all_spell_schedules(runtime, mob_data, default_anchor_at, now)
    TrashCD.Output.CancelRuntimeScriptEvents(runtime)
    runtime.anchorAt = default_anchor_at
    runtime.nextSpellStartAt = {}
    runtime.nextSpellAnchorAt = {}
    runtime.nextSpellSeqIndex = {}
    runtime.spellCastStartVoiceEligible = {}
    runtime.spellCastStartKindEligible = {}
    runtime.spellChannelRefreshOnInterruptible = {}

    local saw_success_anchor = false
    for _, spell_data in pairs(mob_data.spells) do
        local anchor_mode = rebuild_spell_schedule(runtime, mob_data, spell_data, default_anchor_at, now)
        if anchor_mode == "success" then saw_success_anchor = true end
    end

    runtime.anchorMode = saw_success_anchor and "success" or "enter"
end

local function has_runtime_schedule(runtime)
    if type(runtime) ~= "table" then return false end
    if runtime.scheduleInitialized == true or runtime.matchedNPCID ~= nil or runtime.scheduleSignature ~= nil then
        return true
    end
    local by_spell = type(runtime.localTimerIDsBySpellID) == "table" and runtime.localTimerIDsBySpellID or nil
    if by_spell and next(by_spell) ~= nil then return true end
    local next_spells = type(runtime.nextSpellStartAt) == "table" and runtime.nextSpellStartAt or nil
    return next_spells ~= nil and next(next_spells) ~= nil
end

local function reset_runtime_schedule(runtime)
    if type(runtime) ~= "table" then return end
    runtime.recentFinishedCast = nil
    if has_runtime_schedule(runtime) then
        TrashCD.Output.CancelRuntimeScriptEvents(runtime)
    end
    runtime.scheduleSignature = nil
    runtime.scheduleInitialized = false
    runtime.anchorMode = nil
    runtime.matchedNPCID = nil
    runtime.matchedMapID = nil
    runtime.nextSpellStartAt = nil
    runtime.nextSpellAnchorAt = nil
    runtime.nextSpellSeqIndex = nil
    runtime.spellCastStartVoiceEligible = nil
    runtime.spellCastStartKindEligible = nil
    runtime.spellChannelRefreshOnInterruptible = nil
    runtime.activeObservedSpellID = nil
    runtime.activeSpellID = nil
    runtime.activeSpellAmbiguous = nil
    runtime.activeSpellPredictedAt = nil
    runtime.activeSpellAnchorAt = nil
    runtime.activeSpellNextSeqIndex = nil
    runtime.activeCastTargetExists = nil
    runtime.activeCastTargetCheckedAt = nil
    runtime.activeCastTargetAPIExists = nil
    runtime.activeCastTargetAPICheckedAt = nil
    runtime.activeCastTargetHostile = nil
    runtime.activeCastTargetHostileCheckedAt = nil
    runtime.activeCastTargetUnitExists = nil
    runtime.activeCastTargetUnitCheckedAt = nil
    runtime.activeCastTargetClearResolved = false
    runtime.activeCastTargetClearedOnStart = nil
    runtime.activeCastTargetClearSeen = false
    runtime.activeCastTargetClearCheckedAt = nil
    runtime.activeCastTargetClearEventAt = nil
    runtime.activeCastTargetClearTransitionMatched = false
    runtime.activeCastTargetClearBaselineExists = nil
    runtime.activeCastTargetClearLastKnownExists = nil
    runtime.activeCastTargetClearTransitionAt = nil
    runtime.activeCastTargetClearTransitionFromExists = nil
    runtime.activeCastTargetClearTransitionToExists = nil
    runtime.channelRefreshOnInterruptibleAt = nil
    runtime.channelRefreshOnInterruptibleCastBarID = nil
    runtime.channelRefreshOnInterruptibleSeq = nil
    runtime.pendingStartAdvance = false
    runtime.pendingStartAdvanceAt = nil
    runtime.pendingStartAdvanceKind = nil
    runtime.pendingSucceeded = false
    runtime.pendingSucceededAt = nil
    runtime.pendingInterrupted = false
    runtime.pendingInterruptedAt = nil
    runtime.pendingBehavior = nil
    runtime.pendingResolvedCasts = nil
end

-- ==============================
-- 이름표 하나의 CD 타이머 동기화 (Runtime 에서 호출)
-- ==============================
function Calibration.SyncUnitCDTimers(runtime, obs, candidate, mapID)
    if not runtime then return end
    if not obs or not candidate or not mapID then
        reset_runtime_schedule(runtime)
        return
    end

    local candidate_npc_id = tonumber(candidate.npcID)
    if not candidate_npc_id or candidate.locked == true then
        reset_runtime_schedule(runtime)
        return
    end
    if runtime.matchedNPCID and candidate_npc_id and runtime.matchedNPCID ~= candidate_npc_id then
        -- 신원이 우선순위 미리보기에서 L2 확정으로 바뀔 때는 옛 신원에서 나온 일정만 버림
        -- 현재 시전과 대상 표본은 같은 프레임에서 신원을 확정하는 핵심 사실이므로 여기서 지우면 안 됨
        runtime.spellAnchors = nil
        runtime.nextSpellStartAt = nil
        runtime.nextSpellAnchorAt = nil
        runtime.nextSpellSeqIndex = nil
        runtime.activeSpellID = nil
        runtime.activeSpellAmbiguous = nil
        runtime.activeSpellPredictedAt = nil
        runtime.activeSpellAnchorAt = nil
        runtime.activeSpellNextSeqIndex = nil
        runtime.spellCastStartVoiceEligible = nil
        runtime.spellCastStartKindEligible = nil
        runtime.spellChannelRefreshOnInterruptible = nil
        runtime.scheduleSignature = nil
        runtime.scheduleInitialized = false
        runtime.scheduleDirty = true
    end

    local mob_data = Calibration.GetMobCDData(mapID, candidate.npcID)
    if type(mob_data) ~= "table" or type(mob_data.spells) ~= "table" then
        reset_runtime_schedule(runtime)
        return
    end

    local default_anchor_at = tonumber(runtime.engagedAt) or tonumber(obs.firstSeenAt) or GetTime()
    runtime.defaultAnchorAt = default_anchor_at
    runtime.matchedMapID = tonumber(mapID)
    runtime.matchedNPCID = candidate_npc_id
    local current_config_revision = TrashCD.RuntimeConfig.GetConfigRevision()
    local candidate_changed = runtime._lastScheduleCandidateNPCID ~= candidate_npc_id
        or runtime._lastScheduleMapID ~= tonumber(mapID)
    local config_changed = tonumber(runtime._lastScheduleConfigRevision) ~= current_config_revision

    local advanced_spell_id = nil
    local advanced_spell_ids = nil
    if type(runtime.pendingResolvedCasts) == "table" and #runtime.pendingResolvedCasts > 0 then
        while #runtime.pendingResolvedCasts > 0 do
            local snapshot = runtime.pendingResolvedCasts[1]
            local processed, _, queued_advanced_spell_id, queued_advanced_spell_ids = process_queued_pending_cast(
                runtime, snapshot, mob_data, default_anchor_at)
            if not processed then return end
            table_remove(runtime.pendingResolvedCasts, 1)
            advanced_spell_ids = merge_advanced_spell_ids(advanced_spell_ids, queued_advanced_spell_ids)
            advanced_spell_ids = append_advanced_spell_id(advanced_spell_ids, queued_advanced_spell_id)
            if queued_advanced_spell_id or (type(queued_advanced_spell_ids) == "table" and #queued_advanced_spell_ids > 0) then
                runtime.scheduleDirty = true
            end
        end
    end
    if runtime.pendingStartAdvance == true then
        local kind = runtime.pendingStartAdvanceKind or runtime.activeCastKind
        local observed_start_spell = get_observed_cast_start_spell(runtime, mob_data, kind)
        local fingerprints_ready = are_pending_start_fingerprints_resolved(runtime, mob_data, kind)
        if not fingerprints_ready and not observed_start_spell then return end
        local current_start_advanced_spell_ids = Calibration.ApplyObservedStartAdvance(runtime, mob_data, default_anchor_at)
        runtime.pendingStartAdvance = false
        runtime.pendingStartAdvanceAt = nil
        runtime.pendingStartAdvanceKind = nil
        advanced_spell_ids = merge_advanced_spell_ids(advanced_spell_ids, current_start_advanced_spell_ids)
        if type(current_start_advanced_spell_ids) == "table" and #current_start_advanced_spell_ids > 0 then
            runtime.scheduleDirty = true
        end
    end

    if (runtime.pendingSucceeded or runtime.pendingInterrupted) and runtime.activeCastStartAt then
        local resolve_mode = runtime.pendingInterrupted and "interrupt" or "success"
        local success_at = tonumber(runtime.pendingSucceededAt) or tonumber(runtime.pendingInterruptedAt) or GetTime()
        if type(runtime.pendingBehavior) == "string" and runtime.pendingBehavior ~= "" then
            runtime.lastBehavior = runtime.pendingBehavior
            runtime.lastBehaviorAt = success_at
            if runtime.pendingBehavior == "cast_success" then
                runtime.sawCastSuccess = true
            elseif runtime.pendingBehavior == "cast_interrupted" then
                runtime.sawCastInterrupted = true
            elseif runtime.pendingBehavior == "channel_success" then
                runtime.sawChannelSuccess = true
            end
        end
        advanced_spell_id = Calibration.ApplyObservedCastAdvance(runtime, mob_data, default_anchor_at, resolve_mode, success_at)
        runtime.pendingSucceeded = false
        runtime.pendingSucceededAt = nil
        runtime.pendingInterrupted = false
        runtime.pendingInterruptedAt = nil
        runtime.pendingBehavior = nil
        runtime.lastSucceededAt = success_at
        runtime.activeCastKind = nil
        runtime.activeCastBarID = nil
        runtime.activeCastStartAt = nil
        runtime.activeObservedSpellID = nil
        runtime.activeCastTargetExists = nil
        runtime.activeCastTargetCheckedAt = nil
        runtime.activeCastTargetAPIExists = nil
        runtime.activeCastTargetAPICheckedAt = nil
        runtime.activeCastTargetHostile = nil
        runtime.activeCastTargetHostileCheckedAt = nil
        runtime.activeCastTargetUnitExists = nil
        runtime.activeCastTargetUnitCheckedAt = nil
        runtime.activeCastTargetClearResolved = false
        runtime.activeCastTargetClearedOnStart = nil
        runtime.activeCastTargetClearSeen = false
        runtime.activeCastTargetClearCheckedAt = nil
        runtime.activeCastTargetClearEventAt = nil
        runtime.activeCastTargetClearTransitionMatched = false
        runtime.activeCastTargetClearBaselineExists = nil
        runtime.activeCastTargetClearLastKnownExists = nil
        runtime.activeCastTargetClearTransitionAt = nil
        runtime.activeCastTargetClearTransitionFromExists = nil
        runtime.activeCastTargetClearTransitionToExists = nil
        runtime.channelRefreshOnInterruptibleAt = nil
        runtime.channelRefreshOnInterruptibleCastBarID = nil
        runtime.channelRefreshOnInterruptibleSeq = nil
        runtime.activeSpellID = nil
        runtime.activeSpellAmbiguous = nil
        runtime.activeSpellPredictedAt = nil
        runtime.activeSpellAnchorAt = nil
        runtime.activeSpellNextSeqIndex = nil
        runtime.transitionCastStartAt = nil
        runtime.transitionCastBarID = nil
        runtime.transitionCastKind = nil
        runtime.transitionIntoKind = nil
        runtime.pendingStartAdvance = false
        runtime.pendingStartAdvanceAt = nil
        runtime.pendingStartAdvanceKind = nil
        -- CAST_START 주문은 pending-start 단계에서 이미 CD 를 고정했을 수 있음
        -- 이후 대상이 가짜 사망/실패로 interrupt 가 되어도 방금의 재배치 요구를 false 로 덮어쓰면 안 됨
        runtime.scheduleDirty = runtime.scheduleDirty == true or resolve_mode == "success" or advanced_spell_id ~= nil
    end

    local signature = Calibration.BuildRuntimeScheduleSignature(runtime, candidate.npcID, default_anchor_at)
    local require_full_rebuild = runtime.scheduleSignature == nil or runtime.scheduleInitialized ~= true
        or candidate_changed or config_changed
    local has_start_advanced = type(advanced_spell_ids) == "table" and #advanced_spell_ids > 0
    if not require_full_rebuild and not advanced_spell_id and not has_start_advanced
        and runtime.scheduleSignature == signature and not runtime.scheduleDirty then
        return
    end

    runtime.scheduleSignature = signature
    runtime.scheduleDirty = false
    runtime._lastScheduleCandidateNPCID = candidate_npc_id
    runtime._lastScheduleMapID = tonumber(mapID)
    runtime._lastScheduleConfigRevision = current_config_revision

    local now = GetTime()
    if require_full_rebuild then
        rebuild_all_spell_schedules(runtime, mob_data, default_anchor_at, now)
        runtime.scheduleInitialized = true
        if not has_start_advanced and not advanced_spell_id then return end
    end

    if has_start_advanced then
        for i = 1, #advanced_spell_ids do
            local spell_id = advanced_spell_ids[i]
            TrashCD.Timer.HandleObservedCastSuccess(runtime, spell_id)
            local spell_data = mob_data.spells and mob_data.spells[spell_id] or nil
            if type(spell_data) == "table" then
                local anchor_mode = rebuild_spell_schedule(runtime, mob_data, spell_data, default_anchor_at, now)
                runtime.anchorMode = anchor_mode == "success" and "success" or (runtime.anchorMode or "enter")
            end
        end
    end

    if advanced_spell_id then
        TrashCD.Timer.HandleObservedCastSuccess(runtime, advanced_spell_id)
        local spell_data = mob_data.spells and mob_data.spells[advanced_spell_id] or nil
        if type(spell_data) ~= "table" then
            for _, row in pairs(mob_data.spells or {}) do
                if type(row) == "table" and tonumber(row.spellID) == tonumber(advanced_spell_id) then
                    spell_data = row
                    break
                end
            end
        end
        if type(spell_data) == "table" then
            local anchor_mode = rebuild_spell_schedule(runtime, mob_data, spell_data, default_anchor_at, now)
            runtime.anchorMode = anchor_mode == "success" and "success" or (runtime.anchorMode or "enter")
        end
    end
end
end
