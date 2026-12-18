# EXBoss → dodoEncounter 데이터 변환 기록

EXBoss 원본 데이터를 dodoEncounter 로 옮기면서 **무엇이 어떻게 바뀌었는지** 정리한 문서입니다. 앞으로 EXBoss 데이터를 다시 가져올 때 이 문서의 대응표와 절차를 따르면 됩니다.

- 작성 시점: 2026-12-02
- 원본 폴더: `AddOns\EXBossData` (데이터), `AddOns\EXBOSS-Locale\koKR.lua` (한글 번역)
- dodo 데이터: `03 DataBoss.lua` (`dodo.Encounter.BossData`), `03 DataTrash.lua` (`dodo.Encounter.TrashData`)
- 수치는 두 폴더의 현재 파일을 읽어서 비교한 값입니다. 사람이 직접 고친 부분은 "수동 변경"으로 따로 적었습니다.

## 0. 파일 대응

| 구분 | EXBoss 원본 | dodo |
|---|---|---|
| 우두머리 이벤트 | `EncounterData.lua` (자동 생성, `maps → bosses → events`) | `03 DataBoss.lua` 의 `events` |
| 우두머리 시전 시간 → 이벤트 규칙 | `FixedTimelineBosses.lua` (`durationRules`) | `03 DataBoss.lua` 의 `rules` |
| 쫄 스킬 타이밍 | `TrashCDData.lua` (`mapID → mobs → spells`) | `03 DataTrash.lua` 의 `spells` |
| 쫄 알림 설정 | `TrashCDPreset.lua` (`mapID → npcID → spellID`) | 스킬 필드로 평탄화 (`enable`, `sound`, `text`) |
| 쫄 몹 식별 특징 | `TrashMobTraits.lua` (`rows[]`, `wmoAreaNamesByID`) | `03 DataTrash.lua` 의 몹 필드 / `dodo.Encounter.TrashWMOAreaNames` |
| 쫄 몹 이름 번역 | `TrashCDLocale.lua` (npcID → 언어별 이름) | 가져오지 않음 (몹 이름은 `--` 주석에 한글로만 표기) |
| 가져오지 않은 파일 | `EncounterWarningRules.lua`, `HealthTextRules.lua`, `Store.lua`, `Factory*.lua` | 해당 기능 없음 |

---

## 1. 우두머리 (Boss)

### 1.1 구조 비교

원본 (`EncounterData.lua`):
```lua
maps = {
  [1762] = {                       -- 던전 인스턴스 ID (dodo 와 같은 키)
    mapName = "诸王之眠", season = "12.1 S2", category = "大秘境", bossOrder = {...},
    bosses = {
      [2139] = {                   -- encounterID
        bossName = "黄金风蛇", bossOrder = 1, journalEncounterID = ..., creatureDisplayID = ...,
        events = {
          [767] = {                -- eventID
            eventID = 767, eventName = "吐金", textLabel = "集合放水",
            eventType = "点名", voiceLabel = "点名", voiceLabelUS = "",
            spellID = 265773, evenSpellID = 265773, castType = "begincast", castDuration = 2,
            channelDuration = nil, firstSeenSec = nil, cdSeriesSec = nil, severity = 1, iconFlags = 0,
          },
        },
      },
    },
  },
}
```

dodo (`03 DataBoss.lua`):
```lua
dodo.Encounter.BossData = {
  [1762] = { -- 왕들의 안식처
    [2139] = { -- 황금 날뱀
      events = {
        { spellID = 265773, role = "Other" },                       -- 황금 뱉기
        { spellID = 265910, role = "Tank", sound = "Tank" },        -- 꼬리 난타
      },
      rules = { { dur = 5, eID = 265773 }, { dur = 25, eID = 265910, seq = 2 } },
    },
  },
}
-- 로드 후 채워짐: boss.instanceID, boss.encounterID
```

### 1.2 바뀐 점

