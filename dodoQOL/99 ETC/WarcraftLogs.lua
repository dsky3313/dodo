-- ==============================
-- Inspired
-- ==============================
-- WarcraftLogsFinder

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo

-- ==============================
-- 캐싱
-- ==============================
local GetCurrentRegion = GetCurrentRegion
local GetRealmName     = GetRealmName
local Menu             = Menu
local StaticPopup_Show = StaticPopup_Show
local UnitName         = UnitName
local UnitIsPlayer     = UnitIsPlayer
local issecretvalue    = issecretvalue or function() return false end
local string_format    = string.format

-- 시즌/티어 바뀌면 갱신 (warcraftlogs.com 캐릭터 랭킹 페이지 zone 드롭다운 → URL의 zone= 값)
local RAID_ZONE_ID = 53
local MPLUS_ZONE_ID = 55

local REGIONS = { [1] = "us", [2] = "kr", [3] = "eu", [4] = "tw", [5] = "cn" }

-- ==============================
-- 팝업
-- ==============================
StaticPopupDialogs["DODO_WARCRAFTLOGS_URL"] = {
    text         = "%s",
    button1      = CLOSE,
    hasEditBox   = true,
    editBoxWidth = 350,
    OnShow = function(self, url)
        self.EditBox:SetText(url)
        self.EditBox:HighlightText()
        self.EditBox:SetFocus()
    end,
    EditBoxOnEnterPressed  = function(self) self:GetParent():Hide() end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    timeout      = 0,
    whileDead    = true,
    hideOnEscape = true,
}

-- ==============================
-- URL 생성
-- ==============================
-- is_norm: UnitName 서버명(공백/' 제거됨)이면 true, GetRealmName 원본 표기면 false
local function realm_to_slug(realm, is_norm)
    if is_norm then
        return (realm:gsub("(%l)(%u)", "%1-%2"):lower()) -- Kel'Thuzad 류는 구분 불가
    end
    return (realm:gsub("'", ""):gsub("%s+", "-"):lower())
end

local function build_url(name, realm, is_norm, zone)
    return string_format("https://www.warcraftlogs.com/character/%s/%s/%s?zone=%d",
        REGIONS[GetCurrentRegion()] or "kr",
        realm_to_slug(realm, is_norm), name, zone)
end

local function show_url(title, name, realm, is_norm, zone)
    StaticPopup_Show("DODO_WARCRAFTLOGS_URL", title .. " (Ctrl+C 로 복사)", nil,
        build_url(name, realm, is_norm, zone))
end

-- ==============================
-- 우클릭 메뉴 훅
-- ==============================
local function unit_menu_handler(root, contextData)
    local unit = contextData.unit
    local name, server = UnitName(unit)
    if not name or issecretvalue(name) then return end
    local is_norm = server and server ~= ""
    local realm   = is_norm and server or GetRealmName()

    root:CreateButton("로그 검색 (쐐기)", function()
        show_url("쐐기 로그 URL", name, realm, is_norm, MPLUS_ZONE_ID)
    end)
    root:CreateButton("로그 검색 (레이드)", function()
        show_url("레이드 로그 URL", name, realm, is_norm, RAID_ZONE_ID)
    end)
end
dodo.UI:RegisterUnitMenu(unit_menu_handler)

