-- ==============================
-- Inspired
-- ==============================
-- GCDhistory (https://www.curseforge.com/wow/addons/gcdhistory)

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

-- GCDhistory 이식: 최근 사용한 주문/아이템 기록 표시 (왼쪽으로 성장)
local GCD_DEFAULT_POS = { point = "BOTTOM", relativePoint = "BOTTOM", xOfs = 0, yOfs = 40 }
local GCD_FONT = STANDARD_TEXT_FONT
local SLIDE_DISTANCE = 50

-- 자동공격/자동사격 제외
local BLACKLIST = { [6603] = true, [75] = true }

local ITEM_SLOTS = {
    "HeadSlot", "NeckSlot", "ShoulderSlot", "BackSlot", "ChestSlot",
    "WristSlot", "MainHandSlot", "SecondaryHandSlot", "HandsSlot", "WaistSlot",
    "LegsSlot", "FeetSlot", "Finger0Slot", "Finger1Slot", "Trinket0Slot",
    "Trinket1Slot",
}

-- ==============================
-- 캐싱
-- ==============================
local C_Item = C_Item
local C_Spell = C_Spell
local C_Timer = C_Timer
local CreateFrame = CreateFrame
local GetInventoryItemID = GetInventoryItemID
local GetInventorySlotInfo = GetInventorySlotInfo
local UnitCastingInfo = UnitCastingInfo
local ipairs = ipairs
local issecretvalue = issecretvalue
local pairs = pairs
local table_insert = table.insert
local table_remove = table.remove
local wipe = wipe

-- ==============================
-- 상태
-- ==============================
local main_frame
local icon_frames = {}      -- [0] = 시전바 프레임, [1..n] = 기록 프레임
local spell_list = {}
local known_item_spells = {} -- [주문ID] = 아이템ID
local prev_spell_id, seq_count = nil, 0
local last_cast_id
local sent, sent_old, leftover = {}, {}, {}

local function get_icon_size() return (dodoDB and dodoDB.gcdIconSize)   or dodo.QOL_DEFAULTS.gcdIconSize end
local function get_count()     return (dodoDB and dodoDB.gcdSpellCount) or dodo.QOL_DEFAULTS.gcdSpellCount end
local function get_timeout()   return (dodoDB and dodoDB.gcdTimeout)    or dodo.QOL_DEFAULTS.gcdTimeout end
local function get_gap()       return (dodoDB and dodoDB.gcdSpacing)    or dodo.QOL_DEFAULTS.gcdSpacing end

-- ==============================
-- 애니메이션 (오른쪽에서 슬라이드 인 + 페이드 아웃)
-- ==============================
local function create_anims(frame)
    local ag = frame:CreateAnimationGroup()
    ag:SetToFinalAlpha(true)

    local jump = ag:CreateAnimation("Translation")
    jump:SetOffset(SLIDE_DISTANCE, 0)
    jump:SetDuration(0)
    jump:SetOrder(1)

    local slide = ag:CreateAnimation("Translation")
    slide:SetOffset(-SLIDE_DISTANCE, 0)
    slide:SetDuration(0.2)
    slide:SetSmoothing("OUT")
    slide:SetOrder(2)

    local fade = ag:CreateAnimation("Alpha")
    fade:SetFromAlpha(0)
    fade:SetToAlpha(1)
    fade:SetDuration(0.2)
    fade:SetOrder(2)
    frame.animIn = ag

    local out = frame:CreateAnimationGroup()
    local out_fade = out:CreateAnimation("Alpha")
    out_fade:SetFromAlpha(1)
    out_fade:SetToAlpha(0)
    out_fade:SetDuration(0.3)
    out_fade:SetSmoothing("OUT")
    out:SetScript("OnFinished", function(self) self:GetParent():Hide() end)
    frame.animOut = out
end

local function stop_in(frame)
    if frame.animIn:IsPlaying() then frame.animIn:Stop() end
end

local function play_out(frame)
    if frame.animOut:IsPlaying() then frame.animOut:Stop() end
    frame.animOut:Play()
end

-- ==============================
-- 프레임 생성/배치
-- ==============================
local function create_icon_frame(i)
    local size = get_icon_size()
    local frame = CreateFrame("Frame", nil, main_frame)
    frame:SetSize(size, size)

    frame.icon = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    frame.icon:SetAllPoints()

    frame.cooldown = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
    frame.cooldown:SetAllPoints()
    frame.cooldown:SetHideCountdownNumbers(true)
    frame.cooldown:SetDrawEdge(true)

    frame.text = frame:CreateFontString(nil, "OVERLAY")
    frame.text:SetFont(GCD_FONT, 16, "OUTLINE")
    frame.text:SetPoint("CENTER", frame, "CENTER", 0, 0)

    create_anims(frame)
    if i == 1 then frame:SetFrameStrata("LOW") end
    frame:Hide()
    icon_frames[i] = frame
    return frame
end

local function anchor_first(to_cast)
    local frame1 = icon_frames[1]
    if not frame1 then return end
    frame1:ClearAllPoints()
    if to_cast then
        frame1:SetPoint("RIGHT", icon_frames[0], "LEFT", -get_gap(), 0)
    else
        frame1:SetPoint("RIGHT", main_frame, "RIGHT", 0, 0)
    end
end

local function apply_layout()
    if not main_frame then return end
    local size, count, gap = get_icon_size(), get_count(), get_gap()
    main_frame:SetSize((size + gap) * count, size)

    for i = 0, count do
        local frame = icon_frames[i] or create_icon_frame(i)
        frame:SetSize(size, size)
        if i == 0 then
            frame:ClearAllPoints()
            frame:SetPoint("RIGHT", main_frame, "RIGHT", 0, 0)
            frame.icon:SetDesaturated(true)
        elseif i >= 2 then
            frame:ClearAllPoints()
            frame:SetPoint("RIGHT", icon_frames[i - 1], "LEFT", -gap, 0)
        end
    end
    anchor_first(icon_frames[0]:IsShown())
    for i = count + 1, #icon_frames do icon_frames[i]:Hide() end
end

-- ==============================
-- 표시 갱신
-- mode: "insert" / "move" / "timeout"
-- ==============================
local function update_display(mode)
    for i = 1, get_count() do
        local data = spell_list[i]
        local frame = icon_frames[i]

        if i == 1 and data and not data.castbar and mode == "insert" then
            stop_in(frame)
            frame.animIn:Play()
        end

        if data and not data.isExpired then
            frame.icon:SetTexture(data.icon)
            frame.spellid = data.spellid

            if data.interrupted then
                frame.icon:SetDesaturated(true)
                frame.icon:SetVertexColor(1, 0, 0)
                frame.text:SetText("")
            else
                frame.icon:SetDesaturated(false)
                frame.icon:SetVertexColor(1, 1, 1)
                frame.text:SetText(data.count > 0 and (data.count + 1) or "")
            end
            frame:Show()
            frame:SetAlpha(1)
        elseif mode == "timeout" then
            if frame:IsShown() and not frame.animOut:IsPlaying() then
                play_out(frame)
            end
        else
            frame:Hide()
        end
    end
end

local function on_expire(data)
    data.isExpired = true
    update_display("timeout")
end

local function insert_spell(spellid, is_cancel, is_item, is_castbar)
    if spellid == nil or BLACKLIST[spellid] then return end

    if spellid == prev_spell_id and not is_cancel then
        seq_count = seq_count + 1
    elseif not is_cancel then
        prev_spell_id = spellid
        seq_count = 0
    end

    local icon
    if is_item then
        icon = C_Item.GetItemIconByID(spellid)
    else
        local info = C_Spell.GetSpellInfo(spellid)
        icon = info and info.iconID
    end
    if icon == nil then return end

    local data = {
        icon = icon,
        count = seq_count,
        interrupted = is_cancel,
        spellid = spellid,
        isExpired = false,
        castbar = is_castbar,
    }
    local timeout = get_timeout()
    if timeout > 0 then
        C_Timer.After(timeout, function() on_expire(data) end)
    end
    table_insert(spell_list, 1, data)

    local count = get_count()
    if #spell_list > count then table_remove(spell_list, count + 1) end

    update_display("insert")
end

local function update_anchors(is_castbar)
    if is_castbar then
        table_remove(spell_list, get_count()) -- 시전바 프레임만큼 한 칸 밀리므로 마지막 제거
        update_display("move")
    end
    anchor_first(is_castbar)
end

-- ==============================
-- 아이템 사용 효과 주문 매핑
-- ==============================
local function scan_item_slots()
    for _, slot in ipairs(ITEM_SLOTS) do
        local idx = GetInventorySlotInfo(slot:upper())
        local itemid = GetInventoryItemID("player", idx)
        if itemid then
            local _, id = C_Item.GetItemSpell(itemid)
            if id then known_item_spells[id] = itemid end
        end
    end
end

local function insert_known(spellid, is_cancel, is_castbar)
    local itemid = known_item_spells[spellid]
    if itemid then
        insert_spell(itemid, is_cancel, true, is_castbar)
    else
        insert_spell(spellid, is_cancel, nil, is_castbar)
    end
end

-- ==============================
-- 이벤트
-- ==============================
local function set_cast_cooldown(cooldown, start, duration)
    if duration > 0 and start > 0 then
        cooldown:SetCooldown(start, duration)
    else
        cooldown:Clear()
    end
end

local function on_event(_, event, _, arg2, arg3, arg4, arg5)
    if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_EQUIPMENT_CHANGED" then
        scan_item_slots()
        return
    end
    if issecretvalue(arg2) or issecretvalue(arg3) or issecretvalue(arg4) then return end

    local castframe = icon_frames[0]

    if event == "UNIT_SPELLCAST_SENT" then
        sent_old.spellid, sent_old.castid = sent.spellid, sent.castid
        sent.spellid, sent.castid = arg4, arg3
        if sent.spellid == leftover.spellid then
            -- 숨겨진 SENT 이벤트(castid 불일치)로 누락된 성공 주문 복구
            insert_known(sent.spellid, nil, false)
            update_anchors(false)
            wipe(sent)
            wipe(leftover)
        end
    elseif event == "UNIT_SPELLCAST_FAILED_QUIET" then
        local is_castbar = arg4 ~= nil
        if not is_castbar and arg3 == sent.spellid and arg2 == sent.castid then
            if arg3 == 432472 or arg3 == 432459 then return end
            sent.spellid, sent.castid = sent_old.spellid, sent_old.castid
        end
    elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
        local name, _, texture, start_ms, end_ms, _, cast_id, _, spellid = UnitCastingInfo("player")
        if issecretvalue(name) or issecretvalue(end_ms) or issecretvalue(spellid) then return end
        if sent.spellid == nil then
            -- /stopcasting 매크로 등으로 SENT 없이 시작되는 경우
            sent.spellid, sent.castid = spellid, cast_id
        end
        if name then
            castframe.icon:SetTexture(texture)
            castframe.spellid = spellid

            if spellid == prev_spell_id then
                castframe.text:SetText(seq_count + 2)
                castframe.text:SetTextColor(1, 1, 1)
                castframe.text:Show()
            else
                castframe.text:Hide()
            end

            local duration = (end_ms - start_ms) / 1000
            set_cast_cooldown(castframe.cooldown, end_ms / 1000 - duration, duration)
            stop_in(castframe)
            castframe.animIn:Play()
            castframe:Show()
            update_anchors(true)
        else
            castframe:Hide()
        end
    elseif event == "UNIT_SPELLCAST_STOP" then
        if not UnitCastingInfo("player") then castframe:Hide() end
    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        if not UnitChannelInfo("player") then castframe:Hide() end
    elseif event == "UNIT_SPELLCAST_FAILED" then
        local is_castbar = arg4 ~= nil
        if arg2 == last_cast_id then return end -- 중복 이벤트
        last_cast_id = arg2
        if arg3 == sent.spellid and arg2 == sent.castid and is_castbar then
            insert_known(arg3, true, is_castbar)
            update_anchors(false)
            sent.spellid, sent.castid = nil, nil
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local is_castbar = arg4 ~= nil
        if arg3 == sent.spellid and arg2 == sent.castid then
            insert_known(arg3, nil, is_castbar)
            update_anchors(false)
            sent.spellid, sent.castid = nil, nil
        else
            leftover.spellid, leftover.castid = arg3, arg2
        end
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
        local is_castbar = arg5 ~= nil
        if arg2 == last_cast_id then return end
        last_cast_id = arg2
        if arg3 == sent.spellid and arg2 == sent.castid then
            insert_known(arg3, true, is_castbar)
            update_anchors(false)
            sent.spellid, sent.castid = nil, nil
        end
    end
end

-- ==============================
-- 활성/비활성
-- ==============================
local function build_frame()
    if main_frame then return end
    local LEM = LibStub("LibEditMode")
    local _sv = dodoDB.editMode and dodoDB.editMode["GCD"]
    local _pt = (_sv and _sv.point) and _sv or GCD_DEFAULT_POS

    main_frame = CreateFrame("Frame", "dodoEditModeGCD", UIParent)
    main_frame:SetPoint(_pt.point, UIParent, _pt.relativePoint or _pt.point, _pt.xOfs or 0, _pt.yOfs or 0)
    main_frame:SetScript("OnEvent", on_event)

    LEM:AddFrame(main_frame, function(_, _, pt, x, y)
        dodoDB.editMode = dodoDB.editMode or {}
        dodoDB.editMode["GCD"] = { point = pt, relativeTo = "UIParent", relativePoint = pt, xOfs = x, yOfs = y }
    end, { point = _pt.point, x = _pt.xOfs or 0, y = _pt.yOfs or 0 }, "주문시전 기록")

    local D = dodo.QOL_DEFAULTS
    LEM:AddFrameSettings(main_frame, {
        { kind=LEM.SettingType.Slider, name="아이콘 크기", default=D.gcdIconSize, minValue=20, maxValue=80, valueStep=1,
          get=function() return get_icon_size() end,
          set=function(_,v) if dodoDB then dodoDB.gcdIconSize=v end; dodo.GCDUpdateVisual() end },
        { kind=LEM.SettingType.Slider, name="기록 개수", default=D.gcdSpellCount, minValue=1, maxValue=10, valueStep=1,
          get=function() return get_count() end,
          set=function(_,v) if dodoDB then dodoDB.gcdSpellCount=v end; dodo.GCDUpdateVisual() end },
        { kind=LEM.SettingType.Slider, name="유지 시간(초)", default=D.gcdTimeout, minValue=0, maxValue=30, valueStep=1,
          get=function() return get_timeout() end,
          set=function(_,v) if dodoDB then dodoDB.gcdTimeout=v end end },
        { kind=LEM.SettingType.Slider, name="아이콘 간격", default=D.gcdSpacing, minValue=0, maxValue=10, valueStep=1,
          get=function() return get_gap() end,
          set=function(_,v) if dodoDB then dodoDB.gcdSpacing=v end; dodo.GCDUpdateVisual() end },
    })

    -- 편집모드 배경
    local bg = main_frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:Hide()
    LEM:RegisterCallback("enter", function() bg:Show() end)
    LEM:RegisterCallback("exit", function() bg:Hide() end)
end

local function update_visual()
    local is_enabled = dodoDB and dodo.QOLIsEnabled("enableGCD")
    if is_enabled then
        build_frame()
        apply_layout()
        scan_item_slots()
        main_frame:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
        main_frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        main_frame:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
        main_frame:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
        main_frame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
        main_frame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
        main_frame:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
        main_frame:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
        main_frame:RegisterUnitEvent("UNIT_SPELLCAST_FAILED_QUIET", "player")
        main_frame:RegisterEvent("PLAYER_ENTERING_WORLD")
        main_frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    elseif main_frame then
        main_frame:UnregisterAllEvents()
        wipe(spell_list)
        wipe(sent)
        wipe(sent_old)
        wipe(leftover)
        prev_spell_id, seq_count = nil, 0
        for _, frame in pairs(icon_frames) do frame:Hide() end
    end
end
dodo.GCDUpdateVisual = update_visual

-- ==============================
-- 초기화
-- ==============================
local function on_init_event(self)
    if dodoDB.enableGCD == nil then dodoDB.enableGCD = true end
    update_visual()
    self:UnregisterEvent("PLAYER_LOGIN")
end

local init_gcd = CreateFrame("Frame")
init_gcd:RegisterEvent("PLAYER_LOGIN")
init_gcd:SetScript("OnEvent", on_init_event)
