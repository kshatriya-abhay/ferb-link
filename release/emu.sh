#!/usr/bin/env bash
# The test emulator, for when the phone isn't on adb and for rc:check (`mise run emu:start`,
# `mise run emu:stop`). Ferb's scripts/emu.sh is the same, with the same AVD, port and locks, so
# both repos share one emulator. Always address it as `adb -s emulator-5554`, never without -s, so
# the phone and the emulator never mix.
#   emu.sh start   boots it headless (creating the AVD on first use), waits until it has booted,
#                  and prints its serial; with one already running, only prints the serial
#   emu.sh stop    stops it, unless an rc:check is using it
#   emu.sh serial  prints the serial if it's running (exit 1 if not)
# Models run one at a time (CLAUDE.md), and RAM is tight: the emulator holds Ferb's bench lock,
# shared, for its whole life, as the model server does, so the bench refuses while it runs and it
# refuses while the bench runs; and it won't start while the model server has a model loaded
# (mise run server:unload frees it).
# One emulator on the laptop at a time, whichever project starts it: two can run it out of memory.
# The emulator process holds /tmp/android-emulator.lock (flock, exclusive) for its whole life, so its
# exit or crash frees it; /tmp/android-emulator.owner says whose it is. A start refuses while
# another holds it (EMU_LOCK_WAIT=seconds waits that long instead, for a stop-then-start sequence).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
source "$ROOT/server/server.conf"
fail() { echo "emu: $*" >&2; exit 1; }

