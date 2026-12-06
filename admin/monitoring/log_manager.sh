#!/usr/bin/env bash
# =============================================================================
# log_manager.sh — Linux Log Management, Analysis & Rotation Tool
# =============================================================================
# Author      : ACESVAGE
# Repository  : https://github.com/ACESVAGE/linux-admin-scripts
# Description : Interactive CLI tool for Linux log administration and incident
#               triage. Covers /var/log auditing, systemd journald exploration
#               and vacuuming, multi-distro log tailing, regex & preset threat
#               searching, auth log summaries, logrotate validation/creation,
#               checksummed log archiving, safe truncation, and alert watchdogs.
#
# Usage       : ./log_manager.sh  (or sudo ./log_manager.sh for full root features)
#               ./log_manager.sh --help
# Requirements: bash 4+, coreutils, grep, awk, sed, find, tar, gzip, sha256sum
# Optional    : systemd (journalctl), logrotate, xz
# Tested on   : Ubuntu 20.04+, Debian 11+, Fedora 38+, CentOS/RHEL 8+, Arch
# =============================================================================

set -euo pipefail

# ── Colours & Formatting ─────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
BOLD='\033[1m'
DIM='\033[2m'
RESET='\033[0m'

# ── Logging Helpers ──────────────────────────────────────────────────────────
log_info()    { echo -e "${BLUE}[INFO]${RESET}    $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${RESET}    $*"; }
log_error()   { echo -e "${RED}[ERROR]${RESET}   $*" >&2; }
log_success() { echo -e "${GREEN}[✔]${RESET}       $*"; }
log_section() { echo -e "\n${CYAN}${BOLD}══ $* ══${RESET}"; }

# ── Audit Logging ────────────────────────────────────────────────────────────
AUDIT_LOG="/var/log/log_manager_audit.log"

audit() {
    local action="$1"
    local details="$2"
    local run_user
    run_user="${SUDO_USER:-$(logname 2>/dev/null || echo "${USER:-unknown}")}"
    local timestamp
    timestamp="$(date '+%Y-%m-%d %H:%M:%S')"

    if [[ -w "$(dirname "$AUDIT_LOG")" ]]; then
        echo "$timestamp | USER=$run_user | ACTION=$action | $details" >> "$AUDIT_LOG" 2>/dev/null || true
    fi
}

# ── Privilege & Dependency Helpers ───────────────────────────────────────────
is_root() {
    [[ "${EUID:-$(id -u)}" -eq 0 ]]
}

require_root_for_action() {
    if ! is_root; then
        log_warn "This operation requires root privileges."
        echo -e "Please re-run with ${BOLD}sudo $0${RESET} to perform this action."
        return 1
    fi
    return 0
}

has_cmd() {
    command -v "$1" >/dev/null 2>&1
}

# Resolve first existing readable log path from candidate list
first_existing_log() {
    local candidate
    for candidate in "$@"; do
        if [[ -f "$candidate" && -r "$candidate" ]]; then
            echo "$candidate"
            return 0
        fi
    done
    return 1
}

# Prompt user to pick a common system log or supply a custom file path
select_log_file() {
    local syslog_path auth_path kern_path pkg_path web_err_path
    syslog_path="$(first_existing_log /var/log/syslog /var/log/messages || true)"
    auth_path="$(first_existing_log /var/log/auth.log /var/log/secure || true)"
    kern_path="$(first_existing_log /var/log/kern.log /var/log/dmesg || true)"
    pkg_path="$(first_existing_log /var/log/dpkg.log /var/log/dnf.log /var/log/yum.log /var/log/pacman.log || true)"
    web_err_path="$(first_existing_log /var/log/nginx/error.log /var/log/apache2/error.log /var/log/httpd/error_log || true)"

    echo -e "${BOLD}Available Log Sources:${RESET}" >&2
    echo "  1) System Log       (${syslog_path:-not found})" >&2
    echo "  2) Auth / Security  (${auth_path:-not found})" >&2
    echo "  3) Kernel Log       (${kern_path:-not found})" >&2
    echo "  4) Package Manager  (${pkg_path:-not found})" >&2
    echo "  5) Web Error Log    (${web_err_path:-not found})" >&2
    echo "  6) Custom File Path" >&2

    local choice selected=""
    read -rp "Select log source [1-6]: " choice

    case "$choice" in
        1) selected="$syslog_path" ;;
        2) selected="$auth_path" ;;
        3) selected="$kern_path" ;;
        4) selected="$pkg_path" ;;
        5) selected="$web_err_path" ;;
        6) read -rp "Enter full path to log file: " selected ;;
        *)
            log_error "Invalid selection."
            return 1
            ;;
    esac

    if [[ -z "$selected" || ! -f "$selected" ]]; then
        log_error "Log file not found or inaccessible: '${selected:-empty}'"
        return 1
    fi

    if [[ ! -r "$selected" ]]; then
        log_error "Permission denied reading '$selected'. Try running with sudo."
        return 1
    fi

    echo "$selected"
}

