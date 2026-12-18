---@diagnostic disable: lowercase-global, undefined-field, undefined-global
local dodo = _G.dodo
dodoDB = dodoDB or {}

dodo.QOL_DEFAULTS = {
    enableQOL             = true,
    useCameraTilt         = true,  cameraAngle          = 0.65,
    useCameraMaxZoom      = true,  cameraMaxZoom        = 2.6,
    useChatbubbleFont     = true,  chatbubbleFontPath   = "Fonts\\2002.TTF",
    useChatbubbleFontSize = true,  chatbubbleFontSize   = 10,
    enableExpFilter       = true,
    enableFrameOption     = true,  frameScale_th        = 0.8,
    useInsDifficultyFrame = true,
    enableColorPicker     = true,
    enableMacro           = true,
    useDeleteNow          = true,
    useFriends            = true,
    enableMerchant        = true,
    enableAuctionQuickSearch = true,
    enableKeystoneModule  = true,
    useKeyRoll            = true,
    useCinematicSkip      = true,
    useQuickBobber        = true,
    useTeleport           = true,
    useTalentLoadoutOrder = true,
    enableLFGTimer        = true,
    useWorldMapCoords     = true,
    enableWorldMapIcon    = true,
    enablePortalHUD       = true,
    enablePortalRoom      = true,
    useWowheadLink       = true,
    enableCharacterFrame  = true,
    useBrowseGroup        = true,  usePartyClass        = true,  enableQuickselect     = true,
    enableGossipID        = true,  enableGossipAutoSelect = true, enableKeystoneLindormi = true,
    enableEJAchievements  = true,  enableEJID           = true,
    enablePlayerMemo      = true,
    enableSkyriding       = true,
    enableGCD             = true,  gcdIconSize          = 40,  gcdSpellCount = 5,  gcdTimeout = 15,  gcdSpacing = 1,
    enableEquipSet        = true,
    enableToken           = true,
    autoAccept            = false,  autoAcceptShiftSkip  = true,
    autoTurnIn            = false,  autoTurnInShiftSkip  = true,
}

-- 마스터(enableQOL) + 기능 토글 모두 켜져 있는지 (기본 true 토글 공용 판정)
function dodo.QOLIsEnabled(key)
    return dodoDB ~= nil and dodoDB.enableQOL ~= false and dodoDB[key] ~= false
end

-- 마스터 토글 변경 시 모든 기능 재적용 (꺼지면 각 기능이 이벤트/훅/표시 해제)
local function qol_update_module_state()
    local on = dodo.QOLIsEnabled
    if dodo.ToggleCharacterFrame then dodo.ToggleCharacterFrame(on("enableCharacterFrame")) end
    if dodo.InsDifficultyUI then dodo.InsDifficultyUI() end
    if dodo.KeystoneTimerUpdateVisual then dodo.KeystoneTimerUpdateVisual() end
    if dodo.InsertKeystoneUpdateVisual then dodo.InsertKeystoneUpdateVisual() end
    if dodo.UpdateKeystoneModuleState then dodo.UpdateKeystoneModuleState() end
    if dodo.ReadyCheckTimerUpdateVisual then dodo.ReadyCheckTimerUpdateVisual() end
    if dodo.CinematicSkipUpdateVisual then dodo.CinematicSkipUpdateVisual() end
    if dodo.BrowseGroup then dodo.BrowseGroup() end
    if dodo.PartyClass then dodo.PartyClass() end
    if dodo.QuickSelectUpdate then dodo.QuickSelectUpdate() end
    if dodo.GossipFrame and dodo.GossipFrame.UpdateID then dodo.GossipFrame.UpdateID() end
    if dodo.GossipFrame and dodo.GossipFrame.UpdateKeystoneLindormi then dodo.GossipFrame.UpdateKeystoneLindormi() end
    if dodo.CollapseUpdateVisual then dodo.CollapseUpdateVisual() end
    if dodo.EJAchievements and dodo.EJAchievements.SetEnabled then dodo.EJAchievements.SetEnabled(on("enableEJAchievements")) end
    if dodo.EJID and dodo.EJID.SetEnabled then dodo.EJID.SetEnabled(on("enableEJID")) end
    if dodo.EquipSetUpdateVisual then dodo.EquipSetUpdateVisual() end
    if dodo.CameraTilt then dodo.CameraTilt() end
    if dodo.CameraMaxZoom then dodo.CameraMaxZoom() end
    if dodo.ChatBubble then dodo.ChatBubble() end
    if dodo.UpdateColorPicker then dodo.UpdateColorPicker(on("enableColorPicker")) end
    if dodo.DeleteNowHooks then dodo.DeleteNowHooks(on("useDeleteNow")) end
    if dodo.FrameScale then dodo.FrameScale() end
    if dodo.RefreshFriends then dodo.RefreshFriends() end
    if dodo.ToggleMacroEnhancement then dodo.ToggleMacroEnhancement() end
    if dodo.QuickBobber then dodo.QuickBobber() end
    if dodo.ESCTeleportFrame then dodo.ESCTeleportFrame() end
    if dodo.TalentLoadoutOrderUpdateVisual then dodo.TalentLoadoutOrderUpdateVisual() end
    if dodo.UpdateLFGTimer then dodo.UpdateLFGTimer() end
    if dodo.WorldMapIconUpdateVisual then dodo.WorldMapIconUpdateVisual() end
    if dodo.PortalHUDUpdateVisual then dodo.PortalHUDUpdateVisual() end
    if dodo.PortalRoomUpdateVisual then dodo.PortalRoomUpdateVisual() end
    if dodo.WowheadLink then dodo.WowheadLink() end
    if dodo.SkyridingUpdateVisual then dodo.SkyridingUpdateVisual() end
    if dodo.AuctionQuickSearchUpdateVisual then dodo.AuctionQuickSearchUpdateVisual() end
    if dodo.GCDUpdateVisual then dodo.GCDUpdateVisual() end