SDK=${ANDROID_HOME:-$HOME/Android/Sdk}; SDK=${SDK/#\~/$HOME}
# Expanded for the SDK's own tools too (a literal "~/…" in ANDROID_HOME puts their files elsewhere),
# and the AVDs in one known place.
export ANDROID_HOME=$SDK ANDROID_AVD_HOME=$HOME/.android/avd
IMAGE="system-images;android-36;google_apis;x86_64"
AVD=ferb-test
PORT=5554
SERIAL=emulator-$PORT
LOG_DIR=${XDG_CACHE_HOME:-$HOME/.cache}/ferb-emulator
RC_LOCK=/tmp/ferb-rc-emulator.lock

# --- Machine-wide emulator lock, shared with other projects (Aligner Trackr). The same block is in
# Ferb's scripts/emu.sh; keep them alike. Needs EMU_PROJECT, AVD, PORT, EMU_STOP and fail().
EMU_PROJECT=ferb-link
EMU_STOP="mise run emu:stop (in $ROOT)"
EMU_LOCK=/tmp/android-emulator.lock
EMU_OWNER=/tmp/android-emulator.owner
# Takes the lock on fd 7, or refuses with its owner. Call it with no adb server to start after it:
# an adb server forked while fd 7 is open would hold the lock after the emulator exits.
emu_lock_take() {
  exec 7>>"$EMU_LOCK"
  if [ -n "${EMU_LOCK_WAIT:-}" ]; then flock -w "$EMU_LOCK_WAIT" 7; else flock -n 7; fi ||
    fail "Another emulator is running: $(cat "$EMU_OWNER" 2>/dev/null || echo "owner unknown ($EMU_LOCK)"). One at a time on this laptop; stop that one first."
}
# After the emulator is started (it inherits fd 7): records the owner, and lets go of this shell's copy.
emu_lock_owned_by() {
  echo "$EMU_PROJECT: AVD $AVD on port $PORT (emulator-$PORT), pid $1, started $(date '+%F %T'); stop it with $EMU_STOP" >"$EMU_OWNER"
  exec 7>&-
}
# Whose the running emulator is, when it isn't this project's: the same AVD name and port may be another's.
emu_lock_not_ours() {
  ! flock -n "$EMU_LOCK" true 2>/dev/null && [ -f "$EMU_OWNER" ] && ! grep -q "^$EMU_PROJECT:" "$EMU_OWNER" && cat "$EMU_OWNER"
}
# --- End of the machine-wide emulator lock.

running() {
  adb -s "$SERIAL" get-state >/dev/null 2>&1 &&
    adb -s "$SERIAL" shell 'getprop ro.kernel.qemu; getprop ro.boot.qemu' 2>/dev/null | tr -d '\r' | grep -qx 1
}

case "${1:-}" in
  serial)
    running && echo "$SERIAL" ;;
  start)
    if running; then
      if owner=$(emu_lock_not_ours); then echo "emu: note: it was started by $owner" >&2; fi
      echo "$SERIAL"; exit 0
    fi
    [ -x "$SDK/emulator/emulator" ] && [ -d "$SDK/${IMAGE//;//}" ] ||
      fail "No emulator or system image: $SDK/cmdline-tools/latest/bin/sdkmanager --install emulator \"$IMAGE\""
    # A llama-server without --models-preset is the router's model process: a model is loaded.
    if pgrep -a llama-server | grep -v -- --models-preset | grep -q .; then
      fail "The model server has a model loaded; the emulator would push the laptop into swap. mise run server:unload, then start it."
    fi
    mkdir -p "$LOG_DIR" "$ANDROID_AVD_HOME"
    if ! "$SDK/emulator/emulator" -list-avds | grep -qx "$AVD"; then
      echo no | "$SDK/cmdline-tools/latest/bin/avdmanager" -s create avd -n "$AVD" -k "$IMAGE" -d pixel_7 >"$LOG_DIR/avdmanager.log" 2>&1 ||
        fail "Couldn't create the AVD: $(grep -i error "$LOG_DIR/avdmanager.log" | tail -2 | tr '\n' ' ')"
      "$SDK/emulator/emulator" -list-avds | grep -qx "$AVD" || fail "avdmanager made no AVD $AVD in $ANDROID_AVD_HOME ($LOG_DIR/avdmanager.log)"
    fi
    if [ -d "$FERB_REPO" ]; then
      mkdir -p "$FERB_REPO/build/bench"
      exec 9>>"$FERB_REPO/build/bench/.lock"
      flock -n -s 9 || fail "Ferb's bench is running; start the emulator after it finishes."
    fi
    adb start-server >/dev/null 2>&1   # before the lock, so the adb server never inherits it
    emu_lock_take
    # Detached, so it outlives this task; it keeps fd 9 (the bench lock) and fd 7 (the machine-wide
    # lock) until it exits, but not fd 8 (rc:check's lock, when rc:check starts it), or emu.sh stop
    # would think an rc:check still runs.
    setsid nohup "$SDK/emulator/emulator" -avd "$AVD" -port "$PORT" -no-window -no-audio -no-boot-anim \
      -no-snapshot-save -gpu swiftshader_indirect -memory 2048 >"$LOG_DIR/emulator.log" 2>&1 < /dev/null 8>&- &
    EMU=$!
    emu_lock_owned_by "$EMU"
    exec 9>&-
    died() { fail "The emulator exited: $(grep -E "ERROR|FATAL|PANIC" "$LOG_DIR/emulator.log" | tail -3 | tr '\n' ' ')(log: $LOG_DIR/emulator.log)"; }
    # Booted when sys.boot_completed is 1; given up after 6 minutes, or as soon as the emulator exits.
    for _ in $(seq 180); do
      kill -0 "$EMU" 2>/dev/null || died
      [ "$(timeout 5 adb -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break
      sleep 2
    done
    kill -0 "$EMU" 2>/dev/null || died
    running && [ "$(adb -s "$SERIAL" shell getprop sys.boot_completed | tr -d '\r')" = 1 ] ||
      fail "It didn't boot in 6 minutes: $LOG_DIR/emulator.log"
    # Ready for taps: awake, unlocked, no animations.
    adb -s "$SERIAL" shell input keyevent KEYCODE_WAKEUP
    adb -s "$SERIAL" shell wm dismiss-keyguard >/dev/null 2>&1 || true
    for s in window_animation_scale transition_animation_scale animator_duration_scale; do
      adb -s "$SERIAL" shell settings put global "$s" 0
    done
    echo "$SERIAL" ;;
  stop)
    running || { echo "Not running."; exit 0; }
    exec 8>>"$RC_LOCK"
    flock -n 8 || fail "An rc:check is using it; it stops it when it's done."
    adb -s "$SERIAL" emu kill >/dev/null
    for _ in $(seq 30); do running || { echo "Stopped."; exit 0; }; sleep 1; done
    fail "It didn't stop in 30 s" ;;
  *) echo "usage: emu.sh start|stop|serial" >&2; exit 2 ;;
esac
