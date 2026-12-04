#!/bin/bash
# lib/healthcheck/healthcheck.sh — One combined scan across clean, purge,
# installer, and slim, instead of four separate --dry-run invocations.
# Read-only: forces DRY_RUN=true for every scan it runs, then restores it.
# Source this file; do not execute directly.

run_healthcheck() {
    local orig_dry="${DRY_RUN:-false}"
    DRY_RUN="true"

    ui_banner "Mac Health Check" "One combined scan: caches/logs, dev artifacts, stale installers, universal binaries"
    oplog_quick_summary

    # ── Clean candidates (reuses the same scan plumbing as `clean`'s accordion)
    local clean_tsv; clean_tsv=$(mktemp)
    local saved_scan_collect="${SCAN_COLLECT_FILE:-}"
    SCAN_COLLECT_FILE="$clean_tsv"
    MCU_TOTAL_FREED_KB=0
    MCU_ITEMS_CLEANED=0
    scan_all_candidates >/dev/null 2>&1
    unset SCAN_COLLECT_FILE
    [[ -n "$saved_scan_collect" ]] && SCAN_COLLECT_FILE="$saved_scan_collect"

    local clean_kb=0 clean_items=0
    if [[ -s "$clean_tsv" ]]; then
        clean_kb=$(awk -F'\t' '{sum+=$5} END{print sum+0}' "$clean_tsv")
        clean_items=$(wc -l < "$clean_tsv" | tr -d ' ')
    fi
    rm -f "$clean_tsv"

    # ── Stale dev artifacts (purge) ──────────────────────────────────────────
    local purge_out purge_mb=0
    purge_out=$(run_dev_purge 2>&1)
    purge_mb=$(echo "$purge_out" | grep "Total reclaimable" | grep -oE '[0-9]+' | head -1)
    [[ "$purge_mb" =~ ^[0-9]+$ ]] || purge_mb=0

    # ── Stale installers ──────────────────────────────────────────────────────
    local installer_out installer_mb=0
    installer_out=$(run_installer_cleanup 2>&1)
    installer_mb=$(echo "$installer_out" | grep "Total reclaimable" | grep -oE '[0-9]+' | head -1)
    [[ "$installer_mb" =~ ^[0-9]+$ ]] || installer_mb=0

    # ── Universal binaries (slim) ────────────────────────────────────────────
    # Dry-run doesn't compute an exact savings estimate (it previews per-binary
    # full size, not the arm64-only delta), so report a count, not a size.
    local slim_out slim_count=0
    slim_out=$(run_slim 2>&1)
    slim_count=$(echo "$slim_out" | grep -c "${ICON_DRY}")

    DRY_RUN="$orig_dry"

    local clean_mb=$(( clean_kb / 1024 ))
    local grand_total=$(( clean_mb + purge_mb + installer_mb ))

    echo ""
    echo -e "${BOLD}$(printf '%.0s═' {1..70})${NC}"
    echo -e "  ${BOLD}Health Check — Summary${NC}"
    echo -e "${BOLD}$(printf '%.0s═' {1..70})${NC}"
    printf "  %-26s ~%-8s %s\n" "Caches/logs/leftovers:" "${clean_mb}MB" "${GRAY}(${clean_items} items) → maccleanup clean${NC}"
    printf "  %-26s ~%-8s %s\n" "Stale dev artifacts:" "${purge_mb}MB" "${GRAY}→ maccleanup purge${NC}"
    printf "  %-26s ~%-8s %s\n" "Old installers:" "${installer_mb}MB" "${GRAY}→ maccleanup installer${NC}"
    printf "  %-26s %-8s %s\n" "Universal binaries:" "${slim_count} app(s)" "${GRAY}→ maccleanup slim${NC}"
    echo ""
    echo -e "  ${GREEN}Estimated reclaimable: ~${grand_total}MB${NC}${GRAY} (plus whatever slim saves — size depends on each binary)${NC}"
    echo -e "${BOLD}$(printf '%.0s═' {1..70})${NC}"
    echo ""
}
