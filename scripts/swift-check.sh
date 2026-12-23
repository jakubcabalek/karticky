#!/usr/bin/env bash
# Všechny kontroly Swiftu jedním příkazem, s krátkým výstupem.
# Celé výpisy jdou do swift/build/check/*.log; na obrazovku jen výsledek a u chyby
# ty řádky, které ji popisují. Agent tak nečte stovky řádků (šetří tokeny).
#
#   scripts/swift-check.sh            lint + KartickyCore + testy aplikace + UI testy
#   scripts/swift-check.sh --fast     bez UI testů (rychlá kontrola během práce)
#   scripts/swift-check.sh --core     jen KartickyCore (swift test)
#   scripts/swift-check.sh --app      jen testy aplikace, bez lintu (CI ho má zvlášť na Linuxu)
#   scripts/swift-check.sh --record   přenahraje referenční snímky (KARTICKY_RECORD_SNAPSHOTS=1)
#
# Simulátor: KARTICKY_SIM (výchozí pevný simulátor projektu „Karticky iPhone 18 Pro“), KARTICKY_SIM_OS
# (výchozí 27.2, verze iOS v -destination). Když simulátor s tím jménem neexistuje, vytvoří se z typu
# iPhone 18 Pro na iOS 27.2 (CI používá vlastní „Karticky CI“, aby se nepletl agentům).
# Souběh: všechny checkouty sdílejí jeden simulátor, takže testy drží zámek
# ~/Library/Caches/karticky-check-<simulátor>.lock (lockf) a druhá kontrola počká; jádro zámek uvolní
# samo, i když běh spadne. Další simulátory nevznikají (každý naroste na několik GB); opravdu souběžný
# běh: KARTICKY_SIM="Karticky tmp <téma> <RRRR-MM-DD>", simulátor pak smazat.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SWIFT="$ROOT/swift"
LOGS="$SWIFT/build/check"
SIM="${KARTICKY_SIM:-Karticky iPhone 18 Pro}"
SIM_OS="${KARTICKY_SIM_OS:-27.2}"
SIM_LOCK="$HOME/Library/Caches/karticky-check-${SIM// /-}.lock"
MODE="full"
RECORD=""
for arg in "$@"; do
  case "$arg" in
    --fast) MODE="fast" ;;
    --core) MODE="core" ;;
    --app) MODE="app" ;;
    --record) RECORD="1" ;;
    *) echo "Neznámý přepínač: $arg"; exit 2 ;;
  esac
done

mkdir -p "$LOGS"
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.mint/bin:$PATH"
FAILED=0
START=$(date +%s)

step() { printf '%-28s' "$1"; }
ok() { echo "✓ $1"; }
fail() {
  echo "✗ $1 (celý výpis: ${2#$ROOT/})"
  FAILED=1
}

# Řádky, které popisují chybu: překladač, SwiftLint, XCTest, swift-testing, snímky.
errors_from() {
  grep -E "error:|warning: .*\(.*\)$|: failed|failed \(|✘|Test Case .* failed|Snapshot .* does not match|XCTAssert|recorded snapshot" "$1" \
    | grep -v "^\s*$" | sed "s#$ROOT/##g" | sort -u | head -n 30
}

cd "$SWIFT" || exit 1

if [ "$MODE" != "core" ]; then
  step "XcodeGen"
  if xcodegen generate --quiet >"$LOGS/xcodegen.log" 2>&1; then ok "projekt"; else fail "projekt" "$LOGS/xcodegen.log"; errors_from "$LOGS/xcodegen.log"; exit 1; fi
fi

if [ "$MODE" != "core" ] && [ "$MODE" != "app" ]; then
  step "SwiftLint"
  if mint run swiftlint lint --strict --quiet >"$LOGS/swiftlint.log" 2>&1; then
    ok "0 nálezů"
  else
    fail "$(grep -c "error:\|warning:" "$LOGS/swiftlint.log") nálezů" "$LOGS/swiftlint.log"
    errors_from "$LOGS/swiftlint.log"
  fi
fi