| 항목 | EXBoss | dodo |
|---|---|---|
| 맵 단계 | `maps[mapID]` 에 `mapName/season/category/bossOrder` 포함 | `BossData[instanceID]` 만 사용. 던전명은 `--` 주석 |
| 키 | `mapID` = 인스턴스 ID (**dodo 와 같음**) | 같음 |
| 우두머리 단계 | `bosses[encounterID]` 에 `bossName/bossOrder/journalEncounterID/creatureDisplayID/...` | 키(`encounterID`)만 남기고 이름은 `--` 주석, 나머지 삭제 |
| 이벤트 키 | `events[eventID]` (표) | `events` 배열, 항목은 `spellID` 로 식별 (eventID 는 쓰지 않음: 런타임에 `spellID → eventID` 로 변환) |
| 이벤트 이름 | `eventName`, `textLabel` (중국어) | 삭제. 문구는 `sound` 의 기본 문구 (`06 Text.lua` `SOUND_DEFAULT_TEXT`), 필요하면 `text` |
| 분류 | `eventType` (중국어 5종) + `voiceLabel` (중국어 자유 문구) | **`role`** 4~6종 + **`sound`** 14종으로 **수동 재분류** (아래 1.3) |
| 시전 정보 | `castType`, `castDuration`, `channelDuration`, `firstSeenSec`, `cdSeriesSec`, `severity`, `iconFlags`, `evenSpellID`, `voiceLabelUS` | 전부 삭제 |
| 이벤트 규칙 | `FixedTimelineBosses.lua` 의 `durationRules` (`time`, `eventID`, `sync`, `sequenceGroup`, `sequenceOrder`) | `rules` (`dur`, `eID`, `seq`) (아래 1.4) |
| 트리거 종류 | `trigger = TIME / AI / BLZ`, `aiStateMachine`, `eventActions` | 사용 안 함 (`rules` 가 있으면 AI 방식과 같은 동작) |

### 1.3 `role` / `sound` 는 변환 규칙이 없다 (수동 작업)

원본 `eventType`/`voiceLabel` 과 dodo 의 `role`/`sound` 는 **일대일로 대응하지 않습니다.** 같은 `eventType` 이 여러 `role` 로 갈라졌습니다 (spellID 로 짝지은 191건 기준).

| `eventType` | → `role` 분포 |
|---|---|
| 其他 (기타) | Other 81, Phase 22, Adds 6, Heal 6, Tank 4 |
| 坦克 (탱커) | Tank 16 |
| 治疗 (치유) | Heal 12, Phase 1 |
| 机制 (기믹) | Phase 23, Other 4, Adds 2, Heal 2 |
| 点名 (대상 지정) | Other 8, Heal 2, Adds 1, Tank 1 |

- `voiceLabel` 도 마찬가지입니다. `坦克尖刺 → Tank`(16건)과 `小怪 → Adds`(5건) 정도만 거의 일정하고, 나머지(`无`(없음) 115건 등)는 이벤트마다 직접 정했습니다.
- 따라서 새 이벤트를 가져올 때는 `role`/`sound` 를 **사람이 새로 정해야** 합니다. 원본 `eventType`/`voiceLabel` 은 참고용입니다.
- `sound` 는 `05 Sound.lua` 의 키 14종만 가능합니다. `role` 은 `dodo.EncounterRole` (`Tank` `Heal` `Phase` `Adds` `ETC` `Other`) 입니다.

### 1.4 `rules` 변환

| EXBoss `durationRules` 행 | dodo `rules` 행 |
|---|---|
| `time = 8` | `dur = 8` |
| `eventID = 891` | `eID = <spellID>` (**eventID 가 아니라 spellID**) |
| `sequenceGroup` + `sequenceOrder = 2` | `seq = 2` (같은 `dur` 끼리 순번만 남김, 그룹 이름은 버림) |
| `sync = true` | 삭제 (사용 안 함) |

**주의: `eID` 의 spellID 는 원본의 `spellID` 를 그대로 쓰면 안 됩니다.** 원본 `EncounterData.lua` 의 `spellID` 와 dodo 가 게임에서 확인한 spellID 가 다른 이벤트가 많습니다.

예) 2609(멜리드루사 칠원): EXBoss 이벤트 866 → `spellID = 396044`, dodo `eID = 1307297`.
- 원인은 원본 데이터가 옛 spellID 를 가졌기 때문으로 추정됩니다 (확인한 것은 값이 서로 다르다는 점까지).
- 그래서 dodo 는 게임 안 매크로로 `eventID → spellID` 를 확인한 값을 씁니다 (`03 DataBoss.lua` 맨 위 메모):
  `/run local t={298,299,300,301} for _,id in ipairs(t) do local i=C_EncounterEvents.GetEventInfo(id) print(id.."→"..(i and tostring(i.spellID) or "nil")) end`
