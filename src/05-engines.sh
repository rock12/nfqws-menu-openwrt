
# ---------------------------------------------------------------------------
# Определение установленного nfqws / nfqws2 и путей OpenWrt
# ---------------------------------------------------------------------------
HAS_NFQWS1=0
HAS_NFQWS2=0
NFQWS_VER=""

refresh_nfqws_flags() {
  HAS_NFQWS1=0
  HAS_NFQWS2=0
  pkg_is_installed "nfqws-keenetic" && HAS_NFQWS1=1
  pkg_is_installed "nfqws2-keenetic" && HAS_NFQWS2=1
}

nfqws_conf_path() {
  case "$1" in
    1) echo "/etc/nfqws/nfqws.conf" ;;
    2) echo "/etc/nfqws2/nfqws2.conf" ;;
  esac
}

nfqws_init_path() {
  case "$1" in
    1) echo "/etc/init.d/nfqws-keenetic" ;;
    2) echo "/etc/init.d/nfqws2-keenetic" ;;
  esac
}

nfqws_lists_dir() {
  case "$1" in
    1) echo "/etc/nfqws" ;;
    2) echo "/etc/nfqws2/lists" ;;
  esac
}

nfqws_blobs_dir() {
  case "$1" in
    1) echo "/etc/nfqws" ;;
    2) echo "/etc/nfqws2/blobs" ;;
  esac
}

service_restart() {
  local init_script="$1"
  [ -x "$init_script" ] && "$init_script" restart || {
    error "Не удалось перезапустить $init_script"
    return 1
  }
}

nfqws_service_running() {
  case "$1" in
    1) pidof nfqws >/dev/null 2>&1 ;;
    2) pidof nfqws2 >/dev/null 2>&1 ;;
  esac
}

pick_nfqws_ver() {
  refresh_nfqws_flags
  if [ "$HAS_NFQWS1" -eq 0 ] && [ "$HAS_NFQWS2" -eq 0 ]; then
    if zapret2_is_installed; then
      warn "У вас установлен zapret2. Выбор его стратегий доступен в разделе 2."
    else
      warn "Ни nfqws-keenetic, ни nfqws2-keenetic не установлены."
    fi
    if confirm_yes "Перейти к установке NFQWS / NFQWS2?"; then
      menu_install_nfqws
      refresh_nfqws_flags
    fi
  fi
  if [ "$HAS_NFQWS1" -eq 0 ] && [ "$HAS_NFQWS2" -eq 0 ]; then
    return 1
  elif [ "$HAS_NFQWS1" -eq 1 ] && [ "$HAS_NFQWS2" -eq 1 ]; then
    echo "  1) nfqws-keenetic  (v1)"
    echo "  2) nfqws2-keenetic (v2)"
    read_menu "Выберите версию [2]: " || return 1
    case "${CHOICE:-2}" in
      1) NFQWS_VER=1 ;;
      *) NFQWS_VER=2 ;;
    esac
  elif [ "$HAS_NFQWS1" -eq 1 ]; then
    NFQWS_VER=1
  else
    NFQWS_VER=2
  fi
  return 0
}

backup_file() {
  local f="$1" b old i=0 bdir prefix
  [ -f "$f" ] || return 0
  case "$f" in
    /etc/config/*)
      bdir="${MENU_DIR}/backups"
      mkdir -p "$bdir" 2>/dev/null || true
      prefix="${bdir}/$(basename "$f").bak."
      ;;
    *)
      prefix="${f}.bak."
      ;;
  esac
  b=$(mktemp "${prefix}$(date +%Y%m%d%H%M%S).XXXXXX") || return 1
  if cat "$f" > "$b"; then
    info "Бэкап: $b"
    # Оставляем не более 5 последних бэкапов
    for old in $(ls -1t "${prefix}"* 2>/dev/null); do
      i=$((i + 1))
      [ "$i" -gt 5 ] && rm -f "$old" 2>/dev/null || true
    done
  else
    rm -f "$b"
    error "Не удалось сохранить $f"
    return 1
  fi
}
