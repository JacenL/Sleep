"""Black-box checks for a built sleep-curve executable. Only invented data."""
from collections import Counter
import csv
from datetime import datetime, timedelta, timezone
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory


def run(binary, *args, stdin="", valid=True):
    result = subprocess.run([binary, *args], input=stdin, capture_output=True,
                            text=True, timeout=10)
    if valid:
        assert result.returncode == 0 and not result.stderr, (args, result.stderr)
    else:
        assert result.returncode == 2 and not result.stdout and result.stderr, args
        # A rejected comparison or history should not repeat its ID, path or fields.
        assert "synthetic-private" not in result.stderr and "2008-11" not in result.stderr
    return result.stdout


def curve(output):
    return list(csv.DictReader(line for line in output.splitlines() if not line.startswith("#")))


def check_days(binary):
    days = [
        ("UTC", "2024-02-29", 24),
        ("America/New_York", "2026-03-08", 23),
        ("America/New_York", "2026-11-01", 25),
        ("America/Santiago", "2026-09-06", 23),
        ("Australia/Lord_Howe", "2026-04-05", 24.5),
        ("Australia/Lord_Howe", "2026-10-04", 23.5),
    ]
    for zone, date, hours in days:
        output = run(binary, "--tz", zone, "--day", date, "--need", "8.25")
        assert "N 8.25 h" in output.splitlines()[0]
        rows = curve(output)
        assert len(rows) == hours * 12, (zone, date, len(rows))
        assert all(r["time"].startswith(date) for r in rows)
        times = [datetime.fromisoformat(r["time"].replace("Z", "+00:00")) for r in rows]
        assert all(b - a == timedelta(minutes=5) for a, b in zip(times, times[1:]))
    assert len(curve(run(binary, "--tz", "UTC", "--step", "2.5"))) == 576
    invalid = [
        ("--day", "2026-02-29"), ("--day", "2026-02-31"), ("--day", "2026--01-01"),
        ("--day", "2026-X-01-01"), ("--day", "0000-01-01"),
        ("--tz", "Pacific/Apia", "--day", "2011-12-30"),
        ("--step", "inf"), ("--step", "1e-300"), ("--step", "0.001"),
        ("--step", "-1"), ("--step", "0"), ("--need", "nan"), ("--need", "10.1"),
        ("--need", "6", "--need", "9"), ("--preset", "short", "--history", "synthetic-private"),
    ]
    for args in invalid:
        run(binary, *args, valid=False)
    print(f"Checked six local day lengths, fractional steps and {len(invalid)} invalid option sets.")


def check_histories(binary, path):
    args = ("--history", str(path), "--tz", "UTC")
    run(binary, *args, valid=False)  # Missing file.
    start, end = "2026-04-20T23:00:00Z", "2026-04-21T07:00:00Z"
    pair = f"{start},{end}"
    expected = curve(run(binary, "--tz", "UTC", "--preset", "regular"))
    for data in (pair, "start,end\n" + pair, f"start,end,kind\r\n{pair},asleep",
                 f"start,end,kind,origin\n{pair},asleep,manual",
                 "2026-04-21T04:45:00+05:45,2026-04-21T12:45:00+05:45,inBed,healthKit"):
        path.write_text(data, encoding="utf-8")
        assert curve(run(binary, *args)) == expected
    path.write_text(pair + ",asleep\n2026-04-21T02:00:00Z,2026-04-21T02:10:00Z,awake")
    rows = curve(run(binary, *args))
    assert [r["asleep"] for r in rows[23:27]] == ["1", "0", "0", "1"]
    invalid = [
        "", "start,end\n", "synthetic-private\n" + pair, "start,end,kind\n" + pair,
        f"{pair},awkae", f"{pair},awake,manual", f"{pair},asleep,synthetic-private",
        f"{pair},,manual", f"{pair},asleep,manual,", f"{start},{start}", f"{end},{start}",
        f"2008-11-31T18:00:00Z,{end}", f"{start[:-1]},{end}", f"{start[:-1]}+14:01,{end}",
        f"{start[:-1]}-02:60,{end}", f"{start},{end}trailing", f"{pair}\n\nsynthetic-private",
    ]
    for data in invalid:
        path.write_text(data, encoding="utf-8")
        run(binary, *args, valid=False)
    print(f"Checked equivalent histories, a recorded wake, a missing file and {len(invalid)} malformed histories.")


def check_diary(binary):
    header = "id,diary,diary_bed,diary_rise,phone,phone_bed,phone_rise\n"
    row = ("synthetic-private,interval,2008-11-02T01:30:00-04:00,2008-11-02T01:30:00-05:00,"
           "interval,2008-11-02T05:30:00Z,2008-11-02T06:30:00Z\n")
    report = run(binary, "--compare", stdin=header + row)
    assert "synthetic-private" not in report and "2008-11" not in report
    assert "duration,0.00,0.00,0.00" in report
    for broken in [row + row, row.replace("-04:00", ""), row.replace("11-02", "11-31"),
                   row.replace("-04:00", "-05:00"), row.replace("interval", "zero")]:
        run(binary, "--compare", stdin=header + broken, valid=False)
    print("Checked a repeated local hour with different offsets and five malformed comparisons.")


def check_transitions(binary):
    """Enumerate dates using the installed zoneinfo database, including aliases."""
    from zoneinfo import ZoneInfo, available_timezones

    zones = sorted(z for z in available_timezones()
                   if z not in ("localtime", "Factory") and not z.startswith(("posix/", "right/", "SystemV/")))
    counts = Counter()
    for name in zones:
        zone = ZoneInfo(name)
        first = datetime(2026, 1, 1, tzinfo=zone)
        # Convert local boundaries to UTC before subtracting. Subtracting
        # datetimes in the same zone would always give 24 wall-clock hours.
        boundaries = [(first + timedelta(days=d)).astimezone(timezone.utc) for d in range(366)]
        for start, end in zip(boundaries, boundaries[1:]):
            if end - start == timedelta(days=1):
                continue
            day = start.astimezone(zone).date().isoformat()
            output = run(binary, "--tz", name, "--day", day, "--step", "15")
            rows = curve(output)
            grid = timedelta(minutes=15)
            count, leftover = divmod(end - start, grid)
            assert not leftover and len(rows) == count, (name, day, len(rows), count)
            for i, row in enumerate(rows):
                expected = (start + i * grid).astimezone(zone).isoformat().replace("+00:00", "Z")
                assert row["time"] == expected, (name, day, i, row["time"], expected)
            counts[count] += 1
    assert counts, "No clock changes found. Check the local time-zone database."
    print(f"Scanned 2026 in {len(zones)} zone identifiers. Verified {sum(counts.values())} non-24-hour dates"
          f" and {sum(k * v for k, v in counts.items())} timestamps.")
    print("Day lengths in hours and counts:", {k / 4: counts[k] for k in sorted(counts)})


if __name__ == "__main__":
    if not __debug__ or len(sys.argv) < 2 or sys.argv[2:] not in ([], ["--transitions"]):
        raise SystemExit("Run python3 -B check_cli.py PATH_TO_SLEEP_CURVE [--transitions] without -O.")
    executable = str(Path(sys.argv[1]).resolve(strict=True))
    check_days(executable)
    with TemporaryDirectory() as directory:
        check_histories(executable, Path(directory) / "synthetic-private.csv")
    check_diary(executable)
    if sys.argv[2:]:
        check_transitions(executable)
