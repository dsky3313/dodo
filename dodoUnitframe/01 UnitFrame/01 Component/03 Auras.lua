-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

-- ==============================
-- 아우라 버튼 공통 스타일
-- ==============================
function dodo.UnitframePostCreateButton(element, button)
	button.Cooldown:SetReverse(true)
	button.Cooldown:SetHideCountdownNumbers(true)
	button.Cooldown.noCooldownCount = true

	button.Count:ClearAllPoints()
	button.Count:SetPoint('BOTTOMRIGHT', button, 'BOTTOMRIGHT', 1, 0)
	button.Count:SetFontObject('SystemFont_Outline_Small')
	button.Count:SetTextColor(1, 1, 1)
end

-- ==============================
-- 버프 공통 빌더
-- ==============================
local BUFFS_UNITS = {
	player = true, target = true, focus = true, boss = true,
}

local BUFFS_DB_KEYS  = dodo.UF_DB_KEYS.buffs
local BUFFS_DEFAULTS = dodo.UF_DEFAULTS.buffs

local function is_buffs_enabled(unit)
	local dbKey = BUFFS_DB_KEYS[unit]
	if not dbKey then return false end
	if not dodoDB then return BUFFS_DEFAULTS[unit] or false end
	local val = dodoDB[dbKey]
	if val == nil then return BUFFS_DEFAULTS[unit] or false end
	return val
end

-- ==============================
-- 버프 넘침(+) 버튼
-- ==============================
local BUFFS_SHOW_MAX = 4
local BUFFS_UNIT_CHANGE_EVENTS = {
	target = 'PLAYER_TARGET_CHANGED',
	focus  = 'PLAYER_FOCUS_CHANGED',
	boss   = 'INSTANCE_ENCOUNTER_ENGAGE_UNIT',
}

-- pcall(GetAuraSlots) 반환값 중 ok/continuationToken 제외한 슬롯 개수
local function count_slots(ok, _, ...)
	if not ok then return 0 end
	return select('#', ...)
end

-- 오라가 secret이면 GetAuraSlots 자체가 에러 → secret이면 0개 취급(PASS)
local function get_buff_count(unit, maxSlots)
	if C_Secrets.ShouldUnitAuraIndexBeSecret(unit, 1, 'HELPFUL') then return 0 end
	return count_slots(pcall(C_UnitAuras.GetAuraSlots, unit, 'HELPFUL', maxSlots))
end

local function close_popup(holder)
	holder.popup:Hide()
	holder.hit:Hide()
end

local function update_more_button(holder)
	local unit = holder.__owner.__unit
	local over = false
	if unit and UnitExists(unit) then
		over = get_buff_count(unit, BUFFS_SHOW_MAX + 1) > BUFFS_SHOW_MAX
	end
	if holder.__over == over then return end
	holder.__over = over
	holder.more:SetShown(over)
	if not over then close_popup(holder) end
	-- + 버튼이 맨 앞(오른쪽 끝) 자리 차지 → 버프 아이콘 한 칸 밀기
	local buffs = holder:GetParent()
	buffs:ClearAllPoints()
	buffs:SetPoint('BOTTOMRIGHT', holder.__owner, 'TOPRIGHT', over and -21 or 0, -6)
end

local function enable_more_holder(holder)
	local unit = holder.__owner.__unit
	if unit then holder:RegisterUnitEvent('UNIT_AURA', unit) end
	local changeEvent = BUFFS_UNIT_CHANGE_EVENTS[holder.__unitKey]
	if changeEvent then holder:RegisterEvent(changeEvent) end
	update_more_button(holder)
end

local function more_holder_on_hide(holder)
	holder:UnregisterAllEvents()
	close_popup(holder)
end

-- 팝업 버튼은 보안 프레임이라 OnEnter/OnLeave 훅 불가
-- → 팝업 열린 동안만 (+ 버튼 + 팝업) 영역 마우스 체크, 벗어나면 닫기
local HIT_CHECK_INTERVAL = 0.1

local function hit_on_update(hit, elapsed)
	hit.__elapsed = hit.__elapsed + elapsed
	if hit.__elapsed < HIT_CHECK_INTERVAL then return end
	hit.__elapsed = 0
	if not hit:IsMouseOver() then close_popup(hit:GetParent()) end
end

local function more_on_enter(btn)
	local holder = btn:GetParent()
	local hit = holder.hit
	-- 팝업 줄 수 = 전체 버프 수 / 한 줄 개수 → 높이 = + 버튼(20) + 간격(4) + 줄 수 * 21
	local total = get_buff_count(holder.__owner.__unit)
	hit:SetHeight(24 + math.ceil(total / hit.__perRow) * 21)
	hit.__elapsed = 0
	hit:Show()
	holder.popup:Show()
end

