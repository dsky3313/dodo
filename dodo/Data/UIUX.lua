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
local C_DurationUtil = C_DurationUtil
local C_Spell = C_Spell
local CreateFrame = CreateFrame
local CreateMinimalSliderFormatter = CreateMinimalSliderFormatter
local CreateSettingsListSectionHeaderInitializer = CreateSettingsListSectionHeaderInitializer
local GetTime = GetTime
local ipairs = ipairs
local IsLoggedIn = IsLoggedIn
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local MinimalSliderWithSteppersMixin = MinimalSliderWithSteppersMixin
local pcall = pcall
local setmetatable = setmetatable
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

-- ==============================
-- UI 요소
-- ==============================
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
    local initializer = Settings.CreatePanelInitializer("dodoTabbedPreviewHostTemplate", {})
    initializer.GetExtent = function(self)
        if mixin_ref and type(mixin_ref.GetExtent) == "function" then
            return mixin_ref.GetExtent()
        end
        return 100
    end
    local view -- 이 미리보기 전용 프레임. 한 번만 만들고, 설정창이 주는 행 프레임으로 옮겨 붙임
    initializer.InitFrame = function(self, frame)
        frame:SetHeight(self:GetExtent())
        -- 이 행을 쓰던 다른 모듈의 미리보기 숨김
        local old = frame._dodo_view
        if old and old ~= view and old:GetParent() == frame then old:Hide() end

        local is_new = not view
        if is_new then
            view = CreateFrame("Frame", nil, frame, "dodoTabbedPreviewTemplate")
        elseif view:GetParent() ~= frame then
            view:SetParent(frame)
        end
        frame._dodo_view = view
        view:ClearAllPoints()
        view:SetAllPoints(frame)

        if is_new then
            -- 탭 동적 생성: 미리보기 레이블 오른쪽부터 좌→우 순서
            view._tabs = {}
            local prev = view.PreviewLabel
            for i, label in ipairs(tabs) do
                local tab = CreateFrame("Button", nil, view, "MinimalTabTemplate")
                tab:SetHeight(30)
                tab:SetPoint("LEFT", prev, "RIGHT", i == 1 and 10 or 0, 0)
                if tab.Text then
                    tab.Text:SetText(label)
                    tab:SetWidth(tab.Text:GetStringWidth() + 20)
                else
                    tab:SetText(label)
                end
                view._tabs[i] = tab
                prev = tab
            end
            if type(mixin_ref) == "table" then
                Mixin(view, mixin_ref)
                if view.OnLoad then view:OnLoad() end
            end
            if #view._tabs > 0 then
                local tab_group = CreateRadioButtonGroup()
                tab_group:AddButtons(view._tabs)
                tab_group:SelectAtIndex(1)
                tab_group:RegisterCallback(ButtonGroupBaseMixin.Event.Selected, function(_, tab, tabIndex)
                    if view.OnTabSelected then view:OnTabSelected(tabIndex) end
                    if view.Update then view:Update() end
                end, view)
                EventRegistry:RegisterCallback("Settings.CategoryChanged", function()
                    if view.OnTabSelected then view:OnTabSelected(1) end
                    tab_group:SelectAtIndex(1)
                end, view)
                view._tab_group = tab_group
            end
        end
        view:Show()
        if view.Update then view:Update() end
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
    self.Dropdown:SetupMenu(function(dropdown, rootDescription)
        for _, item in ipairs(items) do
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

-- ==============================
-- EncounterBar: 블리자드 우두머리 타이머 바 모양 (아이콘 + 바 + 스파크 + 글자, LEM 앵커 포함)
-- ==============================
-- 사용: local eb = dodo.UI:EncounterBar({
--     group = { key="EncounterDungeonBar", label="던전 바",   -- 같은 key 면 앵커 하나를 공유
--               default = { point="TOP", relativePoint="TOP", xOfs=0, yOfs=-200 } },
--     bars = { { id="a", name="이름", spell=123, fallback_icon=134400, color=dodo.Colors..., dur=15,
--                preview_text="15", preview_value=0.6,
--                preview=true, preview_name="이름", preview_rank=1, -- 편집모드 미리보기 (rank 클수록 위)
--                tick={ atlas="widgetstatusbar-bordertick", height=50, y=-2, remain=35 } } }, -- 선택: 눈금
--     on_build = function(eb) end,                           -- 선택: 바 생성 직후
-- })
-- 배치: 위에서 아래로, 남은 시간이 많은 것부터. id 는 핸들마다 따로
-- eb:Start(id, seconds, total)  타이머 바 (남은 시간 표시)
-- eb:SetCount(id, n, total)     카운트 바 (n/total, 부드럽게 채움)
-- eb:SetInfo(id, name, icon, color)  칸 내용 교체
-- eb:Hide(id)                   id 생략 시 이 핸들의 바 전부
-- eb:GetBarSize()               폭, 높이, 아이콘 배율
local ENC_BAR_W, ENC_BAR_H, ENC_ICON_W, ENC_GAP = 300, 34, 34, 2
local ENC_ICON_FALLBACK = 134400

local ENC_VISIBLE = 5 -- 앵커(편집모드 상자) 높이(칸 수). 더 많으면 아래로 넘쳐 쌓임

local EncounterBarMixin = {}
local enc_groups = {}  -- key -> 묶음 { list = 모든 바, handles, anchor, driver, tail }
local enc_pending = {}

local function enc_set_icon(b)
    local def = b.def
    b.icon:SetTexture((def.spell and C_Spell.GetSpellTexture(def.spell)) or def.fallback_icon or ENC_ICON_FALLBACK)
    if def.name_from_spell and def.spell then -- 이름을 주문 이름으로 (조회 실패 시 def.name 유지)
        local spell_name = C_Spell.GetSpellName(def.spell)
        if spell_name then b.name:SetText(spell_name) end
    end
end

-- 묶음 배치: 앵커 위쪽부터 아래로. 남은 시간이 많은 것이 위, 적은 것이 아래
-- group.tail(y): 마지막 바 아래 위치를 받아 외부 프레임(은신 오라 컨테이너)을 이어 붙임
local function enc_compare(a, b)
    local ka, kb = a.preview_rank or a.end_time, b.preview_rank or b.end_time
    if ka == kb then return a.seq < b.seq end
    return ka > kb
end

local enc_stack = {} -- 정렬용 재사용 테이블

local function enc_relayout(group)
    local count = 0
    for i = 1, #group.list do
        local b = group.list[i]
        if b.root:IsShown() then
            count = count + 1
            enc_stack[count] = b
        end
    end
    for i = #enc_stack, count + 1, -1 do enc_stack[i] = nil end
    table.sort(enc_stack, enc_compare)
    local y = 0
    for i = 1, count do
        local root = enc_stack[i].root
        root:ClearAllPoints()
        root:SetPoint("TOPLEFT", group.anchor, "TOPLEFT", 0, y)
        y = y - (root:GetHeight() + ENC_GAP)
    end
    if group.tail then group.tail(y) end
end

-- 편집모드 "우두머리 능력"의 크기 / 아이콘 크기 / 막대 가로 길이를 그대로 따라감 (값 * 0.01)
local function enc_read_setting(setting)
    local ok, v = pcall(EncounterTimeline.GetSettingValue, EncounterTimeline, setting)
    v = ok and tonumber(v) or nil
    if v and v > 0 then return v * 0.01 end
end

local function enc_sync_size(group)
    local S = Enum.EditModeEncounterEventsSetting
    if not (EncounterTimeline and EncounterTimeline.GetSettingValue and S) then return end
    local overall = enc_read_setting(S.OverallSize) or 1
    local icon    = enc_read_setting(S.IconSize) or 1
    local width   = enc_read_setting(S.BarWidth) or 1
    local n = ENC_VISIBLE
    local h = ENC_BAR_H * math_max(1, icon)
    -- 블리자드 바는 아이콘 왼쪽에 역할 표시 칸(34 + 간격 2, 아이콘 배율 적용)을 비워 둠 → 보이는 폭을 맞춤
    local w = ENC_BAR_W * width - (ENC_ICON_W + 2) * icon
    group.anchor:SetScale(overall)
    group.anchor:SetSize(w, h * n + ENC_GAP * (n - 1))
    for i = 1, #group.list do
        local b = group.list[i]
        b.icon_frame:SetScale(icon)
        b.root:SetSize(w, h)
    end
end

-- 남은 시간 seconds 중 def.tick.remain 초 지점 (바 왼쪽 끝 = 전체 시간)
local function enc_place_tick(group, b, seconds)
    local t, tk = b.tick, b.def.tick
    if not t then return end
    if tk.remain and tk.remain > 0 and seconds and tk.remain < seconds then
        t:ClearAllPoints()
        t:SetPoint("CENTER", b.bar, "LEFT", b.bar:GetWidth() * tk.remain / seconds, tk.y or 0)
        t:Show()
    else
        t:Hide()
    end
end

local function enc_hide_bar(group, b)
    b.end_time = 0
    b.total = 0
    b.preview_rank = nil
    b.fade:Stop()
    b.root:Hide()
    enc_relayout(group)
end

local function enc_show_bar(group, b)
    if not b.root:IsShown() then
        enc_sync_size(group)
        b.root:Show()
        enc_relayout(group)
    end
end

-- 타이머 바 갱신 (활성 타이머가 있는 동안만 OnUpdate)
local function enc_on_update(driver)
    local group = driver.group
    local now = GetTime()
    local active = false
    for i = 1, #group.list do
        local b = group.list[i]
        if b.end_time > 0 then
            local remain = b.end_time - now
            if remain <= 0 then
                enc_hide_bar(group, b)
            else
                active = true
                -- 표시 값이 바뀔 때만 갱신 (1초 미만은 0.1초 단위, 음수 키로 구분)
                local shown = remain < 1 and -math_floor(remain * 10 + 0.5) or math_floor(remain + 0.5)
                if shown ~= b.shown then
                    b.shown = shown
                    if remain < 1 then
                        b.text:SetFormattedText("%.1f", remain)
                    else
                        b.text:SetFormattedText("%d", shown)
                    end
                end
            end
        end
    end
    if not active then driver:SetScript("OnUpdate", nil) end
end

local function enc_fade_finished(self)
    self:GetParent():SetAlpha(1)
end

-- 바 모양(아이콘 + 마스크 + 테두리 + 바 + 배경 + 스파크 + 글자)을 root 안에 그려 b 에 담는다
local function enc_skin(b, root, color)
    local icon_frame = CreateFrame("Frame", nil, root)
    icon_frame:SetSize(ENC_ICON_W, ENC_ICON_W)
    icon_frame:SetPoint("LEFT", root, "LEFT", 0, 0)
    b.icon_frame = icon_frame
    b.icon = icon_frame:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints(icon_frame)
    local mask = icon_frame:CreateMaskTexture()
    mask:SetAtlas("UI-HUD-CoolDownManager-Mask")
    mask:SetPoint("TOPLEFT", icon_frame, "TOPLEFT", 0, -1)
    mask:SetPoint("BOTTOMRIGHT", icon_frame, "BOTTOMRIGHT", 0, 0)
    b.icon:AddMaskTexture(mask)
    local border = icon_frame:CreateTexture(nil, "OVERLAY")
    border:SetAtlas("UI-HUD-CoolDownManager-IconOverlay")
    border:SetPoint("TOPLEFT", icon_frame, "TOPLEFT", -7, 6)
    border:SetPoint("BOTTOMRIGHT", icon_frame, "BOTTOMRIGHT", 7, -7)

    local bar = CreateFrame("StatusBar", nil, root)
    bar:SetHeight(26)
    bar:SetPoint("LEFT", icon_frame, "RIGHT", 4, 0)
    bar:SetPoint("RIGHT", root, "RIGHT", -4, 0)
    bar:SetStatusBarTexture("UI-HUD-CoolDownManager-Bar")
    if color then bar:SetStatusBarColor(color.r, color.g, color.b) end
    b.bar = bar

    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAtlas("UI-HUD-CoolDownManager-Bar-BG")
    bg:SetHeight(36)
    bg:SetPoint("LEFT", bar, "LEFT", -2, -2)
    bg:SetPoint("RIGHT", bar, "RIGHT", 6, -2)

    b.spark = bar:CreateTexture(nil, "OVERLAY")
    b.spark:SetAtlas("UI-HUD-CoolDownManager-Bar-Pip", true)
    b.spark:SetBlendMode("ADD")
    b.spark:SetPoint("CENTER", bar:GetStatusBarTexture(), "RIGHT", 0, 0)

    b.text = bar:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.text:SetPoint("RIGHT", bar, "RIGHT", -5, 0)
    b.text:SetJustifyH("LEFT")
    b.name = bar:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.name:SetPoint("TOP")
    b.name:SetPoint("BOTTOM")
    b.name:SetPoint("LEFT", bar, "LEFT", 5, 0)
    b.name:SetPoint("RIGHT", b.text, "LEFT", -10, 0)
    b.name:SetJustifyH("LEFT")
    b.name:SetJustifyV("MIDDLE")
    b.name:SetWordWrap(false)
end

local function enc_build_bar(group, def)
    local b = { def = def, end_time = 0, total = 0 }

    local root = CreateFrame("Frame", nil, group.anchor)
    root:SetSize(ENC_BAR_W, ENC_BAR_H)
    root:SetFrameStrata("LOW") -- LEM 선택 하이라이트가 바 위로 보이도록
    root:EnableMouse(false)
    root:Hide()
    b.root = root

    enc_skin(b, root, def.color)
    b.name:SetText(def.name or "")
    if def.tick then
        b.tick = b.bar:CreateTexture(nil, "OVERLAY", nil, 7)
        b.tick:SetAtlas(def.tick.atlas, true)
        if def.tick.height then b.tick:SetHeight(def.tick.height) end
        b.tick:Hide()
    end

    -- 등장: 0.3초 알파 페이드인 (블리자드 showAnimationDuration)
    b.fade = root:CreateAnimationGroup()
    local a = b.fade:CreateAnimation("Alpha")
    a:SetFromAlpha(0)
    a:SetToAlpha(1)
    a:SetDuration(0.3)
    a:SetSmoothing("IN")
    b.fade:SetScript("OnFinished", enc_fade_finished)
    return b
end

local function enc_build_group(group)
    local info = group.info
    local LEM = LibStub("LibEditMode")
    local dp = info.default
    local sv = dodoDB.editMode and dodoDB.editMode[info.key]
    local pt = (sv and sv.point) and sv or dp

    local anchor = CreateFrame("Frame", "dodoEditMode" .. info.key, UIParent)
    anchor:SetSize(ENC_BAR_W, ENC_BAR_H)
    anchor:SetPoint(pt.point, UIParent, pt.relativePoint or pt.point, pt.xOfs or 0, pt.yOfs or 0)
    group.anchor = anchor
    group.driver = CreateFrame("Frame")
    group.driver.group = group

    LEM:AddFrame(anchor, function(_, _, p, x, y)
        dodoDB.editMode = dodoDB.editMode or {}
        dodoDB.editMode[info.key] = { point = p, relativeTo = "UIParent", relativePoint = p, xOfs = x, yOfs = y }
    end, { point = pt.point, x = pt.xOfs or 0, y = pt.yOfs or 0 }, info.label)
    LEM:RegisterCallback("enter", function() group.preview(true) end)
    LEM:RegisterCallback("exit", function() group.preview(false) end)
end

-- 핸들(기능 하나)의 바를 묶음에 생성. 핸들마다 id 공간이 따로라 겹치지 않음
local function enc_build_handle(handle)
    local group, spec = handle.group, handle.spec
    if not group.anchor then enc_build_group(group) end
    for i = 1, #spec.bars do
        local def = spec.bars[i]
        local b = enc_build_bar(group, def)
        b.seq = #group.list + 1
        group.list[b.seq] = b
        handle.order[i] = def.id
        handle.bars[def.id] = b
    end
    enc_sync_size(group)
    if spec.on_build then spec.on_build(handle) end
    enc_relayout(group)
    if LibStub("LibEditMode"):IsInEditMode() then group.preview(true) end
end

-- 현재 블리자드 설정을 적용한 바 하나의 크기 (폭, 높이, 아이콘 배율)
function EncounterBarMixin:GetBarSize()
    if not self.group.anchor then return end
    enc_sync_size(self.group)
    local b = self.bars[self.order[1]]
    return b.root:GetWidth(), b.root:GetHeight(), b.icon_frame:GetScale()
end

-- 칸의 이름 / 아이콘(파일 ID) / 색을 바꿈 (내용이 그때그때 다른 바용)
function EncounterBarMixin:SetInfo(id, name, icon, color)
    local b = self.bars[id]
    if not b then return end
    b.def.fallback_icon = icon
    b.name:SetText(name or "")
    if color then b.bar:SetStatusBarColor(color.r, color.g, color.b) end
end

-- 타이머 바: 남은 시간이 줄어드는 바 (seconds 생략 시 def.dur)
-- total 을 주면 그 길이 중 seconds 가 남은 상태로 시작 (이미 떠 있으면 페이드 없이 갱신)
function EncounterBarMixin:Start(id, seconds, total)
    local b = self.bars[id]
    if not b then return end
    seconds = tonumber(seconds) or b.def.dur
    if not seconds or seconds <= 0 then return end
    b.preview_rank = nil
    local refresh = total ~= nil and b.root:IsShown()
    total = math_max(tonumber(total) or seconds, seconds)
    b.root:SetAlpha(1)
    enc_show_bar(self.group, b)
    local dur = b.dur or C_DurationUtil.CreateDuration() -- 바마다 하나를 재사용
    b.dur = dur
    b.shown = nil
    dur:SetTimeFromStart(GetTime() - (total - seconds), total)
    b.end_time = GetTime() + seconds
    b.bar:SetTimerDuration(dur, Enum.StatusBarInterpolation.Immediate, Enum.StatusBarTimerDirection.RemainingTime)
    enc_set_icon(b)
    enc_relayout(self.group) -- 남은 시간이 바뀌었으니 순서 갱신
    enc_place_tick(self.group, b, total)
    b.fade:Stop()
    if not refresh then b.fade:Play() end
    self.group.driver:SetScript("OnUpdate", enc_on_update)
end

-- 카운트 바: n/total 로 채워짐 (값이 바뀔 때 부드럽게 이동)
function EncounterBarMixin:SetCount(id, count, total)
    local b = self.bars[id]
    if not b then return end
    count = tonumber(count) or 0
    total = tonumber(total) or b.total
    if total <= 0 then enc_hide_bar(self.group, b) return end
    local fresh = (not b.root:IsShown()) or total ~= b.total
    b.total = total
    b.end_time = 0
    b.preview_rank = nil
    b.bar:SetMinMaxValues(0, total)
    if fresh then
        b.bar:SetValue(count, Enum.StatusBarInterpolation.Immediate)
    else
        b.bar:SetValue(count, Enum.StatusBarInterpolation.ExponentialEaseOut)
    end
    b.text:SetFormattedText("%d/%d", count, total)
    enc_set_icon(b)
    if not b.root:IsShown() then
        b.root:SetAlpha(1)
        enc_show_bar(self.group, b)
        b.fade:Stop()
        b.fade:Play()
    end
end

-- id 생략 시 이 핸들의 바만 숨김
function EncounterBarMixin:Hide(id)
    if not self.group.anchor then return end
    if id then
        local b = self.bars[id]
        if b then enc_hide_bar(self.group, b) end
    else
        for i = 1, #self.order do enc_hide_bar(self.group, self.bars[self.order[i]]) end
    end
end

local function enc_preview_bar(group, b)
    b.end_time = 0
    b.fade:Stop()
    b.bar:SetMinMaxValues(0, 1)
    b.bar:SetValue(b.def.preview_value or 0.6)
    enc_set_icon(b)
    if b.def.preview_name then b.name:SetText(b.def.preview_name) end
    b.text:SetText(b.def.preview_text or "")
    b.preview_rank = b.def.preview_rank
    enc_place_tick(group, b, b.def.dur)
    b.root:SetAlpha(1)
    b.root:Show()
end

-- 편집모드 미리보기: def.preview 인 바만
local function enc_preview(group, on)
    if not group.anchor then return end
    if not on then
        for i = 1, #group.list do enc_hide_bar(group, group.list[i]) end
        return
    end
    enc_sync_size(group)
    group.driver:SetScript("OnUpdate", nil)
    for i = 1, #group.handles do
        local handle = group.handles[i]
        for j = 1, #handle.order do
            local b = handle.bars[handle.order[j]]
            if b.def.preview then enc_preview_bar(group, b) end
        end
    end
    enc_relayout(group)
end

local enc_events = CreateFrame("Frame")

local function enc_on_login(self)
    for i = 1, #enc_pending do enc_build_handle(enc_pending[i]) end
    enc_pending = {}
    self:UnregisterEvent("PLAYER_LOGIN")
end
enc_events:SetScript("OnEvent", enc_on_login)

-- 바 모양만 필요할 때 (오라 버튼 등 외부에서 만든 프레임): { icon_frame, icon, bar, spark, name, text }
function dodo.UI:EncounterBarSkin(root, color)
    local b = {}
    enc_skin(b, root, color)
    return b
end

---@param spec table
function dodo.UI:EncounterBar(spec)
    local info = spec.group
    local group = enc_groups[info.key]
    if not group then
        group = { info = info, list = {}, handles = {} }
        group.preview = function(on) enc_preview(group, on) end
        enc_groups[info.key] = group
    end
    local handle = setmetatable({ spec = spec, group = group, bars = {}, order = {} }, { __index = EncounterBarMixin })
    group.handles[#group.handles + 1] = handle
    if IsLoggedIn() then
        enc_build_handle(handle)
    else
        enc_pending[#enc_pending + 1] = handle
        enc_events:RegisterEvent("PLAYER_LOGIN")
    end
    return handle
end
