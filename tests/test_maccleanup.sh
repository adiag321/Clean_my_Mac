#!/bin/bash
# tests/test_maccleanup.sh — Automated test suite for MacCleanUp (maccleanup).
# Run directly: bash tests/test_maccleanup.sh

set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="${DIR}/maccleanup"

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0

pass() {
    echo -e "  \033[0;32m✓\033[0m $1"
    (( TESTS_PASSED++ ))
    (( TESTS_RUN++ ))
}

fail() {
    echo -e "  \033[0;31m✗\033[0m $1: $2"
    (( TESTS_FAILED++ ))
    (( TESTS_RUN++ ))
}

echo "=========================================================="
echo " Running MacCleanUp (maccleanup) Test Suite"
echo "=========================================================="

# Test 1: Bash syntax check on all scripts
echo ""
echo "[Test Group 1] Shell Syntax Validation"
for f in "$BIN" "$DIR"/lib/**/*.sh; do
    [[ -f "$f" ]] || continue
    rel="${f#$DIR/}"
    if bash -n "$f" 2>/dev/null; then
        pass "Syntax valid: $rel"
    else
        fail "Syntax valid: $rel" "Syntax error detected"
    fi
done

# Test 2: Basic CLI flags
echo ""
echo "[Test Group 2] Core CLI Flags"
if "$BIN" --help >/dev/null 2>&1; then
    pass "maccleanup --help exits with 0"
else
    fail "maccleanup --help" "Non-zero exit"
fi

version_out=$("$BIN" --version 2>/dev/null || echo "")
if [[ "$version_out" =~ MacCleanUp.*v[0-9]+\.[0-9]+ ]]; then
    pass "maccleanup --version outputs valid version string"
else
    fail "maccleanup --version" "Output: '$version_out'"
fi

# Test 3: Whitelist functionality
echo ""
echo "[Test Group 3] Whitelist Management"
test_path="/tmp/maccleanup_test_whitelisted_path"

"$BIN" whitelist add "$test_path" >/dev/null 2>&1
if "$BIN" whitelist list 2>/dev/null | grep -q "$test_path"; then
    pass "maccleanup whitelist add & list"
else
    fail "maccleanup whitelist add" "Path not found in list"
fi

"$BIN" whitelist remove "$test_path" >/dev/null 2>&1
if ! "$BIN" whitelist list 2>/dev/null | grep -q "$test_path"; then
    pass "maccleanup whitelist remove"
else
    fail "maccleanup whitelist remove" "Path still present in list"
fi

# Test 4: Config command
echo ""
echo "[Test Group 4] Config Commands"
cfg_path=$("$BIN" config path 2>/dev/null || echo "")
if [[ -n "$cfg_path" && "$cfg_path" =~ config\.yaml$ ]]; then
    pass "maccleanup config path returns valid path ($cfg_path)"
else
    fail "maccleanup config path" "Output: '$cfg_path'"
fi

if "$BIN" config show >/dev/null 2>&1; then
    pass "maccleanup config show displays config without error"
else
    fail "maccleanup config show" "Failed to show config"
fi

# Test 5: Dry-run executions
echo ""
echo "[Test Group 5] Dry-Run Safe Executions"
if "$BIN" optimize --dry-run >/dev/null 2>&1; then
    pass "maccleanup optimize --dry-run succeeds"
else
    fail "maccleanup optimize --dry-run" "Command failed"
fi

if "$BIN" clean --dry-run >/dev/null 2>&1; then
    pass "maccleanup clean --dry-run succeeds"
else
    fail "maccleanup clean --dry-run" "Command failed"
fi

# Test 6: TouchID status check
echo ""
echo "[Test Group 6] Touch ID Subcommand"
if "$BIN" touchid status >/dev/null 2>&1; then
    pass "maccleanup touchid status runs cleanly"
else
    fail "maccleanup touchid status" "Command failed"
fi

# Test 7: Shell completions
echo ""
echo "[Test Group 7] Shell Tab Completion Generation"
zsh_comp=$("$BIN" completion zsh 2>/dev/null || echo "")
if [[ "$zsh_comp" =~ compdef[[:space:]]maccleanup ]]; then
    pass "maccleanup completion zsh produces valid compdef"
