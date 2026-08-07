#!/usr/bin/env bash
#
# health-check.sh — disk, xotira va xizmatlar holatini tekshiradi.
# Muammo topilsa Telegram orqali xabar yuboradi (ixtiyoriy).
#
# Ishlatish:
#   ./health-check.sh                     # standart chegara 85%
#   ./health-check.sh -t 90               # chegarani 90% ga o'zgartirish
#   ./health-check.sh -s nginx,sshd       # tekshiriladigan xizmatlar
#
# Telegram uchun muhit o'zgaruvchilari:
#   export TG_TOKEN="bot tokeni"
#   export TG_CHAT="chat id"
#
# Cron misoli (har 15 daqiqada):
#   */15 * * * * /opt/scripts/health-check.sh -t 85 >> /var/log/health-check.log 2>&1
#
# Muallif: Akbarov Mustafo | devstack.uz

set -uo pipefail

THRESHOLD=85
SERVICES=""
HOSTNAME_S=$(hostname -f 2>/dev/null || hostname)
PROBLEMS=()

usage() {
    echo "Foydalanish: $0 [-t chegara] [-s xizmat1,xizmat2]"
    exit 1
}

while getopts "t:s:h" opt; do
    case $opt in
        t) THRESHOLD="$OPTARG" ;;
        s) SERVICES="$OPTARG" ;;
        h|*) usage ;;
    esac
done

log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }

# ---------- 1. Disk ----------
while read -r use mount; do
    use_num=${use%\%}
    if (( use_num >= THRESHOLD )); then
        PROBLEMS+=("DISK: ${mount} — ${use} band (chegara ${THRESHOLD}%)")
        log "OGOHLANTIRISH: ${mount} ${use}"
    else
        log "OK: ${mount} ${use}"
    fi
done < <(df -hP -x tmpfs -x devtmpfs -x squashfs | awk 'NR>1 {print $5, $6}')

# ---------- 2. Xotira ----------
mem_total=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
mem_avail=$(awk '/MemAvailable/ {print $2}' /proc/meminfo)
mem_used_pct=$(( (mem_total - mem_avail) * 100 / mem_total ))
if (( mem_used_pct >= THRESHOLD )); then
    PROBLEMS+=("XOTIRA: ${mem_used_pct}% band")
    log "OGOHLANTIRISH: xotira ${mem_used_pct}%"
else
    log "OK: xotira ${mem_used_pct}%"
fi

# ---------- 3. Xizmatlar ----------
if [[ -n "$SERVICES" ]]; then
    IFS=',' read -ra SVC_LIST <<< "$SERVICES"
    for svc in "${SVC_LIST[@]}"; do
        svc=$(echo "$svc" | xargs)
        if systemctl is-active --quiet "$svc"; then
            log "OK: xizmat $svc ishlayapti"
        else
            PROBLEMS+=("XIZMAT: ${svc} ishlamayapti")
            log "OGOHLANTIRISH: xizmat $svc to'xtagan"
        fi
    done
fi

# ---------- 4. Xabar ----------
if (( ${#PROBLEMS[@]} > 0 )); then
    MSG="⚠️ ${HOSTNAME_S}"$'\n'
    for p in "${PROBLEMS[@]}"; do
        MSG+="• ${p}"$'\n'
    done

    if [[ -n "${TG_TOKEN:-}" && -n "${TG_CHAT:-}" ]]; then
        curl -s -X POST "https://api.telegram.org/bot${TG_TOKEN}/sendMessage" \
             -d "chat_id=${TG_CHAT}" \
             --data-urlencode "text=${MSG}" > /dev/null \
            && log "Telegram xabari yuborildi" \
            || log "XATO: Telegram xabari yuborilmadi"
    fi
    exit 1
fi

log "Barcha tekshiruvlar muvaffaqiyatli"
exit 0
