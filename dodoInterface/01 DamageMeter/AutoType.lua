-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

-- 자동 전환 대상 인스턴스 유형
local target_instance_types = {
    party = true,
    raid  = true,
}

-- ==============================
-- 캐싱
-- ==============================
local CreateFrame = CreateFrame
local Enum = Enum
local GetInstanceInfo = GetInstanceInfo
local InCombatLockdown = InCombatLockdown

local last_instance_id = nil
local pending_switch = false

-- ==============================
-- 기능: 모든 창을 피해량으로 전환
-- ==============================
local function is_enabled()
    return dodoDB.enableInterface ~= false and dodoDB.dmgMeterAutoDamageType ~= false
end

-- 블리자드 규칙상 타입 변경은 반드시 owner(DamageMeter)를 거쳐야 저장값/창이 동기화됨
local function switch_to_damage()
    local owner = DamageMeter
    if not owner or not owner.ForEachSessionWindow then return end

    local target = Enum.DamageMeterType.DamageDone
    owner:ForEachSessionWindow(function(win)
        if owner:GetSessionWindowDamageMeterType(win) ~= target then
            owner:SetSessionWindowDamageMeterType(win, target)
        end
    end)
end

local function try_switch(self)
    if InCombatLockdown() then
        pending_switch = true
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    pending_switch = false
    switch_to_damage()
end

-- ==============================
-- 이벤트
-- ==============================
local function on_event(self, event, isInitialLogin, isReloadingUi)
    if event == "PLAYER_ENTERING_WORLD" then
        local _, instance_type, _, _, _, _, _, instance_id = GetInstanceInfo()
        local in_target = target_instance_types[instance_type] == true
        local prev_id = last_instance_id
        last_instance_id = in_target and instance_id or nil

        -- UI 리로드는 입장이 아님 (던전 안에서 수동 변경한 항목 유지)
        if isReloadingUi then return end
        if not in_target or prev_id == instance_id then return end
        if not is_enabled() then return end

        try_switch(self)
    elseif event == "PLAYER_REGEN_ENABLED" then
        self:UnregisterEvent("PLAYER_REGEN_ENABLED")
        if pending_switch and is_enabled() then
            try_switch(self)
        end
        pending_switch = false
    end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:SetScript("OnEvent", on_event)
