-- ==============================
-- Inspired
-- ==============================

-- ==============================
-- 설정 및 테이블
-- ==============================
---@diagnostic disable: lowercase-global, param-type-mismatch, redundant-parameter, undefined-field, undefined-global
local addonName, dodo = ...
dodoDB = dodoDB or {}
dodo.UI = dodo.UI or {}

-- ==============================
-- 캐싱
-- ==============================
local ButtonFrameTemplate_HidePortrait = ButtonFrameTemplate_HidePortrait
local CreateFrame = CreateFrame
local CreateMinimalSliderFormatter = CreateMinimalSliderFormatter
local CreateSettingsListSectionHeaderInitializer = CreateSettingsListSectionHeaderInitializer
local ipairs = ipairs
local math_ceil = math.ceil
local math_floor = math.floor
local MinimalSliderWithSteppersMixin = MinimalSliderWithSteppersMixin
local Settings = Settings
local SettingsPanel = SettingsPanel
local string_format = string.format
local tonumber = tonumber
local tostring = tostring
local type = type
local UIParent = UIParent

-- ==============================
-- 정적 로컬 핸들러 (가비지 프리)
-- ==============================
local function checkbox_on_click(self)
    if self.set_func then
        self.set_func(self:GetChecked())
    end
end

local function dropdown_refresh_text(dropdown)
    local current_val = dropdown.get_func()
    local found_text = "선택"
    for _, item in ipairs(dropdown.menu_values) do
        if item.value == current_val then
            found_text = item.text
            break
        end
    end
    dropdown:SetText(found_text)
end

local function dropdown_menu_setup(owner, root_description)
    local values = owner.menu_values
    local get_func = owner.get_func
    local set_func = owner.set_func
    for _, item in ipairs(values) do
        root_description:CreateRadio(
            item.text,
            function() return get_func() == item.value end,
            function()
                set_func(item.value)
                owner:RefreshText()
            end
        )
    end
end

local function slider_formatter(value)
    return string_format("%.2f", value)
end

local function slider_on_value_changed(self, value)
    local slider_container = self:GetParent()
    local main_frame = slider_container:GetParent()
    slider_container:FormatValue(value)
    if main_frame.set_func then
        main_frame.set_func(value)
    end
end

local function slider_update_value(main_frame)
    if main_frame.get_func and main_frame.Slider then
        local val = main_frame.get_func()
        main_frame.Slider:SetValue(val)
        main_frame.Slider:FormatValue(val)
    end
end

local function editbox_on_escape_pressed(self)
    self:SetText(self.old_text or "")
    self:ClearFocus()
end

local function editbox_on_enter_pressed(self)
    if self.set_func then
        self.set_func(self:GetText())
    end
    self:ClearFocus()
end

local function editbox_on_focus_gained(self)
    self.old_text = self:GetText()
end

-- ==============================
-- UI 요소
-- ==============================
function dodo.UI:SetComponentEnabled(comp, enabled)
    if enabled then
        comp:SetAlpha(1.0)
        comp:Enable()
        if comp.Text then comp.Text:SetTextColor(1, 1, 1) end
    else
        comp:SetAlpha(0.35)
        comp:Disable()
        if comp.Text then comp.Text:SetTextColor(0.5, 0.5, 0.5) end
    end
end

function dodo.UI:SetSliderEnabled(slider_frame, enabled)
    if enabled then
        slider_frame:SetAlpha(1.0)
        if slider_frame.Slider and slider_frame.Slider.Slider then
            slider_frame.Slider.Slider:Enable()
        end
    else
        slider_frame:SetAlpha(0.35)
        if slider_frame.Slider and slider_frame.Slider.Slider then
            slider_frame.Slider.Slider:Disable()
        end
    end
end

function dodo.UI:SetDropdownEnabled(dd, enabled)
    if enabled then
        dd:SetAlpha(1.0)
        dd:Enable()
    else
        dd:SetAlpha(0.35)
        dd:Disable()
    end
end

function dodo.UI:SetEditBoxEnabled(eb, enabled)
    if enabled then
        eb:SetAlpha(1.0)
        eb:Enable()
        if eb.Label then eb.Label:SetTextColor(1, 1, 1) end
    else
        eb:SetAlpha(0.35)
        eb:Disable()
        if eb.Label then eb.Label:SetTextColor(0.5, 0.5, 0.5) end
    end
end

function dodo.UI:CreateCheckbox(parent, label, get_func, set_func)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(32, 32)
    cb.Text = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    cb.Text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    cb.Text:SetText(label)
    cb.set_func = set_func
    cb:SetChecked(get_func())
    cb:SetScript("OnClick", checkbox_on_click)
    return cb
end

