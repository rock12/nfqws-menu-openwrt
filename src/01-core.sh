#!/bin/sh
# nfqws-menu.sh — интерактивное меню установки и управления
# nfqws-keenetic / nfqws2-keenetic / nfqws-keenetic-web и warpscout для OpenWrt
# Порт: https://github.com/rndnaame/nfqws-menu (OpenWrt Edition)
# Версия: 1.0.88-openwrt

SCRIPT_VERSION="1.0.88-openwrt"
export PATH="${PATH:-/usr/bin:/bin}:/usr/sbin:/sbin:/usr/bin:/bin"
REPO="rndnaame/nfqws-menu"
BRANCH="main"
RAW_BASE="https://raw.githubusercontent.com/${REPO}/${BRANCH}"
API_BASE="https://api.github.com/repos/${REPO}"
OPENWRT_RAW_BASE="https://raw.githubusercontent.com/rock12/nfqws-menu-openwrt/openwrt-reliability"
SELF_UPDATE_URL="${OPENWRT_RAW_BASE}/nfqws-menu.sh"

# Пути OpenWrt
MENU_DIR="/etc/nfqws-menu"
CACHE_DIR="${MENU_DIR}/cache"
STRAT_CACHE_DIR="${MENU_DIR}/strategies"
MENU_TMPDIR="/tmp/nfqws-menu-$$"
BIN_LINK="/usr/bin/menu"

# Таймауты HTTP
CURL_CONNECT_TIMEOUT=6
CURL_MAX_TIME=25
CURL_FILE_MAX_TIME=180
WGET_TIMEOUT=20
WGET_FILE_TIMEOUT=180

# Интерфейсы-туннели для fallback скачивания (если GitHub заблокирован)
FALLBACK_IFACES="awg0 wg0 warp0 tun0 nwg0"

# Локализация
LANG_FILE="${MENU_DIR}/lang"
UI_LANG=""

# ANSI цвета (совместимо с ash / BusyBox)
if [ -t 1 ]; then
  RED=$(printf '\033[0;31m')
  GREEN=$(printf '\033[0;32m')
  YELLOW=$(printf '\033[1;33m')
  CYAN=$(printf '\033[0;36m')
  BLUE=$(printf '\033[0;34m')
  MAGENTA=$(printf '\033[0;35m')
  BOLD=$(printf '\033[1m')
  DIM=$(printf '\033[2m')
  NC=$(printf '\033[0m')
else
  RED=""; GREEN=""; YELLOW=""; CYAN=""; BLUE=""; MAGENTA=""; BOLD=""; DIM=""; NC=""
fi

# ---------------------------------------------------------------------------
# Очистка временных файлов
# ---------------------------------------------------------------------------
_cleanup_tmpdir() {
  rm -rf "$MENU_TMPDIR" 2>/dev/null || true
}
_pid_is_this_menu() {
  local pid="$1" cmd
  [ -r "/proc/${pid}/cmdline" ] || return 0
  cmd=$(tr '\0' ' ' < "/proc/${pid}/cmdline" 2>/dev/null || true)
  case "$cmd" in
    *nfqws-menu*|*/menu*|menu|"menu "*) return 0 ;;
    *) return 1 ;;
  esac
}
_cleanup_stale_tmp() {
  local d pid
  for d in /tmp/nfqws-menu-*; do
    [ -d "$d" ] || continue
    [ "$d" = "$MENU_TMPDIR" ] && continue
    pid=${d##*-}
    case "$pid" in
      ''|*[!0-9]*) rm -rf "$d" 2>/dev/null || true; continue ;;
    esac
    if kill -0 "$pid" 2>/dev/null && _pid_is_this_menu "$pid"; then
      continue
    fi
    rm -rf "$d" 2>/dev/null || true
  done
}
_DIAG_BG_PIDS=""
_diag_kill_bg() {
  local p
  [ -n "${_DIAG_BG_PIDS:-}" ] || return 0
  for p in $_DIAG_BG_PIDS; do
    kill "$p" 2>/dev/null || true
  done
  _DIAG_BG_PIDS=""
}
_on_signal() {
  trap - INT TERM HUP
  _diag_kill_bg
  exit 130
}
case "${1:-}" in
  doctor|doctor-report|d|D) ;;
  *)
    trap '_cleanup_tmpdir' EXIT
    trap '_on_signal' INT TERM HUP
    _cleanup_stale_tmp
    mkdir -p "$MENU_TMPDIR" "$MENU_DIR" "$CACHE_DIR" "$STRAT_CACHE_DIR" 2>/dev/null || true ;;
esac

# ---------------------------------------------------------------------------
# Логирование и ввод
# ---------------------------------------------------------------------------
info()  { printf '%s\n' "${GREEN}[+]${NC} $*"; }
warn()  { printf '%s\n' "${YELLOW}[!]${NC} $*"; }
error() { printf '%s\n' "${RED}[x]${NC} $*"; }
ask()   { printf '%s' "${CYAN}[?]${NC} $*"; }

drain_stdin() {
  # Безопасная очистка stdin без блокировки и без зацикливания на EOF
  [ -t 0 ] || return 0
  if [ -n "${BASH_VERSION:-}" ]; then
    while read -r -t 0.01 _ 2>/dev/null; do :; done
  fi
}

