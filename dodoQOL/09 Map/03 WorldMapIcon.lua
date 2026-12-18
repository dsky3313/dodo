-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

local PinConfig = {
    size       = 20,
    scaleStart = 1.0,
    scaleEnd   = 1.2,
}

local PinIcon = {
    auction   = { atlas = "Auctioneer",                         name = "경매장" },
    bank      = { atlas = "Banker",                             name = "은행" },
    crafting  = { atlas = "Professions-Crafting-Orders-Icon",   name = "주문제작" },
    delve     = { atlas = "poi-islands-table",                  name = "구렁본부" },
    dummy     = { atlas = "Tormentors-Event",                   name = "허수아비", scale = 1.4 },
    flight    = { atlas = "FlightMaster",                       name = "비행조련사" },
    inn       = { atlas = "Innkeeper",                          name = "여관" },
    portal_a  = { atlas = "TaxiNode_Continent_Alliance",        name = "차원문", scale = 1.4 },
    portal_at = { atlas = "TaxiNode_Continent_Alliance_Timed",  name = "차원문", scale = 1.4 },
    portal_h  = { atlas = "TaxiNode_Continent_Horde",           name = "차원문", scale = 1.4 },
    portal_ht = { atlas = "TaxiNode_Continent_Horde_Timed",     name = "차원문", scale = 1.4 },
    portal_n  = { atlas = "TaxiNode_Continent_Neutral",         name = "차원문", scale = 1.4 },
    portal_nt = { atlas = "TaxiNode_Continent_Neutral_Timed",   name = "차원문", scale = 1.4 },
    tier      = { atlas = "CreationCatalyst-32x32",             name = "티어변환" },
    upgrade   = { atlas = "UpgradeItem-32x32",                  name = "아이템 강화" },
}

local PinDefs = {
    [84] = { -- 스톰윈드
        { x=0.6208, y=0.7622, icon=PinIcon.bank },
        { x=0.7928, y=0.6380, icon=PinIcon.dummy },
        { x=0.6116, y=0.7453, icon=PinIcon.inn },
        { x=0.7474, y=0.1749, icon=PinIcon.portal_a, name="대격변 차원문", desc="바쉬르, 심원의 영지, 울둠, 톨 바라드, 하이잘, 황혼의고원" },
    },
    [424] = { -- 판다리아
        { x=0.6787, y=0.6759, icon=PinIcon.portal_a, name="스톰윈드 차원문" },
    },
    [539] = { -- 어둠달 골짜기
        { x=0.3287, y=0.1554, icon=PinIcon.portal_a, name="아쉬란 차원문" },
    },
    [572] = { -- 드레노어
        { x=0.7163, y=0.4921, icon=PinIcon.portal_a, name="스톰윈드 차원문" },
        { x=0.5356, y=0.6087, icon=PinIcon.portal_a, name="아쉬란 차원문" },
    },
    [582] = { -- 주둔지 (얼라)
        { x=0.7019, y=0.2748, icon=PinIcon.portal_a, name="아쉬란 차원문" },
    },
    [588] = { -- 아쉬란
        { x=0.4387, y=0.8850, icon=PinIcon.portal_a, name="스톰윈드 차원문" },
    },
    [622] = { -- 폭풍방패
        { x=0.6077, y=0.3782, icon=PinIcon.portal_a, name="스톰윈드 차원문" },
        { x=0.5292, y=0.4677, icon=PinIcon.bank },
        { x=0.3054, y=0.4841, icon=PinIcon.flight },
    },
    [627] = { -- 달라란 (부서진 섬)
        { x=0.3957, y=0.6317, icon=PinIcon.portal_a, name="스톰윈드 차원문" },
        { x=0.5541, y=0.2404, icon=PinIcon.portal_h, name="오그리마 차원문" },
    },
    [876] = { -- 쿨 티라스
        { x=0.6141, y=0.4986, icon=PinIcon.portal_a, name="보랄러스 차원문의 방", desc="스톰윈드, 아이언포지, 엑소다르" },
    },
    [895] = { -- 티라가드 해협
        { x=0.7436, y=0.2412, icon=PinIcon.portal_a, name="보랄러스 차원문의 방", desc="스톰윈드, 아이언포지, 엑소다르" },
    },
    [1161] = { -- 보랄러스
        { x=0.7032, y=0.1796, icon=PinIcon.portal_a, name="보랄러스 차원문의 방", desc="스톰윈드, 아이언포지, 엑소다르" },
    },
    [1543] = { -- 나락
        { x=0.4246, y=0.4212, icon=PinIcon.portal_n, name="오리보스 차원문" },
        { x=0.4816, y=0.3950, icon=PinIcon.portal_n, name="토르가스트 차원문" },
    },
    [1670] = { -- 오리보스
        { x=0.6048, y=0.2969, icon=PinIcon.bank },
        { x=0.6413, y=0.5039, icon=PinIcon.inn },
        { x=0.2087, y=0.4568, icon=PinIcon.portal_a, name="스톰윈드 차원문" },
        { x=0.2082, y=0.5483, icon=PinIcon.portal_h, name="오그리마 차원문" },
    },
    [1970] = { -- 제레스 모르티스
        { x=0.3399, y=0.6837, icon=PinIcon.portal_n, name="오리보스 차원문" },
        { x=0.4745, y=0.8762, icon=PinIcon.tier },
    },
    [2025] = { -- 탈드라서스
        { x=0.5981, y=0.5371, icon=PinIcon.tier },
    },
    [2112] = { -- 발드라켄
        { x=0.4501, y=0.5858, icon=PinIcon.auction },
        { x=0.5518, y=0.5748, icon=PinIcon.bank },
        { x=0.3489, y=0.6158, icon=PinIcon.crafting },
        { x=0.4059, y=0.4515, icon=PinIcon.dummy },
        { x=0.4841, y=0.4977, icon=PinIcon.inn },
        { x=0.5542, y=0.4584, icon=PinIcon.portal_n, name="발드라켄 차원문의 방", desc="스톰윈드, 오그리마" },
        { x=0.4573, y=0.5605, icon=PinIcon.upgrade },
    },
    [2339] = { -- 도르노갈
        { x=0.5584, y=0.4859, icon=PinIcon.auction },
        { x=0.5219, y=0.4588, icon=PinIcon.bank },
        { x=0.5805, y=0.5644, icon=PinIcon.crafting },
        { x=0.4761, y=0.4444, icon=PinIcon.delve },
        { x=0.6010, y=0.7644, icon=PinIcon.dummy },
        { x=0.4537, y=0.4743, icon=PinIcon.inn },
        { x=0.5001, y=0.5418, icon=PinIcon.tier },
        { x=0.5132, y=0.4211, icon=PinIcon.upgrade },
    },
    [2393] = { -- 실버문 (한밤)
        { x=0.5031, y=0.7489, icon=PinIcon.auction },
        { x=0.4511, y=0.5558, icon=PinIcon.crafting },
        { x=0.5219, y=0.7776, icon=PinIcon.delve },
        { x=0.3621, y=0.8469, icon=PinIcon.dummy },
        { x=0.5537, y=0.7040, icon=PinIcon.inn },
        { x=0.4038, y=0.6496, icon=PinIcon.tier },
        { x=0.4834, y=0.6175, icon=PinIcon.upgrade },
    },
}

