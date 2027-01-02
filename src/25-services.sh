
# ---------------------------------------------------------------------------
# S. Сервисные утилиты OpenWrt
# ---------------------------------------------------------------------------
FW4_RULESET_UC="/usr/share/firewall4/templates/ruleset.uc"

flow_offload_enabled() {
  local sw hw
  sw=$(uci -q get firewall.@defaults[0].flow_offloading 2>/dev/null)
  hw=$(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null)
  [ "$sw" = "1" ] || [ "$hw" = "1" ]
}

flow_offload_fix_applied() {
  [ -f "$FW4_RULESET_UC" ] && grep -q 'ct original packets ge 30 flow offload @ft;' "$FW4_RULESET_UC" 2>/dev/null
}

toggle_flow_offload_fix() {
  if [ ! -f "$FW4_RULESET_UC" ]; then
    error "Файл $FW4_RULESET_UC не найден (нужен firewall4 / OpenWrt 22.03+)."
    return 1
  fi
  if flow_offload_fix_applied; then
    info "Отключаем FIX для Flow Offloading..."
    sed -i 's/meta l4proto { tcp, udp } ct original packets ge 30 flow offload @ft;/meta l4proto { tcp, udp } flow offload @ft;/' "$FW4_RULESET_UC"
    fw4 restart >/dev/null 2>&1 || /etc/init.d/firewall restart >/dev/null 2>&1 || true
    info "FIX для Flow Offloading отключён."
  else
    if ! grep -q 'meta l4proto { tcp, udp } flow offload @ft;' "$FW4_RULESET_UC" 2>/dev/null; then
      warn "В $FW4_RULESET_UC не найдена стандартная строка 'meta l4proto { tcp, udp } flow offload @ft;'."
      return 1
    fi
    info "Применяем FIX для Flow Offloading (offload после 30 пакетов)..."
    sed -i 's/meta l4proto { tcp, udp } flow offload @ft;/meta l4proto { tcp, udp } ct original packets ge 30 flow offload @ft;/' "$FW4_RULESET_UC"
    fw4 restart >/dev/null 2>&1 || /etc/init.d/firewall restart >/dev/null 2>&1 || true
    info "FIX для Flow Offloading успешно применён!"
  fi
}

menu_backup_all() {
  check_free_space_kb 2048 || return 1
  local bak_file bak_tmp items="" d old i=0
  bak_tmp=$(mktemp "$MENU_DIR/backup-$(date +%Y%m%d-%H%M%S)-XXXXXX") || return 1
  bak_file="$bak_tmp.tar.gz"
  for d in /etc/nfqws /etc/nfqws2 /etc/warpscout /etc/tg-ws-proxy /etc/hosts /etc/nfqws-menu/lang /etc/config/zapret2 /opt/zapret2/ipset; do
    [ -e "$d" ] && items="$items ${d#/}"
  done
  if [ -z "$items" ]; then
    rm -f "$bak_tmp"
    warn "Нет данных для резервного копирования."
    return 1
  fi
  # shellcheck disable=SC2086
  if (umask 077; cd / || exit 1
      if tar --help 2>&1 | grep -q -- '--exclude'; then
        tar --exclude='*.bak.*' -czf "$bak_tmp" $items
      else
        tar -czf "$bak_tmp" $items
      fi) && validate_archive "$bak_tmp" && mv -f "$bak_tmp" "$bak_file"; then
    info "Бэкап создан: ${bak_file} ($(du -h "$bak_file" 2>/dev/null | awk '{print $1}'))"
    for old in $(ls -1t "${MENU_DIR}"/backup-*.tar.gz 2>/dev/null); do
      i=$((i + 1))
      [ "$i" -gt 3 ] && rm -f "$old" 2>/dev/null || true
    done
  else
    rm -f "$bak_tmp" 2>/dev/null || true
    error "Ошибка создания бэкапа."
    return 1
  fi
}

validate_archive() {
  local names="$MENU_TMPDIR/restore.names"
  tar -tzf "$1" > "$names" && [ -s "$names" ] &&
  awk '/(^|\/)\.\.?(\/|$)/ {exit 1}
       /^(etc\/(nfqws2?|warpscout|tg-ws-proxy)|opt\/zapret2\/ipset)(\/|$)/ {next}
       /^etc\/(hosts|nfqws-menu\/lang|config\/zapret2)$/ {next}
       {exit 1}' "$names" || return 1
  tar -tvzf "$1" > "$names" && awk '!/^[-d]/ {exit 1}' "$names"
}