else
    fail "maccleanup completion zsh" "Missing compdef maccleanup"
fi

bash_comp=$("$BIN" completion bash 2>/dev/null || echo "")
if [[ "$bash_comp" =~ complete[[:space:]]-F ]]; then
    pass "maccleanup completion bash produces valid complete -F"
else
    fail "maccleanup completion bash" "Missing complete -F"
fi

# Test 8: Status one-shot mode
echo ""
echo "[Test Group 8] Status Monitor"
if STATUS_ONCE=true "$BIN" status --once >/dev/null 2>&1; then
    pass "maccleanup status --once takes snapshot and exits cleanly"
else
    fail "maccleanup status --once" "Status command failed"
fi

status_json=$("$BIN" status --json 2>/dev/null || echo "")
if echo "$status_json" | python3 -m json.tool >/dev/null 2>&1; then
    pass "maccleanup status --json outputs valid JSON"
else
    fail "maccleanup status --json" "Invalid JSON: '$status_json'"
fi

if echo "$status_json" | grep -q '"health_score"'; then
    pass "maccleanup status --json includes health_score"
else
    fail "maccleanup status --json health_score" "Field missing"
fi

# Test 9: Uninstall --list produces valid JSON
echo ""
echo "[Test Group 9] Uninstall JSON Listing"
uninstall_list=$("$BIN" uninstall --list 2>/dev/null || echo "")
if echo "$uninstall_list" | python3 -m json.tool >/dev/null 2>&1; then
    pass "maccleanup uninstall --list outputs valid JSON"
else
    fail "maccleanup uninstall --list" "Invalid JSON: '$uninstall_list'"
fi

# Test 10: Whitelist safety — unreadable whitelist file halts execution
echo ""
echo "[Test Group 10] Whitelist Safety"
wl_test_dir=$(mktemp -d)
wl_test_file="${wl_test_dir}/whitelist"
touch "$wl_test_file"
chmod 000 "$wl_test_file"
if bash -c "
    source '${DIR}/lib/core/ui.sh'
    source '${DIR}/lib/core/config.sh'
    MCU_WHITELIST_FILE='${wl_test_file}'
    config_load_whitelist
" >/dev/null 2>&1; then
    fail "Unreadable whitelist halts execution" "Expected non-zero exit, got success"
else
    pass "Unreadable whitelist halts execution (safety)"
fi
chmod 644 "$wl_test_file"
rm -rf "$wl_test_dir"

# Test 11: Optimize dry-run mentions new maintenance tasks
echo ""
echo "[Test Group 11] Optimize Coverage"
optimize_out=$("$BIN" optimize --dry-run 2>&1 || echo "")
if echo "$optimize_out" | grep -qi "Time Machine"; then
    pass "maccleanup optimize --dry-run includes snapshot thinning"
else
    fail "maccleanup optimize --dry-run" "Missing Time Machine snapshot thinning section"
fi

if echo "$optimize_out" | grep -qi "Temporary Files"; then
    pass "maccleanup optimize --dry-run includes TMPDIR cleanup"
else
    fail "maccleanup optimize --dry-run" "Missing Temporary Files section"
fi

# Test 12: Clean dry-run includes newly added modules
echo ""
echo "[Test Group 12] Clean Coverage"
clean_out=$("$BIN" clean --dry-run 2>&1 || echo "")
for section in "JetBrains IDEs" "Steam"; do
    if echo "$clean_out" | grep -q "$section"; then
        pass "maccleanup clean --dry-run includes $section section"
    else
        fail "maccleanup clean --dry-run" "Missing $section section"
    fi
done

# Test 13: Log cleanup coverage (container logs + sudo-gated live system logs)
echo ""
echo "[Test Group 13] Log Cleanup Coverage"
if echo "$clean_out" | grep -q "Sandboxed App Container Logs"; then
    pass "maccleanup clean --dry-run includes Sandboxed App Container Logs section"
else
    fail "maccleanup clean --dry-run" "Missing Sandboxed App Container Logs section"
fi

system_out=$(echo | "$BIN" clean --dry-run --system 2>&1 || echo "")
if echo "$system_out" | grep -q "Live System Log Files"; then
    pass "maccleanup clean --dry-run --system includes Live System Log Files section"