# =============================================================================
# MODULE 1 — /var/log OVERVIEW & SIZE AUDIT
# =============================================================================
log_overview_audit() {
    log_section "/var/log Overview & Size Audit"

    local log_dir="/var/log"
    if [[ ! -d "$log_dir" ]]; then
        log_error "Directory $log_dir does not exist on this system."
        return 1
    fi

    local total_size file_count rotated_count empty_count
    total_size="$(du -sh "$log_dir" 2>/dev/null | awk '{print $1}' || echo "N/A")"
    file_count="$(find "$log_dir" -type f 2>/dev/null | wc -l)"
    rotated_count="$(find "$log_dir" -type f \( -name '*.gz' -o -name '*.xz' -o -name '*.bz2' -o -regex '.*\.[0-9]+' \) 2>/dev/null | wc -l)"
    empty_count="$(find "$log_dir" -type f -empty 2>/dev/null | wc -l)"

    echo -e "${BOLD}Storage Summary:${RESET}"
    printf "  %-22s : %s\n" "Log Root" "$log_dir"
    printf "  %-22s : %s\n" "Total Disk Usage" "$total_size"
    printf "  %-22s : %s\n" "Total Log Files" "$file_count"
    printf "  %-22s : %s\n" "Rotated / Compressed" "$rotated_count"
    printf "  %-22s : %s\n" "Empty (0-byte) Files" "$empty_count"

    echo ""
    echo -e "${BOLD}Partition Usage for /var/log:${RESET}"
    df -h "$log_dir" 2>/dev/null | awk 'NR==1 || NR==2 {printf "  %s\n", $0}'

    echo ""
    echo -e "${BOLD}Top 15 Largest Files under /var/log:${RESET}"
    find "$log_dir" -type f -exec du -ah {} + 2>/dev/null \
        | sort -rh \
        | head -n 15 \
        | awk '{size=$1; $1=""; sub(/^ /, ""); printf "  %-10s %s\n", size, $0}' || true

    echo ""
    echo -e "${BOLD}Recently Modified Logs (Last 24 Hours):${RESET}"
    find "$log_dir" -type f -mtime -1 -printf "  %TY-%Tm-%Td %TH:%TM  %p\n" 2>/dev/null \
        | sort -r \
        | head -n 12 || true

    audit "LOG_OVERVIEW" "TOTAL_SIZE=$total_size FILES=$file_count"
}

