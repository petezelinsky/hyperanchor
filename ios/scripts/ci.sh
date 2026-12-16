#!/bin/bash
# The iOS app's check on a Mac, run by GitHub Actions (.github/workflows/ios.yml):
#   ios/scripts/ci.sh           builds the app, runs the unit tests and the UI tests, and takes the screenshot tour on a
#                               small iPhone and an iPad in light and dark; everything it finds goes to one folder
#   ios/scripts/ci.sh publish   pushes that folder, as one commit that replaces the last, to ci/ios-results for the main
#                               work branch, or to ci/ios-results-<name> for a section's branch claude/ios-<name>
#
# The folder: summary.md (what passed, with counts), build-errors.txt and build-warnings.txt (file:line: message),
# unit.txt and ui.txt (each failing test with its message), shots/<device>/NN name (light|dark).jpg, and logs/.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${RUNNER_TEMP:-/tmp}/ios-results"
WORK="${RUNNER_TEMP:-/tmp}/ios-work"
PROJECT="$ROOT/ios/Hyperanchor.xcodeproj"
DD="$WORK/DerivedData"

if [ "${1:-}" = "publish" ]; then
  [ -d "$OUT" ] || { echo "Nothing to publish."; exit 0; }
  cd "$OUT" || exit 1
  rm -rf .git
  git init -q -b results
  git add -A
  git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
    commit -q -m "iOS check of ${GITHUB_SHA:0:7} on ${GITHUB_REF_NAME:-?}"
  case "${GITHUB_REF_NAME:-}" in
    claude/ios-*) TARGET="ci/ios-results-${GITHUB_REF_NAME#claude/ios-}" ;;
    *) TARGET="ci/ios-results" ;;
  esac
  git push -q -f "https://x-access-token:${GH_TOKEN}@github.com/${GITHUB_REPOSITORY}.git" "HEAD:refs/heads/$TARGET"
  echo "Published to $TARGET."
  exit 0
fi

rm -rf "$OUT" "$WORK"
mkdir -p "$OUT/logs" "$WORK"
SUMMARY="$OUT/summary.md"
note() { echo "$*" >> "$SUMMARY"; }

# --- Xcode: the newest release on the machine -------------------------------------------------------------------------
XCODE="$(ls -d /Applications/Xcode_*.app 2>/dev/null | grep -vi beta | sort -V | tail -1)"
[ -n "$XCODE" ] && sudo xcode-select -s "$XCODE"
ls -d /Applications/Xcode*.app > "$OUT/logs/xcodes.txt" 2>&1
# Xcode 26 ships the Metal compiler as a download of its own, and the app has shaders (.metal).
xcodebuild -downloadComponent MetalToolchain > "$OUT/logs/metal-toolchain.txt" 2>&1 ||
  echo "(the Metal toolchain download failed: see logs/metal-toolchain.txt)" >> "$OUT/logs/xcodes.txt"

# --- Simulators: the first of each list that the machine has, on the newest iOS ----------------------------------------
xcrun simctl list devices available > "$OUT/logs/simulators.txt" 2>&1
pick() {
  python3 - "$@" <<'PY'
import json, re, subprocess, sys
data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
def version(runtime):
    m = re.search(r"\.iOS-(\d+)-(\d+)(?:-(\d+))?$", runtime)
    return tuple(int(x or 0) for x in m.groups()) if m else None
runtimes = sorted((r for r in data["devices"] if version(r)), key=version, reverse=True)
def found(match):
    for runtime in runtimes:
        for d in data["devices"][runtime]:
            if match(d["name"]):
                print(d["udid"], d["name"], ".".join(map(str, version(runtime))), sep="|")
                sys.exit(0)
for name in sys.argv[1:]:
    found(lambda n: n == name)
found(lambda n: n.startswith(sys.argv[1].split()[0]))
sys.exit(1)
PY
}
IFS='|' read -r PHONE PHONE_NAME PHONE_OS < <(pick "iPhone 17" "iPhone 16" "iPhone 17 Pro")
IFS='|' read -r SMALL SMALL_NAME SMALL_OS < <(pick "iPhone 16e" "iPhone SE (3rd generation)" "iPhone 17")
IFS='|' read -r PAD PAD_NAME PAD_OS < <(pick "iPad Pro 13-inch (M5)" "iPad Pro 13-inch (M4)" "iPad Air 13-inch (M3)" "iPad (A16)")