- 원본과 dodo 양쪽에 규칙이 있는 우두머리 23개를 비교한 결과입니다.
  - 7개: 시간, 순번, `eID` 모두 동일
  - 11개: `dur`/`seq` 는 같고 `eID`(spellID)만 다름
  - 5개: `dur`/`seq` 도 다름 (2521/2623, 1762/2143, 1762/2142, 2993/3458, 2813/3101). dodo 에서 수동으로 행을 줄이거나 시간을 조정하고 `seq` 를 새로 붙인 것으로 보이며, 어느 쪽이 맞는지는 게임에서 확인해야 합니다.

### 1.5 범위 차이 (작성 시점)

| 항목 | EXBoss | dodo |
|---|---|---|
| 던전/레이드 | 10 (대형 던전 8 + 레이드 2: 2987, 3004) | 10 (같은 ID) |
| 우두머리 | 37 | 37 |
| 이벤트 | 247 | 236 |
| spellID 로 짝지어진 이벤트 | 247 중 197 | 236 중 189 |
| 한쪽에만 있는 이벤트 | 50 (dodo 에 없음) | 47 (원본에 없음) |
| 이벤트 규칙(`rules`) | AI 규칙 28개 우두머리 | 일부만 있음 |

- "한쪽에만 있는 이벤트"는 spellID 가 서로 달라서 같은 이벤트인데도 안 맞는 경우가 많을 것으로 보입니다 (위 1.4 참고). 실제 누락인지는 게임에서 확인해야 합니다.
- 원본에 AI 규칙이 있는데 dodo 에 `rules` 가 없는 우두머리: 2859/3199, 2859/3201, 1877/2124, 1762/2140, 2993/3457 (5개). 이 우두머리들은 아직 가져오지 않았습니다.
- 레이드 우두머리(2987/3379, 3004 의 8명)는 원본에도 AI 규칙이 없고 dodo 에도 `rules` 가 없습니다.

### 1.6 우두머리 import 절차

1. `EncounterData.lua` 에서 `maps[instanceID].bosses[encounterID]` 를 읽는다. 던전명/우두머리명은 한글로 번역해 `--` 주석에 쓴다.
2. 각 이벤트는 `{ spellID = ..., role = ..., sound = ... }` 로 만든다. `spellID` 는 게임 안 매크로로 확인한다 (원본 값 그대로 쓰지 않는다).
3. `role` / `sound` 는 직접 정한다 (1.3). 소리가 필요 없으면 `sound` 를 생략한다.
4. `FixedTimelineBosses.lua` 의 `durationRules` 를 `rules` 로 바꾼다: `time → dur`, `eventID → eID(spellID)`, `sequenceOrder → seq`. `sync`, `sequenceGroup` 은 버린다.

---

## 2. 쫄 (Trash)

### 2.1 구조 비교

원본은 **4개 파일에 같은 몹이 나뉘어** 있었습니다.

```lua
-- TrashCDData.lua : 스킬 타이밍
EXBOSS_TRASH_CD_DATA = { [249] = { mapID = 249, mapName = "诸王之眠", mobs = {
  [133935] = { npcID = 133935, name = "活化守卫", spells = {
    [270003] = { spellID = 270003, name = "压制猛击", nameEN = "", eventType = "其他",
                 castTime = 3.5, targetAPIExists = true, first = 6.8, cd = { 18.4 } } } } } } }

-- TrashCDPreset.lua : 스킬별 알림 설정
EXBOSS_TRASH_CD_PRESET = { [249] = { [133935] = { [270003] = {
  enabled = true, showBunBar = true, showTimerBar = true, showNameplate = true, bossStages = "",
  customName = "注意躲避", countdownText = "注意躲避", countdownEnabled = true,
  castProgressBarEnabled = true, castProgressBarRenameEnabled = true, castProgressBarRenameText = "注意躲避",
  timerBarName = "注意躲避", voice1Enabled = true, voice1Label = "躲避", remark = "" } } } }

-- TrashMobTraits.lua : 몹 식별 특징
EXBOSS_TRASH_MOB_TRAITS = { wmoAreaNamesByID = {...}, rows = {
  { dungeon = "塞塔里斯神庙", npcID = 134364, name = "无信征服者", level = 90, power = 0, boss = "2",
    nonElite = false, spellIDs = { 267763 }, secondarySignature = "...", bossEncounter = true, ... } } }

-- TrashCDLocale.lua : npcID → { enUS, koKR, zhCN ... } 이름
```

