-- ==============================
-- Inspired
-- ==============================
-- EXBOSS (https://www.curseforge.com/wow/addons/exboss) TrashCD
-- 이름표 아이콘

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

dodo.Encounter.TrashCD = dodo.Encounter.TrashCD or {}
local TrashCD = dodo.Encounter.TrashCD

-- ==============================
-- [NameplateMarker]
-- ==============================
do

local NameplateMarker = {}
TrashCD.NameplateMarker = NameplateMarker

local ICON_CENTER_GAP = 8
local FRAME_STRATA = "DIALOG"
local FRAME_LEVEL = 6200
local READY_BORDER = dodo.Colors.Primary.Green         -- 준비됨: 초록
local NORMAL_BORDER = dodo.Colors.Primary.Black         -- 평소: 검정
-- 스킬 분류(TrashData 스킬의 role)별 테두리 색: 우두머리 경보 타임라인 색(dodo.Colors.Encounter)과 동일
local ROLE_BORDER = {
    Tank = dodo.Colors.Encounter.Tank,
    Heal = dodo.Colors.Encounter.Heal,
    Phase = dodo.Colors.Encounter.Phase,
}

-- ==============================
-- 캐싱
-- ==============================
local C_AddOns = C_AddOns
local C_DurationUtil = C_DurationUtil
local C_NamePlate = C_NamePlate
local CreateFrame = CreateFrame
local UIParent = UIParent
local WorldFrame = WorldFrame
local issecretvalue = issecretvalue
local math_max = math.max
local math_min = math.min
local pairs = pairs
local tonumber = tonumber
local tostring = tostring
local type = type

local frames_by_unit = {}
local icon_pool = {}
local cached_addon_type = nil

-- ==============================
-- 설정 읽기 (설정창은 추후: TrashCD.DEFAULTS 의 값이 기본)
-- ==============================
local function get_icon_layout()
    local size = math_max(10, math_min(300, tonumber(TrashCD.Get("encounterTrashCDIconSize")) or 26))
    local offset_x = math_max(-1000, math_min(1000, tonumber(TrashCD.Get("encounterTrashCDIconOffsetX")) or 6))
    local offset_y = math_max(-1000, math_min(1000, tonumber(TrashCD.Get("encounterTrashCDIconOffsetY")) or 0))
    local spacing = math_max(0, math_min(20, tonumber(TrashCD.Get("encounterTrashCDIconSpacing")) or 2))
    return size, offset_x, offset_y, spacing
end

-- ==============================
-- 이름표 앵커 해석
-- ==============================
-- 다른 이름표 애드온이 켜져 있으면 그쪽 체력바에 붙임 (Platynator / Plater / EllesmereUI / PlateColor)
local function get_nameplate_addon_type()
    if cached_addon_type then return cached_addon_type end
    local function loaded(name)
        return C_AddOns.IsAddOnLoaded(name) == true
    end
    if loaded("Platynator") then
        cached_addon_type = "platynator"
    elseif loaded("EllesmereUINameplates") then
        cached_addon_type = "ellesmere"
    elseif loaded("PlateColor") then
        cached_addon_type = "platecolor"
    elseif loaded("Plater") then
        cached_addon_type = "plater"
    else
        cached_addon_type = "default"
    end
    return cached_addon_type
end

local function get_nameplate(unit)
    return C_NamePlate.GetNamePlateForUnit(unit)
end

local function is_usable_anchor_candidate(obj, plate)
    if not obj or type(obj.GetObjectType) ~= "function" then return false end
    if obj.IsForbidden and obj:IsForbidden() then return false end
    if obj.IsVisible and not obj:IsVisible() then return false end

    local current = obj
    for _ = 1, 8 do
        if not current or type(current.GetParent) ~= "function" then break end
        current = current:GetParent()
        if not current then break end
        if current == plate or current == UIParent or current == WorldFrame then return true end
        if current.IsForbidden and current:IsForbidden() then return false end
        if current.IsShown and not current:IsShown() then return false end
    end

    return true
end

local function resolve_plate_anchor_target(plate)
    if type(plate) ~= "table" then return nil end

    local addon_type = get_nameplate_addon_type()

    if addon_type == "platynator" then
        if type(plate.GetChildren) == "function" then
            local children = { plate:GetChildren() }
            for i = 1, #children do
                local child = children[i]
                if is_usable_anchor_candidate(child, plate) and child.widgets and child.AurasManager then
                    if type(child.GetChildren) == "function" then
                        local widgets = { child:GetChildren() }
                        for j = 1, #widgets do
                            local widget = widgets[j]
                            local details = widget and widget.details
                            if is_usable_anchor_candidate(widget, plate) and type(details) == "table"
                                and details.kind == "health" and widget.statusBar then
                                return widget
                            end
                        end
                    end
                    return child
                end
            end
        end
        -- Platynator 는 자체 표시를 설치한 직후 블리자드 UnitFrame 을 숨김: 그 바에 붙으면 숨겨진 프레임을 따라감
        return nil

    elseif addon_type == "plater" then
        -- Plater 는 레이아웃마다 체력바에 정확히 붙은 이 프레임을 직접 유지
        local anchor = plate.PlaterAnchorFrame
        if is_usable_anchor_candidate(anchor, plate) then return anchor end

    elseif addon_type == "ellesmere" then
        if type(plate.GetChildren) == "function" then
            local children = { plate:GetChildren() }
            for i = 1, #children do
                local child = children[i]
                if child.health and child.unit and is_usable_anchor_candidate(child.health, plate) then
                    return child.health
                end
            end
        end

    else
        -- 기본 블리자드 이름표: 체력바 전체 컨테이너가 양옆 장식에 맞는 기준
        local unit_frame = plate.UnitFrame or plate.unitFrame
        local container = unit_frame and unit_frame.HealthBarsContainer
        if container and is_usable_anchor_candidate(container, plate) then return container end
        if unit_frame and is_usable_anchor_candidate(unit_frame, plate) then return unit_frame end
    end

    local candidates = {
        plate.unitFrame and plate.unitFrame.healthBar,
        plate.UnitFrame and plate.UnitFrame.healthBar,
        plate.unitFrame and plate.unitFrame.HealthBar,
        plate.UnitFrame and plate.UnitFrame.HealthBar,
        plate.unitFrame,
        plate.UnitFrame,
    }
    for i = 1, #candidates do
        local obj = candidates[i]
        if is_usable_anchor_candidate(obj, plate) then return obj end
    end

    return plate
end

local function anchor_unit_frame_to_plate(frame, plate)
    if not (frame and plate) then return end
    local anchor_target = frame._anchorPlate == plate and frame._anchorTarget or nil
    -- Platynator 는 스타일마다 표시를 만들고 비활성은 숨김: 캐시된 체력 위젯이 낡을 수 있음
    if anchor_target and get_nameplate_addon_type() == "platynator"
        and not is_usable_anchor_candidate(anchor_target, plate) then
        anchor_target = nil
    end
    if not anchor_target then
        anchor_target = resolve_plate_anchor_target(plate)
        -- nil 은 Platynator 가 아직 표시를 설치하지 않은 동안뿐: 일단 이름표를 따라가고 다음 갱신에서 다시 해석
        frame._anchorPlate = anchor_target and plate or nil
        frame._anchorTarget = anchor_target
        anchor_target = anchor_target or plate
    end
    frame:ClearAllPoints()
    if type(frame.SetAllPoints) == "function" then
        frame:SetAllPoints(anchor_target)
    else
        local width = anchor_target:GetWidth()
        local height = anchor_target:GetHeight()
        width = (not issecretvalue(width)) and tonumber(width) or nil
        height = (not issecretvalue(height)) and tonumber(height) or nil
        frame:SetSize(width and width > 0 and width or 120, height and height > 0 and height or 28)
        frame:SetPoint("CENTER", anchor_target, "CENTER", 0, 0)
    end
end

-- ==============================
-- 프레임 / 아이콘 (풀 재사용)
-- ==============================
local function ensure_unit_frame(unit)
    if type(unit) ~= "string" or unit == "" then return nil end
    local frame = frames_by_unit[unit]
    if frame then return frame end

    frame = CreateFrame("Frame", nil, UIParent)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata(FRAME_STRATA)
    frame:SetFrameLevel(FRAME_LEVEL)
    frame:SetFixedFrameLevel(true)
    frame:SetSize(220, 40)
    frame:EnableMouse(false)
    frame:Hide()

    frame.leftIcons = {}
    frame.rightIcons = {}
    frames_by_unit[unit] = frame
    return frame
end

local function create_icon(owner)
    local icon = CreateFrame("Frame", nil, owner)
    icon:EnableMouse(false)

    local bg = icon:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(icon)
    bg:SetColorTexture(0.04, 0.04, 0.05, 0.92)
    icon.bg = bg

    local texture = icon:CreateTexture(nil, "ARTWORK")
    texture:SetPoint("TOPLEFT", 1, -1)
    texture:SetPoint("BOTTOMRIGHT", -1, 1)
    texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon.texture = texture

    -- 남은 시간 숫자는 쿨다운 프레임의 기본 카운트다운을 사용 (별도 갱신 틱 불필요)
    local cooldown = CreateFrame("Cooldown", nil, icon, "CooldownFrameTemplate")
    cooldown:SetAllPoints(icon)
    cooldown:SetDrawEdge(true)
    cooldown:SetDrawSwipe(true)
    cooldown:SetReverse(false)
    cooldown:SetHideCountdownNumbers(false)
    cooldown:Hide()
    icon.cooldown = cooldown

    local border = CreateFrame("Frame", nil, icon, "BackdropTemplate")
    border:SetAllPoints(icon)
    border:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 3 })
    border:SetFrameLevel(icon:GetFrameLevel() + 2)
    icon.border = border

    return icon
