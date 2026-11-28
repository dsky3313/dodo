-- ==============================
-- Inspired
-- ==============================
-- [슬라임] 포탈방 (https://wago.io/ZE3eglPV0)

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

local Config = {
    width        = 966,
    height       = 579,
    interval     = 0.2, -- 거리 확인 주기(초)
    interactDist = 3,   -- CheckInteractDistance 결투 거리 (약 10m)
}

local COLORS = dodo.Colors.QoL.PortalRoom
local WHITE  = dodo.Colors.Primary.White

local CIRCLE_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local NPC_ICON    = "Interface\\PVPFrame\\Icons\\PVP-Banner-Emblem-38"
local PLAYER_ICON = "newplayerchat-chaticon-newcomer"
local ENTRY_ICON  = "UI-HUD-Minimap-Arrow-Corpse"

-- 글자 위치: 아이콘 기준 바깥 방향 → { 글자 기준점, 아이콘 기준점 }
local TextAnchors = {
    TOP    = { "BOTTOM", "TOP" },
    BOTTOM = { "TOP", "BOTTOM" },
    LEFT   = { "RIGHT", "LEFT" },
    RIGHT  = { "LEFT", "RIGHT" },
}

-- ==============================
-- 지도 데이터
-- ==============================
-- floors : { id, 모양, 너비, 높이, x, y } (지도 중앙 기준)
-- 아이콘 : { x, y, label, side(글자 방향), rel(기준 도형), point(도형의 기준점) }
local Maps = {
    -- 오그리마
    [85] = {
        faction    = "Horde",
        title      = "오그리마 차원문의 방",
        portalIcon = "MagePortalHorde",
        npcs       = { [149279] = "ground", [199288] = "basement" }, -- 값: 현재 위치 층
        floors = {
            { id = "path1",    shape = "square", w = 630, h = 60,  x = -92.5, y = -165 },
            { id = "entry",    shape = "square", w = 60,  h = 180, x = 220,   y = -180 },
            { id = "path3",    shape = "square", w = 120, h = 60,  x = -320,  y = 75 },
            { id = "path2",    shape = "square", w = 60,  h = 300, x = -376,  y = -45 },
            { id = "ground",   shape = "circle", w = 350, h = 350, x = 220,   y = 75 },
            { id = "basement", shape = "circle", w = 240, h = 240, x = -160,  y = 75 },
        },
        entrance = { x = 220, y = -220 },
        npcMarks = {
            { x = 0,    y = 20, rel = "ground",   label = "스토키 원더원드" },
            { x = -200, y = 30, rel = "basement", label = "높은산 마법사" },
        },
        playerMarks = {
            ground   = { x = 0,    y = -10, rel = "ground" },
            basement = { x = -200, y = 0,   rel = "basement" },
        },
        portals = {
            { x = 50, y = 70, rel = "basement", size = 24, fontSize = 6, side = "BOTTOM", label = "스랄마 마법사 : 어둠의 문" },
        },
        -- 원형 배치: 시작 각도부터 반시계 방향의 반대(각도 감소)로 stepAngle 간격
        rings = {
            { rel = "ground", radius = 160, start = 225, step = 45, side = "BOTTOM", labels = {
                "불타는 성전 : 실버문", "용군단 : 발드라켄", "어둠땅 : 오리보스", "군단 : 아즈스나",
                "격전의 아제로스 : 줄다자르", "판다리아의 안개 : 비취 숲", "리치왕의 분노 : 달라란",
            } },
            { rel = "basement", radius = 110, start = 90, step = 45, labels = {
                "내부 전쟁 : 도르노갈", "불타는 성전 : 샤트라스", "오리지널 : 시간의 동굴", "드레노어의 전쟁군주 : 아쉬란",
            }, sides = { "TOP", "TOP", "BOTTOM", "BOTTOM" } },
        },
    },

    -- 스톰윈드
    [84] = {
        faction    = "Alliance",
        title      = "스톰윈드 차원문의 방",
        portalIcon = "MagePortalAlliance",
        npcs       = { [331] = "first" },
        floors = {
            { id = "first",  shape = "square", w = 630, h = 120, x = 0,   y = -115 },
            { id = "entry",  shape = "square", w = 60,  h = 100, x = 0,   y = -220 },
            { id = "path1",  shape = "square", w = 40,  h = 80,  x = -40, y = -20 },
            { id = "path2",  shape = "square", w = 40,  h = 80,  x = 40,  y = -20 },
            { id = "path3",  shape = "square", w = 70,  h = 80,  x = 0,   y = 30 },
            { id = "second", shape = "square", w = 630, h = 120, x = 0,   y = 125 },
        },
        entrance = { x = 0, y = -210 },
        npcMarks    = { { x = 0, y = 50, rel = "first", label = "마지노르 뒤마" } },
        playerMarks = { first = { x = 0, y = 0, rel = "first" } },
        portals = {
            { x = 0,    y = 0, rel = "first",  point = "LEFT",        side = "LEFT",   label = "격전의 아제로스 : 보랄러스" },
            { x = 100,  y = 0, rel = "first",  point = "BOTTOMLEFT",  side = "BOTTOM", label = "용군단 : 발드라켄" },
            { x = -100, y = 0, rel = "first",  point = "BOTTOM",      side = "BOTTOM", label = "드레노어의 전쟁군주 : 아쉬란" },
            { x = 100,  y = 0, rel = "first",  point = "TOPLEFT",     side = "TOP",    label = "어둠땅 : 오리보스" },
            { x = -100, y = 0, rel = "first",  point = "TOP",         side = "TOP",    label = "군단 : 아즈스나" },
            { x = 0,    y = 0, rel = "first",  point = "RIGHT",       side = "RIGHT",  label = "오리지널 : 시간의 동굴" },
            { x = 100,  y = 0, rel = "first",  point = "TOP",         side = "TOP",    label = "리치왕의 분노 : 달라란" },
            { x = -100, y = 0, rel = "first",  point = "TOPRIGHT",    side = "TOP",    label = "불타는 성전 : 엑소다르" },
            { x = 100,  y = 0, rel = "first",  point = "BOTTOM",      side = "BOTTOM", label = "판다리아의 안개 : 비취 숲" },
            { x = -100, y = 0, rel = "first",  point = "BOTTOMRIGHT", side = "BOTTOM", label = "불타는 성전 : 샤트라스" },
            { x = 100,  y = 0, rel = "second", point = "TOP",         side = "TOP",    label = "내부 전쟁 : 도르노갈" },
            { x = -100, y = 0, rel = "second", point = "TOP",         side = "TOP",    label = "용군단 : 벨라메스" },
        },
    },
}

-- ==============================
-- 캐싱
-- ==============================
local C_Map                 = C_Map
local CheckInteractDistance = CheckInteractDistance
local CreateFrame           = CreateFrame
local InCombatLockdown      = InCombatLockdown
local ipairs                = ipairs
local issecretvalue         = issecretvalue or function() return false end
local math_cos              = math.cos
local math_rad              = math.rad
local math_sin              = math.sin
local pairs                 = pairs
local strsplit              = strsplit
local tonumber              = tonumber
local UnitFactionGroup      = UnitFactionGroup
local UnitGUID              = UnitGUID

-- ==============================
-- 상태 관리
-- ==============================
local event_frame = CreateFrame("Frame")
local map_frames  = {}  -- [mapID] = frame (최초 표시 시 생성)
local shown_frame
local active_map_id
local active_floor

-- ==============================
-- 기능 1: UI 프레임 생성
-- ==============================
local function add_text(frame, parent, text, size, from, to, y)
    local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    local font = fs:GetFont()
    fs:SetFont(font, size, "OUTLINE")
    fs:SetPoint(from, parent, to, 0, y or 0)
    fs:SetText(text)
    return fs
end

-- 아이콘 + 글자. data.rel 도형(없으면 지도)의 data.point 에 아이콘 중앙을 맞춤
local function add_icon(frame, data, atlas, size, font_size, side)
    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(size, size)
    icon:SetPoint("CENTER", data.rel and frame.floors[data.rel] or frame, data.point or "CENTER", data.x, data.y)
    if atlas == NPC_ICON then
        icon:SetTexture(atlas)
        icon:SetDesaturated(true)
        icon:SetVertexColor(COLORS.Npc.r, COLORS.Npc.g, COLORS.Npc.b)
    else
        icon:SetAtlas(atlas)
    end

    local label
    if data.label then
        local anchor = TextAnchors[side]
        label = add_text(frame, icon, data.label, font_size, anchor[1], anchor[2])
    end
    return icon, label
end

local function add_floor(frame, data)
    local tex = frame:CreateTexture(nil, "BORDER")
    tex:SetSize(data.w, data.h)
    tex:SetPoint("CENTER", frame, "CENTER", data.x, data.y)
    tex:SetColorTexture(COLORS.Floor.r, COLORS.Floor.g, COLORS.Floor.b, 1)
    if data.shape == "circle" then
        local mask = frame:CreateMaskTexture()
        mask:SetAllPoints(tex)
        mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        tex:AddMaskTexture(mask)
    end
    frame.floors[data.id] = tex
end

local function create_map(data)
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(Config.width, Config.height)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("MEDIUM")
    frame:Hide()
    frame.floors = {}
    frame.playerMarks = {}

    local color = COLORS[data.faction]

    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(frame)
    bg:SetAtlas("cyphersetupgrade-background")
    bg:SetDesaturated(true)
    bg:SetVertexColor(color.r, color.g, color.b)

    local border = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    border:SetAllPoints(frame)
    border:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 10 })
    border:SetBackdropBorderColor(WHITE.r, WHITE.g, WHITE.b, 1)

    add_text(frame, frame, data.title, 40, "CENTER", "TOP", 20)

    for _, floor in ipairs(data.floors) do
        add_floor(frame, floor)
    end

    local entrance = add_icon(frame,
        { x = data.entrance.x, y = data.entrance.y, label = "입구" }, ENTRY_ICON, 58, 15, "BOTTOM")
    entrance:SetDesaturated(true)
    entrance:SetVertexColor(color.r, color.g, color.b)

    for _, mark in ipairs(data.npcMarks) do
        add_icon(frame, mark, NPC_ICON, 30, 8, "TOP")
    end

    for floor_id, mark in pairs(data.playerMarks) do
        local icon, label = add_icon(frame,
            { x = mark.x, y = mark.y, rel = mark.rel, label = "현재 위치" }, PLAYER_ICON, 30, 8, "BOTTOM")
        frame.playerMarks[floor_id] = { icon, label }
    end

    for _, portal in ipairs(data.portals) do
        add_icon(frame, portal, data.portalIcon, portal.size or 32, portal.fontSize or 8, portal.side)
    end

    for _, ring in ipairs(data.rings or {}) do
        for i, text in ipairs(ring.labels) do
            local theta = math_rad(ring.start - (i - 1) * ring.step)
            add_icon(frame, {
                x = ring.radius * math_cos(theta), y = ring.radius * math_sin(theta),
                rel = ring.rel, label = text,
            }, data.portalIcon, 32, 8, ring.sides and ring.sides[i] or ring.side)
        end
    end

    -- 범례 (플레이어 / 지도 NPC)
    add_icon(frame, { x = 85,  y = -30, point = "TOPLEFT", label = "플레이어" }, PLAYER_ICON, 30, 12, "RIGHT")
    add_icon(frame, { x = 215, y = -30, point = "TOPLEFT", label = "지도 NPC" }, NPC_ICON, 30, 12, "RIGHT")

    return frame