local function create_buffs_more(self, buffs, uWidth, unit)
	-- 버프 컨테이너 표시 여부를 그대로 따라가는 이벤트 홀더
	local holder = CreateFrame('Frame', nil, buffs)
	holder.__owner = self
	holder.__unitKey = unit

	local more = CreateFrame('Button', nil, holder)
	more:SetSize(20, 20)
	more:SetPoint('BOTTOMRIGHT', self, 'TOPRIGHT', 0, -6)
	local icon = more:CreateTexture(nil, 'ARTWORK')
	icon:SetAllPoints()
	icon:SetTexture(135769)
	more:SetScript('OnEnter', more_on_enter)
	more:Hide()
	holder.more = more

	-- 마우스 영역 판정용 (마우스 입력 없음, 팝업 열린 동안만 Show → OnUpdate)
	local hit = CreateFrame('Frame', nil, holder)
	hit:SetPoint('BOTTOMRIGHT', self, 'TOPRIGHT', 0, -6)
	hit:SetWidth(uWidth)
	hit.__perRow = math.floor((uWidth + 1) / 21)
	hit.__elapsed = 0
	hit:SetScript('OnUpdate', hit_on_update)
	hit:Hide()
	holder.hit = hit

	-- 마우스오버 시 전체 버프 팝업
	local popup = self:CreateAuras({
		initialAnchor = 'BOTTOMRIGHT',
		growthX       = 'LEFT',
		growthY       = 'UP',
		layoutLimit   = uWidth,
	})
	-- AuraContainer는 애드온 프레임(more)에 앵커 불가 → 유닛프레임 기준으로 + 버튼 바로 위
	popup:SetPoint('BOTTOMRIGHT', self, 'TOPRIGHT', 0, 18)
	popup:SetSize(uWidth, 20)
	popup:SetFrameStrata('TOOLTIP')
	popup.size           = 20
	popup.showCount      = true
	popup.elementSpacing = 1
	popup.PostCreateButton = dodo.UnitframePostCreateButton
	popup:AddGroup('HELPFUL')
	popup:Hide()
	holder.popup = popup

	holder:SetScript('OnShow', enable_more_holder)
	holder:SetScript('OnHide', more_holder_on_hide)
	holder:SetScript('OnEvent', update_more_button)
	if holder:IsVisible() then enable_more_holder(holder) end
end

function dodo.UnitframeCreateBuffs(self, uWidth, unit)
	if not BUFFS_UNITS[unit] then return end
	if self.Buffs then return end

	local buffs = self:CreateAuras({
		initialAnchor = 'BOTTOMRIGHT',
		growthX       = 'LEFT',
		growthY       = 'UP',
		layoutLimit   = uWidth,
	})
	buffs:SetPoint('BOTTOMRIGHT', self, 'TOPRIGHT', 0, -6)
	buffs:SetSize(uWidth, 20)
	buffs.size           = 20
	buffs.showCount      = true
	buffs.elementSpacing = 1
	buffs.PostCreateButton = dodo.UnitframePostCreateButton
	buffs.__unitKey = unit

	buffs:AddGroup('HELPFUL', { maxFrameCount = BUFFS_SHOW_MAX })
	create_buffs_more(self, buffs, uWidth, unit)

	if not is_buffs_enabled(unit) then
		buffs:Hide()
	end

	self.Buffs = buffs
end

-- ==============================
-- 약화효과 빌더
-- ==============================
local DEBUFFS_DB_KEYS  = dodo.UF_DB_KEYS.debuffs
local DEBUFFS_DEFAULTS = dodo.UF_DEFAULTS.debuffs

local function is_debuffs_enabled(unit)
	local dbKey = DEBUFFS_DB_KEYS[unit]
	if not dbKey then return false end
	if not dodoDB then return DEBUFFS_DEFAULTS[unit] or false end
	local val = dodoDB[dbKey]
	if val == nil then return DEBUFFS_DEFAULTS[unit] or false end
	return val
end

function dodo.UnitframeCreateDebuffs(self, uWidth, unit)
	if not BUFFS_UNITS[unit] then return end
	if self.Debuffs then return end

	local debuffs = self:CreateAuras({
		initialAnchor = 'BOTTOMRIGHT',
		growthX       = 'LEFT',
		growthY       = 'UP',
		layoutLimit   = uWidth,
	})
	debuffs:SetPoint('BOTTOMRIGHT', self, 'TOPRIGHT', 0, 16)
	debuffs:SetSize(uWidth, 20)
	debuffs.size           = 20
	debuffs.showCount      = true
	debuffs.elementSpacing = 1
	debuffs.PostCreateButton = dodo.UnitframePostCreateButton
	debuffs.__unitKey = unit

	debuffs:AddGroup('HARMFUL', { maxFrameCount = 5 })

	if not is_debuffs_enabled(unit) then
		debuffs:Hide()
	end

	self.Debuffs = debuffs
end