# =============================================================================
# MODULE 2 — SYSTEMD JOURNALD & KERNEL LOG EXPLORER
# =============================================================================
journald_explorer() {
    log_section "Systemd Journald & Kernel Log Explorer"

    if ! has_cmd journalctl; then
        log_warn "journalctl not found. This system may not use systemd."
        if has_cmd dmesg; then
            log_info "Showing last 30 kernel ring buffer lines (dmesg):"
            dmesg -T 2>/dev/null | tail -n 30 || dmesg | tail -n 30
        fi
        return 0
    fi

    echo -e "${BOLD}Current Journal Disk Usage:${RESET}"
    journalctl --disk-usage 2>/dev/null || log_warn "Unable to query journal disk usage."

    echo ""
    echo "  1) View errors & critical entries (current boot, priority err..emerg)"
    echo "  2) Filter logs by systemd unit / service"
    echo "  3) View logs from previous boot (-b -1)"
    echo "  4) Follow live journal stream (Ctrl+C to stop)"
    echo "  5) View kernel ring buffer (journalctl -k)"
    echo "  6) Vacuum journal logs (by size or age — requires root)"
    echo "  7) Back to Main Menu"
    echo ""

    local sub
    read -rp "Select action [1-7]: " sub

    case "$sub" in
        1)
            local lines
            read -rp "How many recent lines to display? [default: 50]: " lines
            lines="${lines:-50}"
            journalctl -b -p err..emerg -n "$lines" --no-pager || true
            audit "JOURNAL_ERRORS" "LINES=$lines"
            ;;
        2)
            local unit lines
            read -rp "Enter systemd unit name (e.g. ssh, sshd, nginx, docker): " unit
            if [[ -z "$unit" ]]; then
                log_error "Unit name cannot be empty."
                return 1
            fi
            read -rp "How many recent lines to display? [default: 50]: " lines
            lines="${lines:-50}"
            journalctl -u "$unit" -n "$lines" --no-pager || true
            audit "JOURNAL_UNIT" "UNIT=$unit LINES=$lines"
            ;;
        3)
            local lines
            read -rp "How many lines from end of previous boot? [default: 50]: " lines
            lines="${lines:-50}"
            journalctl -b -1 -n "$lines" --no-pager || log_warn "Persistent journal may not be enabled (/var/log/journal)."
            audit "JOURNAL_PREV_BOOT" "LINES=$lines"
            ;;
        4)
            log_info "Streaming live journalctl output (press Ctrl+C to return)..."
            trap 'echo ""; log_info "Stopped live journal stream."' INT
            journalctl -f || true
            trap - INT
            ;;
        5)
            journalctl -k -n 50 --no-pager || true
            audit "JOURNAL_KERNEL" "LINES=50"
            ;;
        6)
            require_root_for_action || return 1
            echo "  a) Vacuum by max size (e.g. 200M, 1G)"
            echo "  b) Vacuum by age (e.g. 7d, 2weeks)"
            local vmode val
            read -rp "Choose vacuum mode [a/b]: " vmode
            case "${vmode,,}" in
                a)
                    read -rp "Keep max journal size [default: 200M]: " val
                    val="${val:-200M}"
                    journalctl --vacuum-size="$val"
                    audit "JOURNAL_VACUUM" "SIZE=$val"
                    ;;
                b)
                    read -rp "Delete entries older than [default: 14d]: " val
                    val="${val:-14d}"
                    journalctl --vacuum-time="$val"
                    audit "JOURNAL_VACUUM" "TIME=$val"
                    ;;
                *)
                    log_error "Invalid vacuum option."
                    ;;
            esac
            ;;
        7) return 0 ;;
        *) log_error "Invalid selection." ;;
    esac
}

# =============================================================================
# MODULE 3 — LIVE LOG TAIL & VIEWER
# =============================================================================
live_log_viewer() {
    log_section "Live Log Tail & Viewer"

    local target_log
    target_log="$(select_log_file)" || return 1

    local mode
    echo ""
    echo "  1) Snapshot tail (last N lines)"
    echo "  2) Live follow (tail -f, Ctrl+C to stop)"
    read -rp "Choose mode [1-2, default: 1]: " mode
    mode="${mode:-1}"

    case "$mode" in
        1)
            local lines
            read -rp "Number of lines [default: 40]: " lines
            lines="${lines:-40}"
            echo -e "\n${DIM}── Last $lines lines of $target_log ──${RESET}"
            tail -n "$lines" "$target_log"
            audit "VIEW_LOG_TAIL" "FILE=$target_log LINES=$lines"
            ;;
        2)
            log_info "Following $target_log (press Ctrl+C to stop)..."
            trap 'echo ""; log_info "Stopped following log."' INT
            tail -n 20 -f "$target_log" || true
            trap - INT
            audit "FOLLOW_LOG" "FILE=$target_log"
            ;;
        *)
            log_error "Invalid mode."
            ;;
    esac
}

# =============================================================================
# MODULE 4 — PATTERN SEARCH & INCIDENT GREP ENGINE
# =============================================================================
run_grep_search() {
    local pattern="$1"
    local target="$2"
    local context="${3:-0}"
    local label="$4"

    echo -e "\n${BOLD}Searching for [${label}] in ${target}...${RESET}"
    local total_hits=0

    if [[ -d "$target" ]]; then
        total_hits="$(grep -rnEI "$pattern" "$target" --exclude='*.gz' --exclude='*.xz' --exclude='*.bz2' 2>/dev/null | wc -l || true)"
        echo -e "${BOLD}Total matches (plaintext logs):${RESET} ${CYAN}${total_hits}${RESET}\n"
        if (( total_hits > 0 )); then
            grep -rnEI --color=always -C "$context" "$pattern" "$target" \
                --exclude='*.gz' --exclude='*.xz' --exclude='*.bz2' 2>/dev/null \
                | head -n 80 || true
        else
            log_info "No matching entries found."
        fi
    else
        total_hits="$(grep -cEI "$pattern" "$target" 2>/dev/null || true)"
        echo -e "${BOLD}Total matches:${RESET} ${CYAN}${total_hits}${RESET}\n"
        if (( total_hits > 0 )); then
            grep -nEI --color=always -C "$context" "$pattern" "$target" 2>/dev/null \
                | head -n 80 || true
        else
            log_info "No matching entries found."
        fi
    fi

    audit "GREP_SEARCH" "LABEL=$label TARGET=$target HITS=$total_hits"
}