end

local function show_map(map_id, floor_id)
    local frame = map_frames[map_id]
    if not frame then
        frame = create_map(Maps[map_id])
        map_frames[map_id] = frame
    end
    for id, mark in pairs(frame.playerMarks) do
        mark[1]:SetShown(id == floor_id)
        mark[2]:SetShown(id == floor_id)
    end
    shown_frame = frame
    frame:Show()
end

local function hide_map()
    if shown_frame then
        shown_frame:Hide()
        shown_frame = nil
    end
end

-- ==============================
-- 기능 2: 거리 확인 (포탈방 NPC를 대상으로 잡은 동안에만 동작)
-- ==============================
local function check_range()
    if not InCombatLockdown() and CheckInteractDistance("target", Config.interactDist) then
        show_map(active_map_id, active_floor)
    else
        hide_map()
    end
end

local range_frame = CreateFrame("Frame")
local range_ticker = range_frame:CreateAnimationGroup()
range_ticker:SetLooping("REPEAT")
range_ticker:CreateAnimation("Animation"):SetDuration(Config.interval)
range_ticker:SetScript("OnLoop", check_range)

local function stop_range_check()
    range_ticker:Stop()
    hide_map()
end

local function update_target()
    local map_id = C_Map.GetBestMapForUnit("player")
    local data = map_id and Maps[map_id]
    if not data or data.faction ~= UnitFactionGroup("player") then
        stop_range_check()
        return
    end

    local guid = UnitGUID("target")
    if not guid or issecretvalue(guid) then
        stop_range_check()
        return
    end

    local _, _, _, _, _, npc_id = strsplit("-", guid)
    local floor_id = data.npcs[tonumber(npc_id)]
    if not floor_id then
        stop_range_check()
        return
    end

    active_map_id, active_floor = map_id, floor_id
    check_range()
    if not range_ticker:IsPlaying() then range_ticker:Play() end
end

-- ==============================
-- 기능 3: 모듈 상태
-- ==============================
local function update_visual()
    if dodo.QOLIsEnabled("enablePortalRoom") then
        event_frame:RegisterEvent("PLAYER_TARGET_CHANGED")
        event_frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
        update_target()
    else
        event_frame:UnregisterAllEvents()
        stop_range_check()
    end
end
dodo.PortalRoomUpdateVisual = update_visual

-- ==============================
-- 이벤트 핸들러
-- ==============================
local function on_event(self, event)
    if event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")
        update_visual()
    else
        update_target()
    end
end

event_frame:RegisterEvent("PLAYER_LOGIN")
event_frame:SetScript("OnEvent", on_event)