else
    fail "maccleanup clean --dry-run --system" "Missing Live System Log Files section"
fi

if echo "$system_out" | grep -q "install.log"; then
    pass "maccleanup clean --dry-run --system lists install.log for truncation"
else
    fail "maccleanup clean --dry-run --system" "install.log not listed"
fi

# Test 14: New browser/runtime locations added to clean
echo ""
echo "[Test Group 14] New Cleanup Locations"
# Checked against source, not scan output: Edge's cache dir can legitimately
# be empty/missing on a machine that was just cleaned, which would make a
# scan-output assertion flaky without indicating an actual bug.
if grep -q "Microsoft Edge" "$DIR/lib/clean/browsers.sh"; then
    pass "browsers.sh includes Microsoft Edge cache cleanup"
else
    fail "browsers.sh" "Missing Microsoft Edge cache cleanup"
fi

if echo "$clean_out" | grep -q "Claude Code CLI runtime"; then
    pass "maccleanup clean --dry-run includes Claude Desktop's bundled CLI runtime"
else
    fail "maccleanup clean --dry-run" "Missing Claude Code CLI runtime entry"
fi

if echo "$clean_out" | grep -q "Cloud Code CLI bundle"; then
    pass "maccleanup clean --dry-run includes Google Cloud Code CLI bundle"
else
    fail "maccleanup clean --dry-run" "Missing Cloud Code CLI bundle entry"
fi

# Test 15: Lifetime stats and reminder
echo ""
echo "[Test Group 15] Lifetime Stats & Reminder"
if "$BIN" history --stats >/dev/null 2>&1; then
    pass "maccleanup history --stats exits cleanly"
else
    fail "maccleanup history --stats" "Non-zero exit"
fi

remind_status=$("$BIN" remind --status 2>&1 || echo "")
if echo "$remind_status" | grep -qi "Reminder Status"; then
    pass "maccleanup remind --status runs cleanly"
else
    fail "maccleanup remind --status" "Output: '$remind_status'"
fi

if echo "$remind_status" | grep -qi "Disabled"; then
    pass "maccleanup remind --status reports disabled by default"
else
    fail "maccleanup remind --status" "Expected 'Disabled' by default, got: '$remind_status'"
fi

# Test 16: Health check runs read-only and reports all four scans
echo ""
echo "[Test Group 16] Health Check"
oplog_before=$(wc -l < ~/Library/Logs/maccleanup/operations.log 2>/dev/null || echo 0)
healthcheck_out=$(timeout 60 "$BIN" healthcheck </dev/null 2>&1 || echo "")
if [[ -n "$healthcheck_out" ]]; then
    pass "maccleanup healthcheck runs without hanging"
else
    fail "maccleanup healthcheck" "No output or timed out"
fi

for section in "Caches/logs/leftovers" "Stale dev artifacts" "Old installers" "Universal binaries"; do
    if echo "$healthcheck_out" | grep -q "$section"; then
        pass "healthcheck includes '$section' line"
    else
        fail "healthcheck" "Missing '$section' line"
    fi
done

oplog_after=$(wc -l < ~/Library/Logs/maccleanup/operations.log 2>/dev/null || echo 0)
if [[ "$oplog_before" -eq "$oplog_after" ]]; then
    pass "healthcheck is read-only (oplog unchanged)"
else
    fail "healthcheck" "oplog grew from healthcheck — expected read-only"
fi

# Test 17: Accordion selection persistence + since-last-run delta
echo ""
echo "[Test Group 17] Accordion Persistence & Delta"
mcu_cfg_dir="$HOME/.config/maccleanup"
desel_bak=$(mktemp); totals_bak=$(mktemp)
had_desel=false; had_totals=false
[[ -f "$mcu_cfg_dir/last_deselected.json" ]] && { cp "$mcu_cfg_dir/last_deselected.json" "$desel_bak"; had_desel=true; }
[[ -f "$mcu_cfg_dir/last_scan_totals.tsv" ]] && { cp "$mcu_cfg_dir/last_scan_totals.tsv" "$totals_bak"; had_totals=true; }

