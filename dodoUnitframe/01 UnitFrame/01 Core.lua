-- ==============================
-- Inspired
-- ==============================
-- oUF (https://www.curseforge.com/wow/addons/ouf)

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

local oUF = dodo.oUF or _G.oUF
dodo.UnitframeStyles = dodo.UnitframeStyles or {}

-- 편집 모드 시스템 ID용 유닛프레임 인덱스 맵
dodo.UNIT_INDEX_MAP = {
	[1] = "player",
	[2] = "target",
	[5] = "boss",
	[6] = "focus",
}

local config = {
	barTexture = [[Interface\Buttons\WHITE8X8]],
}

-- ==============================
-- 캐싱
-- ==============================
local AbbreviateNumbers = AbbreviateNumbers
local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local ipairs = ipairs
local issecretvalue = issecretvalue or function() return false end
local RegisterUnitWatch = RegisterUnitWatch
local SecureUnitButton_OnLoad = SecureUnitButton_OnLoad
local string_format = string.format
local tostring = tostring
local UnregisterUnitWatch = UnregisterUnitWatch
local UnitExists = UnitExists
local UnitHealth = UnitHealth
local UnitHealthMax = UnitHealthMax
local UnitHealthPercent = UnitHealthPercent
local UnitPower = UnitPower
local UnitPowerMax = UnitPowerMax
local UnitPowerPercent = UnitPowerPercent
local UnitPowerType = UnitPowerType
local _G = _G

-- ==============================
-- 커스텀 oUF 태그
-- ==============================
oUF.Tags.Methods['shortcurhp'] = function(unit)
	return AbbreviateNumbers(UnitHealth(unit))
end
oUF.Tags.Events['shortcurhp'] = 'UNIT_HEALTH'

oUF.Tags.Methods['shortmaxhp'] = function(unit)
	return AbbreviateNumbers(UnitHealthMax(unit))
end
oUF.Tags.Events['shortmaxhp'] = 'UNIT_MAXHEALTH'

local _scale_to_100 = false
oUF.Tags.Methods['perhp:decimal'] = function(unit)
	local pct = UnitHealthPercent(unit, false, _scale_to_100 or nil)
	if not pct then return '0.0' end
	return string_format('%.1f', pct)
end
oUF.Tags.Events['perhp:decimal'] = 'UNIT_HEALTH UNIT_MAXHEALTH'

oUF.Tags.Methods['dodopower'] = function(unit)
	-- 막대가 마나를 표시 중이면 숫자도 마나로 맞춤
	local display_type
	if unit == 'player' then display_type = dodo.UnitframePlayerDisplayPower() end
	local max = UnitPowerMax(unit, display_type)
	if not max then return '' end

	local powerType, powerToken = UnitPowerType(unit)
	if display_type then powerType, powerToken = display_type, 'MANA' end
	local isMana = (powerType == 0 or powerToken == "MANA")

	if issecretvalue(max) then
		if isMana then
			local pct = UnitPowerPercent(unit, powerType, false, CurveConstants and CurveConstants.ScaleTo100)
			if not pct then return '' end
			return string_format('%.0f', pct)
		else
			local cur = UnitPower(unit, display_type)
			return issecretvalue(cur) and cur or tostring(cur)
		end
	end

	if max == 0 then return '' end

	local cur = UnitPower(unit, display_type)
	if isMana then
		if issecretvalue(cur) then
			local pct = UnitPowerPercent(unit, powerType, false, CurveConstants and CurveConstants.ScaleTo100)
			if not pct then return '' end
			return string_format('%.0f', pct)
		end
		return string_format('%.0f', (cur / max) * 100)
	else
		if issecretvalue(cur) then return cur end
		return tostring(cur)
	end
end
oUF.Tags.Events['dodopower'] = 'UNIT_POWER_UPDATE UNIT_MAXPOWER UNIT_DISPLAYPOWER'

-- ==============================
-- 블리자드 기본 프레임 비활성화
-- ==============================
local function disable_unit_frame(frame, containerKey, contentKey)
	if not frame then return end

	frame:SetAlpha(0)
	if frame[containerKey] then frame[containerKey]:Hide() end
	if frame[contentKey] then frame[contentKey]:Hide() end

	local health = frame.healthBar or frame.healthbar or frame.HealthBar
	if health then health:UnregisterAllEvents() end
	local power = frame.manabar or frame.ManaBar
	if power then power:UnregisterAllEvents() end
end

local function restore_unit_frame(frame, containerKey, contentKey)
	if not frame then return end
	frame:SetAlpha(1)
	if frame[containerKey] then frame[containerKey]:Show() end
	if frame[contentKey] then frame[contentKey]:Show() end
end

local original_disable_blizzard = oUF.DisableBlizzard
function oUF:DisableBlizzard(unit)
	if dodoDB and dodoDB.enableUnitframeModule == false then
		return
	end
	if unit == 'player' then
		disable_unit_frame(PlayerFrame, 'PlayerFrameContainer', 'PlayerFrameContent')
	elseif unit == 'target' then
		disable_unit_frame(TargetFrame, 'TargetFrameContainer', 'TargetFrameContent')
	elseif unit == 'focus' then
		disable_unit_frame(FocusFrame, 'TargetFrameContainer', 'TargetFrameContent')
	elseif unit == 'targettarget' then
		disable_unit_frame(TargetFrameToT)
	elseif unit == 'focustarget' then
		disable_unit_frame(FocusFrameToT)
	elseif unit and unit:match('^boss%d?$') then
		if not dodo.IsBossHooked then
			dodo.IsBossHooked = true

			if BossTargetFrameContainer then
				BossTargetFrameContainer:SetAlpha(0)
			end

			for i = 1, 5 do
				local bossFrame = _G['Boss' .. i .. 'TargetFrame']
				if bossFrame then
					disable_unit_frame(bossFrame, 'TargetFrameContainer', 'TargetFrameContent')
				end
			end
		end
	else
		original_disable_blizzard(self, unit)
	end
end

-- ==============================
-- oUF 스타일 정의
-- ==============================
local function create_style(self, unit)
	self:RegisterForClicks('AnyUp')
	self:SetAttribute('type1', 'target')
	self:SetAttribute('type2', 'togglemenu')
	self.menu = function(_, menuUnit)
		local u = self.unit or unit
		local popup = (u == 'player') and 'SELF' or (u == 'target') and 'TARGET' or 'FOCUS'
		UnitPopup_OpenMenu(popup, {
			fromPlayerFrame = (u == 'player'),
			unit = u,
		})
	end
	SecureUnitButton_OnLoad(self, unit, self.menu)

	-- 체력 바 (self.Health)
	local health = CreateFrame('StatusBar', nil, self, 'BackdropTemplate')
	health:SetStatusBarTexture(config.barTexture)

	-- 배경
	health.bg = health:CreateTexture(nil, 'BACKGROUND')
	health.bg:SetAllPoints()
	health.bg:SetColorTexture(0.1, 0.1, 0.1, 0.9)

	-- 테두리 (NineSlice)
	health.NineSlice = CreateFrame('Frame', nil, health, 'NineSliceCodeTemplate')
	health.NineSlice:SetPoint('TOPLEFT',     health, 'TOPLEFT',     -4,  3)
	health.NineSlice:SetPoint('BOTTOMRIGHT', health, 'BOTTOMRIGHT',  7, -6)
	health.NineSlice:SetFrameLevel(health:GetFrameLevel() + 3)
	health.NineSlice:SetScale(0.6)
	NineSliceUtil.ApplyUniqueCornersLayout(health.NineSlice, 'UI-HUD-ActionBar-Frame')

	-- 텍스트용 레이어
	local healthOverlay = CreateFrame('Frame', nil, health)
	healthOverlay:SetAllPoints(health)
	healthOverlay:SetFrameLevel(health:GetFrameLevel() + 10)

	health.text = healthOverlay:CreateFontString(nil, 'OVERLAY', 'SystemFont_Outline')
	health.text:SetPoint('RIGHT', healthOverlay, 'RIGHT', -5, 0)

	self.nameText = healthOverlay:CreateFontString(nil, 'OVERLAY', 'GameFontNormal')
	self.nameText:SetPoint('BOTTOMLEFT', health, 'TOPLEFT', 2, 3)

	self.Health = health
	self.Health.colorClass = true
	self.Health.colorReaction = true
	self.Health.colorTapping = true
	self.Health.colorDisconnected = true
	self.Health.frequentUpdates = true

	self:Tag(self.nameText, '[name]')
	self:Tag(health.text, '[shortcurhp] | [perhp:decimal]')

	-- 유닛별 특화 컴포넌트 추가 호출
	local isBoss = unit and unit:match('^boss%d')
	local unitKey = isBoss and 'boss' or unit
	if dodo.UnitframeStyles and dodo.UnitframeStyles[unitKey] then
		dodo.UnitframeStyles[unitKey](self, unit)
	elseif dodo.UnitframeStyles and dodo.UnitframeStyles['etc'] then
		dodo.UnitframeStyles['etc'](self, unit)
	end

	-- 최종 프레임 크기 지정 (공통 기능 빌더보다 먼저 계산)
	local uWidth = self.uWidth or 190
	local uHeight = self.uHeight or 30
	local pHeight = self.pHeight or 10

	-- 공통 기능 (설정에서 프레임별 on/off 가능)
	if dodo.UnitframeCreatePower      then dodo.UnitframeCreatePower(self, unitKey) end
	if dodo.UnitframeCreateAbsorb     then dodo.UnitframeCreateAbsorb(self, unitKey) end
	if dodo.UnitframeCreateBuffs      then dodo.UnitframeCreateBuffs(self, uWidth, unitKey) end
	if dodo.UnitframeCreateDebuffs    then dodo.UnitframeCreateDebuffs(self, uWidth, unitKey) end
	if dodo.UnitframeCreateCastbar    then dodo.UnitframeCreateCastbar(self, uWidth, unitKey) end
	if dodo.UnitframeCreateIndicators then dodo.UnitframeCreateIndicators(self, unitKey) end

	local showPower = self.showPower

	health:SetSize(uWidth, uHeight)
	healthOverlay:SetAllPoints(health)
	health:SetPoint('CENTER', self, 'CENTER')

	if self.showHealthText == false then
		health.text:Hide()
	end

	self:SetSize(uWidth, uHeight + (showPower and pHeight or 0) + 10)
end

-- ==============================
-- 프레임 생성 및 상태 관리
-- ==============================
local playerFrame, targetFrame, targettargetFrame, focusFrame, petFrame
local customFrames = {}

local function create_ui()
	if playerFrame then return end

	oUF:RegisterStyle('dodo', create_style)
	oUF:SetActiveStyle('dodo')

	playerFrame = oUF:Spawn('player', 'dodoPlayerFrame')
	playerFrame:SetPoint('TOPRIGHT', PlayerFrame, 'TOPRIGHT', -20, -18)
	table.insert(customFrames, playerFrame)
	dodo.PlayerFrame = playerFrame

	targetFrame = oUF:Spawn('target', 'dodoTargetFrame')
	targetFrame:SetPoint('TOPLEFT', TargetFrame, 'TOPLEFT', 20, -18)
	table.insert(customFrames, targetFrame)
	dodo.TargetFrame = targetFrame

	targettargetFrame = oUF:Spawn('targettarget', 'dodoTargetTargetFrame')
	targettargetFrame:SetPoint('TOPLEFT', targetFrame, 'BOTTOMRIGHT', -100, -36)
	table.insert(customFrames, targettargetFrame)
	dodo.TargetTargetFrame = targettargetFrame

	focusFrame = oUF:Spawn('focus', 'dodoFocusFrame')
	focusFrame:SetPoint('TOPLEFT', FocusFrame, 'TOPLEFT', 20, -23)
	table.insert(customFrames, focusFrame)
	dodo.FocusFrame = focusFrame

	petFrame = oUF:Spawn('pet', 'dodoPetFrame')
	petFrame:SetPoint('TOPLEFT', playerFrame, 'BOTTOMLEFT', 0, -36)
	table.insert(customFrames, petFrame)
	dodo.PetFrame = petFrame

	local prevBossFrame
	for i = 1, 5 do
		local bossFrame = oUF:Spawn('boss' .. i, 'dodoBossFrame' .. i)
		if i == 1 then
			bossFrame:SetPoint('TOPLEFT', _G['Boss1TargetFrame'], 'TOPLEFT', 20, -18)
		else
			bossFrame:SetPoint('TOPLEFT', prevBossFrame, 'BOTTOMLEFT', 0, -20)
		end
		prevBossFrame = bossFrame
		table.insert(customFrames, bossFrame)
	end
end

local function update_module_state()
	if not dodoDB then return end
	local isEnabled = (dodoDB.enableUnitframeModule ~= false)

	for _, frame in ipairs(customFrames) do
		if frame then
			local isBoss = frame:GetName() and frame:GetName():match('^dodoBossFrame')
			if isEnabled then
				frame:SetAlpha(1)
				if not InCombatLockdown() then
					if isBoss and dodo.IsBossDebug then
						UnregisterUnitWatch(frame)
						frame.unit = 'player'
						frame:Show()
						frame:UpdateAllElements('UNIT_PORTRAIT_UPDATE')
						if frame.nameText then
							local index = frame:GetName():match('^dodoBossFrame(%d+)')
							frame.nameText:SetText("우두머리 " .. (index or ""))
						end
					else
						RegisterUnitWatch(frame)
					end
				end
			else
				frame:SetAlpha(0)
				if not InCombatLockdown() then
					UnregisterUnitWatch(frame)
					frame:Hide()
				end
			end
		end
	end

	if isEnabled then
		disable_unit_frame(PlayerFrame, 'PlayerFrameContainer', 'PlayerFrameContent')
		disable_unit_frame(TargetFrame, 'TargetFrameContainer', 'TargetFrameContent')
		disable_unit_frame(FocusFrame, 'TargetFrameContainer', 'TargetFrameContent')
		disable_unit_frame(TargetFrameToT)
		disable_unit_frame(FocusFrameToT)
		if BossTargetFrameContainer then
			BossTargetFrameContainer:SetAlpha(0)
		end
		for i = 1, 5 do
			local bossFrame = _G['Boss' .. i .. 'TargetFrame']
			if bossFrame then
				disable_unit_frame(bossFrame, 'TargetFrameContainer', 'TargetFrameContent')
			end
		end
		if dodo.UnitframeApplyCastbarStates then dodo.UnitframeApplyCastbarStates() end
	else
		restore_unit_frame(PlayerFrame, 'PlayerFrameContainer', 'PlayerFrameContent')
		restore_unit_frame(TargetFrame, 'TargetFrameContainer', 'TargetFrameContent')
		restore_unit_frame(FocusFrame, 'TargetFrameContainer', 'TargetFrameContent')
		if TargetFrameToT then TargetFrameToT:SetAlpha(1) end
		if FocusFrameToT then FocusFrameToT:SetAlpha(1) end
		if BossTargetFrameContainer then
			BossTargetFrameContainer:SetAlpha(1)
		end
		for i = 1, 5 do
			local bossFrame = _G['Boss' .. i .. 'TargetFrame']
			if bossFrame then
				restore_unit_frame(bossFrame, 'TargetFrameContainer', 'TargetFrameContent')
			end
		end
		for _, frame in ipairs(customFrames) do
			if frame and frame.Castbar then
				frame:DisableElement('Castbar')
			end
		end
	end
end

dodo.UpdateUnitframeModuleState = update_module_state

local isInitialized = false
local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("ADDON_LOADED")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" and arg1 == "dodoUnitframe" then
		dodoDB = dodoDB or {}
	elseif event == "PLAYER_LOGIN" then
		if isInitialized then return end
		isInitialized = true

		_scale_to_100 = (CurveConstants and CurveConstants.ScaleTo100) or false
		create_ui()
		update_module_state()
	end
end)