function dodo.UI:CreateDropdown(parent, get_func, set_func, values, label_text)
    local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
    dropdown:SetSize(120, 25)
    dropdown.get_func = get_func
    dropdown.set_func = set_func
    dropdown.menu_values = values
    dropdown.RefreshText = dropdown_refresh_text
    dropdown:SetupMenu(dropdown_menu_setup)
    dropdown:RefreshText()
    if label_text and label_text ~= "" then
        local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        label:SetText(label_text)
        label:SetPoint("LEFT", dropdown, "LEFT", -157, 0)
        dropdown.Label = label
    end
    return dropdown
end

function dodo.UI:CreateSlider(parent, get_func, set_func, min_val, max_val, step, label_text)
    local frame = CreateFrame("Frame", nil, parent, "EditModeSettingSliderTemplate")
    frame:SetSize(150, 32)
    frame:Show()
    frame.get_func = get_func
    frame.set_func = set_func
    if frame.Label then
        if label_text and label_text ~= "" then
            frame.Label:SetText(label_text)
            frame.Label:SetFontObject("GameFontHighlight")
            frame.Label:ClearAllPoints()
            frame.Label:SetPoint("LEFT", frame, "LEFT", -157, 2)
            frame.Label:Show()
        else
            frame.Label:Hide()
        end
    end
    if frame.Slider then
        frame.Slider:ClearAllPoints()
        frame.Slider:SetPoint("LEFT", frame, "LEFT", -15, 7)
        frame.Slider:SetSize(115, 32)
        frame.Slider:Show()
        local formatters = {}
        formatters[MinimalSliderWithSteppersMixin.Label.Right] = CreateMinimalSliderFormatter(
            MinimalSliderWithSteppersMixin.Label.Right, slider_formatter
        )
        local steps = (max_val - min_val) / step
        frame.Slider:Init(get_func(), min_val, max_val, steps, formatters)
        frame.Slider.Slider:SetScript("OnValueChanged", slider_on_value_changed)
        local function update_value()
            slider_update_value(frame)
        end
        update_value()
        frame.UpdateValue = update_value
    end
    return frame
end

function dodo.UI:CreateButton(parent, label, text, on_click_func)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(150, 26)
    local title = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    title:SetPoint("LEFT", frame, "LEFT", 10, 0)
    title:SetText(label)
    local btn = CreateFrame("Button", nil, frame, "UIPanelButtonNoTooltipTemplate")
    btn:SetSize(60, 22)
    btn:SetPoint("LEFT", title, "RIGHT", 10, 0)
    btn:SetText(text)
    btn:SetScript("OnClick", on_click_func)
    frame.Button = btn
    frame.Title = title
    return frame
end

function dodo.UI:CreatePortraitPanel(name, title_text, hide_close_button, bg) -- 기본 창 프레임
    local frame = CreateFrame("Frame", name, UIParent, "PortraitFrameTemplate")
    if ButtonFrameTemplate_HidePortrait then
        ButtonFrameTemplate_HidePortrait(frame)
    end
    if hide_close_button and frame.CloseButton then
        frame.CloseButton:Hide()
    end
    frame:SetFrameStrata("MEDIUM")
    if frame.TitleContainer and frame.TitleContainer.TitleText then
        frame.TitleContainer.TitleText:SetText(title_text or "")
    end
    if frame.Bg then
        frame.Bg:SetVertexColor(0.08, 0.08, 0.08, 0.8)
    end
    if bg ~= false then -- 기본값 true
        local bgTex = frame:CreateTexture(nil, "BACKGROUND")
        bgTex:SetAtlas("collections-background-tile")
        bgTex:SetPoint("TOPLEFT", 6, -2)
        bgTex:SetPoint("BOTTOMRIGHT", -2, 2)
        frame.Background = bgTex
    end
    return frame
end

-- extend_top=false: Inset 상단 기본값 y=-60 (수리상인)
-- extend_top=true : Inset 상단을 y=-87로 내림 (친구창)
function dodo.UI:CreateButtonPanel(name, title_text, hide_close_button, extend_top)
    local frame = CreateFrame("Frame", name, UIParent, "ButtonFrameTemplate")
    ButtonFrameTemplate_HidePortrait(frame)
    if hide_close_button and frame.CloseButton then
        frame.CloseButton:Hide()
    end
    frame:SetFrameStrata("MEDIUM")
    frame.TitleContainer.TitleText:SetText(title_text or "")
    local inset = frame.Inset
    inset:ClearAllPoints()
    inset:SetPoint("TOPLEFT",     frame, "TOPLEFT",     9,  extend_top and -87 or -60)
    inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6,  26)
    -- 스크롤 (FriendsFrame 패턴: ScrollFrame + MinimalScrollBar 분리)
    local scroll = CreateFrame("ScrollFrame", name and (name .. "Scroll") or nil, inset)
    scroll:SetPoint("TOPLEFT",     inset, "TOPLEFT",      0,   0)
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -22,  2)
    local scrollbar = CreateFrame("EventFrame", nil, inset, "MinimalScrollBar")
    scrollbar:SetPoint("TOPLEFT",    scroll, "TOPRIGHT",    5, -4)
    scrollbar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 5,  2)
    ScrollUtil.InitScrollFrameWithScrollBar(scroll, scrollbar)
    frame.Scroll    = scroll
    frame.ScrollBar = scrollbar
    return frame
