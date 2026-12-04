#!/usr/bin/env python3
"""Finds and taps on-screen text on an emulator through Google's Android CLI (`android layout`,
`android input`, `android screen`), for release/rc-check.sh and validation screenshots: a copy of
Ferb's scripts/rc-ui.py, with release/android-cli.sh and android-cli.version, but for `type`.

  rc-ui.py SERIAL has TEXT     exit 0 if TEXT is on screen (exact, else the start of a longer text)
  rc-ui.py SERIAL tap TEXT     tap it, scrolling down up to 6 times to find it; exit 1 if never found
  rc-ui.py SERIAL wait TEXT    wait up to 20 s for TEXT to appear
  rc-ui.py SERIAL gone TEXT    wait up to 30 s for TEXT to go
  rc-ui.py SERIAL dump         print every text on screen
  rc-ui.py SERIAL type TEXT    type TEXT into the focused text field (tap it first), replacing what's there
  rc-ui.py SERIAL key KEY      press a key: back, home, enter… (android input key's names)
  rc-ui.py SERIAL shot FILE    save a screenshot (PNG)

TEXT matches a node's text or its content-desc (an icon's label), on screen only (not scrolled away
or hidden), as uiautomator's dump did. A tap goes through `android input tap` with a text= or desc=
selector when that selector can only reach the node meant. Selectors match any text containing
theirs, whatever the case, and can't hold a comma, so a TEXT with a comma, or contained in another
label on screen ("Notes" in "Used by Notes"), is tapped at the node's centre with adb instead.
Every call passes --no-metrics. The CLI's version is checked once against android-cli.version (a
warning if it differs), unless the caller has (ANDROID_CLI_CHECKED, from release/android-cli.sh).
"""
import json
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))


def android(serial, *args, timeout=90):
    """`android ARGS --device=SERIAL`, without usage data; its output as text."""
    return subprocess.run(["android", "--no-metrics", *args, f"--device={serial}"], capture_output=True, text=True, timeout=timeout)


def check_version():
    if os.environ.get("ANDROID_CLI_CHECKED"):
        return
    pinned = open(os.path.join(HERE, "android-cli.version")).read().strip()
    got = subprocess.run(["android", "--no-metrics", "--version"], capture_output=True, text=True).stdout.strip()
    if got != pinned:
        print(f"Warning: android CLI {got}; the scripts were checked with {pinned}", file=sys.stderr)


def windows(serial):
    """`android layout`'s windows. Just after a tap it may list only the status bar: then ask again."""
    for attempt in range(4):
        out = android(serial, "layout", "--flat").stdout
        listed = json.loads(out[out.index("["):]) if "[" in out else []
        if any(w.get("type") != "SYSTEM" and w.get("content") for w in listed) or attempt == 3:
            return listed
        time.sleep(0.5)


def nodes(serial):
    """The labelled nodes on screen: (label, field, x, y), field "text" or "desc"."""
    found = []
    for window in windows(serial):
        for n in window.get("content", []):
            if n.get("off-screen") or n.get("hidden") or not n.get("center"):
                continue
            x, y = map(int, n["center"].strip("[]").split(","))
            for field, key in (("text", "text"), ("desc", "content-desc")):
                if n.get(key):
                    found.append((n[key], field, x, y))
    return found


def find(found, text):
    """An exact match first ("Connect", not the title "Connect to this computer?"), else the first that starts with TEXT."""
    return next((n for n in found if n[0] == text), None) or next((n for n in found if n[0].startswith(text)), None)


def tap(serial, found, node, text):
    label, field, x, y = node
    # A selector reaches every label containing its text, whatever the case ("ALLOW" finds the title
    # "Allow Ferb to access files…"): use it only when that's this node alone.
    alone = "," not in text and sum(1 for n in found if n[1] == field and text.lower() in n[0].lower()) == 1
    if alone:
        result = android(serial, "input", "tap", "--match=first", "--wait=2000", f"{field}={text}")
        try:
            outcome = json.loads(result.stdout[result.stdout.index("{"):])["results"][0]
            if outcome.get("status") == "success":
                return
        except (ValueError, KeyError, IndexError):
            pass
    subprocess.run(["adb", "-s", serial, "shell", "input", "tap", str(x), str(y)], capture_output=True, timeout=60)


def scroll(serial):
    result = android(serial, "input", "scroll", "--dir=down", "--match=first", "scrollable=true")
    if '"success"' not in result.stdout:
        size = subprocess.run(["adb", "-s", serial, "shell", "wm", "size"], capture_output=True, text=True).stdout
        w, h = (map(int, size.split()[-1].split("x"))) if "x" in size else (1080, 2400)
        subprocess.run(["adb", "-s", serial, "shell", "input", "swipe", str(w // 2), str(h * 3 // 4), str(w // 2), str(h // 4), "300"])
    time.sleep(1)


def main():
    serial, command = sys.argv[1], sys.argv[2]
    text = sys.argv[3] if len(sys.argv) > 3 else ""
    check_version()
    if command == "dump":
        for label, _, _, _ in nodes(serial):
            print(label)
        return 0
    if command == "has":
        return 0 if find(nodes(serial), text) else 1
    if command == "wait":
        for _ in range(20):
            if find(nodes(serial), text):
                return 0
            time.sleep(1)
        return 1
    if command == "gone":
        for _ in range(30):
            if not find(nodes(serial), text):
                return 0
            time.sleep(1)
        return 1
    if command == "tap":
        for attempt in range(7):
            found = nodes(serial)
            node = find(found, text)
            if node:
                tap(serial, found, node, text)
                time.sleep(1.5)
                return 0
            if attempt < 6:
                scroll(serial)
        return 1
    if command == "type":
        # Jev's card has two fields (key and limit): the one just tapped. Ferb's copy types into the
        # first, its only box, waiting for its model.
        result = android(serial, "input", "text", "--wait=10000", text, "class=android.widget.EditText,focused=true")
        return 0 if '"success"' in result.stdout else 1
    if command == "key":
        return android(serial, "input", "key", text).returncode
    if command == "shot":
        return android(serial, "screen", "capture", "-o", text).returncode
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
