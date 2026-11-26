#!/bin/bash
# lib/core/oplog.sh — Operation log: record every destructive action.
# Source this file; do not execute directly.

MCU_OPLOG_DIR="${HOME}/Library/Logs/maccleanup"
MCU_OPLOG_FILE=""
MCU_OPLOG_ENABLED=true

# ── Initialize op-log for this run ────────────────────────────────────────────
oplog_init() {
    [[ "${MCU_NO_OPLOG:-}" == "1" ]] && {
        MCU_OPLOG_ENABLED=false; return 0
    }
    mkdir -p "$MCU_OPLOG_DIR" 2>/dev/null || true
    MCU_OPLOG_FILE="${MCU_OPLOG_DIR}/operations.log"
}

# ── Record an operation ────────────────────────────────────────────────────────
# Usage: mcu_oplog <action> <path> [size]
mcu_oplog() {
    $MCU_OPLOG_ENABLED || return 0
    [[ -z "$MCU_OPLOG_FILE" ]] && return 0
    local action="$1" path="$2" size="${3:-}"
    local ts
    ts=$(date '+%Y-%m-%dT%H:%M:%S')
    [[ -d "$MCU_OPLOG_DIR" ]] || mkdir -p "$MCU_OPLOG_DIR" 2>/dev/null || true
    printf '%s\t%s\t%s\t%s\n' "$ts" "$action" "${size:-?}" "$path" >> "$MCU_OPLOG_FILE" 2>/dev/null || true
}

# ── Record the start of a run ─────────────────────────────────────────────────
oplog_start() {
    $MCU_OPLOG_ENABLED || return 0
    [[ -z "$MCU_OPLOG_FILE" ]] && return 0
    local cmd="$1"
    local ts
    ts=$(date '+%Y-%m-%dT%H:%M:%S')
    [[ -d "$MCU_OPLOG_DIR" ]] || mkdir -p "$MCU_OPLOG_DIR" 2>/dev/null || true
    printf '\n%s\tRUN_START\t-\tcmp %s (dry_run=%s)\n' "$ts" "$cmd" "${DRY_RUN:-false}" >> "$MCU_OPLOG_FILE" 2>/dev/null || true
}

# ── Record the end of a run ───────────────────────────────────────────────────
oplog_end() {
    $MCU_OPLOG_ENABLED || return 0
    [[ -z "$MCU_OPLOG_FILE" ]] && return 0
    local freed_kb="$1" items="$2"
    local ts
    ts=$(date '+%Y-%m-%dT%H:%M:%S')
    [[ -d "$MCU_OPLOG_DIR" ]] || mkdir -p "$MCU_OPLOG_DIR" 2>/dev/null || true
    printf '%s\tRUN_END\t~%sMB\t%s items\n' "$ts" "$(( freed_kb / 1024 ))" "$items" >> "$MCU_OPLOG_FILE" 2>/dev/null || true
}

