-- ==============================
-- Inspired
-- ==============================
-- ActionBarsEnhanced (https://www.curseforge.com/wow/addons/actionbarsenhanced)

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

local COLOR_DB_KEYS  = dodo.AB_DB_KEYS.color
local COLOR_DEFAULTS = dodo.AB_DEFAULTS.color

-- ==============================
-- 캐싱
-- ==============================
local C_ActionBar = C_ActionBar
local C_CurveUtil = C_CurveUtil
local Enum = Enum
local ipairs = ipairs
local issecretvalue = issecretvalue
local pairs = pairs

local dodoColors = dodo.Colors
local registeredButtons = dodo.registeredButtons

local DesatCurve = C_CurveUtil.CreateCurve()
DesatCurve:SetType(Enum.LuaCurveType.Step)
DesatCurve:AddPoint(0, 0)
DesatCurve:AddPoint(0.001, 1)

-- 전체 쿨 길이 기준: GCD(1.5s) + 여유 0.15s 이하면 컬러, 초과면 흑백
local GcdDesatCurve = C_CurveUtil.CreateCurve()
GcdDesatCurve:SetType(Enum.LuaCurveType.Step)
GcdDesatCurve:AddPoint(0, 0)
GcdDesatCurve:AddPoint(1.65, 1)

-- ==============================
-- 기능 구현
-- ==============================
local bar_color_cache = {}
local function is_bar_color_enabled(barName)
    if not barName then return false end
    local cached = bar_color_cache[barName]
    if cached ~= nil then return cached end
    local dbKey = COLOR_DB_KEYS[barName]
    local result
    if not dbKey then
        result = COLOR_DEFAULTS[barName] or false
    elseif not dodoDB then
        result = COLOR_DEFAULTS[barName] or false
    else
        local val = dodoDB[dbKey]
        result = (val == nil) and (COLOR_DEFAULTS[barName] or false) or val
    end
    bar_color_cache[barName] = result
    return result
end
dodo.ActionbarInvalidateColorCache = function() bar_color_cache = {} end
dodo.ActionbarIsBarColorEnabled = is_bar_color_enabled

-- 색상 기능을 끌 때 블리자드 기본 색으로 한 번 되돌림 (ActionButton.lua UpdateUsable과 같은 값)
local function restore_icon_color(btn)
    if not btn.icon or not btn.action then return end
    btn.icon:SetDesaturation(0)
    local isUsable, notEnoughMana = C_ActionBar.IsUsableAction(btn.action)
    if isUsable then
        btn.icon:SetVertexColor(1, 1, 1)
    elseif notEnoughMana then
        btn.icon:SetVertexColor(0.5, 0.5, 1)
    else
        btn.icon:SetVertexColor(0.4, 0.4, 0.4)
    end
end

local function update_icon_color(btn)
    if not btn.icon then return end

    local isEnabled = (dodoDB and dodoDB.enableActionbar ~= false)
    if not isEnabled then return end

    local barName = dodo.get_bar_name_by_button(btn)
    if not barName or not is_bar_color_enabled(barName) then return end -- 꺼진 바는 블리자드 색 유지

    local r, g, b, desat = 1, 1, 1, 0
    if btn.__isOutOfRange then
        local c = dodoColors.Actionbar.Range
        r, g, b, desat = c.r, c.g, c.b, 1
    elseif btn.__isNotEnoughMana then
        local c = dodoColors.Actionbar.Mana
        r, g, b, desat = c.r, c.g, c.b, 1
    else
        r, g, b = 1, 1, 1
        if btn.__isUsable == false then
            desat = 1
        elseif btn.__cdVal then
            if btn.__cdUseTotal then
                desat = btn.__cdVal:EvaluateTotalDuration(GcdDesatCurve)
            else
                desat = btn.__cdVal:EvaluateRemainingDuration(DesatCurve)
            end
        else
            desat = 0
        end
    end

    btn.icon:SetVertexColor(r, g, b)
    btn.icon:SetDesaturation(desat)
end
dodo.ActionbarUpdateIconColor = update_icon_color

local function update_state(btn)
    if not btn.action then return end
    local isEnabled = (dodoDB and dodoDB.enableActionbar ~= false)
    if not isEnabled then
        if dodo.ActionbarUpdateButtonText then dodo.ActionbarUpdateButtonText(btn) end
        return
    end
    local barName = dodo.get_bar_name_by_button(btn)
    if not barName or not is_bar_color_enabled(barName) then
        update_icon_color(btn)
        if dodo.ActionbarUpdateButtonText then dodo.ActionbarUpdateButtonText(btn) end
        return
    end
    local isUsable, notEnoughMana = C_ActionBar.IsUsableAction(btn.action)
    btn.__isUsable = isUsable
    btn.__isNotEnoughMana = notEnoughMana
    update_icon_color(btn)
    if dodo.ActionbarUpdateButtonText then dodo.ActionbarUpdateButtonText(btn) end
end
dodo.ActionbarUpdateState = update_state

local function update_range_state(btn)
    if not btn.action then return end
    local isEnabled = (dodoDB and dodoDB.enableActionbar ~= false)
    if not isEnabled then return end
    local barName = dodo.get_bar_name_by_button(btn)
    if not barName or not is_bar_color_enabled(barName) then return end
    local inRange = C_ActionBar.IsActionInRange(btn.action)
    btn.__isOutOfRange = (inRange == false)
    update_icon_color(btn)
end
dodo.ActionbarUpdateRangeState = update_range_state

-- info/charges: ActionButton_ApplyCooldown 훅이 넘겨준 값 (없으면 직접 조회)
local function update_cooldown_state(btn, info, charges)
    if not btn.action then return end
    if dodoDB and dodoDB.enableActionbar == false then return end

    local barName = dodo.get_bar_name_by_button(btn)
    if not barName or not is_bar_color_enabled(barName) then
        btn.__cdVal = nil
        update_icon_color(btn)
        return
    end

    if not info then
        info = C_ActionBar.GetActionCooldown(btn.action)
        charges = C_ActionBar.GetActionCharges(btn.action)
    end
    -- local _, dbgSpellID = GetActionInfo(btn.action) -- 임시 디버그
    -- if dbgSpellID == 845 then
    --     print(GetTime(), btn.action, info and info.isActive, info and info.isOnGCD, info and info.duration)
    -- end
    -- 충전 기술은 충전 남아있어도 재충전 주기가 전체 길이로 잡혀서 기존 isOnGCD 판정 유지
    local maxCharges = charges and charges.maxCharges
    local isCharge = maxCharges and not issecretvalue(maxCharges) and maxCharges > 1
    -- 쿨다운이 돌고 있을 때만 조회 (/use 장비칸 매크로는 조회가 느림)
    local dur
    if isCharge or (info and info.isActive) then
        dur = C_ActionBar.GetActionCooldownDuration(btn.action)
    end
    if not isCharge and dur and dur.EvaluateTotalDuration then
        btn.__cdVal = (info and info.isActive) and dur or nil
        btn.__cdUseTotal = true
    else
        btn.__cdVal = (dur and info and not info.isOnGCD) and dur or nil
        btn.__cdUseTotal = false
    end
    update_icon_color(btn)
end
dodo.ActionbarUpdateCooldownState = update_cooldown_state

dodo.ActionbarApplyColor = function()
    local isEnabled = (dodoDB and dodoDB.enableActionbar ~= false)
    if not isEnabled then
        for btn in pairs(registeredButtons) do
            restore_icon_color(btn)
        end
        return
    end
    if not dodo.barButtons then return end
    for _, barInfo in ipairs(dodo.AB_BAR_ORDER) do
        local btns = dodo.barButtons[barInfo.name]
        if btns then
            if is_bar_color_enabled(barInfo.name) then
                for _, btn in ipairs(btns) do
                    if btn:IsVisible() then
                        update_cooldown_state(btn) -- 꺼져 있던 동안의 쿨다운 상태 갱신
                        update_state(btn)
                    end
                end
            else
                for _, btn in ipairs(btns) do
                    restore_icon_color(btn)
                end
            end
        end
    end
end