dodo 는 **몹 하나를 기준으로 합친 표 하나**입니다.

```lua
dodo.Encounter.TrashData = {
  [1762] = { -- 왕들의 안식처
    [133935] = { -- 살아 움직이는 수호자
      level = 91, power = 1, boss = "1", nonElite = false, isLieutenant = false, hasCreatureFamily = false,
      castTimeSet = "3.5", cannotInterrupt = true, bossCounts = { [1] = 4 }, bossPriorities = { [1] = 130 },
      spells = {
        [270003] = { -- 억제의 강타
          role = "Other", sound = "Frontal", castTime = 3.5, targetAPIExists = true, first = 6.8, cd = { 19 },
        },
      },
    },
  },
}
-- 로드 후 채워짐: mob.instanceID, mob.npcID, spell.spellID
```

### 2.2 키 변환: `mapID` → 인스턴스 ID

원본 쫄 데이터의 키는 **챌린지 모드 mapID** 입니다. dodo 는 `GetInstanceInfo()` 8번째 반환값 (인스턴스 ID) 을 씁니다. 몹의 npcID 가 겹치는 정도로 짝지었습니다 (전부 100% 일치).

| EXBoss mapID | 던전 | dodo instanceID |
|---|---|---|
| 249 | 왕들의 안식처 | 1762 |
| 250 | 세스랄리스 사원 | 1877 |
| 399 | 루비 생명의 웅덩이 | 2521 |
| 584 | 눈부신 골짜기 | 2859 |
| 585 | 공허흉터 투기장 | 2923 |
| 586 | 날로라크의 소굴 | 2825 |
| 587 | 죽음의 골목 | 2813 |
| 588 | 송곳니의 제단 | 2993 |

던전 순서는 `03 DataBoss.lua` 와 같은 순서 (1762, 1877, 2521, 2923, 2825, 2859, 2993, 2813) 입니다.

### 2.3 필드 대응

**몹 (식별 특징 + 스킬 묶음)**

| EXBoss | dodo |
|---|---|
| `TrashCDData` 의 `mapID`, `mapName` | 삭제 (키가 instanceID, 던전명은 `--` 주석) |
| `TrashCDData` 의 몹 `npcID`, `name` | `npcID` 는 키에서 채움, `name` 은 삭제 (`--` 주석에 한글 몹 이름, 이름은 `TrashCDLocale.lua` 의 koKR 사용) |
| `TrashMobTraits.rows[i]` (배열) | `TrashData[instanceID][npcID]` (키가 npcID 인 표) |
| `rows[i].dungeon`, `rows[i].name` | 삭제 (`--` 주석) |
| `level`, `power`, `boss`, `nonElite`, `isLieutenant`, `hasCreatureFamily`, `bossEncounter`, `bossCounts`, `bossPriorities`, `coPresenceNPCIDs`, `mapIDs`, `wmoAreaIDs`, `minimapIDs`, `preCombatChanneling`, `hasCastSpell`, `hasChannelSpell`, `noCastSkill`, `cannotInterrupt`, `castTimeSet`, `channelTimeSet`, `group*` | **그대로** (값도 동일) |
| `wmoAreaNamesByID` | `dodo.Encounter.TrashWMOAreaNames` (같은 모양) |

**스킬 (타이밍)**

| EXBoss `TrashCDData` 스킬 | dodo 스킬 |
|---|---|
| `spellID` | 키에서 채움 (필드는 로드 후 존재) |
| `name` (중국어), `nameEN` | 삭제 (`--` 주석에 한글 스킬명) |
| `eventType` (중국어) | **`role`** (아래 2.4) |
| `castTime`, `channelTime`, `first`, `cd`, `cdMode`, `openingCastOrder`, `targetAPIExists`, `targetExists`, `targetHostile`, `allowPriorityPreviewCastStartVoice`, `muteCastStartVoiceDuringCooldown` | **그대로** (값도 동일, 단 수동 변경 1건: 2.7) |

**알림 설정 (`TrashCDPreset` → 스킬 필드)**

