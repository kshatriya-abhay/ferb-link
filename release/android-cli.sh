# Google's Android CLI (`android`), for the scripts that drive the test emulator's UI and analyze
# builds: sourced, not run. Every call passes --no-metrics, the documented way to stop its usage
# data (~/.androidrc isn't documented to cover it). The version is pinned in android-cli.version;
# another one only warns, as its commands may have changed. Never `android update`, delta install,
# device remote or signals from scripts. A copy of Ferb's scripts/android-cli.sh.
ANDROID_CLI_VERSION=$(tr -d '[:space:]' < "$(dirname "${BASH_SOURCE[0]}")/android-cli.version")
android_cli() { command android --no-metrics "$@"; }
android_cli_check() { # fails without the CLI; warns on another version
  local v
  v=$(command android --no-metrics --version 2>/dev/null | tr -d '[:space:]') ||
    { echo "No android CLI: see docs/development.md (Android CLI)" >&2; return 1; }
  [ "$v" = "$ANDROID_CLI_VERSION" ] || echo "Warning: android CLI $v; the scripts were checked with $ANDROID_CLI_VERSION" >&2
  export ANDROID_CLI_CHECKED=1
}
