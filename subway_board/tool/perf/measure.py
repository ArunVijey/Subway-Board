"""Start-up, memory and battery numbers for Subway Board over adb.

Works on the installed app as it is (release or profile): nothing is
installed, uninstalled or cleared, so the data stays. Results go to
stdout and, as JSON, to --out.

usage:
  python tool/perf/measure.py start   [-s SERIAL] [--pkg PKG] [--runs 10] [--out f.json]
      Cold starts (force-stop, then `am start -W`), then memory (PSS by area)
      on Today 8 s after a launch.
  python tool/perf/measure.py battery-reset [-s SERIAL]
      Clears batterystats, so the next report covers only what follows.
      Unplug the phone (or run `dumpsys battery unplug`) and use it normally.
  python tool/perf/measure.py battery [-s SERIAL] [--pkg PKG] [--out f.json]
      Since the reset: the app's wake locks, alarms, jobs and widget updates.
"""
import argparse
import json
import re
import statistics
import subprocess
import sys
import time

PKG = 'com.arunvijey.subwayboard'


def adb(serial, *a):
    cmd = ['adb'] + (['-s', serial] if serial else []) + list(a)
    return subprocess.run(cmd, capture_output=True, text=True, encoding='utf-8', errors='replace').stdout


def component(serial, pkg):
    out = adb(serial, 'shell', 'cmd', 'package', 'resolve-activity', '--brief', pkg).strip().splitlines()
    return out[-1].strip() if out and '/' in out[-1] else f'{pkg}/{PKG}.MainActivity'


def memory(serial, pkg):
    out = adb(serial, 'shell', 'dumpsys', 'meminfo', pkg)
    res = {}
    m = re.search(r'TOTAL PSS:\s+(\d+)', out) or re.search(r'^\s+TOTAL\s+(\d+)', out, re.M)
    if m:
        res['pss_kb'] = int(m.group(1))
    m = re.search(r'TOTAL RSS:\s+(\d+)', out)
    if m:
        res['rss_kb'] = int(m.group(1))
    # "App Summary": Java Heap, Native Heap, Code, Stack, Graphics, Private Other, System.
    summ = out.split('App Summary', 1)[-1]
    for name in ['Java Heap', 'Native Heap', 'Code', 'Stack', 'Graphics', 'Private Other', 'System']:
        m = re.search(rf'^\s+{name}:\s+(\d+)', summ, re.M)
        if m:
            res[name] = int(m.group(1))
    # The biggest mapped areas (fonts and other files show up as .ttf mmap, .so mmap...).
    areas = {}
    for line in out.split('App Summary', 1)[0].splitlines():
        m = re.match(r'^\s{2,}([A-Za-z.][\w .:/-]*?)\s+(\d+)\s+', line)
        if m and m.group(1).strip() not in ('TOTAL', 'Pss Total', 'Unknown') and not m.group(1).startswith('-'):
            areas[m.group(1).strip()] = int(m.group(2))
    res['areas_kb'] = dict(sorted(areas.items(), key=lambda kv: -kv[1])[:10])
    return res


def cmd_start(a):
    comp = component(a.serial, a.pkg)
    times = []
    for i in range(a.runs):
        adb(a.serial, 'shell', 'am', 'force-stop', a.pkg)
        time.sleep(1.5)
        out = adb(a.serial, 'shell', 'am', 'start', '-W', '-n', comp)
        m = re.search(r'TotalTime:\s+(\d+)', out)
        if m:
            times.append(int(m.group(1)))
            print(f'cold start {i + 1}: {m.group(1)} ms')
        time.sleep(3)
    adb(a.serial, 'shell', 'am', 'force-stop', a.pkg)
    time.sleep(1.5)
    adb(a.serial, 'shell', 'am', 'start', '-W', '-n', comp)
    time.sleep(8)
    mem = memory(a.serial, a.pkg)
    res = {
        'device': adb(a.serial, 'shell', 'getprop', 'ro.product.model').strip(),
        'cold_ms': times,
        'cold_median_ms': statistics.median(times) if times else None,
        'memory': mem,
    }
    print(f"median {res['cold_median_ms']} ms; PSS {mem.get('pss_kb', 0) / 1024:.0f} MB")
    print(json.dumps(mem, indent=1))
    if a.out:
        json.dump(res, open(a.out, 'w'), indent=1)


def cmd_battery_reset(a):
    print(adb(a.serial, 'shell', 'dumpsys', 'batterystats', '--reset').strip())


def cmd_battery(a):
    stats = adb(a.serial, 'shell', 'dumpsys', 'batterystats', '--charged', a.pkg)
    res = {}
    m = re.search(r'Time on battery:\s+(.+?)\s+\(', stats)
    res['on_battery'] = m.group(1) if m else None
    # The app's own section: "  u0aNNN:" up to the next one, holding "Proc <pkg>:".
    sec = ''
    for part in re.split(r'(?m)^(?=  u0a\d+:)', stats):
        if f'Proc {a.pkg}:' in part:
            sec = part.split('\n\n', 1)[0]
    res['uid'] = sec.split(':', 1)[0].strip() if sec else None
    res['section'] = [l.strip() for l in sec.splitlines()[1:]]
    # Partial wake locks are the ones that keep the CPU awake; "realtime" alone held none.
    res['partial_wake_locks'] = [l.strip() for l in sec.splitlines() if 'Wake lock' in l and 'partial' in l]
    m = re.search(r'Total cpu time: u=(\d+)ms s=(\d+)ms', sec)
    res['cpu_ms'] = int(m.group(1)) + int(m.group(2)) if m else None
    alarms = adb(a.serial, 'shell', 'dumpsys', 'alarm')
    m = re.search(rf'{re.escape(a.pkg)} \+(\S+) running, (\d+) wakeups:\n(.*?)(?:\n  \S|\n\n)', alarms, re.S)
    if m:
        res['alarm_running'] = m.group(1)
        res['alarm_wakeups'] = int(m.group(2))
        res['alarm_lines'] = [l.strip() for l in m.group(3).splitlines()]
    jobs = adb(a.serial, 'shell', 'dumpsys', 'jobscheduler')
    res['scheduled_jobs'] = len(re.findall(rf'JOB #\S+: \S+ {re.escape(a.pkg)}/', jobs))
    print(json.dumps(res, indent=1))
    if a.out:
        json.dump(res, open(a.out, 'w'), indent=1)


def main():
    p = argparse.ArgumentParser()
    p.add_argument('what', choices=['start', 'battery-reset', 'battery'])
    p.add_argument('-s', '--serial')
    p.add_argument('--pkg', default=PKG)
    p.add_argument('--runs', type=int, default=10)
    p.add_argument('--out')
    a = p.parse_args()
    {'start': cmd_start, 'battery-reset': cmd_battery_reset, 'battery': cmd_battery}[a.what](a)


if __name__ == '__main__':
    sys.exit(main())