end

function dodo.UI:CreateEditBox(parent, get_func, set_func, label_text, is_read_only)
    local eb = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    eb:SetSize(130, 22)
    eb:SetAutoFocus(false)
    eb.get_func = get_func
    eb.set_func = set_func
    eb.is_read_only = is_read_only
    eb:SetText(get_func() or "")
    eb:SetScript("OnEscapePressed", editbox_on_escape_pressed)
    eb:SetScript("OnEnterPressed", editbox_on_enter_pressed)
    eb:SetScript("OnEditFocusGained", editbox_on_focus_gained)
    if is_read_only then
        eb:SetScript("OnTextChanged", function(self, userInput)
            if userInput then self:SetText(self.old_text or "") end
        end)
    end
    if label_text and label_text ~= "" then
        local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        label:SetText(label_text)
        label:SetPoint("LEFT", eb, "LEFT", -157, 0)
        eb.Label = label
    end
    return eb
end

-- ==============================
-- Settings
-- ==============================
dodo._optionRegistry = {}

---@param path string "카테고리" 또는 "카테고리.섹션헤더"
---@param buildFn fun(category: table)
---@param order number
function dodo.RegisterOption(path, buildFn, order)
    table.insert(dodo._optionRegistry, { path = path, build = buildFn, order = order })
end


local Formatters = {
    ["Percent"]  = function(v) return string_format("%d%%", math_floor((v or 0) * 100 + 0.5)) end,
    ["Integer"]  = function(v) return tostring(math_floor((v or 0) + 0.5)) end,
    ["Decimal1"] = function(v) return string_format("%.1f", v or 0) end,
    ["Decimal2"] = function(v) return string_format("%.2f", v or 0) end,
}

-- 설정 항목들 사이 섹션 구분 제목 텍스트
function dodo.UI:SettingsSectionHeader(category, text)
    local layout = SettingsPanel:GetLayout(category)
    local init = CreateSettingsListSectionHeaderInitializer(text)
    if layout then layout:AddInitializer(init) end
    return init
end

-- 자유형 커스텀 프레임 삽입 — mixin_ref에 OnLoad/Update/GetExtent 구현해서 전달
function dodo.UI:SettingsAddPreview(category, mixin_ref)
    local layout = SettingsPanel:GetLayout(category)
    if not layout then return end
    local initializer = Settings.CreatePanelInitializer("dodoPreviewTemplate", {})
    initializer.GetExtent = function(self)
        if mixin_ref and type(mixin_ref.GetExtent) == "function" then
            return mixin_ref.GetExtent()
        end
        return 66
    end
    initializer.InitFrame = function(self, frame)
        frame:SetHeight(self:GetExtent())
        if not frame._dodo_init then
            frame._dodo_init = true
            if type(mixin_ref) == "table" then
                Mixin(frame, mixin_ref)
                if frame.OnLoad then frame:OnLoad() end
            end
        end
        if frame.Update then frame:Update() end
    end
    layout:AddInitializer(initializer)
end

-- 자유형 목록 패널 (주문 목록 등) — 여러 모듈이 dodoSettingsPanelListTemplate 프레임을 돌려씀
-- 템플릿 프레임 안에 mixin_ref별 전용 하위 프레임을 만들고, 현재 mixin 것만 표시
---@param mixin_ref table GetExtent() / OnLoad() / Update() 구현 (self = 모듈 전용 하위 프레임)
function dodo.UI:SettingsPanelList(category, mixin_ref)
    local layout = SettingsPanel:GetLayout(category)
    if not layout then return nil end
    local initializer = Settings.CreatePanelInitializer("dodoSettingsPanelListTemplate", {})
    initializer.GetExtent = function()
        return mixin_ref.GetExtent()
    end
    initializer.InitFrame = function(self, frame)
        frame:SetHeight(self:GetExtent())
        frame._dodo_panels = frame._dodo_panels or {}
        for ref, panel in pairs(frame._dodo_panels) do
            panel:SetShown(ref == mixin_ref)
        end
        local panel = frame._dodo_panels[mixin_ref]
        if not panel then
            panel = CreateFrame("Frame", nil, frame)
            panel:SetAllPoints(frame)
            Mixin(panel, mixin_ref)
            frame._dodo_panels[mixin_ref] = panel
            if panel.OnLoad then panel:OnLoad() end
        end
        if panel.Update then panel:Update() end
    end
    layout:AddInitializer(initializer)
    return initializer