end

local function acquire_icon(owner)
    local icon = icon_pool[#icon_pool]
    if icon then
        icon_pool[#icon_pool] = nil
        icon:SetParent(owner)
    else
        icon = create_icon(owner)
    end
    icon:SetFrameStrata(FRAME_STRATA)
    icon:SetFrameLevel(owner:GetFrameLevel() + 1)
    return icon
end

local function release_icon(icon)
    if not icon then return end
    icon:Hide()
    icon:ClearAllPoints()
    icon.cooldown:Clear()
    icon.cooldown:Hide()
    icon.texture:SetTexture(nil)
    icon:SetParent(UIParent)
    icon_pool[#icon_pool + 1] = icon
end

local function ensure_icon_frame(owner, side, index)
    local pool = side == "left" and owner.leftIcons or owner.rightIcons
    local icon = pool[index]
    if icon then return icon end
    icon = acquire_icon(owner)
    pool[index] = icon
    return icon
end

local function hide_unused_icons(pool, start_index)
    for i = #pool, start_index, -1 do
        local icon = pool[i]
        if icon then release_icon(icon) end
        pool[i] = nil
    end
end

local function apply_cooldown(icon, row)
    local cooldown = icon.cooldown
    if row.ready == true then
        cooldown:Hide()
        return
    end
    local duration = tonumber(row.duration) or 0
    local remaining = tonumber(row.remaining) or 0
    local start_time = tonumber(row.startTime)
    if duration <= 0 or remaining <= 0 or not start_time then
        cooldown:Hide()
        return
    end
    -- 원래 시작 시각(startTime)에서 끝 시각을 계산: 갱신 때마다 쿨다운이 다시 시작되지 않음 (GetTime()+remaining 으로 바꾸지 말 것)
    local duration_object = C_DurationUtil.CreateDuration()
    duration_object:SetTimeFromEnd(start_time + duration, duration, 1)
    cooldown:SetCooldownFromDurationObject(duration_object, true)
    cooldown:Show()
end

-- 테두리 색: 탱커/힐러/페이즈 스킬은 우두머리 경보 타임라인과 같은 역할 색, 그 외는 평소 검정 / 준비됨 초록
local function apply_border(icon, ready, role)
    local color = ROLE_BORDER[role] or (ready == true and READY_BORDER or NORMAL_BORDER)
    icon.border:SetBackdropBorderColor(color.r, color.g, color.b, 1)
    icon.border:Show()
end

local function place_icon(frame, pool, icon, index, side, size, offset_x, offset_y, spacing)
    icon:SetSize(size, size)
    icon:ClearAllPoints()
    if side == "left" then
        if index == 1 then
            icon:SetPoint("RIGHT", frame, "LEFT", -ICON_CENTER_GAP + offset_x, offset_y)
        else
            icon:SetPoint("RIGHT", pool[index - 1], "LEFT", -spacing, 0)
        end
    else
        if index == 1 then
            icon:SetPoint("LEFT", frame, "RIGHT", ICON_CENTER_GAP + offset_x, offset_y)
        else
            icon:SetPoint("LEFT", pool[index - 1], "RIGHT", spacing, 0)
        end
    end
end

local function render_side(frame, rows, side, size, offset_x, offset_y, spacing)
    local pool = side == "left" and frame.leftIcons or frame.rightIcons
    local count = 0
    for i = 1, #rows do
        local row = rows[i]
        if type(row) == "table" and tonumber(row.spellID) and (tostring(row.side or "right") == "left") == (side == "left") then
            count = count + 1
            local icon = ensure_icon_frame(frame, side, count)
            place_icon(frame, pool, icon, count, side, size, offset_x, offset_y, spacing)
            icon.texture:SetTexture(tonumber(row.iconFileID) or 136243)
            apply_cooldown(icon, row)
            apply_border(icon, row.ready, row.role)
            icon:Show()
        end
    end
    hide_unused_icons(pool, count + 1)
end

-- ==============================
-- 공개 API
-- ==============================
function NameplateMarker.HideAll()
    for _, frame in pairs(frames_by_unit) do
        if frame then
            frame:Hide()
            hide_unused_icons(frame.leftIcons, 1)
            hide_unused_icons(frame.rightIcons, 1)
        end
    end
end

function NameplateMarker.HideUnit(unit)
    if type(unit) ~= "string" then return end
    local frame = frames_by_unit[unit]
    if not frame then return end
    hide_unused_icons(frame.leftIcons, 1)
    hide_unused_icons(frame.rightIcons, 1)
    frame:Hide()
end

local last_logged_rows = {} -- unit → 마지막으로 기록한 "행 수|프레임" (디버그: 바뀔 때만 기록)

function NameplateMarker.SetUnitTimers(unit, timers)
    if type(unit) ~= "string" then return end
    local plate = get_nameplate(unit)
    local frame = plate and ensure_unit_frame(unit) or nil
    if TrashCD.debug then
        local rows = type(timers) == "table" and #timers or 0
        local sig = rows .. (frame and "|frame" or "|noframe")
        if last_logged_rows[unit] ~= sig then
            last_logged_rows[unit] = sig
            TrashCD.DebugPrint(string.format("marker unit=%s rows=%d plate=%s frame=%s", unit, rows,
                tostring(plate ~= nil), tostring(frame ~= nil)))
        end
    end
    if not frame then
        NameplateMarker.HideUnit(unit)
        return
    end

    anchor_unit_frame_to_plate(frame, plate)

    local size, offset_x, offset_y, spacing = get_icon_layout()
    render_side(frame, timers or {}, "left", size, offset_x, offset_y, spacing)
    render_side(frame, timers or {}, "right", size, offset_x, offset_y, spacing)
    -- 부모가 숨겨져 있으면 보이는 자식도 가려짐
    frame:Show()
end

-- ==============================
-- Runtime / Timer 연결
-- ==============================
-- 이름표 하나의 아이콘 갱신: 확정된 신원과 같은 runtime 의 타이머만 표시
function TrashCD.UpdateUnitNameplate(unit, resolved, runtime)
    local rows = {}
    local resolved_npc_id = tonumber(type(resolved) == "table" and resolved.npcID or nil)
    if resolved_npc_id and type(runtime) == "table" and tonumber(runtime.matchedNPCID) == resolved_npc_id then
        rows = TrashCD.Timer.GetNameplateRows(runtime)
    end
    NameplateMarker.SetUnitTimers(unit, rows)
end

-- 타이머가 생기거나 준비됨/제거로 바뀌면 해당 이름표 아이콘만 다시 그림
function TrashCD.OnTimerChanged(runtime)
    if type(runtime) ~= "table" then return end
    local unit = runtime._nameplateUnit
    if type(unit) ~= "string" then return end
    NameplateMarker.SetUnitTimers(unit, TrashCD.Timer.GetNameplateRows(runtime))
end
end
