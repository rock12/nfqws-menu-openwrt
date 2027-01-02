
# ---------------------------------------------------------------------------
# Отрисовка шапки и статуса
# ---------------------------------------------------------------------------
show_installed() {
  local any=0 v st
  printf '%s:\n' "${BOLD}${LBL_INSTALLED}${NC}"

  if pkg_is_installed "nfqws-keenetic"; then
    v=$(pkg_version "nfqws-keenetic")
    nfqws_service_running 1 && st="${GREEN}⚡${NC}" || st="${DIM}(${LBL_STOPPED})${NC}"
    printf "  %-22s %s %s\n" "nfqws-keenetic" "${CYAN}${v:-?}${NC}" "$st"
    any=1
  fi
  if pkg_is_installed "nfqws2-keenetic"; then
    v=$(pkg_version "nfqws2-keenetic")
    nfqws_service_running 2 && st="${GREEN}⚡${NC}" || st="${DIM}(${LBL_STOPPED})${NC}"
    printf "  %-22s %s %s\n" "nfqws2-keenetic" "${CYAN}${v:-?}${NC}" "$st"
    any=1
  fi
  if pkg_is_installed "nfqws-keenetic-web"; then
    v=$(pkg_version "nfqws-keenetic-web")
    printf "  %-22s %s\n" "nfqws-keenetic-web" "${CYAN}${v:-?}${NC}"
    any=1
  fi
  if pkg_is_installed "https-dns-proxy"; then
    v=$(doh_proxy_status)
    pidof https-dns-proxy >/dev/null 2>&1 && st="${GREEN}⚡${NC}" || st="${DIM}(${LBL_STOPPED})${NC}"
    printf "  %-22s %s %s\n" "https-dns-proxy" "${CYAN}${v:-installed}${NC}" "$st"
    any=1
  fi
  if zapret2_is_installed; then
    v=$(pkg_version "zapret2")
    zapret2_running && st="${GREEN}⚡${NC}" || st="${DIM}(${LBL_STOPPED})${NC}"
    printf "  %-22s %s %s\n" "zapret2 (LuCI)" "${CYAN}${v:-installed}${NC}" "$st"
    any=1
  fi
  if [ -x /usr/bin/warpscout ]; then
    v=$(ws_installed_version)
    printf "  %-22s %s\n" "warpscout" "${CYAN}${v:-installed}${NC}"
    any=1
  fi
  if [ -x /usr/bin/tg-ws-proxy-go ]; then
    v=$(cat /usr/bin/tg-ws-proxy-go_ver 2>/dev/null || echo "?")
    pidof tg-ws-proxy-go >/dev/null 2>&1 && st="${GREEN}⚡${NC}" || st="${DIM}(${LBL_STOPPED})${NC}"
    printf "  %-22s %s %s\n" "tg-ws-proxy-go" "${CYAN}${v}${NC}" "$st"
    any=1
  fi
  if [ -x /usr/bin/tg-ws-proxy-rs ]; then
    v=$(cat /usr/bin/tg-ws-proxy-rs_ver 2>/dev/null || echo "?")
    pidof tg-ws-proxy-rs >/dev/null 2>&1 && st="${GREEN}⚡${NC}" || st="${DIM}(${LBL_STOPPED})${NC}"
    printf "  %-22s %s %s\n" "tg-ws-proxy-rs" "${CYAN}${v}${NC}" "$st"
    any=1
  fi
  if pkg_is_installed "tg-ws-proxy"; then
    v=$(pkg_version "tg-ws-proxy")
    pidof tg-ws-proxy >/dev/null 2>&1 && st="${GREEN}⚡${NC}" || st="${DIM}(${LBL_STOPPED})${NC}"
    printf "  %-22s %s %s\n" "tg-ws-proxy" "${CYAN}${v:-?}${NC}" "$st"
    any=1
  fi
  if pkg_is_installed "tgws"; then
    v=$(pkg_version "tgws")
    [ -n "$(tgws status 2>/dev/null)" ] && st="${GREEN}⚡${NC}" || st="${DIM}(${LBL_STOPPED})${NC}"
    printf "  %-22s %s %s\n" "sTGWS" "${CYAN}${v:-?}${NC}" "$st"
    any=1
  fi
  if [ -x /usr/bin/dpi-detector ]; then
    v=$(/usr/bin/dpi-detector --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+[^[:space:]]*' | head -1)
    printf "  %-22s %s\n" "dpi-detector" "${CYAN}${v:-installed}${NC}"
    any=1
  fi
  if pkg_is_installed "amneziawg-tools" || command -v awg >/dev/null 2>&1; then
    v=$(pkg_version "amneziawg-tools")
    printf "  %-22s %s\n" "amneziawg" "${CYAN}${v:-installed}${NC}"
    any=1
  fi
  [ "$any" -eq 0 ] && printf "  %s\n" "${DIM}${LBL_NONE}${NC}"
}

screen_clear() {
  if [ -t 1 ] && [ "${TERM:-}" != dumb ]; then printf '\033[2J\033[H'; fi
}

menu_width() {
  local size
  # stdin here contains the menu. Query the terminal on stdout instead.
  size=$(stty size 2>/dev/null <&3) || size=""
  size=${size##* }
  case "$size" in ''|0|*[!0-9]*) size=${COLUMNS:-0} ;; esac
  case "$size" in ''|0|*[!0-9]*) size=64 ;; esac
  printf '%s\n' "$size"
}

