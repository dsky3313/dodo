-- ==============================
-- Inspired
-- ==============================
-- EXBOSS (https://www.curseforge.com/wow/addons/exboss) TrashCD
-- Runtime: 이벤트 연결 · 이름표 갱신 · 시작/정지

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

dodo.Encounter.TrashCD = dodo.Encounter.TrashCD or {}
local TrashCD = dodo.Encounter.TrashCD

-- ==============================
-- [Runtime]
-- ==============================
do

local Runtime = {}
TrashCD.Runtime = Runtime

local MAX_NAMEPLATES = 40
local SNAPSHOT_RETRY_DELAY = 0.12
local COPRESENCE_TENTATIVE_DELAY = 0.50

-- ==============================
-- 캐싱
-- ==============================
local C_Timer = C_Timer
local CreateFrame = CreateFrame
local GetTime = GetTime
local UnitCanAttack = UnitCanAttack
local UnitExists = UnitExists
local UnitIsDead = UnitIsDead
local UnitName = UnitName
local math_max = math.max
local pairs = pairs
local pcall = pcall
local string_format = string.format
local table_concat = table.concat
local tonumber = tonumber
local tostring = tostring
local type = type
local wipe = wipe

local Context = TrashCD.Context

local is_running = false
local pending_unit_refresh = {}
local debug_last_signature_by_unit = {}

-- ==============================
-- 헬퍼
-- ==============================
local normalize_nameplate_unit = dodo.Encounter.NormalizeNameplateUnit

local function is_nameplate_in_combat(unit, refresh)
    local state = TrashCD.State
    if state then return state.IsUnitInCombat(unit, refresh) == true end
    return false
end

local function is_hostile_nameplate(unit)
    return UnitExists(unit)
        and UnitCanAttack("player", unit)
        and not UnitIsDead(unit)
end

local function should_run()
    return TrashCD.IsEnabled() and Context.inInstance
end

local function get_runtime_obs(unit)
    return TrashCD.Observation.GetRuntimeObs(unit)
end

local function cancel_runtime_script_events(runtime)
    local output = TrashCD.Output
    if output and output.CancelRuntimeScriptEvents then
        return output.CancelRuntimeScriptEvents(runtime)
    end
end

-- ==============================
-- 디버그 (원본의 복사창/버퍼 대신 채팅 한 줄, 상태가 바뀔 때만)
-- ==============================
local function build_candidate_summary(candidates, max_count)
    if type(candidates) ~= "table" or #candidates == 0 then return "-" end
    local parts = {}
    for i = 1, (max_count or 5) < #candidates and (max_count or 5) or #candidates do
        local c = candidates[i]
        parts[#parts + 1] = tostring(c and c.npcID or "?")
    end
    return table_concat(parts, ", ")
end

local function print_match_debug(unit, context)
    if not TrashCD.debug or type(context) ~= "table" then return end
    local obs = type(context.obs) == "table" and context.obs or {}
    local result = type(context.result) == "table" and context.result or {}
    local accepted = type(context.accepted) == "table" and context.accepted or nil
    local layer1 = type(result.layer1Candidates) == "table" and #result.layer1Candidates or 0
    local layer2 = type(result.candidates) == "table" and #result.candidates or 0
    local text = string_format(
        "match unit=%s reason=%s map=%s obs=[L%s P%s class=%s lt=%s fam=%s combat=%s] L1=%d L2=%d cand=%s accepted=%s source=%s",
        tostring(unit or "?"), tostring(context.reason or "?"), tostring(context.trashMapID),
        tostring(obs.level or "nil"), tostring(obs.power or "nil"), tostring(obs.unitClassification or "nil"),
        tostring(obs.isLieutenant), tostring(obs.hasCreatureFamily), tostring(obs.inCombat == true),
        layer1, layer2, build_candidate_summary(result.candidates),
        accepted and tostring(accepted.npcID) or "none", tostring(context.acceptedSource or "-"))
    if debug_last_signature_by_unit[unit] == text then return end
    debug_last_signature_by_unit[unit] = text
    TrashCD.DebugPrint(text)
end

-- ==============================
-- 이름표 추적 / 해제
-- ==============================
local function track_nameplate(unit)
    local state = TrashCD.State
    if state then state.OnNameplateAdded(unit) end
    local waves = TrashCD.KingsRestWaves
    if waves then waves.OnNameplateAdded(unit) end
    local cache = TrashCD.TrashCache
    if cache then cache.OnNameplateAdded(unit) end
    return TrashCD.Observation.TrackNameplate(unit, is_hostile_nameplate)
end

local function untrack_nameplate(unit)
    debug_last_signature_by_unit[unit] = nil
    local runtime = get_runtime_obs(unit)
    local co_presence = TrashCD.CoPresence
    if co_presence then co_presence.UnregisterRuntime(runtime) end
    local keep_pending = false
    local state = TrashCD.State
    if state then state.OnNameplateRemoved(unit) end
    local waves = TrashCD.KingsRestWaves
    if waves then waves.OnNameplateRemoved(unit) end
    local cache = TrashCD.TrashCache
    if cache then
        keep_pending = cache.OnNameplateRemoved(unit, runtime, cancel_runtime_script_events) == true
    end
    local marker = TrashCD.NameplateMarker
    if marker then marker.HideUnit(unit) end
    return TrashCD.Observation.UntrackNameplate(unit, (not keep_pending) and cancel_runtime_script_events or nil)
end

-- ==============================
-- 신원 확정 (Runtime 이 신원 결론을 받아들이는 유일한 입구)
-- priority 는 미리보기만, L2 단독 결론만 이름표 신원을 잠글 수 있음
-- ==============================
local function clear_runtime_identity_lock(runtime)
    if type(runtime) ~= "table" then return end
    local co_presence = TrashCD.CoPresence
    if co_presence then co_presence.UnregisterRuntime(runtime) end
    runtime.identityLockedNPCID = nil
    runtime.identityLockedMapID = nil
    runtime.identityLockedAt = nil
    runtime.identityLockSource = nil
    runtime.identityLockedCandidate = nil
end

local function accept_runtime_identity(runtime, result, map_id)
    if type(runtime) ~= "table" then return nil, nil, false end

    local locked_npc_id = tonumber(runtime.identityLockedNPCID)
    local locked_map_id = tonumber(runtime.identityLockedMapID)
    if locked_npc_id and locked_map_id and locked_map_id ~= tonumber(map_id) then
        clear_runtime_identity_lock(runtime)
        locked_npc_id = nil
    end

    local inferred = type(result) == "table" and result.resolved or nil
    local inferred_npc_id = tonumber(type(inferred) == "table" and inferred.npcID or nil)
    local inferred_source = type(result) == "table" and result.resolutionSource or nil
    local inferred_lock_eligible = type(result) == "table" and result.identityLockEligible == true

    if locked_npc_id then
        -- 같은 이름표가 한번 잠기면 새 추론으로 뒤집지 않음: 모순된 L2 는 디버그용으로만 기록
        if inferred_lock_eligible and inferred_npc_id and inferred_npc_id ~= locked_npc_id then
            local conflict_signature = tostring(locked_npc_id) .. ":" .. tostring(inferred_npc_id)
            if runtime._debugLastIdentityConflict ~= conflict_signature then
                runtime._debugLastIdentityConflict = conflict_signature
                TrashCD.DebugPrint(string_format("identity-lock-conflict locked=%s layer2=%s",
                    tostring(locked_npc_id), tostring(inferred_npc_id)))
            end
        end
        local locked_candidate = type(runtime.identityLockedCandidate) == "table" and runtime.identityLockedCandidate or nil
        if locked_candidate and tonumber(locked_candidate.npcID) == locked_npc_id then
            return locked_candidate, "identity-lock", false
        end
        return {
            npcID = locked_npc_id,
            name = runtime.lastResolvedName,
        }, "identity-lock", false
    end

    if inferred_npc_id and inferred_lock_eligible then
        runtime.identityLockedNPCID = inferred_npc_id
        runtime.identityLockedMapID = tonumber(map_id)
        runtime.identityLockedAt = GetTime()
        runtime.identityLockSource = tostring(inferred_source or "layer2-evidence")
        runtime.identityLockedCandidate = inferred
        return inferred, "identity-lock", true
    end

    return inferred, inferred_source, false
end

-- ==============================
-- 갱신 예약 (정적 콜백 하나가 대기 목록을 처리 — 익명 클로저 없음)
-- ==============================
local DUE_TOLERANCE = 0.005

-- pending_unit_refresh[unit][reason] = 만기 시각 / pending_unit_refresh_force[unit][reason] = 강제 스냅샷 여부
local pending_unit_refresh_force = {}
local pending_co_presence = {}
local timer_due = nil
local process_pending
local scratch_unit, scratch_reason, scratch_force = {}, {}, {}

local function arm_timer(due)
    if timer_due and timer_due <= due then return end
    timer_due = due
    C_Timer.After(math_max(0, due - GetTime()), process_pending)
end

local function fire_co_presence_tentative(unit, runtime)
    if not is_running then return end
    local session = runtime._coPresenceDueSession
    runtime._coPresenceDue = nil
    local current_runtime = TrashCD.Observation.GetRuntimeByUnit()[unit]
    if current_runtime ~= runtime
        or tonumber(runtime._coPresenceTentativeSession) ~= session
        or not is_nameplate_in_combat(unit, false) then
        return
    end
    runtime._coPresenceTentativeReadySession = session
    TrashCD.DebugPrint(string_format("co-presence-timeout-ready unit=%s session=%s", tostring(unit), tostring(session)))
    Runtime.RefreshUnit(unit, "co-presence-timeout", true)
end

process_pending = function()
    timer_due = nil
    local now = GetTime()
    local next_due = nil
    local count = 0

    -- RefreshUnit 이 새 예약을 추가할 수 있으므로: 만기 항목을 먼저 모은 뒤 순회 밖에서 실행
    for unit, reasons in pairs(pending_unit_refresh) do
        for reason, due in pairs(reasons) do
            if due <= now + DUE_TOLERANCE then
                count = count + 1
                scratch_unit[count] = unit
                scratch_reason[count] = reason
                scratch_force[count] = pending_unit_refresh_force[unit][reason]
                reasons[reason] = nil
            elseif not next_due or due < next_due then
                next_due = due
            end
        end
    end
    for i = 1, count do
        if is_running then Runtime.RefreshUnit(scratch_unit[i], scratch_reason[i], scratch_force[i]) end
        scratch_unit[i], scratch_reason[i], scratch_force[i] = nil, nil, nil
    end

    for unit in pairs(pending_co_presence) do
        local runtime = TrashCD.Observation.GetRuntimeByUnit()[unit]
        local due = runtime and runtime._coPresenceDue
        if not due then
            pending_co_presence[unit] = nil
        elseif due <= now + DUE_TOLERANCE then
            pending_co_presence[unit] = nil
            fire_co_presence_tentative(unit, runtime)
        elseif not next_due or due < next_due then
            next_due = due
        end
    end

    if next_due then arm_timer(next_due) end
end

function Runtime.ScheduleUnitRefresh(unit, delay, reason, forceSnapshot)
    unit = normalize_nameplate_unit(unit)
    if not unit then return end
    delay = math_max(0.01, tonumber(delay) or SNAPSHOT_RETRY_DELAY)
    reason = reason or "refresh"
    local pending = pending_unit_refresh[unit]
    if not pending then
        pending = {}
        pending_unit_refresh[unit] = pending
        pending_unit_refresh_force[unit] = {}
    end
    if pending[reason] then return end
    local due = GetTime() + delay
    pending[reason] = due
    pending_unit_refresh_force[unit][reason] = forceSnapshot == true
    arm_timer(due)
end

-- 같은 곳에 있어야 하는 동행 몬스터가 잠긴 뒤 아직 못 잠근 이름표를 다시 추론
function Runtime.RefreshUnresolvedNameplatesForCoPresence(mapID, sourceUnit)
    if not is_running or not tonumber(mapID) then return end
    for i = 1, MAX_NAMEPLATES do
        local unit = "nameplate" .. i
        if unit ~= sourceUnit and is_hostile_nameplate(unit) then
            local runtime = get_runtime_obs(unit)
            if type(runtime) == "table" and not tonumber(runtime.identityLockedNPCID) then
                Runtime.ScheduleUnitRefresh(unit, 0.01, "co-presence-lock", true)
            end
        end
    end
end

local function reset_co_presence_tentative_session(runtime)
    if type(runtime) ~= "table" then return end
    runtime._coPresenceTentativeSession = (tonumber(runtime._coPresenceTentativeSession) or 0) + 1
    runtime._coPresenceTentativeTimerSession = nil
    runtime._coPresenceTentativeReadySession = nil
    runtime._coPresenceProvisionalNPCID = nil
    runtime._coPresenceProvisionalSource = nil
end

function Runtime.OnCoPresenceCombatTransition(unit)
    reset_co_presence_tentative_session(get_runtime_obs(unit))
end

function Runtime.ScheduleCoPresenceTentativeFallback(unit, runtime)
    unit = normalize_nameplate_unit(unit)
    if not unit or type(runtime) ~= "table" then return false end
    local session = tonumber(runtime._coPresenceTentativeSession)
    if session == nil then
        session = 0
        runtime._coPresenceTentativeSession = session
    end
    if tonumber(runtime._coPresenceTentativeTimerSession) == session
        or tonumber(runtime._coPresenceTentativeReadySession) == session then
        return false
    end
    runtime._coPresenceTentativeTimerSession = session
    local due = GetTime() + COPRESENCE_TENTATIVE_DELAY
    runtime._coPresenceDue = due
    runtime._coPresenceDueSession = session
    pending_co_presence[unit] = true
    arm_timer(due)
    return true
end

-- ==============================
-- 이름표 하나 갱신
-- ==============================
function Runtime.RefreshUnit(unit, reason, forceSnapshot, combatConfirmed)
    unit = normalize_nameplate_unit(unit)
    if not unit then return end
    if not should_run() then
        Runtime.Stop()
        return
    end
    if not is_hostile_nameplate(unit) then
        untrack_nameplate(unit)
        return
    end

    local Observation = TrashCD.Observation
    -- 현재 던전의 인스턴스 ID (현재 시즌 던전이 아니면 TrashData 에 없어서 nil → 추론하지 않음)
    local trash_map_id = TrashCD.Data.GetCurrentTrashMapID()
    if not trash_map_id then
        print_match_debug(unit, { reason = "no-trash-context", trashMapID = trash_map_id })
        untrack_nameplate(unit)
        return
    end

    local obs = Observation.CollectTrackedNameplate(unit, is_hostile_nameplate, cancel_runtime_script_events,
        forceSnapshot == true, combatConfirmed == true)
    if not obs then
        untrack_nameplate(unit)
        return
    end
    if obs.pending == true then
        print_match_debug(unit, { reason = "snapshot-pending", trashMapID = trash_map_id, obs = obs })
        Runtime.ScheduleUnitRefresh(unit, tonumber(obs.retryAfter) or SNAPSHOT_RETRY_DELAY, "snapshot", true)
        return
    end

    -- 이미 얻은 L1 스냅샷만 저장: 게임 API 추가 호출 없음
    local state = TrashCD.State
    if state then state.SyncL1Observation(unit, obs) end
    local waves = TrashCD.KingsRestWaves
    if waves then waves.OnL1Snapshot(unit, trash_map_id) end

    local runtime = get_runtime_obs(unit)
    if type(runtime) == "table" then
        runtime._debugUnit = unit
        runtime._debugTrace = TrashCD.debug == true
    end

    local inference = TrashCD.Inference
    if not inference then
        -- 추론 모듈 이식 전: 관측값만 출력
        print_match_debug(unit, { reason = reason, trashMapID = trash_map_id, obs = obs })
        if state then state.SyncUnit(unit, runtime, obs, nil, trash_map_id) end
        return
    end

    local result
    local resolved, resolution_source, identity_just_locked
    -- identityLockedNPCID 는 같은 runtime 수명 동안 추론으로 뒤집히지 않음
    -- 평소엔 잠긴 후보를 바로 사용: debug 모드에서만 전체 추론을 돌려 충돌 진단 유지
    if type(runtime) == "table" and tonumber(runtime.identityLockedNPCID) and not TrashCD.debug then
        resolved, resolution_source, identity_just_locked = accept_runtime_identity(runtime, nil, trash_map_id)
    end
    if not resolved then
        result = inference.ResolveCandidates(obs, runtime, trash_map_id, GetTime())
        resolved, resolution_source, identity_just_locked = accept_runtime_identity(runtime, result, trash_map_id)
    end
    if identity_just_locked == true and waves then
        waves.OnIdentityLocked(unit, resolved, trash_map_id)
    end

    local co_presence = TrashCD.CoPresence
    local is_co_presence_provisional = false
    local tentative_session = type(runtime) == "table" and tonumber(runtime._coPresenceTentativeSession) or nil
    if not resolved and obs.inCombat == true
        and runtime and not tonumber(runtime.identityLockedNPCID)
        and tentative_session ~= nil
        and tonumber(runtime._coPresenceTentativeReadySession) == tentative_session
        and co_presence then
        local tentative = co_presence.GetTentativeFallback(result.candidates, runtime, trash_map_id)
        if tentative then
            local previous_provisional_npc_id = tonumber(runtime._coPresenceProvisionalNPCID)
            resolved = tentative
            resolution_source = "co-presence-timeout"
            is_co_presence_provisional = true
            runtime._coPresenceProvisionalNPCID = tonumber(tentative.npcID)
            runtime._coPresenceProvisionalSource = resolution_source
            if previous_provisional_npc_id ~= tonumber(tentative.npcID) then
                TrashCD.DebugPrint(string_format("co-presence-provisional unit=%s npc=%s", tostring(unit),
                    tostring(tentative.npcID)))
            end
        end
    end
    if runtime and tonumber(runtime.identityLockedNPCID) then
        runtime._coPresenceProvisionalNPCID = nil
        runtime._coPresenceProvisionalSource = nil
    elseif runtime and resolved and not is_co_presence_provisional then
        runtime._coPresenceProvisionalNPCID = nil
        runtime._coPresenceProvisionalSource = nil
    end
    if not resolved and obs.inCombat == true
        and runtime and not tonumber(runtime.identityLockedNPCID)
        and co_presence and co_presence.HasCompanionRequirement(result.candidates) then
        Runtime.ScheduleCoPresenceTentativeFallback(unit, runtime)
    end
    local co_presence_just_registered = false
    if runtime and tonumber(runtime.identityLockedNPCID) and co_presence then
        co_presence_just_registered = co_presence.MarkRuntimeLocked(runtime, trash_map_id, runtime.identityLockedNPCID) == true
    end
    -- 미리보기 후보는 bossCounts 자리를 차지하지 않음: 잠긴 실제 신원만 Population 에 기록
    local population = TrashCD.Population
    if runtime and tonumber(runtime.identityLockedNPCID) and resolved and population then
        population.MarkResolved(runtime, resolved, trash_map_id, resolution_source, obs.inCombat == true)
    end
    if TrashCD.debug then
        print_match_debug(unit, {
            reason = reason,
            trashMapID = trash_map_id,
            obs = obs,
            result = result,
            accepted = resolved,
            acceptedSource = resolution_source,
        })
    end

    local resolved_npc_id = tonumber(type(resolved) == "table" and resolved.npcID or nil)
    local cache = TrashCD.TrashCache
    if resolved_npc_id and runtime and cache then
        local restored = cache.TryRestoreRuntime(unit, runtime, resolved) == true
        if TrashCD.debug then
            TrashCD.DebugPrint(string_format("refresh unit=%s reason=%s resolvedNPC=%s restored=%s combat=%s matchedNPC=%s",
                tostring(unit), tostring(reason or "?"), tostring(resolved_npc_id), tostring(restored),
                tostring(obs.inCombat == true), tostring(runtime.matchedNPCID or "nil")))
        end
    end

    local calibration = TrashCD.Calibration
    local can_schedule = obs.inCombat == true
    local keep_locked_runtime = resolved_npc_id == nil
        and can_schedule == true
        and type(runtime) == "table"
        and tonumber(runtime.matchedNPCID) ~= nil
    if resolved_npc_id and can_schedule then
        if runtime and resolved.name then runtime.lastResolvedName = resolved.name end
        if calibration then calibration.SyncUnitCDTimers(runtime, obs, resolved, trash_map_id) end
    elseif keep_locked_runtime then
        -- 단일 프레임 스냅샷은 시전/채널 상태 변화로 NPC 를 재추론하지 못할 수 있음
        -- 잠긴 채 전투 중이면 runtime 을 유지하고 기존 runtime 을 계속 동기화
        -- (그렇지 않으면 pendingSucceeded / pendingInterrupted 가 다음 이벤트까지 정산되지 않음)
        local locked_map_id = tonumber(runtime.matchedMapID) or tonumber(trash_map_id)
        local locked_resolved = {
            npcID = tonumber(runtime.matchedNPCID),
            name = runtime.lastResolvedName,
        }
        if locked_resolved.npcID and locked_map_id and calibration then
            calibration.SyncUnitCDTimers(runtime, obs, locked_resolved, locked_map_id)
        end
    elseif calibration then
        calibration.SyncUnitCDTimers(runtime, nil, nil, nil)
    end

    if co_presence_just_registered then
        Runtime.RefreshUnresolvedNameplatesForCoPresence(trash_map_id, unit)
    end
    local display_resolved = resolved
    if keep_locked_runtime and type(runtime) == "table" then
        display_resolved = {
            npcID = tonumber(runtime.matchedNPCID),
            name = runtime.lastResolvedName,
        }
    end
    if state then state.SyncUnit(unit, runtime, obs, display_resolved, trash_map_id) end
    if TrashCD.UpdateUnitNameplate then TrashCD.UpdateUnitNameplate(unit, display_resolved, runtime) end
end

function Runtime.RefreshAllActiveNameplates(reason, forceSnapshot)
    if not should_run() then
        Runtime.Stop()
        return
    end
    for i = 1, MAX_NAMEPLATES do
        local unit = "nameplate" .. i
        if is_hostile_nameplate(unit) then
            track_nameplate(unit)
            Runtime.RefreshUnit(unit, reason or "full", forceSnapshot == true)
            if forceSnapshot ~= true then
                Runtime.ScheduleUnitRefresh(unit, SNAPSHOT_RETRY_DELAY, "snapshot", true)
            end
        else
            untrack_nameplate(unit)
        end
    end
end

-- ==============================
-- 이벤트 핸들러 (Start 때 등록, Stop 때 전부 해제)
-- ==============================
local event_frame = CreateFrame("Frame")
local handlers = {}

handlers.PLAYER_REGEN_DISABLED = function()
    Runtime.RefreshAllActiveNameplates("combat-start", true)
end

handlers.PLAYER_REGEN_ENABLED = function()
    Runtime.RefreshAllActiveNameplates("combat-end", true)
end

handlers.NAME_PLATE_UNIT_ADDED = function(unit)
    unit = normalize_nameplate_unit(unit)
    if not unit then return end
    if TrashCD.debug then
        TrashCD.DebugPrint(string_format("nameplate-added unit=%s name=%s unitCombat=%s", tostring(unit),
            tostring(UnitExists(unit) and UnitName(unit) or "nil"),
            tostring(UnitExists(unit) and is_nameplate_in_combat(unit))))
    end
    track_nameplate(unit)
    Runtime.RefreshUnit(unit, "nameplate-added", false)
    Runtime.ScheduleUnitRefresh(unit, SNAPSHOT_RETRY_DELAY, "snapshot", true)
end

handlers.NAME_PLATE_UNIT_REMOVED = function(unit)
    unit = normalize_nameplate_unit(unit)
    if not unit then return end
    if TrashCD.debug then
        local runtime = get_runtime_obs(unit)
        TrashCD.DebugPrint(string_format("nameplate-removed unit=%s resolvedNPC=%s lock=%s reserved=%s activeCast=%s",
            tostring(unit), tostring(runtime and runtime.matchedNPCID or "nil"),
            tostring(runtime and runtime.identityLockedNPCID or "nil"),
            tostring(runtime and runtime._populationReserved == true),
            tostring(runtime and runtime.activeCastStartAt ~= nil)))
    end
    untrack_nameplate(unit)
end

handlers.UNIT_DISPLAYPOWER = function(unit)
    unit = normalize_nameplate_unit(unit)
    if unit then Runtime.RefreshUnit(unit, "display-power", true) end
end

handlers.UNIT_HEALTH = function(unit)
    unit = normalize_nameplate_unit(unit)
    if not unit or not UnitIsDead(unit) then return end
    local runtime = TrashCD.Observation.GetRuntimeByUnit()[unit]
    TrashCD.DebugPrint(string_format("unit-health-dead unit=%s resolvedNPC=%s reserved=%s", tostring(unit),
        tostring(runtime and runtime.matchedNPCID or "nil"), tostring(runtime and runtime._populationReserved == true)))
    if TrashCD.Population then TrashCD.Population.OnUnitDead(runtime) end
    if TrashCD.TrashCache then TrashCD.TrashCache.OnUnitDead(unit) end
    if TrashCD.State then TrashCD.State.OnUnitDead(unit) end
    untrack_nameplate(unit)
end

handlers.UNIT_DIED = function()
    if TrashCD.TrashCache then TrashCD.TrashCache.OnCombatLogUnitDied() end
    if TrashCD.State then TrashCD.State.OnCombatLogUnitDied() end
end

handlers.UNIT_TARGET = function(unit)
    unit = normalize_nameplate_unit(unit)
    if unit then TrashCD.Observation.MarkRuntimeUnitTarget(unit) end
end

handlers.UNIT_SPELLCAST_START = function(unit, _castGUID, _spellID, castBarID)
    unit = normalize_nameplate_unit(unit)
    if unit and is_nameplate_in_combat(unit, true) == true then
        local Observation = TrashCD.Observation
        Observation.MarkRuntimeObservation(unit, "sawCastStart")
        local started = Observation.BeginRuntimeCast(unit, "cast", castBarID, true)
        Runtime.RefreshUnit(unit, "cast-start", true, true)
        if started ~= false and TrashCD.Output then TrashCD.Output.PlayRuntimeCastStartVoice(get_runtime_obs(unit), "cast") end
    end
end

handlers.UNIT_SPELLCAST_CHANNEL_START = function(unit, _castGUID, _spellID, castBarID)
    unit = normalize_nameplate_unit(unit)
    if unit and is_nameplate_in_combat(unit, true) == true then
        local Observation = TrashCD.Observation
        Observation.MarkRuntimeObservation(unit, "sawChannelStart")
        local started = Observation.BeginRuntimeCast(unit, "channel", castBarID, true)
        Runtime.RefreshUnit(unit, "channel-start", true, true)
        if started ~= false and TrashCD.Output then TrashCD.Output.PlayRuntimeCastStartVoice(get_runtime_obs(unit), "channel") end
    end
end

handlers.UNIT_SPELLCAST_INTERRUPTIBLE = function(unit, _castGUID, _spellID, castBarID)
    unit = normalize_nameplate_unit(unit)
    if unit then
        TrashCD.Observation.MarkRuntimeInterruptible(unit, castBarID)
        Runtime.RefreshUnit(unit, "cast-interruptible", true)
    end
end

handlers.UNIT_SPELLCAST_INTERRUPTED = function(unit, _castGUID, _spellID, _interruptedBy, castBarID)
    unit = normalize_nameplate_unit(unit)
    if unit then
        local Observation = TrashCD.Observation
        Observation.MarkRuntimeObservation(unit, "sawInterrupted")
        Observation.MarkRuntimeInterrupted(unit, castBarID)
        Runtime.RefreshUnit(unit, "cast-interrupted", true)
    end
end

handlers.UNIT_SPELLCAST_FAILED = function(unit, _castGUID, _spellID, castBarID)
    unit = normalize_nameplate_unit(unit)
    if unit then
        local Observation = TrashCD.Observation
        Observation.MarkRuntimeObservation(unit, "sawInterrupted")
        Observation.MarkRuntimeInterrupted(unit, castBarID)
        Runtime.RefreshUnit(unit, "cast-failed", true)
    end
end

handlers.UNIT_SPELLCAST_FAILED_QUIET = function(unit, _castGUID, _spellID, castBarID)
    unit = normalize_nameplate_unit(unit)
    if unit then
        local Observation = TrashCD.Observation
        Observation.MarkRuntimeObservation(unit, "sawInterrupted")
        Observation.MarkRuntimeInterrupted(unit, castBarID)
        Runtime.RefreshUnit(unit, "cast-failed-quiet", true)
    end
end

handlers.UNIT_SPELLCAST_STOP = function(unit, _castGUID, _spellID, castBarID)
    unit = normalize_nameplate_unit(unit)
    if unit then
        TrashCD.Observation.MarkRuntimeCastStop(unit, castBarID)
        Runtime.RefreshUnit(unit, "cast-stop", true)
    end
end

handlers.UNIT_SPELLCAST_CHANNEL_STOP = function(unit, _castGUID, _spellID, interruptedBy, castBarID)
    unit = normalize_nameplate_unit(unit)
    if unit then
        TrashCD.Observation.MarkRuntimeChannelStop(unit, castBarID, interruptedBy)
        Runtime.RefreshUnit(unit, "channel-stop", true)
    end
end

local function on_event(self, event, ...)
    local handler = handlers[event]
    if handler then handler(...) end
end
event_frame:SetScript("OnEvent", on_event)

local function register_events()
    for event in pairs(handlers) do
        -- UNIT_DIED 등 클라이언트에 없는 이벤트는 조용히 건너뜀
        pcall(event_frame.RegisterEvent, event_frame, event)
    end
end

-- ==============================
-- 시작 / 정지
-- ==============================
function Runtime.Start()
    is_running = true
    register_events()
    Runtime.RefreshAllActiveNameplates("start", false)
end

function Runtime.Stop()
    event_frame:UnregisterAllEvents()
    for _, runtime in pairs(TrashCD.Observation.GetRuntimeByUnit()) do
        cancel_runtime_script_events(runtime)
    end
    local marker = TrashCD.NameplateMarker
    if marker then marker.HideAll() end
    is_running = false
    wipe(pending_unit_refresh)
    wipe(pending_unit_refresh_force)
    wipe(pending_co_presence)
    wipe(debug_last_signature_by_unit)
    TrashCD.Observation.Reset()
    if TrashCD.TrashCache then TrashCD.TrashCache.Reset() end
    if TrashCD.CoPresence then TrashCD.CoPresence.Reset() end
    if TrashCD.KingsRestWaves then TrashCD.KingsRestWaves.Reset() end
    if TrashCD.State then TrashCD.State.Reset() end
end

function Runtime.IsRunning()
    return is_running
end

-- State 가 단일 이름표의 진입/이탈 전투를 감지할 때마다 Runtime 이 다시 샘플링
-- 전투 진입은 타이머를 만들고, 이탈은 SyncUnitCDTimers(nil) 로 기존 타이머를 정리
local function on_state_combat_changed(unit, in_combat)
    if not is_running then return end
    Runtime.OnCoPresenceCombatTransition(unit)
    TrashCD.DebugPrint(string_format("state-callback unit=%s inCombat=%s action=refresh", tostring(unit),
        tostring(in_combat == true)))
    Runtime.ScheduleUnitRefresh(unit, 0.01, in_combat == true and "state-combat-enter" or "state-combat-leave", true)
end
TrashCD.State.SetCombatStateCallback(on_state_combat_changed)

-- 던전 진입/이탈 (Core 의 컨텍스트 이벤트에서 호출)
function TrashCD.OnContextChanged(event)
    if should_run() then
        if event == "PLAYER_ENTERING_WORLD" or not is_running then Runtime.Start() end
    elseif is_running then
        Runtime.Stop()
    end
end

-- 킹스레스트 웨이브 배치가 준비/해제되면 해당 이름표들을 다시 추론
local function on_kings_rest_refresh(units, reason)
    if not is_running or type(units) ~= "table" then return end
    for unit in pairs(units) do
        if is_hostile_nameplate(unit) then
            Runtime.ScheduleUnitRefresh(unit, 0.01, reason or "kings-rest-wave", true)
        end
    end
end
if TrashCD.KingsRestWaves then TrashCD.KingsRestWaves.SetRefreshCallback(on_kings_rest_refresh) end
end