-- ==============================
-- 편집모드: dodo 유닛프레임 반투명 + 클릭 통과
-- ==============================
-- dodo 프레임은 시큐어 유닛버튼이라 알파만 낮춰선 편집모드 클릭/드래그를 계속 가로챔 —
-- 흐리게 표시하면서 EnableMouse(false)로 마우스를 꺼서 Selection 박스가 클릭받게 함
-- 편집모드는 전투 중 진입 불가 → 시큐어 프레임 마우스 조작 안전
-- (보스 프레임은 편집모드에서 위치 확인용으로 일부러 표시하므로 제외)
local EDIT_MODE_ALPHA = 0.5

local function set_frames_edit_mode(alpha, mouseEnabled)
	for _, frame in ipairs(customFrames) do
		if frame and not (frame:GetName() and frame:GetName():match('^dodoBossFrame')) then
			frame:SetAlpha(alpha)
			if not InCombatLockdown() then
				frame:EnableMouse(mouseEnabled)
			end
		end
	end
end

-- 전투 중에 편집모드를 닫으면 마우스 복구를 전투 종료까지 미룸
local restore_frame = CreateFrame("Frame")
restore_frame:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_REGEN_ENABLED")
	set_frames_edit_mode(1, true)
end)

local function on_edit_mode_enter()
	restore_frame:UnregisterEvent("PLAYER_REGEN_ENABLED")
	if dodoDB and dodoDB.enableUnitframeModule ~= false then
		set_frames_edit_mode(EDIT_MODE_ALPHA, false)
	end
end

local function on_edit_mode_exit()
	if dodoDB and dodoDB.enableUnitframeModule ~= false then
		set_frames_edit_mode(1, true)
		if InCombatLockdown() then restore_frame:RegisterEvent("PLAYER_REGEN_ENABLED") end
	end
end

if EventRegistry then
	EventRegistry:RegisterCallback("EditMode.Enter", on_edit_mode_enter)
	EventRegistry:RegisterCallback("EditMode.Exit", on_edit_mode_exit)
end
