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

test_run() { # test_run <name> <only-testing> <destination ids...>
  local name="$1" only="$2"; shift 2
  local dests=()
  for id in "$@"; do dests+=(-destination "id=$id"); done
  xcodebuild test-without-building -project "$PROJECT" -scheme Hyperanchor -derivedDataPath "$DD" "${dests[@]}" \
    -only-testing:"$only" -resultBundlePath "$WORK/$name.xcresult" > "$WORK/$name.log" 2>&1
  local code=$?
  tail -n 200 "$WORK/$name.log" | sed "s|$ROOT/||g" > "$OUT/logs/$name-tail.txt"
  return $code
}

test_run unit HyperanchorTests "$PHONE"; UNIT=$?
report unit "$WORK/unit.xcresult" "Unit tests on $PHONE_NAME"

test_run ui HyperanchorUITests/FlowTests "$PHONE" "$PAD"; UI=$?
report ui "$WORK/ui.xcresult" "UI tests on $PHONE_NAME and $PAD_NAME"

# --- Screenshots: the tour, with the clock at 9:41 ----------------------------------------------------------------------
for id in "$SMALL" "$PAD"; do
  xcrun simctl boot "$id" > /dev/null 2>&1
  xcrun simctl bootstatus "$id" -b > /dev/null 2>&1
  xcrun simctl status_bar "$id" override --time "9:41" --batteryState charged --batteryLevel 100 \
    --wifiBars 3 --cellularMode active --cellularBars 4 > /dev/null 2>&1 ||
    xcrun simctl status_bar "$id" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 > /dev/null 2>&1
done
export TEST_RUNNER_SCREENSHOTS=1
test_run tour HyperanchorUITests/ScreenshotTour "$SMALL" "$PAD"
unset TEST_RUNNER_SCREENSHOTS
xcrun xcresulttool export attachments --path "$WORK/tour.xcresult" --output-path "$WORK/tour" > "$OUT/logs/tour-export.log" 2>&1
python3 - "$WORK/tour" "$OUT/shots" "$SMALL_NAME" "$PAD_NAME" "$PAD" >> "$SUMMARY" <<'PY'
import json, os, re, subprocess, sys
src, dest, small, pad, pad_id = sys.argv[1:6]
try:
    manifest = json.load(open(os.path.join(src, "manifest.json")))
except Exception:
    print("- Screenshots: none (see logs/tour-tail.txt)")
    sys.exit(0)
count = 0
for test in manifest:
    for a in test.get("attachments", []):
        device = a.get("deviceName", "")
        folder = "ipad" if a.get("deviceId") == pad_id or device == pad or "iPad" in device else "iphone"
        name = re.sub(r"_\d+_[0-9A-F-]{36}(\.\w+)?$", "", a.get("suggestedHumanReadableName", a["exportedFileName"]))
        name = re.sub(r"\.png$", "", name)
        os.makedirs(os.path.join(dest, folder), exist_ok=True)
        out = os.path.join(dest, folder, re.sub(r"[/:]", "-", name) + ".jpg")
        subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "85", "-Z", "1400",
                        os.path.join(src, a["exportedFileName"]), "--out", out], capture_output=True)
        count += 1
print(f"- Screenshots: {count}, in shots/iphone ({small}) and shots/ipad ({pad})")
PY

exit $(( UNIT != 0 || UI != 0 ))