-- ==============================
-- 캐싱
-- ==============================
local C_Map         = C_Map
local C_SuperTrack  = C_SuperTrack
local C_Timer       = C_Timer
local CreateFrame   = CreateFrame
local GameTooltip   = GameTooltip
local ipairs        = ipairs
local Lerp          = Lerp
local pairs         = pairs
local Saturate      = Saturate
local UiMapPoint    = UiMapPoint
local WorldMapFrame = WorldMapFrame

-- ==============================
-- 상태 관리
-- ==============================
local init_frame  = CreateFrame("Frame")
local scale_frame = CreateFrame("Frame")  -- 단일 공유 OnUpdate 프레임
local pins = {}
local last_canvas_scale = 0
local last_zoom_pct     = 0

-- ==============================
-- 기능 1: 핀 크기 스케일 보정 (공유 OnUpdate)
-- ==============================
-- 핀별 OnUpdate 대신 단일 scale_frame에서 일괄 처리.
-- WorldMap이 닫혀 있으면 scale_frame도 Hide → 전투 중 비용 0.
-- last_canvas_scale / last_zoom_pct 비교로 실제 변경 시에만 SetSize 호출.
local function update_pin_sizes()
    local canvas = WorldMapFrame:GetCanvas()
    if not canvas then return end
    local canvasScale = canvas:GetScale()
    if canvasScale <= 0 then return end
    local zoomPercent = WorldMapFrame:GetCanvasZoomPercent()
    if canvasScale == last_canvas_scale and zoomPercent == last_zoom_pct then return end
    last_canvas_scale = canvasScale
    last_zoom_pct     = zoomPercent
    local size = (PinConfig.size / canvasScale) * Lerp(PinConfig.scaleStart, PinConfig.scaleEnd, Saturate(zoomPercent))
    for _, mapPins in pairs(pins) do
        for _, pin in ipairs(mapPins) do
            if pin:IsShown() then
                local s = size * (pin.pinScale or 1)
                pin:SetSize(s, s)
            end
        end
    end
end

scale_frame:SetScript("OnUpdate", update_pin_sizes)
scale_frame:Hide()

