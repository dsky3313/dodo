-- ==============================
-- Inspired
-- ==============================
-- M+ Dungeon Portals Map - TWW S3 (https://wago.io/qnuowAwml)

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

local Config = {
    hudScale       = 2,
    iconSize       = 50,
    fovScale       = 2,     -- 90 / FOV(45)
    verticalOffset = 0.02,
    offsetMapID    = 2266,  -- verticalOffset 기준 지도 (지도 크기가 달라도 같은 높이 유지)
    gateExtend     = 0.5,   -- 계단 경계 선분을 양끝으로 늘리는 비율 (옆으로 비껴 지나가는 것 방지)
    maxStepYards   = 45,    -- 한 번에 이보다 멀리 이동하면 순간이동으로 보고 계단 판정 제외 (점멸/영웅의 도약은 판정)
    gateMargin     = 0.001, -- 방 경계 완충 폭 (지도 좌표). 이 안에서는 직전 구역 유지
}

-- 아이콘 글자 설정 (dodo.LibIcon ApplyConfig 옵션)
local TextConfig = {
    fontsize     = 14,
    subFontsize  = 12,      -- subLabel(방 목록) 크기
    fontcolor    = "white", -- white, yellow, red, green, orange, gray 또는 { r, g, b }
    outline      = false,
}

---@class PortalPoint
---@field x number 지도 좌표 (0~1)
---@field y number

---@class PortalGate 경계선 두 점
---@field x1 number
---@field y1 number
---@field x2 number
---@field y2 number

---@class PortalRoom
---@field name string 구역 이름 (PortalEntry.area 와 연결)
---@field from string? 연결된 중앙방. 현재 중앙방과 같을 때만 판정 (끝없는 경계선이 반대쪽 방과 겹침 방지)
---@field gate PortalGate 방 입구 경계선 (양쪽으로 끝없이 연장)
---@field inner PortalPoint 경계선 너머 방 쪽의 아무 점

---@class PortalFloorGate : PortalGate 계단 경계 선분 (지날 때마다 a, b 를 맞바꿈)
---@field a string
---@field b string

---@class PortalFloors 좌표가 겹치는 층 구분
---@field default string 처음 층
---@field gates PortalFloorGate[]

---@class PortalEntry
---@field slot integer|string slots 의 키
---@field area string? rooms/floors 사용 시 필수. 현재 구역(방, 중앙방, 층)과 같으면 표시
---@field label string
---@field subLabel string? label 아래에 작은 회색 글자로 표시
---@field spellID integer? 이 주문의 아이콘 사용 (차원문은 Dungeons.lua DungeonExps 참고)
---@field iconID integer? 주문이 없는 안내용 텍스처 번호 (spellID보다 우선)

---@class PortalLocation
---@field mapID integer
---@field subZone string? GetSubZoneText() 값 (생략하면 지도 전체)
---@field hudScale number? 아이콘 간격 배율 (생략하면 Config.hudScale)
---@field verticalOffset number? 높이 보정, 클수록 아래 (생략하면 Config.verticalOffset)
---@field slots table<integer|string, PortalPoint> 차원문 자리 (시즌이 바뀌어도 유지)
---@field portals PortalEntry[] 자리별 표시 내용 (숨기려면 해당 줄 주석 처리)
---@field split PortalRoom? 중앙방 분할. inner 쪽이 name, 반대쪽이 "hub1"
---@field rooms PortalRoom[]? 방 분할 (어느 방도 아니면 중앙방)
---@field floors PortalFloors?

---@type PortalLocation[]
local Locations = {
    -- 시간의 길
    {
        mapID = 2266,
        hudScale = 2.2,
        verticalOffset = 0.06,
        slots = {
            [1] = { x = 0.6464, y = 0.4409 }, -- 좌측
            [2] = { x = 0.7435, y = 0.4726 }, -- 정면 좌
            [3] = { x = 0.7729, y = 0.6171 }, -- 정면
            [4] = { x = 0.7037, y = 0.7267 }, -- 정면 우
            [5] = { x = 0.6059, y = 0.6927 }, -- 우측
            [0] = { x = 0.3902, y = 0.4819 }, -- 마을
        },
        portals = {
            -- { slot = 1, spellID = 254665,  label = "차원문" },
            { slot = 2, spellID = 1286831, label = "왕안" },
            { slot = 3, spellID = 393256,  label = "루비" },
            { slot = 4, spellID = 1286828, label = "세스랄" },
            -- { slot = 5, spellID = 254665,  label = "차원문" },
            { slot = 0, spellID = 8690,    label = "실버문" },
        },
    },
    -- 스톰윈드 마법사의 성소
    {
        mapID    = 84,
        subZone  = "마법사의 성소",
        hudScale = 5, -- 방이 좁아 간격 확대
        verticalOffset = 0.02,
        -- 중앙방1 중심: 0.4631, 0.9023 (어느 방에도 속하지 않으면 해당 중앙방)
        split = { name = "hub2", gate = { x1 = 0.4508, y1 = 0.9216, x2 = 0.4479, y2 = 0.9155 }, inner = { x = 0.4276, y = 0.9431 } },
        rooms = {
            -- 1~5번 방: 계단 실측 좌표
            { name = "a", from = "hub1", gate = { x1 = 0.4744, y1 = 0.9155, x2 = 0.4669, y2 = 0.9237 }, inner = { x = 0.4780, y = 0.9345 } },
            -- 6~10번 방: 계단 실측 좌표
            { name = "b", from = "hub1", gate = { x1 = 0.4585, y1 = 0.8829, x2 = 0.4501, y2 = 0.8925 }, inner = { x = 0.4465, y = 0.8715 } },
            -- 11~15번 방: 계단 실측 좌표
            { name = "c", from = "hub2", gate = { x1 = 0.4386, y1 = 0.9555, x2 = 0.4306, y2 = 0.9651 }, inner = { x = 0.4430, y = 0.9759 } },
            -- 16~20번 방: 계단 실측 좌표
            { name = "d", from = "hub2", gate = { x1 = 0.4145, y1 = 0.9336, x2 = 0.4227, y2 = 0.9241 }, inner = { x = 0.4108, y = 0.9129 } },
        },
        slots = {
            gateA = { x = 0.4707, y = 0.9196 }, -- 1~5번 방 입구 (경계선 중앙)
            gateB = { x = 0.4543, y = 0.8877 }, -- 6~10번 방 입구 (경계선 중앙)
            gateH = { x = 0.4494, y = 0.9186 }, -- 중앙방1 ↔ 중앙방2 경계 중앙
            gateC = { x = 0.4346, y = 0.9603 }, -- 11~15번 방 입구 (경계선 중앙)
            gateD = { x = 0.4186, y = 0.9289 }, -- 16~20번 방 입구 (경계선 중앙)
            [1]  = { x = 0.4811, y = 0.9199 },
            [2]  = { x = 0.4887, y = 0.9344 },
            [3]  = { x = 0.4872, y = 0.9516 },
            [4]  = { x = 0.4763, y = 0.9487 },
            [5]  = { x = 0.4696, y = 0.9324 },
            [6]  = { x = 0.4440, y = 0.8868 },
            [7]  = { x = 0.4366, y = 0.8716 },
            [8]  = { x = 0.4374, y = 0.8542 },
            [9]  = { x = 0.4484, y = 0.8582 },
            [10] = { x = 0.4564, y = 0.8722 },
            [11] = { x = 0.4461, y = 0.9601 },
            [12] = { x = 0.4534, y = 0.9753 },
            [13] = { x = 0.4516, y = 0.9931 },
            [14] = { x = 0.4402, y = 0.9902 },
            [15] = { x = 0.4331, y = 0.9751 },
            [16] = { x = 0.4093, y = 0.9273 },
            [17] = { x = 0.4005, y = 0.9130 },
            [18] = { x = 0.4021, y = 0.8952 },
            [19] = { x = 0.4136, y = 0.8983 },
            [20] = { x = 0.4208, y = 0.9135 },
        },
        portals = { -- spellID 254665 = 임시 아이콘
            -- 중앙방1: 방 입구 안내
            { area = "hub1", slot = "gateA", iconID = 450906, label = "좌측방1",
              subLabel = "도르노갈, 발드라켄, 실버문,\n오리보스, 하우징" },
            { area = "hub1", slot = "gateB", iconID = 450908, label = "우측방1",
              subLabel = "(구)달라란, 샤트라스, 시간의 동굴,\n엑소다르, 판다리아" },
            { area = "hub1", slot = "gateH", iconID = 450907, label = "방2",
              subLabel = "벨라메스, 보랄러스, 아쉬란의 창,\n아즈스나" },
            -- 중앙방2: 방 입구 안내
            { area = "hub2", slot = "gateH", spellID = 254665, label = "중앙방1 (1~10번)" },
            { area = "hub2", slot = "gateC", iconID = 450906, label = "좌측방2",
              subLabel = "벨라메스" },
            { area = "hub2", slot = "gateD", iconID = 450908, label = "우측방2",
              subLabel = "보랄러스, 아쉬란의 창, 아즈스나" },
            -- 1~5번 방
            { area = "a", slot = 1,  spellID = 446540, label = "도르노갈" }, -- 내부전쟁
            { area = "a", slot = 2,  spellID = 395277, label = "발드라켄" }, -- 용군단
            { area = "a", slot = 3,  spellID = 1259190, label = "실버문" }, -- 한밤
            { area = "a", slot = 4,  spellID = 344587, label = "오리보스" }, -- 어둠땅
            { area = "a", slot = 5,  spellID = 1263273, label = "하우징" },
            -- 6~10번 방
            { area = "b", slot = 6,  spellID = 53140, label = "(구)달라란" }, -- 리치왕
            { area = "b", slot = 7,  spellID = 121850, label = "엑소다르" },
            { area = "b", slot = 8,  spellID = 3567, label = "시간의 동굴" },
            { area = "b", slot = 9,  spellID = 33690, label = "샤트라스" },
            { area = "b", slot = 10, spellID = 132621, label = "판다리아" }, -- 판다리아
            -- 11~15번 방
            -- { area = "c", slot = 11, spellID = 254665, label = "11번" },
            -- { area = "c", slot = 12, spellID = 254665, label = "12번" },
            -- { area = "c", slot = 13, spellID = 254665, label = "13번" },
            -- { area = "c", slot = 14, spellID = 254665, label = "14번" },
            { area = "c", slot = 15, spellID = 446540, label = "벨라메스" }, -- 내부전쟁
            -- 16~20번 방
            { area = "d", slot = 16, spellID = 281403, label = "보랄러스" },
            -- { area = "d", slot = 17, spellID = 254665, label = "17번" },
            -- { area = "d", slot = 18, spellID = 254665, label = "18번" },
            { area = "d", slot = 19, spellID = 176248, label = "아쉬란의 창" }, -- 드레노어
            { area = "d", slot = 20, spellID = 224869, label = "아즈스나" }, -- 군단
        },
    },
    -- 오그리마 길잡이의 은신처 (지상/지하 좌표가 겹쳐 계단 통과로 층 판정)
    {
        mapID          = 85,
        subZone        = "길잡이의 은신처",
        hudScale       = 5,
        verticalOffset = 0.02,
        -- 지상(방1) 중심: 0.5740, 0.8978 / 지하 중심: 0.5624, 0.9027
        floors = {
            default = "ground",
            gates = {
                { a = "ground", b = "stair",    x1 = 0.5450, y1 = 0.8911, x2 = 0.5495, y2 = 0.8907 }, -- 지상 ↔ 계단
                { a = "stair",  b = "basement", x1 = 0.5583, y1 = 0.8718, x2 = 0.5618, y2 = 0.8722 }, -- 계단 ↔ 지하
            },
        },
        slots = {
            gate1 = { x = 0.5473, y = 0.8909 }, -- 지상 ↔ 계단 (경계 중앙)
            gate2 = { x = 0.5601, y = 0.8720 }, -- 계단 ↔ 지하 (경계 중앙)
            [1]  = { x = 0.5603, y = 0.8825 },
            [2]  = { x = 0.5710, y = 0.8741 },
            [3]  = { x = 0.5832, y = 0.8782 },
            [4]  = { x = 0.5894, y = 0.8952 },
            [5]  = { x = 0.5856, y = 0.9133 },
            [6]  = { x = 0.5747, y = 0.9225 },
            [7]  = { x = 0.5625, y = 0.9174 },
            [8]  = { x = 0.5722, y = 0.8829 },
            [9]  = { x = 0.5785, y = 0.8981 },
            [10] = { x = 0.5751, y = 0.9164 },
            [11] = { x = 0.5641, y = 0.9254 },
            [12] = { x = 0.5518, y = 0.9201 },
            [13] = { x = 0.5459, y = 0.9038 },
        },
        portals = { -- spellID 254665 = 임시 아이콘
            -- 지상
            { area = "ground", slot = "gate1", iconID = 450905, label = "지하",
              subLabel = "샤트라스, 시간의 동굴, (구)실버문,\n아쉬란 전쟁의창, 아즈스나, 줄다자르" },
            { area = "ground", slot = 1,  spellID = 1259190,  label = "실버문" }, -- 한밤
            { area = "ground", slot = 2,  spellID = 395277,  label = "발드라켄" }, -- 용군단
            { area = "ground", slot = 3,  spellID = 344587,  label = "오리보스" }, -- 어둠땅
            { area = "ground", slot = 4,  spellID = 1263273, label = "하우징" },
            { area = "ground", slot = 5,  spellID = 446540,  label = "도르노갈" }, -- 내부전쟁
            { area = "ground", slot = 6,  spellID = 132621,  label = "판다리아" },
            { area = "ground", slot = 7,  spellID = 53140,  label = "(구)달라란" },
            -- 계단
            { area = "stair", slot = "gate1", iconID = 450907, label = "지상",
              subLabel = "(구)달라란, 도르노갈, 발드라켄,\n실버문, 오리보스, 판다리아, 하우징" },
            { area = "stair", slot = "gate2", iconID = 450905, label = "지하",
              subLabel = "샤트라스, 시간의 동굴, (구)실버문,\n아쉬란 전쟁의창, 아즈스나, 줄다자르" },
            -- 지하
            { area = "basement", slot = "gate2", iconID = 450907, label = "지상",
              subLabel = "(구)달라란, 도르노갈, 발드라켄,\n실버문, 오리보스, 판다리아, 하우징" },
            { area = "basement", slot = 8,  spellID = 224869, label = "아즈스나" },
            { area = "basement", slot = 9,  spellID = 281404, label = "줄다자르" },
            { area = "basement", slot = 10, spellID = 33690, label = "샤트라스" },
            { area = "basement", slot = 11, spellID = 3567, label = "시간의 동굴" },
            { area = "basement", slot = 12, spellID = 176242, label = "아쉬란 전쟁의창" },
            { area = "basement", slot = 13, spellID = 32272,  label = "(구)실버문" },
        },
    },
}

-- ==============================
-- 캐싱
-- ==============================
local C_Map           = C_Map
local C_Spell         = C_Spell
local CreateFrame     = CreateFrame
local GetPlayerFacing = GetPlayerFacing
local GetSubZoneText  = GetSubZoneText
local ipairs         = ipairs
local issecretvalue   = issecretvalue or function() return false end
local math_cos        = math.cos
local math_rad        = math.rad
local math_sin        = math.sin
local math_sqrt       = math.sqrt

-- 바닥에 눕힌 듯한 원근 보정 계수
local TILT_X = math_cos(math_rad(355)) * Config.fovScale
local TILT_Y = math_sin(math_rad(155)) * Config.fovScale

-- ==============================
-- 상태 관리
-- ==============================
local event_frame = CreateFrame("Frame")
local shown_frame
local pin_count = 0

-- ==============================
-- 기능 1: 방 구역 판정
-- ==============================
-- 경계선에서 방 안쪽을 향하는 단위 법선 계산 (depth > 0 이면 방 안)
local function prepare_room(room)
    local gate = room.gate
    local nx, ny = gate.y1 - gate.y2, gate.x2 - gate.x1
    local len = math_sqrt(nx * nx + ny * ny)
    if nx * (room.inner.x - gate.x1) + ny * (room.inner.y - gate.y1) < 0 then len = -len end
    room.nx, room.ny = nx / len, ny / len
end

-- 경계선까지의 부호 있는 거리 (양수 = inner 쪽)
local function room_depth(room, player_x, player_y)
    return room.nx * (player_x - room.gate.x1) + room.ny * (player_y - room.gate.y1)
end

local function set_area(frame, area)
    if area == frame.area then return end
    frame.area = area
    for _, pin in ipairs(frame.pins) do
        pin:SetShown(pin.area == area)
    end
end

local function update_area(frame, player_x, player_y)
    local location = frame.location
    local base, on_gate = "hub1", false
    if location.split then
        local depth = room_depth(location.split, player_x, player_y)
        if depth > Config.gateMargin then
            base = location.split.name
        elseif depth >= -Config.gateMargin then
            on_gate = true
        end
    end

    local area = base
    for _, room in ipairs(location.rooms) do
        if (room.from or "hub1") == base then
            local depth = room_depth(room, player_x, player_y)
            if depth > Config.gateMargin then
                area = room.name
                break
            elseif depth >= -Config.gateMargin then
                on_gate = true
            end
        end
    end
    -- 경계 위에서는 직전 구역 유지 (깜빡임 방지)
    if area == base and on_gate and frame.area then return end
    set_area(frame, area)
end

-- ==============================
-- 기능 2: 층 판정 (계단 경계 선분 통과)
-- ==============================
-- 점 p 가 선분 a→b 의 어느 쪽인지
local function is_left(ax, ay, bx, by, px, py)
    return (bx - ax) * (py - ay) - (by - ay) * (px - ax) > 0
end

-- 이동 선분(from→to)이 경계 선분을 가로질렀는지
local function crossed_gate(gate, from_x, from_y, to_x, to_y)
    local ex, ey = (gate.x2 - gate.x1) * Config.gateExtend, (gate.y2 - gate.y1) * Config.gateExtend
    local ax, ay, bx, by = gate.x1 - ex, gate.y1 - ey, gate.x2 + ex, gate.y2 + ey
    return is_left(ax, ay, bx, by, from_x, from_y) ~= is_left(ax, ay, bx, by, to_x, to_y)
        and is_left(from_x, from_y, to_x, to_y, ax, ay) ~= is_left(from_x, from_y, to_x, to_y, bx, by)
end

-- 층 변경 + /reload 대비 저장
local function set_floor(frame, floor)
    set_area(frame, floor)
    dodoDB.portalHUDFloor = { mapID = frame.location.mapID, floor = floor }
end

local function update_floor(frame, player_x, player_y, map_w, map_h)
    local floors = frame.location.floors
    if not frame.area then
        local saved = dodoDB.portalHUDFloor
        set_floor(frame, (saved and saved.mapID == frame.location.mapID and saved.floor) or floors.default)
    end

    local from_x, from_y = frame.prev_x, frame.prev_y
    frame.prev_x, frame.prev_y = player_x, player_y
    if not from_x then return end
    local step_x, step_y = (player_x - from_x) * map_w, (player_y - from_y) * map_h
    if step_x * step_x + step_y * step_y > Config.maxStepYards * Config.maxStepYards then return end

    for _, gate in ipairs(floors.gates) do
        if (gate.a == frame.area or gate.b == frame.area) and crossed_gate(gate, from_x, from_y, player_x, player_y) then
            set_floor(frame, gate.a == frame.area and gate.b or gate.a)
            return
        end
    end
end

-- 층 기록 초기화 (장소를 벗어나거나 새로 접속하면 지나온 경로를 알 수 없음)
local function reset_floor(frame)
    frame.area, frame.prev_x, frame.prev_y = nil, nil, nil
    for _, pin in ipairs(frame.pins) do
        pin:Hide()
    end
    dodoDB.portalHUDFloor = nil
end

-- ==============================
-- 기능 3: 핀 위치 갱신 (HUD 표시 중에만 OnUpdate)
-- ==============================
local function update_positions(self)
    local facing = GetPlayerFacing()
    if not facing or issecretvalue(facing) then return end
    local map_id = self.location.mapID
    local pos = C_Map.GetPlayerMapPosition(map_id, "player")
    if not pos then return end
    local player_x, player_y = pos:GetXY()
    if issecretvalue(player_x) or issecretvalue(player_y) then return end
    local map_w, map_h = C_Map.GetMapWorldSize(map_id)
    local offset_map_w = C_Map.GetMapWorldSize(Config.offsetMapID)
    if not map_w or map_w == 0 or not offset_map_w then return end

    if self.location.rooms then update_area(self, player_x, player_y) end
    if self.location.floors then update_floor(self, player_x, player_y, map_w, map_h) end

    local cos_a, sin_a = math_cos(facing), math_sin(facing)
    local proportion = map_h / map_w
    local width = map_w * 2 * (self.location.hudScale or Config.hudScale)
    local offset_y = (self.location.verticalOffset or Config.verticalOffset) * offset_map_w * 2 * Config.hudScale

    for _, pin in ipairs(self.pins) do
        local dx = pin.slot.x - player_x
        local dy = (pin.slot.y - player_y) * proportion
        local x = (cos_a * dx - sin_a * dy) * TILT_X
        local y = (sin_a * dx + cos_a * dy) * TILT_Y
        pin:SetPoint("CENTER", self, "CENTER", x * width, -(y * width + offset_y))
    end
end

-- ==============================
-- 기능 4: UI 프레임 생성 (장소별 최초 진입 시 1회)
-- ==============================
local function create_hud(location)
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(1, 1)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("BACKGROUND")
    frame:Hide()
    frame.location = location
    frame.pins = {}

    for i, portal in ipairs(location.portals) do
        local info = portal.spellID and C_Spell.GetSpellInfo(portal.spellID)
        pin_count = pin_count + 1
        local pin = dodo.LibIcon:Create("dodoPortalHUDPin" .. pin_count, frame,
            { iconsize = { Config.iconSize, Config.iconSize } })
        -- type="spell"은 미습득 흑백/쿨다운이 적용되므로 아이콘 번호만 추출해 전달
        pin:ApplyConfig({
            type         = "macro",
            icon         = portal.iconID or (info and info.iconID),
            label        = portal.label,
            fontsize     = TextConfig.fontsize,
            fontcolor    = TextConfig.fontcolor,
            outline      = TextConfig.outline,
            framestrata  = "BACKGROUND",
        })
        pin:EnableMouse(false)  -- 화면 중앙 클릭 차단 방지

        -- 한 FontString 안에서는 크기를 나눌 수 없어 별도 생성
        if portal.subLabel then
            local sub_text = pin.overlayLayer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            local font = sub_text:GetFont()
            sub_text:SetFont(font, TextConfig.subFontsize, TextConfig.outline and "OUTLINE" or "")
            local gray = dodo.ColorsPrimary.Gray
            sub_text:SetTextColor(gray.r, gray.g, gray.b)
            sub_text:SetPoint("TOP", pin.Name, "BOTTOM", 0, -2)
            sub_text:SetText(portal.subLabel)
        end

        pin.slot = location.slots[portal.slot]
        pin.area = portal.area
        if location.rooms or location.floors then pin:Hide() end -- 구역 판정 후 표시

        frame.pins[i] = pin
    end
    if location.split then prepare_room(location.split) end
    for _, room in ipairs(location.rooms or {}) do
        prepare_room(room)
    end

    frame:SetScript("OnUpdate", update_positions)
    return frame
end

-- ==============================
-- 기능 5: 지역 판정 및 모듈 상태
-- ==============================
local function find_location()
    local map_id = C_Map.GetBestMapForUnit("player")
    for _, location in ipairs(Locations) do
        if location.mapID == map_id and (not location.subZone or location.subZone == GetSubZoneText()) then
            return location
        end
    end
end

local function update_zone()
    local location = dodo.QOLIsEnabled("enablePortalHUD") and find_location()
    local frame
    if location then
        location.frame = location.frame or create_hud(location)
        frame = location.frame
    end

    if shown_frame and shown_frame ~= frame then
        shown_frame:Hide()
        if shown_frame.location.floors then reset_floor(shown_frame) end
    end
    if frame then frame:Show() end
    shown_frame = frame
end

local function update_visual()
    if dodo.QOLIsEnabled("enablePortalHUD") then
        event_frame:RegisterEvent("PLAYER_ENTERING_WORLD")
        event_frame:RegisterEvent("ZONE_CHANGED")
        event_frame:RegisterEvent("ZONE_CHANGED_INDOORS")
        event_frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    else
        event_frame:UnregisterAllEvents()
    end
    update_zone()
end
dodo.PortalHUDUpdateVisual = update_visual

-- ==============================
-- 이벤트 핸들러
-- ==============================
local function on_event(self, event, is_initial_login)
    if event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")
        update_visual()
    else
        if event == "PLAYER_ENTERING_WORLD" and is_initial_login then
            if shown_frame and shown_frame.location.floors then reset_floor(shown_frame) end
            dodoDB.portalHUDFloor = nil
        end
        update_zone()
    end
end

event_frame:RegisterEvent("PLAYER_LOGIN")
event_frame:SetScript("OnEvent", on_event)