pattern_search_engine() {
    log_section "Pattern Search & Incident Grep Engine"

    echo -e "${BOLD}Search Presets:${RESET}"
    echo "  1) Failed authentication / invalid user / sudo failures"
    echo "  2) Out-of-Memory (OOM) killer & memory exhaustion events"
    echo "  3) Kernel panics, segfaults & hardware/I/O errors"
    echo "  4) Service crashes, timeouts & critical errors"
    echo "  5) HTTP 4xx/5xx server errors (web logs)"
    echo "  6) Custom regex / keyword search"
    echo ""

    local preset pattern label default_target="/var/log"
    read -rp "Select preset [1-6]: " preset

    case "$preset" in
        1)
            label="Auth Failures"
            pattern="(Failed password|Invalid user|authentication failure|pam_unix.*auth|COMMAND=.*FAILED)"
            default_target="$(first_existing_log /var/log/auth.log /var/log/secure || echo "/var/log")"
            ;;
        2)
            label="OOM & Memory Events"
            pattern="(Out of memory|Killed process|oom-killer|invoked oom-killer|Cannot allocate memory)"
            ;;
        3)
            label="Kernel & Hardware Errors"
            pattern="(segfault|kernel panic|I/O error|EXT4-fs error|XFS.*error|Call Trace)"
            ;;
        4)
            label="Critical Service Errors"
            pattern="(CRITICAL|FATAL|emerg|segfault|core dumped|failed with result)"
            ;;
        5)
            label="HTTP 5xx Errors"
            pattern='" (500|502|503|504) '
            default_target="$(first_existing_log /var/log/nginx/access.log /var/log/apache2/access.log /var/log/httpd/access_log || echo "/var/log")"
            ;;
        6)
            read -rp "Enter regex or keyword pattern: " pattern
            if [[ -z "$pattern" ]]; then
                log_error "Search pattern cannot be empty."
                return 1
            fi
            label="Custom: $pattern"
            ;;
        *)
            log_error "Invalid preset."
            return 1
            ;;
    esac

    local target context
    read -rp "Target file or directory [default: $default_target]: " target
    target="${target:-$default_target}"
    if [[ ! -e "$target" ]]; then
        log_error "Target does not exist: $target"
        return 1
    fi

    read -rp "Context lines before/after match [default: 0]: " context
    context="${context:-0}"
    if [[ ! "$context" =~ ^[0-9]+$ ]]; then
        log_warn "Invalid context number; using 0."
        context=0
    fi

    run_grep_search "$pattern" "$target" "$context" "$label"
}

