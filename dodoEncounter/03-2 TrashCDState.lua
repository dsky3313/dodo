-- ==============================
-- Inspired
-- ==============================
-- EXBOSS (https://www.curseforge.com/wow/addons/exboss) TrashCD
-- 이름표 상태 · 관측 · 수량 풀 · 동행 몬스터 · 웨이브 · 복구 캐시

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

dodo.Encounter.TrashCD = dodo.Encounter.TrashCD or {}
local TrashCD = dodo.Encounter.TrashCD

-- ==============================
-- [State]
-- ==============================
do

local State = {}
TrashCD.State = State

local MAX_NAMEPLATES = 40
local POLL_INTERVAL = 0.10
local POLL_BATCH = 10

-- ==============================
-- 캐싱
-- ==============================
local CreateFrame = CreateFrame
local GetTime = GetTime
local UnitAffectingCombat = UnitAffectingCombat
local UnitCanAttack = UnitCanAttack
local UnitExists = UnitExists
local UnitIsDead = UnitIsDead
local issecretvalue = issecretvalue
local pairs = pairs
local string_format = string.format
local tonumber = tonumber
local tostring = tostring
local type = type
local wipe = wipe

local units = {}
local last_combat_log_unit_died_at = 0
local poll_index = 1
local l1_summary = {}
local l1_summary_dirty = true
local combat_state_callback = nil

-- ==============================
-- 헬퍼
-- ==============================
local normalize_nameplate_unit = dodo.Encounter.NormalizeNameplateUnit

local function ensure_unit_row(unit)
    unit = normalize_nameplate_unit(unit)
    if not unit then return nil end
    local row = units[unit]
    if type(row) ~= "table" then
        row = { unit = unit }
        units[unit] = row
    end
    row.unit = unit
    return row
end

local function reset_unit_row(row, unit, now)
    for key in pairs(row) do row[key] = nil end
    row.unit = unit
    row.active = true
    row.addedAt = now
    row.lastSeenAt = now
    row.lastUpdateAt = now
end

local function mark_l1_summary_dirty()
    l1_summary_dirty = true
end

local function unit_affecting_combat(unit)
    local value = UnitAffectingCombat(unit)
    return not issecretvalue(value) and value == true
end

-- 생명주기 추적: 디버그 켜졌을 때만 출력, 판단에는 관여 안 함
local function debug_trace(msg)
    TrashCD.DebugPrint("State " .. msg)
end

-- ==============================
-- 기능: 이름표 행 관리
-- ==============================
function State.Reset()
    wipe(units)
    last_combat_log_unit_died_at = 0
    poll_index = 1
    mark_l1_summary_dirty()
end

function State.GetUnit(unit)
    unit = normalize_nameplate_unit(unit)
    if not unit then return nil end
    return units[unit]
end

function State.GetUnits()
    return units
end

function State.OnNameplateAdded(unit)
    unit = normalize_nameplate_unit(unit)
    if not unit then return nil end
    local now = GetTime()
    local row = ensure_unit_row(unit)
    if not row then return nil end
    if row.active ~= true or row.removedAt ~= nil or row.deadAt ~= nil then
        reset_unit_row(row, unit, now)
        mark_l1_summary_dirty()
        return row
    end
    row.active = true
    row.lastSeenAt = now
    row.lastUpdateAt = now
    return row
end

function State.OnNameplateRemoved(unit)
    local row = ensure_unit_row(unit)
    if not row then return nil end
    local now = GetTime()
    local was_in_combat = row.inCombat == true
    row.active = false
    -- 이름표 제거는 TrashCache 흐름이 처리: "전투 이탈 콜백"으로 취급하지 않음
    -- (다음 폴링에서 이미 제거된 token 을 다시 갱신해 5초 복구 캐시를 조기 삭제할 수 있음)
    row.inCombat = false
    row.removedAt = now
    row.lastUpdateAt = now
    mark_l1_summary_dirty()
    debug_trace(string_format("removed unit=%s wasCombat=%s (no combat-leave callback)",
        tostring(unit), tostring(was_in_combat)))
    return row
end

-- 이미 얻은 L1 스냅샷만 저장, 게임 API 추가 호출 없음
function State.SyncL1Observation(unit, obs)
    local row = ensure_unit_row(unit)
    if not row or type(obs) ~= "table" then return row end

    local level = tonumber(obs.level) or nil
    local power = obs.power
    local family = type(obs.hasCreatureFamily) == "boolean" and obs.hasCreatureFamily or nil
    local first_seen_at = tonumber(obs.firstSeenAt) or nil
    local changed = row.active ~= true
        or row.level ~= level
        or row.power ~= power
        or row.hasCreatureFamily ~= family
        or row.l1Observed ~= true

    row.active = true
    row.level = level
    row.power = power
    row.hasCreatureFamily = family
    row.l1Observed = true
    row.firstSeenAt = first_seen_at or row.firstSeenAt
    row.lastSeenAt = GetTime()
    row.lastUpdateAt = row.lastSeenAt

    if changed then mark_l1_summary_dirty() end
    return row
end

-- 모든 던전 공용 로컬 이름표 L1 요약. 표 변경 후 최대 40행만 스캔
function State.GetActiveL1Summary()
    local summary = l1_summary
    if not l1_summary_dirty then return summary end

    summary.hasLevel90 = false
    summary.hasCreatureFamily = false
    summary.hasLevel90Power0 = false
    summary.level91Count = 0
    summary.activeCount = 0
    summary.observedCount = 0

    for _, row in pairs(units) do
        if type(row) == "table" and row.active == true then
            summary.activeCount = summary.activeCount + 1
            if row.l1Observed == true then
                summary.observedCount = summary.observedCount + 1
                if tonumber(row.level) == 90 then
                    summary.hasLevel90 = true
                    if tonumber(row.power) == 0 then summary.hasLevel90Power0 = true end
                end
                if tonumber(row.level) == 91 then
                    summary.level91Count = summary.level91Count + 1
                end
                if row.hasCreatureFamily == true then summary.hasCreatureFamily = true end
            end
        end
    end

    l1_summary_dirty = false
    return summary
end

-- ==============================
-- 기능: 전투 상태 추적
-- ==============================
-- State 는 상태 변화만 감지: 실제 갱신/타이머/정리는 Runtime 이 처리
function State.SetCombatStateCallback(callback)
    combat_state_callback = type(callback) == "function" and callback or nil
end

local function notify_combat_state_changed(unit, in_combat, row)
    if combat_state_callback then combat_state_callback(unit, in_combat == true, row) end
end

function State.RefreshUnitCombat(unit, now)
    unit = normalize_nameplate_unit(unit)
    if not unit then return nil, nil end
    now = tonumber(now) or GetTime()

    local exists = UnitExists(unit) == true
    local row = exists and ensure_unit_row(unit) or units[unit]
    if type(row) ~= "table" then return nil, nil end

    local was_active = row.active == true
    local was_in_combat = row.inCombat == true
    row.unit = unit
    row.exists = exists
    row.lastCombatCheckedAt = now
    row.lastUpdateAt = now

    local combat_state_changed = false
    if exists then
        if row.deadAt ~= nil then
            row.active = false
            row.inCombat = false
            row.lastSeenAt = now
            if was_in_combat then
                row.lastCombatLeftAt = now
                notify_combat_state_changed(unit, false, row)
            end
            return false, row
        end
        row.active = true
        row.removedAt = nil
        row.lastSeenAt = now
        if row.addedAt == nil then row.addedAt = now end
        row.inCombat = unit_affecting_combat(unit)
        if row.inCombat and not was_in_combat then
            row.engagedAt = row.engagedAt or now
            row.lastCombatEnteredAt = now
            combat_state_changed = true
        elseif not row.inCombat and was_in_combat then
            row.lastCombatLeftAt = now
            combat_state_changed = true
        end
    else
        row.active = false
        row.inCombat = false
        if was_active and row.removedAt == nil then row.removedAt = now end
        if was_in_combat then
            row.lastCombatLeftAt = now
            combat_state_changed = true
        end
    end

    if was_active ~= (row.active == true) then mark_l1_summary_dirty() end

    if combat_state_changed then
        debug_trace(string_format("combat-transition unit=%s %s->%s active=%s dead=%s",
            tostring(unit), tostring(was_in_combat), tostring(row.inCombat == true),
            tostring(row.active == true), tostring(row.deadAt ~= nil)))
        notify_combat_state_changed(unit, row.inCombat == true, row)
    end

    return row.inCombat == true, row
end

function State.IsUnitInCombat(unit, refresh)
    unit = normalize_nameplate_unit(unit)
    if not unit then return false end
    if refresh ~= false then
        return State.RefreshUnitCombat(unit) == true
    end
    local row = units[unit]
    return type(row) == "table" and row.inCombat == true
end

function State.PollNameplateCombat(now, batchSize)
    now = tonumber(now) or GetTime()
    batchSize = tonumber(batchSize) or POLL_BATCH
    if batchSize < 1 then batchSize = POLL_BATCH end
    for _ = 1, batchSize do
        if poll_index < 1 or poll_index > MAX_NAMEPLATES then poll_index = 1 end
        local unit = "nameplate" .. poll_index
        -- 비적대/사망 이름표는 건너뜀: Runtime 이 바로 추적 해제해서 "전투 시작" 감지가 폴링마다 반복됨
        if not UnitExists(unit) or (UnitCanAttack("player", unit) and not UnitIsDead(unit)) then
            State.RefreshUnitCombat(unit, now)
        end
        poll_index = poll_index + 1
        if poll_index > MAX_NAMEPLATES then poll_index = 1 end
    end
end

function State.OnUnitDead(unit)
    local row = ensure_unit_row(unit)
    if not row then return nil end
    local now = GetTime()
    row.active = false
    row.inCombat = false
    row.deadAt = now
    row.lastUpdateAt = now
    mark_l1_summary_dirty()
    debug_trace(string_format("unit-dead unit=%s", tostring(unit)))
    return row
end

function State.OnCombatLogUnitDied()
    last_combat_log_unit_died_at = GetTime()
    return last_combat_log_unit_died_at
end

function State.SyncUnit(unit, runtime, obs, resolved, mapID)
    local row = type(obs) == "table" and State.SyncL1Observation(unit, obs) or ensure_unit_row(unit)
    if not row then return nil end

    local now = GetTime()
    row.active = true
    row.lastSeenAt = now
    row.lastUpdateAt = now

    if type(obs) == "table" then
        row.unitClassification = obs.unitClassification
        if type(obs.inCombat) == "boolean" then
            row.inCombat = obs.inCombat == true
        else
            row.inCombat = State.IsUnitInCombat(unit, false)
        end
        if type(obs.preCombatChanneling) == "boolean" then
            row.preCombatChanneling = obs.preCombatChanneling
        else
            row.preCombatChanneling = nil
        end
        row.firstSeenAt = tonumber(obs.firstSeenAt) or row.firstSeenAt
        row.isElite = tostring(obs.unitClassification or "") == "elite"
    elseif row.inCombat == nil then
        row.inCombat = State.IsUnitInCombat(unit, false)
    end

    local is_runtime = type(runtime) == "table"
    local locked_npc_id = tonumber(is_runtime and runtime.identityLockedNPCID or nil)
    row.identityLocked = locked_npc_id ~= nil
    row.identityLockedNPCID = locked_npc_id
    row.identityLockedMapID = tonumber(is_runtime and runtime.identityLockedMapID or nil)
    row.identityLockedAt = tonumber(is_runtime and runtime.identityLockedAt or nil)
    row.identityLockSource = is_runtime and runtime.identityLockSource or nil

    local runtime_map_id = tonumber(is_runtime and runtime.matchedMapID or nil)
    local resolved_map_id = tonumber(mapID)
    row.matchedMapID = runtime_map_id or resolved_map_id or row.matchedMapID

    local runtime_npc_id = tonumber(is_runtime and runtime.matchedNPCID or nil)
    local resolved_npc_id = tonumber(type(resolved) == "table" and resolved.npcID or nil)
    local npc_id = locked_npc_id or runtime_npc_id or resolved_npc_id
    if npc_id then
        row.npcID = npc_id
        row.resolved = true
        row.lastResolvedAt = now
    else
        row.npcID = nil
        row.resolved = false
    end

    if is_runtime then
        row.engagedAt = tonumber(runtime.engagedAt) or row.engagedAt
        row.lastResolvedName = tostring(runtime.lastResolvedName or row.lastResolvedName or "")
    end
    if type(resolved) == "table" and resolved.name ~= nil then
        row.lastResolvedName = tostring(resolved.name)
    end
    if row.lastResolvedName == "" then row.lastResolvedName = nil end

    row.lastCombatLogUnitDiedAt = last_combat_log_unit_died_at
    return row
end

-- ==============================
-- 폴링 틱 (AnimationGroup 루프, 던전 안에서만 재생)
-- ==============================
local poll_ticker

local function poll_tick()
    if not TrashCD.Context.inInstance then
        poll_ticker:Stop()
        return
    end
    State.PollNameplateCombat(GetTime(), POLL_BATCH)
end

local poll_frame = CreateFrame("Frame")
poll_ticker = poll_frame:CreateAnimationGroup()
poll_ticker:SetLooping("REPEAT")
poll_ticker:CreateAnimation("Animation"):SetDuration(POLL_INTERVAL)
poll_ticker:SetScript("OnLoop", poll_tick)

function State.UpdatePoll()
    if TrashCD.IsEnabled() and TrashCD.Context.inInstance then
        if not poll_ticker:IsPlaying() then poll_ticker:Play() end
    else
        poll_ticker:Stop()
    end
end
end

-- ==============================
-- [Observation]
-- ==============================
do

local Observation = {}
TrashCD.Observation = Observation

local SNAPSHOT_DELAY = 0.10
local CAST_TARGET_SAMPLE_DELAY = 0.10
local CAST_TARGET_HOSTILE_SAMPLE_DELAY = 0.30
local MAX_NAMEPLATES = 40
local CHANNEL_REFRESH_INTERRUPTIBLE_WINDOW = 1.00

-- ==============================
-- 캐싱
-- ==============================
local C_Timer = C_Timer
local GetTime = GetTime
local UnitCanAttack = UnitCanAttack
local UnitChannelInfo = UnitChannelInfo
local UnitClassification = UnitClassification
local UnitCreatureFamily = UnitCreatureFamily
local UnitExists = UnitExists
local UnitIsLieutenant = UnitIsLieutenant
local UnitLevel = UnitLevel
local UnitPowerType = UnitPowerType
local UnitShouldDisplaySpellTargetName = UnitShouldDisplaySpellTargetName
local issecretvalue = issecretvalue
local math_abs = math.abs
local math_huge = math.huge
local math_max = math.max
local pairs = pairs
local pcall = pcall
local table_remove = table.remove
local tonumber = tonumber
local tostring = tostring
local type = type

-- 이름표 유닛별 관측 상태 (원본은 Runtime 테이블에 보관)
local unit_first_seen_at = {}
local observed_by_unit = {}
local runtime_by_unit = {}

-- ==============================
-- 헬퍼
-- ==============================
local function is_nameplate_in_combat(unit, refresh)
    local state = TrashCD.State
    if state then return state.IsUnitInCombat(unit, refresh) == true end
    return false
end

local function get_unit_is_lieutenant(unit)
    if not UnitIsLieutenant then return nil end
    local result = UnitIsLieutenant(unit)
    if type(result) == "boolean" then return result end
    return nil
end

local function get_unit_has_creature_family(unit)
    -- UnitCreatureFamily 의 이름/ID 는 유닛 식별 제한 하에서 secret.
    -- 반환값을 보관/포맷/비교/검사 금지: nil 여부만 L1 신호로 허용
    return UnitCreatureFamily(unit) ~= nil
end

local function request_runtime_refresh(runtime, reason)
    if type(runtime) ~= "table" then return end
    local unit = type(runtime._nameplateUnit) == "string" and runtime._nameplateUnit or nil
    local controller = TrashCD.Runtime
    if unit and controller and controller.ScheduleUnitRefresh then
        controller.ScheduleUnitRefresh(unit, 0.01, reason or "observation", true)
    end
end

local normalize_nameplate_unit = dodo.Encounter.NormalizeNameplateUnit

-- UnitCastBarID 는 유닛 token 범위의 불투명한 non-secret 식별자
local function normalize_cast_bar_id(cast_bar_id)
    return cast_bar_id
end

local function safe_unit_has_visible_channel_cast_bar_id(unit)
    if type(unit) ~= "string" or unit == "" then return nil end
    if UnitExists(unit) ~= true then return nil end
    local ok, _name, _displayName, _textureID, _startTimeMs, _endTimeMs, _isTradeskill, _notInterruptible, _spellID,
        _isEmpowered, _numEmpowerStages, cast_bar_id = pcall(UnitChannelInfo, unit)
    if not ok then return nil end
    return cast_bar_id ~= nil
end

local function active_cast_matches(runtime, cast_bar_id)
    if type(runtime) ~= "table" or not runtime.activeCastStartAt then return false end
    local active_id = normalize_cast_bar_id(runtime.activeCastBarID)
    local event_id = normalize_cast_bar_id(cast_bar_id)
    if active_id ~= nil and event_id ~= nil then return active_id == event_id end
    return false
end

local function safe_unit_target_token_exists(unit)
    if type(unit) ~= "string" then return nil end
    local ok, exists = pcall(UnitExists, unit .. "target")
    if not ok then return nil end
    return exists == true
end

local function safe_unit_should_display_spell_target_name(unit)
    if type(unit) ~= "string" then return nil, nil, false end
    local ok, should_display = pcall(UnitShouldDisplaySpellTargetName, unit)
    if not ok then return nil, nil, false end
    return should_display == true, should_display, true
end

-- secret 값이 아님을 먼저 확인한 뒤에만 적대 관계 비교 허용
-- 반환: targetExists, isHostile (관계값이 보호/API 불가면 isHostile 은 nil)
local function get_unit_target_hostility(unit)
    local target_exists = safe_unit_target_token_exists(unit)
    if target_exists ~= true then return target_exists, nil end

    local ok, value = pcall(UnitCanAttack, "player", unit .. "target")
    if not ok then return true, nil end
    local secret_ok, is_secret = pcall(issecretvalue, value)
    if not secret_ok or is_secret == true then return true, nil end
    return true, value == true
end

local function runtime_needs_target_hostile_fingerprint(runtime, kind)
    local output = TrashCD.Output
    if not (output and output.RuntimeNeedsTargetHostileFingerprint) then return false end
    local ok, needs = pcall(output.RuntimeNeedsTargetHostileFingerprint, runtime, kind)
    return ok and needs == true
end

-- ==============================
-- 전투 창 / 대상 상태 추적
-- ==============================
local function reset_runtime_target_state(runtime)
    if type(runtime) ~= "table" then return end
    runtime.targetStateInCombat = false
    runtime.targetStateTracking = false
    runtime.targetStateStartedAt = nil
    runtime.targetStateExists = nil
    runtime.targetStateLastChangedAt = nil
    runtime.targetStateTransitions = nil
    runtime.targetSwitchEvents = nil
end

local function reset_runtime_observed_cast_order(runtime)
    if type(runtime) ~= "table" then return end
    runtime.recentFinishedCast = nil
    runtime.observedOpeningCastCount = nil
    runtime.activeCastObservedOrder = nil
end

local function start_runtime_target_state_tracking(runtime, unit, now)
    if type(runtime) ~= "table" then return end
    runtime.targetStateTracking = true
    runtime.targetStateStartedAt = tonumber(now) or GetTime()
    runtime.targetStateExists = safe_unit_target_token_exists(unit)
    runtime.targetStateLastChangedAt = nil
    runtime.targetStateTransitions = {}
    runtime.targetSwitchEvents = {}
end

local function get_combat_entered_at(unit)
    local state = TrashCD.State
    if not state then return nil end
    local row = state.GetUnit(unit)
    return type(row) == "table" and tonumber(row.lastCombatEnteredAt) or nil
end

local function begin_runtime_combat_window(runtime, unit, now, combat_confirmed)
    if combat_confirmed ~= true and is_nameplate_in_combat(unit, true) ~= true then
        return false
    end

    local entered_at = get_combat_entered_at(unit)
    if runtime.targetStateInCombat ~= true
        or runtime._observedOrderCombatEnteredAt ~= entered_at then
        reset_runtime_observed_cast_order(runtime)
        runtime._observedOrderCombatEnteredAt = entered_at
        runtime.targetStateInCombat = true
        start_runtime_target_state_tracking(runtime, unit, now)
    end
    return true
end

local function append_runtime_target_transition(runtime, at, from_exists, to_exists)
    if type(runtime) ~= "table" then return end
    runtime.targetStateTransitions = type(runtime.targetStateTransitions) == "table" and runtime.targetStateTransitions or {}
    runtime.targetStateTransitions[#runtime.targetStateTransitions + 1] = {
        at = tonumber(at) or GetTime(),
        fromExists = from_exists,
        toExists = to_exists,
    }
    local cutoff = (tonumber(at) or GetTime()) - 1.0
    while #runtime.targetStateTransitions > 0 do
        local first = runtime.targetStateTransitions[1]
        if type(first) == "table" and tonumber(first.at) and tonumber(first.at) < cutoff then
            table_remove(runtime.targetStateTransitions, 1)
        else
            break
        end
    end
end

local function append_runtime_target_switch_event(runtime, at)
    if type(runtime) ~= "table" then return end
    runtime.targetSwitchEvents = type(runtime.targetSwitchEvents) == "table" and runtime.targetSwitchEvents or {}
    runtime.targetSwitchEvents[#runtime.targetSwitchEvents + 1] = tonumber(at) or GetTime()
    local cutoff = (tonumber(at) or GetTime()) - 1.0
    while #runtime.targetSwitchEvents > 0 do
        if (runtime.targetSwitchEvents[1] or 0) < cutoff then
            table_remove(runtime.targetSwitchEvents, 1)
        else
            break
        end
    end
end

local function update_runtime_target_state(runtime, unit, now)
    if type(runtime) ~= "table" or type(unit) ~= "string" then return end
    if runtime.targetStateTracking ~= true then return end
    now = tonumber(now) or GetTime()
    local previous_exists = runtime.targetStateExists
    local current_exists = safe_unit_target_token_exists(unit)
    if type(previous_exists) == "boolean"
        and type(current_exists) == "boolean"
        and previous_exists ~= current_exists then
        if previous_exists == true and current_exists == false then
            append_runtime_target_transition(runtime, now, previous_exists, current_exists)
            runtime.targetStateLastChangedAt = now
        end
    end
    if type(current_exists) == "boolean" then
        runtime.targetStateExists = current_exists
    end
end

-- ==============================
-- 시전 대상 스냅샷 (정적 콜백 하나가 대기 목록을 처리 — 익명 클로저 없음)
-- 대기 정보는 유닛별 runtime 필드에 보관: 새 시전이 시작되면 이전 대기는 덮어씀
-- ==============================
local SNAPSHOT_DUE_TOLERANCE = 0.005

local pending_target_snapshot = {}
local pending_hostile_snapshot = {}
local snapshot_timer_due = nil
local process_snapshots

local function arm_snapshot_timer(due)
    if snapshot_timer_due and snapshot_timer_due <= due then return end
    snapshot_timer_due = due
    C_Timer.After(math_max(0, due - GetTime()), process_snapshots)
end

local function apply_target_hostile_sample(runtime, kind, seq, is_hostile)
    if type(runtime) ~= "table" or type(is_hostile) ~= "boolean" then return false end
    if runtime.activeCastSeq ~= seq or tostring(runtime.activeCastKind or "") ~= tostring(kind or "") then
        return false
    end
    if not runtime_needs_target_hostile_fingerprint(runtime, kind) then return false end
    runtime.activeCastTargetHostile = is_hostile
    runtime.activeCastTargetHostileCheckedAt = GetTime()
    request_runtime_refresh(runtime, "cast-target-hostile-snapshot")
    return true
end

local function run_target_snapshot(runtime, unit)
    local kind, cast_bar_id, seq = runtime._snapKind, runtime._snapCastBarID, runtime._snapSeq
    runtime._snapDue = nil
    if runtime.activeCastSeq ~= seq then return end
    if tostring(runtime.activeCastKind or "") ~= tostring(kind or "") then return end
    if not active_cast_matches(runtime, cast_bar_id) then return end
    local has_target = safe_unit_target_token_exists(unit)
    local has_target_api = safe_unit_should_display_spell_target_name(unit)
    -- 구 TargetUnit 지문은 소비자가 없지만 필드는 호환용으로 유지 (hasTarget 과 같은 UnitExists 사실)
    local has_target_unit_exists = has_target
    if has_target == nil and has_target_api == nil and has_target_unit_exists == nil then return end
    local checked_at = GetTime()
    runtime.activeCastTargetExists = has_target
    runtime.activeCastTargetCheckedAt = checked_at
    runtime.activeCastTargetAPIExists = has_target_api
    runtime.activeCastTargetAPICheckedAt = checked_at
    runtime.activeCastTargetUnitExists = has_target_unit_exists
    runtime.activeCastTargetUnitCheckedAt = checked_at
    request_runtime_refresh(runtime, "cast-target-snapshot")
end

local function run_hostile_snapshot(runtime, unit)
    local kind, seq = runtime._hostileKind, runtime._hostileSeq
    runtime._hostileDue = nil
    local _, is_hostile = get_unit_target_hostility(unit)
    apply_target_hostile_sample(runtime, kind, seq, is_hostile)
end

process_snapshots = function()
    snapshot_timer_due = nil
    local now = GetTime()
    local next_due = nil
    for unit in pairs(pending_target_snapshot) do
        local runtime = runtime_by_unit[unit]
        local due = runtime and runtime._snapDue
        if not due then
            pending_target_snapshot[unit] = nil
        elseif due <= now + SNAPSHOT_DUE_TOLERANCE then
            pending_target_snapshot[unit] = nil
            run_target_snapshot(runtime, unit)
        elseif not next_due or due < next_due then
            next_due = due
        end
    end
    for unit in pairs(pending_hostile_snapshot) do
        local runtime = runtime_by_unit[unit]
        local due = runtime and runtime._hostileDue
        if not due then
            pending_hostile_snapshot[unit] = nil
        elseif due <= now + SNAPSHOT_DUE_TOLERANCE then
            pending_hostile_snapshot[unit] = nil
            run_hostile_snapshot(runtime, unit)
        elseif not next_due or due < next_due then
            next_due = due
        end
    end
    if next_due then arm_snapshot_timer(next_due) end
end

local function schedule_cast_target_snapshot(runtime, unit, kind, cast_bar_id, seq)
    local due = GetTime() + CAST_TARGET_SAMPLE_DELAY
    runtime._snapDue = due
    runtime._snapKind = kind
    runtime._snapCastBarID = cast_bar_id
    runtime._snapSeq = seq
    pending_target_snapshot[unit] = true
    arm_snapshot_timer(due)
end

local function schedule_cast_target_hostile_snapshot(runtime, unit, kind, seq)
    if type(runtime) ~= "table" then return false end
    if runtime._castTargetHostileSampleSeq == seq then return false end
    runtime._castTargetHostileSampleSeq = seq
    local due = GetTime() + CAST_TARGET_HOSTILE_SAMPLE_DELAY
    runtime._hostileDue = due
    runtime._hostileKind = kind
    runtime._hostileSeq = seq
    pending_hostile_snapshot[unit] = true
    arm_snapshot_timer(due)
    return true
end

-- ==============================
-- 시전 결과 / 행동 표시
-- ==============================
local function resolve_result_kind(kind, was_success)
    kind = tostring(kind or "")
    if kind == "channel" then
        return was_success and "channel_success" or nil
    end
    return was_success and "cast_success" or "cast_interrupted"
end

local function mark_behavior(runtime, behavior, now)
    if type(runtime) ~= "table" then return end
    behavior = tostring(behavior or "")
    now = tonumber(now) or GetTime()
    runtime.lastBehavior = behavior
    runtime.lastBehaviorAt = now
    runtime.engagedAt = runtime.engagedAt or now
    if behavior == "cast_success" then
        runtime.sawCastSuccess = true
    elseif behavior == "cast_interrupted" then
        runtime.sawCastInterrupted = true
    elseif behavior == "channel_success" then
        runtime.sawChannelSuccess = true
    elseif behavior == "cast_into_channel" then
        runtime.sawCastIntoChannel = true
    end
end

local function active_spell_allows_interruptible_channel_refresh(runtime)
    if type(runtime) ~= "table" then return false end
    local spell_id = tonumber(runtime.activeSpellID)
    local by_spell = type(runtime.spellChannelRefreshOnInterruptible) == "table" and runtime.spellChannelRefreshOnInterruptible or nil
    return spell_id ~= nil and by_spell and by_spell[spell_id] == true
end

local function capture_pending_cast_snapshot(runtime)
    if type(runtime) ~= "table" or runtime.activeCastStartAt == nil then return nil end
    return {
        activeCastKind = runtime.activeCastKind,
        activeCastBarID = runtime.activeCastBarID,
        activeCastStartAt = runtime.activeCastStartAt,
        activeObservedSpellID = runtime.activeObservedSpellID,
        activeCastSeq = runtime.activeCastSeq,
        observedOpeningCastCount = runtime.observedOpeningCastCount,
        activeCastObservedOrder = runtime.activeCastObservedOrder,
        activeCastTargetExists = runtime.activeCastTargetExists,
        activeCastTargetCheckedAt = runtime.activeCastTargetCheckedAt,
        activeCastTargetAPIExists = runtime.activeCastTargetAPIExists,
        activeCastTargetAPICheckedAt = runtime.activeCastTargetAPICheckedAt,
        activeCastTargetHostile = runtime.activeCastTargetHostile,
        activeCastTargetHostileCheckedAt = runtime.activeCastTargetHostileCheckedAt,
        activeCastTargetUnitExists = runtime.activeCastTargetUnitExists,
        activeCastTargetUnitCheckedAt = runtime.activeCastTargetUnitCheckedAt,
        activeCastTargetClearResolved = runtime.activeCastTargetClearResolved,
        activeCastTargetClearedOnStart = runtime.activeCastTargetClearedOnStart,
        activeCastTargetClearSeen = runtime.activeCastTargetClearSeen,
        activeCastTargetClearCheckedAt = runtime.activeCastTargetClearCheckedAt,
        activeCastTargetClearEventAt = runtime.activeCastTargetClearEventAt,
        activeCastTargetClearTransitionMatched = runtime.activeCastTargetClearTransitionMatched,
        activeCastTargetClearBaselineExists = runtime.activeCastTargetClearBaselineExists,
        activeCastTargetClearLastKnownExists = runtime.activeCastTargetClearLastKnownExists,
        activeCastTargetClearTransitionAt = runtime.activeCastTargetClearTransitionAt,
        activeCastTargetClearTransitionFromExists = runtime.activeCastTargetClearTransitionFromExists,
        activeCastTargetClearTransitionToExists = runtime.activeCastTargetClearTransitionToExists,
        activeSpellID = runtime.activeSpellID,
        activeSpellAmbiguous = runtime.activeSpellAmbiguous,
        activeSpellPredictedAt = runtime.activeSpellPredictedAt,
        activeSpellAnchorAt = runtime.activeSpellAnchorAt,
        activeSpellNextSeqIndex = runtime.activeSpellNextSeqIndex,
        transitionCastStartAt = runtime.transitionCastStartAt,
        transitionCastBarID = runtime.transitionCastBarID,
        transitionCastKind = runtime.transitionCastKind,
        transitionIntoKind = runtime.transitionIntoKind,
        pendingStartAdvance = runtime.pendingStartAdvance,
        pendingStartAdvanceAt = runtime.pendingStartAdvanceAt,
        pendingStartAdvanceKind = runtime.pendingStartAdvanceKind,
        pendingSucceeded = runtime.pendingSucceeded,
        pendingSucceededAt = runtime.pendingSucceededAt,
        pendingInterrupted = runtime.pendingInterrupted,
        pendingInterruptedAt = runtime.pendingInterruptedAt,
        pendingBehavior = runtime.pendingBehavior,
        queuedAt = GetTime(),
    }
end

local function queue_pending_cast_snapshot(runtime)
    local snapshot = capture_pending_cast_snapshot(runtime)
    if not snapshot then return false end
    runtime.pendingResolvedCasts = runtime.pendingResolvedCasts or {}
    runtime.pendingResolvedCasts[#runtime.pendingResolvedCasts + 1] = snapshot
    return true
end

-- ==============================
-- 이름표 스냅샷 (L1 관측값)
-- ==============================
-- 원본의 EXDB._s(unit) 는 UnitLevel / UnitPowerType / UnitClassification 래퍼였음
function Observation.CollectObservedUnit(unit)
    local level = UnitLevel(unit)
    if issecretvalue(level) or type(level) ~= "number" or level <= 0 then level = nil end
    local power = UnitPowerType(unit)
    if issecretvalue(power) then power = nil else power = tonumber(power) end
    local classification = UnitClassification(unit)
    if issecretvalue(classification) then classification = nil end

    local in_combat = is_nameplate_in_combat(unit)
    local pre_combat_channeling = nil
    if in_combat ~= true then
        pre_combat_channeling = safe_unit_has_visible_channel_cast_bar_id(unit) == true
    end
    return {
        unit = unit,
        level = level,
        power = power,
        unitClassification = classification,
        isLieutenant = get_unit_is_lieutenant(unit),
        hasCreatureFamily = get_unit_has_creature_family(unit),
        inCombat = in_combat,
        preCombatChanneling = pre_combat_channeling,
    }
end

-- ==============================
-- 이름표 추적
-- ==============================
function Observation.TrackNameplate(unit, isHostileFn)
    unit = normalize_nameplate_unit(unit)
    if not unit then return end
    if type(isHostileFn) == "function" and not isHostileFn(unit) then return end
    if not unit_first_seen_at[unit] then
        unit_first_seen_at[unit] = GetTime()
    end
    runtime_by_unit[unit] = runtime_by_unit[unit] or {}
    runtime_by_unit[unit]._nameplateUnit = unit
end

function Observation.UntrackNameplate(unit, cancelFn)
    unit = normalize_nameplate_unit(unit)
    if not unit then return end
    local runtime = runtime_by_unit[unit]
    if runtime and type(cancelFn) == "function" then
        cancelFn(runtime)
    end
    unit_first_seen_at[unit] = nil
    pending_target_snapshot[unit] = nil
    pending_hostile_snapshot[unit] = nil
    observed_by_unit[unit] = nil
    runtime_by_unit[unit] = nil
end

function Observation.GetRuntimeObs(unit)
    unit = normalize_nameplate_unit(unit)
    if not unit then return nil end
    runtime_by_unit[unit] = runtime_by_unit[unit] or {}
    return runtime_by_unit[unit]
end

function Observation.GetRuntimeByUnit()
    return runtime_by_unit
end

function Observation.Reset()
    for unit in pairs(runtime_by_unit) do runtime_by_unit[unit] = nil end
    for unit in pairs(observed_by_unit) do observed_by_unit[unit] = nil end
    for unit in pairs(unit_first_seen_at) do unit_first_seen_at[unit] = nil end
    for unit in pairs(pending_target_snapshot) do pending_target_snapshot[unit] = nil end
    for unit in pairs(pending_hostile_snapshot) do pending_hostile_snapshot[unit] = nil end
end

-- 신원이 읽기 시작 후에 잠기면 출력층이 샘플을 한 번 보충: Excel 에 지문이 있을 때만 API 호출
function Observation.EnsureRuntimeTargetHostileFingerprint(runtime, kind)
    if type(runtime) ~= "table" or runtime.activeCastStartAt == nil then return false end
    local unit = type(runtime._nameplateUnit) == "string" and runtime._nameplateUnit or nil
    if not unit then return false end
    local seq = tonumber(runtime.activeCastSeq)
    if not seq then return false end
    return schedule_cast_target_hostile_snapshot(runtime, unit, kind or runtime.activeCastKind, seq)
end

function Observation.CollectTrackedNameplate(unit, isHostileFn, cancelFn, forceSnapshot, combatConfirmed)
    unit = normalize_nameplate_unit(unit)
    if not unit then return nil end
    if type(isHostileFn) == "function" and not isHostileFn(unit) then
        Observation.UntrackNameplate(unit, cancelFn)
        return nil
    end

    Observation.TrackNameplate(unit)

    local now = GetTime()
    local runtime = runtime_by_unit[unit]
    local unit_in_combat = combatConfirmed == true
    if runtime then
        if combatConfirmed ~= true then
            unit_in_combat = is_nameplate_in_combat(unit)
        end
        local was_in_combat = runtime.targetStateInCombat == true
        local cached_obs = observed_by_unit[unit]
        if unit_in_combat ~= true and type(cached_obs) == "table" and type(cached_obs.preCombatChanneling) == "boolean" then
            runtime.lastPreCombatChanneling = cached_obs.preCombatChanneling
        end
        runtime.targetStateInCombat = unit_in_combat
        if unit_in_combat == true and was_in_combat ~= true then
            reset_runtime_observed_cast_order(runtime)
            runtime._observedOrderCombatEnteredAt = get_combat_entered_at(unit)
            if type(cached_obs) == "table" and type(cached_obs.preCombatChanneling) == "boolean" then
                runtime.lastPreCombatChanneling = cached_obs.preCombatChanneling
            end
            start_runtime_target_state_tracking(runtime, unit, now)
        elseif unit_in_combat ~= true and was_in_combat == true then
            reset_runtime_target_state(runtime)
            reset_runtime_observed_cast_order(runtime)
            runtime._observedOrderCombatEnteredAt = nil
        end
        if unit_in_combat == true then
            runtime.engagedAt = runtime.engagedAt or now
        end
    end

    local first_seen_at = unit_first_seen_at[unit]
    local cached = observed_by_unit[unit]
    if not cached then
        if forceSnapshot == true or (first_seen_at and (now - first_seen_at) >= SNAPSHOT_DELAY) then
            cached = Observation.CollectObservedUnit(unit)
            observed_by_unit[unit] = cached
            if runtime and type(cached) == "table" and type(cached.preCombatChanneling) == "boolean" then
                runtime.lastPreCombatChanneling = cached.preCombatChanneling
            end
        end
    end

    if not cached then
        return {
            unit = unit,
            pending = true,
            firstSeenAt = first_seen_at,
            retryAfter = first_seen_at and math_max(0.02, SNAPSHOT_DELAY - (now - first_seen_at)) or SNAPSHOT_DELAY,
        }
    end

    cached.unit = unit
    cached.firstSeenAt = first_seen_at
    cached.inCombat = unit_in_combat == true
    if type(cached.preCombatChanneling) ~= "boolean" and runtime and type(runtime.lastPreCombatChanneling) == "boolean" then
        cached.preCombatChanneling = runtime.lastPreCombatChanneling
    end
    cached.sawCastStart = runtime and runtime.sawCastStart or false
    cached.sawChannelStart = runtime and runtime.sawChannelStart or false
    cached.sawInterrupted = runtime and runtime.sawInterrupted or false
    cached.firstCastAt = runtime and runtime.firstCastAt or nil
    cached.firstChannelAt = runtime and runtime.firstChannelAt or nil
    return cached
end

function Observation.MarkRuntimeObservation(unit, key)
    local runtime = Observation.GetRuntimeObs(unit)
    if not runtime or type(key) ~= "string" or key == "" then return end
    runtime[key] = true
    local now = GetTime()
    if key == "sawCastStart" and not runtime.firstCastAt then
        runtime.firstCastAt = now
        runtime.engagedAt = runtime.engagedAt or now
    elseif key == "sawChannelStart" and not runtime.firstChannelAt then
        runtime.firstChannelAt = now
        runtime.engagedAt = runtime.engagedAt or now
    elseif key == "sawInterrupted" and not runtime.firstInterruptedAt then
        runtime.firstInterruptedAt = now
        runtime.engagedAt = runtime.engagedAt or now
    end
end

-- ==============================
-- 시전 시작 / 종료 관측
-- ==============================
function Observation.BeginRuntimeCast(unit, kind, castBarID, combatConfirmed)
    local runtime = Observation.GetRuntimeObs(unit)
    if not runtime then return end
    local now = GetTime()
    if begin_runtime_combat_window(runtime, unit, now, combatConfirmed) ~= true then
        return false
    end
    runtime.engagedAt = runtime.engagedAt or now
    runtime._nameplateUnit = unit
    local next_kind = tostring(kind or "cast")

    local next_cast_bar_id = normalize_cast_bar_id(castBarID)
    local active_kind = tostring(runtime.activeCastKind or "")
    if runtime.activeCastStartAt
        and active_kind == next_kind
        and active_cast_matches(runtime, next_cast_bar_id) then
        return false
    end

    local interruptible_at = tonumber(runtime.channelRefreshOnInterruptibleAt)
    local is_interruptible_channel_refresh = next_kind == "channel"
        and active_kind == "channel"
        and runtime.activeCastStartAt ~= nil
        and runtime.pendingSucceeded ~= true
        and runtime.pendingInterrupted ~= true
        and active_spell_allows_interruptible_channel_refresh(runtime)
        and interruptible_at ~= nil
        and (now - interruptible_at) <= CHANNEL_REFRESH_INTERRUPTIBLE_WINDOW
        and tonumber(runtime.channelRefreshOnInterruptibleSeq) == tonumber(runtime.activeCastSeq)
        and next_cast_bar_id ~= nil
        and not active_cast_matches(runtime, next_cast_bar_id)
    if is_interruptible_channel_refresh then
        local previous_id = runtime.activeCastBarID
        runtime.activeCastBarID = next_cast_bar_id
        if TrashCD.UpdateObservedCastBarID then TrashCD.UpdateObservedCastBarID(runtime, previous_id) end
        runtime.channelRefreshOnInterruptibleAt = nil
        runtime.channelRefreshOnInterruptibleCastBarID = nil
        runtime.channelRefreshOnInterruptibleSeq = nil
        return false
    end

    local calibration = TrashCD.Calibration
    local previous = runtime.activeCastStartAt and runtime or runtime.recentFinishedCast
    local transition_spell = next_kind == "channel" and next_cast_bar_id ~= nil
        and calibration and calibration.ResolveCastChannelSpell(runtime, previous, now) or nil
    local is_cast_into_channel = transition_spell ~= nil
    runtime.recentFinishedCast = nil
    if not is_cast_into_channel
        and runtime.activeCastStartAt ~= nil
        and (runtime.pendingSucceeded == true or runtime.pendingInterrupted == true) then
        queue_pending_cast_snapshot(runtime)
    end
    local carried_spell_id = is_cast_into_channel and transition_spell.spellID or nil
    local carried_spell_ambiguous = is_cast_into_channel and previous.activeSpellAmbiguous or nil
    local carried_spell_predicted_at = is_cast_into_channel and previous.activeSpellPredictedAt or nil
    local carried_spell_anchor_at = is_cast_into_channel and previous.activeSpellAnchorAt or nil
    local carried_spell_next_seq_index = is_cast_into_channel and previous.activeSpellNextSeqIndex or nil
    local carried_observed_order = is_cast_into_channel and tonumber(previous.activeCastObservedOrder) or nil

    runtime.transitionCastStartAt = nil
    runtime.transitionCastBarID = nil
    runtime.transitionCastKind = nil
    runtime.transitionIntoKind = nil
    if is_cast_into_channel then
        runtime.transitionCastStartAt = tonumber(previous.activeCastStartAt)
        runtime.transitionCastBarID = previous.activeCastBarID
        runtime.transitionCastKind = "cast"
        runtime.transitionIntoKind = next_kind
        mark_behavior(runtime, "cast_into_channel", now)
    end

    local best_spell_id = nil
    local best_predicted_at = nil
    local best_delta = math_huge
    local best_tie_count = 0
    local next_spell_start_at = runtime.nextSpellStartAt
    local cast_start_eligible = type(runtime.spellCastStartVoiceEligible) == "table" and runtime.spellCastStartVoiceEligible or nil
    local cast_start_kind_eligible = type(runtime.spellCastStartKindEligible) == "table" and runtime.spellCastStartKindEligible or nil
    if type(next_spell_start_at) == "table" then
        for spell_id, predicted_at in pairs(next_spell_start_at) do
            local sid = tonumber(spell_id)
            local pn = tonumber(predicted_at)
            local expected_kind = sid and cast_start_kind_eligible and cast_start_kind_eligible[sid] or nil
            if sid and pn and cast_start_eligible and cast_start_eligible[sid] == true and expected_kind == next_kind then
                local delta = math_abs(now - pn)
                if delta < (best_delta - 0.05) then
                    best_delta = delta
                    best_spell_id = sid
                    best_predicted_at = pn
                    best_tie_count = 1
                elseif math_abs(delta - best_delta) <= 0.05 then
                    best_tie_count = best_tie_count + 1
                end
            end
        end
    end
    if carried_spell_id then
        best_spell_id = carried_spell_id
        best_tie_count = carried_spell_ambiguous and 2 or 1
        best_predicted_at = carried_spell_predicted_at
    end
    runtime.activeCastKind = next_kind
    runtime.activeCastBarID = next_cast_bar_id
    runtime.activeCastStartAt = now
    runtime.activeObservedSpellID = nil
    runtime.activeCastSeq = (tonumber(runtime.activeCastSeq) or 0) + 1
    if not is_cast_into_channel then
        runtime.observedOpeningCastCount = (tonumber(runtime.observedOpeningCastCount) or 0) + 1
    end
    runtime.activeCastObservedOrder = carried_observed_order or tonumber(runtime.observedOpeningCastCount)
    local sync_target_api = safe_unit_should_display_spell_target_name(unit)
    local sync_target_exists = safe_unit_target_token_exists(unit)
    runtime.activeCastTargetExists = sync_target_exists
    runtime.activeCastTargetCheckedAt = sync_target_exists ~= nil and now or nil
    runtime.activeCastTargetAPIExists = sync_target_api
    runtime.activeCastTargetAPICheckedAt = sync_target_api ~= nil and now or nil
    runtime.activeCastTargetHostile = nil
    runtime.activeCastTargetHostileCheckedAt = nil
    runtime.activeCastTargetUnitExists = sync_target_exists
    runtime.activeCastTargetUnitCheckedAt = sync_target_exists ~= nil and now or nil
    runtime.activeCastTargetClearResolved = false
    runtime.activeCastTargetClearedOnStart = nil
    runtime.activeCastTargetClearSeen = false
    runtime.activeCastTargetClearCheckedAt = nil
    runtime.activeCastTargetClearEventAt = nil
    runtime.activeCastTargetClearTransitionMatched = false
    runtime.activeCastTargetClearBaselineExists = runtime.targetStateExists
    runtime.activeCastTargetClearLastKnownExists = runtime.targetStateExists
    runtime.activeCastTargetClearTransitionAt = nil
    runtime.activeCastTargetClearTransitionFromExists = nil
    runtime.activeCastTargetClearTransitionToExists = nil
    runtime.activeCastTargetSwitchResolved = false
    runtime.activeCastTargetSwitched = nil
    runtime.activeCastTargetSwitchCheckedAt = nil
    runtime._voicePlayedForSeq = nil
    runtime.channelRefreshOnInterruptibleAt = nil
    runtime.channelRefreshOnInterruptibleCastBarID = nil
    runtime.channelRefreshOnInterruptibleSeq = nil
    runtime.activeSpellID = best_spell_id
    runtime.activeSpellAmbiguous = best_tie_count > 1
    runtime.activeSpellPredictedAt = best_predicted_at
    runtime.activeSpellAnchorAt = carried_spell_anchor_at or
        (best_spell_id and runtime.nextSpellAnchorAt and runtime.nextSpellAnchorAt[best_spell_id] or nil)
    runtime.activeSpellNextSeqIndex = carried_spell_next_seq_index or
        (best_spell_id and runtime.nextSpellSeqIndex and runtime.nextSpellSeqIndex[best_spell_id] or nil)
    if not is_cast_into_channel then
        runtime.pendingStartAdvance = true
        runtime.pendingStartAdvanceAt = now
        runtime.pendingStartAdvanceKind = next_kind
    else
        runtime.pendingStartAdvance = false
        runtime.pendingStartAdvanceAt = nil
        runtime.pendingStartAdvanceKind = nil
    end
    runtime.pendingSucceeded = false
    runtime.pendingSucceededAt = nil
    runtime.pendingInterrupted = false
    runtime.pendingInterruptedAt = nil
    runtime.pendingBehavior = nil
    runtime.scheduleDirty = true
    schedule_cast_target_snapshot(runtime, unit, next_kind, next_cast_bar_id, runtime.activeCastSeq)
    schedule_cast_target_hostile_snapshot(runtime, unit, next_kind, runtime.activeCastSeq)
    -- 12.1 에서 구 TargetClear / TargetSwitch 지문 비활성: 필드만 호환용으로 유지
    return true
end

function Observation.MarkRuntimeUnitTarget(unit)
    local runtime = Observation.GetRuntimeObs(unit)
    if not runtime then return end
    if is_nameplate_in_combat(unit) ~= true then return end
    local now = GetTime()
    append_runtime_target_switch_event(runtime, now)
    update_runtime_target_state(runtime, unit, now)
    if runtime.activeCastStartAt and runtime.activeCastTargetClearResolved ~= true then
        runtime.activeCastTargetClearSeen = true
        runtime.activeCastTargetClearEventAt = now
    end
end

function Observation.MarkRuntimeCastStop(unit, castBarID)
    local runtime = Observation.GetRuntimeObs(unit)
    if not runtime then return end
    if tostring(runtime.activeCastKind or "") ~= "cast" then return end
    if active_cast_matches(runtime, castBarID) then
        runtime.pendingSucceeded = true
        runtime.pendingSucceededAt = GetTime()
        runtime.pendingBehavior = "cast_success"
        runtime.recentFinishedCast = capture_pending_cast_snapshot(runtime)
        runtime.scheduleDirty = true
    end
end

function Observation.MarkRuntimeInterrupted(unit, castBarID)
    local runtime = Observation.GetRuntimeObs(unit)
    if not runtime then return end
    if runtime.recentFinishedCast and castBarID ~= nil
        and runtime.recentFinishedCast.activeCastBarID == castBarID then
        runtime.recentFinishedCast = nil
    end
    if active_cast_matches(runtime, castBarID) then
        local active_kind = tostring(runtime.activeCastKind or "")
        runtime.pendingInterrupted = true
        runtime.pendingInterruptedAt = GetTime()
        runtime.pendingBehavior = resolve_result_kind(active_kind, false)
    else
        mark_behavior(runtime, "cast_interrupted", GetTime())
    end
    runtime.scheduleDirty = true
end

function Observation.MarkRuntimeInterruptible(unit, castBarID)
    local runtime = Observation.GetRuntimeObs(unit)
    if not runtime then return end
    if tostring(runtime.activeCastKind or "") ~= "channel" or not runtime.activeCastStartAt then return end
    if castBarID ~= nil and not active_cast_matches(runtime, castBarID) then return end
    if not active_spell_allows_interruptible_channel_refresh(runtime) then return end
    runtime.channelRefreshOnInterruptibleAt = GetTime()
    runtime.channelRefreshOnInterruptibleCastBarID = normalize_cast_bar_id(runtime.activeCastBarID)
    runtime.channelRefreshOnInterruptibleSeq = runtime.activeCastSeq
end

function Observation.MarkRuntimeChannelStop(unit, castBarID, interruptedBy)
    local runtime = Observation.GetRuntimeObs(unit)
    if not runtime then return end
    if runtime.activeCastKind == "channel" and active_cast_matches(runtime, castBarID) then
        if interruptedBy ~= nil then
            runtime.pendingInterrupted = true
            runtime.pendingInterruptedAt = GetTime()
            runtime.pendingBehavior = resolve_result_kind(runtime.activeCastKind, false)
            runtime.scheduleDirty = true
            return
        end
        runtime.pendingSucceeded = true
        runtime.pendingSucceededAt = GetTime()
        runtime.pendingBehavior = resolve_result_kind(runtime.activeCastKind, true)
    end
    runtime.scheduleDirty = true
end

function Observation.ClearRuntimeActiveCast(unit, castBarID)
    local runtime = Observation.GetRuntimeObs(unit)
    if not runtime then return end
    if castBarID ~= nil and not active_cast_matches(runtime, castBarID) then return end
    runtime.recentFinishedCast = nil
    runtime.activeCastKind = nil
    runtime.activeCastBarID = nil
    runtime.activeCastStartAt = nil
    runtime.activeObservedSpellID = nil
    runtime.activeCastObservedOrder = nil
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
    runtime.pendingSucceeded = false
    runtime.pendingSucceededAt = nil
    runtime.pendingInterrupted = false
    runtime.pendingInterruptedAt = nil
    runtime.pendingBehavior = nil
    runtime.pendingStartAdvance = false
    runtime.pendingStartAdvanceAt = nil
    runtime.pendingStartAdvanceKind = nil
    runtime.scheduleDirty = true
end

function Observation.CollectActiveNameplates(isHostileFn, cancelFn)
    local out = {}
    for i = 1, MAX_NAMEPLATES do
        local unit = "nameplate" .. i
        if type(isHostileFn) == "function" and isHostileFn(unit) then
            local cached = Observation.CollectTrackedNameplate(unit, isHostileFn, cancelFn, false)
            if cached then out[#out + 1] = cached end
        else
            Observation.UntrackNameplate(unit, cancelFn)
        end
    end
    return out
end
end

-- ==============================
-- [Population]
-- ==============================
do

local Population = {}
TrashCD.Population = Population

-- ==============================
-- 캐싱
-- ==============================
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local pairs = pairs
local string_format = string.format
local tonumber = tonumber
local tostring = tostring
local type = type

local Context = TrashCD.Context

-- 던전 → 우두머리 단계 → npcID → 남은 수량
local remaining_by_map_and_stage = {}
local population_context = nil
local reservation_revision = 0

-- ==============================
-- 헬퍼
-- ==============================
-- 예약 수명 추적용: 디버그 켜졌을 때만 출력
local function debug_trace(msg)
    TrashCD.DebugPrint("Population " .. msg)
end

local function runtime_label(runtime)
    return string_format("unit=%s npc=%s", tostring(type(runtime) == "table" and runtime._debugUnit or "?"),
        tostring(type(runtime) == "table" and runtime._populationNPCID or "?"))
end

local function get_current_map_id(explicit_map_id)
    local map_id = tonumber(explicit_map_id)
    if map_id and map_id > 0 then return map_id end
    return TrashCD.Data.GetCurrentTrashMapID()
end

local function get_current_boss_stage()
    local stage = tonumber(Context.bossProgressIndex) or 0
    -- 첫 풀링에서는 시나리오 criteria 가 아직 로딩 중일 수 있음: 1번 우두머리 전으로 간주
    return stage > 0 and stage or 1
end

local function get_configured_count(row, stage)
    local counts = type(row) == "table" and row.bossCounts or nil
    local count = type(counts) == "table" and tonumber(counts[stage]) or nil
    if count == nil then return nil end
    return math_max(0, math_floor(count))
end

local function get_configured_priority(row, stage)
    local priorities = type(row) == "table" and row.bossPriorities or nil
    if type(priorities) == "table" then return tonumber(priorities[stage]) end
    -- 구 자료의 단일 priority 값 호환: 새 표는 bossPriorities 를 채울 것
    return tonumber(type(row) == "table" and row.priority)
end

local function get_stage_pool(map_id, stage)
    if not map_id or not stage then return nil end
    local by_map = remaining_by_map_and_stage[map_id]
    if type(by_map) ~= "table" then
        by_map = {}
        remaining_by_map_and_stage[map_id] = by_map
    end
    local pool = by_map[stage]
    if type(pool) ~= "table" then
        pool = {}
        by_map[stage] = pool
    end
    return pool
end

local function get_remaining(row, map_id, stage)
    local initial = get_configured_count(row, stage)
    if initial == nil or not map_id then return nil end
    local npc_id = tonumber(type(row) == "table" and row.npcID)
    if not npc_id then return nil end
    local pool = get_stage_pool(map_id, stage)
    if pool[npc_id] == nil then pool[npc_id] = initial end
    return tonumber(pool[npc_id]) or 0
end

-- ==============================
-- 기능: 수량 풀
-- ==============================
function Population.Reset()
    for key in pairs(remaining_by_map_and_stage) do remaining_by_map_and_stage[key] = nil end
    reservation_revision = reservation_revision + 1
end

function Population.IsRowEligible(row, explicitMapID, options)
    if type(row) ~= "table" then return true end

    options = type(options) == "table" and options or {}

    if type(row.bossEncounter) == "boolean" and row.bossEncounter ~= (Context.isBossEncounter == true) then
        return false, "boss-encounter"
    end

    if options.ignoreBossCounts ~= true then
        local map_id = get_current_map_id(explicitMapID)
        local stage = get_current_boss_stage()
        local remaining = get_remaining(row, map_id, stage)
        if remaining ~= nil and remaining <= 0 then
            return false, "boss-count-exhausted"
        end
    end
    return true
end

local function clear_runtime_reservation(runtime, source)
    runtime._populationMapID = nil
    runtime._populationStage = nil
    runtime._populationNPCID = nil
    runtime._populationInitialCount = nil
    runtime._populationReserved = nil
    runtime._populationRevision = nil
    runtime._populationDeathConsumed = nil
    runtime._populationResolutionSource = source
end

local function release_runtime_reservation(runtime)
    if type(runtime) ~= "table" or runtime._populationReserved ~= true then return false end

    local revision = tonumber(runtime._populationRevision)
    local map_id = tonumber(runtime._populationMapID)
    local stage = tonumber(runtime._populationStage)
    local npc_id = tonumber(runtime._populationNPCID)
    local initial = tonumber(runtime._populationInitialCount)
    if revision == reservation_revision and map_id and stage and npc_id and initial then
        local pool = get_stage_pool(map_id, stage)
        local remaining = tonumber(pool[npc_id])
        if remaining ~= nil then
            pool[npc_id] = math_min(math_max(0, math_floor(initial)), math_max(0, remaining) + 1)
            debug_trace(string_format("release %s map=%s stage=%s remaining=%s->%s",
                runtime_label(runtime), tostring(map_id), tostring(stage), tostring(remaining), tostring(pool[npc_id])))
        end
    else
        debug_trace(string_format("release-skipped %s revision=%s currentRevision=%s map=%s stage=%s",
            runtime_label(runtime), tostring(revision), tostring(reservation_revision), tostring(map_id), tostring(stage)))
    end
    return true
end

local function reserve_runtime(runtime, row, map_id, stage, npc_id, initial, source)
    local remaining = get_remaining(row, map_id, stage)
    if remaining == nil or remaining <= 0 then
        debug_trace(string_format("reserve-refused unit=%s npc=%s map=%s stage=%s remaining=%s",
            tostring(runtime and runtime._debugUnit or "?"), tostring(npc_id), tostring(map_id), tostring(stage),
            tostring(remaining)))
        clear_runtime_reservation(runtime, source)
        return false
    end

    local pool = get_stage_pool(map_id, stage)
    pool[npc_id] = math_max(0, remaining - 1)
    runtime._populationMapID = map_id
    runtime._populationStage = stage
    runtime._populationNPCID = npc_id
    runtime._populationInitialCount = initial
    runtime._populationReserved = true
    runtime._populationRevision = reservation_revision
    runtime._populationDeathConsumed = nil
    runtime._populationResolutionSource = source
    debug_trace(string_format("reserve %s map=%s stage=%s remaining=%s->%s source=%s",
        runtime_label(runtime), tostring(map_id), tostring(stage), tostring(remaining), tostring(pool[npc_id]),
        tostring(source)))
    return true
end

function Population.MarkResolved(runtime, candidate, explicitMapID, source, inCombat)
    if type(runtime) ~= "table" or type(candidate) ~= "table" then return end
    local row = type(candidate.row) == "table" and candidate.row or candidate
    local map_id = get_current_map_id(explicitMapID)
    local stage = get_current_boss_stage()
    local npc_id = tonumber(candidate.npcID or row.npcID)
    local initial = get_configured_count(row, stage)

    if runtime._populationReserved == true
        and tonumber(runtime._populationRevision) == reservation_revision
        and tonumber(runtime._populationMapID) == map_id
        and tonumber(runtime._populationStage) == stage
        and tonumber(runtime._populationNPCID) == npc_id then
        runtime._populationResolutionSource = source
        return
    end

    release_runtime_reservation(runtime)
    if inCombat ~= true or not (map_id and stage and npc_id and initial ~= nil) then
        clear_runtime_reservation(runtime, source)
        return
    end
    reserve_runtime(runtime, row, map_id, stage, npc_id, initial, source)
end

-- 이름표를 잃은 임시 예약은 반환해야 함: 사망이 확인된 예약은 정식 소비로 전환되어 반환하지 않음
function Population.ReleaseRuntimeReservation(runtime, source)
    if type(runtime) ~= "table" then return false end
    local released = false
    if runtime._populationReserved == true and runtime._populationDeathConsumed ~= true then
        released = release_runtime_reservation(runtime) == true
    end
    clear_runtime_reservation(runtime, source or "runtime-released")
    return released
end

function Population.SelectPriority(candidates, obs, runtime, explicitMapID)
    if type(candidates) ~= "table" or #candidates <= 1 or type(obs) ~= "table" or obs.inCombat ~= true then
        return nil
    end

    local best = nil
    local best_priority = nil
    local tied = false
    local stage = get_current_boss_stage()
    for i = 1, #candidates do
        local candidate = candidates[i]
        local priority = get_configured_priority(type(candidate) == "table" and candidate.row or nil, stage)
        if priority ~= nil then
            if best_priority == nil or priority > best_priority then
                best = candidate
                best_priority = priority
                tied = false
            elseif priority == best_priority then
                tied = true
            end
        end
    end
    if not best or tied then return nil end
    return best
end

function Population.OnUnitDead(runtime)
    if type(runtime) ~= "table" or runtime._populationReserved ~= true or runtime._populationDeathConsumed == true then
        return false
    end
    -- 성공적으로 식별될 때 이미 수량을 예약함: 사망은 runtime 소비만 표시, 다시 차감하지 않음
    runtime._populationDeathConsumed = true
    debug_trace(string_format("death-consumed %s map=%s stage=%s",
        runtime_label(runtime), tostring(runtime._populationMapID), tostring(runtime._populationStage)))
    return true
end

-- ==============================
-- 던전 진입/이탈 수명 (Core 의 컨텍스트 갱신에서 호출)
-- 쐐기 중에는 던전을 나갔다 와도 수량 풀 유지, 일반 던전에서는 나갈 때 초기화
-- ==============================
function Population.SyncContext()
    if not Context.inInstance then return end
    population_context = population_context or {}
    population_context.inMythicPlus = Context.inMythicPlus == true
end

function Population.OnInstanceChanged(in_instance, old_in_instance)
    if in_instance then
        Population.SyncContext()
        return
    end
    if old_in_instance and type(population_context) == "table" and population_context.inMythicPlus ~= true then
        Population.Reset()
    end
    population_context = nil
end

function Population.OnMythicPlusRunStart()
    if Context.inMythicPlus then
        Population.Reset()
        Population.SyncContext()
    end
end
end

-- ==============================
-- [CoPresence]
-- ==============================
do

-- 이름표 간 교차 L1 증거: 긍정 동행 증거는 Runtime 신원 잠금이 필요
-- Runtime 이 별도로 임시 타임아웃 폴백을 요청할 수 있지만 신원 증거나 잠금이 되지는 않음
local CoPresence = {}
TrashCD.CoPresence = CoPresence

-- ==============================
-- 캐싱
-- ==============================
local next = next
local pairs = pairs
local table_sort = table.sort
local tonumber = tonumber
local type = type

local by_map = {}

-- ==============================
-- 헬퍼
-- ==============================
local function get_map_bucket(map_id, create)
    local mid = tonumber(map_id)
    if not mid then return nil end
    local bucket = by_map[mid]
    if type(bucket) ~= "table" and create == true then
        bucket = {}
        by_map[mid] = bucket
    end
    return type(bucket) == "table" and bucket or nil
end

function CoPresence.Reset()
    for key in pairs(by_map) do by_map[key] = nil end
end

function CoPresence.UnregisterRuntime(runtime)
    if type(runtime) ~= "table" then return end
    local map_id = tonumber(runtime._coPresenceMapID)
    local npc_id = tonumber(runtime._coPresenceNPCID)
    if map_id and npc_id then
        local bucket = get_map_bucket(map_id, false)
        local runtimes = bucket and bucket[npc_id]
        if type(runtimes) == "table" then
            runtimes[runtime] = nil
            if next(runtimes) == nil then bucket[npc_id] = nil end
        end
        if bucket and next(bucket) == nil then by_map[map_id] = nil end
    end
    runtime._coPresenceMapID = nil
    runtime._coPresenceNPCID = nil
end

function CoPresence.MarkRuntimeLocked(runtime, mapID, npcID)
    if type(runtime) ~= "table" then return false end
    local mid = tonumber(mapID)
    local nid = tonumber(npcID)
    if not (mid and nid) then
        CoPresence.UnregisterRuntime(runtime)
        return false
    end
    if tonumber(runtime._coPresenceMapID) == mid and tonumber(runtime._coPresenceNPCID) == nid then
        return false
    end
    CoPresence.UnregisterRuntime(runtime)
    local bucket = get_map_bucket(mid, true)
    bucket[nid] = type(bucket[nid]) == "table" and bucket[nid] or {}
    bucket[nid][runtime] = true
    runtime._coPresenceMapID = mid
    runtime._coPresenceNPCID = nid
    return true
end

local function sorted_npc_ids(set)
    local out = {}
    for npc_id in pairs(type(set) == "table" and set or {}) do
        local id = tonumber(npc_id)
        if id then out[#out + 1] = id end
    end
    table_sort(out)
    return out
end

local function get_candidate_companions(candidate)
    local row = type(candidate) == "table" and candidate.row or nil
    local companions = type(candidate) == "table" and candidate.coPresenceNPCIDs or nil
    if type(companions) ~= "table" then
        companions = type(row) == "table" and row.coPresenceNPCIDs or nil
    end
    return type(companions) == "table" and companions or nil
end

local function has_companion_requirement(candidate)
    local companions = get_candidate_companions(candidate)
    return type(companions) == "table" and next(companions) ~= nil
end

local function candidate_matches_present_companion(candidate, present_by_npc_id)
    local companions = get_candidate_companions(candidate)
    if type(companions) ~= "table" then return false end
    for npc_id in pairs(companions) do
        if present_by_npc_id[tonumber(npc_id)] == true then return true end
    end
    return false
end

local function collect_present_by_npc_id(runtime, map_id)
    local bucket = get_map_bucket(map_id, false)
    if type(bucket) ~= "table" then return {} end
    local present_by_npc_id = {}
    for npc_id, runtimes in pairs(bucket) do
        if type(runtimes) == "table" then
            for locked_runtime in pairs(runtimes) do
                if locked_runtime ~= runtime then
                    present_by_npc_id[tonumber(npc_id)] = true
                    break
                end
            end
        end
    end
    return present_by_npc_id
end

function CoPresence.HasCompanionRequirement(candidates)
    if type(candidates) ~= "table" then return false end
    for i = 1, #candidates do
        if has_companion_requirement(candidates[i]) then return true end
    end
    return false
end

-- 타임아웃 후 잠정 표시/타이머 전용: 긍정 동행 증거가 없는 의존 후보는 임시로 제외
-- 하나만 남을 때만 반환: 호출자는 이것을 신원 잠금에 쓰면 안 됨
function CoPresence.GetTentativeFallback(candidates, runtime, mapID)
    if type(candidates) ~= "table" or #candidates <= 1 then return nil end
    local present_by_npc_id = collect_present_by_npc_id(runtime, mapID)
    local filtered = {}
    local removed_any = false
    for i = 1, #candidates do
        local candidate = candidates[i]
        local has_requirement = has_companion_requirement(candidate)
        local has_positive_match = has_requirement and candidate_matches_present_companion(candidate, present_by_npc_id)
        if has_requirement and not has_positive_match then
            removed_any = true
        else
            filtered[#filtered + 1] = candidate
        end
    end
    if removed_any and #filtered == 1 then return filtered[1] end
    return nil
end

function CoPresence.FilterCandidates(candidates, runtime, mapID, trace)
    if type(candidates) ~= "table" or #candidates <= 1 then
        return candidates, false, trace == true and {
            mapID = tonumber(mapID), inputCount = type(candidates) == "table" and #candidates or 0,
            outputCount = type(candidates) == "table" and #candidates or 0,
            reason = "not-ambiguous",
        } or nil
    end
    local bucket = get_map_bucket(mapID, false)
    if type(bucket) ~= "table" then
        return candidates, false, trace == true and {
            mapID = tonumber(mapID), inputCount = #candidates, outputCount = #candidates, reason = "no-locked-companion",
        } or nil
    end

    local present_by_npc_id = collect_present_by_npc_id(runtime, mapID)
    if next(present_by_npc_id) == nil then
        return candidates, false, trace == true and {
            mapID = tonumber(mapID), inputCount = #candidates, outputCount = #candidates, reason = "no-other-locked-companion",
        } or nil
    end

    local matched = {}
    local debug = trace == true and {
        mapID = tonumber(mapID),
        inputCount = #candidates,
        lockedNPCIDs = sorted_npc_ids(present_by_npc_id),
        candidates = {},
    } or nil
    for i = 1, #candidates do
        local candidate = candidates[i]
        local is_match = candidate_matches_present_companion(candidate, present_by_npc_id)
        if debug then
            debug.candidates[#debug.candidates + 1] = {
                npcID = tonumber(type(candidate) == "table" and candidate.npcID),
                requiredNPCIDs = sorted_npc_ids(get_candidate_companions(candidate)),
                matched = is_match == true,
            }
        end
        if is_match then matched[#matched + 1] = candidate end
    end

    -- 긍정 동행 일치만 목록을 좁힐 수 있음. 동행이 없거나 일치 관계가 없으면
    -- 모든 후보를 그대로 두며 다른 NPC 신원을 암시할 수 없음
    if #matched == 0 then
        if debug then
            debug.outputCount = #candidates
            debug.applied = false
            debug.reason = "no-positive-match"
        end
        return candidates, false, debug
    end
    if debug then
        debug.outputCount = #matched
        debug.applied = #matched < #candidates
        debug.reason = debug.applied and "positive-match" or "all-matched"
    end
    return matched, #matched < #candidates, debug
end
end

-- ==============================
-- [KingsRestWaves]
-- ==============================
do

local KingsRestWaves = {}
TrashCD.KingsRestWaves = KingsRestWaves

local KINGS_REST_MAP_ID = 1762 -- 왕들의 안식처 인스턴스 ID
local DAHAZI_SEPULCHER_AREA_ID = 94539
local JOIN_WINDOW = 0.20
local READY_DELAY = 0.50
local MIN_BATCH_MEMBERS = 2
local DUE_TOLERANCE = 0.005

local ROOM_AREA_SET = { [DAHAZI_SEPULCHER_AREA_ID] = true }

-- ==============================
-- 캐싱
-- ==============================
local C_Timer = C_Timer
local GetTime = GetTime
local math_max = math.max
local next = next
local pairs = pairs
local tonumber = tonumber
local type = type

local Context = TrashCD.Context

local unit_batches = {}
local released_units = {}
local next_batch_id = 0
local generation = 0
local current_batch = nil
local refresh_callback = nil

-- 예약된 배치 타이머 (정적 콜백 하나가 처리 — 익명 클로저 없음)
local pending_batches = {}
local batch_timer_due = nil
local process_batches

-- ==============================
-- 헬퍼
-- ==============================
local normalize_nameplate_unit = dodo.Encounter.NormalizeNameplateUnit

local function get_current_map_id()
    local map_id = tonumber(Context.mapID) or 0
    return map_id > 0 and map_id or nil
end

function KingsRestWaves.IsActive(mapID)
    local current_map_id = tonumber(mapID) or get_current_map_id()
    if current_map_id ~= KINGS_REST_MAP_ID then return false end
    return TrashCD.Data.IsCurrentWMOAreaSetAllowed(ROOM_AREA_SET) == true
end

local function snapshot_summary(summary)
    if type(summary) ~= "table" then return nil end
    return {
        hasLevel90 = summary.hasLevel90 == true,
        hasCreatureFamily = summary.hasCreatureFamily == true,
        hasLevel90Power0 = summary.hasLevel90Power0 == true,
        level91Count = math_max(0, tonumber(summary.level91Count) or 0),
    }
end

function KingsRestWaves.SetRefreshCallback(callback)
    refresh_callback = type(callback) == "function" and callback or nil
end

function KingsRestWaves.Reset()
    generation = generation + 1
    next_batch_id = 0
    current_batch = nil
    for unit in pairs(unit_batches) do unit_batches[unit] = nil end
    for unit in pairs(released_units) do released_units[unit] = nil end
    for batch in pairs(pending_batches) do pending_batches[batch] = nil end
end

local function get_batch_active_l1_members(batch)
    local count = 0
    local units = {}
    local state = TrashCD.State
    for unit in pairs(type(batch) == "table" and batch.units or {}) do
        local row = state and state.GetUnit(unit) or nil
        if type(row) == "table" and row.active == true and row.l1Observed == true then
            count = count + 1
            units[unit] = true
        end
    end
    return count, units
end

local function request_refresh(units, reason)
    if refresh_callback and type(units) == "table" and next(units) ~= nil then
        refresh_callback(units, reason)
    end
end

local function release_batch(batch, reason)
    if type(batch) ~= "table" or batch.released == true or batch.ready == true then return end
    batch.released = true
    local units = {}
    for unit in pairs(batch.units) do
        if unit_batches[unit] == batch then
            unit_batches[unit] = nil
            released_units[unit] = true
            units[unit] = true
        end
    end
    request_refresh(units, reason or "kings-rest-batch-release")
end

local function finalize_batch(batch)
    if batch.generation ~= generation or type(batch) ~= "table" or batch.released == true or batch.ready == true then
        return
    end
    local member_count, units = get_batch_active_l1_members(batch)
    if member_count < MIN_BATCH_MEMBERS then
        release_batch(batch, "kings-rest-batch-too-small")
        return
    end
    local state = TrashCD.State
    local summary = state and state.GetActiveL1Summary() or nil
    batch.summary = snapshot_summary(summary)
    if not batch.summary then
        release_batch(batch, "kings-rest-wave-no-summary")
        return
    end
    batch.ready = true
    batch.summaryRevision = summary
    request_refresh(units, "kings-rest-wave-ready")
end

local function arm_batch_timer(due)
    if batch_timer_due and batch_timer_due <= due then return end
    batch_timer_due = due
    C_Timer.After(math_max(0, due - GetTime()), process_batches)
end

local function schedule_ready(batch)
    if type(batch) ~= "table" or batch.ready == true or batch.released == true or batch.readyScheduled == true then
        return
    end
    batch.readyScheduled = true
    batch.readyDue = GetTime() + READY_DELAY
    pending_batches[batch] = true
    arm_batch_timer(batch.readyDue)
end

local function schedule_single_member_release(batch)
    if type(batch) ~= "table" or batch.releaseScheduled == true then return end
    batch.releaseScheduled = true
    batch.releaseDue = GetTime() + JOIN_WINDOW
    pending_batches[batch] = true
    arm_batch_timer(batch.releaseDue)
end

process_batches = function()
    batch_timer_due = nil
    local now = GetTime()
    local next_due = nil
    for batch in pairs(pending_batches) do
        if batch.generation ~= generation or batch.ready == true or batch.released == true then
            pending_batches[batch] = nil
        else
            local release_due = batch.releaseDue
            if release_due and release_due <= now + DUE_TOLERANCE then
                batch.releaseDue = nil
                if tonumber(batch.memberCount) < MIN_BATCH_MEMBERS then
                    release_batch(batch, "kings-rest-single-release")
                else
                    schedule_ready(batch)
                end
            end
            local ready_due = batch.readyDue
            if ready_due and ready_due <= now + DUE_TOLERANCE then
                batch.readyDue = nil
                finalize_batch(batch)
            end
            if batch.ready == true or batch.released == true or (not batch.releaseDue and not batch.readyDue) then
                pending_batches[batch] = nil
            else
                local due = batch.releaseDue
                if batch.readyDue and (not due or batch.readyDue < due) then due = batch.readyDue end
                if due and (not next_due or due < next_due) then next_due = due end
            end
        end
    end
    if next_due then arm_batch_timer(next_due) end
end

local function new_batch(now)
    next_batch_id = next_batch_id + 1
    local batch = {
        id = next_batch_id,
        generation = generation,
        startedAt = tonumber(now) or GetTime(),
        units = {},
        memberCount = 0,
    }
    current_batch = batch
    schedule_single_member_release(batch)
    return batch
end

local function enroll_unit(unit, now)
    local batch = unit_batches[unit]
    if type(batch) == "table" then return batch end
    if released_units[unit] == true then return nil end

    batch = current_batch
    if type(batch) ~= "table" or batch.ready == true or batch.released == true
        or (tonumber(now) or GetTime()) - (tonumber(batch.startedAt) or 0) > JOIN_WINDOW then
        batch = new_batch(now)
    end

    batch.units[unit] = true
    batch.memberCount = (tonumber(batch.memberCount) or 0) + 1
    unit_batches[unit] = batch
    if batch.memberCount >= MIN_BATCH_MEMBERS then schedule_ready(batch) end
    return batch
end

-- ==============================
-- 이름표 이벤트
-- ==============================
-- 이름표가 추가되면 먼저 배치를 만들어 첫 이름표가 같은 웨이브 나머지가 합류하기 전에 확정 잠금되는 것을 방지
function KingsRestWaves.OnNameplateAdded(unit, mapID)
    unit = normalize_nameplate_unit(unit)
    if not unit or KingsRestWaves.IsActive(mapID) ~= true then return false end
    released_units[unit] = nil
    return enroll_unit(unit, GetTime()) ~= nil
end

function KingsRestWaves.OnL1Snapshot(unit, mapID)
    unit = normalize_nameplate_unit(unit)
    if not unit or KingsRestWaves.IsActive(mapID) ~= true then return false end
    if released_units[unit] == true then return false end
    return enroll_unit(unit, GetTime()) ~= nil
end

function KingsRestWaves.OnNameplateRemoved(unit)
    unit = normalize_nameplate_unit(unit)
    if not unit then return end
    local batch = unit_batches[unit]
    if type(batch) == "table" and batch.units[unit] == true then
        batch.units[unit] = nil
        batch.memberCount = math_max(0, (tonumber(batch.memberCount) or 1) - 1)
    end
    unit_batches[unit] = nil
    released_units[unit] = nil
end

-- ==============================
-- 배치 조건 판정
-- ==============================
local function is_room_scoped_row(row)
    return type(row) == "table"
        and type(row.wmoAreaIDs) == "table"
        and row.wmoAreaIDs[DAHAZI_SEPULCHER_AREA_ID] == true
end

local function has_batch_condition(row)
    return type(row) == "table"
        and type(row.groupHasLevel90) == "boolean"
        and type(row.groupHasCreatureFamily) == "boolean"
        and type(row.groupHasLevel90Power0) == "boolean"
end

local function same_batch_condition(left, right)
    return has_batch_condition(left)
        and has_batch_condition(right)
        and left.groupHasLevel90 == right.groupHasLevel90
        and left.groupHasCreatureFamily == right.groupHasCreatureFamily
        and left.groupHasLevel90Power0 == right.groupHasLevel90Power0
end

-- 웨이브의 정상 91레벨 수는 이미 가져온 같은 그룹 자료에서 계산: 따로 하드코딩하지 않음
local function get_expected_level91_count(anchor_row)
    if not has_batch_condition(anchor_row) then return nil end
    local rows = TrashCD.Data.GetMobList(KINGS_REST_MAP_ID)
    local count = 0
    for i = 1, #rows do
        local row = rows[i]
        if is_room_scoped_row(row) and same_batch_condition(row, anchor_row) and tonumber(row.level) == 91 then
            count = count + 1
        end
    end
    return count > 0 and count or nil
end

local function matches_batch_condition(row, summary)
    return has_batch_condition(row)
        and type(summary) == "table"
        and row.groupHasLevel90 == summary.hasLevel90
        and row.groupHasCreatureFamily == summary.hasCreatureFamily
        and row.groupHasLevel90Power0 == summary.hasLevel90Power0
end

-- 이 웨이브에서 L1 만으로 유일하게 잠긴 몬스터를 앵커로 삼아 "정상 91레벨 수"를 고정
-- 활성화된 수호병이 미리 끌려오면 전체 활성 L1 표에 나타나 실제 수가 정상 수보다 많아짐
function KingsRestWaves.OnIdentityLocked(unit, candidate, mapID)
    unit = normalize_nameplate_unit(unit)
    if not unit or KingsRestWaves.IsActive(mapID) ~= true then return false end
    local batch = unit_batches[unit]
    local row = type(candidate) == "table" and candidate.row or nil
    if type(batch) ~= "table" or batch.ready ~= true
        or batch.waveAnchorNPCID ~= nil
        or is_room_scoped_row(row) ~= true
        or matches_batch_condition(row, batch.summary) ~= true then
        return false
    end

    local expected_level91 = get_expected_level91_count(row)
    local state = TrashCD.State
    local active_summary = state and state.GetActiveL1Summary() or nil
    local actual_level91 = tonumber(type(active_summary) == "table" and active_summary.level91Count) or 0
    if not expected_level91 or actual_level91 < expected_level91 then return false end

    batch.waveAnchorNPCID = tonumber(candidate.npcID)
    batch.expectedLevel91Count = expected_level91
    batch.actualLevel91Count = actual_level91
    batch.hasExtraLevel91 = actual_level91 > expected_level91
    request_refresh(batch.units, "kings-rest-wave-anchor")
    return true
end

-- 이 필터는 막 생성되어 0.5초 창이 끝난 배치의 이름표에만 적용
-- 세 가지 배치 조건과 NPC 귀속은 전부 Excel 에서 내보낸 행에서 옴: 이 모듈은 방과 시점만 담당
function KingsRestWaves.FilterCandidates(candidates, obs, mapID)
    if type(candidates) ~= "table" or type(obs) ~= "table" or KingsRestWaves.IsActive(mapID) ~= true then
        return candidates, false, nil
    end
    local unit = normalize_nameplate_unit(obs.unit)
    local batch = unit and unit_batches[unit] or nil
    if type(batch) ~= "table" then return candidates, false, nil end
    if batch.ready ~= true then return {}, true, "waiting" end

    if type(batch.summary) ~= "table" then return candidates, false, nil end
    local out = {}
    for i = 1, #candidates do
        local candidate = candidates[i]
        local row = type(candidate) == "table" and candidate.row or nil
        if is_room_scoped_row(row) then
            if matches_batch_condition(row, batch.summary) then
                out[#out + 1] = candidate
            -- 웨이브 조건이 비어 있는 방 행은 현재 끌려올 수 있는 활성화 수호병뿐
            -- 앵커가 잠기고 91레벨 수가 초과하지 않으면 수호병은 없다는 증거: 후보를 남겨 2택 1을 만들면 안 됨
            elseif has_batch_condition(row) ~= true and batch.waveAnchorNPCID == nil then
                out[#out + 1] = candidate
            elseif has_batch_condition(row) ~= true and batch.hasExtraLevel91 == true then
                out[#out + 1] = candidate
            end
        end
    end
    return out, true, "ready"
end

function KingsRestWaves.GetUnitWaveState(unit)
    unit = normalize_nameplate_unit(unit)
    local batch = unit and unit_batches[unit] or nil
    if type(batch) ~= "table" then return nil end
    return {
        ready = batch.ready == true,
        summary = batch.summary,
        memberCount = tonumber(batch.memberCount) or 0,
        startedAt = batch.startedAt,
        waveAnchorNPCID = batch.waveAnchorNPCID,
        expectedLevel91Count = batch.expectedLevel91Count,
        actualLevel91Count = batch.actualLevel91Count,
        hasExtraLevel91 = batch.hasExtraLevel91 == true,
    }
end
end

-- ==============================
-- [TrashCache]
-- ==============================
do

local TrashCache = {}
TrashCD.TrashCache = TrashCache

local RESTORE_WINDOW = 5.0
local NEW_COMBAT_BLOCK_WINDOW = 1.0
local RECENT_DEAD_WINDOW = 1.0
local MAX_PENDING = 24

-- ==============================
-- 캐싱
-- ==============================
local C_Timer = C_Timer
local GetTime = GetTime
local math_huge = math.huge
local pairs = pairs
local string_format = string.format
local table_remove = table.remove
local tonumber = tonumber
local tostring = tostring
local type = type
local wipe = wipe

local active = {}
local pending = {}
local recent_dead_by_unit = {}
local last_combat_death_at = 0

-- ==============================
-- 헬퍼
-- ==============================
-- 캐시/예약 수명 추적용: 디버그 켜졌을 때만 출력
local function debug_trace(msg)
    TrashCD.DebugPrint("Cache " .. msg)
end

local function deep_copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = deep_copy(x) end
    return out
end

local normalize_nameplate_unit = dodo.Encounter.NormalizeNameplateUnit

-- L2 로 신원이 한번 잠기면 이탈 시 일정 자료가 비워져도 캐시할 수 있는 유효한 몬스터
local function get_runtime_npc_id(runtime)
    if type(runtime) ~= "table" then return nil end
    local locked_npc_id = tonumber(runtime.identityLockedNPCID)
    if locked_npc_id then return locked_npc_id end
    -- 동행 타임아웃으로 얻은 잠정 신원은 진짜 신원이 아니라 이름표 복구 캐시에 넣을 수 없음
    if tonumber(runtime._coPresenceProvisionalNPCID) then return nil end
    return tonumber(runtime.matchedNPCID)
end

local function expire_pending_recovery(row)
    if type(row) ~= "table" then return end
    local runtime = type(row.runtimeRef) == "table" and row.runtimeRef or nil
    if runtime then
        runtime._trashCachePendingRecovery = nil
        -- 캐시가 만료되고 복구되지 않음: 살아 있지만 연결이 끊긴 단위의 임시 수량 예약을 반환
        -- 사망이 확인된 예약은 Population 에서 정식 소비로 유지되어 반환되지 않음
        local released = false
        local population = TrashCD.Population
        if population then
            released = population.ReleaseRuntimeReservation(runtime, "trash-cache-expired") == true
        end
        debug_trace(string_format("expired sourceUnit=%s npc=%s releasedReservation=%s",
            tostring(row.sourceUnit or "?"), tostring(row.npcID or "?"), tostring(released)))
    end
    if type(row.cancelFn) == "function" and runtime then row.cancelFn(runtime) end
end

local function cleanup_expired(now)
    now = tonumber(now) or GetTime()
    for i = #pending, 1, -1 do
        local row = pending[i]
        if type(row) ~= "table" or now >= (tonumber(row.expiresAt) or 0) then
            table_remove(pending, i)
            expire_pending_recovery(row)
        end
    end
    for unit, dead_at in pairs(recent_dead_by_unit) do
        if now - (tonumber(dead_at) or 0) > RECENT_DEAD_WINDOW then
            recent_dead_by_unit[unit] = nil
        end
    end
end

-- 복구 창이 끝날 때 만료 항목 정리 (정적 콜백: 인자 없음, 만료 판단은 expiresAt 기준)
local function on_restore_window()
    cleanup_expired(GetTime())
end

local function has_meaningful_runtime(runtime)
    if type(runtime) ~= "table" then return false end
    if tonumber(runtime._coPresenceProvisionalNPCID) and not tonumber(runtime.identityLockedNPCID) then
        return false
    end
    if get_runtime_npc_id(runtime) then return true end
    if runtime.scheduleInitialized == true or runtime.scheduleSignature ~= nil then return true end
    if runtime.activeCastStartAt ~= nil or runtime.activeSpellID ~= nil then return true end
    if runtime.nextSpellStartAt ~= nil or runtime.lastSucceededSpellID ~= nil then return true end
    return false
end

local function snapshot_runtime(runtime)
    if type(runtime) ~= "table" then return nil end
    local out = deep_copy(runtime)
    out._nameplateUnit = nil
    out._trashCacheRestoredAt = nil
    out._trashCacheRestoredFrom = nil
    return out
end

-- ==============================
-- 이름표 이벤트
-- ==============================
function TrashCache.Reset()
    wipe(active)
    wipe(pending)
    wipe(recent_dead_by_unit)
    last_combat_death_at = 0
end

function TrashCache.OnNameplateAdded(unit)
    unit = normalize_nameplate_unit(unit)
    if not unit then return end
    local now = GetTime()
    cleanup_expired(now)
    recent_dead_by_unit[unit] = nil
    local row = active[unit] or {}
    row.addedAt = now
    row.firstCombatFlagAt = nil
    row.lastFlagsAt = nil
    active[unit] = row
end

function TrashCache.OnUnitFlags(unit)
    unit = normalize_nameplate_unit(unit)
    if not unit then return end
    local now = GetTime()
    local row = active[unit] or { addedAt = now }
    row.lastFlagsAt = now
    local state = TrashCD.State
    local in_combat = state and state.IsUnitInCombat(unit) == true or false
    if row.firstCombatFlagAt == nil and in_combat == true then
        row.firstCombatFlagAt = now
    end
    active[unit] = row
end

function TrashCache.OnCombatLogUnitDied()
    last_combat_death_at = GetTime()
end

function TrashCache.OnUnitDead(unit)
    unit = normalize_nameplate_unit(unit)
    if not unit then return end
    local now = GetTime()
    local removed_pending = 0
    recent_dead_by_unit[unit] = now
    active[unit] = nil
    for i = #pending, 1, -1 do
        local row = pending[i]
        if type(row) == "table" and tostring(row.sourceUnit or "") == unit then
            table_remove(pending, i)
            removed_pending = removed_pending + 1
        end
    end
    debug_trace(string_format("unit-dead unit=%s removedPending=%s", tostring(unit), tostring(removed_pending)))
end

function TrashCache.OnNameplateRemoved(unit, runtime, cancelFn)
    unit = normalize_nameplate_unit(unit)
    if not unit then return end
    local now = GetTime()
    cleanup_expired(now)

    local removed_meta = active[unit]
    active[unit] = nil

    if recent_dead_by_unit[unit] and (now - recent_dead_by_unit[unit]) <= RECENT_DEAD_WINDOW then
        return false
    end
    if has_meaningful_runtime(runtime) ~= true then return false end

    -- 이탈 후 matchedNPCID 가 일정에서 지워졌을 수 있음: 신원 잠금이 여기서의 권위 있는 대체값
    local npc_id = get_runtime_npc_id(runtime)
    if not npc_id then return false end

    local snapshot = snapshot_runtime(runtime)
    if type(snapshot) ~= "table" then return false end

    local pending_row = {
        npcID = npc_id,
        runtimeRef = runtime,
        sourceUnit = unit,
        removedAt = now,
        expiresAt = now + RESTORE_WINDOW,
        addedAt = removed_meta and tonumber(removed_meta.addedAt) or nil,
        firstCombatFlagAt = removed_meta and tonumber(removed_meta.firstCombatFlagAt) or nil,
        lastFlagsAt = removed_meta and tonumber(removed_meta.lastFlagsAt) or nil,
        lastResolvedName = tostring(runtime.lastResolvedName or ""),
        activeSpellID = tonumber(runtime.activeSpellID),
        lastSucceededSpellID = tonumber(runtime.lastSucceededSpellID),
        snapshot = snapshot,
        cancelFn = cancelFn,
    }
    pending[#pending + 1] = pending_row
    runtime._trashCachePendingRecovery = true
    debug_trace(string_format("queued sourceUnit=%s npc=%s expiresIn=%.1f", tostring(unit), tostring(npc_id),
        RESTORE_WINDOW))

    while #pending > MAX_PENDING do table_remove(pending, 1) end
    C_Timer.After(RESTORE_WINDOW + 0.01, on_restore_window)
    return true
end

local function is_fresh_combat_unit(unit)
    local row = active[unit]
    if type(row) ~= "table" then return false end
    local added_at = tonumber(row.addedAt)
    local combat_at = tonumber(row.firstCombatFlagAt)
    if not added_at or not combat_at then return false end
    return combat_at >= added_at and (combat_at - added_at) <= NEW_COMBAT_BLOCK_WINDOW
end

function TrashCache.TryRestoreRuntime(unit, runtime, resolved)
    unit = normalize_nameplate_unit(unit)
    if not unit or type(runtime) ~= "table" or type(resolved) ~= "table" then return false end
    cleanup_expired(GetTime())

    if runtime._trashCacheRestoredAt ~= nil or tonumber(runtime.matchedNPCID) ~= nil then return false end

    local npc_id = tonumber(resolved.npcID)
    if not npc_id then return false end
    if is_fresh_combat_unit(unit) then return false end

    local best_index = nil
    local best_removed_at = -math_huge
    for i = 1, #pending do
        local row = pending[i]
        if type(row) == "table" and tonumber(row.npcID) == npc_id then
            local removed_at = tonumber(row.removedAt) or 0
            if removed_at > best_removed_at then
                best_removed_at = removed_at
                best_index = i
            end
        end
    end

    if not best_index then return false end

    local row = pending[best_index]
    table_remove(pending, best_index)
    local snapshot = type(row) == "table" and type(row.snapshot) == "table" and row.snapshot or nil
    if not snapshot then return false end
    local old_runtime = type(row) == "table" and type(row.runtimeRef) == "table" and row.runtimeRef or nil

    wipe(runtime)
    for k, v in pairs(snapshot) do runtime[k] = deep_copy(v) end
    runtime._trashCachePendingRecovery = nil
    runtime._nameplateUnit = unit
    runtime._trashCacheRestoredAt = GetTime()
    runtime._trashCacheRestoredFrom = tostring(row.sourceUnit or "")
    runtime.lastResolvedName = tostring(resolved.name or runtime.lastResolvedName or row.lastResolvedName or "")

    local active_row = active[unit] or {}
    active_row.restoredFrom = runtime._trashCacheRestoredFrom
    active_row.addedAt = active_row.addedAt or GetTime()
    active[unit] = active_row
    -- 출력 단계(타이머)가 이전 runtime 에 묶여 있으면 새 runtime 으로 재연결
    local rebound = 0
    local output = TrashCD.Output
    if output and output.RebindRuntime and old_runtime then
        rebound = tonumber(output.RebindRuntime(old_runtime, runtime)) or 0
    end
    debug_trace(string_format("restored unit=%s npc=%s from=%s rebound=%s", tostring(unit), tostring(npc_id),
        tostring(row.sourceUnit or "?"), tostring(rebound)))
    return true
end
end
