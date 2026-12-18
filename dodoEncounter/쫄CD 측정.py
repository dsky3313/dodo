"""쫄 스킬 타이밍 측정 (전투 로그 → 03 DataTrash.lua 스킬 필드 후보)

사용법:
  python -I "쫄CD 측정.py" <npcID> [로그파일 ...]
  로그를 안 주면 Logs\\WoWCombatLog*.txt 와 Logs\\RaiderIOLogsArchive\\*.txt 전체를 읽음

측정값 (몹 한 마리 = GUID 하나 기준):
  first      몹이 처음 전투에 나온 시각 → 스킬 첫 시전 시작까지 (초)
  cd         같은 몹의 연속 시전 시작 간격 (초)
  castTime   SPELL_CAST_START → SPELL_CAST_SUCCESS (초, 시전형 스킬만)
출력은 스킬별 표본 수와 중앙값/최소/최대, 그리고 DataTrash 에 붙일 수 있는 후보 줄.
표본이 적으면(3개 미만) 후보를 믿지 말고 더 측정할 것.
"""
import glob
import os
import re
import statistics
import sys
from collections import defaultdict
from datetime import datetime

LOG_DIR = r"D:\Program Files\World of Warcraft\_retail_\Logs"
TS_RE = re.compile(r"^(\d+)/(\d+)/(\d+) (\d+):(\d+):(\d+\.\d+)\s+(\w+),(.*)$")
DAMAGE_EVENTS = {"SWING_DAMAGE", "SPELL_DAMAGE", "RANGE_DAMAGE", "SPELL_PERIODIC_DAMAGE",
                 "SWING_MISSED", "SPELL_MISSED", "RANGE_MISSED"}
COMBAT_GAP = 30.0  # 같은 몹의 시전 사이가 이 이상 벌어지면 전투가 끊긴 것으로 보고 first 를 새로 잰다


def parse_ts(m):
    mo, d, y, h, mi, s = m.groups()[:6]
    sec = float(s)
    return datetime(int(y), int(mo), int(d), int(h), int(mi), int(sec)).timestamp() + (sec % 1)


def split_args(rest):
    """따옴표 안의 쉼표는 무시하고 필드를 나눔"""
    out, cur, q = [], [], False
    for ch in rest:
        if ch == '"':
            q = not q
        if ch == "," and not q:
            out.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    out.append("".join(cur))
    return out


def npc_of(guid):
    p = guid.split("-")
    return int(p[5]) if len(p) > 6 and p[0] in ("Creature", "Vehicle") and p[5].isdigit() else None


def read_log(path, npc, mobs):
    key = f"-{npc}-"
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if key not in line:
                continue
            m = TS_RE.match(line.rstrip("\n"))
            if not m:
                continue
            ev = m.group(7)
            a = split_args(m.group(8))
            if len(a) < 9:
                continue
            t = parse_ts(m)
            src, dst = a[0], a[4]
            if ev in DAMAGE_EVENTS:  # 전투 진입 = 이 몹이 관여한 첫 피해/빗나감 이벤트
                for g in (src, dst):
                    if npc_of(g) == npc:
                        mob = mobs[(path, g)]
                        if mob["seen"] is None:
                            mob["seen"] = t
            if npc_of(src) != npc:
                continue
            mob = mobs[(path, src)]
            if ev in ("SPELL_CAST_START", "SPELL_CAST_SUCCESS", "SPELL_CHANNEL_START") and len(a) > 9:
                sid = int(a[8])
                name = a[9].strip('"')
                mob["names"][sid] = name
                mob["events"].append((t, ev, sid))


def analyze(mobs):
    firsts = defaultdict(list)
    cds = defaultdict(list)
    cast_times = defaultdict(list)
    names = {}
    for mob in mobs.values():
        names.update(mob["names"])
        evs = sorted(mob["events"])
        last_start = {}
        pending = {}
        engage = mob["seen"]
        for t, ev, sid in evs:
            if ev in ("SPELL_CAST_START", "SPELL_CHANNEL_START"):
                if sid in last_start and t - last_start[sid] < COMBAT_GAP:
                    cds[sid].append(t - last_start[sid])
                elif engage is not None and t >= engage:
                    firsts[sid].append(t - engage)
                last_start[sid] = t
                pending[sid] = t
            elif ev == "SPELL_CAST_SUCCESS":
                if sid in pending:
                    cast_times[sid].append(t - pending.pop(sid))
                else:
                    # 즉시 시전: 시작 이벤트가 없으므로 성공 시각을 시전 시작으로 삼음
                    if sid in last_start and t - last_start[sid] < COMBAT_GAP:
                        cds[sid].append(t - last_start[sid])
                    elif engage is not None and t >= engage:
                        firsts[sid].append(t - engage)
                    last_start[sid] = t
    return names, firsts, cds, cast_times


def fmt(vals):
    if not vals:
        return "-"
    return f"n={len(vals)} 중앙 {statistics.median(vals):.1f} (최소 {min(vals):.1f} / 최대 {max(vals):.1f})"


def main():
    if len(sys.argv) < 2 or not sys.argv[1].isdigit():
        print(__doc__)
        return 1
    npc = int(sys.argv[1])
    files = sys.argv[2:] or (
        sorted(glob.glob(os.path.join(LOG_DIR, "WoWCombatLog*.txt")))
        + sorted(glob.glob(os.path.join(LOG_DIR, "RaiderIOLogsArchive", "*.txt")))
    )
    mobs = defaultdict(lambda: {"seen": None, "events": [], "names": {}})
    for path in files:
        read_log(path, npc, mobs)
    if not mobs:
        print(f"npc {npc}: 로그에서 이 몹이 나온 기록이 없음 (읽은 파일 {len(files)}개)")
        return 2
    names, firsts, cds, cast_times = analyze(mobs)
    print(f"npc {npc}: 몹 {len(mobs)}마리, 스킬 {len(names)}개 (읽은 파일 {len(files)}개)")
    for sid in sorted(names):
        print(f"\n[{sid}] {names[sid]}")
        print(f"  first    {fmt(firsts[sid])}")
        print(f"  cd       {fmt(cds[sid])}")
        print(f"  castTime {fmt(cast_times[sid])}")
        parts = [f"[{sid}] = {{ -- {names[sid]}"]
        if cast_times[sid]:
            parts.append(f"    castTime = {round(statistics.median(cast_times[sid]), 1):g},")
        if firsts[sid]:
            parts.append(f"    first = {round(statistics.median(firsts[sid]), 1):g},")
        if cds[sid]:
            parts.append(f"    cd = {{ {round(statistics.median(cds[sid]), 1):g} }},")
        parts.append("},")
        print("  후보:\n    " + "\n    ".join(parts))
    return 0


if __name__ == "__main__":
    sys.exit(main())