menu_columns() {
  local width=0 items formatted
  if [ -t 1 ]; then width=$menu_screen_width; fi
  if [ "$width" -ge 64 ]; then
    items=$(cat)
    if formatted=$(printf '%s\n' "$items" | LC_ALL=C awk -v width="$width" -v color="${DIM}${CYAN}" -v numc="$CYAN" -v reset="$NC" '
      BEGIN {
        gap=int(width/2)-1
        for(i=0;i<width-1;i++) rule=rule (i==gap ? "+" : "-")
        print color rule reset
      }
      function fmt_item(s) {
        if (numc != "" && match(s, /^[[:space:]]*[0-9]+\)/)) {
          return numc substr(s, 1, RLENGTH) reset substr(s, RLENGTH+1)
        }
        return s
      }
      NR<=13 {left[NR]=$0; next}
      {s=left[NR-13]; w=s; gsub(/[\200-\277]/,"",w)
       for(i=length(w);i<gap;i++) s=s " "
       print fmt_item(s) color "|" reset fmt_item($0)}
      END {if(NR!=26) exit 1; print color rule reset}' 2>/dev/null) && [ -n "$formatted" ]; then
      printf '%s\n' "$formatted"
    else
      printf '%s\n' "$items"
    fi
  else
    printf '%s------------------------------%s\n' "${DIM}${CYAN}" "$NC"
    cat
    printf '%s------------------------------%s\n' "${DIM}${CYAN}" "$NC"
  fi
}

dashboard_resources() {
  local mem="?" disk="?" queues="?" ipv6="?" fw="?" free
  if [ -r /proc/meminfo ]; then
    mem=$(awk '/^MemTotal:/ {t=$2} /^MemAvailable:/ {a=$2; seen=1}
      END {if(seen && t>0 && a<=t) printf "%d/%d",int((t-a)/1024),int(t/1024); else print "?"}' /proc/meminfo)
  fi
  free=$(df -kP /overlay 2>/dev/null | awk 'NR==2 {print $4}')
  case "$free" in ''|*[!0-9]*) ;; *) disk=$((free/1024)) ;; esac
  if [ -r /proc/net/netfilter/nfnetlink_queue ]; then
    queues=$(awk 'NF {n++} END {print n+0}' /proc/net/netfilter/nfnetlink_queue)
  fi
  if [ -r /proc/net/if_inet6 ]; then
    ipv6=$(awk '$6!="lo" && $4=="00" {found=1} END {print found ? "+" : "-"}' /proc/net/if_inet6)
  fi
  if command -v nft >/dev/null 2>&1; then
    nft list table inet fw4 >/dev/null 2>&1 && fw=+ || fw=-
  fi
  printf ' %sRAM%s %s MiB  %s|%s  %s%s%s %s MiB\n' "$DIM" "$NC" "$mem" "$DIM" "$NC" "$DIM" "$space_label" "$NC" "$disk"
  _dash_net_line=" ${DIM}NFQUEUE${NC} ${queues}  ${DIM}|${NC}  ${DIM}IPv6${NC} $([ "$ipv6" = + ] && printf '%s+%s' "$GREEN" "$NC" || printf '%s-%s' "$DIM" "$NC")  ${DIM}|${NC}  ${DIM}fw4${NC} $([ "$fw" = + ] && printf '%s+%s' "$GREEN" "$NC" || printf '%s-%s' "$RED" "$NC")"
}

