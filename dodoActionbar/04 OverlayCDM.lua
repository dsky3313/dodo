-- ==============================
-- Inspired
-- ==============================
-- CDMButtonAuras (https://www.curseforge.com/wow/addons/cdmbuttonauras)

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

local BAR_INDEX_MAP = dodo.BAR_INDEX_MAP

local CDM_DB_KEYS  = dodo.AB_DB_KEYS.cdm
local CDM_DEFAULTS = dodo.AB_DEFAULTS.cdm

local ALL_CDM_GROUPS = {
    { group = "ActionButton",              barName = "MainActionBar"       },
    { group = "MultiBarBottomLeftButton",  barName = "MultiBarBottomLeft"  },
    { group = "MultiBarBottomRightButton", barName = "MultiBarBottomRight" },
    { group = "MultiBarRightButton",       barName = "MultiBarRight"       },
    { group = "MultiBarLeftButton",        barName = "MultiBarLeft"        },
    { group = "MultiBar5Button",           barName = "MultiBar5"           },
    { group = "MultiBar6Button",           barName = "MultiBar6"           },
    { group = "MultiBar7Button",           barName = "MultiBar7"           },
}

local CustomCDMConfigs = { -- 물약 지속시간
    [1236616] = { matchIDs = { 241308, 241309 }, duration = 30, type = 3 },
    [1236994] = { matchIDs = { 241288, 241289 }, duration = 30, type = 3 },
}

local enableCDMADebug = false

local CDMMapping_defaults = { -- [specID] = { buffSpellID = actionBarSpellID }
    [71] = { -- 무전
        [386633] = 12294,  -- 집행자의 정밀함 - 필사의 일격
    },
    [72] = { -- 분전
        [184361] = 1464,   -- 격노 - 광란
        [12950]  = 190411, -- 소용돌이 연마 - 소용돌이
    },
    [250] = { -- 혈죽
        [195181] = 195182, -- 뼈의 보호막 - 골수분쇄
    },
}

-- ==============================
-- 캐싱
-- ==============================
local BuffBarCooldownViewer = BuffBarCooldownViewer
local BuffIconCooldownViewer = BuffIconCooldownViewer
local C_CooldownViewer = C_CooldownViewer
local C_Item = C_Item
local C_Spell = C_Spell
local C_Timer = C_Timer
local C_UnitAuras = C_UnitAuras
local CreateFrame = CreateFrame
local Enum = Enum
local GetActionInfo = GetActionInfo
local GetSpecialization = GetSpecialization
local GetSpecializationInfo = GetSpecializationInfo
local GetTime = GetTime
local hooksecurefunc = hooksecurefunc
local InCombatLockdown = InCombatLockdown
local ipairs = ipairs
local issecretvalue = issecretvalue
local Item = Item
local math_abs = math.abs
local next = next
local pairs = pairs
local rawget = rawget
local type = type
local wipe = wipe

local custom_cdmauras = dodo.customCDMAuras
local custom_cdmspell_map = dodo.customCDMSpellMap

-- 현재 표시 중인 overlay만 추적 (poll 최적화)
local active_cdm_overlays = {}
local start_cdm_ticker -- 아래에서 정의 (poll_cdm_timer_overlays 다음)

-- CDM 아이콘별 연결된 overlay 목록: [item] = { [overlay] = true }
local item_overlays = {}
local EMPTY = {}

-- overlay.viewerItem은 반드시 이 함수로 변경 (목록과 동기화)
local function set_viewer_item(overlay, item)
    local old = overlay.viewerItem
    if old == item then return end
    if old then item_overlays[old][overlay] = nil end
    if item then
        item_overlays[item] = item_overlays[item] or {}
        item_overlays[item][overlay] = true
    end
    overlay.viewerItem = item
end

-- ==============================
-- 스펙별 CDM 매핑
-- ==============================
local function get_cdm_map()
    if not dodoDB then return nil end
    local specID
    if dodo.IS_FOREVER then
        -- Forever는 spec 없음 → classID(1~13)를 키로 사용 (specID와 겹치지 않음)
        specID = select(3, UnitClass("player"))
    else
        local specIndex = GetSpecialization()
        if not specIndex then return nil end
        specID = GetSpecializationInfo(specIndex)
    end
    if not specID then return nil end
    dodoDB.cdmMapping = dodoDB.cdmMapping or {}
    if not dodoDB.cdmMapping[specID] then
        dodoDB.cdmMapping[specID] = {}
        local defaults = CDMMapping_defaults[specID]
        if defaults then
            for k, v in pairs(defaults) do
                dodoDB.cdmMapping[specID][k] = v
            end
        end
    end
    return dodoDB.cdmMapping[specID]
end

-- ==============================
-- 기능 구현
-- ==============================
local function is_bar_cdm_enabled(barName)
    if not barName then return false end
    local dbKey = CDM_DB_KEYS[barName]
    if not dbKey then return CDM_DEFAULTS[barName] or false end
    if not dodoDB then return CDM_DEFAULTS[barName] or false end
    local val = dodoDB[dbKey]
    if val == nil then return CDM_DEFAULTS[barName] or false end
    return val
end

dodo.ActionbarInvalidateCDMCache = function() end -- 99 Options.lua 호환용 스텁 (캐시 없음)

local function customize_cooldown_text(cooldown)
    if not cooldown or cooldown.__textHooked then return end
    local region = cooldown:GetCountdownFontString()
    if region then
        local parent = cooldown:GetParent()
        region:SetParent(parent)
        region:ClearAllPoints()
        region:SetPoint("TOPLEFT", parent, "TOPLEFT", 5, -5)
        region:SetTextColor(0, 1, 0, 1)

        hooksecurefunc(region, "SetTextColor", function(self, r, g, b, a)
            if r ~= 0 or g ~= 1 or b ~= 0 then
                self:SetTextColor(0, 1, 0, 1)
            end
        end)
        hooksecurefunc(region, "SetPoint", function(self, point, relativeTo, relativePoint, x, y)
            if relativeTo ~= parent or point ~= "TOPLEFT" or x ~= 5 or y ~= -5 then
                self:SetParent(parent)
                self:ClearAllPoints()
                self:SetPoint("TOPLEFT", parent, "TOPLEFT", 5, -5)
            end
        end)
        cooldown.__textHooked = true
    end
end

-- CDM Overlay Mixin
CDMOverlayMixin = {}

function CDMOverlayMixin:OnLoad()
    local parent = self:GetParent()
    self:SetSize(parent:GetSize())
    self.InnerGlow:SetVertexColor(0, 1, 0, 1)
    self.Count:SetTextColor(1, 1, 0)

    if parent.cooldown then
        self:SetFrameStrata(parent.cooldown:GetFrameStrata())
        self:SetFrameLevel(parent.cooldown:GetFrameLevel() + 1)
    end

    self.Cooldown:SetPoint("TOPLEFT", parent.icon, "LEFT", 5, 0)
    self.Cooldown:SetPoint("BOTTOMRIGHT", parent.icon, "BOTTOM", 0, 3)
    self.Cooldown:SetDrawSwipe(false)
    self.Cooldown:SetUseAuraDisplayTime(true)
    self.Cooldown:SetCountdownFont("NumberFontNormal")
    self.Cooldown:SetHideCountdownNumbers(true)
    self.Cooldown:SetCountdownAbbrevThreshold(60)
    self.Cooldown:SetScript('OnCooldownDone', function () self:Update() end)
    self:Hide()
end

function CDMOverlayMixin:StartCustomCDM(spellID, duration, startTime)
    self.customCDMSpellID = spellID
    self.customCDMEndTime = startTime + duration

    active_cdm_overlays[self] = true
    start_cdm_ticker()
    self.InnerGlow:Show()
    self.Cooldown:SetCooldown(startTime, duration)
    self.Cooldown:Show()
    self:Show()

    if enableCDMADebug then
        local p = self:GetParent()
        print(string.format("[CDM] StartCustomCDM btn=%s spellID=%d dur=%.1f",
            p and p:GetName() or "?", spellID, duration))
    end

    customize_cooldown_text(self.Cooldown)
end

function CDMOverlayMixin:StopCustomCDM()
    if enableCDMADebug then
        local p = self:GetParent()
        print(string.format("[CDM] StopCustomCDM btn=%s viewerItem=%s customSpell=%s",
            p and p:GetName() or "?",
            tostring(self.viewerItem ~= nil),
            tostring(self.customCDMSpellID)))
    end
    active_cdm_overlays[self] = nil
    set_viewer_item(self, nil)
    self.customCDMSpellID = nil
    self.customCDMEndTime = nil
    self.Cooldown:Clear()
    self.Cooldown:Hide()
    self.InnerGlow:Hide()
    self.Count:Hide()
    self.TimerCooldown:Hide()
    self:Hide()
end

function CDMOverlayMixin:Update()
    local parent = self:GetParent()
    if not parent then return end

    -- OnLoad 시 cooldown이 미초기화 상태면 레벨이 틀릴 수 있어서 매번 재동기화
    -- Strata도 맞춰야 같은 Strata 내 FrameLevel 비교가 유효
    if parent.cooldown then
        self:SetFrameStrata(parent.cooldown:GetFrameStrata())
        self:SetFrameLevel(parent.cooldown:GetFrameLevel() + 1)
    end

    local barName = dodo.get_bar_name_by_button(parent)
    if not barName or not is_bar_cdm_enabled(barName) then self:StopCustomCDM(); return end

    -- 물약 바 CDM 처리: OverlayPotion이 로드된 경우 해당 바의 포션 여부 확인
    if dodo.is_bar_potion_proc_enabled and dodo.is_bar_potion_proc_enabled(barName) and parent.action then
        local actionType, id = GetActionInfo(parent.action)
        local activeFake = nil
        local matchedSpellID = nil
        if actionType == "spell" then
            local baseSpellID = C_Spell.GetBaseSpell(id)
            matchedSpellID = baseSpellID or id
            activeFake = custom_cdmauras[matchedSpellID]
        elseif actionType == "item" then
            local _, spellID = C_Item.GetItemSpell(id)
            matchedSpellID = spellID or id
            activeFake = custom_cdmauras[matchedSpellID]
        end

        if activeFake and matchedSpellID then
            local remaining = activeFake.duration - (GetTime() - activeFake.startTime)
            if remaining > 0 then
                self:StartCustomCDM(matchedSpellID, activeFake.duration, activeFake.startTime)
                return
            else
                custom_cdmauras[matchedSpellID] = nil
            end
        end
    end

    local item = self.viewerItem
    if item and item.isActive then
        -- 초기 시드: 현재 CDM 프레임 상태 반영 (이후 갱신은 hook_viewer_item 후킹이 처리)
        local appFS = (item.Applications and item.Applications.Applications)
                   or (item.Icon and item.Icon.Applications)
        if appFS then
            local val = appFS:GetText()
            if val ~= nil and (issecretvalue(val) or (val ~= "" and val ~= "0")) then
                self.Count:SetText(val)
                self.Count:Show()
            else
                self.Count:Hide()
            end
        else
            self.Count:Hide()
        end
        self.Cooldown:Hide() -- 쿨다운은 SetCooldownFromDurationObject/SetCooldown 후킹에서 채워짐

        active_cdm_overlays[self] = true
        start_cdm_ticker()
        self.InnerGlow:Show()
        self:Show()
        if enableCDMADebug then
            local p = self:GetParent()
            print(string.format("[CDM] Update→Show btn=%s level=%d strata=%s cdLevel=%d cdStrata=%s",
                p and p:GetName() or "?",
                self:GetFrameLevel(),
                self:GetFrameStrata(),
                p and p.cooldown and p.cooldown:GetFrameLevel() or -1,
                p and p.cooldown and p.cooldown:GetFrameStrata() or "?"))
        end
    else
        if enableCDMADebug then
            local p = self:GetParent()
            print(string.format("[CDM] Update→Stop btn=%s viewerItem=%s isActive=%s",
                p and p:GetName() or "?",
                tostring(item ~= nil),
                tostring(item and item.isActive)))
        end
        self:StopCustomCDM()
    end
end

-- macroName → { equipSlot → true } 캐시 (GetActionInfo macro id 신뢰 불가 → 이름 기반 매칭)
local trinket_macro_slots = {}

local function scan_trinket_macros()
    wipe(trinket_macro_slots)
    local numAcc, numChar = GetNumMacros()
    local function scan(idx)
        local name, _, body = GetMacroInfo(idx)
        if not name or not body then return end
        local slots = nil
        local has_non_slot_use = false
        for line in body:gmatch("[^\n]+") do
            local trimmed = line:match("^%s*(.-)%s*$") or line
            if not trimmed:match("^//") and trimmed:find("[Uu][Ss][Ee]%s") then
                local found_slot = false
                for s in line:gmatch("%]%s*(%d+)") do
                    local slot = tonumber(s)
                    if slot == 13 or slot == 14 then
                        slots = slots or {}; slots[slot] = true
                        found_slot = true
                    end
                end
                local s = line:match("[Uu][Ss][Ee]%s+(%d+)")
                if s then
                    local slot = tonumber(s)
                    if slot == 13 or slot == 14 then
                        slots = slots or {}; slots[slot] = true
                        found_slot = true
                    end
                end
                if not found_slot then has_non_slot_use = true end
            end
        end
        if slots and not has_non_slot_use then trinket_macro_slots[name] = slots end
    end
    for i = 1, numAcc do scan(i) end
    for i = 1, numChar do scan(120 + i) end
end

local function build_button_cache()
    dodo.buttonCache = dodo.buttonCache or {}
    dodo.buttonCacheByItemID = {}
    for _, arr in pairs(dodo.buttonCache) do wipe(arr) end
    local function cache_add(spellID, btn)
        local baseID   = C_Spell.GetBaseSpell(spellID) or spellID
        local baseName = C_Spell.GetSpellName(baseID)
        local rawName  = C_Spell.GetSpellName(spellID)
        if baseName then
            if not dodo.buttonCache[baseName] then dodo.buttonCache[baseName] = {} end
            dodo.buttonCache[baseName][#dodo.buttonCache[baseName] + 1] = btn
        end
        if rawName and rawName ~= baseName then
            if not dodo.buttonCache[rawName] then dodo.buttonCache[rawName] = {} end
            dodo.buttonCache[rawName][#dodo.buttonCache[rawName] + 1] = btn
        end
    end
    for btn in pairs(dodo.registeredButtons) do
        if btn.action then
            local actionType, actionID = GetActionInfo(btn.action)
            if (actionType == "spell" or actionType == "macro") and actionID then
                cache_add(actionID, btn)
            elseif actionType == "item" and actionID then
                if not dodo.buttonCacheByItemID[actionID] then dodo.buttonCacheByItemID[actionID] = {} end
                dodo.buttonCacheByItemID[actionID][#dodo.buttonCacheByItemID[actionID] + 1] = btn
            end
        end
    end
end

local function update_cdm_from_item(item)
    if not item or not item.cooldownID then return end
    if not dodoDB or dodoDB.enableActionbar == false then return end

    local cdInfo = C_CooldownViewer.GetCooldownViewerCooldownInfo(item.cooldownID)
    if not cdInfo then return end

    -- 장신구: equipSlot → 실시간으로 registeredButtons 순회 (직접 아이템 + /use 매크로 둘 다 처리)
    if cdInfo.equipSlot then
        local slotItemID = GetInventoryItemID("player", cdInfo.equipSlot)
        local targetSlot = cdInfo.equipSlot
        if enableCDMADebug then
            print(string.format("[CDM] 장신구 equipSlot=%d isActive=%s", targetSlot, tostring(item.isActive)))
        end
        for btn in pairs(dodo.registeredButtons) do
            -- 오버레이가 있는(CDM 켠 바) 버튼만 조회
            local action = btn.cdmOverlay and (btn.action or btn:GetAttribute("action"))
            if action then
                local actionType, actionID = GetActionInfo(action)
                local matches = false
                if actionType == "item" and slotItemID and actionID == slotItemID then
                    matches = true
                elseif actionType == "macro" then
                    local macroName = C_ActionBar.GetActionText(action)
                    if macroName then
                        local slots = trinket_macro_slots[macroName]
                        if slots and slots[targetSlot] then matches = true end
                    end
                end
                if matches then
                    if enableCDMADebug then
                        print(string.format("[CDM]  매칭 btn=%s", btn:GetName() or "?"))
                    end
                    set_viewer_item(btn.cdmOverlay, item.isActive and item or nil)
                    btn.cdmOverlay:Update()
                end
            end
        end
        return
    end

    if not cdInfo.spellID then return end
    local baseSpellID = C_Spell.GetBaseSpell(cdInfo.spellID)
    if enableCDMADebug then
        local debugName = C_Spell.GetSpellName(baseSpellID)
        if debugName then
            print("[dodo CDM Debug] 검지된 버프 ID: " .. tostring(baseSpellID) .. " (" .. tostring(debugName) .. ")")
        end
    end

    local cdmMap = get_cdm_map()
    local targetSpellID = (cdmMap and cdmMap[baseSpellID])
    -- CDM spellID와 실제 버프 ID가 다른 경우 (예: 집행자의 정밀함 CDM=386634, 버프=386633)
    -- linkedSpellIDs에서 매핑 탐색
    if not targetSpellID and cdInfo.linkedSpellIDs then
        for _, linkedID in ipairs(cdInfo.linkedSpellIDs) do
            local linkedBase = C_Spell.GetBaseSpell(linkedID)
            targetSpellID = cdmMap and (cdmMap[linkedBase] or cdmMap[linkedID])
            if targetSpellID then break end
        end
    end
    targetSpellID = targetSpellID or baseSpellID
    local spellName = C_Spell.GetSpellName(targetSpellID)
    if spellName then
        local buttons = dodo.buttonCache and dodo.buttonCache[spellName]
        if buttons then
            for _, btn in ipairs(buttons) do
                if btn.cdmOverlay then
                    local hasAuraData = rawget(item, "auraDataUnit") ~= nil and rawget(item, "auraInstanceID") ~= nil
                    set_viewer_item(btn.cdmOverlay, hasAuraData and item or nil)
                    btn.cdmOverlay:Update()
                end
            end
        end
    end
end

-- 아이콘형 CDM 카운트다운 텍스트 폴링 (secret 값은 SetCooldown 불가 → GetCountdownFontString 우회)
-- active_cdm_overlays만 순회 — registeredButtons 전체 순회 대비 96→실제 활성 수로 감소
local cdm_ticker = nil
local function poll_cdm_timer_overlays()
    for overlay in pairs(active_cdm_overlays) do
        local item = overlay.viewerItem
        -- CDM 추적 종료 감지: isActive false면 오버레이 즉시 정지
        if not item or not item.isActive then
            if not overlay.customCDMSpellID then
                overlay:StopCustomCDM()
            end
        else
            local text
            if item.Cooldown and item.Cooldown.GetCountdownFontString then
                -- pool reuse 시 Cooldown이 reset되면 CountdownFont도 사라지므로 매번 확인
                if not item.Cooldown:GetCountdownFontString() then
                    item.Cooldown:SetCountdownFont("NumberFontNormal")
                    local cfs0 = item.Cooldown:GetCountdownFontString()
                    if cfs0 then cfs0:SetAlpha(0) end
                end
                local cfs = item.Cooldown:GetCountdownFontString()
                text = cfs and cfs:GetText()
            elseif item.Bar and item.Bar.Duration then
                text = item.Bar.Duration:GetText()
            end
            if text and (issecretvalue(text) or text ~= "") then
                overlay.TimerCooldown:SetText(text)
                overlay.TimerCooldown:Show()
            else
                overlay.TimerCooldown:Hide()
            end
        end
    end
    -- 표시 중인 오버레이가 없으면 정지 (다시 켜질 때 start_cdm_ticker가 재시작)
    if not next(active_cdm_overlays) and cdm_ticker then
        cdm_ticker:Cancel()
        cdm_ticker = nil
    end
end

start_cdm_ticker = function()
    if not cdm_ticker then
        cdm_ticker = C_Timer.NewTicker(0.1, poll_cdm_timer_overlays)
    end
end

local function mirror_count_to_overlays(item, val)
    for overlay in pairs(item_overlays[item] or EMPTY) do
        if val ~= nil and (issecretvalue(val) or (val ~= "" and val ~= "0")) then
            overlay.Count:SetText(val)
            overlay.Count:Show()
        else
            overlay.Count:Hide()
        end
    end
end

local function mirror_cooldown_to_overlays(item, durObj, useAuraDisplayTime)
    for overlay in pairs(item_overlays[item] or EMPTY) do
        if durObj then
            overlay.Cooldown:SetCooldownFromDurationObject(durObj, useAuraDisplayTime)
            overlay.Cooldown:Show()
            customize_cooldown_text(overlay.Cooldown)
        else
            overlay.Cooldown:Hide()
        end
    end
end

local function mirror_setcooldown_to_overlays(item, start, dur, modRate)
    -- secret 값은 tainted 코드에서 SetCooldown에 전달 불가 → 타이머 표시 포기
    if issecretvalue(start) or issecretvalue(dur) then return end
    for overlay in pairs(item_overlays[item] or EMPTY) do
        if start and start > 0 and dur and dur > 0 then
            overlay.Cooldown:SetCooldown(start, dur, modRate)
            overlay.Cooldown:Show()
            customize_cooldown_text(overlay.Cooldown)
        else
            overlay.Cooldown:Hide()
        end
    end
end

local function hook_viewer_item(item)
    if not item.__AB2Hooked then
        hooksecurefunc(item, "RefreshData", function() update_cdm_from_item(item) end)

        -- 스택 카운트: CDM이 Applications FontString에 값 쓸 때 오버레이 미러
        -- (secret value도 SetText에 그대로 전달 가능)
        local appFS = (item.Applications and item.Applications.Applications)
                   or (item.Icon and item.Icon.Applications)
        if appFS then
            hooksecurefunc(appFS, "SetText", function(_, val)
                mirror_count_to_overlays(item, val)
            end)
        end

        -- 쿨다운 타이머: CDM이 자기 Cooldown 업데이트할 때 오버레이 미러
        if item.Cooldown then
            -- BuffIconItem은 SetCountdownFont 미호출 → GetCountdownFontString()=nil
            -- poll_cdm_timer_overlays에서 텍스트 읽으려면 폰트 등록 필요
            -- alpha=0으로 CDM 아이콘엔 안 보이게 함
            if not item.Cooldown:GetCountdownFontString() then
                item.Cooldown:SetCountdownFont("NumberFontNormal")
                item.Cooldown:SetCountdownAbbrevThreshold(60)
                local cfs = item.Cooldown:GetCountdownFontString()
                if cfs then cfs:SetAlpha(0) end
            end

            hooksecurefunc(item.Cooldown, "SetCooldownFromDurationObject", function(_, durObj, useAuraDisplayTime)
                mirror_cooldown_to_overlays(item, durObj, useAuraDisplayTime)
            end)
            hooksecurefunc(item.Cooldown, "SetCooldown", function(_, start, dur, modRate)
                mirror_setcooldown_to_overlays(item, start, dur, modRate)
            end)
        end

        item.__AB2Hooked = true
    end
    update_cdm_from_item(item)
end

local function update_active_items(viewer)
    if not viewer or not viewer.GetItemFrames then return end
    for _, item in ipairs(viewer:GetItemFrames()) do
        if item.isActive then update_cdm_from_item(item) end
    end
end

-- 버튼 구성이 바뀐 뒤 현재 버프를 다시 연결 (버프 아이콘이 우선이라 마지막에 처리)
local function refresh_overlay_links()
    for btn in pairs(dodo.registeredButtons) do
        if btn.cdmOverlay then set_viewer_item(btn.cdmOverlay, nil) end
    end
    update_active_items(EssentialCooldownViewer)
    update_active_items(UtilityCooldownViewer)
    update_active_items(BuffBarCooldownViewer)
    update_active_items(BuffIconCooldownViewer)
    for btn in pairs(dodo.registeredButtons) do
        local overlay = btn.cdmOverlay
        if overlay and not overlay.viewerItem and not overlay.customCDMSpellID then overlay:StopCustomCDM() end
    end
end

local is_cache_pending = false
local function do_build_special_button_cache()
    is_cache_pending = false
    if InCombatLockdown() then return end

    for _, entry in ipairs(ALL_CDM_GROUPS) do
        for i = 1, 12 do
            local btn = _G[entry.group .. i]
            if btn then
                local barName = dodo.get_bar_name_by_button(btn)
                local btnAction = btn.action or btn:GetAttribute("action")
                if btnAction and barName and is_bar_cdm_enabled(barName) then
                    if not btn.cdmOverlay then
                        btn.cdmOverlay = CreateFrame("Frame", nil, btn, "CDMOverlayTemplate")
                    end
                    btn.cdmOverlay:ClearAllPoints()
                    btn.cdmOverlay:SetAllPoints(btn)
                elseif btn.cdmOverlay then
                    btn.cdmOverlay:Hide()
                end
            end
        end
    end
    scan_trinket_macros()
    build_button_cache()
    refresh_overlay_links()
end

local function build_special_button_cache()
    if InCombatLockdown() or is_cache_pending then return end
    is_cache_pending = true
    C_Timer.After(0.1, do_build_special_button_cache)
end
dodo.BuildSpecialButtonCache = build_special_button_cache

local function init_custom_cdm_spells()
    for key, itemConfig in pairs(CustomCDMConfigs) do
        custom_cdmspell_map[key] = key
        if itemConfig.matchIDs then
            for _, tID in ipairs(itemConfig.matchIDs) do
                if C_Item.GetItemInfoInstant(tID) then
                    local item = Item:CreateFromItemID(tID)
                    if item and not item:IsItemEmpty() then
                        item:ContinueOnItemLoad(function()
                            local _, spellID = C_Item.GetItemSpell(tID)
                            if spellID then
                                custom_cdmspell_map[spellID] = key
                            end
                        end)
                    end
                else
                    custom_cdmspell_map[tID] = key
                end
            end
        end

        if type(key) == "number" and not itemConfig.matchIDs and C_Item.GetItemInfoInstant(key) then
            local item = Item:CreateFromItemID(key)
            if item and not item:IsItemEmpty() then
                item:ContinueOnItemLoad(function()
                    local _, spellID = C_Item.GetItemSpell(key)
                    if spellID then
                        custom_cdmspell_map[spellID] = key
                    end
                end)
            end
        end
    end
end

local _matched_buf = {}
local function get_matching_buttons(targetSpellID, configKey)
    wipe(_matched_buf)
    local itemConfig = CustomCDMConfigs[configKey]
    for btn in pairs(dodo.registeredButtons) do
        if btn.action then
            local actionType, id = GetActionInfo(btn.action)
            if actionType == "spell" then
                local baseSpellID = C_Spell.GetBaseSpell(id)
                local isMatch = false
                if itemConfig and itemConfig.matchIDs then
                    for _, tID in ipairs(itemConfig.matchIDs) do
                        if baseSpellID == tID or id == tID then isMatch = true; break end
                    end
                end
                if isMatch or baseSpellID == targetSpellID or id == targetSpellID or id == configKey or baseSpellID == configKey then
                    _matched_buf[#_matched_buf + 1] = btn
                end
            elseif actionType == "item" then
                local isMatch = false
                if itemConfig and itemConfig.matchIDs then
                    for _, tID in ipairs(itemConfig.matchIDs) do
                        if id == tID then isMatch = true; break end
                    end
                end
                if isMatch or id == configKey then
                    _matched_buf[#_matched_buf + 1] = btn
                else
                    local _, btnSpellID = C_Item.GetItemSpell(id)
                    if btnSpellID and btnSpellID == targetSpellID then
                        _matched_buf[#_matched_buf + 1] = btn
                    end
                end
            end
        end
    end
    return _matched_buf
end

dodo.ActionbarOnSpellcastSucceeded = function(unitTarget, castGUID, spellID)
    local matchedItemID = custom_cdmspell_map[spellID]
    if matchedItemID then
        local itemConfig = CustomCDMConfigs[matchedItemID]
        local duration = itemConfig and itemConfig.duration or 30
        local refreshType = itemConfig and itemConfig.type or 1

        local now = GetTime()
        local activeAura = custom_cdmauras[spellID]

        if activeAura then
            local remaining = activeAura.duration - (now - activeAura.startTime)
            if remaining > 0 then
                if refreshType == 2 then -- Add
                    activeAura.duration = remaining + duration
                    activeAura.startTime = now
                elseif refreshType == 3 then -- Reset
                    activeAura.duration = duration
                    activeAura.startTime = now
                end
            else
                custom_cdmauras[spellID] = { startTime = now, duration = duration }
            end
        else
            custom_cdmauras[spellID] = { startTime = now, duration = duration }
        end

        local updatedAura = custom_cdmauras[spellID]

        local buttons = get_matching_buttons(spellID, matchedItemID)
        for _, btn in ipairs(buttons) do
            if btn.cdmOverlay then
                btn.cdmOverlay:StartCustomCDM(spellID, updatedAura.duration, updatedAura.startTime)
            end
        end
    end
end

dodo.ActionbarInitCDM = function()
    local cdmHook = function(_, item) hook_viewer_item(item) end
    hooksecurefunc(BuffBarCooldownViewer,   "OnAcquireItemFrame", cdmHook)
    hooksecurefunc(BuffIconCooldownViewer,  "OnAcquireItemFrame", cdmHook)
    hooksecurefunc(EssentialCooldownViewer, "OnAcquireItemFrame", cdmHook)
    hooksecurefunc(UtilityCooldownViewer,   "OnAcquireItemFrame", cdmHook)

    init_custom_cdm_spells()

    local function on_login_delay()
        build_special_button_cache()
        for _, item in ipairs(BuffBarCooldownViewer:GetItemFrames())   do hook_viewer_item(item) end
        for _, item in ipairs(BuffIconCooldownViewer:GetItemFrames())  do hook_viewer_item(item) end
        for _, item in ipairs(EssentialCooldownViewer:GetItemFrames()) do hook_viewer_item(item) end
        for _, item in ipairs(UtilityCooldownViewer:GetItemFrames())   do hook_viewer_item(item) end
    end
    C_Timer.After(0.5, on_login_delay)
end

dodo.ActionbarApplyCDM = function()
    for btn in pairs(dodo.registeredButtons) do
        if btn.cdmOverlay then btn.cdmOverlay:Update() end
    end
end

-- ==============================
-- CDM 매핑 공개 API (CDMOptions에서 사용)
-- ==============================
dodo.setCDMMapping = function(buffSpellID, actionBarSpellID)
    local cdmMap = get_cdm_map()
    if not cdmMap then return end
    cdmMap[buffSpellID] = actionBarSpellID
end

dodo.removeCDMMapping = function(buffSpellID)
    local cdmMap = get_cdm_map()
    if cdmMap then cdmMap[buffSpellID] = nil end
end

dodo.getCDMMappingForSkill = function(actionBarSpellID)
    local result = {}
    local cdmMap = get_cdm_map()
    if not cdmMap then return result end
    for buffID, skillID in pairs(cdmMap) do
        if skillID == actionBarSpellID then
            result[#result + 1] = buffID
        end
    end
    return result
end

-- ==============================
-- 특성 변경 시 새 스펙 기본값 lazy-init + 버튼 캐시 갱신
-- ==============================
local spec_change_frame = CreateFrame("Frame")
spec_change_frame:RegisterEvent("ACTIVE_PLAYER_SPECIALIZATION_CHANGED")
spec_change_frame:SetScript("OnEvent", function()
    if InCombatLockdown() then return end
    get_cdm_map()
    build_special_button_cache()
end)

-- ==============================
-- 설정 등록
-- ==============================
if dodo.RegisterEditModeSystemSetting then
    for idx, barName in pairs(BAR_INDEX_MAP) do
        local sysID = string.format("%d_%d", Enum.EditModeSystem.ActionBar, idx)
        local dbKey = CDM_DB_KEYS[barName]
        dodo.RegisterEditModeSystemSetting(sysID, {
            {
                name = "오버레이: 강화효과",
                get = function()
                    if not dodoDB then return CDM_DEFAULTS[barName] or false end
                    local val = dodoDB[dbKey]
                    return val == nil and (CDM_DEFAULTS[barName] or false) or val
                end,
                set = function(checked)
                    if dodoDB then dodoDB[dbKey] = checked end
                    dodo.BuildSpecialButtonCache()
                    dodo.ActionbarApplyCDM()
                end,
                disabled = function() return dodoDB and dodoDB.enableActionbar == false end
            }
        })
    end
end

if enableCDMADebug then
    -- ==============================
    -- 디버그용 슬래시 명령어 등록 (enableCDMADebug = true 로 수정해야 작동)
    -- ==============================
    SLASH_DODOCDM1 = "/dodocdm"
    SlashCmdList["DODOCDM"] = function(arg)
        if arg == "overlay" then
            -- 오버레이 상태 덤프
            print("=== CDM Overlay Dump ===")
            local activeN = 0
            for _ in pairs(active_cdm_overlays) do activeN = activeN + 1 end
            print("active_cdm_overlays:", activeN)
            for overlay in pairs(active_cdm_overlays) do
                local p = overlay:GetParent()
                local item = overlay.viewerItem
                print(string.format("  shown=%s strata=%s level=%d | btn=%s",
                    tostring(overlay:IsShown()), overlay:GetFrameStrata(), overlay:GetFrameLevel(),
                    p and p:GetName() or "?"))
                if p and p.cooldown then
                    print(string.format("    parent.cooldown strata=%s level=%d",
                        p.cooldown:GetFrameStrata(), p.cooldown:GetFrameLevel()))
                end
                if item then
                    print(string.format("    viewerItem isActive=%s cooldownID=%s",
                        tostring(item.isActive), tostring(item.cooldownID)))
                else
                    print("    viewerItem=nil  customSpell=" .. tostring(overlay.customCDMSpellID))
                end
            end
            -- registeredButtons에서 IsShown인 cdmOverlay
            local shownN = 0
            for btn in pairs(dodo.registeredButtons) do
                if btn.cdmOverlay and btn.cdmOverlay:IsShown() then
                    shownN = shownN + 1
                    local item = btn.cdmOverlay.viewerItem
                    print(string.format("  [SHOWN not in active] btn=%s viewerItem=%s isActive=%s",
                        btn:GetName() or "?",
                        tostring(item ~= nil), tostring(item and item.isActive)))
                end
            end
            print("shown overlays:", shownN)
            print("=== End ===")
        else
            print("[dodo CDM] 단축바 실시간 감지 디버그 시작")
            local groups = {
                "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
                "MultiBarRightButton", "MultiBarLeftButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button",
                "StanceButton"
            }
            local count = 0
            for _, group in ipairs(groups) do
                for i = 1, 12 do
                    local btn = _G[group .. i]
                    if btn and btn.action then
                        local actionType, actionSpellID = GetActionInfo(btn.action)
                        if actionSpellID then
                            local baseSpellID = C_Spell.GetBaseSpell(actionSpellID) or actionSpellID
                            local spellName = C_Spell.GetSpellName(baseSpellID)
                            if spellName then
                                print(string.format("[%s%d] 타입: %s | 원래 ID: %s | Base ID: %s | 이름: %s",
                                    group, i, tostring(actionType), tostring(actionSpellID), tostring(baseSpellID), tostring(spellName)))
                                count = count + 1
                            end
                        end
                    end
                end
            end
            print("[dodo CDM] 단축바 실시간 감지 디버그 완료 (총 " .. count .. "개 감지)")
        end
    end
end