# =============================================================================
# MODULE 5 — AUTH & SECURITY LOG SUMMARY
# =============================================================================
auth_security_summary() {
    log_section "Auth & Security Log Summary"

    local auth_file
    auth_file="$(first_existing_log /var/log/auth.log /var/log/secure || true)"

    local tmp_auth
    tmp_auth="$(mktemp)"
    trap 'rm -f "${tmp_auth:-}"' RETURN

    if [[ -n "$auth_file" ]]; then
        log_info "Analyzing $auth_file..."
        cat "$auth_file" > "$tmp_auth" 2>/dev/null || {
            log_error "Cannot read $auth_file (run with sudo)."
            return 1
        }
    elif has_cmd journalctl; then
        log_info "No plaintext auth.log/secure found; querying systemd journal for ssh/sudo..."
        journalctl -u ssh -u sshd -t sudo -t su --no-pager -n 5000 > "$tmp_auth" 2>/dev/null || true
    else
        log_error "No readable authentication logs or journalctl available."
        return 1
    fi

    local failed_count accepted_count invalid_user_count sudo_count
    failed_count="$(grep -cE "Failed password|authentication failure" "$tmp_auth" || true)"
    accepted_count="$(grep -cE "Accepted (password|publickey|keyboard-interactive)" "$tmp_auth" || true)"
    invalid_user_count="$(grep -c "Invalid user" "$tmp_auth" || true)"
    sudo_count="$(grep -c "sudo:.*COMMAND=" "$tmp_auth" || true)"

    echo -e "${BOLD}Authentication Counters:${RESET}"
    printf "  %-26s : ${RED}%s${RESET}\n" "Failed Login Attempts" "$failed_count"
    printf "  %-26s : ${YELLOW}%s${RESET}\n" "Invalid User Probes" "$invalid_user_count"
    printf "  %-26s : ${GREEN}%s${RESET}\n" "Accepted SSH Logins" "$accepted_count"
    printf "  %-26s : ${CYAN}%s${RESET}\n" "Sudo Executions" "$sudo_count"

    echo ""
    echo -e "${BOLD}Top 10 Source IPs (Failed Passwords):${RESET}"
    grep -E "Failed password" "$tmp_auth" \
        | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' \
        | sort | uniq -c | sort -nr | head -n 10 \
        | awk '{printf "  %-6s attempts  %s\n", $1, $2}' || echo "  None detected"

    echo ""
    echo -e "${BOLD}Top 10 Targeted Usernames (Failed Logins):${RESET}"
    grep -E "Failed password" "$tmp_auth" \
        | sed -nE 's/.*Failed password for (invalid user )?([^ ]+) from .*/\2/p' \
        | sort | uniq -c | sort -nr | head -n 10 \
        | awk '{printf "  %-6s attempts  %s\n", $1, $2}' || echo "  None detected"

    echo ""
    echo -e "${BOLD}Last 5 Accepted SSH Sessions:${RESET}"
    grep -E "Accepted (password|publickey)" "$tmp_auth" | tail -n 5 || echo "  None recorded"

    audit "AUTH_SUMMARY" "FAILED=$failed_count ACCEPTED=$accepted_count SUDO=$sudo_count"
}

# =============================================================================
# MODULE 6 — LOGROTATE INSPECTOR, DRY-RUN & POLICY GENERATOR
# =============================================================================
logrotate_manager() {
    log_section "Logrotate Inspector & Policy Manager"

    if ! has_cmd logrotate; then
        log_warn "logrotate is not installed on this system."
    fi

    echo "  1) Inspect /etc/logrotate.conf & list /etc/logrotate.d/ policies"
    echo "  2) View a specific /etc/logrotate.d/ policy file"
    echo "  3) Run dry-run validation (logrotate -d)"
    echo "  4) Create a new logrotate policy (requires root)"
    echo "  5) Back to Main Menu"
    echo ""

    local sub
    read -rp "Select action [1-5]: " sub

    case "$sub" in
        1)
            if [[ -f /etc/logrotate.conf ]]; then
                echo -e "${BOLD}/etc/logrotate.conf (active directives):${RESET}"
                grep -vE '^\s*(#|$)' /etc/logrotate.conf | sed 's/^/  /'
            fi
            echo ""
            echo -e "${BOLD}Policies in /etc/logrotate.d/:${RESET}"
            if [[ -d /etc/logrotate.d ]]; then
                ls -lh /etc/logrotate.d/ | sed 's/^/  /'
            else
                log_warn "/etc/logrotate.d not found."
            fi
            audit "LOGROTATE_INSPECT" "LISTED"
            ;;
        2)
            local policy
            read -rp "Enter policy filename in /etc/logrotate.d/ (e.g. rsyslog, nginx): " policy
            local path="/etc/logrotate.d/$policy"
            if [[ -f "$path" ]]; then
                echo -e "\n${BOLD}Contents of $path:${RESET}"
                cat "$path"
            else
                log_error "Policy not found: $path"
            fi
            ;;
        3)
            has_cmd logrotate || { log_error "logrotate command missing."; return 1; }
            local cfg="/etc/logrotate.conf"
            read -rp "Config file to dry-run test [default: $cfg]: " custom_cfg
            cfg="${custom_cfg:-$cfg}"
            if [[ ! -f "$cfg" ]]; then
                log_error "Config file not found: $cfg"
                return 1
            fi
            log_info "Running dry-run: logrotate -d $cfg (no files modified)..."
            logrotate -d "$cfg" 2>&1 | tail -n 60 || true
            audit "LOGROTATE_DRYRUN" "CONFIG=$cfg"
            ;;
        4)
            require_root_for_action || return 1
            local pname log_glob freq rotate_cnt compress_opt
            read -rp "New policy name (e.g. myapp): " pname
            if [[ -z "$pname" || ! "$pname" =~ ^[a-zA-Z0-9._-]+$ ]]; then
                log_error "Invalid policy name. Use alphanumeric, dot, underscore, or dash."
                return 1
            fi
            read -rp "Target log path/glob (e.g. /var/log/myapp/*.log): " log_glob
            [[ -z "$log_glob" ]] && { log_error "Log path cannot be empty."; return 1; }

            read -rp "Rotation frequency (daily/weekly/monthly) [default: weekly]: " freq
            freq="${freq:-weekly}"
            if [[ ! "$freq" =~ ^(daily|weekly|monthly)$ ]]; then
                log_error "Frequency must be daily, weekly, or monthly."
                return 1
            fi

            read -rp "Number of rotated archives to keep [default: 8]: " rotate_cnt
            rotate_cnt="${rotate_cnt:-8}"
            if [[ ! "$rotate_cnt" =~ ^[0-9]+$ ]]; then
                log_error "Rotate count must be an integer."
                return 1
            fi

            read -rp "Compress rotated logs? [Y/n]: " compress_opt
            local compress_block="    compress
    delaycompress"
            [[ "${compress_opt,,}" == "n" ]] && compress_block=""

            local dest="/etc/logrotate.d/$pname"
            cat <<EOF > "$dest"