end

-- 목록 박스 — 툴팁 나인슬라이스 (배경 SoftBlack 반투명, 테두리 회색) + 컬럼 헤더 + 행 담을 content
-- 박스는 parent 상단에서 top + 헤더 높이만큼 아래, 좌 37 / 우 30 / 하 4 여백 (설정창 목록 기준)
---@param parent Frame
---@param top number 박스 위 영역 높이 (드롭다운 등, 헤더 제외)
---@param columns table { { "주문명", 220 }, { "spellID", 78 }, ... } 헤더 텍스트 / 폭
---@return Frame listBG, Frame content, number[] colX 각 컬럼 헤더 왼쪽 끝 (content 왼쪽 기준 x, 행 내부 정렬용)
local LIST_HEADER_H = 28 -- 컬럼 헤더 높이 (WhoFrameColumnHeaderTemplate)
local _list_col_count = 0
function dodo.UI:CreateListBox(parent, top, columns)
    local listBG = CreateFrame("Frame", nil, parent, "TooltipBackdropTemplate")
    local bg = dodo.Colors.PrimarySoft.SoftBlack
    listBG:SetBackdropColor(bg.r, bg.g, bg.b, 0.5)
    listBG:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
    listBG:SetPoint("TOPLEFT", parent, "TOPLEFT", 37, -top - LIST_HEADER_H)
    listBG:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -30, 4)

    -- 컬럼 헤더 (목록 박스 TOP 바로 위, dodoQOL 99 ETC/PlayerMemo.lua 방식)
    -- WhoFrameColumn_SetWidth가 GetName().."Middle" 전역 조회 → 전역 이름 자동 부여
    local prev
    local colX, x = {}, 2 - 6 -- 첫 헤더 left = listBG +2, content = listBG +6
    for _, col in ipairs(columns or {}) do
        colX[#colX + 1] = x
        x = x + col[2] - 2
        _list_col_count = _list_col_count + 1
        local header = CreateFrame("Button", "dodoListColumn" .. _list_col_count, parent, "WhoFrameColumnHeaderTemplate")
        if prev then
            header:SetPoint("LEFT", prev, "RIGHT", -2, 0)
        else
            header:SetPoint("BOTTOMLEFT", listBG, "TOPLEFT", 2, -2)
        end
        header:SetText(col[1])
        WhoFrameColumn_SetWidth(header, col[2])
        prev = header
    end

    local content = CreateFrame("Frame", nil, parent)
    content:SetPoint("TOPLEFT", listBG, "TOPLEFT", 6, -6)
    content:SetPoint("BOTTOMRIGHT", listBG, "BOTTOMRIGHT", -6, 6)
    content:SetFrameLevel(listBG:GetFrameLevel() + 1)
    return listBG, content, colX
end

-- 탭 전환 가능한 커스텀 미리보기 프레임 — 탭 클릭 시 OnTabSelected(tabIndex) 호출
---@param tabs string[] 탭 레이블 배열 (예: {"기본", "공격대 및 전장"})
---@param mixin_ref table OnLoad / Update / GetExtent / OnTabSelected(tabIndex) 구현
function dodo.UI:SettingsTabbedPreview(category, tabs, mixin_ref)
    local layout = SettingsPanel:GetLayout(category)
    if not layout then return end
    local initializer = Settings.CreatePanelInitializer("dodoTabbedPreviewTemplate", {})
    initializer.GetExtent = function(self)
        if mixin_ref and type(mixin_ref.GetExtent) == "function" then
            return mixin_ref.GetExtent()
        end
        return 100
    end
    initializer.InitFrame = function(self, frame)
        frame:SetHeight(self:GetExtent())
        -- 다른 모듈의 미리보기가 이 프레임을 이미 썼으면 재초기화
        if frame._dodo_mixin ~= mixin_ref then
            frame._dodo_mixin = mixin_ref
            frame._dodo_init  = false
            -- 이전 mixin의 자식 프레임 숨김 (NineSlice 제외)
            for _, child in ipairs({ frame:GetChildren() }) do
                if child ~= frame.NineSlice then
                    child:Hide()
                end
            end
            frame._tabs      = nil
            frame._tab_group = nil
        end
        if not frame._dodo_init then
            frame._dodo_init = true
            -- 탭 동적 생성: 미리보기 레이블 오른쪽부터 좌→우 순서
            frame._tabs = {}
            local prev = frame.PreviewLabel
            for i, label in ipairs(tabs) do
                local tab = CreateFrame("Button", nil, frame, "MinimalTabTemplate")
                tab:SetHeight(30)
                tab:SetPoint("LEFT", prev, "RIGHT", i == 1 and 10 or 0, 0)
                if tab.Text then
                    tab.Text:SetText(label)
                    tab:SetWidth(tab.Text:GetStringWidth() + 20)
                else
                    tab:SetText(label)
                end
                frame._tabs[i] = tab
                prev = tab
            end
            if type(mixin_ref) == "table" then
                Mixin(frame, mixin_ref)
                if frame.OnLoad then frame:OnLoad() end
            end
            if #frame._tabs > 0 then
                local tab_group = CreateRadioButtonGroup()
                tab_group:AddButtons(frame._tabs)
                tab_group:SelectAtIndex(1)
                tab_group:RegisterCallback(ButtonGroupBaseMixin.Event.Selected, function(_, tab, tabIndex)
                    if frame.OnTabSelected then frame:OnTabSelected(tabIndex) end
                    if frame.Update then frame:Update() end
                end, frame)
                EventRegistry:RegisterCallback("Settings.CategoryChanged", function()
                    if frame.OnTabSelected then frame:OnTabSelected(1) end
                    tab_group:SelectAtIndex(1)
                end)
                frame._tab_group = tab_group
            end
        end
        if frame.Update then frame:Update() end
    end
    layout:AddInitializer(initializer)
    return initializer
end

-- 미리보기 Mixin 팩토리 — spec 기반으로 탭 미리보기 Mixin 생성
-- spec.GetExtent  : function() → number        미리보기 총 높이
-- spec.ref        : function(frame)            OnLoad 시 _preview_ref 저장 콜백
-- spec.trigger    : function()                 OnTabSelected 시 predicate 재평가 트리거
-- spec.panels     : { { OnLoad(p,ns), Update(p,ns) }, ... }  탭 순서대로 패널 정의
function dodo.UI:CreatePreviewMixin(spec)
    local mixin = {}
    mixin.GetExtent = spec.GetExtent or function() return 120 end

    function mixin:OnLoad()
        if spec.ref then spec.ref(self) end
        local ns = self.NineSlice
        self._panels = {}
        for i, pd in ipairs(spec.panels) do
            local p = CreateFrame("Frame", nil, self)
            p:SetAllPoints(ns)
            p:SetShown(i == 1)
            if pd.OnLoad then pd.OnLoad(p, ns) end
            self._panels[i] = p
        end
        self._current_tab = 1
    end

    function mixin:OnTabSelected(tabIndex)
        self._current_tab = tabIndex
        if self._panels then
            for i, p in ipairs(self._panels) do
                p:SetShown(i == tabIndex)
            end
        end
        if spec.trigger then spec.trigger() end
    end

    function mixin:Update()
        if not self._panels then return end
        local tab = self._current_tab or 1
        local pd  = spec.panels[tab]
        if pd and pd.Update then
            pd.Update(self._panels[tab], self.NineSlice)
        end
    end

    return mixin
end

-- 체크박스 — dodoDB[varName]에 bool 저장
---@return table initializer, table setting
function dodo.UI:SettingsCheckbox(category, varName, label, tooltip, default, func)
    local varID = "dodo_" .. varName
    local setting = Settings.GetSetting(varID) or Settings.RegisterAddOnSetting(category, varID, varName, dodoDB, Settings.VarType.Boolean, label, default)
    local initializer = Settings.CreateControlInitializer("dodoCheckboxTemplate", setting, nil, tooltip)
    setting:SetValueChangedCallback(function(_, value)
        if type(func) == "function" then func(value) end
    end)
    local layout = SettingsPanel:GetLayout(category)
    if layout then layout:AddInitializer(initializer) end
    return initializer, setting
end

-- 드롭다운 — dodoDB[varName]에 string 저장, options = { {value, text}, ... }
---@return table setting, table initializer
function dodo.UI:SettingsDropDown(category, varName, label, tooltip, options, default, func)
    local varID = "dodo_" .. varName
    local setting = Settings.GetSetting(varID) or Settings.RegisterAddOnSetting(category, varID, varName, dodoDB, Settings.VarType.String, label, default or options[1].value)
    local function GetOptions()
        local container = Settings.CreateControlTextContainer()
        for _, option in ipairs(options) do container:Add(option.value, option.text or option.label) end
        return container:GetData()
    end
    local initializer = Settings.CreateControlInitializer("dodoDropdownTemplate", setting, GetOptions, tooltip)
    setting:SetValueChangedCallback(function(_, value)
        if type(func) == "function" then func(value) end
    end)
    local layout = SettingsPanel:GetLayout(category)
    if layout then layout:AddInitializer(initializer) end
    return setting, initializer
end

-- 슬라이더 — dodoDB[varName]에 number 저장, formatType: "Decimal1"/"Percent" 등
---@return table initializer, table setting
function dodo.UI:SettingsSlider(category, varName, label, tooltip, min, max, step, default, formatType, func)
    local varID = "dodo_" .. varName
    local setting = Settings.GetSetting(varID) or Settings.RegisterAddOnSetting(category, varID, varName, dodoDB, Settings.VarType.Number, label, default or min or 0)
    local sliderOptions = Settings.CreateSliderOptions(min, max, step)
    sliderOptions:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, Formatters[formatType] or Formatters["Decimal1"])
    local initializer = Settings.CreateControlInitializer("dodoSliderTemplate", setting, sliderOptions, tooltip)
    setting:SetValueChangedCallback(function(_, value)
        if type(func) == "function" then func(value) end
    end)
    local layout = SettingsPanel:GetLayout(category)
    if layout then layout:AddInitializer(initializer) end
    return initializer, setting
