"""Check all synthetic --interruptions rows without using the Swift detector or forecast.

Intervals below are hand-worked expectations in minutes relative to midnight
on the wake date. These May presets have no clock changes. Never read a diary.
"""
import csv
from functools import lru_cache
from math import cos, floor, pi
from statistics import median
import sys

from check_peaks import advance


REGULAR = (-60, 420)
LATE = (185, 420)
SHORT = (300, 420)
ZERO = "zero"
MISSING = "missing"
SOURCES = ("diary", "under15", "under60")
SCENARIOS = {
    "ordinary": (REGULAR, REGULAR, REGULAR),
    # Either diary is compatible with the same activity and step records.
    "interruption": (REGULAR, LATE, REGULAR),
    "lateBed": (LATE, LATE, REGULAR),
    "eveningDesk": (REGULAR, REGULAR, (-195, 420)),
    "morningDesk": (REGULAR, REGULAR, (-60, 540)),
    "shortNight": (SHORT, ZERO, SHORT),
    "moving": (REGULAR, ZERO, ZERO),
    "allNighter": (ZERO, ZERO, ZERO),
    "unknown": (REGULAR, MISSING, MISSING),
}


def clock(minute):
    return f"{minute // 60 % 24:02d}:{minute % 60:02d}"


def run(level, minutes, asleep):
    for _ in range(minutes):
        level = advance(level, asleep)
    return level


# Advance 60 undisturbed nights to approximate the stable pre-bed state.
ONSET = 8.0
for _ in range(60):
    ONSET = run(run(ONSET, 480, True), 960, False)


def peak(level, wake, bedtime, phase):
    # The angle repeats after 1440 minutes. Keep sampling through midnight.
    values = {}
    for minute in range(wake, bedtime + 1, 5):
        angle = pi * (minute / 60 - phase) / 12
        values[minute] = level + 2.5*cos(angle) - 0.5 - 0.5*cos(2*angle + pi/2)
        level = run(level, 5, False)
    t = max(values, key=values.get)
    return t, values[t]


@lru_cache(None)
def expected(last, count):
    nights = [REGULAR] * (15 - count) + [last] * count
    bed, rise = map(clock, last) if isinstance(last, tuple) else ("", "")
    row = [bed, rise, str(nights.count(ZERO)), str(nights.count(MISSING))]
    if last == MISSING and count == 14:
        return row + [""] * 5
    balance = 0
    for item in nights[-14:]:
        if item != MISSING:
            duration = 0 if item == ZERO else item[1] - item[0]
            balance = min(3360, max(0, balance + 480 - duration))

    recorded = [n for n in nights if isinstance(n, tuple)][-14:]
    if len(recorded) < 5:
        recorded = [REGULAR]

    def middle(values):
        # Positive clock coordinates after framing around noon, halves round up.
        return floor(median(values) + 0.5)

    onset = middle(a for a, _ in recorded)
    usual = middle(b for _, b in recorded)
    mid = middle((a + b) // 2 for a, b in recorded)
    phase = 16.8 + (mid - 180)/60
    level = ONSET
    cursor = -14*1440 - 60
    for offset, item in enumerate(nights, -14):
        if item == ZERO:
            continue
        a, b = (usual - 480, usual) if item == MISSING else item
        level = run(level, offset*1440 + a - cursor, False)
        level = run(level, b - a, True)
        cursor = offset*1440 + b
    wake = last[1] if isinstance(last, tuple) else usual
    level = run(level, wake - cursor, False)
    t, score = peak(level, wake, 1440 + onset, phase)
    _, reference = peak(run(ONSET, 480, True), usual, usual + 960, phase)
    fraction = min(105, max(0, 100*(score - 1)/(reference - 1)))
    return row + [str(balance), clock(onset), clock(usual), fraction, clock(t)]


def audit(lines):
    if not __debug__:
        raise SystemExit("Run without -O to enable checks.")
    todo = {(s, str(n), rule) for s in SCENARIOS for n in (1, 7, 14) for rule in SOURCES}
    rows = csv.reader(line for line in lines if not line.startswith("#"))
    assert next(rows) == ("scenario,repeats,source,bed,rise,zero_nights,missing_nights,"
                          "debt_min,usual_bed,usual_wake,peak_pct,peak_time").split(",")
    errors = []
    for row in rows:
        key = tuple(row[:3])
        assert len(row) == 12 and key in todo, row
        todo.remove(key)
        scenario, n, rule = key
        target = expected(SCENARIOS[scenario][SOURCES.index(rule)], int(n))
        assert row[3:10] == target[:7] and row[11] == target[8], (key, row, target)
        if target[7] == "":
            assert row[10] == "", key
        else:
            errors.append(abs(float(row[10]) - target[7]))
            assert errors[-1] < 0.00051, (key, row[10], target[7])
    assert not todo, todo
    print(f"Verified 81 histories, {len(errors)} peak times and {81-len(errors)} empty forecasts.")
    print(f"Largest absolute peak difference: {max(errors):.6f} percentage points.")


if __name__ == "__main__":
    audit(sys.stdin)
