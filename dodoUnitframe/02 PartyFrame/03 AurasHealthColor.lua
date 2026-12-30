-- ==============================
-- Inspired
-- ==============================
-- Harreks Advanced Raid Frames (HARF) (https://www.curseforge.com/wow/addons/harreks-advanced-raid-frames)

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

---@type table<number, table<number, { active: table }>>
local HealthColorWatchlist = {
	[264] = { -- 복원 주술사
		[61295] = { active = dodo.Colors.Unitframe.PartyFrame.HealthColorActive }, -- 성난해일
	},
	[1473] = { -- 증강 기원사
		[410089] = { active = dodo.Colors.Unitframe.PartyFrame.HealthColorActive },
	},
}

-- ==============================
-- 캐싱
-- ==============================
local C_Timer               = C_Timer
local CreateFrame           = CreateFrame
local GetSpecialization     = GetSpecialization
local GetSpecializationInfo = GetSpecializationInfo
local hooksecurefunc        = hooksecurefunc
local InCombatLockdown      = InCombatLockdown
local next                  = next
local pairs                 = pairs
local wipe                  = wipe

-- ==============================
-- 상태
-- ==============================
local unit_frame_map         = {}
local unit_containers        = {} -- [unit] = 표시 중인 container
local frame_containers       = {} -- [frame] = 만들어 둔 container (재사용)
local pending_rebuild        = false
local is_rebuild_scheduled   = false
local current_spec_watchlist = {}
local has_active_watchlist   = false
local spec_retry_count       = 0
local RETRY_DELAY            = 1
local RETRY_MAX              = 10

-- ==============================
-- 가드
-- ==============================
local function is_unit_enabled(unit)
	if not unit then return false end
	if not (dodoDB and dodoDB.usePartyframeAurasHealthColor ~= false) then return false end
	if unit == "player" or unit:match("^party%d+$") then
		return dodoDB.usePartyframeAurasHealthColorParty ~= false
	elseif unit:match("^raid%d+$") then
		return dodoDB.usePartyframeAurasHealthColorRaid ~= false
	end
	return false
end

local function is_tracked_unit(unit)
	return unit and (unit == "player" or unit:match("^party%d+$") or unit:match("^raid%d+$"))
end

-- ==============================
-- AuraContainer
-- ==============================
local function destroy_container(unit)
	local container = unit_containers[unit]
	if container then
		container:SetEnabled(false)
		container:Hide()
		unit_containers[unit] = nil
	end
end

local function get_health_texture(frame)
	local hb = frame and frame.healthBar
	if not hb then return nil end
	return hb:GetStatusBarTexture()
end

local function create_container(frame)
	if not frame then return end
	local unit = frame.unit
	if not unit then return end

	if not is_unit_enabled(unit) or not has_active_watchlist then destroy_container(unit); return end

	local display_unit = frame.displayedUnit or unit
	local cached = frame_containers[frame]
	if cached and cached.dodoWatchlist ~= current_spec_watchlist then cached = nil end
	-- 바뀐 게 없으면 그대로 사용
	if cached and unit_containers[unit] == cached and cached:GetUnit() == display_unit then return end

	destroy_container(unit)
	if InCombatLockdown() then pending_rebuild = true; return end

	-- 프레임은 삭제되지 않으므로 새로 만들지 않고 유닛만 바꿔 재사용
	if cached then
		cached:SetUnit(display_unit)
		cached:Show()
		cached:SetEnabled(true)
		unit_containers[unit] = cached
		return
	end

	local healthTexture = get_health_texture(frame)
	if not healthTexture then return end

	local container = CreateFrame("AuraContainer", nil, frame, "CustomAuraContainerTemplate")
	container:SetAllPoints(frame)
	container:SetUnit(display_unit)
	container.dodoWatchlist = current_spec_watchlist

	for spellId, cfg in pairs(current_spec_watchlist) do
		local color = cfg.active
		container:AddAuraSlot("hcslot_" .. spellId, "PLAYER|HELPFUL", {
			candidateFilters = { includeSpellIDs = { [spellId] = true } },
			initializeFrame  = function(btn)
				local hb = frame.healthBar
				if hb then btn:SetFrameLevel(hb:GetFrameLevel()) end
				local tint = btn:CreateTexture(nil, "BORDER", nil, 1) -- 체력 채움 위, 역할 아이콘(ARTWORK) 아래
				tint:SetAllPoints(healthTexture)
				local texPath = healthTexture:GetTexture()
				if texPath then tint:SetTexture(texPath) end
				tint:SetVertexColor(color.r, color.g, color.b)
			end
		})
	end

	container:SetEnabled(true)
	unit_containers[unit] = container
	frame_containers[frame] = container
end

local function rebuild_all_containers()
	if InCombatLockdown() then pending_rebuild = true; return end
	pending_rebuild = false

	if not has_active_watchlist then
		for unit in pairs(unit_containers) do destroy_container(unit) end
		return
	end
	for _, frame in pairs(unit_frame_map) do create_container(frame) end
end

dodo.UnitframeUpdateHealthColor = rebuild_all_containers -- 설정 변경 시 호출

-- 연달아 온 이벤트는 한 번으로 묶음
local function run_scheduled_rebuild()
	is_rebuild_scheduled = false
	rebuild_all_containers()
end

local function schedule_rebuild()
	if is_rebuild_scheduled then return end
	is_rebuild_scheduled = true
	C_Timer.After(0.2, run_scheduled_rebuild)
end

-- ==============================
-- spec watchlist 갱신
-- ==============================
local function refresh_spec_watchlist()
	local specID
	if dodo.IS_FOREVER then
		-- Forever는 spec 없음 → classID(1~13)를 키로 사용 (specID와 겹치지 않음)
		specID = select(3, UnitClass("player"))
	else
		local specIndex = GetSpecialization()
		specID = specIndex and GetSpecializationInfo(specIndex)
	end
	if not specID then
		if spec_retry_count < RETRY_MAX then
			spec_retry_count = spec_retry_count + 1
			C_Timer.After(RETRY_DELAY, refresh_spec_watchlist)
		end
		return
	end
	spec_retry_count         = 0
	current_spec_watchlist   = HealthColorWatchlist[specID] or {}
	has_active_watchlist     = next(current_spec_watchlist) ~= nil
	rebuild_all_containers()
end

-- ==============================
-- CompactUnitFrame 후킹
-- ==============================
local function on_frame_unit_updated(frame)
	if not frame then return end
	local old_unit = frame.dodoAurasHealthColorUnit
	local new_unit = frame.unit

	if old_unit and old_unit ~= new_unit then
		-- 다른 프레임이 이미 가져간 유닛이면 건드리지 않음
		if unit_containers[old_unit] == frame_containers[frame] then destroy_container(old_unit) end
		if unit_frame_map[old_unit] == frame then unit_frame_map[old_unit] = nil end
		frame.dodoAurasHealthColorUnit = nil
	end

	if not is_tracked_unit(new_unit) then return end
	unit_frame_map[new_unit]          = frame
	frame.dodoAurasHealthColorUnit    = new_unit
	create_container(frame)
end

hooksecurefunc("CompactUnitFrame_SetUnit", on_frame_unit_updated)

-- ==============================
-- 이벤트
-- ==============================
local event_frame = CreateFrame("Frame")

local function update_visual()
	event_frame:RegisterEvent("GROUP_ROSTER_UPDATE")
	event_frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	event_frame:RegisterEvent("PLAYER_REGEN_ENABLED")
	event_frame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
	rebuild_all_containers()
end

local function on_event(self, event, arg1)
	if event == "PLAYER_SPECIALIZATION_CHANGED" then
		if arg1 == "player" then refresh_spec_watchlist() end
	elseif event == "PLAYER_REGEN_ENABLED" then
		if pending_rebuild then rebuild_all_containers() end
	elseif event == "PLAYER_ENTERING_WORLD" then
		for _, container in pairs(unit_containers) do
			container:SetEnabled(false)
			container:Hide()
		end
		wipe(unit_containers)
		-- unit_frame_map 유지: SetUnit이 재발동 안 할 수 있음
		schedule_rebuild()
	else -- GROUP_ROSTER_UPDATE
		schedule_rebuild()
	end
end

event_frame:SetScript("OnEvent", on_event)

local init_frame = CreateFrame("Frame")
init_frame:RegisterEvent("ADDON_LOADED")
init_frame:RegisterEvent("PLAYER_LOGIN")
init_frame:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" and arg1 == "dodoUnitframe" then
		dodoDB = dodoDB or {}
	elseif event == "PLAYER_LOGIN" then
		refresh_spec_watchlist()
		update_visual()
		self:UnregisterEvent("ADDON_LOADED")
		self:UnregisterEvent("PLAYER_LOGIN")
	end
end)