$log_glob {
    $freq
    rotate $rotate_cnt
    missingok
    notifempty
$compress_block
    copytruncate
    dateext
}
EOF
            chmod 644 "$dest"
            log_success "Created logrotate policy at $dest"
            if has_cmd logrotate; then
                log_info "Validating new policy with logrotate -d..."
                logrotate -d "$dest" 2>&1 | tail -n 20 || true
            fi
            audit "LOGROTATE_CREATE" "POLICY=$dest TARGET=$log_glob FREQ=$freq"
            ;;
        5) return 0 ;;
        *) log_error "Invalid selection." ;;
    esac
}

# =============================================================================
# MODULE 7 — LOG ARCHIVING, SAFE TRUNCATION & CLEANUP
# =============================================================================
log_archive_cleanup() {
    log_section "Log Archiving, Safe Truncation & Cleanup"

    echo "  1) Archive logs older than N days (.tar.gz + SHA-256 manifest)"
    echo "  2) Safely truncate a large active log (truncate -s 0 — preserves inode)"
    echo "  3) Clean up old rotated archives (*.gz / *.xz / *.[0-9] older than N days)"
    echo "  4) Back to Main Menu"
    echo ""

    local sub
    read -rp "Select action [1-4]: " sub

    case "$sub" in
        1)
            require_root_for_action || return 1
            local src_dir="/var/log"
            local out_dir="/var/backups/logs"
            local days
            read -rp "Source log directory [default: $src_dir]: " custom_src
            src_dir="${custom_src:-$src_dir}"
            [[ -d "$src_dir" ]] || { log_error "Directory not found: $src_dir"; return 1; }

            read -rp "Archive files modified more than N days ago [default: 14]: " days
            days="${days:-14}"
            [[ "$days" =~ ^[0-9]+$ ]] || { log_error "Days must be a non-negative integer."; return 1; }

            read -rp "Destination archive directory [default: $out_dir]: " custom_out
            out_dir="${custom_out:-$out_dir}"
            mkdir -p "$out_dir"

            local file_list
            file_list="$(mktemp)"
            trap 'rm -f "${file_list:-}"' RETURN

            find "$src_dir" -type f -mtime +"$days" > "$file_list" 2>/dev/null || true
            local count
            count="$(wc -l < "$file_list")"
            if (( count == 0 )); then
                log_info "No log files in $src_dir older than $days days."
                return 0
            fi

            local stamp archive_file
            stamp="$(date '+%Y%m%d_%H%M%S')"
            archive_file="${out_dir}/logs_archive_${stamp}.tar.gz"

            log_info "Archiving $count file(s) into $archive_file..."
            tar -czf "$archive_file" -T "$file_list" 2>/dev/null
            sha256sum "$archive_file" > "${archive_file}.sha256"
            log_success "Archive created: $archive_file"
            log_success "Checksum saved : ${archive_file}.sha256"

            local remove_src
            read -rp "Delete original archived files older than $days days? [y/N]: " remove_src
            if [[ "${remove_src,,}" =~ ^y ]]; then
                while IFS= read -r f; do
                    rm -f "$f"
                done < "$file_list"
                log_success "Removed $count archived source file(s)."
            fi
            audit "LOG_ARCHIVE" "ARCHIVE=$archive_file COUNT=$count DAYS=$days"
            ;;
        2)
            require_root_for_action || return 1
            local target_file
            read -rp "Enter full path of active log file to truncate: " target_file
            if [[ -z "$target_file" || ! -f "$target_file" ]]; then
                log_error "File does not exist: '${target_file:-empty}'"
                return 1
            fi
            local before_size confirm
            before_size="$(du -h "$target_file" | awk '{print $1}')"
            log_warn "Truncating '$target_file' (current size: $before_size) to 0 bytes."
            read -rp "Type TRUNCATE to confirm: " confirm
            if [[ "$confirm" != "TRUNCATE" ]]; then
                log_info "Truncation cancelled."
                return 0
            fi
            truncate -s 0 "$target_file"
            log_success "Truncated '$target_file' safely without breaking open file descriptors."
            audit "LOG_TRUNCATE" "FILE=$target_file PREV_SIZE=$before_size"
            ;;
        3)
            require_root_for_action || return 1
            local days confirm
            read -rp "Delete rotated/compressed logs older than N days [default: 30]: " days
            days="${days:-30}"
            [[ "$days" =~ ^[0-9]+$ ]] || { log_error "Days must be a non-negative integer."; return 1; }

            echo -e "${BOLD}Preview of files matching cleanup criteria:${RESET}"
            local matches
            matches="$(find /var/log -type f \( -name '*.gz' -o -name '*.xz' -o -name '*.bz2' -o -regex '.*\.[0-9]+' \) -mtime +"$days" 2>/dev/null || true)"
            if [[ -z "$matches" ]]; then
                log_info "No rotated archives older than $days days found."
                return 0
            fi
            echo "$matches" | sed 's/^/  /'
            read -rp "Proceed with deleting these rotated files? [y/N]: " confirm
            if [[ "${confirm,,}" =~ ^y ]]; then
                find /var/log -type f \( -name '*.gz' -o -name '*.xz' -o -name '*.bz2' -o -regex '.*\.[0-9]+' \) -mtime +"$days" -delete 2>/dev/null
                log_success "Rotated archives older than $days days cleaned up."
                audit "LOG_CLEANUP" "DAYS=$days"
            else
                log_info "Cleanup cancelled."
            fi
            ;;
        4) return 0 ;;
        *) log_error "Invalid selection." ;;
    esac
}