| EXBoss `preset` | dodo |
|---|---|
| `enabled` (`true` 121 / `false` 6 / 없음 12) | `enable` (**`false` 일 때만 기록**, 없으면 켜짐). 원본에서 `true` 가 아니던 18개가 `enable = false` |
| `voice1Enabled` + `voice1Label` | `sound` (아래 2.5). `voice1Enabled = true` 이고 라벨이 대응될 때만 |
| `countdownEnabled` + `countdownText` | `text` (아래 2.6). 기본 문구와 다를 때만 |
| `showNameplate` | 삭제 (이름표 아이콘은 항상 표시) |
| `showBunBar`, `showTimerBar`, `ringEnabled`, `bossStages`, `remark`, `customName`, `timerBarName`, `castProgressBarEnabled`, `castProgressBarRenameEnabled`, `castProgressBarRenameText` | 삭제 (이식하지 않은 기능이거나 값이 비어 있음) |

**삭제한 몹 필드 (원본 `TrashMobTraits` 에만 있고 EXBoss 코드도 읽지 않음)**: `spellIDs`, `spellCount`, `castSpellCount`, `interruptibleSpellCount`, `secondarySignature`, `hasCastSkill`, `hasInterruptFlag`.

### 2.4 `eventType` → `role`

| EXBoss `eventType` | dodo `role` | 개수 |
|---|---|---|
| 其他 (기타) | Other | 53 |
| 点名 (대상 지정) | Other | 13 |
| 点名 (대상 지정) | Heal | 1 (수동 지정) |
| 坦克 (탱커) | Tank | 20 |
| 治疗 (치유) | Heal | 29 |
| 特殊 (특수) | Phase | 23 |

규칙은 `其他`·`点名` → `Other`, `特殊` → `Phase`, `坦克` → `Tank`, `治疗` → `Heal` 입니다 (예외 1건).

### 2.5 `voice1Label` → `sound`

원본 라벨(중국어) → `koKR.lua` 한글 라벨 → dodo `sound`. 아래 표는 **대응한 것**입니다 (`voice1Enabled = true` 일 때만 적용).

| 중국어 | 한글 | `sound` | 개수 |
|---|---|---|---|
| AOE | 광역 | `AOE` | 22 |
| 坦克尖刺 | 탱커 스킬 | `Tank` | 19 |
| 地板 | 피하기 | `Dodge` | 9 |
| 躲圈 | 바닥 피하기 | `Dodge` | 6 |
| 躲头 | 전방 | `Frontal` | 8 |
| 小怪 | 몹 | `Adds` | 7 |
| 打断 | 차단 | `Interrupt` | 2 |
| 分担 | 밟기 | `Soak` | 1 |
| 踩圈 | 밟기 | `Soak` | 1 |
| 中毒 | 독 | `Dispel` | 1 |
| 诅咒 | 저주 | `Dispel` | 1 |
| 魔法 | 마법 | `Dispel` | 1 |
| 进攻驱散 | 적 이로운 효과 해제 | `Dispel` | 1 |
| 躲避 | 피하기 | `Frontal` | 1 (270003: 처음엔 `Dodge`, 수동으로 `Frontal` 변경) |

**대응하지 못한 라벨은 `sound` 를 두지 않고 주석으로 남겼습니다** (`-- sound = ?, -- 미정 (원본 음성 라벨: ...)`, 38개 스킬 / 라벨 18종). 목록은 같은 폴더의 `소리 미대응 목록.md` 에 있습니다. (대상 지정 10, 제어 5, 멀어지기 3, 격노·교체·돌진·보호막 깨기·토템 각 2, 구슬·덫·뒤 잡기·떨구기·모이기·몸을 정하라·보호막·아군 구출·이동·출혈 각 1)

### 2.6 `countdownText` → `text` (한글화 + 보스와 문구 통일)

