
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
  if [ -t 1 ]; then { width=$(menu_width); } 3>&1; fi
  if [ "$width" -ge 64 ]; then
    items=$(cat)
    if formatted=$(printf '%s\n' "$items" | LC_ALL=C awk 'NR<=13 {left[NR]=$0; next}
      {s=left[NR-13]; w=s; gsub(/[\200-\277]/,"",w)
       for(i=length(w);i<33;i++) s=s " "
       print s $0}
      END {if(NR!=26) exit 1}' 2>/dev/null) && [ -n "$formatted" ]; then
      printf '%s\n' "$formatted"
    else
      printf '%s\n' "$items"
    fi
  else
    cat
  fi
}

draw_menu() {
  [ -t 1 ] && printf '\033[2J\033[3J\033[H'
  printf '%s\n' "${BOLD}${CYAN}════════════════════════════════════════════════════════════${NC}"
  printf '%s\n' "${BOLD}  NFQWS-MENU (OpenWrt) v${SCRIPT_VERSION}${NC}  ${DIM}| ${OWRT_MODEL} | ${ARCH:-?} (${PKG_MGR:-?})${NC}"
  printf '%s\n' "${BOLD}${CYAN}════════════════════════════════════════════════════════════${NC}"

  if (pkg_is_installed "nfqws-keenetic" || pkg_is_installed "nfqws2-keenetic") && ! check_nfqueue_kmods; then
    printf '%s\n' "${RED}${BOLD}[!] Не найден модуль ядра NFQUEUE (kmod-nfnetlink-queue / kmod-nft-queue)${NC}"
  fi
  if flow_offload_enabled && ! flow_offload_fix_applied; then
    printf '%s\n' "${RED}${BOLD}[!] Включён Flow Offloading — примените FIX в [S -> 5] для корректной работы nfqws${NC}"
  elif flow_offload_fix_applied; then
    printf '%s\n' "${GREEN}[+] Flow Offloading FIX: включён${NC}"
  fi

  show_installed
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
 25) Menu and updates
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
 25) Меню и автообновления
  0) Выход
END_MENU
  fi
}