{
  echo "# iOS check"
  echo
  echo "- Branch: ${GITHUB_REF_NAME:-local}"
  echo "- Commit: $(git -C "$ROOT" log -1 --format='%h %s')"
  echo "- Xcode: $(xcodebuild -version | tr '\n' ' ')"
  echo "- Simulators: ${PHONE_NAME:-none} (iOS ${PHONE_OS:-?}) for the tests; ${SMALL_NAME:-none} and ${PAD_NAME:-none} for the screenshots"
  echo
} > "$SUMMARY"

# --- Build --------------------------------------------------------------------------------------------------------------
START=$SECONDS
# Every file's errors in one run, not only the first failing batch's.
xcodebuild -project "$PROJECT" -scheme Hyperanchor -destination "generic/platform=iOS Simulator" \
  -derivedDataPath "$DD" -IDEBuildingContinueBuildingAfterErrors=YES build-for-testing > "$WORK/build.log" 2>&1
BUILD=$?
grep -E ':[0-9]+:([0-9]+:)? (fatal )?error: ' "$WORK/build.log" | sed "s|$ROOT/||" | sort -u > "$OUT/build-errors.txt"
grep -E '^(xcodebuild: )?error: ' "$WORK/build.log" | sort -u >> "$OUT/build-errors.txt"
grep -E ':[0-9]+:([0-9]+:)? warning: ' "$WORK/build.log" | sed "s|$ROOT/||" | sort -u > "$OUT/build-warnings.txt"
tail -n 300 "$WORK/build.log" | sed "s|$ROOT/||g" > "$OUT/logs/build-tail.txt"
gzip -c "$WORK/build.log" > "$OUT/logs/build.log.gz"
if [ $BUILD -eq 0 ]; then
  note "- Build: passed in $(( (SECONDS - START) / 60 )) min, $(wc -l < "$OUT/build-warnings.txt" | tr -d ' ') warnings"
else
  note "- Build: FAILED, $(wc -l < "$OUT/build-errors.txt" | tr -d ' ') errors (build-errors.txt; the log's end in logs/build-tail.txt)"
  exit 1
fi

# --- Tests ---------------------------------------------------------------------------------------------------------------
# report <name> <bundle>: the counts into the summary, each failure with its message into <name>.txt.
report() {
  local name="$1" bundle="$2" label="$3"
  xcrun xcresulttool get test-results summary --path "$bundle" > "$WORK/$name.json" 2> "$OUT/logs/$name-summary.err"
  python3 - "$WORK/$name.json" "$OUT/$name.txt" "$label" >> "$SUMMARY" <<'PY'
import json, sys
src, dest, label = sys.argv[1:4]
try:
    s = json.load(open(src))
except Exception:
    print(f"- {label}: no results (see logs)")
    sys.exit(0)
failures = s.get("testFailures") or []
with open(dest, "w") as f:
    for x in failures:
        f.write(f"{x.get('targetName', '')} {x.get('testName', '')}\n    {x.get('failureText', '').strip()}\n\n")
print(f"- {label}: {s.get('result', '?')}, {s.get('passedTests', 0)} passed, {s.get('failedTests', 0)} failed, "
      f"{s.get('skippedTests', 0)} skipped" + (f" ({len(failures)} failures in {dest.rsplit('/', 1)[-1]})" if failures else ""))
PY
}

# GitHub's Intel Macs cannot boot two iOS 26 simulators at once: each run gets one simulator, booted beforehand and shut
# down afterwards.
boot() { # boot <id>: up to three tries, ten minutes each
  local id="$1" try
  xcrun simctl shutdown all > /dev/null 2>&1
  for try in 1 2 3; do
    xcrun simctl boot "$id" > /dev/null 2>&1
    if perl -e 'alarm shift; exec @ARGV' 600 xcrun simctl bootstatus "$id" -b > /dev/null 2>&1; then
      sleep 20 # the home screen keeps the machine busy for a while after it says booted
      return 0
    fi
    echo "boot $id: try $try failed" >> "$OUT/logs/boot.txt"
    xcrun simctl shutdown "$id" > /dev/null 2>&1
    sleep 15
  done
  return 1
}