1. 원본의 중국어 문구를 `EXBOSS-Locale\koKR.lua` 로 한글화했습니다 (예: `准备AOE` → `AOE 준비`, `坦克尖刺` → `탱커 스킬`).
2. 우두머리처럼 `sound` 의 기본 문구(`SOUND_DEFAULT_TEXT`)와 같은 뜻이면 `text` 를 **삭제**했습니다 (56개): `AOE 준비`·`광역` → "광역기", `쫄몹 소환` → "쫄 소환", `탱커 스킬` → "탱커", `피하기` → "바닥 피하기", `전방 조심` → "전방", `지금 차단` → "차단", `밟기` → "바닥 밟기".
3. 설명이 붙은 문구는 앞부분만 기본 문구로 바꿨습니다 (9개): `광역 (독)` → `광역기 (독)`, `탱 (출혈)` → `탱커 (출혈)` 등.
4. 설명이 있는 문구는 그대로 둡니다: `큰 바닥 피하기`, `전방 (회전)`, `해제 (독)`, `마법 해제`, `적 이로운 효과 해제`.
5. `sound` 가 없는 스킬(미정 38개)은 한글 `countdownText` 를 그대로 `text` 로 둡니다. 둘 다 없으면 문구도 나오지 않습니다.

### 2.7 원본과 값이 달라진 곳 (수동 변경)

| 위치 | 원본 | dodo | 비고 |
|---|---|---|---|
| 133935 / 270003 `cd` | `{ 18.4 }` | `{ 19 }` | 게임에서 시전 간격을 재서 수정 (측정값 19.6~21.3초로 흔들림, 추가 표본 필요) |
| 133935 `bossPriorities` | 없음 | `{ [1] = 130 }` | 134158 과 L1 로 구분이 안 되어 먼저 확정하려고 추가 |
| 270003 `sound` | `躲避` → `Dodge` 로 대응 | `Frontal` | 수동 변경 |
| 몹 133943(줄의 수하), 134157 | 있음 | 없음 | 쫄 스킬 데이터에 영향 없음 (스킬 없는 몹) |
| 몹 250478(겨울 돌풍, 2825) | 없음 | 있음 | dodo 에서 추가 |
| `enable = false` 개수 | `enabled` 가 `true` 가 아니던 18개 | 17개 | 1개는 이후 수동 변경 |

### 2.8 범위 차이 (작성 시점)

| 항목 | EXBoss | dodo |
|---|---|---|
| 던전 | 8 | 8 |
| 스킬을 가진 몹 | 69 | 69 |
| 스킬 | 139 | 139 (원본에 없는 스킬/몹의 스킬 없음). 2026-12-18 누락분 3개(373614, 384139, 1307502) 추가해 맞춤 |
| 특징표(`rows` / 몹) | 109 | 108 (스킬 없는 몹 포함) |
| WMO 지역명 | 3 | 3 |

### 2.9 쫄 import 절차

1. `TrashCDData` 의 `mapID` 를 2.2 표로 `instanceID` 로 바꾼다.
2. `TrashMobTraits.rows` 를 npcID 키 표로 바꾸고, 같은 npcID 의 `TrashCDData` 스킬(`spells`)을 합친다. `dungeon`, `name`, 삭제 필드 7개는 버린다.
3. 스킬마다 `eventType` → `role` (2.4), `voice1Label` → `sound` (2.5), `countdownText` → `text` (2.6) 로 바꾸고, `enabled` 가 `true` 가 아니면 `enable = false` 를 **스킬 블록 첫 줄**에 쓴다.
4. 나머지 `TrashCDPreset` 필드(2.3)는 버린다.
5. 몹 이름과 스킬 이름은 `TrashCDLocale.lua` 의 koKR 또는 게임에서 조회한 한글 이름으로 `--` 주석에 쓴다.
6. 2.7 의 수동 변경은 import 후 다시 적용한다 (덮어쓰기 주의).
7. 로드 후 채우는 필드(`instanceID`, `npcID`, `spellID`)는 데이터에 쓰지 않는다 (파일 끝의 채움 반복문이 키에서 채움).

---

## 3. 공통 참고

- dodo 는 데이터 파일 시작에 EmmyLua 클래스(`EncounterBoss`, `EncounterTrashMob` 등)와 별칭(`dodo.EncounterRole`, `dodo.SoundKey`)이 있어, 새 필드를 쓸 때 입력 보조를 받습니다.
- 두 파일 모두 UTF-8 (BOM 포함) 입니다. 스크립트로 수정할 때 첫 줄의 BOM 을 유지하세요.
- 이 문서의 대응표(2.2, 2.4, 2.5)는 필요하면 변환 스크립트로 만들 수 있습니다. 수동 판단이 필요한 부분(보스 `role`/`sound`, 보스 `spellID`, 미정 소리)은 자동화가 어렵습니다.