end

-- 체크박스+드롭다운 결합 한 행 — CB bool, DD string 각각 별도 DB키로 저장
---@return table cbSetting, table ddSetting, table initializer
function dodo.UI:SettingsCheckboxDropDown(category, varNameCB, varNameDD, label, tooltip, options, defaultCB, defaultDD, func)
    local varID_CB = "dodo_" .. varNameCB
    local varID_DD = "dodo_" .. varNameDD
    local cbSetting = Settings.GetSetting(varID_CB) or Settings.RegisterAddOnSetting(category, varID_CB, varNameCB, dodoDB, Settings.VarType.Boolean, label, defaultCB or false)
    local fallbackValue = (options and options[1]) and options[1].value or ""
    local ddSetting = Settings.GetSetting(varID_DD) or Settings.RegisterAddOnSetting(category, varID_DD, varNameDD, dodoDB, Settings.VarType.String, label, defaultDD or fallbackValue)
    local function GetOptions()
        local container = Settings.CreateControlTextContainer()
        if options then
            for _, option in ipairs(options) do container:Add(option.value, option.text or option.label) end
        end
        return container:GetData()
    end
    local data = { name = label, tooltip = tooltip, cbSetting = cbSetting, dropdownSetting = ddSetting, dropdownOptions = GetOptions, cbLabel = label, cbTooltip = tooltip, dropDownLabel = label, dropDownTooltip = tooltip }
    local initializer = Settings.CreateSettingInitializer("dodoCheckboxDropdownTemplate", data)
    local function OnValueChanged()
        if type(func) == "function" then func(cbSetting:GetValue()) end
    end
    cbSetting:SetValueChangedCallback(OnValueChanged)
    ddSetting:SetValueChangedCallback(OnValueChanged)
    local layout = SettingsPanel:GetLayout(category)
    if layout then layout:AddInitializer(initializer) end
    return cbSetting, ddSetting, initializer