# =============================================================================
# MODULE 8 — AUTOMATED LOG WATCHDOG GENERATOR
# =============================================================================
setup_log_watchdog() {
    log_section "Automated Log Watchdog Setup"

    local target_script="/usr/local/bin/log_watchdog.sh"
    local alert_log="/var/log/log_watchdog_alerts.log"
    local max_mb err_threshold

    read -rp "Watchdog script destination [default: $target_script]: " custom_script
    target_script="${custom_script:-$target_script}"

    read -rp "Alert log destination [default: $alert_log]: " custom_alert
    alert_log="${custom_alert:-$alert_log}"

    read -rp "Flag individual logs larger than (MB) [default: 500]: " max_mb
    max_mb="${max_mb:-500}"
    [[ "$max_mb" =~ ^[0-9]+$ ]] || max_mb=500

    read -rp "Failed SSH login alert threshold (last 200 lines) [default: 20]: " err_threshold
    err_threshold="${err_threshold:-20}"
    [[ "$err_threshold" =~ ^[0-9]+$ ]] || err_threshold=20

    local tmp_script
    tmp_script="$(mktemp)"
    cat <<'EOF' > "$tmp_script"
#!/usr/bin/env bash
# Standalone Log Watchdog generated by log_manager.sh
set -euo pipefail

ALERT_LOG="__ALERT_LOG__"
MAX_MB=__MAX_MB__
AUTH_ERR_TH=__AUTH_ERR_TH__

record_alert() {
    local msg="[LOG WATCHDOG $(date '+%Y-%m-%d %H:%M:%S')] $*"
    echo "$msg" >> "$ALERT_LOG"
    logger -t log-watchdog "$msg" 2>/dev/null || true
}

# 1. Oversized log check
while IFS= read -r oversized; do
    [[ -n "$oversized" ]] && record_alert "Oversized log detected (> ${MAX_MB}MB): $oversized"
done < <(find /var/log -type f -size +"${MAX_MB}"M 2>/dev/null || true)

# 2. Recent auth brute-force burst check
for auth in /var/log/auth.log /var/log/secure; do
    if [[ -r "$auth" ]]; then
        hits="$(tail -n 200 "$auth" | grep -cE 'Failed password|Invalid user' || true)"
        if (( hits >= AUTH_ERR_TH )); then
            record_alert "High failed auth rate in $auth: $hits hits in last 200 lines"
        fi
        break
    fi
done
EOF

    sed -i "s|__ALERT_LOG__|$alert_log|g" "$tmp_script"
    sed -i "s|__MAX_MB__|$max_mb|g" "$tmp_script"
    sed -i "s|__AUTH_ERR_TH__|$err_threshold|g" "$tmp_script"

    if is_root; then
        mkdir -p "$(dirname "$target_script")" "$(dirname "$alert_log")"
        mv "$tmp_script" "$target_script"
        chmod +x "$target_script"
        log_success "Watchdog deployed to $target_script"

        local cron_choice
        read -rp "Install a 15-minute root cron job for this watchdog? [y/N]: " cron_choice
        if [[ "${cron_choice,,}" =~ ^y ]]; then
            (crontab -l 2>/dev/null | grep -v "$target_script" || true; echo "*/15 * * * * $target_script") | crontab -
            log_success "Crontab entry installed (runs every 15 minutes)."
        fi
    else
        local local_out="./log_watchdog.sh"
        mv "$tmp_script" "$local_out"
        chmod +x "$local_out"
        log_warn "Non-root user: saved watchdog script locally at $local_out"
        log_info "Copy to $target_script with sudo to install system-wide."
    fi

    audit "SETUP_LOG_WATCHDOG" "SCRIPT=$target_script MAX_MB=$max_mb AUTH_TH=$err_threshold"
}

