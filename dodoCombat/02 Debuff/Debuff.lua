-- ==============================
-- Inspired
-- ==============================
-- asDebuffFilter (https://www.curseforge.com/wow/addons/asdebufffilter)
-- Enhance QoL (https://www.curseforge.com/wow/addons/eqol)
-- Northern Sky Raid Tools (https://www.curseforge.com/wow/addons/northern-sky-raid-tools)

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: redundant-parameter, lowercase-global, param-type-mismatch, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

local configs = {
    size           = 56,
    sizerate       = 1,
    max_debuffs    = 6,
    gap            = 2,
    cool_fontsize  = 18,
    count_fontsize = 18,
    count_x        = 0,
    count_y        = 0,
    dispel_size    = 20,
    dispel_x       = 1,
    dispel_y       = 1,
}

local excluded_spell_ids = {
    [26013]  = true, -- 탈영병
    [71041]  = true, -- 탈영병 (인스턴스)
    [57723]  = true, -- 소진
    [57724]  = true, -- 만족함
    [80354]  = true, -- 시간 변위
    [95809]  = true, -- 포만감
    [160455] = true, -- 만족함
    [264689] = true, -- 피로
    [390435] = true, -- 탈진
    [97821]  = true, -- 죽기 디버프
}

local DISPEL_TYPE_NAMES = { "Magic", "Curse", "Disease", "Poison", "Bleed" }

local PREVIEW_BORDER_COLORS = {
    Magic   = {0.32, 0.66, 1.00},
    Curse   = {0.67, 0.16, 1.00},
    Disease = {0.70, 0.47, 0.00},
    Poison  = {0.00, 1.00, 0.00},
    Bleed   = {1.00, 0.29, 0.17},
}

local CreateFrame         = CreateFrame
local GetTime             = GetTime
local math_max            = math.max
local next                = next
local ipairs              = ipairs

local is_preview_active   = false
local debuff_container
local debuff_anchor
local debuff_buttons      = {}
local debuff_preview_frames
local anchor_frame        = nil
local default_pos         = { point = "CENTER", x = 0, y = 0 } -- 편집 모드 위치 초기화용 (load_position에서 갱신)
local main_frame          = CreateFrame("Frame", nil, UIParent)

-- ==============================
-- dispel 컬러맵 (lazy)
-- ==============================
local dispel_color_map
local function get_dispel_color_map()
    if not dispel_color_map then
        dispel_color_map = {}
        for _, t in ipairs(DISPEL_TYPE_NAMES) do
            dispel_color_map[t] = AuraUtil.GetAuraBorderColor(t)
        end
    end
    return dispel_color_map
end

-- ==============================
-- AuraButton 설정 콜백
-- ==============================
local function configure_button(button)
    local w = configs.size
    local h = configs.size * configs.sizerate
    button:SetSize(w - 8, h - 8)

    -- 아이콘 (BACKGROUND → 테두리보다 아래 레이어)
    if not button._dodo_icon then
        button._dodo_icon = button:CreateTexture(nil, "BACKGROUND")
        button._dodo_icon:SetAllPoints(button)
        button:SetIcon(button._dodo_icon)
    end
    button._dodo_icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    -- 테두리 컨테이너 (cooldown 위에 렌더링)
    if not button._dodo_border_frame then
        button._dodo_border_frame = CreateFrame("Frame", nil, button)
        button._dodo_border_frame:SetAllPoints(button)
    end
    button._dodo_border_frame:SetFrameLevel(button:GetFrameLevel() + 2)

    -- 기본 border (항상 표시, 회색 = 해제불가 디버프)
    if not button._dodo_base_border then
        button._dodo_base_border = button._dodo_border_frame:CreateTexture(nil, "ARTWORK", nil, 6)
        button._dodo_base_border:SetTexture("Interface\\Addons\\dodo\\Media\\Texture\\AuraBorder.tga")
    end
    button._dodo_base_border:ClearAllPoints()
    button._dodo_base_border:SetPoint("TOPLEFT",     button, "TOPLEFT",     -4,  4)
    button._dodo_base_border:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT",  4, -4)
    button._dodo_base_border:SetVertexColor(0.5, 0.5, 0.5, 1)

    -- dispel 컬러 border (타입 있을 때만 표시, 기본 border 위에 덮음)
    if not button._dodo_dispel_border then
        button._dodo_dispel_border = button._dodo_border_frame:CreateTexture(nil, "ARTWORK", nil, 7)
        button._dodo_dispel_border:SetTexture("Interface\\Addons\\dodo\\Media\\Texture\\AuraBorder.tga")
        button:AddDispelTypeTexture(button._dodo_dispel_border, {
            style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
            customDispelColorMap = get_dispel_color_map(),
            showWhenHarmful  = true,
            showWhenHelpful  = false,
        })
    end
    button._dodo_dispel_border:ClearAllPoints()
    button._dodo_dispel_border:SetPoint("TOPLEFT",     button, "TOPLEFT",     -4,  4)
    button._dodo_dispel_border:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT",  4, -4)

    -- overlay (swipe 위 텍스트/아이콘 레이어)
    if not button._dodo_overlay then
        button._dodo_overlay = CreateFrame("Frame", nil, button)
        button._dodo_overlay:SetAllPoints(button)
    end
    button._dodo_overlay:SetFrameLevel(button:GetFrameLevel() + 3)

    -- 스택 카운트 (SetFont 먼저, 그 후 SetApplicationCount — 등록 즉시 SetText 트리거 방지)
    local count_new = not button._dodo_count
    if count_new then
        button._dodo_count = button._dodo_overlay:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    end
    button._dodo_count:SetFont(STANDARD_TEXT_FONT, configs.count_fontsize, "OUTLINE")
    button._dodo_count:ClearAllPoints()
    button._dodo_count:SetPoint("BOTTOMRIGHT", button._dodo_overlay, "BOTTOMRIGHT", configs.count_x, configs.count_y)
    button._dodo_count:SetTextColor(1, 1, 0)
    if count_new then
        button:SetApplicationCount(button._dodo_count, {})
    end

    -- 쿨다운 swipe
    if not button._dodo_cooldown then
        button._dodo_cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
        button._dodo_cooldown:SetAllPoints(button._dodo_icon)
        button._dodo_cooldown:SetDrawEdge(false)
        button._dodo_cooldown:SetDrawSwipe(true)
        button._dodo_cooldown:SetHideCountdownNumbers(false)
        button._dodo_cooldown:SetReverse(true)
        button:SetDurationCooldown(button._dodo_cooldown)
    end
    for _, r in next, { button._dodo_cooldown:GetRegions() } do
        if r:GetObjectType() == "FontString" then
            r:SetFont(STANDARD_TEXT_FONT, configs.cool_fontsize, "OUTLINE")
            r:SetDrawLayer("OVERLAY")
            break
        end
    end

    -- dispel 타입 아이콘 (우상단)
    if not button._dodo_dispel_icon then
        local ov = CreateFrame("Frame", nil, button)
        ov:SetAllPoints(button)
        ov:SetFrameLevel(button:GetFrameLevel() + 4)
        button._dodo_dispel_icon_ov = ov
        button._dodo_dispel_icon = ov:CreateTexture(nil, "OVERLAY")
        button:AddDispelTypeTexture(button._dodo_dispel_icon, {
            style = Enum.CustomAuraButtonDispelTypeTextureStyle.Icon,
            showWhenHarmful = true,
            showWhenHelpful = false,
        })
    end
    button._dodo_dispel_icon:SetSize(configs.dispel_size, configs.dispel_size)
    button._dodo_dispel_icon:ClearAllPoints()
    button._dodo_dispel_icon:SetPoint("TOPRIGHT", button._dodo_dispel_icon_ov, "TOPRIGHT", configs.dispel_x, configs.dispel_y)

    button:SetMouseClickEnabled(false) -- 클릭은 뒤로 통과, 툴팁만 사용
    button:SetMouseMotionEnabled(true)
end

-- ==============================
-- AuraContainer 생성 / 갱신
-- ==============================
local function build_container()
    if not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
        C_AddOns.LoadAddOn("Blizzard_AuraContainer")
    end

    local w       = configs.size
    local h       = configs.size * configs.sizerate
    local spacing = configs.gap
    local limit   = configs.max_debuffs

    if not debuff_anchor then
        debuff_anchor = CreateFrame("Frame", nil, main_frame)
    end
    debuff_anchor:SetSize(w, h)
    debuff_anchor:SetPoint("RIGHT", main_frame, "CENTER", -spacing, 0)

    if not debuff_container then
        debuff_container = CreateFrame("AuraContainer", nil, main_frame, "CustomAuraContainerTemplate")
    end

    local row_width = math_max(w, w * limit + spacing * math_max(limit - 1, 0))
    debuff_container:SetSize(w, h)
    debuff_container:SetUnit("player")
    debuff_container:SetFlowLayoutAxis(AnchorUtil.FlowLayoutAxis.Horizontal)
    debuff_container:SetFlowLayoutAnchorPoint("TOPRIGHT")
    debuff_container:SetFlowLayoutGrowthDirection(AnchorUtil.FlowDirection.Left, AnchorUtil.FlowDirection.Down)
    debuff_container:SetFlowLayoutMaximumLineSize(row_width)
    debuff_container:ClearAllPoints()
    debuff_container:SetPoint("TOPRIGHT", debuff_anchor, "TOPRIGHT", 0, 0)

    local group_key         = "dodo_player_debuffs"
    local filter_string     = AuraUtil.CreateFilterString(AuraUtil.AuraFilters.Harmful)
    local candidate_filters = { excludeSpellIDs = excluded_spell_ids }
    local layout = {
        elementWidth   = w,
        elementHeight  = h,
        elementSpacing = spacing,
        lineSpacing    = spacing,
    }

    if debuff_container:HasAuraGroup(group_key) then
        debuff_container:SetAuraGroupMaxFrameCount(group_key, limit)
        debuff_container:SetAuraGroupCandidateFilters(group_key, candidate_filters)
        debuff_container:SetAuraGroupLayout(group_key, layout)
    else
        debuff_container:AddAuraGroup(group_key, filter_string, {
            maxFrameCount    = limit,
            sortMethod       = AuraContainerSortMethod.AuraInstanceIDOnly,
            sortDirection    = AuraContainerSortDirection.Normal,
            initializeFrame  = function(button)
                debuff_buttons[button] = true
                configure_button(button)
            end,
            candidateFilters = candidate_filters,
            layout           = layout,
        })
    end

    local is_enabled = dodo.CombatIsEnabled("useDebuff") and not is_preview_active
    debuff_container:SetEnabled(is_enabled)
    debuff_container:SetShown(is_enabled)
    debuff_anchor:SetShown(is_enabled)
end

-- ==============================
-- 미리보기 (Edit Mode용)
-- ==============================
local function show_preview_data()
    if not dodo.CombatIsEnabled("useDebuff") then return end
    is_preview_active = true
    if debuff_container then
        debuff_container:SetEnabled(false)
        debuff_container:Hide()
    end
    if debuff_anchor then debuff_anchor:Hide() end

    local w = configs.size
    local h = configs.size * configs.sizerate

    if not debuff_preview_frames then
        debuff_preview_frames = {}
        for i = 1, 6 do
            local frame = CreateFrame("Button", nil, main_frame, "dodo_DebuffFrameTemplate")
            debuff_preview_frames[i] = frame
            frame.cooldown:SetDrawEdge(false)
            frame.cooldown:SetDrawSwipe(true)
            frame.cooldown:SetHideCountdownNumbers(false)
            frame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            -- 실제 아이콘과 같게 테두리 안쪽 4px
            frame.icon:ClearAllPoints()
            frame.icon:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -4)
            frame.icon:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
            frame.cooldown:ClearAllPoints()
            frame.cooldown:SetAllPoints(frame.icon)
            local ov = CreateFrame("Frame", nil, frame)
            ov:SetAllPoints(frame)
            ov:SetFrameLevel(frame:GetFrameLevel() + 2)
            frame.overlayLayer = ov
            frame.border:SetParent(ov)
            frame.border:SetDrawLayer("ARTWORK")
            frame.count:SetParent(ov)
            frame.count:SetDrawLayer("OVERLAY")
            frame.count:SetFont(STANDARD_TEXT_FONT, configs.count_fontsize, "OUTLINE")
            frame.count:SetTextColor(1, 1, 0)
            frame.count:SetPoint("BOTTOMRIGHT", frame.icon, "BOTTOMRIGHT", configs.count_x, configs.count_y)
            for _, name in ipairs(DISPEL_TYPE_NAMES) do
                local di = frame["dispel" .. name]
                if di then
                    di:SetParent(ov)
                    di:SetSize(configs.dispel_size, configs.dispel_size)
                end
            end
        end
    end

    local fake = {
        { icon=135900, count=1, dispel="Magic",   duration=15 },
        { icon=136121, count=2, dispel="Curse",   duration=10 },
        { icon=135869, count=0, dispel="Disease", duration=8  },
        { icon=135925, count=5, dispel="Poison",  duration=12 },
        { icon=132242, count=0, dispel="Bleed",   duration=20 },
        { icon=136183, count=0, dispel=nil,        duration=0  },
    }

    for i = 1, configs.max_debuffs do
        local frame = debuff_preview_frames[i]
        local data  = fake[i] or {}
        frame:SetSize(w, h)
        frame.border:SetSize(w, h)
        frame:ClearAllPoints()
        if i == 1 then
            frame:SetPoint("RIGHT", main_frame, "CENTER", -configs.gap, 0)
        else
            frame:SetPoint("RIGHT", debuff_preview_frames[i - 1], "LEFT", -configs.gap, 0)
        end
        frame.icon:SetTexture(data.icon)
        frame.count:SetText((data.count and data.count > 0) and data.count or "")
        local c = data.dispel and PREVIEW_BORDER_COLORS[data.dispel]
        if c then
            frame.border:SetVertexColor(c[1], c[2], c[3])
        else
            frame.border:SetVertexColor(0.5, 0.5, 0.5)
        end
        if data.duration and data.duration > 0 then
            frame.cooldown:SetCooldown(GetTime(), data.duration)
            frame.cooldown:Show()
        else
            frame.cooldown:Clear()
            frame.cooldown:Hide()
        end
        for _, name in ipairs(DISPEL_TYPE_NAMES) do
            local di = frame["dispel" .. name]
            if di then
                di:SetAlpha(name == data.dispel and 1 or 0)
                di:Show()
            end
        end
        frame:Show()
    end
    for i = configs.max_debuffs + 1, 6 do
        if debuff_preview_frames[i] then debuff_preview_frames[i]:Hide() end
    end
end

local function hide_preview_data()
    is_preview_active = false
    if debuff_preview_frames then
        for _, f in ipairs(debuff_preview_frames) do f:Hide() end
    end
    local is_enabled = dodo.CombatIsEnabled("useDebuff")
    if debuff_container then
        debuff_container:SetEnabled(is_enabled)
        debuff_container:SetShown(is_enabled)
    end
    if debuff_anchor then debuff_anchor:SetShown(is_enabled) end
end

-- ==============================
-- 위치 적용
-- ==============================
local function load_position()
    if not anchor_frame then return end
    local slot_w   = configs.size + configs.gap
    local offset_x = slot_w * configs.max_debuffs / 2
    main_frame:ClearAllPoints()
    main_frame:SetPoint("CENTER", anchor_frame, "CENTER", offset_x, 0)

    default_pos.x = dodo.COMBAT_DEFAULTS.debuffAnchorX - offset_x
    default_pos.y = dodo.COMBAT_DEFAULTS.debuffAnchorY
end

-- ==============================
-- 설정 업데이트
-- ==============================
local function update_debuff_option()
    if not main_frame then return end

    configs.size        = dodoDB.debuffSize or dodo.COMBAT_DEFAULTS.debuffSize
    configs.max_debuffs = dodoDB.debuffMax  or dodo.COMBAT_DEFAULTS.debuffMax

    load_position()

    local w  = configs.size
    local h  = configs.size * configs.sizerate
    local dw = (w + configs.gap) * configs.max_debuffs

    if anchor_frame then
        anchor_frame:SetSize(dw, h)
    end

    local is_enabled = dodo.CombatIsEnabled("useDebuff")
    if is_enabled then
        build_container()
        for button in pairs(debuff_buttons) do
            configure_button(button)
        end
    else
        if debuff_container then
            debuff_container:SetEnabled(false)
            debuff_container:Hide()
        end
        if debuff_anchor then debuff_anchor:Hide() end
    end

    if is_preview_active then
        if is_enabled then show_preview_data() else hide_preview_data() end
    end
end

-- ==============================
-- 초기화
-- ==============================
local function init_frames()
    configs.size        = dodoDB.debuffSize or dodo.COMBAT_DEFAULTS.debuffSize
    configs.max_debuffs = dodoDB.debuffMax  or dodo.COMBAT_DEFAULTS.debuffMax

    main_frame:SetFrameStrata("MEDIUM")
    main_frame:SetSize(1, 1)
    load_position()
    main_frame:Show()

    local w  = configs.size
    local h  = configs.size * configs.sizerate

    local dw          = (w + configs.gap) * configs.max_debuffs
    if anchor_frame then
        anchor_frame:SetSize(dw, h)
    end

    if dodo.CombatIsEnabled("useDebuff") then
        build_container()
    end
end

local function on_login_event(self)
    local LEM = LibStub("LibEditMode")
    local D = dodo.COMBAT_DEFAULTS
    local ANCHOR_W = 120
    local _dp = { point=D.debuffAnchorPoint, relativePoint=D.debuffAnchorRelPoint, xOfs=D.debuffAnchorX, yOfs=D.debuffAnchorY }
    local _sv = dodoDB.editMode and dodoDB.editMode["Debuff"]
    local _pt = (_sv and _sv.point) and _sv or _dp
    anchor_frame = CreateFrame("Frame", "dodoEditModeDebuff", UIParent)
    anchor_frame:SetSize(ANCHOR_W, 60)
    anchor_frame:SetPoint(_pt.point, UIParent, _pt.relativePoint or _pt.point, _pt.xOfs or 0, _pt.yOfs or 0)
    LEM:AddFrame(anchor_frame, function(f, l, p, x, y)
        dodoDB.editMode = dodoDB.editMode or {}
        dodoDB.editMode["Debuff"] = { point=p, relativeTo="UIParent", relativePoint=p, xOfs=x, yOfs=y }
        load_position()
    end, default_pos, "디버프")
    LEM:AddFrameSettings(anchor_frame, {
        { kind=LEM.SettingType.Slider, name="아이콘 크기", default=dodo.COMBAT_DEFAULTS.debuffSize, minValue=30, maxValue=80, valueStep=2,
          disabled=function() return dodoDB and dodoDB.useDebuff == false end,
          get=function(l) return dodoDB and dodoDB.debuffSize or dodo.COMBAT_DEFAULTS.debuffSize end,
          set=function(l,v) if dodoDB then dodoDB.debuffSize=v end; if dodo.DebuffApply then dodo.DebuffApply() end end },
        { kind=LEM.SettingType.Slider, name="최대 표시 개수", default=dodo.COMBAT_DEFAULTS.debuffMax, minValue=1, maxValue=6, valueStep=1,
          disabled=function() return dodoDB and dodoDB.useDebuff == false end,
          get=function(l) return dodoDB and dodoDB.debuffMax or dodo.COMBAT_DEFAULTS.debuffMax end,
          set=function(l,v) if dodoDB then dodoDB.debuffMax=v end; if dodo.DebuffApply then dodo.DebuffApply() end end },
    })
    LEM:RegisterCallback("enter", show_preview_data)
    LEM:RegisterCallback("exit", hide_preview_data)
    init_frames()

    self:UnregisterEvent("PLAYER_LOGIN")
end

local init = CreateFrame("Frame")
init:RegisterEvent("PLAYER_LOGIN")
init:SetScript("OnEvent", on_login_event)

-- ==============================
-- 설정 등록
-- ==============================
dodo.DebuffApply = update_debuff_option
