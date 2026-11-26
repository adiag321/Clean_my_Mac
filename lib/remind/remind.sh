#!/bin/bash
# lib/remind/remind.sh — Optional launchd nag reminder if it's been a while
# since the last real (non-dry-run) clean. Off by default.
# Source this file; do not execute directly.

MCU_REMIND_LABEL="com.maccleanup.reminder"
MCU_REMIND_PLIST="${HOME}/Library/LaunchAgents/${MCU_REMIND_LABEL}.plist"

_remind_is_enabled() {
    [[ -f "$MCU_REMIND_PLIST" ]]
}

# Persists the threshold into config.yaml's remind.days so --status and the
# daily launchd check both read the value --enable was actually called with,
# not just whatever config.yaml already had.
_remind_set_days_in_config() {
    local days="$1"
    [[ -f "$MCU_CONFIG_FILE" ]] || return 0

    if grep -q "^remind:" "$MCU_CONFIG_FILE"; then
        local tmp; tmp=$(mktemp)
        awk -v days="$days" '
            /^remind:/ { in_remind=1; print; next }
            in_remind && /^[a-zA-Z_]/ { in_remind=0 }
            in_remind && /^[[:space:]]+days:/ {
                sub(/days:[[:space:]]*[0-9]+/, "days: " days)
                print; next
            }
            { print }
        ' "$MCU_CONFIG_FILE" > "$tmp" && mv "$tmp" "$MCU_CONFIG_FILE"
    else
        printf '\nremind:\n  days: %s\n' "$days" >> "$MCU_CONFIG_FILE"
    fi
}

# ── Internal: invoked daily by launchd, not meant to be run by hand ──────────
# Finds the last RUN_END that followed a dry_run=false RUN_START, and fires a
# macOS notification if more days have passed than the configured threshold.
run_remind_check() {
    local days_threshold
    days_threshold=$(yaml_get "$MCU_CONFIG_FILE" "remind.days" 2>/dev/null)
    [[ "$days_threshold" =~ ^[0-9]+$ ]] || days_threshold=14

    [[ -f "$MCU_OPLOG_FILE" ]] || return 0

    local ts action size path cur_dry="false" last_ts=""
    while IFS=$'\t' read -r ts action size path; do
        [[ -z "$ts" ]] && continue
        case "$action" in
            RUN_START)
                case "$path" in
                    *"dry_run=true"*) cur_dry="true" ;;
                    *)                cur_dry="false" ;;
                esac
                ;;
            RUN_END)
                [[ "$cur_dry" == "false" ]] && last_ts="$ts"
                ;;
        esac
    done < "$MCU_OPLOG_FILE"

    [[ -z "$last_ts" ]] && return 0

    local last_epoch now_epoch days_elapsed
    last_epoch=$(date -j -f "%Y-%m-%dT%H:%M:%S" "$last_ts" "+%s" 2>/dev/null) || return 0
    now_epoch=$(date "+%s")
    days_elapsed=$(( (now_epoch - last_epoch) / 86400 ))

    if [[ "$days_elapsed" -ge "$days_threshold" ]]; then
        osascript -e "display notification \"It's been ${days_elapsed} days since your last clean — might be worth a run.\" with title \"MacCleanUp\"" >/dev/null 2>&1 || true
    fi
}

# ── CLI: enable/disable/status ────────────────────────────────────────────────
run_remind() {
    local action="${1:-status}"

    case "$action" in
        --enable|enable)
            local days="${2:-14}"
            [[ "$days" =~ ^[0-9]+$ ]] || days=14
            _remind_set_days_in_config "$days"

            mkdir -p "$HOME/Library/LaunchAgents"
            cat > "$MCU_REMIND_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${MCU_REMIND_LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>${MCU_ROOT}/maccleanup</string>
        <string>_remind-check</string>
    </array>
    <key>StartInterval</key>
    <integer>86400</integer>
    <key>RunAtLoad</key>
    <false/>
    <key>StandardErrorPath</key>
    <string>${HOME}/Library/Logs/maccleanup/remind.err.log</string>
</dict>
</plist>
EOF
            launchctl unload "$MCU_REMIND_PLIST" >/dev/null 2>&1 || true
            if launchctl load "$MCU_REMIND_PLIST" 2>/dev/null; then
                echo -e "${GREEN}${ICON_OK} Reminder enabled${NC} — a notification fires if it's been ${days}+ days since your last clean."
                mcu_oplog "enabled" "reminder (threshold: ${days} days)"
            else
                echo -e "${RED}Failed to load launchd agent. Check ${MCU_REMIND_PLIST}.${NC}"
                return 1
            fi
            ;;

        --disable|disable)
            if _remind_is_enabled; then
                launchctl unload "$MCU_REMIND_PLIST" >/dev/null 2>&1 || true
                rm -f "$MCU_REMIND_PLIST"
                echo -e "${YELLOW}Reminder disabled.${NC}"
                mcu_oplog "disabled" "reminder"
            else
                echo -e "${GRAY}Reminder is already disabled.${NC}"
            fi
            ;;

        --status|status|"")
            echo -e "${BOLD}MacCleanUp — Reminder Status${NC}"
            if _remind_is_enabled; then
                local days
                days=$(yaml_get "$MCU_CONFIG_FILE" "remind.days" 2>/dev/null)
                [[ "$days" =~ ^[0-9]+$ ]] || days=14
                echo -e "  ${GREEN}${ICON_OK} Enabled${NC} — checks daily via launchd, notifies after ${days}+ days since your last clean"
            else
                echo -e "  ${GRAY}${ICON_SKIP} Disabled${NC}"
                echo -e "  ${GRAY}Run: maccleanup remind --enable [days]  to enable (default 14 days)${NC}"
            fi
            ;;

        *)
            echo "Usage: maccleanup remind [--enable [days] | --disable | --status]"
            return 1
            ;;
    esac
}
