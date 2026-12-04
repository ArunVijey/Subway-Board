"""Accessibility audit of the screen on the emulator, as TalkBack and Switch
Access see it (the same tree uiautomator reads).

  python -I -X utf8 tool/a11y/audit.py [name]

Flags, for the app's own nodes:
  UNLABELLED  something you can tap, hold or tick with nothing to read out
  SMALL       a control (button, switch, field...) under 48 x 48 dp (Material and Android's minimum)
Prints every actionable node with its label, so the reading order can be
checked against the screen. Emulator only; never run against the phone.
"""

import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

ADB = r"C:\Users\labbh\AppData\Local\Android\Sdk\platform-tools\adb.exe"
DEVICE = "emulator-5554"
PKG = "com.arunvijey.subwayboard.preview"
MIN_DP = 48
CONTROLS = {"Button", "ImageButton", "CheckBox", "Switch", "RadioButton", "SeekBar", "EditText", "ToggleButton"}


def adb(*a: str) -> str:
    return subprocess.run([ADB, "-s", DEVICE, *a], capture_output=True, text=True, encoding="utf-8").stdout


def tree() -> ET.Element:
    for _ in range(3):
        adb("shell", "uiautomator", "dump", "/sdcard/a11y.xml")
        raw = adb("shell", "cat", "/sdcard/a11y.xml")
        if "<hierarchy" in raw:
            return ET.fromstring(raw[raw.index("<") :])
        time.sleep(1)
    sys.exit("no accessibility tree (is the screen locked?)")


def label(n: ET.Element) -> str:
    # TalkBack reads a field's hint too.
    parts = (n.get("content-desc", ""), n.get("text", ""), n.get("hint", ""))
    return " / ".join(x for x in parts if x).replace("\n", " / ")


def labelled_inside(n: ET.Element) -> bool:
    return any(label(c) for c in n.iter("node"))


def main() -> None:
    name = sys.argv[1] if len(sys.argv) > 1 else "screen"
    density = int(re.search(r"(\d+)", adb("shell", "wm", "density")).group(1)) / 160
    min_px = MIN_DP * density - 2  # rounding
    problems = 0
    print(f"== {name}")
    root = tree()
    sw, sh = map(int, re.findall(r"\d+", root.find("node").get("bounds"))[2:])
    for n in root.iter("node"):
        if n.get("package") != PKG:
            continue
        # Flutter's nodes don't report clickable to uiautomator on newer
        # Android; what TalkBack stops on is focusable, and controls carry
        # their widget class.
        cls = n.get("class", "").rsplit(".", 1)[-1]
        control = cls in CONTROLS or n.get("checkable") == "true"
        if n.get("focusable") != "true" and not control:
            continue
        acts = [cls]
        x1, y1, x2, y2 = map(int, re.findall(r"\d+", n.get("bounds", "[0,0][0,0]")))
        w, h = x2 - x1, y2 - y1
        if w <= 0 or h <= 0:
            continue
        flags = []
        if not labelled_inside(n):
            flags.append("UNLABELLED")
        # Cut off by the screen's edge (a chip scrolled half out of view) is
        # not small.
        # A sliver under 16 dp is a chip scrolled almost out of its row.
        clipped = x1 <= 0 or x2 >= sw or y1 <= 0 or y2 >= sh or min(w, h) < 16 * density
        if control and (w < min_px or h < min_px) and not clipped:
            flags.append(f"SMALL {w / density:.0f}x{h / density:.0f}dp")
        problems += bool(flags)
        what = label(n) or "(" + ", ".join(label(c) for c in n.iter("node") if label(c))[:60] + ")"
        print(f"  {'!! ' + ' '.join(flags) + '  ' if flags else '   '}{what[:110]}  [{','.join(acts)}] @{x1},{y1}")
    print(f"  -> {problems} problem(s)")


if __name__ == "__main__":
    main()