menu_restore_all() {
  local baks="" i=0 f map=""
  for f in $(ls -1t "${MENU_DIR}"/backup-*.tar.gz 2>/dev/null); do
    i=$((i + 1))
    map="${map}${i}|${f}
"
    printf "  %2d) %s (%s)\n" "$i" "$(basename "$f")" "$(du -h "$f" 2>/dev/null | awk '{print $1}')"
  done
  [ "$i" -eq 0 ] && { warn "Архивы бэкапов в ${MENU_DIR} не найдены."; return 1; }
  echo "   0) ${LBL_BACK}"
  read_menu "Номер архива [0]: " || return 0
  [ "${CHOICE:-0}" = "0" ] || [ "${CHOICE:-0}" = "00" ] && return 0
  local picked
  picked=$(printf '%s' "$map" | awk -F'|' -v n="$CHOICE" '$1 == n {print $2; exit}')
  [ -z "$picked" ] || [ ! -f "$picked" ] && { warn "Неверный выбор."; return 1; }
  confirm_no "Восстановить конфиги из $(basename "$picked") поверх текущих?" || return 0
  local archive="$MENU_TMPDIR/restore.tar.gz" s running=""
  cp "$picked" "$archive" && validate_archive "$archive" || { error "Неподдерживаемый или повреждённый архив."; return 1; }
  menu_backup_all || return 1
  for s in nfqws-keenetic nfqws2-keenetic zapret2 dnsmasq; do
    if [ -x "/etc/init.d/$s" ] && "/etc/init.d/$s" running >/dev/null 2>&1; then running="$running $s"; fi
  done
  if tar -xzf "$archive" -C /; then
    for s in $running; do service_restart "/etc/init.d/$s" || return 1; done
    info "Файлы восстановлены. Проверьте службы без поддержки running."
  else
    error "Ошибка распаковки архива."
    return 1
  fi
}

menu_clear_logs() {
  local sz
  sz=$(du -ch /var/log/nfqws*.log 2>/dev/null | tail -1 | awk '{print $1}')
  info "Текущий размер логов /var/log/nfqws*.log: ${sz:-0}"
  if confirm_yes "Очистить логи /var/log/nfqws*.log?"; then
    local f
    for f in /var/log/nfqws*.log; do
      [ -f "$f" ] && : > "$f"
    done
    info "Логи очищены."
  fi
}

menu_openwrt_mirrors() {
  local feed_files="" f cur_url="" new_url="" esc_cur
  if [ "$PKG_MGR" = "apk" ]; then
    for f in /etc/apk/repositories.d/distfeeds.list /etc/apk/repositories; do
      [ -f "$f" ] && grep -qE 'https?://[^[:space:]]+/(releases|snapshots)' "$f" 2>/dev/null && feed_files="${feed_files} ${f}"
    done
  else
    for f in /etc/opkg/distfeeds.conf; do
      [ -f "$f" ] && grep -qE 'https?://[^[:space:]]+/(releases|snapshots)' "$f" 2>/dev/null && feed_files="${feed_files} ${f}"
    done
  fi
  feed_files=$(printf '%s' "$feed_files" | sed 's/^ //')
  if [ -z "$feed_files" ]; then
    error "Файлы официальных репозиториев OpenWrt (distfeeds) не найдены."
    [ "${CLI_MODE:-0}" -eq 0 ] && pause
    return 1
  fi

  while :; do
    cur_url=""
    for f in $feed_files; do
      cur_url=$(sed -nE 's#.*(https?://[^[:space:]]+)/(releases|snapshots).*#\1#p' "$f" 2>/dev/null | head -1)
      [ -n "$cur_url" ] && break
    done
    echo
    printf '%s\n' "${BOLD}── Смена зеркал репозиториев OpenWrt (${PKG_MGR}) ──${NC}"
    printf "  Текущее зеркало: %s\n\n" "${CYAN}${cur_url:-не определено}${NC}"
    echo "  1) https://downloads.openwrt.org              (Официальный)"
    echo "  2) https://mirror.ps.kz/openwrt               (Казахстан, PS.kz)"
    echo "  3) https://ftp.gwdg.de/pub/linux/openwrt      (Германия, GWDG)"
    echo "  4) https://mirrors.tuna.tsinghua.edu.cn/openwrt (Китай, TUNA)"
    echo "  5) https://mirrors.aliyun.com/openwrt         (Китай, Aliyun)"
    echo "  6) https://mirrors.bfsu.edu.cn/openwrt        (Китай, BFSU)"
    echo "  7) https://mirror.sjtu.edu.cn/openwrt         (Китай, SJTU)"
    echo "  8) Ввести свой URL зеркала"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1) new_url="https://downloads.openwrt.org" ;;
      2) new_url="https://mirror.ps.kz/openwrt" ;;
      3) new_url="https://ftp.gwdg.de/pub/linux/openwrt" ;;
      4) new_url="https://mirrors.tuna.tsinghua.edu.cn/openwrt" ;;
      5) new_url="https://mirrors.aliyun.com/openwrt" ;;
      6) new_url="https://mirrors.bfsu.edu.cn/openwrt" ;;
      7) new_url="https://mirror.sjtu.edu.cn/openwrt" ;;
      8)
        read_menu "Введите базовый URL (до /releases или /snapshots): " || return 0
        new_url=$(printf '%s' "$CHOICE" | sed 's|/*$||')
        case "$new_url" in
          http://*|https://*) ;;
          "") continue ;;
          *) error "URL должен начинаться с http:// или https://"; pause; continue ;;
        esac
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause; continue ;;
    esac

    [ -z "$cur_url" ] && { error "Не удалось определить текущий URL в ${feed_files}."; pause; continue; }
    local esc_new
    esc_cur=$(printf '%s' "$cur_url" | sed 's/[.[\\*^$|]/\\&/g')
    esc_new=$(printf '%s' "$new_url" | sed 's/[\\&|]/\\&/g')
    for f in $feed_files; do
      backup_file "$f"
      sed -i "s|${esc_cur}|${esc_new}|g" "$f"
    done
    info "Зеркало изменено: ${cur_url} → ${new_url}"
    info "Проверка и обновление индекса пакетов..."
    if pkg_update; then
      info "Индекс пакетов с нового зеркала успешно обновлён!"
    else
      warn "Не удалось обновить индекс с ${new_url} — попробуйте другое зеркало или верните официальное (пункт 1)."
    fi
    pause
  done
}