end

-- 체크박스+슬라이더 결합 한 행 — CB bool, Slider number 각각 별도 DB키로 저장
---@return table cbSetting, table sliderSetting, table initializer
function dodo.UI:SettingsCheckboxSlider(category, varNameCB, varNameSlider, label, tooltip, min, max, step, defaultCB, defaultSlider, formatType, func)
    local varID_CB = "dodo_" .. varNameCB
    local varID_Slider = "dodo_" .. varNameSlider
    local cbSetting = Settings.GetSetting(varID_CB) or Settings.RegisterAddOnSetting(category, varID_CB, varNameCB, dodoDB, Settings.VarType.Boolean, label, defaultCB or false)
    local sliderSetting = Settings.GetSetting(varID_Slider) or Settings.RegisterAddOnSetting(category, varID_Slider, varNameSlider, dodoDB, Settings.VarType.Number, label, tonumber(defaultSlider) or min)
    local sliderOptions = Settings.CreateSliderOptions(min, max, step)
    sliderOptions:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, Formatters[formatType] or Formatters["Percent"])
    local data = { name = label, tooltip = tooltip, cbLabel = label, cbTooltip = tooltip, sliderLabel = label, sliderTooltip = tooltip, cbSetting = cbSetting, sliderSetting = sliderSetting, sliderOptions = sliderOptions }
    local initializer = Settings.CreateSettingInitializer("dodoCheckboxSliderTemplate", data)
    local function OnValueChanged()
        if type(func) == "function" then func(cbSetting:GetValue()) end
    end
    cbSetting:SetValueChangedCallback(OnValueChanged)
    sliderSetting:SetValueChangedCallback(OnValueChanged)
    local layout = SettingsPanel:GetLayout(category)
    if layout then layout:AddInitializer(initializer) end
    return cbSetting, sliderSetting, initializer
end

-- 색상 선택 행 — dodoDB[varName]에 "rrggbbaa" hex string 저장
---@return table setting, table initializer
function dodo.UI:SettingsColorRow(category, varName, label, tooltip, default, func)
    local varID = "dodo_" .. varName
    local setting = Settings.GetSetting(varID) or Settings.RegisterAddOnSetting(category, varID, varName, dodoDB, Settings.VarType.String, label, default or "ffffffff")
    local initializer = Settings.CreateControlInitializer("dodoColorRowTemplate", setting, nil, tooltip)
    setting:SetValueChangedCallback(function(_, value)
        if type(func) == "function" then func(value) end
    end)
    local layout = SettingsPanel:GetLayout(category)
    if layout then layout:AddInitializer(initializer) end
    return setting, initializer