read_menu() {
  local prompt="$1"
  printf '%s' "$prompt"
  read -r CHOICE || return 1
  CHOICE=$(printf '%s' "$CHOICE" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  return 0
}

confirm_yes() {
  local q="$1" ans
  ask "$q [${GREEN}Y${NC}/${RED}n${NC}]: "
  read -r ans || ans=""
  ans=$(printf '%s' "$ans" | tr -d '\r')
  case "$ans" in
    n|N|н|Н|no|нет) return 1 ;;
    *) return 0 ;;
  esac
}

confirm_no() {
  local q="$1" ans
  ask "$q [${RED}y${NC}/${GREEN}N${NC}]: "
  read -r ans || ans=""
  ans=$(printf '%s' "$ans" | tr -d '\r')
  case "$ans" in
    y|Y|д|Д|yes|да) return 0 ;;
    *) return 1 ;;
  esac
}

pause() {
  echo
  printf '%s' "${DIM}${LBL_PRESS_ENTER}${NC}"
  read -r _ 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# Язык интерфейса (RU / EN)
# ---------------------------------------------------------------------------
ui_detect_default_lang() {
  if [ -f "$LANG_FILE" ]; then
    UI_LANG=$(tr -d ' \t\r\n' < "$LANG_FILE" 2>/dev/null)
  fi
  case "$UI_LANG" in
    ru|en) ;;
    *) UI_LANG="ru" ;;
  esac
}

ui_apply_lang() {
  if [ "$UI_LANG" = "en" ]; then
    LBL_SEC_COMP="COMPONENTS"
    LBL_M1="Install NFQWS / NFQWS2"
    LBL_SEC_STRAT="STRATEGIES / LISTS"
    LBL_M2="Select Strategy"
    LBL_M3="Update IPSet List"
    LBL_M4="Download rkn.list (125k+ domains)"
    LBL_M5="DoT/DoH Bypass in NFQWS"
    LBL_M6="Change active fake:blob"
    LBL_M7="Update hosts (/etc/hosts)"
    LBL_M10="Game Filter (1024-65535)"
    LBL_M13="Check & auto-benchmark"
    LBL_SEC_Z2="ZAPRET2 + LuCI (Dushnilin / Flowseal)"
    LBL_M14="zapret2 + LuCI & Flowseal strategies"
    LBL_SEC_UTILS="UTILITIES"
    LBL_M8="warpscout (WARP endpoints / WG / AWG)"
    LBL_M9="TG WS Proxy (sTGWS / SOCKS5 / Rust / MTProto)"
    LBL_M11="dpi-detector (DPI check)"
    LBL_M12="AmneziaWG (install kmod / tools / LuCI)"
    LBL_SEC_SVC="SERVICE"
    LBL_M88="Uninstall packages"
    LBL_M99="Update script"
    LBL_M00="Exit"
    LBL_PROMPT="Your choice [00]: "
    LBL_PRESS_ENTER="Press Enter to continue..."
    LBL_BACK="Back"
    LBL_INSTALLED="Installed components"
    LBL_NONE="none"
    LBL_RUNNING="running"
    LBL_STOPPED="stopped"
  else
    LBL_SEC_COMP="КОМПОНЕНТЫ"
    LBL_M1="Установка NFQWS / NFQWS2"
    LBL_SEC_STRAT="СТРАТЕГИИ / СПИСКИ"
    LBL_M2="Выбор стратегии"
    LBL_M3="Обновить IPSet List"
    LBL_M4="Загрузить rkn.list (125k+ доменов)"
    LBL_M5="Обход блокировки DoT/DoH"
    LBL_M6="Смена активных fake:blob"
    LBL_M7="Обновление hosts (/etc/hosts)"
    LBL_M10="Game Filter (1024-65535)"
    LBL_M13="Проверка и автоподбор"
    LBL_SEC_Z2="ZAPRET2 + LuCI (Dushnilin / Flowseal)"
    LBL_M14="zapret2 + LuCI и стратегии Flowseal"
    LBL_SEC_UTILS="УТИЛИТЫ"
    LBL_M8="warpscout (WARP эндпоинты / WG / AWG)"
    LBL_M9="TG WS Proxy (sTGWS / SOCKS5 / Rust / MTProto)"
    LBL_M11="dpi-detector (проверка DPI)"
    LBL_M12="AmneziaWG (установка kmod / tools / LuCI)"
    LBL_SEC_SVC="СЕРВИС"
    LBL_M88="Удаление пакетов"
    LBL_M99="Обновить скрипт"
    LBL_M00="Выход"
    LBL_PROMPT="Ваш выбор [00]: "
    LBL_PRESS_ENTER="Нажмите Enter для продолжения..."
    LBL_BACK="Назад"
    LBL_INSTALLED="Установленные компоненты"
    LBL_NONE="не установлены"
    LBL_RUNNING="запущен"
    LBL_STOPPED="остановлен"
  fi
}

menu_change_language() {
  if [ "$UI_LANG" = "ru" ]; then
    UI_LANG="en"
  else
    UI_LANG="ru"
  fi
  printf '%s\n' "$UI_LANG" > "$LANG_FILE"
  ui_apply_lang
}

ui_detect_default_lang
ui_apply_lang