menu_github_mirrors() {
  mkdir -p "$MENU_DIR"
  while :; do
    local mode="" desc="Авто (GitHub → jsDelivr → ghproxy.net)"
    [ -f "${MENU_DIR}/gh_mirror_mode" ] && mode=$(cat "${MENU_DIR}/gh_mirror_mode" 2>/dev/null || true)
    case "$mode" in
      cdn_first)     desc="${GREEN}CDN/Зеркала первыми (jsDelivr → ghproxy → GitHub)${NC}" ;;
      ghproxy_first) desc="${GREEN}ghproxy.net первым (для API, релизов и raw)${NC}" ;;
      proxy:*)       desc="${CYAN}Свой прокси: ${mode#proxy:}${NC}" ;;
    esac
    echo
    printf '%s\n' "${BOLD}── Зеркала GitHub (резерв на случай блокировки) ──${NC}"
    printf "  Текущий режим: %s\n\n" "$desc"
    echo "  1) Авто: прямой GitHub → jsDelivr (cdn/gcore/fastly/testingcf) → ghproxy.net"
    echo "  2) Сначала зеркала: jsDelivr → ghproxy.net → GitHub (быстрее при блоке GitHub)"
    echo "  3) Через ghproxy.net первым (работает и для релизов/API)"
    echo "  4) Указать свой прокси/зеркало (например, свой Cloudflare Worker)"
    echo "  5) Проверить доступность GitHub и всех зеркал сейчас"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        rm -f "${MENU_DIR}/gh_mirror_mode"
        info "Режим зеркал GitHub: Авто."
        pause
        ;;
      2)
        printf 'cdn_first\n' > "${MENU_DIR}/gh_mirror_mode"
        info "Режим зеркал GitHub: сначала jsDelivr/зеркала."
        pause
        ;;
      3)
        printf 'ghproxy_first\n' > "${MENU_DIR}/gh_mirror_mode"
        info "Режим зеркал GitHub: ghproxy.net первым."
        pause
        ;;
      4)
        read_menu "Введите префикс прокси (например https://my-gh.workers.dev/): " || continue
        local pfx
        pfx=$(printf '%s' "$CHOICE" | tr -d ' \t\r\n')
        case "$pfx" in
          http://*|https://*)
            case "$pfx" in */) ;; *) pfx="${pfx}/" ;; esac
            printf 'proxy:%s\n' "$pfx" > "${MENU_DIR}/gh_mirror_mode"
            info "Установлено прокси-зеркало: ${pfx}"
            ;;
          "") ;;
          *) error "URL должен начинаться с http:// или https://" ;;
        esac
        pause
        ;;
      5)
        command -v curl >/dev/null 2>&1 || { error "Требуется curl."; pause; continue; }
        info "Проверка доступности GitHub и зеркал..."
        local tu code
        for tu in \
          "https://raw.githubusercontent.com/rock12/nfqws-menu-openwrt/openwrt-reliability/tls-watchdog.lua" \
          "https://api.github.com/repos/rock12/nfqws-menu-openwrt/commits/openwrt-reliability" \
          "https://cdn.jsdelivr.net/gh/rock12/nfqws-menu-openwrt@openwrt-reliability/tls-watchdog.lua" \
          "https://gcore.jsdelivr.net/gh/rock12/nfqws-menu-openwrt@openwrt-reliability/tls-watchdog.lua" \
          "https://fastly.jsdelivr.net/gh/rock12/nfqws-menu-openwrt@openwrt-reliability/tls-watchdog.lua" \
          "https://testingcf.jsdelivr.net/gh/rock12/nfqws-menu-openwrt@openwrt-reliability/tls-watchdog.lua" \
          "https://ghproxy.net/https://raw.githubusercontent.com/rock12/nfqws-menu-openwrt/openwrt-reliability/tls-watchdog.lua"
        do
          code=$(curl -sI -o /dev/null -w '%{http_code}' --connect-timeout 3 --max-time 5 "$tu" 2>/dev/null || echo "000")
          if [ "$code" = "200" ] || [ "$code" = "301" ] || [ "$code" = "302" ]; then
            printf "  %s[ OK ]%s (%s) %s\n" "$GREEN" "$NC" "$code" "$tu"
          else
            printf "  %s[FAIL]%s (%s) %s\n" "$RED" "$NC" "$code" "$tu"
          fi
        done
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