dashboard_engine() {
  local pkg="$1" title="$2" state="$RED$down_label$NC" version
  shift 2
  version=$(pkg_version "$pkg" 2>/dev/null || true)
  if "$@"; then state="$GREEN$up_label$NC"; fi
  printf ' %s%s%s %s  %s\n' "$BOLD" "$title" "$NC" "${version:-?}" "$state"
}

dashboard() {
  local up_label="работает" down_label="остановлен" space_label="свободно"
  local sync_label="Синхр." none="нет данных" absent="Нет движков · 1 / 2"
  local sync="" tag="" engine=0 off="?" dns="-" checked="" check_label="Тест" _dash_net_line=""
  if [ "$UI_LANG" = en ]; then
    up_label=running; down_label=stopped; space_label=free
    sync_label=Sync; none="no data"; absent="No engine · 1 / 2"; check_label=Check
  fi
  local title=" NFQWS-MENU ${SCRIPT_VERSION%-openwrt}" device="$OWRT_MODEL | $ARCH · $PKG_MGR"
  local release
  release=$(printf '%s\n' "$OWRT_RELEASE" | cut -d' ' -f1,2)
  printf '%s%s%s %s|%s %s' "$BOLD$CYAN" "$title" "$NC" "$DIM" "$NC" "$release"
  if [ $((${#title}+${#release}+${#device}+6)) -lt "${menu_screen_width:-0}" ]; then
    printf ' %s|%s %s\n' "$DIM" "$NC" "$device"
  else
    printf '\n %s%s%s\n' "$DIM" "$device" "$NC"
  fi
  local _sep_w=$(( ${menu_screen_width:-80} - 2 ))
  [ "$_sep_w" -lt 30 ] && _sep_w=30
  printf ' %s%.*s%s\n' "${DIM}${CYAN}" "$_sep_w" "------------------------------------------------------------------------------------------------" "$NC"
  if zapret2_is_installed; then
    dashboard_engine zapret2 zapret2 zapret2_running
    engine=1
  fi
  if pkg_is_installed nfqws-keenetic; then
    dashboard_engine nfqws-keenetic nfqws nfqws_service_running 1
    engine=1
  fi
  if pkg_is_installed nfqws2-keenetic; then
    dashboard_engine nfqws2-keenetic nfqws2 dashboard_n2_running
    engine=1
  fi
  [ "$engine" = 1 ] || printf ' %s\n' "$absent"
  dashboard_resources
  pidof https-dns-proxy >/dev/null 2>&1 && dns=+
  if flow_offload_fix_applied; then off="${GREEN}FIX${NC}"
  elif flow_offload_enabled; then off="${YELLOW}! 21 → 5${NC}"
  else off="${DIM}OFF${NC}"; fi
  printf '%s  %s|%s  %sDoH%s %s  %s|%s  %sFlow Offload%s %s\n' \
    "$_dash_net_line" "$DIM" "$NC" "$DIM" "$NC" \
    "$([ "$dns" = + ] && printf '%s+%s' "$GREEN" "$NC" || printf '%s-%s' "$DIM" "$NC")" \
    "$DIM" "$NC" "$DIM" "$NC" "$off"
  if [ "$engine" = 1 ] && ! check_nfqueue_kmods; then
    printf ' %s[!] kmod-nfnetlink-queue / kmod-nft-queue%s\n' "$YELLOW" "$NC"
  fi
  if [ -s "$CACHE_DIR/last-sync" ]; then
    sync=$(date -r "$CACHE_DIR/last-sync" '+%d.%m %H:%M' 2>/dev/null || true)
  fi
  if [ -f /tmp/nfqws-diagnosis.txt ] && [ ! -L /tmp/nfqws-diagnosis.txt ]; then
    checked=$(date -r /tmp/nfqws-diagnosis.txt '+%d.%m %H:%M' 2>/dev/null || true)
  fi
  printf ' %s%s%s %s %s|%s %s%s%s %s\n' "$DIM" "$sync_label" "$NC" "${sync:-$none}" "$DIM" "$NC" "$DIM" "$check_label" "$NC" "${checked:-$none}"
  if [ -s "$CACHE_DIR/z2-next/version" ]; then
    tag=$(head -c 32 "$CACHE_DIR/z2-next/version" | grep -E '^v[0-9]+(\.[0-9]+){2,3}$' | head -1)
    [ -z "$tag" ] || printf ' %s↓ zapret2 %s  ·  25 → 5%s\n' "$CYAN" "$tag" "$NC"
  fi
  if [ "$UI_LANG" = en ]; then printf ' %sR%s %srefresh · %sI%s %spackages · %sD%s %sdoctor%s\n' "$CYAN" "$NC" "$DIM" "$CYAN" "$NC" "$DIM" "$CYAN" "$NC" "$DIM" "$NC"
  else printf ' %sR%s %sобновить · %sI%s %sкомпоненты · %sD%s %sдоктор%s\n' "$CYAN" "$NC" "$DIM" "$CYAN" "$NC" "$DIM" "$CYAN" "$NC" "$DIM" "$NC"; fi
}

dashboard_n2_running() {
  local pid exe
  for pid in $(pidof nfqws2 2>/dev/null); do
    exe=$(readlink "/proc/$pid/exe" 2>/dev/null) || continue
    case "$exe" in /opt/zapret2/*) continue ;; */nfqws2) return 0 ;; esac
  done
  return 1
}

draw_menu() {
  local menu_screen_width
  { menu_screen_width=$(menu_width); } 3>&1
  [ "$menu_screen_width" -le 96 ] || menu_screen_width=96
  screen_clear
  dashboard
  if [ "$UI_LANG" = en ]; then
    menu_columns <<'END_MENU'
  1) Install nfqws / nfqws2
  2) zapret2 + LuCI / Flowseal
  3) apk keys
  4) OpenWrt mirrors
  5) nfqws strategies
  6) YouTube / GGC
  7) Game Filter
  8) Update IPSet
  9) Download rkn.list
 10) DoT / DoH
 11) Blobs
 12) Update hosts
 13) Site tests / selection
 14) warpscout
 15) TG WS Proxy
 16) dpi-detector
 17) AmneziaWG
 18) Check configurations
 19) Last report
 20) DNS over HTTPS
 21) Service
 22) Upgrade packages
 23) Language
 24) Remove packages
 25) Update center
  0) Exit
END_MENU
  else
    menu_columns <<'END_MENU'
  1) Установка nfqws / nfqws2
  2) zapret2 + LuCI / Flowseal
  3) Ключи apk
  4) Зеркала OpenWrt
  5) Стратегии nfqws / nfqws2
  6) YouTube / GGC
  7) Game Filter
  8) Обновить IPSet
  9) Загрузить rkn.list
 10) DoT / DoH
 11) Блобы
 12) Обновить hosts
 13) Тест сайтов / автоподбор
 14) warpscout
 15) TG WS Proxy
 16) dpi-detector
 17) AmneziaWG
 18) Проверить конфигурации
 19) Последний отчёт
 20) DNS over HTTPS
 21) Сервис
 22) Обновить пакеты
 23) Язык
 24) Удалить пакеты
 25) Центр обновлений
  0) Выход
END_MENU
  fi
}
