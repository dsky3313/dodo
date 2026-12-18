-- ==============================
-- Inspired
-- ==============================
-- EXBOSS (https://www.curseforge.com/wow/addons/exboss) TrashCD
-- 식별: L1 특징 필터 · L2 행동 필터 · 추론

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

dodo.Encounter.TrashCD = dodo.Encounter.TrashCD or {}
local TrashCD = dodo.Encounter.TrashCD

-- ==============================
-- [Layer1]
-- ==============================
do

local Layer1 = {}
TrashCD.Layer1 = Layer1

-- ==============================
-- 캐싱
-- ==============================
local next = next
local pairs = pairs
local setmetatable = setmetatable
local string_format = string.format
local table_sort = table.sort
local tonumber = tonumber
local tostring = tostring
local type = type

local Context = TrashCD.Context

function Layer1.GetLastDebug()
    return Layer1.lastDebug
end

-- ==============================
-- 헬퍼
-- ==============================
function Layer1.HasPrimaryIdentityData(row)
    if type(row) ~= "table" then return false end
    if row.power ~= nil and row.power ~= "" then return true end
    if row.nonElite == true then return true end
    if type(row.isLieutenant) == "boolean" then return true end
    if type(row.hasCreatureFamily) == "boolean" then return true end
    return false
end

local function get_current_boss_progress_index()
    local idx = tonumber(Context.bossProgressIndex) or 0
    return idx > 0 and idx or nil
end

local function parse_placement_set(text)
    if type(text) ~= "string" or text == "" then return nil, nil end
    local stage_set = {}
    local map_set = {}
    for token in text:gmatch("[^,]+") do
        local n = tonumber((tostring(token):gsub("%s+", "")))
        if n and n > 0 then
            if n <= 20 then
                stage_set[n] = true
            else
                map_set[n] = true
            end
        end
    end
    if next(stage_set) == nil then stage_set = nil end
    if next(map_set) == nil then map_set = nil end
    return stage_set, map_set
end

local function is_placement_allowed(row)
    if type(row) ~= "table" then return true end
    local stage_set, map_set = parse_placement_set(tostring(row.bossStages or row.bossStage or row.boss or ""))
    if not stage_set and not map_set then return true end
    if map_set and TrashCD.Data.IsCurrentPlacementSetAllowed(map_set) ~= true then
        return false
    end
    if stage_set then
        local current_stage = get_current_boss_progress_index()
        if current_stage and stage_set[current_stage] ~= true then return false end
    end
    return true
end

local function format_value(value)
    if value == nil then return "nil" end
    if value == "" then return "\"\"" end
    return tostring(value)
end

local function mob_cd_supports_cast(map_id, npc_id)
    local Data = TrashCD.Data
    local mob_data = Data.GetMobCDData(map_id, npc_id)
    local spells = type(mob_data) == "table" and type(mob_data.spells) == "table" and mob_data.spells or nil
    if type(spells) ~= "table" then return false end
    for _, spell_data in pairs(spells) do
        if type(spell_data) == "table"
            and (Data.HasPositiveDurationValue(spell_data.castTime)
                or Data.HasPositiveDurationValue(spell_data.castTimeExtra)
                or Data.HasPositiveDurationValue(spell_data.castTimeSet)) then
            return true
        end
    end
    return false
end

local function mob_cd_supports_channel(map_id, npc_id)
    local Data = TrashCD.Data
    local mob_data = Data.GetMobCDData(map_id, npc_id)
    local spells = type(mob_data) == "table" and type(mob_data.spells) == "table" and mob_data.spells or nil
    if type(spells) ~= "table" then return false end
    for _, spell_data in pairs(spells) do
        if type(spell_data) == "table"
            and (Data.HasPositiveDurationValue(spell_data.channelTime)
                or Data.HasPositiveDurationValue(spell_data.channelDuration)
                or Data.HasPositiveDurationValue(spell_data.channelTimeSet)) then
            return true
        end
    end
    return false
end

-- ==============================
-- 행 매칭
-- score / strength 는 MatchRow 호출 동안만 쓰는 파일 로컬 값 (정적 함수로 클로저 생성 제거)
-- ==============================
local score = 0
local strength = 0

local function check_level(template_value, observed_value)
    if template_value == nil or template_value == "" then return true end
    strength = strength + 1
    if observed_value == nil then return true end

    local tn = tonumber(template_value)
    local on = tonumber(observed_value)
    if not tn or not on then
        return false, string_format("db=%s obs=%s", format_value(template_value), format_value(observed_value))
    end
    if on == tn or on == (tn - 60) then
        score = score + 1
        return true
    end
    return false, string_format("db=%s obs=%s", format_value(template_value), format_value(observed_value))
end

local function check_number(template_value, observed_value)
    if template_value == nil or template_value == "" then return true end
    strength = strength + 1
    if observed_value == nil then return true end
    if tonumber(template_value) == tonumber(observed_value) then
        score = score + 1
        return true
    end
    return false, string_format("db=%s obs=%s", format_value(template_value), format_value(observed_value))
end

local function check_boolean(template_value, observed_value)
    if type(template_value) ~= "boolean" then return true end
    strength = strength + 1
    if type(observed_value) ~= "boolean" then return true end
    if template_value == observed_value then
        score = score + 1
        return true
    end
    return false, string_format("db=%s obs=%s", tostring(template_value), tostring(observed_value))
end

function Layer1.MatchRow(row, obs, runtime, dungeonMapID, options)
    if type(row) ~= "table" or type(obs) ~= "table" then
        return false, 0, 0, "bad-row-or-obs"
    end

    local Data = TrashCD.Data

    if not is_placement_allowed(row) then
        return false, 0, 0, "placement"
    end

    if type(row.mapIDs) == "table" and Data.IsCurrentMapIDSetAllowed(row.mapIDs) ~= true then
        return false, 0, 0, "map-id"
    end

    if type(row.minimapIDs) == "table" and Data.IsCurrentMinimapAreaSetAllowed(row.minimapIDs) ~= true then
        return false, 0, 0, "minimap-id"
    end

    -- WMO 도 일반 미니맵 필터와 같음: Excel 이 해당 후보 행에 WMO 지도를 적었을 때만 비교
    -- 비어 있으면 WMO 제한이 없는 행: 플레이어가 어떤 WMO 방 안에 있어도 제외하면 안 됨
    if type(row.wmoAreaIDs) == "table" and Data.IsCurrentWMOAreaSetAllowed(row.wmoAreaIDs) ~= true then
        return false, 0, 0, "wmo-area"
    end

    local population = TrashCD.Population
    if population then
        local allowed, reason = population.IsRowEligible(row, dungeonMapID, options)
        if allowed ~= true then
            return false, 0, 0, tostring(reason or "population")
        end
    end

    if not Layer1.HasPrimaryIdentityData(row) then
        return false, 0, 0, "no-primary-identity"
    end

    score = 0
    strength = 0

    local ok, reason = check_level(row.level, obs.level)
    if not ok then return false, 0, 0, "level " .. tostring(reason) end
    ok, reason = check_number(row.power, obs.power)
    if not ok then return false, 0, 0, "power " .. tostring(reason) end
    if obs.unitClassification ~= nil then
        strength = strength + 1
        if row.nonElite == true and obs.unitClassification ~= "elite" then
            score = score + 1
        elseif row.nonElite ~= true and obs.unitClassification == "elite" then
            score = score + 1
        else
            return false, 0, 0,
                string_format("classification dbNonElite=%s obs=%s", tostring(row.nonElite == true),
                    tostring(obs.unitClassification))
        end
    elseif row.nonElite ~= true then
        return false, 0, 0, "classification missing for elite row"
    end

    ok, reason = check_boolean(row.isLieutenant, obs.isLieutenant)
    if not ok then return false, 0, 0, "lieutenant " .. tostring(reason) end
    ok, reason = check_boolean(row.hasCreatureFamily, obs.hasCreatureFamily)
    if not ok then return false, 0, 0, "creature-family " .. tostring(reason) end

    local cd_supports_cast = nil
    local cd_supports_channel = nil

    if obs.sawCastStart then
        strength = strength + 1
        cd_supports_cast = mob_cd_supports_cast(dungeonMapID, row.npcID)
        if row.hasCastSpell == true or cd_supports_cast == true then
            score = score + 1
        else
            return false, 0, 0, "saw-cast-but-row-has-no-cast"
        end
    end

    if obs.sawChannelStart then
        strength = strength + 1
        local cast_into_channel = type(runtime) == "table" and runtime.sawCastIntoChannel == true
        if cd_supports_cast == nil then
            cd_supports_cast = mob_cd_supports_cast(dungeonMapID, row.npcID)
        end
        cd_supports_channel = mob_cd_supports_channel(dungeonMapID, row.npcID)
        if row.hasChannelSpell == true
            or cd_supports_channel == true
            or (cast_into_channel and (row.hasCastSpell == true or cd_supports_cast == true)) then
            score = score + 1
        else
            return false, 0, 0, "saw-channel-but-row-has-no-channel"
        end
    end

    if obs.sawInterrupted then
        strength = strength + 1
        if row.cannotInterrupt == true then
            return false, 0, 0, "saw-interrupt-but-row-cannot-interrupt"
        end
        score = score + 1
    end

    return true, score, strength
end

-- ==============================
-- 후보 생성
-- ==============================
-- 특징표 행 + 규칙(Rules.GetLayer1Rule) 병합본: 행마다 1회만 만들어 캐시
-- (원본은 호출마다 __index 클로저가 달린 임시 표를 만들었음)
local match_row_cache = setmetatable({}, { __mode = "k" })

local function get_match_row(t, map_id)
    local cached = match_row_cache[t]
    if cached then return cached end
    local rule = map_id and TrashCD.InferenceRules.GetLayer1Rule(map_id, t.npcID) or nil
    if type(rule) ~= "table" then
        match_row_cache[t] = t
        return t
    end
    local merged = {}
    for key, value in pairs(t) do merged[key] = value end
    for key, value in pairs(rule) do
        if value ~= nil then merged[key] = value end
    end
    match_row_cache[t] = merged
    return merged
end

local function compare_candidates(a, b)
    if a.score ~= b.score then return a.score > b.score end
    if a.strength ~= b.strength then return a.strength > b.strength end
    return a.npcID < b.npcID
end

-- mapID = 현재 던전의 인스턴스 ID (TrashData 키와 같은 값)
function Layer1.BuildCandidates(obs, mapID, runtime, options)
    local map_id = tonumber(mapID)
    local out = {}
    local dungeon_rows = TrashCD.Data.GetMobList(map_id)
    local trace = type(runtime) == "table" and runtime._debugTrace == true
    local debug = trace and {
        dungeonRows = #dungeon_rows,
        testedRows = 0,
        matchedRows = 0,
        mapID = map_id,
        ignoreBossCounts = type(options) == "table" and options.ignoreBossCounts == true,
        samples = {},
    } or nil
    for i = 1, #dungeon_rows do
        local t = dungeon_rows[i]
        local match_row = get_match_row(t, map_id)
        local ok, row_score, row_strength, reason = Layer1.MatchRow(match_row, obs, runtime, map_id, options)
        if debug then debug.testedRows = debug.testedRows + 1 end
        if ok then
            out[#out + 1] = {
                npcID = tonumber(t.npcID),
                score = row_score,
                strength = row_strength,
                coPresenceNPCIDs = match_row.coPresenceNPCIDs,
                row = t,
            }
            if debug then debug.matchedRows = debug.matchedRows + 1 end
        elseif debug and #debug.samples < 8 then
            debug.samples[#debug.samples + 1] = {
                npcID = tonumber(t.npcID),
                reason =(tostring(reason or "?"):gsub("\n", " ")),
                level = t.level,
                power = t.power,
            }
        end
    end

    local kings_rest_applied, kings_rest_state = false, nil
    local waves = TrashCD.KingsRestWaves
    if waves then
        out, kings_rest_applied, kings_rest_state = waves.FilterCandidates(out, obs, map_id)
    end

    table_sort(out, compare_candidates)

    if debug then
        debug.matchedRows = #out
        debug.kingsRestApplied = kings_rest_applied == true
        debug.kingsRestState = kings_rest_state
        Layer1.lastDebug = debug
    end

    return out
end
end

-- ==============================
-- [Layer2]
-- ==============================
do

local Layer2 = {}
TrashCD.Layer2 = Layer2

local CAST_TIME_TOLERANCE = 0.20
local FIRST_CAST_TOLERANCE = 2.0

-- ==============================
-- 캐싱
-- ==============================
local GetTime = GetTime
local math_abs = math.abs
local math_floor = math.floor
local math_max = math.max
local pairs = pairs
local tonumber = tonumber
local tostring = tostring
local type = type

function Layer2.GetLastDebug()
    return Layer2.lastDebug
end

-- ==============================
-- 헬퍼
-- ==============================
local function get_cast_time_candidates(spell_data)
    return TrashCD.Data.GetCastTimeCandidates(spell_data)
end

local function get_channel_time_candidates(spell_data)
    return TrashCD.Data.GetChannelTimeCandidates(spell_data)
end

local function get_mob_data(map_id, npc_id)
    return TrashCD.Data.GetMobCDData(map_id, npc_id)
end

local function get_layer2_rule(map_id, npc_id)
    return TrashCD.InferenceRules.GetLayer2Rule(map_id, npc_id)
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

local function spell_matches_current_kind(spell_data, kind)
    kind = tostring(kind or "")
    if kind == "cast" then
        return #get_cast_time_candidates(spell_data) > 0
    elseif kind == "channel" then
        return #get_channel_time_candidates(spell_data) > 0
    end
    return false
end

local function select_current_order_spell_rows(spells, behavior, runtime)
    if type(spells) ~= "table" then return {} end
    local current_order = get_runtime_active_opening_cast_order(runtime)
    local kind = type(behavior) == "table" and behavior.kind or nil
    if not current_order or current_order <= 0 then return spells end
    local matched = {}
    for _, spell_data in pairs(spells) do
        if type(spell_data) == "table"
            and spell_matches_current_kind(spell_data, kind)
            and get_spell_opening_cast_order(spell_data) == current_order then
            matched[#matched + 1] = spell_data
        end
    end
    if #matched > 0 then return matched end
    return spells
end

local function prefer_pre_combat_channeling_candidates(candidates, obs, map_id)
    if type(candidates) ~= "table" or #candidates <= 1 or type(obs) ~= "table" then return nil end
    if type(obs.preCombatChanneling) ~= "boolean" then return nil end
    local preferred = {}
    for i = 1, #candidates do
        local candidate = candidates[i]
        local rule = get_layer2_rule(map_id, candidate and candidate.npcID)
        if type(rule) == "table" and (rule.preCombatChanneling == true) == (obs.preCombatChanneling == true) then
            preferred[#preferred + 1] = candidate
        end
    end
    if #preferred > 0 and #preferred < #candidates then return preferred end
    return nil
end

-- ==============================
-- 관측 행동 요약
-- ==============================
local function build_observed_behavior(obs, runtime, now)
    runtime = type(runtime) == "table" and runtime or {}
    obs = type(obs) == "table" and obs or {}
    now = tonumber(now) or GetTime()

    local start_at = tonumber(runtime.activeCastStartAt)
    local success_at = tonumber(runtime.pendingSucceededAt) or tonumber(runtime.pendingInterruptedAt)
    local duration = nil
    if start_at and success_at and success_at >= start_at then
        duration = success_at - start_at
    end
    local transition_start_at = tonumber(runtime.transitionCastStartAt)
    local composite_duration = nil
    if transition_start_at and success_at and success_at >= transition_start_at then
        composite_duration = success_at - transition_start_at
    end

    return {
        kind = tostring(runtime.activeCastKind or ""),
        sawCast = obs.sawCastStart == true,
        sawChannel = obs.sawChannelStart == true,
        sawInterrupted = obs.sawInterrupted == true,
        observedDuration = duration,
        compositeDuration = composite_duration,
        interrupted = runtime.pendingInterrupted == true,
        elapsedSinceSeen = tonumber(obs.firstSeenAt) and math_max(0, now - tonumber(obs.firstSeenAt)) or nil,
        lastBehavior = tostring(runtime.lastBehavior or ""),
        sawCastSuccess = runtime.sawCastSuccess == true,
        sawCastInterrupted = runtime.sawCastInterrupted == true,
        sawChannelSuccess = runtime.sawChannelSuccess == true,
        sawCastIntoChannel = runtime.sawCastIntoChannel == true,
    }
end

local function matches_behavior_capability(layer2_rule, behavior)
    if type(layer2_rule) ~= "table" or type(behavior) ~= "string" or behavior == "" then return nil end
    if behavior == "cast_success" then
        return layer2_rule.canCastSuccess == true
    elseif behavior == "cast_interrupted" then
        return layer2_rule.canCastInterrupt == true
    elseif behavior == "channel_success" then
        return layer2_rule.canChannelSuccess == true
    elseif behavior == "cast_into_channel" then
        return layer2_rule.canCastIntoChannel == true
    end
    return nil
end

local function mob_supports_behavior(mob_data, behavior)
    if type(behavior) ~= "string" or behavior == "" then return nil end
    local has_spells = type(mob_data) == "table" and type(mob_data.spells) == "table"
    if behavior == "cast_success" or behavior == "cast_interrupted" then
        if not has_spells then return nil end
        for _, spell_data in pairs(mob_data.spells) do
            if #get_cast_time_candidates(spell_data) > 0 then return true end
        end
        return false
    end
    return nil
end

local function build_behavior_evidence(behavior)
    local out = {}
    if type(behavior) ~= "table" then return out end
    if behavior.sawCastSuccess == true then out[#out + 1] = "cast_success" end
    if behavior.sawCastInterrupted == true then out[#out + 1] = "cast_interrupted" end
    if behavior.sawChannelSuccess == true then out[#out + 1] = "channel_success" end
    if behavior.sawCastIntoChannel == true then out[#out + 1] = "cast_into_channel" end
    if #out == 0 and type(behavior.lastBehavior) == "string" and behavior.lastBehavior ~= "" then
        out[#out + 1] = behavior.lastBehavior
    end
    return out
end

-- ==============================
-- 지속시간 매칭
-- ==============================
local function has_matching_cast_time(mob_data, observed_duration)
    if type(mob_data) ~= "table" or type(mob_data.spells) ~= "table" or type(observed_duration) ~= "number" then
        return nil
    end
    local found_timed_spell = false
    for _, spell_data in pairs(mob_data.spells) do
        local cast_times = get_cast_time_candidates(spell_data)
        for i = 1, #cast_times do
            found_timed_spell = true
            if math_abs(cast_times[i] - observed_duration) <= CAST_TIME_TOLERANCE then return true end
        end
    end
    if found_timed_spell then return false end
    return nil
end

local function has_matching_rule_duration(rules, observed_duration, kind)
    if type(rules) ~= "table" or type(observed_duration) ~= "number" then return nil end
    local found_rule = false
    for i = 1, #rules do
        local row = rules[i]
        if type(row) == "table" and (row.kind == nil or tostring(row.kind) == tostring(kind or "")) then
            local duration = tonumber(row.duration)
            local tolerance = tonumber(row.tolerance) or CAST_TIME_TOLERANCE
            if duration and duration > 0 then
                found_rule = true
                if math_abs(duration - observed_duration) <= tolerance then return true end
            end
        end
    end
    if found_rule then return false end
    return nil
end

local function has_matching_channel_time(spell_data, observed_duration)
    if type(spell_data) ~= "table" or type(observed_duration) ~= "number" then return nil end
    local channel_times = get_channel_time_candidates(spell_data)
    if #channel_times == 0 then return nil end
    for i = 1, #channel_times do
        if math_abs(channel_times[i] - observed_duration) <= CAST_TIME_TOLERANCE then return true end
    end
    return false
end

-- ==============================
-- 시전→채널 전환 지문
-- ==============================
local function spell_has_cast_into_channel_fingerprint(spell_row)
    if type(spell_row) ~= "table" then return false end
    local cast_time = tonumber(spell_row.castTime)
    local channel_time = tonumber(spell_row.channelTime)
    if not cast_time or cast_time <= 0 then return false end
    if not channel_time or channel_time <= 0 then return false end
    return true
end

local function spell_matches_cast_into_channel_timing(spell_row, behavior)
    if type(spell_row) ~= "table" or type(behavior) ~= "table" then return false end
    local cast_time = tonumber(spell_row.castTime)
    local channel_times = get_channel_time_candidates(spell_row)
    if not cast_time or cast_time <= 0 or #channel_times == 0 then return false end
    local observed_channel = tonumber(behavior.observedDuration)
    local observed_composite = tonumber(behavior.compositeDuration)
    if observed_channel == nil and observed_composite == nil then return true end
    for i = 1, #channel_times do
        local channel_time = channel_times[i]
        local channel_ok = true
        local composite_ok = true
        if observed_channel then
            if behavior.interrupted == true then
                channel_ok = observed_channel <= (channel_time + CAST_TIME_TOLERANCE)
            else
                channel_ok = math_abs(channel_time - observed_channel) <= CAST_TIME_TOLERANCE
            end
        end
        if observed_composite then
            if behavior.interrupted == true and observed_channel then
                composite_ok = math_abs((cast_time + observed_channel) - observed_composite) <= CAST_TIME_TOLERANCE
            else
                composite_ok = math_abs((cast_time + channel_time) - observed_composite) <= CAST_TIME_TOLERANCE
            end
        end
        if channel_ok and composite_ok then return true end
    end
    return false
end

local function match_by_cast_into_channel_fingerprint(candidates, behavior, map_id)
    if type(behavior) ~= "table" or behavior.sawCastIntoChannel ~= true then return nil end
    if type(candidates) ~= "table" or #candidates <= 1 then return nil end

    local matched = {}
    for i = 1, #candidates do
        local candidate = candidates[i]
        local mob_data = get_mob_data(map_id, candidate and candidate.npcID)
        local spells = type(mob_data) == "table" and type(mob_data.spells) == "table" and mob_data.spells or nil
        if type(spells) == "table" then
            for _, spell_row in pairs(spells) do
                if spell_has_cast_into_channel_fingerprint(spell_row)
                    and spell_matches_cast_into_channel_timing(spell_row, behavior) then
                    matched[#matched + 1] = candidate
                    break
                end
            end
        end
    end

    if #matched > 0 and #matched < #candidates then return matched end
    return nil
end

-- ==============================
-- 현재 시전 지문으로 후보 좁히기
-- ==============================
local function spell_matches_current_fingerprint(spell_data, behavior, runtime)
    if type(spell_data) ~= "table" or type(behavior) ~= "table" or type(runtime) ~= "table" then
        return false, "invalid"
    end

    local kind = tostring(behavior.kind or "")
    if kind == "cast" then
        local cast_times = get_cast_time_candidates(spell_data)
        if #cast_times == 0 then return false, "kind" end
        if type(behavior.observedDuration) == "number" then
            local matched = false
            for i = 1, #cast_times do
                if math_abs(cast_times[i] - behavior.observedDuration) <= CAST_TIME_TOLERANCE then
                    matched = true
                    break
                end
            end
            if not matched then return false, "cast-duration" end
        end
    elseif kind == "channel" then
        local channel_times = get_channel_time_candidates(spell_data)
        if #channel_times == 0 then return false, "kind" end
        if behavior.sawCastIntoChannel == true and not spell_has_cast_into_channel_fingerprint(spell_data) then
            return false, "cast-into-channel"
        end
        if behavior.sawCastIntoChannel == false and spell_has_cast_into_channel_fingerprint(spell_data) then
            return false, "pure-channel-no-cast"
        end
        if type(behavior.observedDuration) == "number" then
            local matched = has_matching_channel_time(spell_data, behavior.observedDuration)
            if matched == false then return false, "channel-duration" end
        end
    else
        return false, "kind"
    end

    if type(spell_data.targetExists) == "boolean"
        and type(runtime.activeCastTargetExists) == "boolean"
        and spell_data.targetExists ~= runtime.activeCastTargetExists then
        return false, "targetExists"
    end

    if type(spell_data.targetAPIExists) == "boolean"
        and type(runtime.activeCastTargetAPIExists) == "boolean"
        and spell_data.targetAPIExists ~= runtime.activeCastTargetAPIExists then
        return false, "targetAPIExists"
    end

    if type(spell_data.targetHostile) == "boolean"
        and type(runtime.activeCastTargetHostile) == "boolean"
        and spell_data.targetHostile ~= runtime.activeCastTargetHostile then
        return false, "targetHostile"
    end

    return true, "match"
end

local function candidate_matches_current_fingerprint(candidate, behavior, runtime, map_id)
    local mob_data = get_mob_data(map_id, candidate and candidate.npcID)
    local spells = type(mob_data) == "table" and type(mob_data.spells) == "table" and mob_data.spells or nil
    if type(spells) ~= "table" then return false, "no-spells" end
    local candidate_spells = select_current_order_spell_rows(spells, behavior, runtime)
    local saw_relevant_spell = false
    local last_reason = "no-match"
    for _, spell_data in pairs(candidate_spells) do
        if type(spell_data) == "table" then
            local matched, reason = spell_matches_current_fingerprint(spell_data, behavior, runtime)
            if matched == true then return true, "match" end
            if reason ~= "kind" then saw_relevant_spell = true end
            last_reason = reason or last_reason
        end
    end
    return false, saw_relevant_spell and last_reason or "kind"
end

local function narrow_by_current_fingerprint(candidates, behavior, runtime, map_id)
    if type(candidates) ~= "table" or #candidates <= 1 or type(runtime) ~= "table" then return nil, nil end
    if runtime.activeCastStartAt == nil then return nil, nil end
    if tostring(behavior.kind or "") ~= "cast" and tostring(behavior.kind or "") ~= "channel" then
        return nil, nil
    end

    local matched = {}
    local reasons = {}
    for i = 1, #candidates do
        local candidate = candidates[i]
        local ok, reason = candidate_matches_current_fingerprint(candidate, behavior, runtime, map_id)
        reasons[tonumber(candidate and candidate.npcID) or i] = reason or "?"
        if ok == true then matched[#matched + 1] = candidate end
    end
    if #matched > 0 and #matched < #candidates then return matched, reasons end
    return nil, reasons
end

-- ==============================
-- 후보 필터
-- ==============================
function Layer2.FilterCandidates(candidates, obs, runtime, mapID, now)
    if type(candidates) ~= "table" or #candidates <= 1 then return candidates end

    local behavior = build_observed_behavior(obs, runtime, now)

    local current_fingerprint_narrowed, current_fingerprint_reasons =
        narrow_by_current_fingerprint(candidates, behavior, runtime, mapID)
    Layer2.lastDebug = {
        behavior = behavior,
        currentFingerprintReasons = current_fingerprint_reasons,
        currentFingerprintNarrowed = current_fingerprint_narrowed ~= nil,
    }
    if current_fingerprint_narrowed then candidates = current_fingerprint_narrowed end

    local pre_combat_channel_preferred = prefer_pre_combat_channeling_candidates(candidates, obs, mapID)
    if pre_combat_channel_preferred then candidates = pre_combat_channel_preferred end

    local fingerprint_narrowed = match_by_cast_into_channel_fingerprint(candidates, behavior, mapID)
    if fingerprint_narrowed then
        candidates = fingerprint_narrowed
        if #candidates <= 1 then return candidates end
    end

    local evidence_list = build_behavior_evidence(behavior)
    local filtered = {}

    for i = 1, #candidates do
        local candidate = candidates[i]
        local keep = true
        local mob_data = get_mob_data(mapID, candidate and candidate.npcID)
        local layer2_rule = get_layer2_rule(mapID, candidate and candidate.npcID)
        local candidate_npc_id = tonumber(candidate and candidate.npcID)
        local narrowed_reason = type(current_fingerprint_reasons) == "table"
            and current_fingerprint_reasons[candidate_npc_id] or nil
        if current_fingerprint_narrowed and narrowed_reason and narrowed_reason ~= "match" then
            keep = false
        end
        if keep then
            for evidence_index = 1, #evidence_list do
                local evidence = evidence_list[evidence_index]
                local behavior_support = matches_behavior_capability(layer2_rule, evidence)
                if behavior_support == nil then
                    behavior_support = mob_supports_behavior(mob_data, evidence)
                end
                if behavior_support == false then
                    keep = false
                    break
                end
            end
        end

        if keep and behavior.observedDuration and behavior.kind == "cast" then
            local matched = has_matching_rule_duration(layer2_rule and layer2_rule.castRules,
                behavior.observedDuration, "cast")
            if matched == nil then
                matched = has_matching_cast_time(mob_data, behavior.observedDuration)
            end
            if matched == false then keep = false end
        elseif keep and behavior.observedDuration and behavior.kind == "channel" then
            local matched = has_matching_rule_duration(layer2_rule and layer2_rule.channelRules,
                behavior.observedDuration, "channel")
            if matched == false then keep = false end
        end

        if keep then filtered[#filtered + 1] = candidate end
    end

    if #filtered > 0 then
        Layer2.lastDebug.kept = filtered
        return filtered
    end
    Layer2.lastDebug.kept = candidates
    return candidates
end
end

-- ==============================
-- [Inference]
-- ==============================
do

local Inference = {}
TrashCD.Inference = Inference

-- ==============================
-- 캐싱
-- ==============================
local tonumber = tonumber
local type = type

-- ==============================
-- 후보 추론 (L1 → 동행 몬스터 → L2 → 우선순위)
-- 순수 추론: 결론은 Runtime 이 받아들인 뒤에야 인구/예약 상태에 기록됨
-- 출력 단계의 두 번째 추론이 잠정 우선순위를 runtime 에 되써넣지 않도록 여기서는 쓰지 않음
-- ==============================
local function build_layer1_candidates(obs, map_id, runtime, options)
    return TrashCD.Layer1.BuildCandidates(obs, map_id, runtime, options)
end

local function apply_co_presence_candidates(candidates, runtime, map_id, trace)
    local co_presence = TrashCD.CoPresence
    if co_presence then
        return co_presence.FilterCandidates(candidates, runtime, map_id, trace == true)
    end
    return candidates, false, nil
end

function Inference.ResolveCandidates(obs, runtime, mapID, now)
    -- 신뢰할 수 있는 L1 조건(단계/지도/레벨 등)은 유지하고 수량 풀(bossCounts)만 건너뜀
    -- bossCounts 는 미리보기 후보만 줄일 수 있고 신원 잠금을 만들 수는 없음
    local trusted_layer1_candidates = build_layer1_candidates(obs, mapID, runtime, {
        ignoreBossCounts = true,
    })
    local layer1_candidates = build_layer1_candidates(obs, mapID, runtime)
    local trace = type(runtime) == "table" and runtime._debugTrace == true
    local trusted_co_presence_applied, trusted_co_presence_debug = false, nil
    trusted_layer1_candidates, trusted_co_presence_applied, trusted_co_presence_debug =
        apply_co_presence_candidates(trusted_layer1_candidates, runtime, mapID, trace)
    local co_presence_applied, co_presence_debug = false, nil
    layer1_candidates, co_presence_applied, co_presence_debug =
        apply_co_presence_candidates(layer1_candidates, runtime, mapID, trace)
    local layer2_candidates = TrashCD.Layer2.FilterCandidates(layer1_candidates, obs, runtime, mapID, now)
    local resolved = type(layer2_candidates) == "table" and #layer2_candidates == 1 and layer2_candidates[1] or nil

    -- 신뢰 L1(bossCounts 제외)이 유일하면 잠금 가능. bossCounts 로 유일해진 경우는 미리보기만
    -- 정상 L1 후보가 여러 개여도 L2 가 유일하게 좁히면 잠금 가능
    local trusted_layer1_count = type(trusted_layer1_candidates) == "table" and #trusted_layer1_candidates or 0
    local layer1_count = type(layer1_candidates) == "table" and #layer1_candidates or 0
    local layer2_count = type(layer2_candidates) == "table" and #layer2_candidates or 0
    local trusted_l1_resolved = trusted_layer1_count == 1
        and layer1_count == 1
        and resolved ~= nil
        and tonumber(trusted_layer1_candidates[1] and trusted_layer1_candidates[1].npcID) == tonumber(resolved.npcID)
    local layer2_resolved = resolved ~= nil and layer1_count > 1 and layer2_count == 1
    local identity_lock_eligible = trusted_l1_resolved or layer2_resolved
    local resolution_source = nil
    if resolved then
        if trusted_l1_resolved then
            resolution_source = trusted_co_presence_applied and "layer1-co-presence" or "layer1-unique"
        elseif layer2_resolved then
            resolution_source = "layer2-evidence"
        else
            resolution_source = "candidate-preview"
        end
    end
    local population = TrashCD.Population
    if not resolved and population then
        resolved = population.SelectPriority(layer2_candidates, obs, runtime, mapID)
        if resolved then resolution_source = "priority" end
    end
    return {
        trustedLayer1Candidates = trusted_layer1_candidates,
        layer1Candidates = layer1_candidates,
        candidates = layer2_candidates,
        resolved = resolved,
        resolutionSource = resolution_source,
        identityLockEligible = identity_lock_eligible,
        coPresenceApplied = co_presence_applied == true or trusted_co_presence_applied == true,
        coPresenceDebug = co_presence_debug,
        trustedCoPresenceDebug = trusted_co_presence_debug,
    }
end
end