test_run() { # test_run <name> <only-testing> <destination id>: once more when the simulator, not a test, failed
  local name="$1" only="$2" id="$3"
  test_once "$@"
  local code=$?
  if [ $code -ne 0 ] && grep -qE "failed to initialize for UI testing|Unable to boot the Simulator|Timed out trying to boot|launchd failed to respond" "$WORK/$name.log"; then
    echo "$name: the simulator failed, ran again" >> "$OUT/logs/boot.txt"
    mv "$WORK/$name.log" "$WORK/$name-first.log"
    rm -rf "$WORK/$name.xcresult"
    test_once "$@"
    code=$?
  fi
  return $code
}

test_once() {
  local name="$1" only="$2" id="$3"
  boot "$id"
  [ -n "${STATUS_BAR:-}" ] && {
    xcrun simctl status_bar "$id" override --time "9:41" --batteryState charged --batteryLevel 100 \
      --wifiBars 3 --cellularMode active --cellularBars 4 > /dev/null 2>&1 ||
      xcrun simctl status_bar "$id" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 > /dev/null 2>&1
  }
  xcodebuild test-without-building -project "$PROJECT" -scheme Hyperanchor -derivedDataPath "$DD" -destination "id=$id" \
    -only-testing:"$only" -collect-test-diagnostics never -resultBundlePath "$WORK/$name.xcresult" > "$WORK/$name.log" 2>&1
  local code=$?
  tail -n 200 "$WORK/$name.log" | sed "s|$ROOT/||g" > "$OUT/logs/$name-tail.txt"
  xcrun simctl shutdown "$id" > /dev/null 2>&1
  return $code
}

test_run unit HyperanchorTests "$PHONE"; UNIT=$?
report unit "$WORK/unit.xcresult" "Unit tests on $PHONE_NAME"

test_run ui HyperanchorUITests/FlowTests "$PHONE"; UI=$?
report ui "$WORK/ui.xcresult" "UI tests on $PHONE_NAME"

test_run ui-ipad HyperanchorUITests/FlowTests "$PAD"; UI_PAD=$?
report ui-ipad "$WORK/ui-ipad.xcresult" "UI tests on $PAD_NAME"

# --- Screenshots: the tour, with the clock at 9:41 ----------------------------------------------------------------------
export TEST_RUNNER_SCREENSHOTS=1 STATUS_BAR=1
test_run tour-iphone HyperanchorUITests/ScreenshotTour "$SMALL"
test_run tour-ipad HyperanchorUITests/ScreenshotTour "$PAD"
unset TEST_RUNNER_SCREENSHOTS STATUS_BAR
for device in iphone ipad; do
  xcrun xcresulttool export attachments --path "$WORK/tour-$device.xcresult" --output-path "$WORK/tour-$device" \
    >> "$OUT/logs/tour-export.log" 2>&1
done
python3 - "$WORK" "$OUT/shots" "$SMALL_NAME" "$PAD_NAME" >> "$SUMMARY" <<'PY'
import json, os, re, subprocess, sys
work, dest, small, pad = sys.argv[1:5]
count = 0
for folder in ("iphone", "ipad"):
    try:
        manifest = json.load(open(os.path.join(work, f"tour-{folder}", "manifest.json")))
    except Exception:
        continue
    for test in manifest:
        for a in test.get("attachments", []):
            if not a["exportedFileName"].lower().endswith(".png"):
                continue
            name = re.sub(r"_\d+_[0-9A-F-]{36}(\.\w+)?$", "", a.get("suggestedHumanReadableName", a["exportedFileName"]))
            name = re.sub(r"\.png$", "", name)
            os.makedirs(os.path.join(dest, folder), exist_ok=True)
            out = os.path.join(dest, folder, re.sub(r"[/:]", "-", name) + ".jpg")
            subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "85", "-Z", "1400",
                            os.path.join(work, f"tour-{folder}", a["exportedFileName"]), "--out", out], capture_output=True)
            count += 1
print(f"- Screenshots: {count}, in shots/iphone ({small}) and shots/ipad ({pad})" if count else
      "- Screenshots: none (see logs/tour-iphone-tail.txt and logs/tour-ipad-tail.txt)")
PY

exit $(( UNIT != 0 || UI != 0 || UI_PAD != 0 ))
