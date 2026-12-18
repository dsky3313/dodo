-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

-- ==============================
-- 캐싱
-- ==============================
local C_AuctionHouse = C_AuctionHouse
local C_Item = C_Item
local EventUtil = EventUtil
local ipairs = ipairs

local ICON_SIZE = 34
local ICON_GAP = 2
local LABEL_H = 14
local ROW_GAP = 4
local HEADER_H = 18
local PAD = 10
local TOP_H = 30
local MAX_ICONS = 6
local COL_GAP = 12
local MAX_COL = 2
local MAX_ROW = 2
local SECTION_W = MAX_ICONS * (ICON_SIZE + ICON_GAP)
local DB_KEY = "enableAuctionQuickSearch"

-- { 아이템ID, 아이콘 위 짧은 라벨(없으면 nil) }
---@type table[]
local Sections = {
    { title = "마법부여", row = 1, col = 1, rows = {
        { label = INVTYPE_HEAD,     items = { { 244007, "광피" }, { 243951, "생흡" }, { 243981, "이속" } } },
        { label = INVTYPE_SHOULDER, items = { { 243991, "광피" }, { 244021, "생흡" }, { 243963, "이속" } } },
        { label = INVTYPE_CHEST,    items = { { 243977 } } },
        { label = INVTYPE_LEGS,     items = { { 240155 }, { 240133 }, { 244643 }, { 244641 } } },
    } },
    { title = "", row = 1, col = 2, rows = {
        { label = INVTYPE_FEET,     items = { { 243953, "광피" }, { 243983, "생흡" }, { 244009, "이속" } } },
        { label = INVTYPE_FINGER,   items = { { 243957, "치명" }, { 243987, "치명" }, { 243959, "특화" }, { 244017, "유연" }, { 244015, "가속" } } },
        { label = "무기",            items = { { 243971, "치명" }, { 244031, "특화" }, { 244001, "유연" }, { 243973, "가속" }, { 244029, "주능" } } },
    } },
    { title = "보석", row = 2, col = 1, rows = {
        { label = STAT_CRITICAL_STRIKE, items = { { 240904 }, { 240906, "가속" }, { 240908, "특화" }, { 240910, "유연" } } },
        { label = STAT_HASTE,           items = { { 240888 }, { 240890, "치명" }, { 240892, "특화" }, { 240894, "유연" } } },
        { label = STAT_MASTERY,         items = { { 240896 }, { 240898, "치명" }, { 240900, "가속" }, { 240902, "유연" } } },
        { label = STAT_VERSATILITY,     items = { { 240912 }, { 240914, "치명" }, { 240916, "가속" }, { 240918, "특화" } } },
        { label = "주능",                items = { { 240983 }, { 240971, "방어" }, { 240969, "마나" }, { 240967, "치명" } } },
    } },
    { title = "소모품", row = 2, col = 2, rows = {
        { label = "기름", items = { { 243734 }, { 243738 }, { 237371 }, { 237369 } } },
        { label = "영약", items = { { 241326, "치명" }, { 241322, "특화" }, { 241320, "유연" }, { 241324, "가속" } } },
        { label = "물약", items = { { 241304 }, { 241300 }, { 241294 }, { 241308 }, { 241288 }, { 241302 } } },
        { label = "음식", items = { { 242283, "치명" }, { 242281, "특화" }, { 242284, "유연" }, { 242286, "가속" }, { 242274, "보조" }, { 242275, "주능" } } },
        { label = "잔치", items = { { 242272, "보조" }, { 255845, "주능" }, { 255846, "주능" } } },
    } },
}

-- 재사용 쿼리 (클릭마다 테이블 생성 방지)
local browse_query = {
    searchString = "",
    sorts = {
        { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false },
        { sortOrder = Enum.AuctionHouseSortOrder.Name, reverseSort = false },
    },
    filters = {
        Enum.AuctionHouseFilter.PoorQuality,
        Enum.AuctionHouseFilter.CommonQuality,
        Enum.AuctionHouseFilter.UncommonQuality,
        Enum.AuctionHouseFilter.RareQuality,
        Enum.AuctionHouseFilter.EpicQuality,
    },
}

local panel
local icon_seq = 0

-- ==============================
-- 동작
-- ==============================
local function on_icon_click(self, _, down)
    if down then return end
    local name = C_Item.GetItemNameByID(self.itemID)
    if not name then
        C_Item.RequestLoadItemDataByID(self.itemID)
        return
    end
    browse_query.searchString = name
    C_AuctionHouse.SendBrowseQuery(browse_query)
end

-- ==============================
-- 디스플레이
-- ==============================
local function create_icon(parent, item, x, y)
    icon_seq = icon_seq + 1
    -- isAction=true는 Button 프레임을 얻기 위함 (클릭 속성은 ApplyConfig에서 isAction=false라 미설정)
    local btn = dodo.LibIcon:Create("dodoAuctionQuickIcon" .. icon_seq, parent, { isAction = true, iconsize = { ICON_SIZE, ICON_SIZE } })
    btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    btn.itemID = item[1]
    btn:ApplyConfig({
        type = "item",
        id = item[1],
        label = item[2] or "",
        fontsize = 9,
        outline = true,
        fontposition = { "BOTTOM", "self", "BOTTOM", 0, 1 },
        framestrata = "HIGH",
    })
    btn:HookScript("OnClick", on_icon_click)
end

-- 섹션 하나를 (x, y)에 배치하고 섹션 아래 y 반환
local function build_section(section, x, y)
    local header = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    header:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
    header:SetText(section.title)
    y = y - HEADER_H

    for _, row in ipairs(section.rows) do
        local label = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
        label:SetText(row.label)
        y = y - LABEL_H

        for i, item in ipairs(row.items) do
            create_icon(panel, item, x + (i - 1) * (ICON_SIZE + ICON_GAP), y)
        end
        y = y - ICON_SIZE - ROW_GAP
    end
    return y - ROW_GAP
end

local function build_panel()
    panel = dodo.UI:CreatePortraitPanel(nil, "빠른 검색", true)
    panel:SetParent(AuctionHouseFrame)
    panel:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 2, 0)

    local y = -TOP_H
    for r = 1, MAX_ROW do
        local row_bottom = y
        for _, section in ipairs(Sections) do
            if section.row == r then
                local x = PAD + (section.col - 1) * (SECTION_W + COL_GAP)
                local bottom = build_section(section, x, y)
                if bottom < row_bottom then row_bottom = bottom end
            end
        end
        y = row_bottom
    end

    panel:SetSize(PAD * 2 + MAX_COL * SECTION_W + (MAX_COL - 1) * COL_GAP, -y + PAD)
    panel:SetFrameStrata(AuctionHouseFrame:GetFrameStrata())
end

local function update_visual()
    local on = dodo.QOLIsEnabled(DB_KEY)
    if panel then
        panel:SetShown(on)
    elseif on and AuctionHouseFrame then
        build_panel()
    end
end
dodo.AuctionQuickSearchUpdateVisual = update_visual

EventUtil.ContinueOnAddOnLoaded("Blizzard_AuctionHouseUI", update_visual)