menu_service() {
  local fo_lbl avail_mb p
  while :; do
    avail_mb=$(( $(overlay_free_kb) / 1024 ))
    if flow_offload_fix_applied; then
      fo_lbl="Отключить FIX для Flow Offloading (firewall4) ${GREEN}[вкл]${NC}"
    else
      fo_lbl="Применить FIX для Flow Offloading (firewall4) ${DIM}[выкл]${NC}"
    fi
    echo
    printf '%s\n' "${BOLD}── ${LBL_SEC_SVC} (OpenWrt / ${PKG_MGR}) | /overlay free: ${avail_mb} МБ ──${NC}"
    echo "  1) Обновить индекс и пакеты nfqws*"
    echo "  2) Починить ${PKG_MGR} (снять lock, обновить индекс)"
    echo "  3) Проверить модули ядра Netfilter (nfnetlink_queue / nft_queue)"
    echo "  4) Перезапустить службы nfqws / nfqws2 / web"
    printf "  5) %s\n" "$fo_lbl"
    echo "  6) Создать бэкап всех конфигов (tar.gz)"
    echo "  7) Восстановить конфиги из бэкапа (tar.gz)"
    echo "  8) Очистить логи в RAM (/var/log/nfqws*.log)"
    echo "  9) Смена зеркал репозиториев OpenWrt"
    echo " 10) Зеркала GitHub (резерв на случай блокировки)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        pkg_update || { error "Не удалось обновить индекс."; pause; continue; }
        if [ "$PKG_MGR" = "opkg" ]; then
          opkg_wait || continue
          for p in nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web; do
            pkg_is_installed "$p" && opkg upgrade "$p"
          done
        elif [ "$PKG_MGR" = "apk" ]; then
          for p in nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web; do
            if pkg_is_installed "$p"; then apk add -u "$p" || error "Ошибка обновления $p"; fi
          done
        fi
        pause
        ;;
      2)

        pkg_update && info "Индекс пакетов обновлён." || error "Ошибка обновления индекса."
        pause
        ;;
      3)
        if check_nfqueue_kmods; then
          info "Модули ядра NFQUEUE обнаружены."
        else
          warn "Модули NFQUEUE не найдены в lsmod/kmod."
          if confirm_yes "Попробовать установить kmod-nfnetlink-queue и kmod-nft-queue?"; then
            pkg_update || true
            pkg_install kmod-nfnetlink-queue kmod-nft-queue 2>/dev/null || true
          fi
        fi
        pause
        ;;
      4)
        [ -x /etc/init.d/nfqws-keenetic ] && /etc/init.d/nfqws-keenetic restart && info "nfqws-keenetic перезапущен"
        [ -x /etc/init.d/nfqws2-keenetic ] && /etc/init.d/nfqws2-keenetic restart && info "nfqws2-keenetic перезапущен"
        [ -x /etc/init.d/nfqws-keenetic-web ] && /etc/init.d/nfqws-keenetic-web restart && info "nfqws-keenetic-web перезапущен"
        pause
        ;;
      5) toggle_flow_offload_fix; pause ;;
      6) menu_backup_all; pause ;;
      7) menu_restore_all; pause ;;
      8) menu_clear_logs; pause ;;
      9) menu_openwrt_mirrors ;;
      10) menu_github_mirrors ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}
