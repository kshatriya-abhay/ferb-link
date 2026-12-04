#!/usr/bin/env bash
# Google's Android CLI on Ferb Link's smoke build's app bundle (R8, as released): its DEX size and
# R8's metrics, and a check that no keep-rule finding or warning appears that isn't in
# release/analyze-baseline.json. The bundle, not the APK: only it carries R8's own metadata. Not a
# network or reflection guard: release/check-reflection.sh stays that. A copy of Ferb's
# scripts/analyze.sh. `mise run analyze`; `mise run analyze update` writes the baseline.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
. release/android-cli.sh
android_cli_check
(cd companion && flock /tmp/ferb-link-gradle.lock ./gradlew --no-daemon -q :app:bundleSmoke)
AAB=companion/app/build/outputs/bundle/smoke/app-smoke.aab
echo "$AAB: $(stat -c %s "$AAB") bytes"
android_cli analyze --format=json "$AAB" | python3 release/analyze.py release/analyze-baseline.json ${1:+--update}
