
# ---------------------------------------------------------------------------
# Symlink /usr/bin/menu и CLI аргументы
# ---------------------------------------------------------------------------
_resolve_self_path() {
  local self="" cand
  if [ -f "$0" ]; then
    self=$(readlink -f "$0" 2>/dev/null || true)
    if [ -z "$self" ]; then
      case "$0" in
        /*) self="$0" ;;
        *)  self="$(pwd)/$0" ;;
      esac
    fi
  fi
  case "$self" in
    */sh|*/ash|*/bash|*/busybox|"")
      self=""
      for cand in "${MENU_DIR}/nfqws-menu.sh" "/root/nfqws-menu.sh" "/usr/bin/nfqws-menu.sh"; do
        [ -f "$cand" ] && { self="$cand"; break; }
      done
      ;;
  esac
  printf '%s\n' "$self"
}

ensure_menu_symlink() {
  local self
  self=$(_resolve_self_path)
  if [ -n "$self" ] && [ -f "$self" ] && [ "$self" != "$BIN_LINK" ]; then
    chmod +x "$self" 2>/dev/null || true
    ln -sf "$self" "$BIN_LINK" 2>/dev/null || true
  fi
}

show_help() {
  cat <<EOF
NFQWS-MENU (OpenWrt) v${SCRIPT_VERSION}
Использование: menu [команда]

Команды:
  sync           Синхронизация по настройкам пункта 99
  1, nfqws       Установка NFQWS / NFQWS2 / Web / DoH
  2, z2, zapret2 Меню zapret2 + LuCI и стратегии Flowseal
  z2-auto        Автонастройка zapret2 (4K YouTube + Discord + сайты)
  3, apk-fix     Проверка ключей apk и миграция старого профиля
  4, mirrors     Смена зеркал репозиториев OpenWrt (opkg / apk)
  5, strategy    Выбор стратегии (nfqws / nfqws2)
  6, yt, youtube Fix YouTube (GGC / QUIC / Circular / WSSize / Без fake)
  7, game        Игровая стратегия (Game Filter)
  8, ipset       Обновить IPSet List
  9, rkn         Загрузить rkn.list
  10, doh        Обход блокировки DoT/DoH
  11, blob       Смена активных fake:blob
  12, hosts      Обновление /etc/hosts (+ превью YouTube)
  13, diag       Проверка сайтов и автоподбор стратегии (алиас: test)
  14, warpscout  Запуск warpscout (алиас: warp)
  15, tgws       Запуск TG WS Proxy (алиас: tg)
  16, dpi        Запуск dpi-detector (алиас: dpi-detector)
  17, awg        Установка AmneziaWG (Slava-Shchipunov/awg-openwrt)
  18, check      Проверить текущие конфигурации
  19, report     Последний отчёт
  20, hdp, doh-proxy Настройка DNS over HTTPS (https-dns-proxy)
  21, S              Сервисные утилиты
  22, u, U           Обновить пакеты
  23, 77             Смена языка интерфейса (RU / EN)
  24, 88             Удаление пакетов
  25, 99             Очистить кэш / обновить скрипт
  R, status      Состояние роутера
  I, info        Установленные компоненты
  network        Замер сети через openwrt.org
  history        История замеров сети
  backup         Создать копию данных приложений
  backups        Менеджер резервных копий
  updates        Центр обновлений (25)
  versions       Проверить версии без установки
  D, doctor      Локальная диагностика OpenWrt
  doctor-report  Последний отчёт доктора
  -h, help       Эта справка
EOF
}

dispatch_choice() {
  case "$1" in
    1|nfqws)             menu_install_nfqws ;;
    2|z2|zapret2)        menu_zapret2 ;;
    z2-auto|z2-preset)   zapret2_apply_balanced_preset ;;
    3|apk-fix|sigfix)    menu_apk_sig_fix ;;
    4|mirrors|mirror)    menu_openwrt_mirrors ;;
    5|strategy)          menu_strategies ;;
    6|yt|youtube)        menu_youtube_ggc_fix ;;
    7|game|gamefilter)   menu_gamefilter ;;
    8|ipset)             menu_ipset ;;
    9|rkn)               menu_rkn ;;
    10|doh)              menu_doh_bypass ;;
    11|blob)             menu_blobs ;;
    12|hosts)            menu_hosts ;;
    d|D|doctor) doctor_run ;;
    doctor-report) doctor_report ;;
    network) net_run ;;
    history) net_history ;;
    backup) menu_backup_all ;;
    backups) menu_backups ;;
    13|diag|test)        menu_diag ;;
    14|warpscout|warp)   run_warpscout ;;
    15|tgws|tg)          run_tgws ;;
    16|dpi|dpi-detector) run_dpi_detector ;;
    17|awg)              run_awg_install ;;
    r|R|status) dashboard ;;
    i|I|info) show_installed; return 0 ;;
    18|check) check_current ;;
    19|report) [ -f /tmp/nfqws-diagnosis.txt ] && [ ! -L /tmp/nfqws-diagnosis.txt ] && cat /tmp/nfqws-diagnosis.txt || warn "Нет отчёта. Запустите пункт 18." ;;
    20|hdp|doh-proxy)       menu_doh_proxy ;;
    21|S|s)             menu_service ;;
    23|77)              menu_change_language ;;
    24|88)              menu_remove ;;
    25|99|updates)      menu_update_self ;;
    versions)           update_scan ;;
    22|u|U)             pkg_update ;;
    0|00|q|exit)     return 2 ;;
    *)               warn "Неизвестный пункт: $1"; return 1 ;;
  esac
}

if [ "${1:-}" = sync ]; then sync_upstreams; exit $?; fi
case "${1:-}" in doctor|doctor-report|d|D) ;; *) ensure_menu_symlink ;; esac

CLI_MODE=0
if [ $# -gt 0 ]; then
  CLI_MODE=1
  case "$1" in
    -h|--help|help) show_help; exit 0 ;;
    *) dispatch_choice "$1"; exit $? ;;
  esac
fi

while :; do
  draw_menu
  drain_stdin
  read_menu "${LBL_PROMPT}" || break
  [ -z "$CHOICE" ] && CHOICE="00"
  main_choice="$CHOICE"
  case "$main_choice" in r|R) continue ;; esac
  case "$main_choice" in 0|00|q|exit) ;; *) screen_clear ;; esac
  dispatch_choice "$main_choice"
  rc=$?
  [ "$rc" -eq 2 ] && break
  case "$main_choice" in
    20|21|23|24|25|1|2|3|4|6|7|8|10|11|12|13|14|15|16|S|s|77|88|99|nfqws|hdp|doh-proxy|z2|zapret2|apk-fix|sigfix|mirrors|mirror|yt|youtube|game|gamefilter|ipset|doh|blob|hosts|diag|test|warpscout|warp|tgws|tg|dpi|dpi-detector) ;;
    *) pause ;;
  esac
done

exit 0