persistence_out=$(python3 -c "
import sys
sys.path.insert(0, '$DIR/lib/clean')
from clean_tui import save_deselected, load_deselected, save_current_totals, load_prior_totals

save_deselected({'/fake/path/a', '/fake/path/b'})
loaded = load_deselected()
print('DESELECT_OK' if loaded == {'/fake/path/a', '/fake/path/b'} else 'DESELECT_FAIL')

save_current_totals([{'name': 'TestCat', 'total_kb': 500}])
totals = load_prior_totals()
print('TOTALS_OK' if totals.get('TestCat') == 500 else 'TOTALS_FAIL')
" 2>&1)

if echo "$persistence_out" | grep -q "DESELECT_OK"; then
    pass "clean_tui.py persists and reloads deselected paths"
else
    fail "accordion persistence" "Output: $persistence_out"
fi

if echo "$persistence_out" | grep -q "TOTALS_OK"; then
    pass "clean_tui.py persists and reloads category totals for delta"
else
    fail "accordion delta" "Output: $persistence_out"
fi

# Restore whatever was there before (or remove what the test created)
if $had_desel; then cp "$desel_bak" "$mcu_cfg_dir/last_deselected.json"; else rm -f "$mcu_cfg_dir/last_deselected.json"; fi
if $had_totals; then cp "$totals_bak" "$mcu_cfg_dir/last_scan_totals.tsv"; else rm -f "$mcu_cfg_dir/last_scan_totals.tsv"; fi
rm -f "$desel_bak" "$totals_bak"

# Test 18: New cleanup locations (Dawn/Graphite GPU caches, Teams, Keystone, opencode)
# Checked against source, not scan output, for the same reason as Test Group 14 —
# these dirs may legitimately not exist on a given machine.
echo ""
echo "[Test Group 18] Additional Cleanup Locations"

if grep -q "GraphiteDawnCache" "$DIR/lib/clean/browsers.sh"; then
    pass "browsers.sh includes Chrome/Edge Dawn/Graphite GPU cache cleanup"
else
    fail "browsers.sh" "Missing GraphiteDawnCache cleanup"
fi

if grep -q "extensions_crx_cache" "$DIR/lib/clean/browsers.sh" && grep -q "Microsoft Edge/extensions_crx_cache" "$DIR/lib/clean/browsers.sh"; then
    pass "browsers.sh includes Edge extension installer cache cleanup"
else
    fail "browsers.sh" "Missing Edge extensions_crx_cache cleanup"
fi

if grep -q "Library/Google\"" "$DIR/lib/clean/browsers.sh"; then
    pass "browsers.sh includes Google Keystone update-agent data cleanup"
else
    fail "browsers.sh" "Missing ~/Library/Google Keystone cleanup"
fi

if grep -q "compile-cache" "$DIR/lib/clean/apps.sh" && grep -q "ai.opencode.desktop/GraphiteDawnCache" "$DIR/lib/clean/apps.sh"; then
    pass "apps.sh includes opencode GraphiteDawnCache and compile-cache cleanup"
else
    fail "apps.sh" "Missing opencode GraphiteDawnCache/compile-cache cleanup"
fi

if grep -q "clean_microsoft_teams" "$DIR/lib/clean/apps.sh" && grep -q "clean_microsoft_teams" "$DIR/lib/clean/clean.sh"; then
    pass "apps.sh includes Microsoft Teams cleanup, wired into scan_all_candidates"
else
    fail "apps.sh" "Missing clean_microsoft_teams function or wiring"
fi

if grep -q "com.apple.ax.MauiTTSSupport.MauiAUSP" "$DIR/lib/clean/user.sh"; then
    pass "user.sh includes Accessibility Text-to-Speech cache cleanup"
else
    fail "user.sh" "Missing MauiTTSSupport cache cleanup"
fi

echo ""
echo "=========================================================="
echo " Test Summary: ${TESTS_PASSED}/${TESTS_RUN} passed"
if [[ $TESTS_FAILED -gt 0 ]]; then
    echo -e " \033[0;31mFAILED: ${TESTS_FAILED} test(s)\033[0m"
    exit 1
else
    echo -e " \033[0;32mALL TESTS PASSED!\033[0m"
    exit 0
fi