# =============================================================================
# MODULE 9 — VIEW AUDIT LOG
# =============================================================================
view_audit_log() {
    log_section "Log Manager Audit Log — $AUDIT_LOG"
    if [[ -f "$AUDIT_LOG" ]]; then
        echo -e "${BOLD}Last 30 audit entries:${RESET}"
        tail -n 30 "$AUDIT_LOG"
    else
        log_warn "No audit log found at '$AUDIT_LOG' yet."
    fi
}

# =============================================================================
# CLI HELP & MAIN INTERACTIVE MENU
# =============================================================================
show_help() {
    cat <<EOF
log_manager.sh — Linux Log Management, Analysis & Rotation Tool

Usage:
  ./log_manager.sh           Launch interactive log administration menu
  sudo ./log_manager.sh      Launch with root access for vacuum/archive/logrotate
  ./log_manager.sh --help    Show this help message
EOF
}

main_menu() {
    while true; do
        echo ""
        echo -e "${CYAN}${BOLD}╔═══════════════════════════════════════════════════════════════╗${RESET}"
        echo -e "${CYAN}${BOLD}║          Linux Log Management & Analysis Tool v1.0            ║${RESET}"
        echo -e "${CYAN}${BOLD}║                     github.com/ACESVAGE                       ║${RESET}"
        echo -e "${CYAN}${BOLD}╚═══════════════════════════════════════════════════════════════╝${RESET}"
        echo ""
        echo "  1) /var/log Overview & Size Audit (disk usage, largest/recent logs)"
        echo "  2) Systemd Journald & Kernel Explorer (journalctl, units, vacuum)"
        echo "  3) Live Log Tail & Multi-Log Viewer (snapshot tail / live follow)"
        echo "  4) Pattern Search & Incident Grep Engine (presets & custom regex)"
        echo "  5) Auth & Security Log Summary (top failed IPs, users, sudo audit)"
        echo "  6) Logrotate Inspector & Policy Manager (dry-run & policy builder)"
        echo "  7) Log Archiving, Safe Truncation & Cleanup (tar.gz + sha256sum)"
        echo "  8) Automated Log Watchdog Setup (cron & threshold alerts)"
        echo "  9) View Audit Log"
        echo " 10) Exit"
        echo ""
        read -rp "Select an option [1-10]: " choice

        case "$choice" in
            1)  log_overview_audit ;;
            2)  journald_explorer ;;
            3)  live_log_viewer ;;
            4)  pattern_search_engine ;;
            5)  auth_security_summary ;;
            6)  logrotate_manager ;;
            7)  log_archive_cleanup ;;
            8)  setup_log_watchdog ;;
            9)  view_audit_log ;;
            10) log_info "Exiting Log Manager. Keep your logs clean & audited!"; exit 0 ;;
            *)  log_error "Invalid option. Please choose a number between 1 and 10." ;;
        esac
    done
}

# =============================================================================
# ENTRY POINT
# =============================================================================
if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    show_help
    exit 0
fi

main_menu