end

-- ==============================
-- [섹션 5] 멀티드롭다운
-- ==============================
dodoMultiDropDownMixin = {}

local function multi_dd_sel_text(selections)
    if #selections == 0 then return "없음" end
    return nil
end

local function multi_dd_cb_init(frame)
    frame.leftTexture1:SetPoint("LEFT", frame, "LEFT", 4, 0)
end

function dodoMultiDropDownMixin:Init(initializer)
    local data = initializer.data
    if not self.Dropdown then
        local lbl = self:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        lbl:SetPoint("LEFT",  self, "LEFT",   37, 0)
        lbl:SetPoint("RIGHT", self, "CENTER", -85, 0)
        lbl:SetJustifyH("LEFT")
        self.Label = lbl
        local dd = CreateFrame("DropdownButton", nil, self, "WowStyle2DropdownTemplate")
        dd:SetSize(220, 25)
        dd:SetPoint("LEFT", self, "CENTER", -48, 0)
        dd:SetSelectionText(multi_dd_sel_text)
        self.Dropdown = dd
    end
    self.Label:SetText(data.label)
    local lbl, tt = data.label, data.tooltip
    self.Dropdown:SetScript("OnEnter", function(s)
        SettingsTooltip:SetOwner(s, "ANCHOR_RIGHT", -10, 0)
        Settings.InitTooltip(lbl, tt)
        SettingsTooltip:Show()
    end)
    self.Dropdown:SetScript("OnLeave", function() SettingsTooltip:Hide() end)
    local items = data.items
    local func  = data.func
    local mode  = data.mode
    self.Dropdown:SetupMenu(function(dropdown, rootDescription)
        for _, item in ipairs(items) do
            if mode == "action" then
                local cb = rootDescription:CreateCheckbox(
                    item.text,
                    function() return false end,
                    function()
                        if type(item.onClick) == "function" then item.onClick() end
                    end
                )
                cb:AddInitializer(multi_dd_cb_init)
            else
                local key = item.key
                local def = item.default  -- nil이면 기존 동작(nil → true), false/true이면 해당 기본값 사용
                local function get_val()
                    local v = dodoDB and dodoDB[key]
                    if v == nil then return def ~= false end
                    return v ~= false
                end
                local cb = rootDescription:CreateCheckbox(
                    item.text,
                    get_val,
                    function()
                        local new_val = not get_val()
                        if dodoDB then dodoDB[key] = new_val end
                        if type(func) == "function" then func(key, new_val) end
                    end
                )
                cb:AddInitializer(multi_dd_cb_init)
            end
        end
    end)

end

-- 멀티 체크박스 드롭다운 — items = { {text, key, default?}, ... }, 항목별 bool을 dodoDB[key]에 저장
function dodo.UI:SettingsMultiDropDown(category, label, items, func, tooltip)
    local data = { label = label, tooltip = tooltip, items = items, func = func }
    local init = Settings.CreatePanelInitializer("dodoMultiDropDownTemplate", data)
    local layout = SettingsPanel:GetLayout(category)
    if layout then layout:AddInitializer(init) end
    return init
end

-- 액션 드롭다운 — items = { {text, onClick}, ... }, 선택 시 onClick() 실행 (DB 저장 없음)
function dodo.UI:SettingsActionDropDown(category, label, items, tooltip)
    local data = { label = label, tooltip = tooltip, items = items, mode = "action" }
    local init = Settings.CreatePanelInitializer("dodoMultiDropDownTemplate", data)
    local layout = SettingsPanel:GetLayout(category)
    if layout then layout:AddInitializer(init) end
    return init
end

-- 버튼 — label은 버튼 왼쪽 설명 텍스트, text는 버튼 위에 표시될 텍스트
function dodo.UI:SettingsButton(category, label, text, on_click_func, tooltip)
    local layout = SettingsPanel:GetLayout(category)
    if not layout or not CreateSettingsButtonInitializer then return end
    local init = CreateSettingsButtonInitializer(label, text, on_click_func, tooltip, false)
    layout:AddInitializer(init)
    return init
end

-- 아이콘 드롭다운 버튼 생성 (UIPanelIconDropdownButtonTemplate)
-- 작은 아이콘(16×16) 형태로 클릭 시 menuSetupFn으로 정의한 메뉴 팝업
---@return Button
function dodo.UI:CreateIconDropdownButton(parent, name, menuSetupFn)
    local btn = CreateFrame("DropdownButton", name, parent, "UIPanelIconDropdownButtonTemplate")
    btn:SetSize(16, 16)
    btn:SetupMenu(menuSetupFn)
    return btn