end

dodo.RegisterOption("편의기능", function(category)
    local D = dodo.QOL_DEFAULTS
    local sub = {}
    local function T(v) if v then sub[#sub+1] = v end return v end

    local _, master = dodo.UI:SettingsCheckbox(category, "enableQOL", "편의기능 모듈",
        "편의기능 모듈을 활성화합니다.",
        D.enableQOL, function(val)
            if dodoDB then dodoDB.enableQOL = val end
            qol_update_module_state()
        end)

    -- 캐릭터 정보
    T(dodo.UI:SettingsSectionHeader(category, "캐릭터 정보"))
    T(dodo.UI:SettingsCheckbox(category, "enableCharacterFrame", "아이템 레벨 및 마법부여",
        "캐릭터창과 가방에 아이템 레벨, 마법부여, 보석 정보를 표시합니다.",
        D.enableCharacterFrame, dodo.ToggleCharacterFrame))

    -- 쐐기돌
    T(dodo.UI:SettingsSectionHeader(category, "쐐기돌"))
    T(dodo.UI:SettingsCheckbox(category, "useInsDifficultyFrame", "인스턴스 난이도",
        "인스턴스 난이도 선택 패널을 표시합니다.",
        D.useInsDifficultyFrame, function()
            if dodo.InsDifficultyUI then dodo.InsDifficultyUI() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "enableKeystoneTimer", "쐐기 타이머 개선",
        "+2/+3 쐐기돌 타이머와 죽음으로 잃은 시간을 표시하고, 퍼센트를 소수점까지 표시합니다.\n\n전투 중에는 끌어온 몹의 병력 합과 예상 합계를 퍼센트 뒤에 표시합니다.",
        true, function(val)
            if dodoDB then
                dodoDB.enableKeystoneTimer = val
                dodoDB.useKeystoneTimerBarStyle = val
                dodoDB.useKeystoneTimerPercent = val
                dodoDB.useKeystoneTimerTick = val
                dodoDB.useKeystoneTimerDeath = val
                dodoDB.useKeystoneTimerPull = val
            end
            if dodo.KeystoneTimerUpdateVisual then dodo.KeystoneTimerUpdateVisual() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "enableChallengesAutoInsert", "쐐기돌 자동 삽입",
        "쐐기돌을 자동으로 슬롯에 삽입합니다.",
        true, function(val)
            if dodoDB then dodoDB.enableChallengesAutoInsert = val end
            if dodo.InsertKeystoneUpdateVisual then dodo.InsertKeystoneUpdateVisual() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "enableKeystoneModule", "쐐기돌 목록 표시",
        "파티 내 쐐기돌 목록 패널을 표시합니다.",
        D.enableKeystoneModule, function()
            if dodo.UpdateKeystoneModuleState then dodo.UpdateKeystoneModuleState() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "useKeyRoll", "쐐기돌 굴림 알림",
        "던전 클리어 후 쐐기돌을 굴리라는 알림을 보냅니다.",
        D.useKeyRoll, nil))
    T(dodo.UI:SettingsCheckbox(category, "enableReadyCheckTimer", "전투준비 타이머",
        "전투 준비 확인 시, 남은 시간 바를 표시합니다.",
        true, function(val)
            if dodoDB then dodoDB.enableReadyCheckTimer = val end
            if dodo.ReadyCheckTimerUpdateVisual then dodo.ReadyCheckTimerUpdateVisual() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "useCinematicSkip", "시네마틱 건너뛰기",
        "쐐기 중, 시네마틱을 자동으로 건너뜁니다.",
        D.useCinematicSkip, function()
            if dodo.CinematicSkipUpdateVisual then dodo.CinematicSkipUpdateVisual() end
        end))

    -- 파티모집창
    T(dodo.UI:SettingsSectionHeader(category, "파티모집창"))
    T(dodo.UI:SettingsCheckbox(category, "useBrowseGroup", "파티 탐색하기 버튼",
        "파티 탐색하기 / 파티로 돌아가기 버튼을 표시합니다.", D.useBrowseGroup, dodo.BrowseGroup))
    T(dodo.UI:SettingsCheckbox(category, "usePartyClass", "파티 직업 및 유틸",
        "파티찾기창에서 파티원 및 유틸 현황을 확인할 수 있습니다.", D.usePartyClass, dodo.PartyClass))
    T(dodo.UI:SettingsCheckbox(category, "enableQuickselect", "파티만들기 빠른선택",
    "파티 만들기 창에서 던전 빠른선택 버튼을 표시합니다.", D.enableQuickselect, dodo.QuickSelectUpdate))

    -- NPC 대화창
    T(dodo.UI:SettingsSectionHeader(category, "NPC 대화창"))
    T(dodo.UI:SettingsCheckbox(category, "enableGossipID", "NPC ID 표시",
        "NPC 대화창 선택지·퀘스트에 ID를 표시합니다.", D.enableGossipID, dodo.GossipFrame.UpdateID))
    T(dodo.UI:SettingsCheckbox(category, "enableGossipAutoSelect", "NPC 자동 선택",
        "M+ 던전 버프 NPC 대화를 자동으로 선택합니다.", D.enableGossipAutoSelect, nil))
    T(dodo.UI:SettingsCheckbox(category, "enableKeystoneLindormi", "린도르미 현재돌",
        "린도르미 NPC 대화창에 보유 쐐기돌 정보를 표시합니다.", D.enableKeystoneLindormi, dodo.GossipFrame.UpdateKeystoneLindormi))

        -- 목표 추적기
    T(dodo.UI:SettingsSectionHeader(category, "목표 추적기"))
    T(dodo.UI:SettingsCheckbox(category, "enableCollapse", "인스턴스 자동 접기",
        "인스턴스 진입 시 퀘스트 목록을 자동으로 접습니다.",
        true, function(val)
            if dodoDB then dodoDB.enableCollapse = val end
            if dodo.CollapseUpdateVisual then dodo.CollapseUpdateVisual() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "autoAccept", "퀘스트 자동 수락",
        "퀘스트를 자동으로 수락합니다. Shift 키를 누르면 건너뜁니다. (단일 퀘스트만, 여러 개일 경우 수동 선택)",
        D.autoAccept, nil))
    T(dodo.UI:SettingsCheckbox(category, "autoTurnIn", "퀘스트 자동 완료",
        "보상 선택지가 없는 퀘스트를 자동으로 완료합니다. Shift 키를 누르면 건너뜁니다.",
        D.autoTurnIn, nil))
    -- 블리자드 "대상과 상호작용" 단축키 행과 동일 방식 (Bindings.xml의 CLICK 바인딩)
    do
        local action = "CLICK dodo_QuestItemHotkeyBtn:LeftButton"
        local bindingIndex = C_KeyBindings.GetBindingIndex(action)
        local layout = SettingsPanel:GetLayout(category)
        if layout and bindingIndex and bindingIndex > 0 then
            local init = CreateKeybindingEntryInitializer(bindingIndex, true)
            init:AddSearchTags("퀘스트 아이템 사용")
            layout:AddInitializer(init)
        end
    end

    -- 모험안내서
    T(dodo.UI:SettingsSectionHeader(category, "모험안내서"))
    T(dodo.UI:SettingsCheckbox(category, "enableEJAchievements", "업적 탭 활성화",
        "모험 안내서에 업적 탭을 추가합니다.", D.enableEJAchievements, function() end))
    T(dodo.UI:SettingsCheckbox(category, "enableEJID", "ID 표시",
        "모험 안내서에 우두머리와 능력의 ID를 표시합니다.", D.enableEJID,
        function() dodo.EJID.SetEnabled(dodo.QOLIsEnabled("enableEJID")) end))

    -- 가방
    T(dodo.UI:SettingsSectionHeader(category, "가방"))
    T(dodo.UI:SettingsCheckbox(category, "enableEquipSet", "장비 프리셋 아이콘 표시",
        "장비 프리셋에 등록된 아이템 위에 아이콘을 표시합니다.",
        D.enableEquipSet, function()
            if dodo.EquipSetUpdateVisual then dodo.EquipSetUpdateVisual() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "enableToken", "토큰 시세",
        "가방을 열 때, 현재 와우 토큰 시세를 표시합니다.",
        D.enableToken, nil))

    -- 편의기능
    T(dodo.UI:SettingsSectionHeader(category, "편의기능"))
    local _cb1, _sl1, _init1 = dodo.UI:SettingsCheckboxSlider(category, "useCameraTilt", "cameraAngle",
        "상하 시점 조절", "카메라의 상하 시점을 조절합니다.",
        0.3, 1.0, 0.05, D.useCameraTilt, D.cameraAngle, "Decimalplaces",
        function() if dodo.CameraTilt then dodo.CameraTilt() end end)
    T(_init1)
    local _cb2, _sl2, _init2 = dodo.UI:SettingsCheckboxSlider(category, "useCameraMaxZoom", "cameraMaxZoom",
        "최대 줌", "카메라 줌아웃 최대 거리를 조정합니다.",
        1.0, 2.6, 0.1, D.useCameraMaxZoom, D.cameraMaxZoom, "Decimal1",
        function() if dodo.CameraMaxZoom then dodo.CameraMaxZoom() end end)
    T(_init2)
    local _cb3, _dd3, _init3 = dodo.UI:SettingsCheckboxDropDown(category, "useChatbubbleFont", "chatbubbleFontPath",
        "말풍선 글꼴", "말풍선 글꼴을 변경합니다.",
        dodo.chatbubbleFontTable, D.useChatbubbleFont, D.chatbubbleFontPath,
        function() if dodo.ChatBubble then dodo.ChatBubble() end end)
    T(_init3)
    local _cb4, _sl4, _init4 = dodo.UI:SettingsCheckboxSlider(category, "useChatbubbleFontSize", "chatbubbleFontSize",
        "말풍선 글꼴 크기", "말풍선 글꼴 크기를 조정합니다.",
        8, 20, 1, D.useChatbubbleFontSize, D.chatbubbleFontSize, "Integer",
        function() if dodo.ChatBubble then dodo.ChatBubble() end end)
    T(_init4)
    T(dodo.UI:SettingsCheckbox(category, "enableColorPicker", "색상 선택기 개선",
        "색상 선택기에 팔레트, 수치 입력 칸을 추가합니다.",
        D.enableColorPicker, function(checked)
            if dodo.UpdateColorPicker then dodo.UpdateColorPicker(checked) end
        end))
    T(dodo.UI:SettingsCheckbox(category, "useDeleteNow", "아이템 파괴 간소화",
    "아이템 파괴 확인창에서 '지금파괴' 입력을 간소화 합니다.",
        D.useDeleteNow, function(val)
            if dodo.DeleteNowHooks then dodo.DeleteNowHooks(val) end
        end))
    local _cb5, _sl5, _init5 = dodo.UI:SettingsCheckboxSlider(category, "enableFrameOption", "frameScale_th",
        "말머리 크기 변경", "대화 말머리 프레임 크기를 조정합니다.",
        0.5, 1.5, 0.1, D.enableFrameOption, D.frameScale_th, "Decimalplaces",
        function() if dodo.FrameScale then dodo.FrameScale() end end)
    T(_init5)
    T(dodo.UI:SettingsCheckbox(category, "useFriends", "친구창 개선",
        "친구 목록에 클래스 색상 및 추가 정보를 표시합니다.",
        D.useFriends, function()
            if dodo.RefreshFriends then dodo.RefreshFriends() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "enableMacro", "매크로창 개선",
        "매크로 창 크기를 확장하고 아이콘 검색창 및 원클릭 매크로 생성 패널을 추가합니다.",
        D.enableMacro, function()
            if dodo.ToggleMacroEnhancement then dodo.ToggleMacroEnhancement() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "enableMerchant", "자동 판매 & 수리",
        "상인 창을 열 때, 잡템 판매 및 장비 자동 수리를 진행합니다.",
        D.enableMerchant, nil))
    T(dodo.UI:SettingsCheckbox(category, "enableAuctionQuickSearch", "경매장 빠른검색",
        "경매장 우측에 인챈트·보석·도핑 아이콘 패널을 표시합니다. 아이콘을 클릭하면 해당 아이템을 검색합니다.",
        D.enableAuctionQuickSearch, function()
            if dodo.AuctionQuickSearchUpdateVisual then dodo.AuctionQuickSearchUpdateVisual() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "enablePlayerMemo", "플레이어 메모",
            "플레이어별 메모를 관리하고, 같은 파티 진입 시 팝업 알림을 표시합니다.\n친구창 하단 '메모'탭에서 사용가능.",
            D.enablePlayerMemo, function(val)
                if dodoDB then dodoDB.enablePlayerMemo = val end
            end))
    T(dodo.UI:SettingsCheckbox(category, "useQuickBobber", "낚시찌 장난감",
        "낚시 아이콘 (전문기술) 옆에 낚시찌 아이템 버튼을 표시합니다.",
        D.useQuickBobber, function()
            if dodo.QuickBobber then dodo.QuickBobber() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "useTeleport", "던전 텔레포트 메뉴",
        "ESC 메뉴에 순간이동 버튼을 표시합니다.",
        D.useTeleport, function()
            if dodo.ESCTeleportFrame then dodo.ESCTeleportFrame() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "useTalentLoadoutOrder", "특성 불러오기 순서 변경",
        "특성 불러오기 드롭다운에서 항목을 끌어서 순서를 바꿉니다. 전문화별로 저장됩니다.",
        D.useTalentLoadoutOrder, function()
            if dodo.TalentLoadoutOrderUpdateVisual then dodo.TalentLoadoutOrderUpdateVisual() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "enableLFGTimer", "던전찾기 타이머",
        "던전찾기 수락창에 남은 시간을 표시합니다.",
        D.enableLFGTimer, function()
            if dodo.UpdateLFGTimer then dodo.UpdateLFGTimer() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "useWorldMapCoords", "월드맵 좌표",
        "월드맵에 커서/플레이어 좌표와 맵 ID를 표시합니다.",
        D.useWorldMapCoords, nil))
    T(dodo.UI:SettingsCheckbox(category, "enableWorldMapIcon", "월드맵 커스텀 아이콘",
        "월드맵에 경매장, 은행 등 커스텀 아이콘을 표시합니다.",
        D.enableWorldMapIcon, function(val)
            if dodo.WorldMapIconUpdateVisual then dodo.WorldMapIconUpdateVisual() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "enablePortalHUD", "차원문 HUD",
        "시간의 길에서 차원문 방향과 위치를 화면에 표시합니다.",
        D.enablePortalHUD, function()
            if dodo.PortalHUDUpdateVisual then dodo.PortalHUDUpdateVisual() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "enablePortalRoom", "차원문의 방 지도",
        "오그리마·스톰윈드 차원문의 방 NPC를 가까이서 대상으로 잡으면 안내 지도를 표시합니다.",
        D.enablePortalRoom, function()
            if dodo.PortalRoomUpdateVisual then dodo.PortalRoomUpdateVisual() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "useWowheadLink","와우헤드 링크",
        "퀘스트,업적 창 하단에 와우헤드 링크 입력창을 표시합니다.",
        D.useWowheadLink, function()
            if dodo.WowheadLink then dodo.WowheadLink() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "enableSkyriding", "하늘비행 HUD",
        "하늘비행 중 속도 바와 정수 충전 현황을 표시합니다.",
        D.enableSkyriding, function(val)
            if dodoDB then dodoDB.enableSkyriding = val end
            if dodo.SkyridingUpdateVisual then dodo.SkyridingUpdateVisual() end
        end))
    T(dodo.UI:SettingsCheckbox(category, "enableGCD", "주문시전 기록",
        "최근 사용한 주문/아이템 아이콘을 표시합니다.\n크기, 개수, 위치 등은 편집모드에서 변경합니다.",
        D.enableGCD, function()
            if dodo.GCDUpdateVisual then dodo.GCDUpdateVisual() end
        end))

    local function _shown() return master:GetValue() end
    for _, w in ipairs(sub) do if w.AddShownPredicate then w:AddShownPredicate(_shown) end end
end, 9010)

--[[ Didnt use
    T(dodo.UI:SettingsCheckbox(category, "enableExpFilter", "확장팩 필터",
        "경매장/주문 제작창을 열 때 자동으로 현재 확장팩 필터를 적용합니다.",
        D.enableExpFilter, function(val)
            if dodo.UpdateExpFilter then dodo.UpdateExpFilter(val) end
        end))
]]