-- ==============================
-- 기능 2: 핀 마우스 호버 툴팁
-- ==============================
local function pin_on_enter(self)
    WorldMapFrame:TriggerEvent("SetAreaLabel", MAP_AREA_LABEL_TYPE.POI, self.pinName)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip_SetTitle(GameTooltip, self.pinName)
    if self.pinDesc then
        GameTooltip_AddNormalLine(GameTooltip, self.pinDesc, true)
    end
    GameTooltip:Show()
end

local function pin_on_leave()
    WorldMapFrame:TriggerEvent("ClearAreaLabel", MAP_AREA_LABEL_TYPE.POI)
    GameTooltip:Hide()
end

-- ==============================
-- 기능 3: 핀 클릭 → 웨이포인트 설정
-- ==============================
local function pin_on_click(self, button)
    if button ~= "LeftButton" then return end
    local uiMapPoint = UiMapPoint.CreateFromCoordinates(self.pinMapID, self.pinX, self.pinY)
    C_Map.SetUserWaypoint(uiMapPoint)
    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
end

-- ==============================
-- 기능 4: 핀 위치 및 표시 업데이트
-- ==============================
local function update_pins()
    last_canvas_scale = 0 -- 새로 표시한 핀의 크기를 다시 계산
    local is_enabled = (dodoDB and dodo.QOLIsEnabled("enableWorldMapIcon"))
    local map_id     = WorldMapFrame:GetMapID()
    local visible    = WorldMapFrame:IsVisible()
    local canvas     = WorldMapFrame:GetCanvas()

    for mapID, mapPins in pairs(pins) do
        for j, pin in ipairs(mapPins) do
            if is_enabled and map_id == mapID and visible then
                local cw, ch = canvas:GetSize()
                if cw > 0 and ch > 0 then
                    local def = PinDefs[mapID][j]
                    pin:ClearAllPoints()
                    pin:SetPoint("CENTER", canvas, "TOPLEFT", def.x * cw, -def.y * ch)
                    pin:Show()
                else
                    C_Timer.After(0.05, update_pins)
                end
            else
                pin:Hide()
            end
        end
    end
end

-- ==============================
-- 기능 5: UI 프레임 생성
-- ==============================
local function create_pins()
    local canvas = WorldMapFrame:GetCanvas()
    if not canvas then return end

    for mapID, defs in pairs(PinDefs) do
        pins[mapID] = pins[mapID] or {}
        for j, def in ipairs(defs) do
            if not pins[mapID][j] then
                local pin = CreateFrame("Button", "dodoWorldMapPin"..mapID.."_"..j, canvas)
                pin:SetSize(PinConfig.size, PinConfig.size)
                pin:SetFrameLevel(2200)
                pin.pinName  = def.name or def.icon.name
                pin.pinDesc  = def.desc
                pin.pinScale = def.icon.scale or 1
                pin.pinMapID = mapID
                pin.pinX     = def.x
                pin.pinY     = def.y

                pin.texture = pin:CreateTexture(nil, "ARTWORK")
                pin.texture:SetAllPoints(pin)
                pin.texture:SetAtlas(def.icon.atlas)

                pin:SetScript("OnEnter", pin_on_enter)
                pin:SetScript("OnLeave", pin_on_leave)
                pin:SetScript("OnClick", pin_on_click)

                pin:Hide()
                pins[mapID][j] = pin
            end
        end
    end
end

local function update_visual()
    local is_enabled = (dodoDB and dodo.QOLIsEnabled("enableWorldMapIcon"))
    if is_enabled then
        create_pins()
        update_pins()
    else
        for _, mapPins in pairs(pins) do
            for _, pin in ipairs(mapPins) do
                pin:Hide()
            end
        end
    end
end

local function initialize()
    if dodoDB and dodoDB.enableWorldMapIcon == nil then
        dodoDB.enableWorldMapIcon = true
    end
    update_visual()
end

-- ==============================
-- 이벤트 핸들러
-- ==============================
local function on_event(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == "dodoQOL" then
        dodoDB = dodoDB or {}
    elseif event == "PLAYER_LOGIN" then
        initialize()

        WorldMapFrame:HookScript("OnShow", function()
            last_canvas_scale = 0  -- 강제 갱신 트리거
            last_zoom_pct     = 0
            scale_frame:Show()
            update_pins()
        end)
        WorldMapFrame:HookScript("OnHide", function()
            scale_frame:Hide()
        end)
        hooksecurefunc(WorldMapFrame, "OnMapChanged", update_pins)

        self:UnregisterEvent("PLAYER_LOGIN")
    end
end

init_frame:RegisterEvent("ADDON_LOADED")
init_frame:RegisterEvent("PLAYER_LOGIN")
init_frame:SetScript("OnEvent", on_event)

dodo.WorldMapIconUpdateVisual = update_visual