# ── Lifetime stats across every logged run ────────────────────────────────────
# Dry-run previews still log RUN_START/RUN_END (so you can see what a run
# would have freed), but they must not count toward "lifetime freed" — only
# the RUN_END that follows a RUN_START with dry_run=false is real. Individual
# item lines (cleaned/removed/truncated/...) are always real: safe_clean_dir
# et al. never call mcu_oplog from their DRY_RUN branch.
oplog_stats() {
    if [[ ! -f "$MCU_OPLOG_FILE" ]] || [[ ! -s "$MCU_OPLOG_FILE" ]]; then
        echo "No operation log found at: $MCU_OPLOG_FILE"
        return 0
    fi

    local ts action size path
    local cur_dry="false" real_runs=0 dry_runs=0 real_freed_kb=0
    local first_ts="" last_ts=""
    local label_tmp; label_tmp=$(mktemp)

    while IFS=$'\t' read -r ts action size path; do
        [[ -z "$ts" ]] && continue
        [[ -z "$first_ts" ]] && first_ts="$ts"
        last_ts="$ts"

        case "$action" in
            RUN_START)
                case "$path" in
                    *"dry_run=true"*) cur_dry="true" ;;
                    *)                cur_dry="false" ;;
                esac
                ;;
            RUN_END)
                if [[ "$cur_dry" == "false" ]]; then
                    real_runs=$(( real_runs + 1 ))
                    local mb="${size#\~}"; mb="${mb%MB}"
                    [[ "$mb" =~ ^[0-9]+$ ]] && real_freed_kb=$(( real_freed_kb + mb * 1024 ))
                else
                    dry_runs=$(( dry_runs + 1 ))
                fi
                ;;
            *)
                # Item-level action — always real; tally by display label.
                path_label "$path" >> "$label_tmp"
                ;;
        esac
    done < "$MCU_OPLOG_FILE"

    echo -e "${BOLD}MacCleanUp — Lifetime Stats${NC}"
    echo ""
    echo -e "  Real clean runs:   ${real_runs}  ${GRAY}(+ ${dry_runs} dry-run previews, not counted below)${NC}"
    echo -e "  Lifetime freed:    ~$(( real_freed_kb / 1024 ))MB"
    if [[ "$real_runs" -gt 0 ]]; then
        echo -e "  Avg per run:       ~$(( real_freed_kb / 1024 / real_runs ))MB"
    fi
    echo -e "  First logged run:  ${first_ts:-?}"
    echo -e "  Most recent run:   ${last_ts:-?}"

    if [[ -s "$label_tmp" ]]; then
        echo ""
        echo -e "${BOLD}Top cleaned categories (by item count):${NC}"
        sort "$label_tmp" | uniq -c | sort -rn | head -5 | while read -r count label; do
            printf "  %4d×  %s\n" "$count" "$label"
        done
    fi
    rm -f "$label_tmp"
}

# ── Print or clear history ──────────────────────────────────────────────────────
# Usage: oplog_history [--json|--clear|--stats]
oplog_history() {
    if [[ "${1:-}" == "--stats" ]]; then
        oplog_stats
        return 0
    fi

    if [[ "${1:-}" == "--clear" ]]; then
        if [[ -f "$MCU_OPLOG_FILE" ]]; then
            > "$MCU_OPLOG_FILE"
            echo -e "${GREEN}${ICON_OK} Operation log cleared.${NC}"
        else
            echo "No operation log found to clear."
        fi
        return 0
    fi

    local json_mode=false
    [[ "${1:-}" == "--json" ]] && json_mode=true

    if [[ ! -f "$MCU_OPLOG_FILE" ]] || [[ ! -s "$MCU_OPLOG_FILE" ]]; then
        echo "No operation log found at: $MCU_OPLOG_FILE"
        return 0
    fi

    if $json_mode; then
        echo "["
        local first=true
        while IFS=$'\t' read -r ts action size path; do
            [[ -z "$ts" ]] && continue
            $first || echo ","
            first=false
            printf '  {"timestamp":"%s","action":"%s","size":"%s","path":"%s"}' \
                "$ts" "$action" "$size" "$path"
        done < "$MCU_OPLOG_FILE"
        echo ""
        echo "]"
    else
        echo -e "${BOLD}MacCleanUp — Operation History${NC} (${MCU_OPLOG_FILE})"
        echo ""
        printf "%-20s  %-12s  %-10s  %s\n" "TIMESTAMP" "ACTION" "SIZE" "TARGET"
        printf "%-20s  %-12s  %-10s  %s\n" "--------------------" "------------" "----------" "----------------------------------------"
        while IFS=$'\t' read -r ts action size path; do
            [[ -z "$ts" ]] && continue
            printf "%-20s  %-12s  %-10s  %s\n" "$ts" "$action" "$size" "$path"
        done < "$MCU_OPLOG_FILE"
    fi
}