end

-- 우클릭 컨텍스트 메뉴 등록 — generator(owner, rootDescription) (SetupMenu와 동일한 형식)
-- title 지정 시 맨 위에 노란색 제목(CreateTitle, 기본 NORMAL_FONT_COLOR) 자동 추가 (블리자드 유닛메뉴와 동일, 구분선 없음)
-- generator 안에서 새 섹션 제목(root:CreateTitle) 앞에 root:CreateDivider() 로 구분선, sub = root:CreateButton(text) 로 하위메뉴 구성
-- 좌클릭 등 기존 OnClick은 그대로 유지 (HookScript)
local function build_context_menu(owner, root)
    local title = owner._dodoContextMenuTitle
    if title then root:CreateTitle(title) end
    owner._dodoContextMenu(owner, root)
end

local function on_context_menu_click(self, button)
    if button == "RightButton" then
        MenuUtil.CreateContextMenu(self, build_context_menu)
    end
end

function dodo.UI:SetRightClickMenu(frame, generator, title)
    frame._dodoContextMenu = generator
    frame._dodoContextMenuTitle = title
    if frame._dodoContextMenuHooked then return end
    frame._dodoContextMenuHooked = true
    frame:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    frame:HookScript("OnClick", on_context_menu_click)
end

-- 트래커·프레임 헤더에 설정 드롭다운 버튼 추가
-- anchor 생략 시 header.MinimizeButton 기준으로 배치
---@return Button
function dodo.UI:AddHeaderSettingsButton(header, name, tooltipText, menuSetupFn, anchor)
    if header.dodoSettingsBtn then return header.dodoSettingsBtn end
    local btn = dodo.UI:CreateIconDropdownButton(header, name, menuSetupFn)
    btn:SetPoint("RIGHT", anchor or header.MinimizeButton, "LEFT", -10, 0)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(tooltipText, 1, 1, 1)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    header.dodoSettingsBtn = btn
    return btn
end

-- FriendsFrame 하단 탭 추가
-- PanelTabButtonTemplate의 L/R 텍스처 합이 72px이라 SetWidth/TabResize로 축소 불가,
-- Left/Middle/Right를 직접 재설정해 텍스트 너비에 맞게 줄임
---@param label string 탭 표시 텍스트
---@param tab_id number 탭 ID (기존 탭 수 + 1)
---@param lw number? Left 텍스처 너비 (기본 35)
---@param rw number? Right 텍스처 너비 (기본 37)
---@return Button
function dodo.UI:AddFriendsFrameTab(label, tab_id, lw, rw)
    local tab = CreateFrame("Button", "FriendsFrameTab"..tab_id, FriendsFrame, "FriendsFrameTabTemplate")
    tab:SetID(tab_id)
    tab:SetText(label)
    PanelTemplates_SetNumTabs(FriendsFrame, tab_id)
    local tw = tab.Text:GetStringWidth()
    lw, rw = lw or 34, rw or 37
    tab.Left:SetWidth(lw)
    tab.Right:SetWidth(rw)
    tab.Middle:SetWidth(tw + 4)
    tab:SetWidth(lw + tw + 4 + rw)
    -- LeftHighlight/RightHighlight는 Left/Right에 앵커+useAtlasSize라 따로 재설정
    if tab.LeftHighlight then tab.LeftHighlight:SetWidth(lw) end
    if tab.RightHighlight then tab.RightHighlight:SetWidth(rw) end
    return tab
end

-- ==============================
-- 유닛 우클릭 메뉴 "dodo" 공용 섹션
-- ==============================
-- 각 모듈이 dodo.UI:RegisterUnitMenu(fn) 으로 등록 → 메뉴가 열릴 때 구분선 + "dodo" 제목 아래 등록 순서(TOC 로드 순서)대로 fn(root, contextData) 호출
local unit_menu_entries = {}
local UNIT_MENU_TAGS = { "MENU_UNIT_SELF", "MENU_UNIT_PLAYER", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER", "MENU_UNIT_ENEMY_PLAYER" }

local function unit_menu_handler(_, root, contextData)
    local unit = contextData and contextData.unit
    if not unit or not UnitIsPlayer(unit) then return end
    root:CreateDivider()
    root:CreateTitle("dodo")
    for i = 1, #unit_menu_entries do
        unit_menu_entries[i](root, contextData)
    end
end

---@param fn fun(root: table, contextData: table)
function dodo.UI:RegisterUnitMenu(fn)
    if #unit_menu_entries == 0 then
        for i = 1, #UNIT_MENU_TAGS do
            Menu.ModifyMenu(UNIT_MENU_TAGS[i], unit_menu_handler)
        end
    end
    unit_menu_entries[#unit_menu_entries + 1] = fn
end