if [ "$MODE" != "app" ]; then
step "KartickyCore (swift test)"
if swift test --package-path KartickyCore >"$LOGS/core.log" 2>&1; then
  # swift-testing hlásí „Test run with N tests“, XCTest „Executed N tests“; sečíst obojí.
  CORE_TESTS=$(( $(grep -Eo "Test run with [0-9]+ tests?" "$LOGS/core.log" | grep -Eo "[0-9]+" | tail -n 1 || echo 0) \
    + $(grep -Eo "Executed [0-9]+ tests?" "$LOGS/core.log" | grep -Eo "[0-9]+" | tail -n 1 || echo 0) ))
  ok "$CORE_TESTS testů, $(grep -Eo "cases.json: [0-9]+ executed of [0-9]+" "$LOGS/core.log" | grep -Eo "[0-9]+ executed of [0-9]+" | sed 's/ executed of /\//' | head -n 1) případů z fixture"
else
  fail "selhalo" "$LOGS/core.log"
  errors_from "$LOGS/core.log"
fi
fi

if [ "$MODE" != "core" ]; then
  if ! xcrun simctl list devices available | grep -q "    $SIM ("; then
    xcrun simctl create "$SIM" "iPhone 18 Pro" "com.apple.CoreSimulator.SimRuntime.iOS-${SIM_OS//./-}" >/dev/null 2>&1 \
      || { echo "Simulátor „$SIM“ nejde vytvořit (chybí iPhone 18 Pro nebo iOS $SIM_OS v Xcode?)"; exit 1; }
  fi
  SKIP=()
  # Nastavení překladu se předá i skriptu Config/SwiftLint.sh.
  if [ "$MODE" = "app" ]; then SKIP+=(KARTICKY_SKIP_LINT=YES); fi
  # (UI testy zatím nejsou; --fast se liší jen tím, že se dá přidat později)
  RESULT="$LOGS/app.xcresult"
  rm -rf "$RESULT"
  step "Aplikace (xcodebuild test)"
  lockf -s -k -t 0 "$SIM_LOCK" true \
    || echo "  čekám na simulátor (běží jiná kontrola z $(cat "$SIM_LOCK.owner" 2>/dev/null || echo '?'))"
  # Testy drží zámek simulátoru; do .owner se zapíše, který checkout ho má.
  # shellcheck disable=SC2016
  if TEST_RUNNER_KARTICKY_RECORD_SNAPSHOTS="$RECORD" lockf -k "$SIM_LOCK" \
      /bin/sh -c 'printf "%s\n" "$1" >"$2.owner"; shift 2; exec "$@"' _ "$ROOT" "$SIM_LOCK" xcodebuild test \
      -project Karticky.xcodeproj -scheme Karticky \
      -destination "platform=iOS Simulator,OS=$SIM_OS,name=$SIM" \
      -resultBundlePath "$RESULT" ${SKIP[@]+"${SKIP[@]}"} -quiet >"$LOGS/app.log" 2>&1; then
    PASSED=$(xcrun xcresulttool get test-results summary --path "$RESULT" 2>/dev/null \
      | python3 -c 'import json, sys; print(json.load(sys.stdin).get("passedTests", "?"))' 2>/dev/null || echo "?")
    ok "$PASSED testů prošlo"
  else
    fail "selhalo" "$LOGS/app.log"
    # Názvy selhaných testů a jejich zprávy z výsledků, jinak z výpisu.
    if xcrun xcresulttool get test-results summary --path "$RESULT" >"$LOGS/summary.json" 2>/dev/null; then
      python3 - "$LOGS/summary.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(f"  {d.get('passedTests', '?')} prošlo, {d.get('failedTests', '?')} selhalo")
for f in d.get("testFailures", [])[:20]:
    text = f.get('failureText', '').strip().splitlines()
    print(f"  - {f.get('testName', '?')}: {(text[0] if text else '')[:200]}")
PY
    else
      errors_from "$LOGS/app.log"
    fi
  fi
fi

echo "Hotovo za $(( $(date +%s) - START )) s. Commit $(git -C "$ROOT" rev-parse --short HEAD)."
exit $FAILED
