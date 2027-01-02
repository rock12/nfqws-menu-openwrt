#!/bin/sh
# nfqws-menu.sh — интерактивное меню установки и управления
# nfqws-keenetic / nfqws2-keenetic / nfqws-keenetic-web и warpscout для OpenWrt
# Порт: https://github.com/rndnaame/nfqws-menu (OpenWrt Edition)
# Версия: 1.0.90-openwrt

SCRIPT_VERSION="1.0.90-openwrt"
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

# ---------------------------------------------------------------------------
# Пакетный менеджер OpenWrt: opkg (<=24.10) или apk (>=25.xx / Snapshot)
# ---------------------------------------------------------------------------
PKG_MGR=""
detect_pkg_mgr() {
  if command -v apk >/dev/null 2>&1 && [ ! -x /bin/opkg ]; then
    PKG_MGR="apk"
  elif command -v opkg >/dev/null 2>&1; then
    PKG_MGR="opkg"
  elif command -v apk >/dev/null 2>&1; then
    PKG_MGR="apk"
  else
    PKG_MGR=""
  fi
}
detect_pkg_mgr

# Never remove the package manager's lock or interrupt LuCI.
opkg_wait() {
  local left=30
  while pidof opkg >/dev/null 2>&1; do
    [ "$left" -gt 0 ] || { error "opkg занят. Повторите позже."; return 1; }
    sleep 1
    left=$((left - 1))
  done
}

remove_installed() {
  local p
  for p in "$@"; do
    pkg_is_installed "$p" || continue
    pkg_remove "$p" && ! pkg_is_installed "$p" || {
      error "Не удалось удалить $p. Проверьте состояние пакетов."
      return 1
    }
  done
}

atomic_copy() {
  local src="$1" dst="$2" mode="$3" tmp
  [ -f "$src" ] && [ ! -L "$dst" ] && [ ! -d "$dst" ] || return 1
  tmp=$(mktemp "$dst.new.XXXXXX") || return 1
  if cat "$src" > "$tmp" && chmod "$mode" "$tmp" && sync && mv -f "$tmp" "$dst"; then
    sync 2>/dev/null || true
    return 0
  fi
  rm -f "$tmp"
  return 1
}

# One pin per upstream public key. Update only after checking rotation.
fetch_key() {
  local url="$1" dest="$2" sum tmp="$MENU_TMPDIR/key.download"
  case "${url##*/}" in
    nfqws-keenetic.pem) sum=8635712c73c59ff2cbf4cd986fc9e645ee01bffd35f228d13381cb48ca666c15 ;;
    nfqws-keenetic.pub) sum=a22ecde53a5e0438f389942065a79f2308c67a8526343b87fc90f863fba8dc70 ;;
    nfqws2-keenetic.pem) sum=4af57e5d215f4094388c1d98ca4cd0403d4dff410b7c20f1f8dce03efd9ea149 ;;
    nfqws2-keenetic.pub) sum=08a041a7e002244182bb6a8c907061819bc520d997a91037555e3fc6337cbd18 ;;
    nfqws-keenetic-web.pem) sum=05bedbce1d4e83e69373e541ef277edb889f9c88ffbaf2b259ffe974df0cd2ba ;;
    nfqws-keenetic-web.pub) sum=5a288557db27e113574613fdb35f6fcf574b535ff3aa588a0e959acf63b2214d ;;
    tg-ws-proxy.pem) sum=b1b8effc68227de75179c8e00b28057887c5a0944fd732d227cb3ffcec5f33ab ;;
    *) return 1 ;;
  esac
  download_file "$url" "$tmp" && [ "$(file_sha256 "$tmp")" = "$sum" ] &&
    atomic_copy "$tmp" "$dest" 644 || { error "Ошибка проверки или записи ключа $url"; return 1; }
}

pkg_is_installed() {
  local pkg="$1"
  case "$PKG_MGR" in
    opkg)
      awk -v p="$pkg" '
        /^Package:/ { found = ($2 == p) }
        found && /^Status:/ && $NF == "installed" { ok = 1; exit }
        /^$/ { found = 0 }
        END { exit(ok ? 0 : 1) }
      ' /usr/lib/opkg/status 2>/dev/null
      ;;
    apk)
      apk info -e "$pkg" >/dev/null 2>&1
      ;;
    *)
      return 1
      ;;
  esac
}

pkg_version() {
  local pkg="$1"
  case "$PKG_MGR" in
    opkg)
      awk -v p="$pkg" '
        /^Package:/ { found = ($2 == p); ver = "" }
        found && /^Version:/ { ver = $2 }
        found && /^Status:/ && $NF == "installed" { if (ver != "") { print ver; exit } }
        /^$/ { found = 0 }
      ' /usr/lib/opkg/status 2>/dev/null
      ;;
    apk)
      local installed=""
      if [ -r /lib/apk/db/installed ]; then
        installed=$(awk -v p="$pkg" '/^P:/ {matchpkg=(substr($0,3)==p)} matchpkg && /^V:/ {print substr($0,3); exit}' /lib/apk/db/installed)
      fi
      if [ -n "$installed" ]; then printf '%s\n' "$installed"
      else apk list --installed "$pkg" 2>/dev/null | awk -v p="$pkg-" 'index($1,p)==1 {print substr($1,length(p)+1); exit}'
      fi
      ;;
  esac
}

pkg_update() {
  case "$PKG_MGR" in
    opkg)
      opkg_wait || return 1
      opkg update
      ;;
    apk)
      apk update
      ;;
    *)
      error "Пакетный менеджер (opkg/apk) не найден."
      return 1
      ;;
  esac
}

pkg_install() {
  case "$PKG_MGR" in
    opkg)
      opkg_wait || return 1
      opkg install "$@"
      ;;
    apk)
      apk --update-cache add "$@"
      ;;
    *)
      return 1
      ;;
  esac
}

pkg_remove() {
  case "$PKG_MGR" in
    opkg)
      opkg_wait || return 1
      opkg remove "$@"
      ;;
    apk)
      apk del "$@"
      ;;
    *)
      return 1
      ;;
  esac
}

# ---------------------------------------------------------------------------
# Архитектура и информация об OpenWrt
# ---------------------------------------------------------------------------
ARCH=""
ARCH_RAW=""
ARCH_SOURCE=""
OWRT_MODEL=""
OWRT_RELEASE=""

_arch_normalize() {
  case "$1" in
    aarch64*|arm64*)               echo "aarch64" ;;
    armv7*|arm_cortex*|arm_mpcore*) echo "armv7" ;;
    mips64el*)                     echo "mips64el" ;;
    mips64*)                       echo "mips64" ;;
    mipsel*|mipselsf*)             echo "mipsel" ;;
    mips*|mipssf*)                 echo "mips" ;;
    x86_64*|amd64*|x64*)           echo "x86_64" ;;
    i[3-6]86*|x86*)                echo "x86" ;;
    *)                             echo "" ;;
  esac
}

_arch_pick_best() {
  awk '
    $1 == "arch" && $2 != "" && $2 != "all" && $2 != "noarch" {
      p = $3 + 0
      n = $2
      score = p * 10
      if (score > best) { best = score; name = n }
    }
    END { if (name != "") print name }
  '
}

detect_arch() {
  ARCH=""
  ARCH_RAW=""
  ARCH_SOURCE=""

  if [ "$PKG_MGR" = "opkg" ]; then
    ARCH_RAW=$(opkg print-architecture 2>/dev/null | _arch_pick_best)
    ARCH=$(_arch_normalize "$ARCH_RAW")
    [ -n "$ARCH" ] && ARCH_SOURCE="opkg"
  elif [ "$PKG_MGR" = "apk" ]; then
    ARCH_RAW=$(apk --print-arch 2>/dev/null | head -1 | tr -d ' \t\r\n')
    ARCH=$(_arch_normalize "$ARCH_RAW")
    [ -n "$ARCH" ] && ARCH_SOURCE="apk"
  fi

  if [ -z "$ARCH" ] && [ -f /etc/openwrt_release ]; then
    ARCH_RAW=$(sed -n "s/^DISTRIB_ARCH=['\"]\([^'\"]*\)['\"].*/\1/p" /etc/openwrt_release 2>/dev/null | head -1)
    ARCH=$(_arch_normalize "$ARCH_RAW")
    [ -n "$ARCH" ] && ARCH_SOURCE="release"
  fi

  if [ -z "$ARCH" ]; then
    ARCH_RAW=$(uname -m 2>/dev/null || echo "")
    ARCH=$(_arch_normalize "$ARCH_RAW")
    [ -n "$ARCH" ] && ARCH_SOURCE="uname"
  fi
}

detect_openwrt_info() {
  if [ -f /tmp/sysinfo/model ]; then
    OWRT_MODEL=$(tr -d '\r\n' < /tmp/sysinfo/model 2>/dev/null)
  elif [ -f /proc/device-tree/model ]; then
    OWRT_MODEL=$(tr -d '\0\r\n' < /proc/device-tree/model 2>/dev/null)
  fi
  [ -z "$OWRT_MODEL" ] && OWRT_MODEL="OpenWrt Router"

  if [ -f /etc/openwrt_release ]; then
    OWRT_RELEASE=$(sed -n "s/^DISTRIB_DESCRIPTION=['\"]\([^'\"]*\)['\"].*/\1/p" /etc/openwrt_release 2>/dev/null | head -1)
    [ -z "$OWRT_RELEASE" ] && OWRT_RELEASE=$(sed -n "s/^DISTRIB_RELEASE=['\"]\([^'\"]*\)['\"].*/\1/p" /etc/openwrt_release 2>/dev/null | head -1)
  fi
  [ -z "$OWRT_RELEASE" ] && OWRT_RELEASE="OpenWrt"
}

check_nfqueue_kmods() {
  # Проверяем наличие модулей nfnetlink_queue / nft_queue
  if lsmod 2>/dev/null | grep -qE '^(nfnetlink_queue|nft_queue|xt_NFQUEUE)([[:space:]]|$)'; then
    return 0
  fi
  if [ -n "$(find /lib/modules -name '*nfnetlink_queue*' -o -name '*nft_queue*' 2>/dev/null | head -1)" ]; then
    return 0
  fi
  pkg_is_installed "kmod-nfnetlink-queue" && return 0
  pkg_is_installed "kmod-nft-queue" && return 0
  return 1
}

overlay_free_kb() {
  local avail=""
  avail=$(df -kP /overlay 2>/dev/null | awk 'NR==2 {print $4}')
  [ -z "$avail" ] && avail=$(df -kP / 2>/dev/null | awk 'NR==2 {print $4}')
  echo "${avail:-0}"
}

check_free_space_kb() {
  local req_kb="$1" avail_kb
  avail_kb=$(overlay_free_kb)
  case "$avail_kb" in ''|*[!0-9]*) return 0 ;; esac
  if [ "$avail_kb" -lt "$req_kb" ]; then
    warn "Мало свободного места в /overlay: $((avail_kb / 1024)) МБ (рекомендуется >= $((req_kb / 1024)) МБ)."
    confirm_no "Всё равно продолжить?" || return 1
  fi
  return 0
}

detect_arch
detect_openwrt_info

# ---------------------------------------------------------------------------
# HTTP клиент + зеркала GitHub
# ---------------------------------------------------------------------------
github_alt_urls() {
  local url="$1" rest user repo branch rel mode="" pfx=""
  [ -f "${MENU_DIR}/gh_mirror_mode" ] && mode=$(cat "${MENU_DIR}/gh_mirror_mode" 2>/dev/null || true)
  case "$mode" in
    proxy:https://*|proxy:http://*)
      pfx="${mode#proxy:}"
      case "$pfx" in */) ;; *) pfx="${pfx}/" ;; esac
      case "$url" in
        https://raw.githubusercontent.com/*|https://github.com/*|https://api.github.com/*)
          printf '%s\n' "${pfx}${url}"
          ;;
      esac
      ;;
  esac

  case "$url" in
    https://raw.githubusercontent.com/*)
      rest="${url#https://raw.githubusercontent.com/}"
      user="${rest%%/*}"; rest="${rest#*/}"
      repo="${rest%%/*}"; rest="${rest#*/}"
      case "$rest" in
        refs/heads/*) rest="${rest#refs/heads/}" ;;
        refs/tags/*)  rest="${rest#refs/tags/}" ;;
      esac
      branch="${rest%%/*}"; rel="${rest#*/}"
      if [ "$mode" = "cdn_first" ]; then
        printf '%s\n' \
          "https://cdn.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://gcore.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://fastly.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://testingcf.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://ghproxy.net/${url}" \
          "$url"
      elif [ "$mode" = "ghproxy_first" ]; then
        printf '%s\n' \
          "https://ghproxy.net/${url}" \
          "https://cdn.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://gcore.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://fastly.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://testingcf.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "$url"
      else
        printf '%s\n' \
          "$url" \
          "https://cdn.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://gcore.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://fastly.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://testingcf.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://ghproxy.net/${url}"
      fi
      ;;
    https://github.com/*|https://api.github.com/*)
      if [ "$mode" = "ghproxy_first" ] || [ "$mode" = "cdn_first" ]; then
        printf '%s\n' \
          "https://ghproxy.net/${url}" \
          "$url"
      else
        printf '%s\n' \
          "$url" \
          "https://ghproxy.net/${url}"
      fi
      ;;
    *)
      printf '%s\n' "$url"
      ;;
  esac
}

list_up_fallback_ifaces() {
  local ifc
  for ifc in $FALLBACK_IFACES; do
    ip link show "$ifc" 2>/dev/null | grep -q "UP" && printf '%s\n' "$ifc"
  done
}

_http_get_stdout() {
  local url="$1" iface="${2:-}"
  if command -v curl >/dev/null 2>&1; then
    if [ -n "$iface" ]; then
      curl -fsSL --interface "$iface" --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_MAX_TIME" "$url" 2>/dev/null
    else
      curl -fsSL --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_MAX_TIME" "$url" 2>/dev/null
    fi
  elif command -v wget >/dev/null 2>&1; then
    [ -n "$iface" ] && return 1
    wget -qO- -T "$WGET_TIMEOUT" "$url" 2>/dev/null
  elif command -v uclient-fetch >/dev/null 2>&1; then
    [ -n "$iface" ] && return 1
    uclient-fetch -qO- -T "$WGET_TIMEOUT" "$url" 2>/dev/null
  else
    return 127
  fi
}

_http_get_file() {
  local url="$1" out="$2" iface="${3:-}"
  if command -v curl >/dev/null 2>&1; then
    if [ -n "$iface" ]; then
      curl -fsSL --interface "$iface" --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_FILE_MAX_TIME" -o "$out" "$url" 2>/dev/null
    else
      curl -fsSL --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_FILE_MAX_TIME" -o "$out" "$url" 2>/dev/null
    fi
  elif command -v wget >/dev/null 2>&1; then
    [ -n "$iface" ] && return 1
    wget -qO "$out" -T "$WGET_FILE_TIMEOUT" "$url" 2>/dev/null
  elif command -v uclient-fetch >/dev/null 2>&1; then
    [ -n "$iface" ] && return 1
    uclient-fetch -qO "$out" -T "$WGET_FILE_TIMEOUT" "$url" 2>/dev/null
  else
    return 127
  fi
}

fetch_url() {
  local url="$1" u out="" ifc _had_f=0
  case $- in *f*) _had_f=1 ;; esac
  set -f
  for u in $(github_alt_urls "$url"); do
    out=$(_http_get_stdout "$u") && [ -n "$out" ] && { [ "$_had_f" -eq 0 ] && set +f; printf '%s\n' "$out"; return 0; }
  done
  for ifc in $(list_up_fallback_ifaces); do
    for u in $(github_alt_urls "$url"); do
      out=$(_http_get_stdout "$u" "$ifc") && [ -n "$out" ] && { [ "$_had_f" -eq 0 ] && set +f; printf '%s\n' "$out"; return 0; }
    done
  done
  [ "$_had_f" -eq 0 ] && set +f
  return 1
}

# Имя файла без пути и без "..". Печатает имя и возвращает 0, иначе 1.
_safe_filename() {
  case "$1" in
    ''|*[!A-Za-z0-9._-]*|*..*) return 1 ;;
  esac
  printf '%s\n' "$1"
}

# uci set без повторного разбора значения оболочкой (кавычки и $() остаются текстом).
uci_set_val() {
  uci set "$(printf '%s=%s' "$1" "$2")"
}

_DL_SEQ=0
download_file() {
  local url="$1" out="$2" u tmp ifc _had_f=0
  _DL_SEQ=$((_DL_SEQ + 1))
  tmp="${MENU_TMPDIR}/dl.$$.${_DL_SEQ}"
  mkdir -p "$MENU_TMPDIR" "$(dirname "$out")" 2>/dev/null || true
  case $- in *f*) _had_f=1 ;; esac
  set -f
  for u in $(github_alt_urls "$url"); do
    if _http_get_file "$u" "$tmp" && [ -s "$tmp" ]; then
      if mv -f "$tmp" "$out" 2>/dev/null || { cp -f "$tmp" "$out" 2>/dev/null && rm -f "$tmp" 2>/dev/null; }; then
        [ "$_had_f" -eq 0 ] && set +f
        return 0
      fi
    fi
    rm -f "$tmp" 2>/dev/null || true
  done
  for ifc in $(list_up_fallback_ifaces); do
    for u in $(github_alt_urls "$url"); do
      if _http_get_file "$u" "$tmp" "$ifc" && [ -s "$tmp" ]; then
        if mv -f "$tmp" "$out" 2>/dev/null || { cp -f "$tmp" "$out" 2>/dev/null && rm -f "$tmp" 2>/dev/null; }; then
          [ "$_had_f" -eq 0 ] && set +f
          return 0
        fi
      fi
      rm -f "$tmp" 2>/dev/null || true
    done
  done
  [ "$_had_f" -eq 0 ] && set +f
  rm -f "$tmp" 2>/dev/null || true
  return 1
}

# ---------------------------------------------------------------------------
# SHA256
# ---------------------------------------------------------------------------
file_sha256() {
  local f="$1"
  [ -f "$f" ] || return 1
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$f" 2>/dev/null | awk '{print $1}'
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 "$f" 2>/dev/null | awk '{print $NF}'
  else
    return 1
  fi
}

BLOBS_SUMS_CACHE="${CACHE_DIR}/blobs_SHA256SUMS"
ensure_blobs_sha256sums() {
  local now mtime age=99999
  if [ -f "$BLOBS_SUMS_CACHE" ] && [ -s "$BLOBS_SUMS_CACHE" ]; then
    now=$(date +%s 2>/dev/null || echo 0)
    mtime=$(date -r "$BLOBS_SUMS_CACHE" +%s 2>/dev/null || echo 0)
    case "$now" in ''|*[!0-9]*) now=0 ;; esac
    case "$mtime" in ''|*[!0-9]*) mtime=0 ;; esac
    if [ "$now" -gt 0 ] && [ "$mtime" -gt 0 ]; then
      age=$((now - mtime))
      [ "$age" -ge 0 ] && [ "$age" -lt 3600 ] && return 0
    fi
  fi
  download_file "${RAW_BASE}/strategies/blobs/SHA256SUMS" "$BLOBS_SUMS_CACHE"
}

blob_expected_sha256() {
  local name="$1"
  [ -f "$BLOBS_SUMS_CACHE" ] || return 1
  awk -v n="$name" '
    {
      sub(/\r$/, "")
      f = $2
      sub(/^\*/, "", f)
      sub(/^.*\//, "", f)
      if (f == n) { print $1; exit }
    }
  ' "$BLOBS_SUMS_CACHE"
}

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

# ---------------------------------------------------------------------------
# 1. Установка NFQWS / NFQWS2 / Web на OpenWrt (opkg и apk)
# ---------------------------------------------------------------------------
install_deps() {
  pkg_update || return 1
  pkg_install ca-certificates curl || return 1
}

setup_nfqws_openwrt_repo() {
  local pkg="$1"
  local base_url="https://nfqws.github.io/${pkg}/openwrt"
  local mirror_url=""
  case "$pkg" in
    nfqws-keenetic)     mirror_url="https://sw.ext.io/nfqws/openwrt" ;;
    nfqws-keenetic-web) mirror_url="https://sw.ext.io/nfqws-web/openwrt" ;;
  esac

  if [ "$PKG_MGR" = "opkg" ]; then
    local pub_tmp="${MENU_TMPDIR}/${pkg}.pub"
    info "Добавление ключа и репозитория opkg для ${pkg}..."
    if ! fetch_key "${base_url}/${pkg}.pub" "$pub_tmp"; then
      if [ -n "$mirror_url" ] && fetch_key "${mirror_url}/${pkg}.pub" "$pub_tmp"; then
        base_url="$mirror_url"
        info "Используется зеркало: ${base_url}"
      else
        error "Не удалось скачать ключ ${base_url}/${pkg}.pub"
        return 1
      fi
    fi
    if command -v opkg-key >/dev/null 2>&1; then
      opkg-key add "$pub_tmp" || { rm -f "$pub_tmp" 2>/dev/null || true; error "Ошибка opkg-key add"; return 1; }
    elif command -v usign >/dev/null 2>&1; then
      local fp
      fp=$(usign -F -p "$pub_tmp" 2>/dev/null | head -1 | tr -dc '0-9a-fA-F')
      if [ -n "$fp" ]; then
        mkdir -p /etc/opkg/keys
        atomic_copy "$pub_tmp" "/etc/opkg/keys/$fp" 644 || return 1
      else
        rm -f "$pub_tmp" 2>/dev/null || true
        error "Не удалось вычислить fingerprint ключа через usign"
        return 1
      fi
    else
      error "Для импорта ключа нужен opkg-key или usign."
      return 1
    fi
    rm -f "$pub_tmp" 2>/dev/null || true
    mkdir -p /etc/opkg
    echo "src/gz $pkg $base_url" > "$MENU_TMPDIR/feed" &&
      atomic_copy "$MENU_TMPDIR/feed" "/etc/opkg/$pkg.conf" 644 || return 1
    pkg_update || return 1
  elif [ "$PKG_MGR" = "apk" ]; then
    info "Добавление ключа и репозитория apk для ${pkg}..."
    mkdir -p /etc/apk/keys /etc/apk/repositories.d
    if ! fetch_key "${base_url}/${pkg}.pem" "/etc/apk/keys/${pkg}.pem"; then
      if [ -n "$mirror_url" ] && fetch_key "${mirror_url}/${pkg}.pem" "/etc/apk/keys/${pkg}.pem"; then
        base_url="$mirror_url"
        info "Используется зеркало: ${base_url}"
      else
        error "Не удалось скачать ключ ${base_url}/${pkg}.pem"
        return 1
      fi
    fi
    echo "$base_url/packages.adb" > "$MENU_TMPDIR/feed" &&
      atomic_copy "$MENU_TMPDIR/feed" "/etc/apk/repositories.d/$pkg.list" 644 || return 1
    pkg_update || return 1
  else
    error "Неподдерживаемый пакетный менеджер: $PKG_MGR"
    return 1
  fi
}

ask_web_install() {
  echo
  if confirm_no "Установить веб-интерфейс nfqws-keenetic-web (порт 90)?"; then
    install_web
  fi
}

# Stage the target before removing a conflicting package.
stage_feed_package() {
  local name="$1" dir="$MENU_TMPDIR/feed-$1" ext
  rm -rf "$dir" 2>/dev/null || true
  mkdir -p "$dir" || return 1
  case "$PKG_MGR" in
    opkg) ext=ipk; opkg_wait && (cd "$dir" && opkg download "$name") || return 1 ;;
    apk) ext=apk; (cd "$dir" && apk fetch "$name") || return 1 ;;
    *) return 1 ;;
  esac
  set -- "$dir"/"$name"[-_]*."$ext"
  [ "$#" = 1 ] && [ -s "$1" ] || return 1
  staged_pkg="$1"
  [ "$PKG_MGR" != apk ] || apk verify "$staged_pkg"
}

switch_remove() {
  local p found=""
  for p in "$@"; do
    if pkg_is_installed "$p"; then found="$found $p"; fi
  done
  [ -n "$found" ] || return 0
  warn "Будут удалены:$found. Бэкап сохранит настройки, но не пакеты. Для возврата может потребоваться переустановка."
  confirm_no "Создать бэкап и продолжить?" || return 1
  menu_backup_all || return 1
  remove_installed "$@"
}

install_nfqws_package() {
  local target="$1" other="$2" staged_pkg=""
  check_free_space_kb 4096 || return 1
  install_deps && setup_nfqws_openwrt_repo "$target" || return 1
  if pkg_is_installed "$other" || pkg_is_installed zapret2; then
    stage_feed_package "$target" || { error "Не удалось подготовить $target. Старые пакеты сохранены."; return 1; }
    switch_remove luci-app-zapret2 zapret2 nfqws-keenetic-web "$other" || return 1
    if [ "$PKG_MGR" = apk ]; then
      apk add "$staged_pkg" || return 1
    else
      opkg_wait && opkg install "$staged_pkg" || return 1
    fi
  else
    pkg_install "$target" || return 1
  fi
  # apk extracts files with mtime=0 (1970-01-01); nfqws treats st_mtime==0 as unreadable.
  if [ "$target" = nfqws-keenetic ]; then
    touch /etc/nfqws/*.list /etc/nfqws/*.bin 2>/dev/null || true
  elif [ "$target" = nfqws2-keenetic ]; then
    touch /etc/nfqws2/lists/*.list /etc/nfqws2/blobs/*.bin /etc/nfqws2/lua/*.lua 2>/dev/null || true
  fi
  pkg_is_installed "$target" && "/etc/init.d/$target" enable &&
    service_restart "/etc/init.d/$target" || { error "Проверьте установку $target."; return 1; }
  info "$target установлен, команда перезапуска выполнена."
  ask_web_install
}

install_nfqws1() { install_nfqws_package nfqws-keenetic nfqws2-keenetic; }
install_nfqws2() { install_nfqws_package nfqws2-keenetic nfqws-keenetic; }
install_web() {
  check_free_space_kb 4096 || return 1
  info "Установка nfqws-keenetic-web для OpenWrt..."
  install_deps || return 1
  setup_nfqws_openwrt_repo "nfqws-keenetic-web" || return 1
  if pkg_install nfqws-keenetic-web; then
    local web_init=""
    if [ -x /etc/init.d/nfqws-keenetic-web ]; then
      web_init="/etc/init.d/nfqws-keenetic-web"
    elif [ -x /etc/init.d/lighttpd ]; then
      web_init="/etc/init.d/lighttpd"
    fi
    [ -n "$web_init" ] && "$web_init" enable && service_restart "$web_init" || return 1
    local lan_ip
    lan_ip=$(uci get network.lan.ipaddr 2>/dev/null | awk '{print $1}' | cut -d/ -f1)
    [ -z "$lan_ip" ] && lan_ip="<IP-роутера>"
    info "Веб-интерфейс установлен: http://${lan_ip}:90"
  else
    error "Ошибка установки nfqws-keenetic-web."
    return 1
  fi
}

# ---------------------------------------------------------------------------
# 1.4. https-dns-proxy (DNS over HTTPS, из StressOzz/Zapret-Manager)
# ---------------------------------------------------------------------------
DOH_CONF_FILE="/etc/config/https-dns-proxy"

doh_proxy_status() {
  [ -f "$DOH_CONF_FILE" ] || { echo ""; return; }
  local active
  active=$(grep -v '^[[:space:]]*#' "$DOH_CONF_FILE" 2>/dev/null)
  if printf '%s\n' "$active" | grep -Fq "dns.comss.one"; then echo "Comss"
  elif printf '%s\n' "$active" | grep -Fq "xbox-dns.ru"; then echo "Xbox"
  elif printf '%s\n' "$active" | grep -Fq "5u35p8m9i7.cloudflare-gateway.com"; then echo "dns.malw.link (CloudFlare)"
  elif printf '%s\n' "$active" | grep -Fq "dns.malw.link"; then echo "dns.malw.link"
  elif printf '%s\n' "$active" | grep -Fq "dns.mafioznik.xyz"; then echo "dns.mafioznik.xyz"
  elif printf '%s\n' "$active" | grep -Fq "eu.geohide.ru"; then echo "GeoHide EU"
  elif printf '%s\n' "$active" | grep -Fq "us.geohide.ru"; then echo "GeoHide US"
  elif printf '%s\n' "$active" | grep -Fq "geohide.ru"; then echo "GeoHide RU"
  elif printf '%s\n' "$active" | grep -Fq "dns.dns-ai.ru"; then echo "dns.dns-ai.ru"
  elif printf '%s\n' "$active" | grep -Fq "dns.yo1nk.app"; then echo "XyZ DNS"
  elif printf '%s\n' "$active" | grep -Fq "cloudflare-dns.com" && printf '%s\n' "$active" | grep -Fq "dns.google"; then echo "по умолчанию"
  elif printf '%s\n' "$active" | grep -Fq "cloudflare-dns.com"; then echo "Cloudflare"
  elif printf '%s\n' "$active" | grep -Fq "dns.quad9.net"; then echo "Quad 9"
  elif printf '%s\n' "$active" | grep -Fq "dns.google"; then echo "Google"
  elif printf '%s\n' "$active" | grep -Fq "dns.astracat.ru"; then echo "dns.astracat.ru"
  elif printf '%s\n' "$active" | grep -Fq "dns.nullsproxy.com"; then echo "dns.nullsproxy.com"
  else echo "установлен"
  fi
}

doh_proxy_install_toggle() {
  if pkg_is_installed "https-dns-proxy"; then
    confirm_no "Удалить https-dns-proxy и luci-app-https-dns-proxy?" || return 0
    info "Удаление DNS over HTTPS..."
    /etc/init.d/https-dns-proxy stop >/dev/null 2>&1 || true
    /etc/init.d/https-dns-proxy disable >/dev/null 2>&1 || true
    pkg_remove https-dns-proxy luci-app-https-dns-proxy 2>/dev/null || true
    rm -f "$DOH_CONF_FILE" "${MENU_DIR}/backups/https-dns-proxy.bak."* /etc/init.d/https-dns-proxy 2>/dev/null || true
    if [ -f /etc/config/dhcp ]; then
      backup_file /etc/config/dhcp
      sed -i \
        -e "/option doh_backup_noresolv '-1'/d" \
        -e "/option noresolv '1'/d" \
        -e "/list doh_backup_server ''/d" \
        -e "/list server '\/mask\.icloud\.com\/'/d" \
        -e "/list server '\/mask-h2\.icloud\.com\/'/d" \
        -e "/list server '\/use-application-dns\.net\/'/d" \
        -e "/list server '127\.0\.0\.1#5053'/d" \
        -e "/list server '127\.0\.0\.1#5054'/d" \
        -e "/list doh_server '127\.0\.0\.1#5053'/d" \
        -e "/list doh_server '127\.0\.0\.1#5054'/d" \
        /etc/config/dhcp
    fi
    /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
    info "DNS over HTTPS удалён."
  else
    check_free_space_kb 2048 || return 1
    info "Установка https-dns-proxy и luci-app-https-dns-proxy..."
    pkg_update || { error "Ошибка обновления индекса пакетов."; return 1; }
    if ! pkg_install https-dns-proxy; then
      error "Не удалось установить https-dns-proxy."
      return 1
    fi
    pkg_install luci-app-https-dns-proxy 2>/dev/null || warn "luci-app-https-dns-proxy не установлен (не критично)."
    /etc/init.d/https-dns-proxy enable >/dev/null 2>&1 || true
    /etc/init.d/https-dns-proxy restart >/dev/null 2>&1 || true
    info "DNS over HTTPS установлен."
  fi
}

doh_proxy_apply() {
  local name="$1" block="$2"
  if ! pkg_is_installed "https-dns-proxy"; then
    warn "Сначала установите https-dns-proxy (пункт 1)."
    return 1
  fi
  info "Настраиваем DNS over HTTPS: ${name}..."
  backup_file "$DOH_CONF_FILE"
  cat > "$DOH_CONF_FILE" <<'EOF'
config main 'config'
	option canary_domains_icloud '1'
	option canary_domains_mozilla '1'
	option dnsmasq_config_update '*'
	option force_dns '1'
	option notrack_dns '1'
	list force_dns_port '53'
	list force_dns_port '853'
	list force_dns_src_interface 'lan'
	option procd_trigger_wan6 '0'
	option heartbeat_domain 'heartbeat.mossdef.org'
	option heartbeat_sleep_timeout '10'
	option heartbeat_wait_timeout '10'
	option user 'nobody'
	option group 'nogroup'
	option listen_addr '127.0.0.1'
	option force_ip_family 'auto'
EOF
  printf '%s\n' "$block" >> "$DOH_CONF_FILE"
  /etc/init.d/https-dns-proxy restart >/dev/null 2>&1 || true
  /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
  info "DNS over HTTPS настроен (${name})!"
}

doh_proxy_geohide_menu() {
  echo
  printf '%s\n' "${BOLD}── Сервер GeoHide DNS ──${NC}"
  echo "  1) GeoHide RU"
  echo "  2) GeoHide EU"
  echo "  3) GeoHide US"
  echo "  0) Отмена"
  read_menu "${LBL_PROMPT}" || return 0
  case "$CHOICE" in
    1) doh_proxy_apply "GeoHide RU" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://geohide.ru/dns-query'\''')" ; pause ;;
    2) doh_proxy_apply "GeoHide EU" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://eu.geohide.ru/dns-query'\''')" ; pause ;;
    3) doh_proxy_apply "GeoHide US" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://us.geohide.ru/dns-query'\''')" ; pause ;;
    0|00|"") return 0 ;;
    *) warn "Неверный выбор."; pause ;;
  esac
}

menu_doh_proxy() {
  local st act_lbl
  while :; do
    st=$(doh_proxy_status)
    if pkg_is_installed "https-dns-proxy"; then
      act_lbl="Удалить DNS over HTTPS"
    else
      act_lbl="Установить DNS over HTTPS"
    fi
    echo
    printf '%s\n' "${BOLD}── DNS over HTTPS (https-dns-proxy) ──${NC}"
    if pkg_is_installed "https-dns-proxy"; then
      printf "  Статус: %s" "${GREEN}установлен${NC}"
      [ -n "$st" ] && printf " (${CYAN}%s${NC})" "$st"
      echo
    else
      printf "  Статус: %s\n" "${DIM}не установлен${NC}"
    fi
    echo
    echo "   1) ${act_lbl}"
    echo "   2) Настроить Xbox"
    echo "   3) Настроить Comss.one"
    echo "   4) Настроить Google"
    echo "   5) Настроить Quad 9"
    echo "   6) Настроить XyZ DNS"
    echo "   7) Настроить GeoHide (RU / EU / US)"
    echo "   8) Настроить Cloudflare"
    echo "   9) Настроить dns.dns-ai.ru"
    echo "  10) Настроить dns.malw.link"
    echo "  11) Настроить dns.astracat.ru"
    echo "  12) Настроить dns.mafioznik.xyz"
    echo "  13) Настроить dns.malw.link (CloudFlare)"
    echo "  14) Настроить dns.nullsproxy.com (Supercell)"
    echo "  15) Вернуть настройки по умолчанию"
    echo "   0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)  doh_proxy_install_toggle; pause ;;
      2)  doh_proxy_apply "Xbox" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://xbox-dns.ru/dns-query'\''')" ; pause ;;
      3)  doh_proxy_apply "Comss.one" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.comss.one/dns-query'\''\n\toption bootstrap_dns '\''92.38.152.163,93.115.24.204,2a03:90c0:56::1a5,2a02:7b40:5eb0:e95d::1'\''')" ; pause ;;
      4)  doh_proxy_apply "Google" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.google/dns-query'\''\n\toption bootstrap_dns '\''8.8.8.8,8.8.4.4,2001:4860:4860::8888,2001:4860:4860::8844'\''')" ; pause ;;
      5)  doh_proxy_apply "Quad 9" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.quad9.net/dns-query'\''\n\toption bootstrap_dns '\''9.9.9.9,149.112.112.112,2620:fe::fe,2620:fe::9'\''')" ; pause ;;
      6)  doh_proxy_apply "XyZ DNS" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.yo1nk.app/dns-query'\''')" ; pause ;;
      7)  doh_proxy_geohide_menu ;;
      8)  doh_proxy_apply "Cloudflare" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://cloudflare-dns.com/dns-query'\''\n\toption bootstrap_dns '\''1.1.1.1,1.0.0.1,2606:4700:4700::1111,2606:4700:4700::1001'\''')" ; pause ;;
      9)  doh_proxy_apply "dns.dns-ai.ru" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.dns-ai.ru/dns-query'\''')" ; pause ;;
      10) doh_proxy_apply "dns.malw.link" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.malw.link/dns-query'\''')" ; pause ;;
      11) doh_proxy_apply "dns.astracat.ru" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.astracat.ru/dns-query'\''')" ; pause ;;
      12) doh_proxy_apply "dns.mafioznik.xyz" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.mafioznik.xyz/dns-query'\''')" ; pause ;;
      13) doh_proxy_apply "dns.malw.link (CloudFlare)" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://5u35p8m9i7.cloudflare-gateway.com/dns-query'\''')" ; pause ;;
      14) doh_proxy_apply "dns.nullsproxy.com" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.nullsproxy.com/dns-query'\''')" ; pause ;;
      15) doh_proxy_apply "по умолчанию" "$(printf '\nconfig https-dns-proxy\n\toption bootstrap_dns '\''1.1.1.1,1.0.0.1,2606:4700:4700::1111,2606:4700:4700::1001'\''\n\toption resolver_url '\''https://cloudflare-dns.com/dns-query'\''\n\toption listen_port '\''5053'\''\n\nconfig https-dns-proxy\n\toption bootstrap_dns '\''8.8.8.8,8.8.4.4,2001:4860:4860::8888,2001:4860:4860::8844'\''\n\toption resolver_url '\''https://dns.google/dns-query'\''\n\toption listen_port '\''5054'\''')" ; pause ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор." ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 1.5. zapret2 + LuCI (Dushnilin/zapret2-openwrt)
# ---------------------------------------------------------------------------
ZAPRET2_REL_BASE="https://github.com/Dushnilin/zapret2-openwrt/releases/download/v1.0.9"
verify_z2_asset() {
  local sum
  sum=$(awk -v name="$1" '$2==name {print $1; exit}' <<'Z2_SUMS'
7786883c083f9a500a1af83baab3329ae898225478edbedb377aa4b8a04e168a luci-app-zapret2.apk
655c1f775b3e094f82a60e916d1fdd4c00aa5afc88bff4f635648bfe9a451bd1 luci-app-zapret2.ipk
57ce6f61dee49dca80bb479466acc7b38239c2b16bc451b137a6b90abb60a9af zapret2_aarch64_cortex-a53.apk
1f9409bac4ab4975c03d0e16f2abe1439c574a8f732c98eb8f2833e26114c4ee zapret2_aarch64_cortex-a53.ipk
fb2ee32ac73db366b48c1772476aa34ba70b54e2b28da3cf3f521deb1c340ea8 zapret2_aarch64_cortex-a72.apk
6a22dbe18ae6ab6ad61bc7f8b5284e0de371caf4f55e2dc9dd1124900a8552eb zapret2_aarch64_cortex-a72.ipk
e671a2ca17def6d72493b56c2a73c618aef3965b46f91cf89962149761f384c0 zapret2_aarch64_cortex-a76.apk
0a9fb70e1937956f656e487a55f3db7979205d442643e78f0a227330054d88ac zapret2_aarch64_cortex-a76.ipk
9d5db973c28ca1959cfe800e7105b9a8c1434bd83bd5ddfdcdd2c69a5bf654a6 zapret2_aarch64_generic.apk
064998b171a63527202db0c8ae95295c2cc5b9befa1f15a59d6f66016e3ee48e zapret2_aarch64_generic.ipk
22d5c6086f35d28bc302e030c7fcc55c856edfe704496aa9c03e7cdd302fee17 zapret2_arm_arm1176jzf-s_vfp.apk
75b67bc55d46b950e0da3cca3725fa191e9c0c1ca9a1f4b6434ac538eb3276da zapret2_arm_arm1176jzf-s_vfp.ipk
d89db95c2b85ddc42755df8475a794d53a1d26f7de9b31fb9ee0db257db1d194 zapret2_arm_arm926ej-s.apk
9bdbaf5b517ff7dc27e1b3f5228a7ae4b369ea2ea44405d2db38c8310a6466da zapret2_arm_arm926ej-s.ipk
c9c255cd5518ed6da59e4ba71110217d2203873949b569987682b6a0b3d3cd39 zapret2_arm_cortex-a15_neon-vfpv4.apk
8ee93fe479ed44085444a887722c46ed52a3b11a7c519e660a2da5546ef510af zapret2_arm_cortex-a15_neon-vfpv4.ipk
00829744756b830daf09fec17803de9278c150242b2e4848c6e4ddbdccd2f614 zapret2_arm_cortex-a5.apk
14fbcd9715f3fc6940e71b741f5ce958653a4ba8214c36fb2fa082c41011c892 zapret2_arm_cortex-a5.ipk
21d90f56aecb59cff341d69a38274c5cb46b1a1c57ecc11823231bebcc6c87a0 zapret2_arm_cortex-a5_vfpv4.apk
d9451677c23fa9fdd663f2962bfef32fe1ba2d27c55326649167317a541278ac zapret2_arm_cortex-a5_vfpv4.ipk
58643f098ed97835280958dfc5bc5b3b2b30ab0fd2780ee4327f1f02e54216cc zapret2_arm_cortex-a7.apk
357c9db3b804d03ae7c92d69f398cfe567b82e9684bee4f18e899f260eef4872 zapret2_arm_cortex-a7.ipk
acfe38ab1b43a54214eebfbc49c0e3ea5c83fbf9bd50cd8f28121dc3bbffc34a zapret2_arm_cortex-a7_neon-vfpv4.apk
4f95a59aa8eda26bab95642c71d5824ccdb03f1cdfd28efa12e86b2e2781efde zapret2_arm_cortex-a7_neon-vfpv4.ipk
6c24bfe0775dce2b4457926afdc4f632a25cd4bb36153732a8732df1fad9e7a2 zapret2_arm_cortex-a7_vfpv4.apk
eb5e93d5aac1b851dc49b76ca89c73fa04bb018fd5a6a2e7e25843ae05df9e4c zapret2_arm_cortex-a7_vfpv4.ipk
9c45a7a467af68c8909d405a24f67a9a97ebbdf9ee46303c4c399edbea009ccc zapret2_arm_cortex-a8.apk
80328ae509057f3f45be6ef1f9b1e58cde1d165bf994d3b4daa19bc77a0c821d zapret2_arm_cortex-a8.ipk
f161edf165cbad5414b6c0dad5732dbcc677b0d12d0e78ebed229ba2bdfce7a9 zapret2_arm_cortex-a8_vfpv3.apk
1588dd8bed66b39ef531534eb69d1a5a4b61bb16f38770721134f338504e1108 zapret2_arm_cortex-a8_vfpv3.ipk
30969d62c40e366cc15408b788f409f648eae7a81c7b36c8948512ea9b4fa662 zapret2_arm_cortex-a9.apk
7e97e70d8477e17326e8bed11eaa83b6ad99bdadbf74113ccb35c4e31ba3315b zapret2_arm_cortex-a9.ipk
1610f218c479fd15e0c09927c49f1d66d0e9b0f521df2f3abeb5bf36d7abed4d zapret2_arm_cortex-a9_neon.apk
90e3363c69142e97c3518fb445fd8b49fc0603d421158be7c038cae7b80c1642 zapret2_arm_cortex-a9_neon.ipk
a580686bf328ca3173b48d8dadc3f37d564fcf705fb0772a1442f8c19ae7773c zapret2_arm_cortex-a9_vfpv3-d16.apk
c29a4b1a9cb9d51c95923fe053e9085d1bfd1be577bced979ab858fda295d721 zapret2_arm_cortex-a9_vfpv3-d16.ipk
8102ba7bbe7a3f6879ee2aa03db7c69b77cefdf89e8b13f7cb7e29cee7b1b4c0 zapret2_arm_fa526.apk
3dc26113610b9453997c85be0302ec4e679c184e399247faf4673ef721154787 zapret2_arm_fa526.ipk
2892a92158b14e9226afd89d325b48ca3d1cc217abc4676ad4ba382c8a49dea4 zapret2_arm_mpcore.apk
fe1e6b73f815b6382d8886a2f08d8daea038a48b98d507043983650deca8faf8 zapret2_arm_mpcore.ipk
266c5c7a1ec8438ccb5b8495f24c9eb8246b0e56a847c5612ac51b7a7cadb6b7 zapret2_arm_xscale.apk
434816e040e83eeb5ca478cf08e25fa9b0d6814eb1491df6efbf9072f964d4a1 zapret2_arm_xscale.ipk
20c6297ddb865453aefcd49328c5e49d52a55d0140fe664dbd48bf8d18965165 zapret2_i386_pentium-mmx.apk
44fa69f21c5cc211f445783d534f2e777e8002f7310a2689fb548ef4143602dd zapret2_i386_pentium-mmx.ipk
2265233507d9d3fe1b5d590f47d67416530d7c17238a528c397b572070088f9f zapret2_i386_pentium4.apk
6d1aef519e1461d058a475d11bf4df96acffef2830c6a7d6f5c45b304ca334a7 zapret2_i386_pentium4.ipk
49de127f0d1a2227008a23e36ec2649c8a0175ded1e95186bad81b7cd0afbe2d zapret2_mips64_octeonplus.apk
2d655dd4d2406bb27d1e55d5d72d073d17b05ed3d1675ba80eea6665b5a9fb27 zapret2_mips64_octeonplus.ipk
49491efde322aba1827ee5c202faf268c9a5569fbfbd4b3292f58e99cf15dbb9 zapret2_mipsel_24kc.apk
f8eb3827ffd631e72b1c8e870c28c39d8a27fcb362883b9af413ca5fce621297 zapret2_mipsel_24kc.ipk
c4f8f4088324cc8be003bb2d0467fe40b439ff7725bd5007699de1c1747dc348 zapret2_mipsel_24kc_24kf.apk
cf855cc5b90105051276caccc82b9c1e19d843a2ed33e1eaba5e0127be96382e zapret2_mipsel_24kc_24kf.ipk
737408642728e2ed928284632d040ab0b2d4dab2872915ef5cc2f888523059ee zapret2_mipsel_74kc.apk
637ce491ae85749a154f6b8c21e98a229a42a1aef3144edf43a276df8f989d54 zapret2_mipsel_74kc.ipk
42ae9c18e27dc8058539f4047ca7d194258cf5b4e18e0c704d16c3e62833915c zapret2_mipsel_mips32.apk
0e86222544ab7fd3d4c867fbfcb06486ebfd782e46ee535f4bd880a0a8c6eaa0 zapret2_mipsel_mips32.ipk
7739010f4711fc80d5c13db05e1e69ddaf6bd27e91583f581dc0525ae6ca3ef3 zapret2_mips_24kc.apk
5d96c22ed238f2e6242a877c3f85d72b569d66dedd1aed6498c534f93127dcbb zapret2_mips_24kc.ipk
f6129f59ccfa9239a66fd71b0702b145803c33b8abe44616e4ae0c8853ba10c2 zapret2_mips_4kec.apk
c06e5098fa32bdce92d1f894339c037ebb599dd5afe0577c28c8ffb1eb0f94a4 zapret2_mips_4kec.ipk
45205832b389b1b538dac7927ae2f096e7ab94bbe58a71a95b2b546b8e81cba5 zapret2_mips_mips32.apk
523d5bb2c0e0e6afdfd1148c6c949833c0bf17504c3233c7ed7d9b40e8e5ebdb zapret2_mips_mips32.ipk
9f4d01099e35ebea7c9c39d0b9805184f55914d587ca0d8494bb31e1c849985e zapret2_powerpc_464fp.apk
e6e0abc399c5bf75275d21d2e6b29126bb77db96ee64864a748cfddf470614ac zapret2_powerpc_464fp.ipk
c6ec91ba950609ac69eb5b1df479f59b67f081cb4079367459d1b8dd50ce3722 zapret2_powerpc_8540.apk
a4c02c7030eaaf650f72b718ed1236cbab66650c0c3231337edc6687aaa60f40 zapret2_powerpc_8540.ipk
b5a142d2202118df08e78d5d93d2479adc7c433e65153ea566faec530240883d zapret2_riscv64_riscv64.apk
4a03ed3b56fc984b2a669ad1dc0da3d8f5fbbc22f2b54f43f9d050dae7d970eb zapret2_riscv64_riscv64.ipk
782e6c7bcce41cb400bdf39ac49dd4a8dffe5b14bc27358bb404a62eda94d3bd zapret2_x86_64.apk
1d6376ce1e37e8d79a63b5bd26a6119c93a7ad22935392b6d2a6f2d0fbe58ad5 zapret2_x86_64.ipk
7a504380b4a82341e234fd18c78c74f9e90feb61c7c83ef11702ad9ae30866a3 zapret2_x86_geode.apk
13d884a7a5e0670a458b3746d64b68d9f9de0f9dd8bb0f77c7fb273499a70a63 zapret2_x86_geode.ipk
Z2_SUMS
  )
  [ -n "$sum" ] && [ "$(file_sha256 "$2")" = "$sum" ] ||
    { error "Не совпала контрольная сумма $1"; return 1; }
}

zapret2_is_installed() {
  pkg_is_installed "zapret2" || [ -x /etc/init.d/zapret2 ] || [ -x /opt/zapret2/nfq2/nfqws2 ]
}

_zapret2_owrt_arch() {
  local a=""
  if [ -f /etc/os-release ]; then
    a=$(sed -n 's/^OPENWRT_ARCH=//p' /etc/os-release 2>/dev/null | head -1 | tr -d "\"'\r ")
  fi
  if [ -z "$a" ] && [ -f /etc/openwrt_release ]; then
    a=$(sed -n 's/^DISTRIB_ARCH=//p' /etc/openwrt_release 2>/dev/null | head -1 | tr -d "\"'\r ")
  fi
  [ -z "$a" ] && a="${ARCH_RAW:-}"
  echo "$a"
}

z2_local_apk() {
  local mode="$1" arch="$2" base="$3" ui="$4"
  verify_z2_asset "zapret2_$arch.apk" "$base" || return 1
  set -- "$base"
  if [ -n "$ui" ]; then
    verify_z2_asset luci-app-zapret2.apk "$ui" || return 1
    set -- "$base" "$ui"
  fi
  case "$mode" in
    check) set -- --simulate "$@" ;;
    install) ;;
    *) return 1 ;;
  esac
  apk add --no-network --no-cache --repositories-file /dev/null --allow-untrusted "$@"
}

zapret2_install() {
  check_free_space_kb 6144 || return 1
  local owrt_arch ext tmp_z2 tmp_luci local_only=0
  owrt_arch=$(_zapret2_owrt_arch)
  if [ -z "$owrt_arch" ]; then
    error "Не удалось определить архитектуру OpenWrt (OPENWRT_ARCH)."
    return 1
  fi

  case "$PKG_MGR" in
    apk) ext=apk ;;
    opkg) ext=ipk ;;
    *) error "Нет apk или opkg."; return 1 ;;
  esac

  tmp_z2="${MENU_TMPDIR}/zapret2.${ext}"
  tmp_luci="${MENU_TMPDIR}/luci-app-zapret2.${ext}"

  info "Обновление индекса пакетов (${PKG_MGR})..."
  pkg_update || return 1

  info "Скачивание zapret2_${owrt_arch}.${ext}..."
  if ! download_file "${ZAPRET2_REL_BASE}/zapret2_${owrt_arch}.${ext}" "$tmp_z2"; then
    error "Не удалось скачать zapret2_${owrt_arch}.${ext}"
    return 1
  fi

  info "Скачивание luci-app-zapret2.${ext}..."
  if ! download_file "${ZAPRET2_REL_BASE}/luci-app-zapret2.${ext}" "$tmp_luci"; then
    warn "Не удалось скачать luci-app-zapret2.${ext} (устанавливаем только zapret2)."
    tmp_luci=""
  fi

  verify_z2_asset "zapret2_$owrt_arch.$ext" "$tmp_z2" || return 1
  if [ -n "$tmp_luci" ]; then verify_z2_asset "luci-app-zapret2.$ext" "$tmp_luci" || return 1; fi
  if [ "$PKG_MGR" = apk ]; then
    apk verify "$tmp_z2" && { [ -z "$tmp_luci" ] || apk verify "$tmp_luci"; } || {
      warn "apk не подтвердил подпись. SHA-256 скачанных файлов совпадает с закреплёнными суммами v1.0.9."
      warn "Подпись издателя не подтверждена. Исключение действует только для локальной установки без сети."
      confirm_no "Разрешить разовую установку этих APK без доверенной подписи?" || {
        warn "Установка отменена. Скачивание APK само по себе не устанавливает zapret2."
        return 1
      }
      local_only=1
      # Dependencies of the pinned v1.0.9 release use normal feed trust.
      set -- nftables curl gzip coreutils coreutils-sort coreutils-sleep kmod-nft-nat kmod-nft-offload kmod-nft-queue
      if [ -n "$tmp_luci" ]; then set -- "$@" luci-base; fi
      local dep missing=""
      for dep in "$@"; do
        pkg_is_installed "$dep" || missing="$missing $dep"
      done
      # Only names from the fixed OpenWrt dependency list above.
      if [ -n "$missing" ]; then
        apk add $missing || { error "Не установлены зависимости OpenWrt:$missing"; return 1; }
      fi
      z2_local_apk check "$owrt_arch" "$tmp_z2" "$tmp_luci" || {
        error "Проверка локальной установки не прошла. Старые пакеты сохранены."
        return 1
      }
    }
  else
    opkg_wait || return 1
  fi
  switch_remove nfqws-keenetic-web nfqws2-keenetic nfqws-keenetic || return 1
  local rc=0
  if [ "$local_only" = 1 ]; then
    z2_local_apk install "$owrt_arch" "$tmp_z2" "$tmp_luci" || rc=$?
    [ -z "$tmp_luci" ] || rm -f "$tmp_luci"
    tmp_luci=""
  elif [ "$PKG_MGR" = apk ]; then
    apk add "$tmp_z2" || rc=$?
  else
    opkg_wait && opkg install "$tmp_z2" || rc=$?
  fi
  rm -f "$tmp_z2" 2>/dev/null || true

  if [ "$rc" -ne 0 ]; then
    rm -f "$tmp_luci" 2>/dev/null || true
    error "Ошибка установки zapret2."
    return 1
  fi

  if [ -n "$tmp_luci" ] && [ -f "$tmp_luci" ]; then
    info "Установка luci-app-zapret2..."
    local rc_luci=0
    if [ "$PKG_MGR" = "apk" ]; then
      apk add "$tmp_luci" || rc_luci=$?
    else
      opkg_wait && opkg install "$tmp_luci" || rc_luci=$?
    fi
    rm -f "$tmp_luci" 2>/dev/null || true
    [ "$rc_luci" -ne 0 ] && warn "Не удалось установить luci-app-zapret2 (возможно, отсутствует LuCI) — сам zapret2 установлен."
  fi

  if ! pkg_is_installed zapret2 || [ ! -x /etc/init.d/zapret2 ]; then
    error "После установки $PKG_MGR не найден пакет zapret2 или /etc/init.d/zapret2."
    return 1
  fi
  /etc/init.d/zapret2 enable && zapret2_apply_and_restart || { error "Пакет установлен, но служба не запустилась."; return 1; }
  info "zapret2 установлен!"
}

zapret2_uninstall() {
  confirm_no "Удалить zapret2-openwrt и все его компоненты?" || return 0
  info "Остановка и удаление zapret2..."
  remove_installed luci-app-zapret2 zapret2 || return 1
  rm -f "${MENU_DIR}/z2_yt_orig.opt" "${MENU_DIR}/z2_yt_mode" "${MENU_DIR}/z2_yt_observe" "${MENU_DIR}/z2_yt_watchdog" 2>/dev/null || true
  if confirm_no "Удалить также конфиг /etc/config/zapret2?"; then
    rm -f /etc/config/zapret2 2>/dev/null || true
  fi
  info "zapret2 удалён."
}

zapret2_running() {
  local pid exe
  for pid in $(pidof nfqws2 2>/dev/null); do
    exe=$(readlink "/proc/$pid/exe" 2>/dev/null)
    case "$exe" in /opt/zapret2/*/nfqws2|/opt/zapret2/nfqws2) return 0 ;; esac
  done
  return 1
}

zapret2_health() {
  local rules
  zapret2_running || { error "Процесс nfqws2 из /opt/zapret2 не найден. Проверьте logread -e zapret2."; return 1; }
  if command -v nft >/dev/null 2>&1; then
    rules=$(nft list table inet zapret2 2>/dev/null) || rules=""
    if ! printf '%s\n' "$rules" | grep -qw queue; then
      warn "Процесс запущен. В inet zapret2 не подтверждены правила queue. Проверьте nft list tables."
    fi
    if grep -q '^DISABLE_IPV6=1' /opt/zapret2/config 2>/dev/null; then
      info "IPv6 отключён в конфиге zapret2. Настройки LAN не менялись."
    fi
  fi
}
zapret2_apply_and_restart() {
  if [ -x /opt/zapret2/sync_config.sh ]; then /opt/zapret2/sync_config.sh || return 1; fi
  service_restart /etc/init.d/zapret2 || return 1
  sleep 1
  zapret2_health
}

check_note() {
  case "$1" in
    x) errors=$((errors+1)) ;;
    '!') warnings=$((warnings+1)) ;;
  esac
  printf '[%s] %s\n' "$1" "$2" >> "$report" || errors=$((errors+1))
}

strategy_check() {
  local kind="$1" candidate="$2" mode_check="$3" base="$MENU_TMPDIR/check"
  local report="$base.log" errors=0 warnings=0 init bin flag path expected free iface key val
  [ -s "$candidate" ] || { error "Нет данных для диагностики."; return 1; }
  printf 'OpenWrt | %s | %s | %s\n' "$kind" "$PKG_MGR" "$(date)" > "$report" || return 1
  case "$kind" in
    z2) init=/etc/init.d/zapret2; bin=""
        for path in /opt/zapret2/nfq2/nfqws2 /opt/zapret2/nfq/nfqws2 /opt/zapret2/nfqws2 /opt/zapret2/*/nfqws2; do
          if [ -x "$path" ]; then bin=$path; break; fi
        done ;;
    1|2) init=$(nfqws_init_path "$kind")
         if [ "$kind" = 1 ]; then bin=nfqws; else bin=nfqws2; fi
         bin=$(command -v "$bin" || true)
         sh -n "$candidate" 2>/dev/null || check_note x "Ошибка синтаксиса sh. Проверьте кавычки." ;;
    *) return 1 ;;
  esac
  [ -x "$init" ] && check_note + "$init" || check_note x "Нет службы $init. Проверьте установку."
  check_nfqueue_kmods && check_note + NFQUEUE || check_note '!' "Проверьте модули kmod-nfnetlink-queue и kmod-nft-queue."
  free=$(overlay_free_kb || true)
  case "$free" in
    ''|*[!0-9]*) check_note '!' "Свободное место неизвестно" ;;
    *) check_note + "Overlay, КиБ свободно — $free"
       [ "$free" -ge 512 ] || check_note '!' "Мало места для резервной копии" ;;
  esac
  if flow_offload_enabled && ! flow_offload_fix_applied; then check_note '!' "Flow Offloading включён. Проверьте S → 5."; fi
  sed -e '/^[[:space:]]*#/d' -e 's/[[:space:]]#.*//' -e "s/['\"]//g" "$candidate" > "$base.data" || return 1
  grep -Eq '/opt/etc/nfqws|%[A-Za-z0-9_]+%|--wf-' "$base.data" && check_note x "Остались пути Keenetic или параметры Windows. Нужна адаптация."
  grep -oE -- '--[a-z][a-z0-9-]*' "$base.data" | sort -u > "$base.flags" || return 1
  [ -s "$base.flags" ] || check_note x "Нет параметров движка"
  : > "$base.help" || return 1
  if [ -x "$bin" ]; then
    check_note + "$bin"
    "$bin" --help 2>&1 | grep -oE -- '--[a-z][a-z0-9-]*' | sort -u > "$base.help"
    [ -s "$base.help" ] || check_note '!' "Справка недоступна. Проверка флагов неполная."
  else
    check_note x "Не найден исполняемый файл движка. Проверьте пакет и PATH."
  fi
  while read -r flag; do
    case "$kind/$flag" in
      1/--lua*|1/--blob|1/--import|1/--template|1/--payload|2/--dpi-desync*|z2/--dpi-desync*)
        check_note x "$flag несовместим с движком. Выберите профиль другой версии."; continue ;;
    esac
    if [ -s "$base.help" ] && ! grep -Fxq -- "$flag" "$base.help"; then check_note '!' "$flag отсутствует в --help. Уточните версию."; fi
  done < "$base.flags"
  check_note + "Различных флагов — $(wc -l < "$base.flags")"
  if [ "$kind" != z2 ]; then
    for key in ISP_INTERFACE NFQUEUE_NUM TCP_PORTS UDP_PORTS CONFIG_VERSION; do
      case "$(grep -c "^$key=" "$base.data")" in
        0) check_note '!' "$key отсутствует. Проверьте настройки службы." ;;
        1) : ;;
        *) check_note x "$key указан несколько раз. Оставьте одно значение." ;;
      esac
    done
  fi
  if [ -r /proc/net/netfilter/nfnetlink_queue ]; then
    check_note + "Очереди до применения — $(awk '{printf "%s ",$1}' /proc/net/netfilter/nfnetlink_queue)"
  fi
  if ! grep -Eq '^(TCP|UDP)_PORTS=[0-9]' "$base.data"; then
    check_note '!' "Не заданы порты перехвата TCP/UDP. Проверьте правила firewall."
  fi
  if grep -Eq -- '--(filter-tcp|filter-udp|lua-init|blob|lua-desync|hostlist|ipset)=([[:space:]]|$)' "$base.data"; then
    check_note x "Обнаружен параметр без значения. Проверьте порты, пути и аргументы."
  fi
  while IFS='=' read -r key val; do
    case "$key" in
      TCP_PORTS|UDP_PORTS|IPV6_TCP_PORTS|IPV6_UDP_PORTS)
        [ -n "$val" ] || continue
        if printf '%s\n' "$val" | awk -F, '{for(i=1;i<=NF;i++){
          n=split($i,p,/[:-]/)
          if ($i !~ /^[0-9]+([:-][0-9]+)?$/ || p[1]+0<1 || p[n]+0>65535 || p[1]+0>p[n]+0) exit 1
        }}'; then check_note + "$key=$val"; else check_note x "$key — проверьте диапазоны 1–65535"; fi ;;
      NFQUEUE_NUM)
        if printf '%s\n' "$val" | awk '!/^[0-9]+$/ || $0+0>65535 {exit 1}'; then check_note + "NFQUEUE $val"; else check_note x "Номер очереди вне 0–65535"; fi ;;
      ISP_INTERFACE)
        case "$val" in ''|*[!a-zA-Z0-9_@.:-]*) check_note '!' "Проверьте имя WAN"; continue ;; esac
        for iface in $val; do
          [ -d "/sys/class/net/$iface" ] && check_note + "WAN $iface" || check_note '!' "Интерфейс $iface не найден. Проверьте WAN."
        done ;;
    esac
  done < "$base.data"
  grep -oE '/(etc/nfqws2?|opt/zapret2)/[a-zA-Z0-9_./+-]+\.(bin|lua|txt|list)(\.gz)?' "$base.data" | sort -u > "$base.files" || return 1
  while read -r path; do
    if [ ! -f "$path" ] || [ ! -r "$path" ]; then
      check_note x "Нет доступа к $path. Проверьте синхронизацию."
    elif [ ! -s "$path" ]; then
      case "$path" in
        *.lua|*.bin) check_note x "Пустой файл $path" ;;
        *) check_note '!' "Пустой список $path" ;;
      esac
    elif head -c 256 "$path" | grep -Eiq '<html|<!doctype html'; then
      check_note x "Вместо файла получен HTML — $path"
    else
      case "$path" in
        /etc/nfqws/*.bin|/etc/nfqws2/*.bin)
          expected=$(blob_expected_sha256 "$(basename "$path")" || true)
          if [ -n "$expected" ] && [ "$(file_sha256 "$path")" != "$expected" ]; then
            check_note x "SHA-256 не совпадает — $path"; continue
          fi ;;
      esac
      check_note + "$path"
    fi
  done < "$base.files"
  check_note = "Ошибок — $errors. Предупреждений — $warnings."
  atomic_copy "$report" /tmp/nfqws-diagnosis.txt 600 || warn "Отчёт не сохранён"
  if [ "$mode_check" != 1 ] || [ "$errors" -gt 0 ]; then cat "$report"; fi
  [ "$errors" -eq 0 ] || return 1
  if [ "$mode_check" = 0 ]; then
    confirm_no "Применить конфигурацию и перезапустить службу?" || { info "Отменено"; return 3; }
  fi
  return 0
}

z2_candidate() {
  printf 'TCP_PORTS=%s\nUDP_PORTS=%s\n%s\n' "$2" "$3" "$1" > "$MENU_TMPDIR/z2.check" &&
    strategy_check z2 "$MENU_TMPDIR/z2.check" "$4"
}

checked_z2() {
  local prior="$MENU_TMPDIR/z2.before" pending tcp udp
  tcp=$(uci -q get zapret2.config.NFQWS2_PORTS_TCP || true)
  udp=$(uci -q get zapret2.config.NFQWS2_PORTS_UDP || true)
  z2_candidate "$1" "${4-$tcp}" "${5-$udp}" "$3" || return $?
  pending=$(uci -q changes zapret2) || { error "Не удалось проверить UCI zapret2"; return 1; }
  [ -z "$pending" ] || { error "Есть несохранённые изменения zapret2. Завершите их в LuCI."; return 1; }
  cp /etc/config/zapret2 "$prior" || return 1
  if [ "$3" != 1 ]; then backup_file /etc/config/zapret2 || return 1; fi
  { [ "$#" -lt 5 ] || {
    uci_set_val zapret2.config.NFQWS2_PORTS_TCP "$4" &&
    uci_set_val zapret2.config.NFQWS2_PORTS_UDP "$5"
  }; } &&
    uci_set_val zapret2.config.NFQWS2_PORTS_TCP_KEEPALIVE "$2" &&
    uci_set_val zapret2.config.NFQWS2_OPT "$1" &&
    uci commit zapret2 || {
      uci -q revert zapret2 || error "Проверьте uci changes zapret2"
      error "Не удалось сохранить UCI zapret2."; return 1
    }
  zapret2_apply_and_restart && return 0
  error "Сбой запуска zapret2. Возвращаю конфигурацию."
  atomic_copy "$prior" /etc/config/zapret2 600 && zapret2_apply_and_restart || error "Откат не подтверждён. Проверьте logread."
  return 1
}

check_current() {
  local v file found=0 status=0 init
  for v in 1 2; do
    file=$(nfqws_conf_path "$v")
    init=$(nfqws_init_path "$v")
    [ -f "$file" ] && [ -x "$init" ] || continue
    found=1
    strategy_check "$v" "$file" 2 || status=1
  done
  if [ -f /etc/config/zapret2 ] && zapret2_is_installed; then
    found=1
    z2_candidate "$(uci -q get zapret2.config.NFQWS2_OPT)" "$(uci -q get zapret2.config.NFQWS2_PORTS_TCP)" "$(uci -q get zapret2.config.NFQWS2_PORTS_UDP)" 2 || status=1
  fi
  [ "$found" = 1 ] || { error "Конфигураций нет. Проверьте установку в разделе 1 или 2."; return 1; }
  return "$status"
}

restart_checked() {
  service_restart "$1" || return 1
  sleep 1
  nfqws_service_running "$2"
}

zapret2_apply_balanced_preset() {
  if ! zapret2_is_installed || ! command -v uci >/dev/null 2>&1; then
    error "Сначала установите zapret2 (пункт 1)."
    return 1
  fi
  mkdir -p /opt/zapret2/ipset /opt/zapret2/files/fake
  local lf
  for lf in zapret-hosts-google.txt zapret-hosts-user.txt zapret-hosts-user-exclude.txt zapret-hosts-discord.txt zapret-ip-exclude.txt; do
    [ -f "/opt/zapret2/ipset/${lf}" ] || : > "/opt/zapret2/ipset/${lf}"
  done
  if [ ! -s /opt/zapret2/ipset/zapret-hosts-google.txt ]; then
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/lists/list-google.txt" /opt/zapret2/ipset/zapret-hosts-google.txt 2>/dev/null || true
    [ -s /opt/zapret2/ipset/zapret-hosts-google.txt ] || printf 'googlevideo.com\ngvt1.com\nyoutube.com\nyoutu.be\nytimg.com\nggpht.com\nyoutubei.googleapis.com\nyt3.googleusercontent.com\n' > /opt/zapret2/ipset/zapret-hosts-google.txt
  fi
  if [ ! -s /opt/zapret2/ipset/zapret-hosts-user.txt ]; then
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/lists/list-general.txt" /opt/zapret2/ipset/zapret-hosts-user.txt 2>/dev/null || true
  fi
  if [ ! -s /opt/zapret2/ipset/zapret-hosts-user-exclude.txt ]; then
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/lists/list-exclude.txt" /opt/zapret2/ipset/zapret-hosts-user-exclude.txt 2>/dev/null || true
  fi
  if [ ! -s /opt/zapret2/ipset/zapret-hosts-discord.txt ]; then
    printf 'discord.com\ndiscordapp.com\ndiscord.gg\ndiscord.media\ndiscordapp.net\n' > /opt/zapret2/ipset/zapret-hosts-discord.txt
  fi
  [ -s /opt/zapret2/files/fake/tls_clienthello_custom.bin ] || \
    download_file "${OPENWRT_RAW_BASE}/tls_clienthello_custom.bin" /opt/zapret2/files/fake/tls_clienthello_custom.bin 2>/dev/null || true
  [ -s /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin ] || \
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/tls_clienthello_www_google_com.bin" /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin 2>/dev/null || true
  [ -s /opt/zapret2/files/fake/tls_clienthello_max_ru.bin ] || \
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/tls_clienthello_max_ru.bin" /opt/zapret2/files/fake/tls_clienthello_max_ru.bin 2>/dev/null || true
  [ -s /opt/zapret2/files/fake/quic_initial_www_google_com.bin ] || \
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/quic_initial_www_google_com.bin" /opt/zapret2/files/fake/quic_initial_www_google_com.bin 2>/dev/null || true
  [ -s /opt/zapret2/files/fake/stun.bin ] || \
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/stun.bin" /opt/zapret2/files/fake/stun.bin 2>/dev/null || true
  mkdir -p /opt/zapret2/lua /opt/zapret2/ipset /tmp/nfqws2-yt-observe
  [ -s /opt/zapret2/lua/tls-watchdog.lua ] || { download_file "${OPENWRT_RAW_BASE}/tls-watchdog.lua" /opt/zapret2/lua/tls-watchdog.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/tls-watchdog.lua || true; }
  [ -s /opt/zapret2/lua/yt-cdn-observe.lua ] || { download_file "${OPENWRT_RAW_BASE}/yt-cdn-observe.lua" /opt/zapret2/lua/yt-cdn-observe.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/yt-cdn-observe.lua || true; }
  [ -f /opt/zapret2/ipset/youtube-cdn-ip.list ] || : > /opt/zapret2/ipset/youtube-cdn-ip.list
  chown daemon /opt/zapret2/ipset/youtube-cdn-ip.list /tmp/nfqws2-yt-observe 2>/dev/null || chmod 0666 /opt/zapret2/ipset/youtube-cdn-ip.list 2>/dev/null || true
  chmod 0777 /tmp/nfqws2-yt-observe 2>/dev/null || true

  local b_tls="fake_default_tls" b_disc_tls="fake_default_tls" b_quic="fake_default_quic" b_max="" seq_max="" seq_tls="" b_stun="fake_default_udp" b_disc="fake_default_udp" blobs=""
  local wd_ms obs_hook=""
  wd_ms=$(cat "${MENU_DIR}/z2_yt_watchdog_ms" 2>/dev/null || echo 750)
  case "$wd_ms" in ''|*[!0-9]*) wd_ms=750 ;; esac
  if [ -s /opt/zapret2/lua/yt-cdn-observe.lua ]; then
    blobs="${blobs}--writable=/tmp/nfqws2-yt-observe
--lua-init=yt_cdn_observe_mode='log_add'
--lua-init=yt_cdn_list_path='/opt/zapret2/ipset/youtube-cdn-ip.list'
--lua-init=@/opt/zapret2/lua/yt-cdn-observe.lua
"
    obs_hook="--payload=all --in-range=a --lua-desync=yt_cdn_observe "
  fi
  if [ -s /opt/zapret2/lua/tls-watchdog.lua ]; then
    blobs="${blobs}--lua-init=@/opt/zapret2/lua/tls-watchdog.lua
"
  fi
  if [ -s /opt/zapret2/files/fake/tls_clienthello_custom.bin ]; then
    b_tls="yt_google"
    blobs="${blobs}--blob=yt_google:@/opt/zapret2/files/fake/tls_clienthello_custom.bin
"
  elif [ -s /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin ]; then
    b_tls="yt_google"
    blobs="${blobs}--blob=yt_google:@/opt/zapret2/files/fake/tls_clienthello_www_google_com.bin
"
  fi
  if [ -s /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin ]; then
    b_disc_tls="tls_google"
    seq_tls="seqovl=681:seqovl_pattern=tls_google"
    blobs="${blobs}--blob=tls_google:@/opt/zapret2/files/fake/tls_clienthello_www_google_com.bin
"
  else
    seq_tls="seqovl=1"
  fi
  if [ -s /opt/zapret2/files/fake/quic_initial_www_google_com.bin ]; then
    b_quic="quic_google"
    blobs="${blobs}--blob=quic_google:@/opt/zapret2/files/fake/quic_initial_www_google_com.bin
"
  fi
  if [ -s /opt/zapret2/files/fake/tls_clienthello_max_ru.bin ]; then
    b_max="tls_max"
    seq_max="seqovl=664:seqovl_pattern=tls_max"
    blobs="${blobs}--blob=tls_max:@/opt/zapret2/files/fake/tls_clienthello_max_ru.bin
"
  else
    b_max="$b_tls"
    seq_max="seqovl=1"
  fi
  if [ -s /opt/zapret2/files/fake/stun.bin ]; then
    b_stun="stun_fake"
    b_disc="discord_udp"
    blobs="${blobs}--blob=stun_fake:@/opt/zapret2/files/fake/stun.bin
--blob=discord_udp:@/opt/zapret2/files/fake/stun.bin
"
  fi

  local opt wd_hook="" stun_fake_line=""
  [ "$b_stun" != "fake_default_udp" ] && stun_fake_line="--lua-desync=fake:blob=${b_stun}:repeats=8:tcp_ts=-600000:tcp_ts_up "
  [ -s /opt/zapret2/lua/tls-watchdog.lua ] && wd_hook="--payload=all --in-range=-s5556 --out-range=-s16384 --lua-desync=tls_watchdog:timeout=${wd_ms} --in-range=x --out-range=a "
  opt="${blobs}--filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt ${obs_hook}${wd_hook}--payload=tls_client_hello --lua-desync=fake:blob=${b_tls}:tls_mod=rnd,dupsid,sni=www.google.com:badsum:repeats=2 --lua-desync=multidisorder:pos=midsld
--new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello ${stun_fake_line}--lua-desync=fake:blob=${b_max}:repeats=8:tcp_ts=-600000:tcp_ts_up --lua-desync=multisplit:pos=1:${seq_max}
--new --filter-udp=443 --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --lua-desync=drop
--new --filter-tcp=80,443 --filter-l7=http,tls <HOSTLIST> --payload=tls_client_hello ${stun_fake_line}--lua-desync=fake:blob=${b_max}:repeats=8:tcp_ts=-600000:tcp_ts_up --lua-desync=multisplit:pos=1:${seq_max} --payload=http_req --lua-desync=fake:blob=${b_max}:repeats=8:tcp_ts=-600000:tcp_ts_up --lua-desync=multisplit:pos=1:${seq_max}
--new --filter-udp=443 --filter-l7=quic <HOSTLIST_NOAUTO> --payload=quic_initial --lua-desync=fake:blob=${b_quic}:repeats=11
--new --filter-tcp=2053,2083,2087,2096,8443 --filter-l7=tls <HOSTLIST> --payload=tls_client_hello --lua-desync=fake:blob=${b_disc_tls}:repeats=8:tcp_ts=-600000:tcp_ts_up --lua-desync=multisplit:pos=1:${seq_tls}
--new --filter-udp=19294-19344,50000-50100 --filter-l7=discord,stun --payload=discord_ip_discovery,stun --lua-desync=fake:blob=${b_disc}:repeats=6"

  checked_z2 "$opt" 443 0 "80,443,1984,2053,2083,2087,2096,5222,8443" "443,590-600,1400,3478-3481,5349,19294-19344,49152-65535" || return $?
  rm -f "${MENU_DIR}/z2_yt_orig.opt" "${MENU_DIR}/z2_yt_mode" "${MENU_DIR}/z2_yt_observe" "${MENU_DIR}/z2_yt_watchdog" 2>/dev/null || true
  if [ -n "$obs_hook" ]; then
    mkdir -p "$MENU_DIR"
    : > "${MENU_DIR}/z2_yt_observe"
  fi
  if [ -n "$wd_hook" ]; then
    mkdir -p "$MENU_DIR"
    : > "${MENU_DIR}/z2_yt_watchdog"
  fi

  if flow_offload_enabled && ! flow_offload_fix_applied; then
    if [ "${CLI_MODE:-0}" -eq 0 ] && confirm_yes "Включён Flow Offloading — применить FIX в firewall4 автоматически (нужно для корректной работы zapret2 / 4K)?"; then
      toggle_flow_offload_fix
    else
      warn "В /etc/config/firewall включён Flow Offloading — примените FIX в [S → 5], иначе пакеты пойдут мимо zapret2!"
    fi
  fi
  info "Сбалансированный конфиг zapret2 применён (yt_cdn_observe + tls_watchdog ${wd_ms}мс + yt_google badsum/multidisorder + KEEPALIVE=443 + tls_max + YouTube QUIC drop + Discord)."
}

menu_zapret2() {
  local st v
  while :; do
    echo
    printf '%s\n' "${BOLD}── zapret2 + LuCI (Dushnilin/zapret2-openwrt) ──${NC}"
    if zapret2_is_installed; then
      v=$(pkg_version "zapret2")
      zapret2_running && st="${GREEN}запущен${NC}" || st="${DIM}остановлен${NC}"
      printf "  Статус: %s (%s) — %s\n" "${GREEN}установлен${NC}" "${v:-?}" "$st"
    else
      printf "  Статус: %s\n" "${DIM}не установлен${NC}"
    fi
    echo
    echo "  1) Установить / переустановить zapret2 + LuCI"
    echo "  2) Запустить / перезапустить zapret2"
    echo "  3) Остановить zapret2"
    echo "  4) Скачать blobs, lua и lists из Flowseal/zapret-discord-youtube"
    echo "  5) Выбрать и адаптировать стратегию Flowseal (.bat → OpenWrt)"
    echo "  6) Удалить zapret2 + LuCI"
    echo "  7) Редактор списков (найти / добавить / удалить IP или домен)"
    echo "  8) DNS over HTTPS (https-dns-proxy)"
    echo "  9) Fix YouTube (GGC / QUIC / Circular / WSSize / Без fake)"
    echo " 10) Готовый сбалансированный конфиг (YouTube + Discord + сайты) [Рекомендуется]"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1) zapret2_install; pause ;;
      2) zapret2_apply_and_restart && info "zapret2 перезапущен"; pause ;;
      3) [ -x /etc/init.d/zapret2 ] && /etc/init.d/zapret2 stop && info "zapret2 остановлен" || error "Служба zapret2 не найдена"; pause ;;
      4) zapret2_sync_flowseal_assets; pause ;;
      5) zapret2_select_flowseal_strategy; pause ;;
      6) zapret2_uninstall; pause ;;
      7) zapret2_edit_lists ;;
      8) menu_doh_proxy ;;
      9) menu_youtube_ggc_fix ;;
      10) zapret2_apply_balanced_preset; pause ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 1.5.1. Импорт blobs, lua, lists и .bat стратегий из Flowseal для zapret2
# ---------------------------------------------------------------------------
FLOWSEAL_RAW="https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main"
FLOWSEAL_API="https://api.github.com/repos/Flowseal/zapret-discord-youtube/contents"

_z2_url_encode_name() {
  printf '%s' "$1" | sed 's/ /%20/g; s/(/%28/g; s/)/%29/g'
}

zapret2_sync_flowseal_assets() {
  zapret2_is_installed || { error "Сначала установите zapret2 (пункт 1)."; return 1; }
  check_free_space_kb 4096 || return 1

  local fake_dir="/opt/zapret2/files/fake"
  local list_dir="/opt/zapret2/ipset"
  local lua_dir="/opt/zapret2/lua"
  local f
  mkdir -p "$fake_dir" "$list_dir" "$lua_dir"

  info "Загрузка списков Flowseal → ${list_dir} (формат LuCI zapret2)..."
  local pair src dst
  for pair in \
    "list-google.txt:zapret-hosts-google.txt" \
    "list-general.txt:zapret-hosts-user.txt" \
    "list-exclude.txt:zapret-hosts-user-exclude.txt" \
    "ipset-exclude.txt:zapret-ip-exclude.txt"
  do
    src="${pair%%:*}"
    dst="${pair#*:}"
    [ -f "${list_dir}/${dst}" ] && backup_file "${list_dir}/${dst}"
    download_file "${FLOWSEAL_RAW}/lists/${src}" "${list_dir}/${dst}" && info "  ${src} → ${dst}" || warn "  пропуск ${src}"
  done
  [ -f "${list_dir}/cust4.txt" ] && backup_file "${list_dir}/cust4.txt"
  download_file "${FLOWSEAL_RAW}/.service/ipset-service.txt" "${list_dir}/cust4.txt" && info "  .service/ipset-service.txt → cust4.txt (Custom file #4)" || warn "  пропуск ipset-service.txt"
  for dst in cust1.txt cust2.txt zapret-ip-user.txt zapret-ip-user-exclude.txt; do
    [ -f "${list_dir}/${dst}" ] || : > "${list_dir}/${dst}"
  done

  info "Загрузка Lua Flowseal → ${lua_dir}..."
  local lua_list="" f enc_f
  lua_list=$(fetch_url "${FLOWSEAL_API}/lua?ref=main" | grep -oE '"name"[[:space:]]*:[[:space:]]*"[^"]+\.lua"' | sed 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' | sort -u)
  [ -z "$lua_list" ] && lua_list=$(printf '%s\n' blobs.lua zapret-lib.lua zapret-antidpi.lua)
  printf '%s\n' "$lua_list" | while IFS= read -r f; do
    [ -z "$f" ] && continue
    case "$f" in quic-upgrade.lua|wssize-compensate.lua|wssize-retry.lua|tls-watchdog.lua|yt-cdn-observe.lua) continue ;; esac
    enc_f=$(_z2_url_encode_name "$f")
    download_file "${FLOWSEAL_RAW}/lua/${enc_f}" "${lua_dir}/${f}" && info "  lua/${f}" || warn "  пропуск lua/${f}"
  done
  local f2_lua
  for f2_lua in quic-upgrade.lua wssize-compensate.lua wssize-retry.lua; do
    if [ ! -s "${lua_dir}/${f2_lua}" ] || [ "$f2_lua" = quic-upgrade.lua ]; then
      backup_file "${lua_dir}/${f2_lua}" || return 1
      download_file "${OPENWRT_RAW_BASE}/${f2_lua}" "${lua_dir}/${f2_lua}" && chmod 0644 "${lua_dir}/${f2_lua}" && info "  lua/${f2_lua} (Flowseal 2.0)" || true
    fi
  done

  info "Загрузка blobs (bin/*.bin) Flowseal → ${fake_dir}..."
  local bin_list=""
  bin_list=$(fetch_url "${FLOWSEAL_API}/bin?ref=main" | grep -oE '"name"[[:space:]]*:[[:space:]]*"[^"]+\.bin"' | sed 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' | sort -u)
  if [ -z "$bin_list" ]; then
    # Запасной список основных бинарников Flowseal
    bin_list=$(printf '%s\n' ACTIVE_DISCORD_UDP.bin ACTIVE_GAME_UDP.bin quic_initial_www_google_com.bin quic_initial_www_google_com_2.bin quic_initial_www_google_com_3.bin quic_initial_4pda_to.bin quic_initial_5ka_ru.bin quic_initial_lemana_pro.bin quic_initial_rutube_ru.bin quic_initial_steam_chat_com.bin quic_initial_steamcommunity_com.bin quic_initial_steamstatic_com.bin quic_initial_tencent_com.bin stun.bin stun2.bin tls_clienthello_4pda_to.bin tls_clienthello_5ka_ru.bin tls_clienthello_awswaf_com.bin tls_clienthello_max_ru.bin tls_clienthello_sochi_park.bin tls_clienthello_steam_chat_com.bin tls_clienthello_steamstatic_com.bin tls_clienthello_teamspeak_com.bin tls_clienthello_www_google_com.bin tls_clienthello_www_google_com_2.bin tls_clienthello_www_google_com_3.bin tls_clienthello_www_sferum_ru.bin)
  fi
  printf '%s\n' "$bin_list" | while IFS= read -r f; do
    [ -z "$f" ] && continue
    enc_f=$(_z2_url_encode_name "$f")
    download_file "${FLOWSEAL_RAW}/bin/${enc_f}" "${fake_dir}/${f}" && info "  bin/${f}" || warn "  пропуск bin/${f}"
  done
  info "Ресурсы Flowseal синхронизированы."
}

_zapret2_fetch_bat_list() {
  local out_file="$1"
  fetch_url "${FLOWSEAL_API}?ref=main" | \
    grep -oE '"name"[[:space:]]*:[[:space:]]*"general[^"]*\.bat"' | \
    sed 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' | sort > "$out_file"

  if [ ! -s "$out_file" ]; then
    cat > "$out_file" <<'EOF'
general.bat
general (ALT).bat
general (ALT2).bat
general (ALT3).bat
general (ALT4).bat
general (ALT5).bat
general (ALT6).bat
general (ALT7).bat
general (ALT8).bat
general (ALT9).bat
general (ALT10).bat
general (ALT11).bat
general (ALT12).bat
general (ALT13).bat
general (ALT14).bat
general (EXP).bat
general (FAKE TLS AUTO).bat
general (FAKE TLS AUTO ALT).bat
general (FAKE TLS AUTO ALT2).bat
general (FAKE TLS AUTO ALT3).bat
general (FAKE TLS AUTO ALT4).bat
general (SIMPLE FAKE).bat
general (SIMPLE FAKE ALT).bat
general (SIMPLE FAKE ALT2).bat
EOF
  fi
}

flowseal_options() {
  local tmp_bat="$1" gf_on="$2" raw_opt="$3"
  awk -v gf="$gf_on" '
    BEGIN { started = 0; skip_gf = 0; pending_new = "" }
    /winws2\.exe/ {
      started = 1
      sub(/^.*winws2\.exe[[:space:]]*/, "")
      gsub(/--wf-tcp-out=[^[:space:]]+/, "")
      gsub(/--wf-udp-out=[^[:space:]]+/, "")
      gsub(/%YoutubeWSOptions%/, "")
      gsub(/%YoutubeWSProfile%/, "")
    }
    !started { next }
    tolower($0) ~ /^[[:space:]]*(::|rem |echo |pause|exit|set |chcp )/ { next }
    {
      if (gf == 0 && $0 ~ /--name="GameFilter/) { pending_new = ""; skip_gf = 1; next }
      if (skip_gf == 1) {
        if ($0 ~ /^[[:space:]]*--new([[:space:]]|\^|$)/) { skip_gf = 0; pending_new = "--new" }
        next
      }
      gsub(/\^[[:space:]]*$/, "")
      gsub(/%YoutubeWSProfile%/, "")
      gsub(/%YoutubeWSOptions%/, "")
      if (gf == 1) {
        gsub(/%GameFilterTCP%/, "1024-2052,2054-2082,2084-2086,2088-2095,2097-8442,8444-65535")
        gsub(/%GameFilterUDP%/, "1024-19293,19345-49999,50101-65535")
      } else {
        gsub(/%GameFilterTCP%/, "")
        gsub(/%GameFilterUDP%/, "")
      }
      if ($0 ~ /--lua-init=@"%LUA%blobs\.lua"/) next
      if ($0 ~ /--lua-init=@"%LUA%zapret-lib\.lua"/) next
      if ($0 ~ /--lua-init=@"%LUA%zapret-antidpi\.lua"/) next
      gsub(/%BIN%/, "/opt/zapret2/files/fake/")
      gsub(/%LISTS%list-google\.txt/, "/opt/zapret2/ipset/zapret-hosts-google.txt")
      gsub(/%LISTS%list-general\.txt/, "/opt/zapret2/ipset/zapret-hosts-user.txt")
      gsub(/%LISTS%list-exclude\.txt/, "/opt/zapret2/ipset/zapret-hosts-user-exclude.txt")
      gsub(/%LISTS%ipset-exclude\.txt/, "/opt/zapret2/ipset/zapret-ip-exclude.txt")
      gsub(/--ipset="?%LISTS%ipset-all\.txt"?/, "--ipset=/opt/zapret2/ipset/cust4.txt --ipset=/opt/zapret2/ipset/zapret-ip-user.txt")
      gsub(/%LISTS%ipset-all\.txt/, "/opt/zapret2/ipset/cust4.txt")
      gsub(/%LISTS%list-general-user\.txt/, "/opt/zapret2/ipset/cust1.txt")
      gsub(/%LISTS%list-exclude-user\.txt/, "/opt/zapret2/ipset/cust2.txt")
      gsub(/%LISTS%ipset-exclude-user\.txt/, "/opt/zapret2/ipset/zapret-ip-user-exclude.txt")
      gsub(/%LISTS%/, "/opt/zapret2/ipset/")
      gsub(/%LUA%/, "/opt/zapret2/lua/")
      while (match($0, /--name="[^"]*"/)) {
        s = substr($0, RSTART, RLENGTH)
        gsub(/"/, "", s)
        gsub(/ /, "_", s)
        $0 = substr($0, 1, RSTART-1) s substr($0, RSTART+RLENGTH)
      }
      gsub(/"/, "")
      gsub(/^[[:space:]]+|[[:space:]]+$/, "")
      if ($0 == "--new") {
        if (pending_new != "") printf "%s ", pending_new
        pending_new = "--new"
        next
      }
      if ($0 != "") {
        if (pending_new != "") { printf "%s ", pending_new; pending_new = "" }
        printf "%s ", $0
      }
    }
  ' "$tmp_bat" > "$raw_opt"

  local body_opt
  body_opt=$(tr -d '\n' < "$raw_opt" | sed 's/  */ /g; s/^ //; s/ $//')
  [ -n "$body_opt" ] || return 1
  case "$body_opt" in *--wf-*|*winws*.exe*|*%[A-Za-z]*%*|*/opt/etc/*|*--fastpath-workaround*) return 1 ;; esac
  printf '%s\n' "$body_opt"
}

# Применение скачанного Flowseal .bat к UCI zapret2
# _zapret2_apply_flowseal_bat <tmp_bat> <tmp_blobs> <gf_on:0|1> [quiet:0|1]
_zapret2_apply_flowseal_bat() {
  local tmp_bat="$1" tmp_blobs="$2" gf_on="${3:-0}" quiet="${4:-0}"
  local gf_tcp="" gf_udp=""
  if [ "$gf_on" -eq 1 ]; then
    gf_tcp="1024-65535"
    gf_udp="1024-65535"
  fi

  local tcp_ports udp_ports
  tcp_ports=$(sed -n 's/.*--wf-tcp-out=\([^ ]*\).*/\1/p' "$tmp_bat" | head -1 | tr -d '\r' | \
    sed -e "s|%GameFilterTCP%|${gf_tcp}|g" -e 's/["^]//g' -e 's/,,*/,/g' -e 's/^,//; s/,$//')
  udp_ports=$(sed -n 's/.*--wf-udp-out=\([^ ]*\).*/\1/p' "$tmp_bat" | head -1 | tr -d '\r' | \
    sed -e "s|%GameFilterUDP%|${gf_udp}|g" -e 's/["^]//g' -e 's/,,*/,/g' -e 's/^,//; s/,$//')
  [ -z "$tcp_ports" ] && tcp_ports="80,443,2053,2083,2087,2096,8443"
  [ -z "$udp_ports" ] && udp_ports="443,19294-19344,50000-50100"

  local body_opt raw_opt="$MENU_TMPDIR/flowseal_opt.txt"
  if ! body_opt=$(flowseal_options "$tmp_bat" "$gf_on" "$raw_opt"); then
    rm -f "$raw_opt" 2>/dev/null || true
    error "Неподдерживаемые параметры Flowseal для OpenWrt."
    return 1
  fi
  rm -f "$raw_opt" 2>/dev/null || true
  local blob_args="" bname bfile fake_dir="/opt/zapret2/files/fake" list_dir="/opt/zapret2/ipset"
  mkdir -p "$fake_dir" "$list_dir"
  local used_blobs
  used_blobs=$(printf '%s' "$body_opt" | grep -oE '(blob|seqovl_pattern)=[a-zA-Z0-9_-]+' | cut -d= -f2 | sort -u)
  for bname in $used_blobs; do
    case "$bname" in 0x*) continue ;; esac
    bfile=$(awk -F'"' -v k="$bname" '$0 ~ "^[[:space:]]*" k "[[:space:]]*=" {print $2; exit}' "$tmp_blobs" 2>/dev/null)
    bfile=$(_safe_filename "$bfile") || continue
    if [ -n "$bfile" ]; then
      if [ ! -s "${fake_dir}/${bfile}" ]; then
        [ "$quiet" -eq 0 ] && info "Загрузка blob: ${bfile}"
        download_file "${FLOWSEAL_RAW}/bin/${bfile}" "${fake_dir}/${bfile}" 2>/dev/null || {
          [ "$quiet" -eq 0 ] && warn "Не удалось скачать ${bfile}"
        }
      fi
      [ -s "${fake_dir}/${bfile}" ] && blob_args="${blob_args} --blob=${bname}:@${fake_dir}/${bfile}"
    fi
  done

  local used_lists lpath lname src_flowseal
  used_lists=$(printf '%s' "$body_opt" | grep -oE '/opt/zapret2/ipset/[^[:space:]]+\.txt' | sort -u)
  for lpath in $used_lists; do
    case "$lpath" in
      /opt/zapret2/ipset/*/*|*..*) continue ;;
      /opt/zapret2/ipset/*.txt) ;;
      *) continue ;;
    esac
    lname=$(basename "$lpath")
    lname=$(_safe_filename "$lname") || continue
    if [ ! -s "$lpath" ]; then
      case "$lname" in
        zapret-hosts-google.txt)       src_flowseal="list-google.txt" ;;
        zapret-hosts-user.txt)         src_flowseal="list-general.txt" ;;
        zapret-hosts-user-exclude.txt) src_flowseal="list-exclude.txt" ;;
        zapret-ip-exclude.txt)         src_flowseal="ipset-exclude.txt" ;;
        cust4.txt)                     src_flowseal="ipset-all.txt" ;;
        cust1.txt|cust2.txt|zapret-ip-user.txt|zapret-ip-user-exclude.txt|*-user.txt)
          : > "$lpath"; continue ;;
        *) src_flowseal="$lname" ;;
      esac
      [ "$quiet" -eq 0 ] && info "Загрузка списка: ${src_flowseal} → ${lname}"
      download_file "${FLOWSEAL_RAW}/lists/${src_flowseal}" "$lpath" 2>/dev/null || {
        [ "$quiet" -eq 0 ] && warn "Не удалось скачать ${src_flowseal}"
        [ -f "$lpath" ] || : > "$lpath"
      }
    fi
  done

  if [ "$gf_on" -eq 1 ]; then
    local c4_lines=0
    [ -f "${list_dir}/cust4.txt" ] && c4_lines=$(wc -l < "${list_dir}/cust4.txt" 2>/dev/null || echo 0)
    if [ "$quiet" -eq 0 ] || [ "$c4_lines" -lt 100 ]; then
      [ "$quiet" -eq 0 ] && info "Game Filter включён: загрузка полного ipset-service.txt → cust4.txt (Custom file #4)..."
      [ "$quiet" -eq 0 ] && backup_file "${list_dir}/cust4.txt"
      download_file "${FLOWSEAL_RAW}/.service/ipset-service.txt" "${list_dir}/cust4.txt" 2>/dev/null || {
        [ "$quiet" -eq 0 ] && warn "Не удалось скачать ipset-service.txt"
      }
    fi
  fi

  local final_opt="${blob_args# } ${body_opt}"
  final_opt=$(printf '%s' "$final_opt" | sed 's/^ //; s/ $//')
  case "$final_opt" in
    *quic_upgrade*)
      mkdir -p /opt/zapret2/lua
      [ -s /opt/zapret2/lua/quic-upgrade.lua ] || { download_file "${OPENWRT_RAW_BASE}/quic-upgrade.lua" /opt/zapret2/lua/quic-upgrade.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/quic-upgrade.lua || true; }
      if [ ! -s /opt/zapret2/lua/quic-upgrade.lua ]; then
        [ "$quiet" -eq 0 ] && error "Не удалось скачать quic-upgrade.lua (нужен для стратегии)"
        return 1
      fi
      case "$final_opt" in
        *quic-upgrade.lua*) ;;
        *) final_opt="--lua-init=@/opt/zapret2/lua/quic-upgrade.lua ${final_opt}" ;;
      esac
      ;;
  esac
  case "$final_opt" in
    *wssize_compensate*|*wssize_first_retry*)
      mkdir -p /opt/zapret2/lua
      [ -s /opt/zapret2/lua/wssize-compensate.lua ] || { download_file "${OPENWRT_RAW_BASE}/wssize-compensate.lua" /opt/zapret2/lua/wssize-compensate.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/wssize-compensate.lua || true; }
      [ -s /opt/zapret2/lua/wssize-retry.lua ] || { download_file "${OPENWRT_RAW_BASE}/wssize-retry.lua" /opt/zapret2/lua/wssize-retry.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/wssize-retry.lua || true; }
      case "$final_opt" in
        *wssize_compensate*)
          if [ ! -s /opt/zapret2/lua/wssize-compensate.lua ]; then
            [ "$quiet" -eq 0 ] && error "Не удалось скачать wssize-compensate.lua"
            return 1
          fi
          case "$final_opt" in
            *wssize-compensate.lua*) ;;
            *) final_opt="--lua-init=@/opt/zapret2/lua/wssize-compensate.lua ${final_opt}" ;;
          esac
          ;;
      esac
      case "$final_opt" in
        *wssize_first_retry*)
          if [ ! -s /opt/zapret2/lua/wssize-retry.lua ]; then
            [ "$quiet" -eq 0 ] && error "Не удалось скачать wssize-retry.lua"
            return 1
          fi
          case "$final_opt" in
            *wssize-retry.lua*) ;;
            *) final_opt="--lua-init=@/opt/zapret2/lua/wssize-retry.lua ${final_opt}" ;;
          esac
          case "$final_opt" in
            *--ipcache-hostname*) ;;
            *) final_opt="--ipcache-hostname ${final_opt}" ;;
          esac
          ;;
      esac
      ;;
  esac

  local keepalive=0
  case "$final_opt" in *wssize_compensate*|*wssize_fixer*) keepalive=443 ;; esac
  checked_z2 "$final_opt" "$keepalive" "$quiet" "$tcp_ports" "$udp_ports" || return $?
  if [ "$quiet" -eq 0 ]; then
    rm -f "${MENU_DIR}/z2_yt_orig.opt" "${MENU_DIR}/z2_yt_mode" "${MENU_DIR}/z2_yt_observe" "${MENU_DIR}/z2_yt_watchdog"
  fi
  return 0
}

zapret2_select_flowseal_strategy() {
  zapret2_is_installed || { error "Сначала установите zapret2 (пункт 1)."; return 1; }
  command -v uci >/dev/null 2>&1 || { error "Команда uci не найдена."; return 1; }

  info "Получение списка стратегий Flowseal/zapret-discord-youtube..."
  local bat_list_file="${MENU_TMPDIR}/flowseal_bats.txt"
  _zapret2_fetch_bat_list "$bat_list_file"

  echo
  printf '%s\n' "${BOLD}── Стратегии Flowseal (Windows → OpenWrt zapret2) ──${NC}"
  local i=0 line map_file="${MENU_TMPDIR}/flowseal_map.txt"
  : > "$map_file"
  while IFS= read -r line || [ -n "$line" ]; do
    [ -z "$line" ] && continue
    i=$((i + 1))
    printf '%d|%s\n' "$i" "$line" >> "$map_file"
    printf "  %2d) %s\n" "$i" "$line"
  done < "$bat_list_file"
  echo "   0) ${LBL_BACK}"
  read_menu "${LBL_PROMPT}" || return 0
  [ "${CHOICE:-0}" = "0" ] || [ "${CHOICE:-0}" = "00" ] && return 0

  local picked enc_name tmp_bat="${MENU_TMPDIR}/flowseal.bat"
  picked=$(awk -F'|' -v n="$CHOICE" '$1 == n {print $2; exit}' "$map_file")
  [ -z "$picked" ] && { warn "Неверный выбор."; return 1; }

  enc_name=$(_z2_url_encode_name "$picked")
  info "Скачивание ${picked}..."
  if ! download_file "${FLOWSEAL_RAW}/${enc_name}" "$tmp_bat"; then
    error "Не удалось скачать ${picked}."
    return 1
  fi
  tr -d '\r' < "$tmp_bat" > "${tmp_bat}.lf" && mv -f "${tmp_bat}.lf" "$tmp_bat"

  local gf_on=0
  confirm_no "Включить Game Filter (порты 1024-65535)?" && gf_on=1

  local tmp_blobs="${MENU_TMPDIR}/flowseal_blobs.lua"
  download_file "${FLOWSEAL_RAW}/lua/blobs.lua" "$tmp_blobs" 2>/dev/null || : > "$tmp_blobs"

  _zapret2_apply_flowseal_bat "$tmp_bat" "$tmp_blobs" "$gf_on" 0
  local rc=$?
  if [ "$rc" -eq 0 ]; then
    info "Стратегия ${picked} адаптирована и применена в zapret2!"
  elif [ "$rc" -eq 3 ]; then
    return 0
  else
    error "Стратегия $picked не применена. См. сообщения выше."
    return 1
  fi
}

zapret2_edit_lists() {
  local ldir="/opt/zapret2/ipset" target="" tname="" q matches cnt rc
  while :; do
    echo
    printf '%s\n' "${BOLD}── Редактор списков zapret2 (${ldir}) ──${NC}"
    echo "  1) Домены (zapret-hosts-user.txt)"
    echo "  2) Исключения доменов (zapret-hosts-user-exclude.txt)"
    echo "  3) Ручные IP (zapret-ip-user.txt)"
    echo "  4) Исключения IP (zapret-ip-exclude.txt)"
    echo "  5) Общий IPSet Flowseal (cust4.txt)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1) tname="zapret-hosts-user.txt" ;;
      2) tname="zapret-hosts-user-exclude.txt" ;;
      3) tname="zapret-ip-user.txt" ;;
      4) tname="zapret-ip-exclude.txt" ;;
      5) tname="cust4.txt" ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; continue ;;
    esac
    target="${ldir}/${tname}"
    [ -f "$target" ] || : > "$target"

    while :; do
      cnt=$(wc -l < "$target" 2>/dev/null | tr -d ' ')
      echo
      printf '%s\n' "${BOLD}── ${tname} (строк: ${cnt:-0}) ──${NC}"
      echo "  1) Найти запись"
      echo "  2) Добавить домен / IP"
      echo "  3) Удалить домен / IP"
      echo "  4) Показать содержимое файла"
      echo "  5) Открыть в редакторе nano"
      echo "  0) Назад к выбору файла"
      read_menu "${LBL_PROMPT}" || break
      case "$CHOICE" in
        1)
          read_menu "Поиск (подстрока): " || continue
          [ -z "$CHOICE" ] && continue
          grep -nF -- "$CHOICE" "$target" 2>/dev/null | head -n 30 || warn "Ничего не найдено."
          pause
          ;;
        2)
          read_menu "Введите домен или IP/подсеть: " || continue
          q=$(printf '%s' "$CHOICE" | tr -d ' \t\r')
          [ -z "$q" ] && continue
          if grep -Fxq -- "$q" "$target" 2>/dev/null; then
            warn "Запись '${q}' уже есть в ${tname}."
          else
            printf '%s\n' "$q" >> "$target"
            info "Добавлено: ${q} → ${tname}"
            [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
          fi
          pause
          ;;
        3)
          read_menu "Удалить (точное значение или подстрока): " || continue
          q=$(printf '%s' "$CHOICE" | tr -d ' \t\r')
          [ -z "$q" ] && continue
          matches=$(grep -F -- "$q" "$target" 2>/dev/null | head -n 20)
          if [ -z "$matches" ]; then
            warn "Совпадений не найдено."
          else
            echo "Найденные строки:"
            printf '%s\n' "$matches" | sed 's/^/  /'
            if confirm_no "Удалить все строки, содержащие '${q}'?"; then
              backup_file "$target"
              grep -Fv -- "$q" "$target" > "${MENU_TMPDIR}/list_edit.tmp"
              rc=$?
              if [ "$rc" -le 1 ]; then
                mv -f "${MENU_TMPDIR}/list_edit.tmp" "$target"
                info "Удалено. Перезапуск zapret2..."
                [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
              else
                rm -f "${MENU_TMPDIR}/list_edit.tmp" 2>/dev/null || true
                error "Ошибка обновления файла ${tname}."
              fi
            fi
          fi
          pause
          ;;
        4)
          if [ "${cnt:-0}" -le 200 ]; then
            awk '{printf "%4d: %s\n", NR, $0}' "$target" 2>/dev/null
            pause
          elif command -v less >/dev/null 2>&1; then
            info "Просмотр в less (листать: стрелки/Пробел, выход: q)..."
            sleep 1
            if [ -c /dev/tty ]; then
              less "$target" </dev/tty
            else
              less "$target"
            fi
          elif command -v more >/dev/null 2>&1; then
            if [ -c /dev/tty ]; then
              more "$target" </dev/tty
            else
              more "$target"
            fi
          else
            awk '{printf "%4d: %s\n", NR, $0}' "$target" 2>/dev/null
            pause
          fi
          ;;
        5)
          if ! command -v nano >/dev/null 2>&1; then
            warn "Редактор nano не установлен."
            if confirm_yes "Установить nano (${PKG_MGR})?"; then
              pkg_update || true
              pkg_install nano || { error "Не удалось установить nano."; pause; continue; }
            else
              continue
            fi
          fi
          backup_file "$target"
          if [ -c /dev/tty ]; then
            nano "$target" </dev/tty
          else
            nano "$target"
          fi
          if confirm_yes "Перезапустить zapret2 для применения изменений?"; then
            [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart && info "zapret2 перезапущен"
          fi
          pause
          ;;
        0|00|"") break ;;
        *) warn "Неверный выбор." ;;
      esac
    done
  done
}

menu_apk_sig_fix() {
  local p prof=/etc/profile pmc=/usr/libexec/package-manager-call rc=0
  [ "$PKG_MGR" = apk ] || { info "Для opkg используйте настройку репозитория при установке."; pause; return 0; }
  if grep -q '^# BEGIN nfqws-menu apk-fix$' "$prof" 2>/dev/null; then
    warn "Обнаружена старая обёртка apk, отключающая проверку доверия."
    if confirm_no "Удалить только помеченный блок nfqws-menu из /etc/profile?"; then
      awk '/^# BEGIN nfqws-menu apk-fix$/ {if (started++) exit 1; skip=1}
           /^# END nfqws-menu apk-fix$/ {if (!skip) exit 1; skip=0; next}
           !skip {print}
           END {if (skip || started!=1) exit 1}' "$prof" > "$MENU_TMPDIR/profile" &&
        backup_file "$prof" && atomic_copy "$MENU_TMPDIR/profile" "$prof" 644 || return 1
      info "Откройте новую SSH-сессию для применения."
    fi
  fi
  if grep -q -- '--allow-untrusted' "$pmc" 2>/dev/null; then
    warn "В LuCI найден --allow-untrusted. Сравните $pmc с оригиналом прошивки. Автоматически файл не меняется."
  fi
  confirm_no "Обновить три проверенных ключа NFQWS для apk?" || return 0
  mkdir -p /etc/apk/keys || return 1
  for p in nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web; do
    fetch_key "https://nfqws.github.io/$p/openwrt/$p.pem" "/etc/apk/keys/$p.pem" || rc=1
  done
  [ "$rc" = 0 ] && info "Ключи NFQWS обновлены."
  pause
  return "$rc"
}

menu_install_nfqws() {
  while :; do
    echo
    printf '%s\n' "${BOLD}── ${LBL_M1} (OpenWrt / ${PKG_MGR}) ──${NC}"
    echo "  1) nfqws-keenetic     (v1)"
    echo "  2) nfqws2-keenetic    (v2, рекомендуется)"
    echo "  3) nfqws-keenetic-web (веб-интерфейс :90)"
    echo "  4) https-dns-proxy    (DNS over HTTPS)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1) install_nfqws1; pause ;;
      2) install_nfqws2; pause ;;
      3) install_web; pause ;;
      4) menu_doh_proxy ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 2. Стратегии (скачивание из rndnaame/nfqws-menu + адаптация путей под OpenWrt)
# ---------------------------------------------------------------------------
REPO_SHA256SUMS_CACHE="${CACHE_DIR}/repo_SHA256SUMS"
ensure_repo_sha256sums() {
  local now mtime age=99999
  if [ -f "$REPO_SHA256SUMS_CACHE" ] && [ -s "$REPO_SHA256SUMS_CACHE" ]; then
    now=$(date +%s 2>/dev/null || echo 0)
    mtime=$(date -r "$REPO_SHA256SUMS_CACHE" +%s 2>/dev/null || echo 0)
    case "$now" in ''|*[!0-9]*) now=0 ;; esac
    case "$mtime" in ''|*[!0-9]*) mtime=0 ;; esac
    if [ "$now" -gt 0 ] && [ "$mtime" -gt 0 ]; then
      age=$((now - mtime))
      [ "$age" -ge 0 ] && [ "$age" -lt 3600 ] && return 0
    fi
  fi
  download_file "${RAW_BASE}/SHA256SUMS" "$REPO_SHA256SUMS_CACHE"
}

list_strategies() {
  local ver="$1" dir res=""
  dir="strategies/nfqws${ver}"
  if ensure_repo_sha256sums; then
    res=$(awk -v d="$dir/" '
      {
        sub(/\r$/, "")
        f = $2
        sub(/^\*/, "", f)
        if (f ~ ("^" d "[^/]+\\.conf$")) {
          sub("^" d, "", f)
          print f
        }
      }
    ' "$REPO_SHA256SUMS_CACHE" | sort)
  fi
  if [ -z "$res" ]; then
    res=$(fetch_url "${API_BASE}/contents/${dir}?ref=${BRANCH}" | \
      grep -oE '"name"[[:space:]]*:[[:space:]]*"[^"]+\.conf"' | \
      sed 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' | sort)
  fi
  if [ -z "$res" ] && [ -d "${STRAT_CACHE_DIR}/nfqws${ver}" ]; then
    local f
    res=$(for f in "${STRAT_CACHE_DIR}/nfqws${ver}"/*.conf; do [ -f "$f" ] && basename "$f"; done | sort)
  fi
  printf '%s\n' "$res"
}

detect_isp_interface() {
  local iface=""
  if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
    local wan
    wan=$(ubus call network.interface.wan status 2>/dev/null)
    [ -z "$wan" ] || iface=$(jsonfilter -s "$wan" -e '@.l3_device' 2>/dev/null)
  fi
  if [ -z "$iface" ] && command -v ip >/dev/null 2>&1; then
    iface=$(ip route 2>/dev/null | awk '/^default/ {for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')
  fi
  if [ -z "$iface" ]; then
    iface=$(route -n 2>/dev/null | awk '/^0\.0\.0\.0/ {print $8; exit}')
  fi
  if [ -z "$iface" ] && command -v uci >/dev/null 2>&1; then
    iface=$(uci get network.wan.device 2>/dev/null || uci get network.wan.ifname 2>/dev/null || echo "")
  fi
  echo "$iface"
}

iface_has_global_ipv6() {
  local ifaces="$1" iface
  [ -z "$ifaces" ] && return 1
  for iface in $ifaces; do
    [ -z "$iface" ] && continue
    if ip -6 addr show dev "$iface" scope global 2>/dev/null | grep -qE 'inet6[[:space:]]+[0-9a-fA-F]'; then
      return 0
    fi
  done
  return 1
}

set_conf_var() {
  local conf="$1" key="$2" val="$3" quoted="${4:-1}" line tmp
  [ -f "$conf" ] || return 1
  if [ "$quoted" = "1" ]; then
    line="${key}=\"${val}\""
  else
    line="${key}=${val}"
  fi
  tmp="${MENU_TMPDIR}/conf.new.$$"
  if grep -qE "^${key}=" "$conf" 2>/dev/null; then
    NFQWS_KEY="$key" NFQWS_LINE="$line" awk '
      BEGIN { k = ENVIRON["NFQWS_KEY"] "="; l = ENVIRON["NFQWS_LINE"]; done = 0 }
      !done && index($0, k) == 1 { print l; done = 1; next }
      { print }
    ' "$conf" > "$tmp"
  else
    { printf '%s\n' "$line"; cat "$conf"; } > "$tmp"
  fi
  if [ $? -eq 0 ] && [ -s "$tmp" ]; then
    mv -f "$tmp" "$conf" 2>/dev/null || { cp -f "$tmp" "$conf" 2>/dev/null && rm -f "$tmp" 2>/dev/null; }
  else
    rm -f "$tmp" 2>/dev/null || true
    return 1
  fi
}

fix_isp_interface() {
  local conf="$1" preferred="${2:-}" detected current ipv6_val chosen iface_for_v6
  detected=$(detect_isp_interface)
  if [ -z "$detected" ]; then
    warn "Не удалось определить интерфейс провайдера (default route)."
    return 1
  fi
  if [ -n "$preferred" ]; then
    current=$(printf '%s' "$preferred" | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  else
    current=$(grep -E '^ISP_INTERFACE=' "$conf" 2>/dev/null | head -1 | cut -d= -f2- | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  fi

  info "Интерфейс провайдера (default route): ${GREEN}${detected}${NC}"
  chosen="$detected"
  if [ -n "$current" ] && [ "$current" != "$detected" ]; then
    info "В старом конфиге было: ISP_INTERFACE=\"${YELLOW}${current}${NC}\""
    if ! confirm_yes "Установить ISP_INTERFACE=\"${detected}\"?"; then
      chosen="$current"
    fi
  fi
  set_conf_var "$conf" "ISP_INTERFACE" "$chosen" 1
  info "ISP_INTERFACE=\"$chosen\" записан в $conf"

  iface_for_v6="${chosen:-$detected}"
  if iface_has_global_ipv6 "$iface_for_v6"; then
    ipv6_val=1
    info "Найден глобальный IPv6 на $iface_for_v6 → IPV6_ENABLED=1"
  else
    ipv6_val=0
    info "Глобальный IPv6 на $iface_for_v6 не найден → IPV6_ENABLED=0"
  fi
  set_conf_var "$conf" "IPV6_ENABLED" "$ipv6_val" 0
}

# Адаптация путей Entware -> OpenWrt в скачанном .conf
adapt_conf_paths_openwrt() {
  local conf="$1"
  sed -i \
    -e 's|/opt/etc/nfqws2/|/etc/nfqws2/|g' \
    -e 's|/opt/etc/nfqws/|/etc/nfqws/|g' \
    -e 's|/opt/var/log/|/var/log/|g' \
    "$conf"
}

# Read the configuration as data. Never source a downloaded file to inspect it.
validate_openwrt_strategy() {
  local f="$1" v="$2"
  sh -n "$f" || return 1
  awk -v v="$v" '
    function bad() {print "OpenWrt: incompatible " key " (line " NR ")"; fail=1; exit 1}
    !quoted && /^[[:space:]]*(#|$)/ {next}
    {
      if ($0 ~ /\/opt\/(etc|var|bin|sbin)\// || $0 ~ /[$][(]|`/) bad()
      if (!quoted) {
        if (!match($0,/^[A-Z][A-Z_0-9]*=/)) bad()
        key=substr($0,1,RLENGTH-1)
        if (key !~ /^(NFQWS_(BASE_ARGS|EXTRA_ARGS|ARGS(_(CUSTOM|QUIC|UDP|IPSET))?)|ISP_INTERFACE|IPV6_ENABLED|NFQUEUE_NUM|CONFIG_VERSION|MODE_(LIST|ALL|AUTO)|USER|POLICY_(NAME|EXCLUDE)|LOG_(LEVEL|DEBUG_PATH)|TCP_PORTS|UDP_PORTS|FLOWSEAL_IPSET_ARGS|ARGS_BLOCK16)$/) bad()
        if (++seen[key]>1) bad()
        $0=substr($0,RLENGTH+1)
        if (key=="CONFIG_VERSION" && $0!=(v==1?8:1)) bad()
        if (key=="IPV6_ENABLED" && $0 !~ /^[01]$/) bad()
        if (key ~ /^(UDP|TCP)_PORTS$/ && split($0,ports,/[,:]/)>15) bad()
        if ($0 ~ /^"/) {quoted=1; sub(/^"/,"")}
        else if ($0 !~ /^[a-zA-Z0-9_.,:-]*$/) bad()
      }
      if (v==2 && key ~ /^NFQWS_/ && key!="NFQWS_ARGS_CUSTOM" && /--new/) bad()
      if (quoted && /"/) {
        if (!sub(/"[[:space:]]*$/,"") || /"/) bad()
        quoted=0
      }
    }
    END {if (fail || quoted || !seen["CONFIG_VERSION"] || !seen["NFQWS_ARGS"] || !seen["ISP_INTERFACE"]) exit 1}
  ' "$f"
}

load_strategy() {
  local v="$1" name="$2" out="$3" cache path expected got
  _safe_filename "$name" >/dev/null || return 1
  path="strategies/nfqws$v/$name"
  cache="$STRAT_CACHE_DIR/nfqws$v/$name"
  expected=$(awk -v path="$path" '{sub(/\r$/, ""); f=$2; sub(/^\*/, "", f); if (f==path) {print $1; exit}}' "$REPO_SHA256SUMS_CACHE" 2>/dev/null)
  [ -n "$expected" ] || { error "Нет SHA256 для $name. Обновите каталог (99 → 3)."; return 1; }
  if [ -f "$cache" ] && [ "$(file_sha256 "$cache")" = "$expected" ]; then
    cp "$cache" "$out" || return 1
  else
    download_file "$RAW_BASE/$path" "$out" || return 1
  fi
  got=$(file_sha256 "$out")
  [ "$got" = "$expected" ] || { error "SHA256 не совпадает: $name"; return 1; }
  tr -d '\r' < "$out" > "$out.lf" && adapt_conf_paths_openwrt "$out.lf" &&
    validate_openwrt_strategy "$out.lf" "$v" || { rm -f "$out.lf" 2>/dev/null || true; return 1; }
  if [ ! -f "$cache" ] || [ "$(file_sha256 "$cache")" != "$got" ]; then
    mkdir -p "$(dirname "$cache")" && atomic_copy "$out" "$cache" 600 || warn "Кэш не записан."
  fi
  mv -f "$out.lf" "$out"
}

keep_openwrt_settings() {
  local old="$1" new="$2" key val
  [ -f "$old" ] || return 0
  for key in IPV6_ENABLED NFQUEUE_NUM LOG_LEVEL POLICY_EXCLUDE; do
    val=$(sed -n "s/^$key=//p" "$old" | head -1 | tr -d '"\r')
    case "$val" in ''|*[!0-9]*) continue ;; esac
    case "$key:$val" in IPV6_ENABLED:[01]|POLICY_EXCLUDE:[01]|NFQUEUE_NUM:*|LOG_LEVEL:*) ;; *) continue ;; esac
    set_conf_var "$new" "$key" "$val" 0 || return 1
  done
  return 0
}
sync_blobs_and_lua_for_conf() {
  local conf="$1" ver="$2" bdir ldir lua_dir
  bdir=$(nfqws_blobs_dir "$ver")
  ldir=$(nfqws_lists_dir "$ver")
  lua_dir="/etc/nfqws2/lua"
  mkdir -p "$bdir" "$ldir" /var/log 2>/dev/null || true
  [ "$ver" = "2" ] && mkdir -p "$lua_dir" 2>/dev/null || true

  ensure_blobs_sha256sums || true

  # Извлекаем пути .bin из конфига
  local bins bname bpath exp_sha cur_sha
  bins=$(grep -oE '/etc/nfqws2?/[^"[:space:]]+\.bin' "$conf" 2>/dev/null | sort -u)
  for bpath in $bins; do
    bname=$(basename "$bpath")
    exp_sha=$(blob_expected_sha256 "$bname" 2>/dev/null || true)
    if [ -f "$bpath" ] && [ -s "$bpath" ]; then
      if [ -n "$exp_sha" ]; then
        cur_sha=$(file_sha256 "$bpath" 2>/dev/null || true)
        [ "$cur_sha" = "$exp_sha" ] && continue
        warn "Хеш blob не совпал: $bname — перекачиваем..."
      else
        continue
      fi
    fi
    info "Загрузка blob: $bname"
    local candidate="$MENU_TMPDIR/blob.new"
    if ! download_file "$RAW_BASE/strategies/blobs/$bname" "$candidate" ||
       [ -z "$exp_sha" ] || [ "$(file_sha256 "$candidate")" != "$exp_sha" ] ||
       ! atomic_copy "$candidate" "$bpath" 644; then
      error "Не удалось проверить или записать $bname."
      return 1
    fi
  done

  # Извлекаем пути .lua для nfqws2
  if [ "$ver" = "2" ]; then
    local luas lpath lname
    luas=$(grep -oE '/etc/nfqws2/lua/[^"[:space:]]+\.lua' "$conf" 2>/dev/null | sort -u)
    for lpath in $luas; do
      lname=$(basename "$lpath")
      if [ ! -s "$lpath" ]; then
        info "Загрузка Lua: $lname"
        case "$lname" in
          quic-upgrade.lua|tls-watchdog.lua|yt-cdn-observe.lua|wssize-compensate.lua|wssize-retry.lua)
            download_file "${OPENWRT_RAW_BASE}/${lname}" "$lpath" || download_file "$RAW_BASE/strategies/lua/$lname" "$lpath" || return 1
            ;;
          *)
            download_file "$RAW_BASE/strategies/lua/$lname" "$lpath" || return 1
            ;;
        esac
      fi
    done
  fi

  # Все .list файлы, упомянутые в конфиге + базовые списки
  local lists_in_conf lfp lfn lst
  lists_in_conf=$(grep -oE '/etc/nfqws2?/[^"[:space:]]+\.list' "$conf" 2>/dev/null | sort -u)
  for lfp in $lists_in_conf; do
    lfn=$(basename "$lfp")
    lfn=$(_safe_filename "$lfn") || continue
    case "$lfn" in
      auto.list|user.list|exclude.list)
        [ -f "$lfp" ] || : > "$lfp"
        ;;
      *)
        if [ ! -s "$lfp" ]; then
          info "Загрузка списка: $lfn"
          download_file "${RAW_BASE}/strategies/lists/${lfn}" "$lfp" 2>/dev/null || {
            warn "Не удалось скачать ${lfn}"
            return 1
          }
        fi
        ;;
    esac
  done

  for lst in user.list exclude.list ipset.list ipset_exclude.list google.list auto.list; do
    case "$lst" in
      auto.list|user.list|exclude.list)
        [ -f "${ldir}/${lst}" ] || : > "${ldir}/${lst}"
        ;;
      *)
        if [ ! -s "${ldir}/${lst}" ]; then
          download_file "${RAW_BASE}/strategies/lists/${lst}" "${ldir}/${lst}" 2>/dev/null || {
            warn "Не удалось скачать ${lst}"
            [ -f "${ldir}/${lst}" ] || : > "${ldir}/${lst}"
          }
        fi
        ;;
    esac
  done
}

restore_backup_menu() {
  local conf="$1" ver="$2" init_s
  init_s=$(nfqws_init_path "$ver")
  local baks="" i=0 f
  for f in $(ls -1t "${conf}.bak."* 2>/dev/null); do
    i=$((i + 1))
    baks="${baks}${i}|${f}
"
    printf "  %2d) %s\n" "$i" "$(basename "$f")"
  done
  if [ "$i" -eq 0 ]; then
    warn "Бэкапы для $conf не найдены."
    return 1
  fi
  echo "   0) ${LBL_BACK}"
  read_menu "Номер бэкапа: " || return 1
  [ "${CHOICE:-0}" = "0" ] || [ "${CHOICE:-0}" = "00" ] && return 0
  local picked
  picked=$(printf '%s' "$baks" | awk -F'|' -v n="$CHOICE" '$1 == n {print $2; exit}')
  if [ -z "$picked" ] || [ ! -f "$picked" ]; then
    warn "Неверный номер."
    return 1
  fi
  cp -f "$picked" "$conf"
  info "Восстановлено из $picked"
  service_restart "$init_s"
}

flowseal_nfqws1_options() {
  local tmp_bat="$1" tmp_blobs="$2" gf_on="${3:-0}"
  local raw_opt="${MENU_TMPDIR}/fs1_raw.txt" body
  if ! body=$(flowseal_options "$tmp_bat" "$gf_on" "$raw_opt"); then
    rm -f "$raw_opt" 2>/dev/null || true
    return 1
  fi
  rm -f "$raw_opt" 2>/dev/null || true
  body=$(printf '%s' "$body" | sed \
    -e 's|/opt/zapret2/files/fake/|/etc/nfqws/blobs/|g' \
    -e 's|/opt/zapret2/ipset/zapret-hosts-google\.txt|/etc/nfqws/lists/list-google.txt|g' \
    -e 's|/opt/zapret2/ipset/zapret-hosts-user\.txt|/etc/nfqws/lists/list-general.txt|g' \
    -e 's|/opt/zapret2/ipset/zapret-hosts-user-exclude\.txt|/etc/nfqws/lists/list-exclude.txt|g' \
    -e 's|/opt/zapret2/ipset/zapret-ip-exclude\.txt|/etc/nfqws/lists/ipset-exclude.txt|g' \
    -e 's|--ipset=/opt/zapret2/ipset/cust4\.txt --ipset=/opt/zapret2/ipset/zapret-ip-user\.txt|--ipset=/etc/nfqws/lists/ipset-all.txt|g' \
    -e 's|/opt/zapret2/ipset/cust4\.txt|/etc/nfqws/lists/ipset-service.txt|g' \
    -e 's|/opt/zapret2/ipset/cust1\.txt|/etc/nfqws/lists/list-general-user.txt|g' \
    -e 's|/opt/zapret2/ipset/cust2\.txt|/etc/nfqws/lists/list-exclude-user.txt|g' \
    -e 's|/opt/zapret2/ipset/zapret-ip-user-exclude\.txt|/etc/nfqws/lists/ipset-exclude-user.txt|g' \
    -e 's|/opt/zapret2/ipset/zapret-ip-user\.txt|/etc/nfqws/lists/ipset-all.txt|g' \
    -e 's|/opt/zapret2/ipset/|/etc/nfqws/lists/|g')

  printf '%s\n' "$body" | awk -v bfile="$tmp_blobs" '
    function add_fool(f) {
      if (index("," fooling ",", "," f ",") == 0)
        fooling = (fooling == "" ? f : fooling "," f)
    }
    function add_act(a) {
      if (a == "drop" || a == "circular" || a == "tls_watchdog" || a == "yt_cdn_observe" || a == "wssize" || a == "wssize_fixer" || a == "wssize_compensate" || a == "wssize_first_retry") return
      if (index("," acts ",", "," a ",") == 0)
        acts = (acts == "" ? a : acts "," a)
    }
    function reset_prof() {
      acts = ""; fooling = ""; out = ""; ttl = ""; drop_ttl = 0
      is_udp = 0; is_http = 0; is_tls = 0; is_disc = 0
    }
    function flush_prof() {
      if (template_name != "") {
        if (out == "" || length(out)>8192) exit 1
        templates[template_name] = out
        template_name = ""
        reset_prof()
        return
      }
      if (acts != "") out = out " --dpi-desync=" acts
      if (fooling != "") out = out " --dpi-desync-fooling=" fooling
      if (ttl != "") out = out " --dpi-desync-ttl=" ttl
      else if (drop_ttl) out = out " --dpi-desync-ttl=1"
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", out)
      if (out != "") {
        if (printed++) printf " --new "
        else if (globals!="") printf "%s ", globals
        printf "%s", out
      }
      reset_prof()
    }
    BEGIN {
      if (bfile != "") {
        while ((getline line < bfile) > 0) {
          if (match(line, /^[[:space:]]*[a-zA-Z0-9_-]+[[:space:]]*=[[:space:]]*"[^"]+"/)) {
            k = line; sub(/[[:space:]]*=.*/, "", k); gsub(/^[[:space:]]+/, "", k)
            v = line; sub(/^[^"]*"/, "", v); sub(/".*$/, "", v)
            blobs[k] = "/etc/nfqws/blobs/" v
          }
        }
        close(bfile)
      }
      reset_prof()
    }
    {
      for (i = 1; i <= NF; i++) {
        t = $i
        if (t == "--new") {
          flush_prof()
          continue
        }
        # Expand only named sets of list exclusions, in definition order.
        if (!printed && out=="" && template_name=="" && t ~ /^--ipcache-(hostname|lifetime)=[0-9]+$/) {
          globals=(globals=="" ? t : globals " " t)
          continue
        }
        if (t ~ /^--blob=/) {
          if (t !~ /^--blob=[A-Za-z0-9_-]+:0x[0-9A-Fa-f]+$/) exit 1
          split(substr(t,8),decl,":")
          if (length(decl[2])%2 || decl[1] in blobs) exit 1
          blobs[decl[1]]=decl[2]
          continue
        }
        if (t ~ /^--template=/) {
          key=substr(t,12)
          if (key !~ /^[A-Za-z0-9_-]+$/ || key in templates || template_name!="" || out!="" || acts!="") exit 1
          template_name=key
          continue
        }
        if (t ~ /^--import=/) {
          key=substr(t,10)
          if (!(key in templates) || length(out)+length(templates[key])>65535) exit 1
          out=out templates[key]
          continue
        }
        if (template_name != "" && t !~ /^--(hostlist|ipset)-exclude=/) exit 1
        if (t ~ /^--filter-udp=/ || t ~ /^--filter-l7=quic/) is_udp = 1
        if (t ~ /^--filter-l7=.*(discord|stun)/) is_disc = 1
        if (t ~ /^--filter-tcp=80$/ || t ~ /^--filter-l7=http$/) is_http = 1
        if (t ~ /^--filter-tcp=.*443/ || t ~ /^--filter-l7=.*tls/) is_tls = 1
        if (t ~ /^--(payload|lua-init|in-range|out-range|name|writable)=/) continue
        if (t ~ /^--lua-desync=/) {
          spec = substr(t, 14)
          m = split(spec, parts, /:/)
          act = parts[1]
          if (act == "drop") {
            add_act("fake")
            drop_ttl = 1
          } else {
            add_act(act)
          }
          for (j = 2; j <= m; j++) {
            p = parts[j]
            if (p ~ /^repeats=/) out = out " --dpi-desync-repeats=" substr(p, 9)
            else if (p ~ /^pos=/) out = out " --dpi-desync-split-pos=" substr(p, 5)
            else if (p ~ /^seqovl=/) out = out " --dpi-desync-split-seqovl=" substr(p, 8)
            else if (p ~ /^seqovl_pattern=/) {
              bn = substr(p, 16)
              if (bn ~ /^0x/) bp = bn
              else bp = (bn in blobs ? blobs[bn] : "/etc/nfqws/blobs/" bn ".bin")
              out = out " --dpi-desync-split-seqovl-pattern=" bp
            } else if (p ~ /^blob=/) {
              bn = substr(p, 6)
              if (bn ~ /^0x/) bp = bn
              else bp = (bn in blobs ? blobs[bn] : "/etc/nfqws/blobs/" bn ".bin")
              if (is_disc) out = out " --dpi-desync-fake-discord=" bp " --dpi-desync-fake-stun=" bp
              else if (is_udp) out = out " --dpi-desync-fake-quic=" bp
              else if (is_http && !is_tls) out = out " --dpi-desync-fake-http=" bp
              else out = out " --dpi-desync-fake-tls=" bp
            } else if (p ~ /^ip_ttl=/) ttl = substr(p, 8)
            else if (p ~ /^ip_autottl=/) out = out " --dpi-desync-autottl=" substr(p, 12)
            else if (p ~ /^ip_id=/) out = out " --ip-id=" substr(p, 7)
            else if (p == "badsum") add_fool("badsum")
            else if (p == "badseq") add_fool("badseq")
            else if (p == "tcp_md5" || p == "md5sig") add_fool("md5sig")
            else if (p == "tcp_ts_up" || p == "ts") add_fool("ts")
            else if (p ~ /^tls_mod=/) out = out " --dpi-desync-fake-tls-mod=" substr(p, 9)
            else if (p ~ /^host=/) out = out " --dpi-desync-hostfakesplit-mod=host=" substr(p, 6)
          }
        } else {
          out = out " " t
        }
      }
    }
    END {
      flush_prof()
    }
  '
}

nfqws1_apply_flowseal_bat() {
  local tmp_bat="$1" tmp_blobs="$2" gf_on="${3:-0}" conf="$4" init_s="$5" old_isp="$6"
  local gf_tcp="" gf_udp="" tcp_ports udp_ports full_opt first_blk custom_blk
  if [ "$gf_on" -eq 1 ]; then
    gf_tcp="1024-65535"; gf_udp="1024-65535"
  fi
  tcp_ports=$(sed -n 's/.*--wf-tcp-out=\([^ ]*\).*/\1/p' "$tmp_bat" | head -1 | tr -d '\r' | \
    sed -e "s|%GameFilterTCP%|${gf_tcp}|g" -e 's/["^]//g' -e 's/,,*/,/g' -e 's/^,//; s/,$//')
  udp_ports=$(sed -n 's/.*--wf-udp-out=\([^ ]*\).*/\1/p' "$tmp_bat" | head -1 | tr -d '\r' | \
    sed -e "s|%GameFilterUDP%|${gf_udp}|g" -e 's/["^]//g' -e 's/,,*/,/g' -e 's/^,//; s/,$//')
  [ -z "$tcp_ports" ] && tcp_ports="80,443,2053,2083,2087,2096,8443"
  [ -z "$udp_ports" ] && udp_ports="443,19294-19344,50000-50100"

  full_opt=$(flowseal_nfqws1_options "$tmp_bat" "$tmp_blobs" "$gf_on") || { error "Не удалось конвертировать Flowseal .bat для nfqws v1."; return 1; }
  case "$full_opt" in *'$'*|*'\'*|*'`'*|*'"'*) error "Недопустимые символы в параметрах."; return 1 ;; esac
  [ -n "$full_opt" ] || { error "Пустая стратегия после конвертации."; return 1; }
  if printf '%s\n' "$full_opt" | grep -Eq -- '--(template|import|blob|lua-init)(=| |$)'; then
    error "Файл Flowseal требует v2. Для nfqws v1 выберите родной профиль .conf."
    return 1
  fi
  tcp_ports=$(printf '%s' "$tcp_ports" | tr '-' ':')
  udp_ports=$(printf '%s' "$udp_ports" | tr '-' ':')
  # Загружаем нужные .bin blobs и списки Flowseal в /etc/nfqws/{blobs,lists}
  local bdir="/etc/nfqws/blobs" ldir="/etc/nfqws/lists" bpath bname pair src dst
  mkdir -p "$bdir" "$ldir"
  for bpath in $(printf '%s' "$full_opt" | grep -oE '/etc/nfqws/blobs/[^[:space:]]+\.bin' | sort -u); do
    bname=$(basename "$bpath")
    bname=$(_safe_filename "$bname") || continue
    if [ ! -s "${bdir}/${bname}" ]; then
      info "Загрузка blob: ${bname}"
      download_file "${FLOWSEAL_RAW}/bin/${bname}" "${bdir}/${bname}" 2>/dev/null || warn "Пропуск ${bname}"
    fi
  done
  for pair in \
    "list-google.txt:list-google.txt" \
    "list-general.txt:list-general.txt" \
    "list-exclude.txt:list-exclude.txt" \
    "ipset-exclude.txt:ipset-exclude.txt" \
    ".service/ipset-service.txt:ipset-service.txt"
  do
    src="${pair%%:*}"; dst="${pair#*:}"
    if [ ! -s "${ldir}/${dst}" ]; then
      case "$src" in
        .service/*) download_file "${FLOWSEAL_RAW}/${src}" "${ldir}/${dst}" 2>/dev/null || true ;;
        *)          download_file "${FLOWSEAL_RAW}/lists/${src}" "${ldir}/${dst}" 2>/dev/null || true ;;
      esac
    fi
    [ -f "${ldir}/${dst}" ] || : > "${ldir}/${dst}"
  done
  for dst in list-general-user.txt list-exclude-user.txt ipset-exclude-user.txt ipset-all.txt; do
    [ -f "${ldir}/${dst}" ] || : > "${ldir}/${dst}"
  done

  case "$full_opt" in
    *" --new "*)
      first_blk="${full_opt%% --new *}"
      custom_blk="${full_opt#* --new }"
      ;;
    *)
      first_blk="$full_opt"
      custom_blk=""
      ;;
  esac

  local tmp_conf="${MENU_TMPDIR}/nfqws1_fs.conf" old="${MENU_TMPDIR}/nfqws1_pre.conf" existed=0
  cat > "$tmp_conf" <<EOF
ISP_INTERFACE="${old_isp:-eth0}"
IPV6_ENABLED=0
TCP_PORTS="${tcp_ports}"
UDP_PORTS="${udp_ports}"
NFQWS_BASE_ARGS=""
NFQWS_ARGS="${first_blk}"
NFQWS_ARGS_QUIC=""
NFQWS_ARGS_UDP=""
NFQWS_ARGS_CUSTOM="${custom_blk}"
NFQWS_EXTRA_ARGS=""
USER="nobody"
NFQUEUE_NUM=200
CONFIG_VERSION=8
EOF
  fix_isp_interface "$tmp_conf" "$old_isp" || {
    [ -n "$old_isp" ] && set_conf_var "$tmp_conf" ISP_INTERFACE "$old_isp" 1 || return 1
  }
  keep_openwrt_settings "$conf" "$tmp_conf" || return 1
  validate_openwrt_strategy "$tmp_conf" 1 || { error "Проверка конфигурации v1 не пройдена."; return 1; }
  strategy_check 1 "$tmp_conf" 0 || return $?
  if [ -f "$conf" ]; then
    cp "$conf" "$old" && backup_file "$conf" || return 1
    existed=1
  fi
  mkdir -p "$(dirname "$conf")" && atomic_copy "$tmp_conf" "$conf" 600 || return 1
  if ! restart_checked "$init_s" 1; then
    error "Ошибка применения Flowseal для nfqws v1. Возвращаю предыдущий конфиг."
    if [ "$existed" = 1 ]; then
      atomic_copy "$old" "$conf" 600 && service_restart "$init_s" || error "Проверьте сервис и резервную копию."
    else
      rm -f "$conf"
    fi
    return 1
  fi
  info "Стратегия Flowseal применена к nfqws v1 (${conf})."
}

nfqws1_menu_flowseal() {
  local conf="$1" init_s="$2" old_isp="$3"
  local bat_list="${MENU_TMPDIR}/fs1_bats.txt" tmp_blobs="${MENU_TMPDIR}/fs1_blobs.lua" tmp_bat="${MENU_TMPDIR}/fs1.bat"
  info "Загрузка списка стратегий Flowseal..."
  _zapret2_fetch_bat_list "$bat_list"
  download_file "${FLOWSEAL_RAW}/lua/blobs.lua" "$tmp_blobs" 2>/dev/null || : > "$tmp_blobs"

  echo
  printf '%s\n' "${BOLD}── Импорт стратегии Flowseal (.bat → nfqws v1) ──${NC}"
  local i=0 line map=""
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    i=$((i + 1))
    map="${map}${i}|${line}
"
    printf "  %2d) %s\n" "$i" "$line"
  done < "$bat_list"
  echo "   0) ${LBL_BACK}"
  read_menu "${LBL_PROMPT}" || return 0
  [ "${CHOICE:-0}" = "0" ] || [ "${CHOICE:-0}" = "00" ] && return 0

  local picked enc_bat gf_on=0
  picked=$(printf '%s' "$map" | awk -F'|' -v n="$CHOICE" '$1 == n {print $2; exit}')
  [ -n "$picked" ] || { warn "Неверный выбор."; return 1; }
  enc_bat=$(_z2_url_encode_name "$picked")
  info "Скачивание ${picked}..."
  download_file "${FLOWSEAL_RAW}/${enc_bat}" "$tmp_bat" || { error "Не удалось скачать ${picked}"; return 1; }
  tr -d '\r' < "$tmp_bat" > "${tmp_bat}.lf" && mv -f "${tmp_bat}.lf" "$tmp_bat"
  confirm_no "Включить Game Filter (1024-65535)?" && gf_on=1
  nfqws1_apply_flowseal_bat "$tmp_bat" "$tmp_blobs" "$gf_on" "$conf" "$init_s" "$old_isp"
}

menu_strategies() {
  pick_nfqws_ver || return 0
  local ver="$NFQWS_VER"
  local conf init_s old_isp="" had_rkn=0
  conf=$(nfqws_conf_path "$ver")
  init_s=$(nfqws_init_path "$ver")

  if [ -f "$conf" ]; then
    old_isp=$(grep -E '^ISP_INTERFACE=' "$conf" 2>/dev/null | head -1 | cut -d= -f2- | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    grep -qE '^MODE_LIST=.*rkn\.list' "$conf" 2>/dev/null && had_rkn=1
  fi

  info "Загрузка списка стратегий для nfqws${ver}..."
  local list
  list=$(list_strategies "$ver")
  if [ -z "$list" ]; then
    error "Не удалось получить список стратегий."
    return 1
  fi

  echo
  printf '%s\n' "${BOLD}── ${LBL_M2} (nfqws${ver}) ──${NC}"
  local i=0 s map=""
  for s in $list; do
    i=$((i + 1))
    map="${map}${i}|${s}
"
    printf "  %2d) %s\n" "$i" "$s"
  done
  [ "$ver" = "1" ] && echo "  88) Импорт стратегии Flowseal (.bat → nfqws v1)"
  echo "  99) Восстановить из бэкапа (.bak.*)"
  echo "   0) ${LBL_BACK}"
  read_menu "${LBL_PROMPT}" || return 0
  case "$CHOICE" in
    0|00|"") return 0 ;;
    88) [ "$ver" = "1" ] && { nfqws1_menu_flowseal "$conf" "$init_s" "$old_isp"; return $?; } ;;
    99) restore_backup_menu "$conf" "$ver"; return $? ;;
  esac

  local picked
  picked=$(printf '%s' "$map" | awk -F'|' -v n="$CHOICE" '$1 == n {print $2; exit}')
  if [ -z "$picked" ]; then
    warn "Неверный выбор."
    return 1
  fi

  local tmp_conf="${MENU_TMPDIR}/${picked}"
  local old="$MENU_TMPDIR/pre-strategy" existed=0
  load_strategy "$ver" "$picked" "$tmp_conf" || return 1
  fix_isp_interface "$tmp_conf" "$old_isp" || {
    [ -n "$old_isp" ] && set_conf_var "$tmp_conf" ISP_INTERFACE "$old_isp" 1 || return 1
  }

  keep_openwrt_settings "$conf" "$tmp_conf" || return 1
  sh -n "$tmp_conf" && sync_blobs_and_lua_for_conf "$tmp_conf" "$ver" || return 1

  if [ "$had_rkn" -eq 1 ]; then
    local ldir rkn_p
    ldir=$(nfqws_lists_dir "$ver")
    rkn_p="${ldir}/rkn.list"
    if [ -f "$rkn_p" ] && ! grep -q "rkn.list" "$tmp_conf"; then
      if grep -qE '^MODE_LIST="' "$tmp_conf" 2>/dev/null; then
        sed -i "s|^MODE_LIST=\"|MODE_LIST=\"--hostlist=${rkn_p} |" "$tmp_conf" 2>/dev/null || true
        if grep -q "rkn.list" "$tmp_conf" 2>/dev/null; then
          info "Восстановлена привязка rkn.list в MODE_LIST."
        else
          warn "Не удалось восстановить привязку rkn.list в MODE_LIST."
        fi
      else
        warn "MODE_LIST=\"...\" не найден в $tmp_conf — добавьте --hostlist=${rkn_p} вручную."
      fi
    fi
  fi
  strategy_check "$ver" "$tmp_conf" 0 || return $?
  if [ -f "$conf" ]; then
    cp "$conf" "$old" && backup_file "$conf" || return 1
    existed=1
  fi
  mkdir -p "$(dirname "$conf")" && atomic_copy "$tmp_conf" "$conf" 600 || return 1

  if confirm_no "Перезаписать списки, включая пользовательские user.list и exclude.list?"; then
    local ldir lst
    ldir=$(nfqws_lists_dir "$ver")
    for lst in user.list exclude.list ipset.list ipset_exclude.list google.list; do
      backup_file "${ldir}/${lst}" || continue
      download_file "${RAW_BASE}/strategies/lists/${lst}" "${ldir}/${lst}" && info "Обновлён ${lst}" || warn "Пропуск ${lst}"
    done
  fi

  if ! restart_checked "$init_s" "$ver"; then
    error "Ошибка применения. Возвращаю предыдущий конфиг."
    if [ "$existed" = 1 ]; then
      atomic_copy "$old" "$conf" 600 && service_restart "$init_s" || error "Проверьте сервис и резервную копию."
    else
      rm -f "$conf"
    fi
    return 1
  fi
  info "Стратегия $picked применена, команда перезапуска выполнена."
}

# ---------------------------------------------------------------------------
# 3. Обновление IPSet List
# ---------------------------------------------------------------------------
menu_ipset() {
  pick_nfqws_ver || return 0
  local ver="$NFQWS_VER" ldir init_s tmp_ip std_url
  ldir=$(nfqws_lists_dir "$ver")
  init_s=$(nfqws_init_path "$ver")
  tmp_ip="${MENU_TMPDIR}/ipset.tmp"
  mkdir -p "$ldir"

  while :; do
    echo
    printf '%s\n' "${BOLD}── ${LBL_M3} (${ldir}) ──${NC}"
    echo "  1) Flowseal (zapret-discord-youtube: ipset-service.txt → ipset.list)"
    echo "  2) Стандартный IPSet от nfqws-keenetic / nfqws2-keenetic"
    echo "  3) ipset.list + ipset_exclude.list (из rndnaame/nfqws-menu)"
    echo "  4) ipset_as.list (AS-диапазоны)"
    echo "  5) ipset_cf_full.list (Cloudflare полный)"
    echo "  6) ipset_discord.list (Discord)"
    echo "  7) ipset_cloudflare.list (Cloudflare)"
    echo "  8) ipset_amazon.list (Amazon / AWS)"
    echo "  9) ipset_roblox.list (Roblox)"
    echo " 10) ipset_ovh.list (OVH)"
    echo " 11) ipset_do.list (DigitalOcean)"
    echo " 12) ipset_c.list (доп. диапазоны)"
    echo " 13) Обновить все ipset_*.list из rndnaame/nfqws-menu"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        if download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/refs/heads/main/.service/ipset-service.txt" "$tmp_ip"; then
          backup_file "${ldir}/ipset.list"
          awk '!/^[[:space:]]*([#;]|$)/ {gsub(/[ \t\r]+$/, ""); if ($0 != "") print}' "$tmp_ip" > "${ldir}/ipset.list"
          info "Flowseal IPSet записан в ${ldir}/ipset.list"
          service_restart "$init_s"
        else
          error "Ошибка загрузки Flowseal IPSet"
        fi
        pause
        ;;
      2)
        [ "$ver" = "1" ] && std_url="https://raw.githubusercontent.com/nfqws/nfqws-keenetic/master/etc/nfqws/ipset.list" \
                         || std_url="https://raw.githubusercontent.com/nfqws/nfqws2-keenetic/master/etc/nfqws2/lists/ipset.list"
        if download_file "$std_url" "$tmp_ip"; then
          backup_file "${ldir}/ipset.list"
          awk '!/^[[:space:]]*([#;]|$)/ {gsub(/[ \t\r]+$/, ""); if ($0 != "") print}' "$tmp_ip" > "${ldir}/ipset.list"
          info "Стандартный IPSet записан в ${ldir}/ipset.list"
          service_restart "$init_s"
        else
          error "Ошибка загрузки стандартного IPSet"
        fi
        pause
        ;;
      3)
        backup_file "${ldir}/ipset.list"
        download_file "${RAW_BASE}/strategies/lists/ipset.list" "${ldir}/ipset.list" && info "ipset.list обновлён" || error "Ошибка загрузки ipset.list"
        backup_file "${ldir}/ipset_exclude.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_exclude.list" "${ldir}/ipset_exclude.list" && info "ipset_exclude.list обновлён" || warn "Ошибка ipset_exclude.list"
        service_restart "$init_s"
        pause
        ;;
      4)
        backup_file "${ldir}/ipset_as.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_as.list" "${ldir}/ipset_as.list" && info "ipset_as.list обновлён" || error "Ошибка загрузки"
        service_restart "$init_s"
        pause
        ;;
      5)
        backup_file "${ldir}/ipset_cf_full.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_cf_full.list" "${ldir}/ipset_cf_full.list" && info "ipset_cf_full.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      6)
        backup_file "${ldir}/ipset_discord.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_discord.list" "${ldir}/ipset_discord.list" && info "ipset_discord.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      7)
        backup_file "${ldir}/ipset_cloudflare.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_cloudflare.list" "${ldir}/ipset_cloudflare.list" && info "ipset_cloudflare.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      8)
        backup_file "${ldir}/ipset_amazon.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_amazon.list" "${ldir}/ipset_amazon.list" && info "ipset_amazon.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      9)
        backup_file "${ldir}/ipset_roblox.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_roblox.list" "${ldir}/ipset_roblox.list" && info "ipset_roblox.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      10)
        backup_file "${ldir}/ipset_ovh.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_ovh.list" "${ldir}/ipset_ovh.list" && info "ipset_ovh.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      11)
        backup_file "${ldir}/ipset_do.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_do.list" "${ldir}/ipset_do.list" && info "ipset_do.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      12)
        backup_file "${ldir}/ipset_c.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_c.list" "${ldir}/ipset_c.list" && info "ipset_c.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      13)
        local ipf
        for ipf in ipset.list ipset_exclude.list ipset_as.list ipset_cf_full.list ipset_cloudflare.list ipset_discord.list ipset_amazon.list ipset_roblox.list ipset_ovh.list ipset_do.list ipset_c.list; do
          backup_file "${ldir}/${ipf}"
          download_file "${RAW_BASE}/strategies/lists/${ipf}" "${ldir}/${ipf}" && info "${ipf} обновлён" || warn "Ошибка загрузки ${ipf}"
        done
        service_restart "$init_s"
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 4. Загрузить rkn.list
# ---------------------------------------------------------------------------
menu_rkn() {
  pick_nfqws_ver || return 0
  local ver="$NFQWS_VER" ldir conf init_s rkn_p
  ldir=$(nfqws_lists_dir "$ver")
  conf=$(nfqws_conf_path "$ver")
  init_s=$(nfqws_init_path "$ver")
  rkn_p="${ldir}/rkn.list"
  mkdir -p "$ldir"
  check_free_space_kb 4096 || return 1

  info "Загрузка rkn.list (125k+ доменов)..."
  if download_file "${RAW_BASE}/strategies/lists/rkn.list" "$rkn_p"; then
    local cnt
    cnt=$(wc -l < "$rkn_p" 2>/dev/null || echo "?")
    info "Загружено строк: ${cnt} → ${rkn_p}"
    if [ -f "$conf" ] && ! grep -q "rkn.list" "$conf"; then
      if confirm_yes "Подключить ${rkn_p} в MODE_LIST (${conf})?"; then
        backup_file "$conf"
        if grep -qE '^MODE_LIST="' "$conf" 2>/dev/null; then
          sed -i "s|^MODE_LIST=\"|MODE_LIST=\"--hostlist=${rkn_p} |" "$conf" 2>/dev/null || true
          if grep -q "rkn.list" "$conf" 2>/dev/null; then
            info "rkn.list добавлен в MODE_LIST."
          else
            warn "Не удалось добавить rkn.list в MODE_LIST."
          fi
        else
          warn "MODE_LIST=\"...\" не найден в $conf — добавьте --hostlist=${rkn_p} вручную."
        fi
      fi
    fi
    service_restart "$init_s"
  else
    error "Не удалось скачать rkn.list."
  fi
}

# ---------------------------------------------------------------------------
# 5. Обход блокировки DoT/DoH в конфиге NFQWS
# ---------------------------------------------------------------------------
_ensure_trailing_newline() {
  local f="$1" last_ch
  [ -s "$f" ] || return 0
  last_ch=$(tail -c 1 "$f" 2>/dev/null | tr '\n' 'N')
  [ "$last_ch" = "N" ] || printf '\n' >> "$f"
}

_trim_trailing_blank_lines() {
  local f="$1" tmp="${MENU_TMPDIR}/trim.$$"
  [ -f "$f" ] || return 0
  awk '{ lines[NR] = $0; if ($0 ~ /[^[:space:]]/) last = NR } END { for (i = 1; i <= last; i++) print lines[i] }' "$f" > "$tmp" || { rm -f "$tmp" 2>/dev/null || true; return 1; }
  mv -f "$tmp" "$f" 2>/dev/null || { cp -f "$tmp" "$f" 2>/dev/null && rm -f "$tmp" 2>/dev/null; }
}

menu_doh_bypass() {
  pick_nfqws_ver || return 0
  local ver="$NFQWS_VER" conf init_s filt_name tmp_f
  conf=$(nfqws_conf_path "$ver")
  init_s=$(nfqws_init_path "$ver")
  [ -f "$conf" ] || { error "Конфиг $conf не найден."; [ "${CLI_MODE:-0}" -eq 0 ] && pause; return 1; }

  filt_name="dns_filter_nfqws${ver}"
  tmp_f="${MENU_TMPDIR}/${filt_name}"

  while :; do
    echo
    printf '%s\n' "${BOLD}── ${LBL_M5} (nfqws${ver}) ──${NC}"
    echo "  1) Добавить/обновить правило обхода DoT/DoH в NFQWS_ARGS_CUSTOM"
    echo "  2) Удалить правило обхода DoT/DoH (если добавлялось)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        if ! download_file "${RAW_BASE}/strategies/${filt_name}" "$tmp_f"; then
          error "Не удалось скачать ${filt_name}."
          pause
          continue
        fi
        tr -d '\r' < "$tmp_f" > "${tmp_f}.lf"
        mv -f "${tmp_f}.lf" "$tmp_f"
        adapt_conf_paths_openwrt "$tmp_f"
        backup_file "$conf"
        if grep -q '# BEGIN nfqws-menu DoT/DoH' "$conf" 2>/dev/null && grep -q '# END nfqws-menu DoT/DoH' "$conf" 2>/dev/null; then
          sed -i '/# BEGIN nfqws-menu DoT\/DoH/,/# END nfqws-menu DoT\/DoH/d' "$conf"
        fi
        _trim_trailing_blank_lines "$conf"
        {
          [ -s "$conf" ] && echo ""
          echo "# BEGIN nfqws-menu DoT/DoH"
          cat "$tmp_f"
          echo "# END nfqws-menu DoT/DoH"
        } >> "$conf"
        info "Правило DoT/DoH добавлено в $conf"
        service_restart "$init_s"
        pause
        ;;
      2)
        backup_file "$conf"
        if grep -q '# BEGIN nfqws-menu DoT/DoH' "$conf" 2>/dev/null && grep -q '# END nfqws-menu DoT/DoH' "$conf" 2>/dev/null; then
          sed -i '/# BEGIN nfqws-menu DoT\/DoH/,/# END nfqws-menu DoT\/DoH/d' "$conf"
        fi
        _trim_trailing_blank_lines "$conf"
        info "Блок DoT/DoH удалён из $conf"
        service_restart "$init_s"
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 6. Смена активных fake:blob
# ---------------------------------------------------------------------------
menu_blobs() {
  pick_nfqws_ver || return 0
  local ver="$NFQWS_VER" conf init_s bdir
  conf=$(nfqws_conf_path "$ver")
  init_s=$(nfqws_init_path "$ver")
  bdir=$(nfqws_blobs_dir "$ver")
  [ -f "$conf" ] || { error "Конфиг $conf не найден."; [ "${CLI_MODE:-0}" -eq 0 ] && pause; return 1; }

  ensure_blobs_sha256sums || { error "Не удалось загрузить SHA256SUMS для blobs."; [ "${CLI_MODE:-0}" -eq 0 ] && pause; return 1; }

  while :; do
    # Находим текущие .bin в конфиге
    local cur_bins i=0 b map=""
    cur_bins=$(grep -oE '/etc/nfqws2?/[^"[:space:]]+\.bin' "$conf" 2>/dev/null | sort -u)
    if [ -z "$cur_bins" ]; then
      warn "В конфиге $conf не найдены ссылки на .bin blobs."
      [ "${CLI_MODE:-0}" -eq 0 ] && pause
      return 0
    fi

    echo
    printf '%s\n' "${BOLD}── Текущие .bin в ${conf} ──${NC}"
    for b in $cur_bins; do
      i=$((i + 1))
      map="${map}${i}|${b}
"
      printf "  %2d) %s\n" "$i" "$b"
    done
    echo "   0) ${LBL_BACK}"
    read_menu "Какой blob заменить [0]: " || return 0
    [ "${CHOICE:-0}" = "0" ] || [ "${CHOICE:-0}" = "00" ] && return 0

    local target_path
    target_path=$(printf '%s' "$map" | awk -F'|' -v n="$CHOICE" '$1 == n {print $2; exit}')
    [ -z "$target_path" ] && { warn "Неверный выбор."; pause; continue; }

    # Список доступных blobs из SHA256SUMS
    local avail j=0 amap="" ab
    avail=$(awk '{sub(/\r$/,""); f=$2; sub(/^\*/,"",f); sub(/^.*\//,"",f); if (f ~ /\.bin$/) print f}' "$BLOBS_SUMS_CACHE" | sort -u)
    echo
    printf '%s\n' "${BOLD}── Доступные blobs в репозитории ──${NC}"
    for ab in $avail; do
      j=$((j + 1))
      amap="${amap}${j}|${ab}
"
      printf "  %2d) %s\n" "$j" "$ab"
    done
    echo "   0) Отмена"
    read_menu "Выберите новый blob [0]: " || return 0
    [ "${CHOICE:-0}" = "0" ] || [ "${CHOICE:-0}" = "00" ] && continue

    local new_name new_path
    new_name=$(printf '%s' "$amap" | awk -F'|' -v n="$CHOICE" '$1 == n {print $2; exit}')
    [ -z "$new_name" ] && { warn "Неверный выбор."; pause; continue; }
    new_path="${bdir}/${new_name}"

    if [ ! -s "$new_path" ]; then
      local expected_sum got_sum tmp_blob="${MENU_TMPDIR}/${new_name}"
      info "Скачивание ${new_name}..."
      if ! download_file "${RAW_BASE}/strategies/blobs/${new_name}" "$tmp_blob"; then
        error "Ошибка загрузки."
        pause
        continue
      fi
      if [ -s "$BLOBS_SUMS_CACHE" ]; then
        expected_sum=$(awk -v fn="$new_name" '{sub(/\r$/,""); f=$2; sub(/^\*/,"",f); sub(/^.*\//,"",f); if (f == fn) {print $1; exit}}' "$BLOBS_SUMS_CACHE" 2>/dev/null)
        if [ -n "$expected_sum" ]; then
          got_sum=$(file_sha256 "$tmp_blob" 2>/dev/null || true)
          if [ -n "$got_sum" ] && [ "$got_sum" != "$expected_sum" ]; then
            rm -f "$tmp_blob" 2>/dev/null || true
            error "SHA256 не совпадает для ${new_name} (ожидалось ${expected_sum}, получено ${got_sum})."
            pause
            continue
          fi
        fi
      fi
      mkdir -p "$bdir" 2>/dev/null || true
      mv -f "$tmp_blob" "$new_path" 2>/dev/null || { cp -f "$tmp_blob" "$new_path" && rm -f "$tmp_blob"; }
    fi

    backup_file "$conf"
    local esc_target esc_new
    esc_target=$(printf '%s' "$target_path" | sed 's/[.[\\*^$|]/\\&/g')
    esc_new=$(printf '%s' "$new_path" | sed 's/[\\&|]/\\&/g')
    sed -i "s|${esc_target}|${esc_new}|g" "$conf"
    info "Заменено: $(basename "$target_path") → ${new_name}"
    service_restart "$init_s"
    pause
  done
}

# ---------------------------------------------------------------------------
# 7. Обновление hosts (/etc/hosts) с выбором секций и проверкой HTTPS+SNI
# ---------------------------------------------------------------------------
hosts_probe_alive() {
  local ip="$1" domain="$2" code="000"
  HOSTS_PROBE_CODE="000"
  case "$ip" in
    ''|*:*) return 1 ;;
  esac
  [ -n "$domain" ] || return 1

  if command -v curl >/dev/null 2>&1; then
    code=$(curl -4 -sS -o /dev/null -w "%{http_code}" \
      --connect-timeout 3 --max-time 8 \
      --resolve "${domain}:443:${ip}" \
      "https://${domain}/" 2>/dev/null) || code="000"
    HOSTS_PROBE_CODE="$code"
    case "$code" in
      2??|3??|401|403|404) return 0 ;;
      *) return 1 ;;
    esac
  fi

  HOSTS_PROBE_CODE="no-curl"
  return 0
}

hosts_cleanup_dead_openwrt() {
  if ! grep -q '# BEGIN nfqws-menu hosts' /etc/hosts 2>/dev/null || ! grep -q '# END nfqws-menu hosts' /etc/hosts 2>/dev/null; then
    warn "В /etc/hosts нет записей nfqws-menu."
    return 0
  fi
  command -v curl >/dev/null 2>&1 || { error "Для проверки HTTPS+SNI требуется curl."; return 1; }

  local list_f="${MENU_TMPDIR}/hosts_rt.txt" dead_f="${MENU_TMPDIR}/hosts_dead.txt"
  sed -n '/# BEGIN nfqws-menu hosts/,/# END nfqws-menu hosts/p' /etc/hosts | \
    awk '!/^[[:space:]]*(#|$)/ && NF >= 2 { print $1 "\t" $2 }' > "$list_f"

  if [ ! -s "$list_f" ]; then
    warn "В блоке nfqws-menu нет записей для проверки."
    return 0
  fi

  : > "$dead_f"
  echo
  info "Проверка текущих записей /etc/hosts (HTTPS + SNI, не DNS)..."
  local ip domain ok=0 bad=0
  while IFS="$(printf '\t')" read -r ip domain || [ -n "$ip" ]; do
    [ -z "$ip" ] || [ -z "$domain" ] && continue
    if hosts_probe_alive "$ip" "$domain"; then
      ok=$((ok + 1))
      printf '  %sOK%s   %-40s → %s (%s)\n' "$GREEN" "$NC" "$domain" "$ip" "$HOSTS_PROBE_CODE"
    else
      bad=$((bad + 1))
      printf '  %sDEAD%s %-40s → %s (%s)\n' "$RED" "$NC" "$domain" "$ip" "${HOSTS_PROBE_CODE:-000}"
      printf '%s\t%s\n' "$ip" "$domain" >> "$dead_f"
    fi
  done < "$list_f"

  info "Живых: ${ok}, мёртвых: ${bad}"
  [ ! -s "$dead_f" ] && { info "Удалять нечего."; return 0; }
  confirm_no "Удалить мёртвые записи (${bad} шт.) из /etc/hosts?" || return 0

  backup_file /etc/hosts
  local tmp_out="${MENU_TMPDIR}/hosts_clean.tmp"
  awk '
    NR == FNR { dead[$1 SUBSEP $2] = 1; next }
    /# BEGIN nfqws-menu hosts/ { in_blk = 1; print; next }
    /# END nfqws-menu hosts/   { in_blk = 0; print; next }
    in_blk && !/^[[:space:]]*(#|$)/ && NF >= 2 && (($1 SUBSEP $2) in dead) { next }
    { print }
  ' "$dead_f" /etc/hosts > "$tmp_out" && mv -f "$tmp_out" /etc/hosts
  /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
  info "Удалено мёртвых записей: ${bad}, dnsmasq перезагружен."
}

hosts_pick_ytimg() {
  if ! command -v curl >/dev/null 2>&1; then
    error "Требуется curl."
    return 1
  fi
  info "Поиск IPv4-адресов для i.ytimg.com (nslookup + DoH)..."
  local ips_raw="${MENU_TMPDIR}/ytimg_ips.txt" best_ip="" best_t="999999" yip yres ycode yt
  mkdir -p "$MENU_TMPDIR" 2>/dev/null || true
  : > "$ips_raw"
  {
    {
      nslookup i.ytimg.com 1.1.1.1 2>/dev/null || true
      nslookup i.ytimg.com 8.8.8.8 2>/dev/null || true
      nslookup i.ytimg.com 2>/dev/null || true
      nslookup youtube.com 1.1.1.1 2>/dev/null || true
      nslookup youtube.com 8.8.8.8 2>/dev/null || true
      nslookup youtube.com 2>/dev/null || true
    } | awk '
      /^Server:/ { in_ans = 0; next }
      /^Name:/   { in_ans = 1; next }
      in_ans && /^Address/ {
        for (i = 1; i <= NF; i++) {
          if ($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) print $i
        }
      }
    '
    curl -4 -fsS --connect-timeout 3 --max-time 6 "https://dns.google/resolve?name=i.ytimg.com&type=A" 2>/dev/null | \
      grep -oE '"data"[[:space:]]*:[[:space:]]*"([0-9]{1,3}\.){3}[0-9]{1,3}"' | \
      grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' || true
    curl -4 -fsS --connect-timeout 3 --max-time 6 "https://dns.google/resolve?name=youtube.com&type=A" 2>/dev/null | \
      grep -oE '"data"[[:space:]]*:[[:space:]]*"([0-9]{1,3}\.){3}[0-9]{1,3}"' | \
      grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' || true
  } | grep -vE '^(127\.|0\.|192\.168\.|10\.|172\.1[6-9]\.|172\.2[0-9]\.|172\.3[0-1]\.)' | sort -u > "$ips_raw"
  if [ ! -s "$ips_raw" ]; then
    error "Не удалось получить IPv4-адреса для i.ytimg.com."
    return 1
  fi
  info "Проверка кандидатов по HTTPS + SNI (i.ytimg.com)..."
  while IFS= read -r yip || [ -n "$yip" ]; do
    [ -z "$yip" ] && continue
    yres=$(curl -4 -sS -o /dev/null -w '%{http_code} %{time_total}' \
      --connect-timeout 3 --max-time 6 \
      --resolve "i.ytimg.com:443:${yip}" "https://i.ytimg.com/" 2>/dev/null || true)
    ycode="${yres%% *}"
    yt="${yres##* }"
    case "$ycode" in
      2??|3??|401|403|404)
        printf '  %s[ OK ]%s %-16s HTTP %s (%ss)\n' "$GREEN" "$NC" "$yip" "$ycode" "$yt"
        if awk -v a="$yt" -v b="$best_t" 'BEGIN { exit !(a + 0 < b + 0) }'; then
          best_t="$yt"
          best_ip="$yip"
        fi
        ;;
      *)
        printf '  %s[DEAD]%s %-16s (%s)\n' "$RED" "$NC" "$yip" "${ycode:-000}"
        ;;
    esac
  done < "$ips_raw"
  if [ -z "$best_ip" ]; then
    warn "Живые IP для i.ytimg.com не найдены."
    return 1
  fi
  info "Лучший живой IP: ${best_ip} (${best_t}s)"
  if confirm_yes "Закрепить ${best_ip} для i.ytimg.com (и i1..i9) в /etc/hosts?"; then
    backup_file /etc/hosts || return 1
    if grep -q '# BEGIN nfqws-menu ytimg' /etc/hosts 2>/dev/null && grep -q '# END nfqws-menu ytimg' /etc/hosts 2>/dev/null; then
      sed -i '/# BEGIN nfqws-menu ytimg/,/# END nfqws-menu ytimg/d' /etc/hosts 2>/dev/null || true
    fi
    _ensure_trailing_newline /etc/hosts
    {
      echo "# BEGIN nfqws-menu ytimg"
      echo "${best_ip} i.ytimg.com i1.ytimg.com i2.ytimg.com i3.ytimg.com i4.ytimg.com i5.ytimg.com i6.ytimg.com i7.ytimg.com i8.ytimg.com i9.ytimg.com"
      echo "# END nfqws-menu ytimg"
    } >> /etc/hosts
    /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
    info "/etc/hosts обновлён, dnsmasq перезагружен!"
  fi
}

hosts_pick_insta() {
  if ! command -v curl >/dev/null 2>&1; then
    error "Требуется curl."
    return 1
  fi
  info "Поиск IPv4-адресов для Instagram (nslookup + DoH + известные пулы)..."
  local ig_raw="${MENU_TMPDIR}/insta_ips.txt" ig_best="" ig_best_t="999999" ig_cdn="" ig_cdn_t="999999" yip yres ycode yt dom
  mkdir -p "$MENU_TMPDIR" 2>/dev/null || true
  : > "$ig_raw"
  {
    {
      nslookup instagram.com 1.1.1.1 2>/dev/null || true
      nslookup instagram.com 8.8.8.8 2>/dev/null || true
      nslookup static.cdninstagram.com 1.1.1.1 2>/dev/null || true
      nslookup scontent.cdninstagram.com 1.1.1.1 2>/dev/null || true
    } | awk '
      /^Server:/ { in_ans = 0; next }
      /^Name:/   { in_ans = 1; next }
      in_ans && /^Address/ {
        for (i = 1; i <= NF; i++) {
          if ($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) print $i
        }
      }
    '
    for dom in instagram.com static.cdninstagram.com; do
      curl -4 -fsS --connect-timeout 3 --max-time 6 "https://dns.google/resolve?name=${dom}&type=A" 2>/dev/null | \
        grep -oE '"data"[[:space:]]*:[[:space:]]*"([0-9]{1,3}\.){3}[0-9]{1,3}"' | \
        grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' || true
    done
    printf '%s\n' 57.144.244.34 57.144.248.34 157.240.9.174 57.144.244.192 57.144.244.128 31.13.66.63 31.13.67.20
  } | grep -vE '^(127\.|0\.|192\.168\.|10\.|172\.1[6-9]\.|172\.2[0-9]\.|172\.3[0-1]\.)' | sort -u > "$ig_raw"

  info "Проверка кандидатов по HTTPS + SNI (instagram.com)..."
  while IFS= read -r yip || [ -n "$yip" ]; do
    [ -z "$yip" ] && continue
    yres=$(curl -4 -sS -o /dev/null -w '%{http_code} %{time_total}' \
      --connect-timeout 3 --max-time 6 \
      --resolve "instagram.com:443:${yip}" "https://instagram.com/" 2>/dev/null || true)
    ycode="${yres%% *}"
    yt="${yres##* }"
    case "$ycode" in
      2??|3??|401|403|404)
        printf '  %s[ OK ]%s %-16s HTTP %s (%ss)\n' "$GREEN" "$NC" "$yip" "$ycode" "$yt"
        if awk -v a="$yt" -v b="$ig_best_t" 'BEGIN { exit !(a + 0 < b + 0) }'; then
          ig_best_t="$yt"
          ig_best="$yip"
        fi
        ;;
      *)
        printf '  %s[DEAD]%s %-16s (%s)\n' "$RED" "$NC" "$yip" "${ycode:-000}"
        ;;
    esac
  done < "$ig_raw"
  if [ -z "$ig_best" ]; then
    warn "Живые IP для instagram.com не найдены (проверьте, что стратегия обхода TLS активна)."
    return 1
  fi
  info "Проверка CDN-кандидатов (static.cdninstagram.com)..."
  while IFS= read -r yip || [ -n "$yip" ]; do
    [ -z "$yip" ] && continue
    yres=$(curl -4 -sS -o /dev/null -w '%{http_code} %{time_total}' \
      --connect-timeout 3 --max-time 6 \
      --resolve "static.cdninstagram.com:443:${yip}" "https://static.cdninstagram.com/" 2>/dev/null || true)
    ycode="${yres%% *}"
    yt="${yres##* }"
    case "$ycode" in
      2??|3??|401|403|404)
        if awk -v a="$yt" -v b="$ig_cdn_t" 'BEGIN { exit !(a + 0 < b + 0) }'; then
          ig_cdn_t="$yt"
          ig_cdn="$yip"
        fi
        ;;
    esac
  done < "$ig_raw"
  [ -n "$ig_cdn" ] || { warn "CDN не ответил. hosts оставлен без изменений."; return 1; }
  info "Лучший IP: instagram.com=${ig_best} (${ig_best_t}s), CDN=${ig_cdn}"
  if confirm_yes "Закрепить ${ig_best} / ${ig_cdn} для Instagram и CDN в /etc/hosts?"; then
    backup_file /etc/hosts || return 1
    if grep -q '# BEGIN nfqws-menu instagram' /etc/hosts 2>/dev/null && grep -q '# END nfqws-menu instagram' /etc/hosts 2>/dev/null; then
      sed -i '/# BEGIN nfqws-menu instagram/,/# END nfqws-menu instagram/d' /etc/hosts 2>/dev/null || true
    fi
    _ensure_trailing_newline /etc/hosts
    {
      echo "# BEGIN nfqws-menu instagram"
      echo "${ig_best} instagram.com www.instagram.com graph.instagram.com i.instagram.com api.instagram.com"
      echo "${ig_cdn} static.cdninstagram.com scontent.cdninstagram.com scontent-hel3-1.cdninstagram.com static.xx.fbcdn.net scontent.xx.fbcdn.net fbcdn.net"
      echo "# END nfqws-menu instagram"
    } >> /etc/hosts
    /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
    info "/etc/hosts обновлён, dnsmasq перезагружен!"
  fi
}

menu_hosts() {
  local tmp_h="${MENU_TMPDIR}/hosts" sec_file="${MENU_TMPDIR}/hosts_sec" sel_file="${MENU_TMPDIR}/hosts_sel"
  info "Загрузка hosts..."
  if ! download_file "${RAW_BASE}/hosts" "$tmp_h"; then
    error "Не удалось скачать hosts."
    [ "${CLI_MODE:-0}" -eq 0 ] && pause
    return 1
  fi
  tr -d '\r' < "$tmp_h" > "${tmp_h}.lf"
  mv -f "${tmp_h}.lf" "$tmp_h"

  awk '/^#/ {
    name = $0
    sub(/^#+[ \t]*/, "", name)
    gsub(/[ \t]+$/, "", name)
    if (name != "") print name
  }' "$tmp_h" > "$sec_file"

  if [ ! -s "$sec_file" ]; then
    error "В файле hosts нет секций (#...)."
    [ "${CLI_MODE:-0}" -eq 0 ] && pause
    return 1
  fi

  while :; do
    echo
    printf '%s\n' "${BOLD}Какие записи добавить в /etc/hosts (можно через запятую или все)?${NC}"
    local i=1 sec all_num
    while IFS= read -r sec || [ -n "$sec" ]; do
      printf "  %d) #%s\n" "$i" "$sec"
      i=$((i + 1))
    done < "$sec_file"
    all_num=$i
    printf "  %d) Все\n" "$all_num"
    printf "  %s55) Подобрать живой IP для превью YouTube (i.ytimg.com)%s\n" "$CYAN" "$NC"
    printf "  %s56) Подобрать живой IP для Instagram (instagram.com / cdninstagram.com)%s\n" "$CYAN" "$NC"
    printf "  %s57) Удалить пин Instagram из /etc/hosts%s\n" "$DIM" "$NC"
    printf "  %s66) Удалить пин превью (i.ytimg.com) из /etc/hosts%s\n" "$DIM" "$NC"
    printf "  %s77) Проверить и удалить мёртвые (/etc/hosts)%s\n" "$YELLOW" "$NC"
    printf "  %s88) Удалить записи%s\n" "$RED" "$NC"
    printf "  %s99) Просмотреть записи%s\n" "$YELLOW" "$NC"
    echo "  0) ${LBL_BACK}"
    printf '%s\n' "${DIM}────────────────────────────────────────────────────────${NC}"
    read_menu "Выберите варианты [0]: " || return 0
    [ -z "$CHOICE" ] || [ "$CHOICE" = "0" ] || [ "$CHOICE" = "00" ] && return 0

    local c want_ytimg=0 want_insta=0 want_uninsta=0 want_unpin=0 want_clean=0 want_view=0 want_del=0 want_all=0 picked_nums="" _had_f=0
    case $- in *f*) _had_f=1 ;; esac
    set -f
    for c in $(printf '%s' "$CHOICE" | tr ',;' '  '); do
      case "$c" in
        55) want_ytimg=1 ;;
        56) want_insta=1 ;;
        57) want_uninsta=1 ;;
        66) want_unpin=1 ;;
        77) want_clean=1 ;;
        99) want_view=1 ;;
        88) want_del=1 ;;
        "$all_num") want_all=1 ;;
        *[!0-9]*|"") ;;
        *) picked_nums="${picked_nums} ${c}" ;;
      esac
    done
    [ "$_had_f" -eq 0 ] && set +f

    if [ "$want_ytimg" -eq 1 ]; then
      hosts_pick_ytimg || true
      pause
      continue
    fi

    if [ "$want_insta" -eq 1 ]; then
      hosts_pick_insta || true
      pause
      continue
    fi

    if [ "$want_uninsta" -eq 1 ]; then
      if grep -q '# BEGIN nfqws-menu instagram' /etc/hosts 2>/dev/null && grep -q '# END nfqws-menu instagram' /etc/hosts 2>/dev/null; then
        backup_file /etc/hosts
        sed -i '/# BEGIN nfqws-menu instagram/,/# END nfqws-menu instagram/d' /etc/hosts 2>/dev/null || true
        /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
        info "Пин Instagram удалён из /etc/hosts."
      else
        info "Пин Instagram в /etc/hosts не найден."
      fi
      pause
      continue
    fi

    if [ "$want_unpin" -eq 1 ]; then
      if grep -q '# BEGIN nfqws-menu ytimg' /etc/hosts 2>/dev/null && grep -q '# END nfqws-menu ytimg' /etc/hosts 2>/dev/null; then
        backup_file /etc/hosts
        sed -i '/# BEGIN nfqws-menu ytimg/,/# END nfqws-menu ytimg/d' /etc/hosts 2>/dev/null || true
        /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
        info "Пин превью (i.ytimg.com) удалён из /etc/hosts."
      else
        info "Пин превью в /etc/hosts не найден."
      fi
      pause
      continue
    fi

    if [ "$want_clean" -eq 1 ]; then
      hosts_cleanup_dead_openwrt || true
      pause
      continue
    fi

    if [ "$want_view" -eq 1 ]; then
      echo
      printf '%s\n' "${BOLD}${YELLOW}Текущие записи nfqws-menu в /etc/hosts:${NC}"
      if grep -q '# BEGIN nfqws-menu hosts' /etc/hosts 2>/dev/null && grep -q '# END nfqws-menu hosts' /etc/hosts 2>/dev/null; then
        sed -n '/# BEGIN nfqws-menu hosts/,/# END nfqws-menu hosts/p' /etc/hosts | \
          grep -v '^#' | grep -v '^[[:space:]]*$' | \
          awk '{printf "  %-40s -> %s\n", $2, $1}'
      else
        printf "  %s— записей нет —%s\n" "$DIM" "$NC"
      fi
      pause
      continue
    fi

    if [ "$want_del" -eq 1 ]; then
      backup_file /etc/hosts
      if grep -q '# BEGIN nfqws-menu hosts' /etc/hosts 2>/dev/null && grep -q '# END nfqws-menu hosts' /etc/hosts 2>/dev/null; then
        sed -i '/# BEGIN nfqws-menu hosts/,/# END nfqws-menu hosts/d' /etc/hosts 2>/dev/null || true
      fi
      /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
      info "Блок nfqws-menu удалён из /etc/hosts."
      pause
      continue
    fi

    if [ "$want_all" -eq 1 ]; then
      cp -f "$tmp_h" "$sel_file"
    else
      if [ -z "$picked_nums" ]; then
        warn "Ничего не выбрано."
        pause
        continue
      fi
      awk -v nums="$picked_nums" '
        BEGIN {
          n = split(nums, arr, " ")
          for (i = 1; i <= n; i++) if (arr[i] != "") want[arr[i] + 0] = 1
          sec = 0
        }
        /^#/ {
          name = $0
          sub(/^#+[ \t]*/, "", name)
          gsub(/[ \t]+$/, "", name)
          if (name != "") sec++
          if (want[sec]) print $0
          next
        }
        want[sec] && $0 !~ /^[[:space:]]*$/ { print $0 }
      ' "$tmp_h" > "$sel_file"
    fi

    if [ ! -s "$sel_file" ]; then
      warn "Выбранные секции пусты."
      pause
      continue
    fi

    local pairs_raw="${MENU_TMPDIR}/hosts_pairs.txt" pairs_alive="${MENU_TMPDIR}/hosts_alive.txt" pairs_uniq="${MENU_TMPDIR}/hosts_uniq.txt"
    awk '!/^[[:space:]]*(#|$)/ && NF >= 2 { print $1 "\t" $2 }' "$sel_file" > "$pairs_raw"
    if [ ! -s "$pairs_raw" ]; then
      warn "В выбранных секциях нет записей вида IP домен."
      pause
      continue
    fi

    : > "$pairs_alive"
    echo
    info "Проверка записей (HTTPS + SNI, не DNS)..."
    local ip domain alive_n=0 skip_n=0
    while IFS="$(printf '\t')" read -r ip domain || [ -n "$ip" ]; do
      [ -z "$ip" ] || [ -z "$domain" ] && continue
      if hosts_probe_alive "$ip" "$domain"; then
        alive_n=$((alive_n + 1))
        printf '  %sOK%s   %-40s → %s (%s)\n' "$GREEN" "$NC" "$domain" "$ip" "$HOSTS_PROBE_CODE"
        printf '%s\t%s\n' "$ip" "$domain" >> "$pairs_alive"
      else
        skip_n=$((skip_n + 1))
        printf '  %sSKIP%s %-40s → %s (%s)\n' "$DIM" "$NC" "$domain" "$ip" "${HOSTS_PROBE_CODE:-000}"
      fi
    done < "$pairs_raw"

    if [ ! -s "$pairs_alive" ]; then
      warn "Нет живых записей для добавления (пропущено: ${skip_n})."
      pause
      continue
    fi

    awk -F '\t' '!seen[$2]++ { print $1 " " $2 }' "$pairs_alive" > "$pairs_uniq"
    local cnt
    cnt=$(wc -l < "$pairs_uniq" | tr -d ' ')
    info "К добавлению: ${cnt} (живых пар: ${alive_n}, пропущено: ${skip_n})"
    confirm_yes "Добавить проверенные записи (${cnt}) в /etc/hosts?" || continue

    backup_file /etc/hosts
    if grep -q '# BEGIN nfqws-menu hosts' /etc/hosts 2>/dev/null && grep -q '# END nfqws-menu hosts' /etc/hosts 2>/dev/null; then
      sed -i '/# BEGIN nfqws-menu hosts/,/# END nfqws-menu hosts/d' /etc/hosts 2>/dev/null || true
    fi
    _ensure_trailing_newline /etc/hosts
    {
      echo "# BEGIN nfqws-menu hosts"
      cat "$pairs_uniq"
      echo "# END nfqws-menu hosts"
    } >> /etc/hosts
    /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
    info "/etc/hosts обновлён (записей: ${cnt}), dnsmasq перезагружен."
    pause
  done
}

# ---------------------------------------------------------------------------
# 10. Игровая стратегия (Game Filter для nfqws / nfqws2 / zapret2)
# ---------------------------------------------------------------------------
_gf_z2_strip_opt() {
  local raw="$1" flat globals rest
  flat=$(printf '%s' "$raw" | tr '\r\n' '  ' | sed 's/  */ /g; s/^ //; s/ $//')
  flat=$(printf '%s' "$flat" | sed -E 's/--blob=gf_(tls|game):[^[:space:]]+[[:space:]]*//g')
  globals=$(printf '%s' "$flat" | grep -oE -- '--(blob|writable|lua-init)=[^[:space:]]+|--ipcache-hostname' 2>/dev/null | tr '\n' ' ' || true)
  rest=$(printf '%s' "$flat" | sed -E 's/--(blob|writable|lua-init)=[^[:space:]]+[[:space:]]*//g; s/--ipcache-hostname[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  if [ -n "$rest" ]; then
    rest=$(printf '%s' "$rest" | awk '
      {
        n = split($0, arr, /[[:space:]]+--new([[:space:]]+|$)/)
        out = ""
        for (i = 1; i <= n; i++) {
          p = arr[i]
          gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
          if (p == "" || p ~ /--name=GameFilter_(TCP|UDP)/) continue
          out = (out == "" ? p : out " --new " p)
        }
        print out
      }')
  fi
  printf '%s' "${globals}${rest}" | sed 's/  */ /g; s/^ //; s/ $//'
}

_gf_toggle_zapret2() {
  local action="$1" cur_opt clean_opt cur_tcp cur_udp
  command -v uci >/dev/null 2>&1 || { error "Требуется OpenWrt (uci)."; return 1; }
  [ -n "$(uci -q get zapret2.config 2>/dev/null)" ] || { error "Секция zapret2.config не найдена."; return 1; }
  cur_opt=$(uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null || true)
  clean_opt=$(_gf_z2_strip_opt "$cur_opt")

  if [ "$action" = "off" ]; then
    uci_set_val "zapret2.config.NFQWS2_OPT" "$clean_opt" || return 1
    if [ -s "${MENU_DIR}/z2_gf_orig.ports" ]; then
      local GF_ORIG_TCP="" GF_ORIG_UDP=""
      . "${MENU_DIR}/z2_gf_orig.ports" 2>/dev/null || true
      [ -n "${GF_ORIG_TCP:-}" ] && uci_set_val "zapret2.config.NFQWS2_PORTS_TCP" "$GF_ORIG_TCP"
      [ -n "${GF_ORIG_UDP:-}" ] && uci_set_val "zapret2.config.NFQWS2_PORTS_UDP" "$GF_ORIG_UDP"
      rm -f "${MENU_DIR}/z2_gf_orig.ports" 2>/dev/null || true
    else
      cur_tcp=$(uci -q get zapret2.config.NFQWS2_PORTS_TCP 2>/dev/null | sed -E 's/,?1024-65535//g; s/^,//; s/,$//')
      cur_udp=$(uci -q get zapret2.config.NFQWS2_PORTS_UDP 2>/dev/null | sed -E 's/,?1024-65535//g; s/^,//; s/,$//')
      uci_set_val "zapret2.config.NFQWS2_PORTS_TCP" "${cur_tcp:-80,443}"
      uci_set_val "zapret2.config.NFQWS2_PORTS_UDP" "${cur_udp:-443}"
    fi
    uci commit zapret2 || return 1
    zapret2_apply_and_restart || return 1
    info "Game Filter для zapret2 выключен."
    return 0
  fi

  local fake_dir="/opt/zapret2/files/fake" list_dir="/opt/zapret2/ipset" b_tls b_quic gf_ipset
  mkdir -p "$fake_dir" "$list_dir" "${MENU_DIR}"
  b_tls="${fake_dir}/tls_clienthello_4pda_to.bin"
  b_quic="${fake_dir}/ACTIVE_GAME_UDP.bin"
  [ -s "$b_tls" ] || download_file "${FLOWSEAL_RAW}/bin/tls_clienthello_4pda_to.bin" "$b_tls" 2>/dev/null || download_file "${RAW_BASE}/strategies/blobs/tls_clienthello_4pda_to.bin" "$b_tls" 2>/dev/null || true
  [ -s "$b_quic" ] || download_file "${FLOWSEAL_RAW}/bin/ACTIVE_GAME_UDP.bin" "$b_quic" 2>/dev/null || true
  if [ ! -s "$b_quic" ]; then
    b_quic="${fake_dir}/quic_initial_4pda_to.bin"
    [ -s "$b_quic" ] || download_file "${FLOWSEAL_RAW}/bin/quic_initial_4pda_to.bin" "$b_quic" 2>/dev/null || download_file "${RAW_BASE}/strategies/blobs/quic_initial_4pda_to.bin" "$b_quic" 2>/dev/null || true
  fi
  [ -s "$b_tls" ] && [ -s "$b_quic" ] || { error "Не удалось загрузить blobs для Game Filter."; return 1; }

  if [ -s "${list_dir}/cust4.txt" ]; then
    gf_ipset="--ipset=${list_dir}/cust4.txt"
  else
    [ -f "${list_dir}/zapret-ip-user.txt" ] || : > "${list_dir}/zapret-ip-user.txt"
    gf_ipset="--ipset=${list_dir}/zapret-ip-user.txt"
  fi
  [ -f "${list_dir}/zapret-ip-exclude.txt" ] || : > "${list_dir}/zapret-ip-exclude.txt"

  cur_tcp=$(uci -q get zapret2.config.NFQWS2_PORTS_TCP 2>/dev/null || echo "80,443")
  cur_udp=$(uci -q get zapret2.config.NFQWS2_PORTS_UDP 2>/dev/null || echo "443")
  if [ ! -f "${MENU_DIR}/z2_gf_orig.ports" ]; then
    printf 'GF_ORIG_TCP="%s"\nGF_ORIG_UDP="%s"\n' "$cur_tcp" "$cur_udp" > "${MENU_DIR}/z2_gf_orig.ports"
  fi
  # Не допускаем пересечения интервалов в nftables (напр. 2053 и 1024-65535): оставляем порты <1024 + 1024-65535
  cur_tcp=$(printf '%s' "$cur_tcp" | tr ',' '\n' | awk '/^[0-9]+$/ && $1+0 < 1024 {printf "%s,", $1} END {print "1024-65535"}')
  cur_udp=$(printf '%s' "$cur_udp" | tr ',' '\n' | awk '/^[0-9]+$/ && $1+0 < 1024 {printf "%s,", $1} END {print "1024-65535"}')

  local gf_blobs gf_rules new_opt
  gf_blobs="--blob=gf_tls:@${b_tls} --blob=gf_game:@${b_quic}"
  gf_rules="--name=GameFilter_TCP --filter-tcp=1024-2052,2054-2082,2084-2086,2088-2095,2097-8442,8444-65535 ${gf_ipset} --ipset-exclude=${list_dir}/zapret-ip-exclude.txt --out-range=-n3 --payload=all --lua-desync=multisplit:pos=1:seqovl=568:seqovl_pattern=gf_tls:payload=all --new --name=GameFilter_UDP --filter-udp=1024-19293,19345-49999,50101-65535 ${gf_ipset} --ipset-exclude=${list_dir}/zapret-ip-exclude.txt --out-range=-n2 --payload=all --lua-desync=fake:blob=gf_game:repeats=12:payload=all"
  if [ -n "$clean_opt" ]; then
    new_opt="${gf_blobs} ${clean_opt} --new ${gf_rules}"
  else
    new_opt="${gf_blobs} ${gf_rules}"
  fi

  uci_set_val "zapret2.config.NFQWS2_PORTS_TCP" "$cur_tcp" || return 1
  uci_set_val "zapret2.config.NFQWS2_PORTS_UDP" "$cur_udp" || return 1
  uci_set_val "zapret2.config.NFQWS2_OPT" "$new_opt" || return 1
  uci commit zapret2 || return 1
  zapret2_apply_and_restart || return 1
  info "Game Filter для zapret2 включён (TCP/UDP 1024-65535)."
}

menu_gamefilter() {
  local engine="" conf="" init_s=""
  if [ -f /etc/nfqws2/nfqws2.conf ] && [ -x /etc/init.d/nfqws2-keenetic ]; then
    engine="nfqws2"; conf="/etc/nfqws2/nfqws2.conf"; init_s="/etc/init.d/nfqws2-keenetic"
  elif [ -f /etc/nfqws/nfqws.conf ] && [ -x /etc/init.d/nfqws-keenetic ]; then
    engine="nfqws1"; conf="/etc/nfqws/nfqws.conf"; init_s="/etc/init.d/nfqws-keenetic"
  elif zapret2_is_installed 2>/dev/null || [ -x /etc/init.d/zapret2 ]; then
    engine="zapret2"
  else
    error "Не найден ни nfqws, ни nfqws2, ни zapret2."
    [ "${CLI_MODE:-0}" -eq 0 ] && pause
    return 1
  fi

  while :; do
    local gf_status="выключен"
    if [ "$engine" = "zapret2" ]; then
      if uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null | grep -qE -- '--name=GameFilter_(TCP|UDP)'; then
        gf_status="${GREEN}включён${NC}"
      fi
    else
      grep -q '# BEGIN nfqws-menu GameFilter' "$conf" 2>/dev/null && gf_status="${GREEN}включён${NC}"
    fi

    echo
    printf '%s\n' "${BOLD}── ${LBL_M10} (${engine}) ──${NC}"
    printf "  Статус: %s\n\n" "$gf_status"
    echo "  1) Включить Game Filter (TCP/UDP 1024-65535)"
    echo "  2) Выключить Game Filter (вернуть стандартные порты)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        if [ "$engine" = "zapret2" ]; then
          _gf_toggle_zapret2 "on" || true
        else
          backup_file "$conf"
          if grep -q '# BEGIN nfqws-menu GameFilter' "$conf" 2>/dev/null && grep -q '# END nfqws-menu GameFilter' "$conf" 2>/dev/null; then
            sed -i '/# BEGIN nfqws-menu GameFilter/,/# END nfqws-menu GameFilter/d' "$conf"
          fi
          _trim_trailing_blank_lines "$conf"
          [ -s "$conf" ] && printf '\n' >> "$conf"
          if [ "$engine" = "nfqws2" ]; then
            mkdir -p /etc/nfqws2/blobs
            [ -s /etc/nfqws2/blobs/ACTIVE_GAME_UDP.bin ] || download_file "${FLOWSEAL_RAW}/bin/ACTIVE_GAME_UDP.bin" /etc/nfqws2/blobs/ACTIVE_GAME_UDP.bin 2>/dev/null || true
            local n2_gf_udp_blob="ACTIVE_GAME_UDP.bin"
            [ -s /etc/nfqws2/blobs/ACTIVE_GAME_UDP.bin ] || n2_gf_udp_blob="quic_initial_4pda_to.bin"
            cat >> "$conf" <<EOF
# BEGIN nfqws-menu GameFilter
NFQWS_BASE_ARGS="\${NFQWS_BASE_ARGS} --blob=gf_tls:@/etc/nfqws2/blobs/tls_clienthello_4pda_to.bin --blob=gf_game:@/etc/nfqws2/blobs/${n2_gf_udp_blob}"
NFQWS_ARGS_CUSTOM="\${NFQWS_ARGS_CUSTOM}
--new
--name=GameFilter_TCP
--filter-tcp=1024-2052,2054-2082,2084-2086,2088-2095,2097-8442,8444-65535
--ipset=/etc/nfqws2/lists/ipset.list
--ipset-exclude=/etc/nfqws2/lists/ipset_exclude.list
--out-range=-n3
--payload=all
--lua-desync=multisplit:pos=1:seqovl=568:seqovl_pattern=gf_tls:payload=all
--new
--name=GameFilter_UDP
--filter-udp=1024-19293,19345-49999,50101-65535
--ipset=/etc/nfqws2/lists/ipset.list
--ipset-exclude=/etc/nfqws2/lists/ipset_exclude.list
--out-range=-n2
--payload=all
--lua-desync=fake:blob=gf_game:repeats=12:payload=all"
TCP_PORTS=80,443,1024:65535
UDP_PORTS=443,1024:65535
# END nfqws-menu GameFilter
EOF
            if ! sync_blobs_and_lua_for_conf "$conf" "2"; then
              sed -i '/# BEGIN nfqws-menu GameFilter/,/# END nfqws-menu GameFilter/d' "$conf"
              _trim_trailing_blank_lines "$conf"
              error "Не удалось загрузить blobs или списки для Game Filter."
              pause
              continue
            fi
          else
            mkdir -p /etc/nfqws/blobs
            [ -s /etc/nfqws/blobs/ACTIVE_GAME_UDP.bin ] || download_file "${FLOWSEAL_RAW}/bin/ACTIVE_GAME_UDP.bin" /etc/nfqws/blobs/ACTIVE_GAME_UDP.bin 2>/dev/null || true
            local n1_gf_udp_blob="ACTIVE_GAME_UDP.bin"
            [ -s /etc/nfqws/blobs/ACTIVE_GAME_UDP.bin ] || n1_gf_udp_blob="quic_initial_4pda_to.bin"
            cat >> "$conf" <<EOF
# BEGIN nfqws-menu GameFilter
NFQWS_ARGS_CUSTOM="\${NFQWS_ARGS_CUSTOM}
--new
--filter-tcp=1024-2052,2054-2082,2084-2086,2088-2095,2097-8442,8444-65535
--ipset=/etc/nfqws/lists/ipset.list
--ipset-exclude=/etc/nfqws/lists/ipset_exclude.list
--dpi-desync=multisplit
--dpi-desync-split-pos=1
--dpi-desync-split-seqovl=568
--dpi-desync-split-seqovl-pattern=/etc/nfqws/blobs/tls_clienthello_4pda_to.bin
--new
--filter-udp=1024-19293,19345-49999,50101-65535
--ipset=/etc/nfqws/lists/ipset.list
--ipset-exclude=/etc/nfqws/lists/ipset_exclude.list
--dpi-desync=fake
--dpi-desync-repeats=12
--dpi-desync-fake-quic=/etc/nfqws/blobs/${n1_gf_udp_blob}"
TCP_PORTS=80,443,1024:65535
UDP_PORTS=443,1024:65535
# END nfqws-menu GameFilter
EOF
            if ! sync_blobs_and_lua_for_conf "$conf" "1"; then
              sed -i '/# BEGIN nfqws-menu GameFilter/,/# END nfqws-menu GameFilter/d' "$conf"
              _trim_trailing_blank_lines "$conf"
              error "Не удалось загрузить blobs или списки для Game Filter."
              pause
              continue
            fi
          fi
          if service_restart "$init_s"; then
            info "Game Filter включён (TCP/UDP 1024-65535), сервис перезапущен."
          else
            warn "Game Filter записан в конфиг, но перезапуск сервиса не удался."
          fi
        fi
        pause
        ;;
      2)
        if [ "$engine" = "zapret2" ]; then
          _gf_toggle_zapret2 "off" || true
        else
          backup_file "$conf"
          if grep -q '# BEGIN nfqws-menu GameFilter' "$conf" 2>/dev/null && grep -q '# END nfqws-menu GameFilter' "$conf" 2>/dev/null; then
            sed -i '/# BEGIN nfqws-menu GameFilter/,/# END nfqws-menu GameFilter/d' "$conf"
          fi
          _trim_trailing_blank_lines "$conf"
          if service_restart "$init_s"; then
            info "Game Filter выключен, восстановлены порты из стратегии."
          else
            warn "Game Filter удалён из конфига, но перезапуск сервиса не удался."
          fi
        fi
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 13. Проверка доступности и автоподбор стратегии
# ---------------------------------------------------------------------------
_http_code_ok() {
  case "$1" in
    2[0-9][0-9]|3[0-9][0-9]) return 0 ;;
    *) return 1 ;;
  esac
}

_diag_probe_url() {
  local label="$1" url="$2" res code t
  if command -v curl >/dev/null 2>&1; then
    res=$(curl -sI -A "Mozilla/5.0" --connect-timeout 3 --max-time 5 -o /dev/null -w '%{http_code} %{time_total}' "$url" 2>/dev/null || true)
    code="${res%% *}"
    t="${res##* }"
    [ -z "$code" ] && code="000"
    if _http_code_ok "$code"; then
      printf "  %-28s %sHTTP %s%s (%ss)\n" "$label" "$GREEN" "$code" "$NC" "$t"
      return 0
    else
      printf "  %-28s %sFAIL %s%s\n" "$label" "$RED" "$code" "$NC"
      return 1
    fi
  else
    if _http_get_stdout "$url" >/dev/null 2>&1; then
      printf "  %-28s %sOK%s\n" "$label" "$GREEN" "$NC"
      return 0
    else
      printf "  %-28s %sFAIL%s\n" "$label" "$RED" "$NC"
      return 1
    fi
  fi
}

diag_quick_check() {
  echo
  printf '%s\n' "${BOLD}── Состояние служб и NFQUEUE ──${NC}"
  refresh_nfqws_flags
  [ "$HAS_NFQWS1" -eq 1 ] && { nfqws_service_running 1 && info "nfqws (v1): запущен" || warn "nfqws (v1): остановлен"; }
  [ "$HAS_NFQWS2" -eq 1 ] && { nfqws_service_running 2 && info "nfqws2 (v2): запущен" || warn "nfqws2 (v2): остановлен"; }
  if zapret2_is_installed; then
    if zapret2_running; then
      info "zapret2 (nfqws2): запущен"
    else
      warn "zapret2 (nfqws2): остановлен"
    fi
  fi
  if pkg_is_installed "https-dns-proxy" || [ -x /etc/init.d/https-dns-proxy ]; then
    if pidof https-dns-proxy >/dev/null 2>&1; then
      local doh_st
      doh_st=$(doh_proxy_status)
      info "https-dns-proxy (DoH): запущен (${doh_st:-installed})"
    else
      warn "https-dns-proxy (DoH): остановлен"
    fi
  fi
  if check_nfqueue_kmods; then
    info "Модули NFQUEUE: OK"
  else
    warn "Модули NFQUEUE не обнаружены"
  fi
  echo
  printf '%s\n' "${BOLD}── Проверка доступности (HTTPS) ──${NC}"
  _diag_probe_url "YouTube" "https://www.youtube.com" || true
  _diag_probe_url "GoogleVideo (streams)" "https://redirector.googlevideo.com" || true
  _diag_probe_url "Discord" "https://discord.com" || true
  _diag_probe_url "Cloudflare" "https://www.cloudflare.com" || true
  _diag_probe_url "GitHub" "https://github.com" || true
}

_diag_build_url_file() {
  local mode="$1" out_file="$2" custom_input="${3:-}" d host
  : > "$out_file"
  case "$mode" in
    youtube)
      cat > "$out_file" <<'EOF'
YouTube Короткие ссылки (youtu.be)|https://youtu.be/
YouTube Основной сайт (youtube.com)|https://www.youtube.com/
YouTube Превью/Обложки (i.ytimg.com)|https://i.ytimg.com/
YouTube Превью 2 (i9.ytimg.com)|https://i9.ytimg.com/
YouTube Аватары/Иконки (yt3.ggpht.com)|https://yt3.ggpht.com/
YouTube Аватары 2 (yt4.ggpht.com)|https://yt4.ggpht.com/
YouTube Статика (yt3.googleusercontent)|https://yt3.googleusercontent.com/
YouTube API (youtubei.googleapis)|https://youtubei.googleapis.com/
YouTube Сигналы (signaler-pa)|https://signaler-pa.youtube.com/
YouTube Защита/Токены (jnn-pa)|https://jnn-pa.googleapis.com/
YouTube Манифест (manifest.googlevideo)|https://manifest.googlevideo.com/
YouTube Редиректор (redirector.googlevideo)|https://redirector.googlevideo.com/
YouTube Видео CDN #1 (rr4---sn-4g5e6nze)|https://rr4---sn-4g5e6nze.googlevideo.com/
YouTube Видео CDN #2 (rr4---sn-5go7yner)|https://rr4---sn-5go7yner.googlevideo.com/
YouTube Видео CDN #3 (rr4---sn-q4flrnsl)|https://rr4---sn-q4flrnsl.googlevideo.com/
YouTube Видео CDN #4 (rr5---sn-n8v7knez)|https://rr5---sn-n8v7knez.googlevideo.com/
YouTube Видео CDN #5 (rr2---sn-q4fl6ndl)|https://rr2---sn-q4fl6ndl.googlevideo.com/
YouTube Видео CDN #6 (rr1---sn-q4fl6n6y)|https://rr1---sn-q4fl6n6y.googlevideo.com/
YouTube Видео CDN #7 (rr1---sn-4axm-n8vs)|https://rr1---sn-4axm-n8vs.googlevideo.com/
YouTube Видео CDN #8 (rr14---sn-n8v7kn7r)|https://rr14---sn-n8v7kn7r.googlevideo.com/
EOF
      ;;
    domain)
      local _had_f=0
      case $- in *f*) _had_f=1 ;; esac
      set -f
      for d in $(printf '%s' "$custom_input" | tr ',;' '  '); do
        d=$(printf '%s' "$d" | tr -d ' \t\r\n')
        [ -z "$d" ] && continue
        host=$(printf '%s' "$d" | sed -E 's#^https?://##; s#/.*##')
        [ -z "$host" ] && continue
        printf 'Свой домен (%s)|https://%s/\n' "$host" "$host" >> "$out_file"
      done
      [ "$_had_f" -eq 0 ] && set +f
      ;;
    *)
      cat > "$out_file" <<'EOF'
YouTube Веб (www.youtube.com)|https://www.youtube.com/
YouTube Видео/Стримы (redirector.googlevideo)|https://redirector.googlevideo.com/
Discord Клиент/Веб (discord.com)|https://discord.com/
X / Twitter (x.com)|https://x.com/
Instagram (instagram.com)|https://instagram.com/
Facebook (facebook.com)|https://facebook.com/
RuTracker (rutracker.org)|https://rutracker.org/
Rutor (rutor.info)|https://rutor.info/
NNM-Club (nnmclub.to)|https://nnmclub.to/
NTC.party Форум (ntc.party)|https://ntc.party/
OpenWrt Сайт (openwrt.org)|https://openwrt.org/
OpenWrt Пакеты (downloads.openwrt.org)|https://downloads.openwrt.org/
GitHub Raw (raw.githubusercontent)|https://raw.githubusercontent.com/rock12/nfqws-menu-openwrt/openwrt-reliability/README.md
Google Play (play.google.com)|https://play.google.com/
RuTube (rutube.ru)|https://rutube.ru/
Filmix (filmix.my)|https://filmix.my/
CUB (cub.red)|https://cub.red/
Epidemz (epidemz.net.co)|https://epidemz.net.co/
AniTokyo (anitokyo.tv)|https://anitokyo.tv/
Ru-Board (forum.ru-board.com)|https://forum.ru-board.com/
Госуслуги (gosuslugi.ru)|https://www.gosuslugi.ru/
Налоговая (nalog.ru)|https://nalog.ru/
EOF
      ;;
  esac
}

_diag_check_one_url() {
  local label="$1" url="$2" ok_file="$3" detail_file="$4" verbose="$5" ok=0 cpid=""
  local status_file rc=0 code reason=""
  if command -v curl >/dev/null 2>&1; then
    status_file=$(mktemp "$MENU_TMPDIR/http.XXXXXX") || return 1
    trap '[ -n "$cpid" ] && kill "$cpid" 2>/dev/null || true; rm -f "$status_file" 2>/dev/null || true; exit 143' TERM INT HUP
    curl -sL --connect-timeout 4 --max-time 6 --speed-time 3 --speed-limit 1 \
       --range 0-65535 -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.0" \
       -o /dev/null -w '%{http_code}' "$url" > "$status_file" 2>/dev/null &
    cpid=$!
    wait "$cpid" || rc=$?
    trap - TERM INT HUP
    code=$(cat "$status_file")
    rm -f "$status_file"
    if [ "$rc" = 0 ] && _http_code_ok "$code"; then ok=1
    else reason=" ($(net_reason "$rc" "$code"))"; fi
  else
    _http_get_stdout "$url" >/dev/null 2>&1 && ok=1
  fi
  if [ "$ok" -eq 1 ]; then
    printf '1\n' >> "$ok_file"
    printf 'OK|%s\n' "$label" >> "$detail_file"
    [ "$verbose" -eq 1 ] && printf '  %s[ OK ]%s %s\n' "$GREEN" "$NC" "$label"
  else
    printf 'FAIL|%s%s\n' "$label" "$reason" >> "$detail_file"
    [ "$verbose" -eq 1 ] && printf '  %s[FAIL]%s %s%s\n' "$RED" "$NC" "$label" "$reason"
  fi
}

_diag_check_urls_file() {
  local url_file="$1" verbose="${2:-0}" parallel=6 run=0
  local ok_file="${MENU_TMPDIR}/diag_ok.$$" detail_file="${MENU_TMPDIR}/diag_last_detail.txt" label link
  : > "$ok_file"
  : > "$detail_file"
  DIAG_LAST_TOTAL=$(wc -l < "$url_file" 2>/dev/null | tr -d ' ')
  [ -z "$DIAG_LAST_TOTAL" ] && DIAG_LAST_TOTAL=0

  _DIAG_BG_PIDS=""
  while IFS='|' read -r label link || [ -n "$label" ]; do
    [ -z "$label" ] || [ -z "$link" ] && continue
    _diag_check_one_url "$label" "$link" "$ok_file" "$detail_file" "$verbose" &
    _DIAG_BG_PIDS="${_DIAG_BG_PIDS} $!"
    run=$((run + 1))
    if [ "$run" -ge "$parallel" ]; then
      wait
      _DIAG_BG_PIDS=""
      run=0
    fi
  done < "$url_file"
  wait
  _DIAG_BG_PIDS=""

  DIAG_LAST_OK=$(wc -l < "$ok_file" 2>/dev/null | tr -d ' ')
  [ -z "$DIAG_LAST_OK" ] && DIAG_LAST_OK=0
  rm -f "$ok_file" 2>/dev/null || true
}

_diag_print_detail_file() {
  local detail_file="$1" st lbl
  [ -s "$detail_file" ] || return 0
  sort "$detail_file" | while IFS='|' read -r st lbl; do
    if [ "$st" = "OK" ]; then
      printf '  %s[ OK ]%s %s\n' "$GREEN" "$NC" "$lbl"
    else
      printf '  %s[FAIL]%s %s\n' "$RED" "$NC" "$lbl"
    fi
  done
}

diag_test_current() {
  local url_file="${MENU_TMPDIR}/diag_cur_urls.txt"
  echo
  printf '%s\n' "${BOLD}── Тест текущей конфигурации (полный список сайтов) ──${NC}"
  _diag_build_url_file "full" "$url_file"
  _diag_check_urls_file "$url_file" 1
  printf "\n  %sИтого (общий список): %d/%d%s\n" "$BOLD" "$DIAG_LAST_OK" "$DIAG_LAST_TOTAL" "$NC"

  echo
  printf '%s\n' "${BOLD}── Тест YouTube + CDN (googlevideo) ──${NC}"
  _diag_build_url_file "youtube" "$url_file"
  _diag_check_urls_file "$url_file" 1
  printf "\n  %sИтого (YouTube + CDN): %d/%d%s\n" "$BOLD" "$DIAG_LAST_OK" "$DIAG_LAST_TOTAL" "$NC"
}

_diag_bench_zapret2() {
  local mode="${1:-full}" url_file="$2"
  command -v uci >/dev/null 2>&1 || { error "Команда uci не найдена."; return 1; }
  info "Получение списка стратегий Flowseal/zapret-discord-youtube..."
  local bat_list_file="${MENU_TMPDIR}/flowseal_bench_bats.txt"
  _zapret2_fetch_bat_list "$bat_list_file"
  [ ! -s "$bat_list_file" ] && { error "Список стратегий Flowseal пуст."; return 1; }

  local total
  total=$(wc -l < "$url_file" 2>/dev/null | tr -d ' ')
  echo
  warn "Автоподбор (${mode}, доменов: ${total}) по очереди адаптирует каждую стратегию Flowseal (.bat), перезапустит zapret2 и проверит доступность."
  confirm_no "Начать автоподбор для zapret2?" || return 0

  local orig_tcp pending gf_on=0
  pending=$(uci -q changes zapret2) || return 1
  [ -z "$pending" ] || { error "Завершите изменения zapret2 в LuCI."; return 1; }
  backup_file /etc/config/zapret2 && cp /etc/config/zapret2 "$MENU_TMPDIR/bench.before" || return 1
  orig_tcp=$(uci -q get zapret2.config.NFQWS2_PORTS_TCP 2>/dev/null || true)
  printf '%s' "$orig_tcp" | grep -q '1024' && gf_on=1

  local tmp_blobs="${MENU_TMPDIR}/flowseal_blobs.lua"
  download_file "${FLOWSEAL_RAW}/lua/blobs.lua" "$tmp_blobs" 2>/dev/null || : > "$tmp_blobs"

  local res_file="${MENU_TMPDIR}/bench_z2_results.txt"
  : > "$res_file"

  _bench_z2_restore() {
    pending=$(uci -q changes zapret2) || return 1
    [ -z "$pending" ] || { error "Проверьте изменения UCI перед восстановлением."; return 1; }
    atomic_copy "$MENU_TMPDIR/bench.before" /etc/config/zapret2 600 && zapret2_apply_and_restart
  }
  _bench_z2_trap() {
    trap - INT TERM HUP
    _diag_kill_bg
    _bench_z2_restore
    exit 130
  }
  trap '_bench_z2_trap' INT TERM HUP

  info "Контрольный тест (zapret2 остановлен)..."
  [ -x /etc/init.d/zapret2 ] && /etc/init.d/zapret2 stop >/dev/null 2>&1 || true
  _diag_check_urls_file "$url_file" 0
  local ctrl_ok="$DIAG_LAST_OK"
  info "Без обхода DPI: ${ctrl_ok}/${total}"

  local bat enc_name tmp_bat score best_score=-1 best_strat="" best_bat="" idx=0 rc=0
  while IFS= read -r bat || [ -n "$bat" ]; do
    [ -z "$bat" ] && continue
    idx=$((idx + 1))
    enc_name=$(_z2_url_encode_name "$bat")
    tmp_bat="${MENU_TMPDIR}/bench_z2_${idx}.bat"
    printf '%s' "${CYAN}[*] Тест: ${bat} ... ${NC}"
    if ! download_file "${FLOWSEAL_RAW}/${enc_name}" "$tmp_bat" 2>/dev/null; then
      echo "${RED}download fail${NC}"
      continue
    fi
    tr -d '\r' < "$tmp_bat" > "${tmp_bat}.lf" && mv -f "${tmp_bat}.lf" "$tmp_bat"
    _zapret2_apply_flowseal_bat "$tmp_bat" "$tmp_blobs" "$gf_on" 1
    rc=$?
    if [ "$rc" -eq 2 ]; then
      echo "${RED}init fail${NC}"
      continue
    elif [ "$rc" -ne 0 ]; then
      echo "${YELLOW}Стратегия не применена${NC}"
      continue
    fi
    sleep 2

    _diag_check_urls_file "$url_file" 0
    score="$DIAG_LAST_OK"
    if [ "$score" -gt "$ctrl_ok" ]; then
      printf '%s%d/%d%s\n' "$GREEN" "$score" "$total" "$NC"
    elif [ "$score" -eq "$ctrl_ok" ]; then
      printf '%s%d/%d%s\n' "$YELLOW" "$score" "$total" "$NC"
    else
      printf '%s%d/%d%s\n' "$RED" "$score" "$total" "$NC"
    fi
    printf "%d|%s|%s|%d/%d\n" "$score" "$bat" "$tmp_bat" "$score" "$total" >> "$res_file"
    if [ "$score" -gt "$best_score" ]; then
      best_score="$score"
      best_strat="$bat"
      best_bat="$tmp_bat"
      cp -f "${MENU_TMPDIR}/diag_last_detail.txt" "${MENU_TMPDIR}/diag_best_detail.txt" 2>/dev/null || true
    fi
  done < "$bat_list_file"

  echo
  if [ "$best_score" -gt 0 ] && [ -n "$best_strat" ]; then
    printf '%s\n' "${BOLD}── Итоги автоподбора zapret2 (без обхода: ${ctrl_ok}/${total}, лучшая: ${best_strat}) ──${NC}"
  else
    printf '%s\n' "${BOLD}── Итоги автоподбора zapret2 (подходящая стратегия не найдена) ──${NC}"
  fi
  sort -t'|' -k1,1nr "$res_file" | head -n 10 | awk -F'|' '{printf "  %-34s %s\n", $2, $4}'
  if [ "$best_score" -gt 0 ] && [ -s "${MENU_TMPDIR}/diag_best_detail.txt" ]; then
    echo
    printf '%s\n' "${BOLD}── Что именно пробивает лучшая стратегия (${best_strat}: ${best_score}/${total}) ──${NC}"
    _diag_print_detail_file "${MENU_TMPDIR}/diag_best_detail.txt"
  fi
  echo
  if [ "$best_score" -gt 0 ] && [ -n "$best_strat" ] && confirm_yes "Оставить лучшую стратегию (${best_strat}: ${best_score}/${total})?"; then
    _zapret2_apply_flowseal_bat "$best_bat" "$tmp_blobs" "$gf_on" 1 || {
      error "Не удалось применить победителя. Восстанавливаю zapret2."
      _bench_z2_restore || error "Проверьте восстановление zapret2."
      trap '_on_signal' INT TERM HUP
      return 1
    }
    rm -f "${MENU_DIR}/z2_yt_orig.opt" "${MENU_DIR}/z2_yt_mode" "${MENU_DIR}/z2_yt_observe" "${MENU_DIR}/z2_yt_watchdog" 2>/dev/null || true
    info "Применена стратегия zapret2: ${best_strat}"
  else
    [ "$best_score" -le 0 ] && warn "Ни одна стратегия не прошла проверку."
    _bench_z2_restore && info "Восстановлен исходный конфиг zapret2." || error "Проверьте восстановление zapret2."
  fi
  trap '_on_signal' INT TERM HUP
}

diag_auto_benchmark() {
  local mode="${1:-full}" custom_input=""
  local url_file="${MENU_TMPDIR}/diag_bench_urls.txt"
  if [ "$mode" = "domain" ]; then
    read_menu "Введите один или несколько доменов через пробел (например: x.com rutracker.org): " || return 0
    custom_input="$CHOICE"
    [ -z "$custom_input" ] && return 0
  fi
  _diag_build_url_file "$mode" "$url_file" "$custom_input"
  if [ ! -s "$url_file" ]; then
    warn "Список доменов для теста пуст."
    return 1
  fi

  refresh_nfqws_flags
  local has_nfqws=0 has_z2=0
  [ "$HAS_NFQWS1" -eq 1 ] || [ "$HAS_NFQWS2" -eq 1 ] && has_nfqws=1
  zapret2_is_installed && has_z2=1

  if [ "$has_nfqws" -eq 0 ] && [ "$has_z2" -eq 0 ]; then
    error "Не установлены ни nfqws/nfqws2, ни zapret2."
    return 1
  elif [ "$has_nfqws" -eq 0 ] && [ "$has_z2" -eq 1 ]; then
    _diag_bench_zapret2 "$mode" "$url_file"
    return $?
  elif [ "$has_nfqws" -eq 1 ] && [ "$has_z2" -eq 1 ]; then
    echo
    printf '%s\n' "${BOLD}── Выберите движок для автоподбора ──${NC}"
    echo "  1) NFQWS / NFQWS2 (nfqws-keenetic)"
    echo "  2) zapret2 (стратегии Flowseal)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1) ;;
      2) _diag_bench_zapret2 "$mode" "$url_file"; return $? ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; return 1 ;;
    esac
  fi

  pick_nfqws_ver || return 0
  local ver="$NFQWS_VER" conf init_s old_isp="" list s tmp_conf res_file had_rkn=0
  conf=$(nfqws_conf_path "$ver")
  init_s=$(nfqws_init_path "$ver")
  [ -f "$conf" ] && grep -q "rkn.list" "$conf" 2>/dev/null && had_rkn=1
  [ -f "$conf" ] && old_isp=$(grep -E '^ISP_INTERFACE=' "$conf" 2>/dev/null | head -1 | cut -d= -f2- | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  [ -z "$old_isp" ] && old_isp=$(detect_isp_interface)

  info "Загрузка списка стратегий для nfqws${ver}..."
  list=$(list_strategies "$ver")
  [ -z "$list" ] && { error "Список стратегий пуст."; return 1; }

  local total
  total=$(wc -l < "$url_file" 2>/dev/null | tr -d ' ')
  echo
  warn "Автоподбор (${mode}, доменов: ${total}) по очереди применит каждую стратегию, перезапустит nfqws${ver} и проверит доступность."
  confirm_no "Начать автоподбор?" || return 0

  [ -n "$old_isp" ] || { error "Не определён WAN OpenWrt."; return 1; }
  backup_file "$conf" || return 1
  local orig_bak="${MENU_TMPDIR}/orig_bench.conf" orig_existed=0
  [ -f "$conf" ] && { cp -f "$conf" "$orig_bak" || return 1; orig_existed=1; }
  res_file="${MENU_TMPDIR}/bench_results.txt"
  : > "$res_file"

  _bench_restore() {
    if [ "$orig_existed" -eq 1 ] && [ -f "$orig_bak" ] && [ -n "$conf" ]; then
      cp -f "$orig_bak" "$conf" 2>/dev/null || true
      service_restart "$init_s" >/dev/null 2>&1 || true
    elif [ "$orig_existed" -eq 0 ] && [ -n "$conf" ]; then
      rm -f "$conf" 2>/dev/null || true
      service_restart "$init_s" >/dev/null 2>&1 || true
    fi
  }
  _bench_restore_trap() {
    trap - INT TERM HUP
    _diag_kill_bg
    _bench_restore
    exit 130
  }
  trap '_bench_restore_trap' INT TERM HUP

  info "Контрольный тест (nfqws${ver} остановлен)..."
  [ -x "$init_s" ] && "$init_s" stop >/dev/null 2>&1 || true
  _diag_check_urls_file "$url_file" 0
  local ctrl_ok="$DIAG_LAST_OK"
  info "Без обхода DPI: ${ctrl_ok}/${total}"

  local score best_score=-1 best_strat="" ipv6_val=0
  if [ -n "$old_isp" ] && iface_has_global_ipv6 "$old_isp"; then
    ipv6_val=1
  fi
  local best_conf="${MENU_TMPDIR}/bench_best.conf"
  tmp_conf="${MENU_TMPDIR}/bench_cand.conf"
  for s in $list; do
    printf '%s' "${CYAN}[*] Тест: ${s} ... ${NC}"
    if ! load_strategy "$ver" "$s" "$tmp_conf"; then
      warn "Пропуск $s: загрузка или проверка не пройдена."
      continue
    fi
    set_conf_var "$tmp_conf" ISP_INTERFACE "$old_isp" 1 &&
      set_conf_var "$tmp_conf" IPV6_ENABLED "$ipv6_val" 0 &&
      keep_openwrt_settings "$orig_bak" "$tmp_conf" &&
      sync_blobs_and_lua_for_conf "$tmp_conf" "$ver" &&
      strategy_check "$ver" "$tmp_conf" 1 &&
      atomic_copy "$tmp_conf" "$conf" 600 && restart_checked "$init_s" "$ver" || {
        warn "Не запущена стратегия $s, результат не учитывается."
        continue
      }
    sleep 2

    _diag_check_urls_file "$url_file" 0
    score="$DIAG_LAST_OK"
    if [ "$score" -gt "$ctrl_ok" ]; then
      printf '%s%d/%d%s\n' "$GREEN" "$score" "$total" "$NC"
    elif [ "$score" -eq "$ctrl_ok" ]; then
      printf '%s%d/%d%s\n' "$YELLOW" "$score" "$total" "$NC"
    else
      printf '%s%d/%d%s\n' "$RED" "$score" "$total" "$NC"
    fi
    printf "%d|%s|%d/%d\n" "$score" "$s" "$score" "$total" >> "$res_file"
    if [ "$score" -gt "$best_score" ]; then
      atomic_copy "$tmp_conf" "$best_conf" 600 || continue
      best_score="$score"
      best_strat="$s"
      cp -f "${MENU_TMPDIR}/diag_last_detail.txt" "${MENU_TMPDIR}/diag_best_detail.txt" 2>/dev/null || true
    fi
  done

  echo
  if [ "$best_score" -gt 0 ] && [ -n "$best_strat" ]; then
    printf '%s\n' "${BOLD}── Итоги автоподбора (без обхода: ${ctrl_ok}/${total}, лучшая: ${best_strat}) ──${NC}"
  else
    printf '%s\n' "${BOLD}── Итоги автоподбора (подходящая стратегия не найдена) ──${NC}"
  fi
  sort -t'|' -k1,1nr "$res_file" | head -n 10 | awk -F'|' '{printf "  %-28s %s\n", $2, $3}'
  if [ "$best_score" -gt 0 ] && [ -s "${MENU_TMPDIR}/diag_best_detail.txt" ]; then
    echo
    printf '%s\n' "${BOLD}── Что именно пробивает лучшая стратегия (${best_strat}: ${best_score}/${total}) ──${NC}"
    _diag_print_detail_file "${MENU_TMPDIR}/diag_best_detail.txt"
  fi
  echo
  if [ "$best_score" -gt 0 ] && [ -n "$best_strat" ] && [ -f "$best_conf" ] && confirm_yes "Оставить лучшую стратегию (${best_strat}: ${best_score}/${total})?"; then
    if [ "$had_rkn" -eq 1 ]; then
      local ldir rkn_p
      ldir=$(nfqws_lists_dir "$ver")
      rkn_p="${ldir}/rkn.list"
      if [ -f "$rkn_p" ] && ! grep -q "rkn.list" "$best_conf" 2>/dev/null; then
        if grep -qE '^MODE_LIST="' "$best_conf" 2>/dev/null; then
          sed -i "s|^MODE_LIST=\"|MODE_LIST=\"--hostlist=${rkn_p} |" "$best_conf" 2>/dev/null || true
          grep -q "rkn.list" "$best_conf" 2>/dev/null && info "Восстановлена привязка rkn.list в MODE_LIST."
        fi
      fi
    fi
    sync_blobs_and_lua_for_conf "$best_conf" "$ver" &&
      strategy_check "$ver" "$best_conf" 1 &&
      atomic_copy "$best_conf" "$conf" 600 && restart_checked "$init_s" "$ver" || {
      error "Не удалось применить победителя. Возвращаю исходный конфиг."
      _bench_restore
      trap '_on_signal' INT TERM HUP
      return 1
    }
    info "Применена стратегия: ${best_strat}"
  elif [ "$orig_existed" -eq 1 ] && [ -f "$orig_bak" ]; then
    [ "$best_score" -le 0 ] && warn "Ни одна стратегия не прошла проверку."
    atomic_copy "$orig_bak" "$conf" 600 && service_restart "$init_s" &&
      info "Восстановлен исходный конфиг." || error "Проверьте восстановление $conf."
  elif [ "$orig_existed" -eq 0 ] && [ -n "$conf" ]; then
    [ "$best_score" -le 0 ] && warn "Ни одна стратегия не прошла проверку."
    rm -f "$conf" 2>/dev/null || true
    service_restart "$init_s"
    info "Удалён временный конфиг."
  fi
  trap '_on_signal' INT TERM HUP
}

# Read-only network diagnostics. No service or firewall changes.
net_reason() {
  case "$1" in
    0) echo "HTTP $2" ;;
    5|6) echo DNS ;;
    7) echo TCP ;;
    28) echo TIMEOUT ;;
    35) echo TLS ;;
    51|60|77) echo 'TLS/CA — проверьте дату и сертификаты' ;;
    18|56) echo 'обрыв передачи' ;;
    *) echo "curl $1" ;;
  esac
}

net_probe() {
  local family="$1" result rc=0 code
  result=$(curl -q "-$family" -s --noproxy '*' --connect-timeout 4 --max-time 8 \
    -o /dev/null -w '%{http_code} %{time_namelookup} %{time_connect} %{time_appconnect} %{time_total} %{size_download}' \
    https://openwrt.org/ 2>/dev/null) || rc=$?
  code=${result%% *}
  printf 'IPv%s  ' "$family"
  if [ "$rc" = 0 ] && _http_code_ok "$code"; then printf '[OK] '; else printf '[!] '; fi
  net_reason "$rc" "$code"
  printf '%s\n' "$result" | LC_ALL=C awk '
    function ms(t,start) {return t>0 && t>=start ? sprintf("%.0f",1000*(t-start)) : "-"}
    NF==6 {printf "  DNS %s  TCP %s  TLS %s  всего %s мс | %.0f B\n",
      ms($2,0),ms($3,$2),ms($4,$3),ms($5,0),$6}'
}

net_report() {
  local family route dev mtu ping_result
  printf '=== %s | openwrt.org ===\n' "$(date '+%Y-%m-%d %H:%M:%S %z')"
  dashboard_resources
  [ ! -r /proc/loadavg ] || awk '{print " Load 1/5/15 min  " $1, $2, $3}' /proc/loadavg
  if command -v nslookup >/dev/null 2>&1 && command -v timeout >/dev/null 2>&1; then
    if timeout 6 nslookup openwrt.org >/dev/null 2>&1; then echo 'DNS (nslookup) OK'
    else echo '[!] nslookup не подтвердил ответ DNS'; fi
  fi
  for family in 4 6; do
    if command -v ip >/dev/null 2>&1; then
      route=$(ip "-$family" route show default 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="dev"){print $(i+1);exit}}')
      case "$route" in
        ''|*[!A-Za-z0-9_.:-]*) echo "IPv$family  основной маршрут не найден" ;;
        *) dev=$route
           mtu=$(cat "/sys/class/net/$dev/mtu" 2>/dev/null || echo '?')
           echo "IPv$family  $dev · MTU $mtu" ;;
      esac
    fi
    if command -v curl >/dev/null 2>&1; then net_probe "$family"
    else echo "IPv$family  для замеров HTTPS нужен curl"; fi
  done
  if command -v ping >/dev/null 2>&1; then
    ping_result=$(LC_ALL=C ping -c 3 -w 6 openwrt.org 2>/dev/null | grep -E 'packet loss|^rtt|^round-trip' || true)
    printf 'ICMP  %s\n' "${ping_result:-нет данных}"
  fi
  echo 'Потери ICMP возможны и при работающем HTTPS.'
}

net_run() {
  local space_label="свободно" tmp="$MENU_TMPDIR/network.txt" history=/tmp/nfqws-network.log
  info "Проверяю openwrt.org. Настройки и службы останутся без изменений."
  net_report > "$tmp" || return 1
  cat "$tmp"
  if [ -f "$history" ] && [ ! -L "$history" ]; then
    awk '/^=== / {n++} n>0 && n<5 {print} n==5 {exit}' "$history" >> "$tmp" || return 1
  fi
  atomic_copy "$tmp" "$history" 600 || warn "История не сохранена."
}

net_history() {
  local history=/tmp/nfqws-network.log
  if [ -f "$history" ] && [ ! -L "$history" ]; then cat "$history"
  else info "Пока нет замеров. Запустите 13 → 6."; fi
}

_yt_ensure_dnsmasq_confdir() {
  mkdir -p /etc/dnsmasq.d
  if command -v uci >/dev/null 2>&1; then
    if ! uci -q get dhcp.@dnsmasq[0].confdir 2>/dev/null | grep -q '/etc/dnsmasq.d'; then
      uci add_list "dhcp.@dnsmasq[0].confdir=/etc/dnsmasq.d" 2>/dev/null || true
      uci commit dhcp 2>/dev/null || true
    fi
  fi
}

_z2_strip_yt_observe_opt() {
  local raw="$1" flat globals rest
  flat=$(printf '%s' "$raw" | tr '\r\n' '  ' | sed 's/  */ /g; s/^ //; s/ $//')
  flat=$(printf '%s' "$flat" | sed -E 's|--writable=/tmp/nfqws2-yt-observe[[:space:]]*||g; s|--lua-init=yt_cdn_[^[:space:]]+[[:space:]]*||g; s|--lua-init=@/opt/zapret2/lua/yt-cdn-observe\.lua[[:space:]]*||g; s/--payload=all[[:space:]]+--in-range=a[[:space:]]+--lua-desync=yt_cdn_observe([[:space:]]+(--payload=|--in-range=x|--new|$))/\1/g; s/--in-range=a[[:space:]]+--lua-desync=yt_cdn_observe[[:space:]]*//g; s/  */ /g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  globals=$(printf '%s' "$flat" | grep -oE -- '--(blob|writable|lua-init)=[^[:space:]]+|--ipcache-hostname' 2>/dev/null | tr '\n' ' ' || true)
  rest=$(printf '%s' "$flat" | sed -E 's/--(blob|writable|lua-init)=[^[:space:]]+[[:space:]]*//g; s/--ipcache-hostname[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  if [ -n "$rest" ]; then
    rest=$(printf '%s' "$rest" | awk '
      {
        gsub(/[[:space:]]+--new([[:space:]]+|$)/, "\n")
        n = split($0, parts, "\n")
        out = ""
        for (i = 1; i <= n; i++) {
          p = parts[i]
          gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
          if (p == "" || p ~ /--name=yt-cdn-observe/ || p ~ /youtube-cdn-ip\.list/) continue
          if (p ~ /--lua-desync=yt_cdn_observe/) {
            gsub(/--payload=all[[:space:]]+--in-range=a[[:space:]]+--lua-desync=yt_cdn_observe(:[^[:space:]]+)?[[:space:]]*/, "", p)
            gsub(/--in-range=a[[:space:]]+--lua-desync=yt_cdn_observe(:[^[:space:]]+)?[[:space:]]*/, "", p)
            gsub(/--lua-desync=yt_cdn_observe(:[^[:space:]]+)?[[:space:]]*/, "", p)
            gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
            if (p == "") continue
          }
          out = (out != "") ? (out " --new " p) : p
        }
        print out
      }
    ')
  fi
  printf '%s' "${globals}${rest}" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'
}

_z2_add_yt_observe_opt() {
  local clean globals rest obs_init obs_hook obs_prof
  clean=$(_z2_strip_yt_observe_opt "$1")
  globals=$(printf '%s' "$clean" | grep -oE -- '--(blob|writable|lua-init)=[^[:space:]]+|--ipcache-hostname' 2>/dev/null | tr '\n' ' ' || true)
  rest=$(printf '%s' "$clean" | sed -E 's/--(blob|writable|lua-init)=[^[:space:]]+[[:space:]]*//g; s/--ipcache-hostname[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  obs_init="--writable=/tmp/nfqws2-yt-observe --lua-init=yt_cdn_observe_mode='log_add' --lua-init=yt_cdn_list_path='/opt/zapret2/ipset/youtube-cdn-ip.list' --lua-init=@/opt/zapret2/lua/yt-cdn-observe.lua"
  obs_hook="--in-range=a --lua-desync=yt_cdn_observe"
  if printf '%s' "$rest" | grep -q 'googlevideo\.com'; then
    rest=$(printf '%s' "$rest" | awk -v hook="$obs_hook" '
      {
        gsub(/[[:space:]]+--new([[:space:]]+|$)/, "\n")
        n = split($0, parts, "\n")
        out = ""
        done = 0
        for (i = 1; i <= n; i++) {
          p = parts[i]
          gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
          if (p == "") continue
          if (!done && p ~ /googlevideo\.com/ && p ~ /--filter-tcp=443/) {
            if (p ~ /--payload=all/) sub(/--payload=all/, "--payload=all " hook, p)
            else if (p ~ /--in-range=/) sub(/--in-range=/, "--payload=all " hook " --in-range=", p)
            else if (p ~ /--payload=tls_client_hello/) sub(/--payload=tls_client_hello/, "--payload=all " hook " --payload=tls_client_hello", p)
            else p = p " --payload=all " hook
            done = 1
          }
          out = (out != "") ? (out " --new " p) : p
        }
        print out
      }
    ')
    printf '%s' "${obs_init} ${globals}${rest}" | sed 's/  */ /g; s/^ //; s/ $//'
  else
    obs_prof="--filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com --payload=all ${obs_hook} --in-range=a --out-range=a --lua-desync=wssize_fixer:wsize=1:scale=1 --in-range=x --out-range=a --payload=tls_client_hello --lua-desync=multidisorder:pos=midsld"
    if [ -n "$rest" ]; then
      printf '%s' "${obs_init} ${globals}${obs_prof} --new ${rest}" | sed 's/  */ /g; s/^ //; s/ $//'
    else
      printf '%s' "${obs_init} ${globals}${obs_prof}" | sed 's/  */ /g; s/^ //; s/ $//'
    fi
  fi
}

_z2_strip_yt_watchdog_opt() {
  local raw="$1" flat globals rest
  flat=$(printf '%s' "$raw" | tr '\r\n' '  ' | sed 's/  */ /g; s/^ //; s/ $//')
  flat=$(printf '%s' "$flat" | sed -E 's|--lua-init=@/opt/zapret2/lua/tls-watchdog\.lua[[:space:]]*||g; s/--payload=all[[:space:]]+--in-range=-s5556[[:space:]]+--out-range=-s16384[[:space:]]+--lua-desync=tls_watchdog(:[^[:space:]]+)?([[:space:]]+--in-range=x[[:space:]]+--out-range=a)?[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  globals=$(printf '%s' "$flat" | grep -oE -- '--(blob|writable|lua-init)=[^[:space:]]+|--ipcache-hostname' 2>/dev/null | tr '\n' ' ' || true)
  rest=$(printf '%s' "$flat" | sed -E 's/--(blob|writable|lua-init)=[^[:space:]]+[[:space:]]*//g; s/--ipcache-hostname[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  if [ -n "$rest" ]; then
    rest=$(printf '%s' "$rest" | awk '
      {
        gsub(/[[:space:]]+--new([[:space:]]+|$)/, "\n")
        n = split($0, parts, "\n")
        out = ""
        for (i = 1; i <= n; i++) {
          p = parts[i]
          gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
          if (p == "" || p ~ /--name=yt-tls-watchdog/) continue
          if (p ~ /--lua-desync=tls_watchdog/) {
            gsub(/--payload=all[[:space:]]+/, "", p)
            gsub(/--in-range=-s5556[[:space:]]+/, "", p)
            gsub(/--out-range=-s16384[[:space:]]+/, "", p)
            gsub(/--lua-desync=tls_watchdog(:[^[:space:]]+)?[[:space:]]*/, "", p)
            gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
            if (p == "") continue
          }
          out = (out != "") ? (out " --new " p) : p
        }
        print out
      }
    ')
  fi
  printf '%s' "${globals}${rest}" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'
}

_z2_add_yt_watchdog_opt() {
  local clean globals rest wd_init wd_hook wd_prof wd_ms="${2:-}"
  [ -z "$wd_ms" ] && wd_ms=$(cat "${MENU_DIR}/z2_yt_watchdog_ms" 2>/dev/null || echo 750)
  case "$wd_ms" in ''|*[!0-9]*) wd_ms=750 ;; esac
  clean=$(_z2_strip_yt_watchdog_opt "$1")
  globals=$(printf '%s' "$clean" | grep -oE -- '--(blob|writable|lua-init)=[^[:space:]]+|--ipcache-hostname' 2>/dev/null | tr '\n' ' ' || true)
  rest=$(printf '%s' "$clean" | sed -E 's/--(blob|writable|lua-init)=[^[:space:]]+[[:space:]]*//g; s/--ipcache-hostname[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  wd_init="--lua-init=@/opt/zapret2/lua/tls-watchdog.lua"
  wd_hook="--payload=all --in-range=-s5556 --out-range=-s16384 --lua-desync=tls_watchdog:timeout=${wd_ms}"
  if printf '%s' "$rest" | grep -q 'googlevideo\.com'; then
    rest=$(printf '%s' "$rest" | awk -v hook="$wd_hook" '
      {
        gsub(/[[:space:]]+--new([[:space:]]+|$)/, "\n")
        n = split($0, parts, "\n")
        out = ""
        done = 0
        for (i = 1; i <= n; i++) {
          p = parts[i]
          gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
          if (p == "") continue
          if (!done && p ~ /googlevideo\.com/ && p ~ /--filter-tcp=443/) {
            if (p ~ /--in-range=a[[:space:]]+--out-range=a[[:space:]]+--lua-desync=wssize_fixer/) {
              sub(/--in-range=a[[:space:]]+--out-range=a[[:space:]]+--lua-desync=wssize_fixer/, hook " --in-range=a --out-range=a --lua-desync=wssize_fixer", p)
            } else if (p ~ /--in-range=-d50/) {
              sub(/--in-range=-d50/, hook " --in-range=a --out-range=a --in-range=-d50", p)
            } else if (p ~ /--in-range=-s5556/) {
              sub(/--in-range=-s5556/, hook " --in-range=x --out-range=a --in-range=-s5556", p)
            } else if (p ~ /--out-range=-s34228/) {
              sub(/--out-range=-s34228/, hook " --in-range=x --out-range=a --out-range=-s34228", p)
            } else if (p ~ /--payload=tls_client_hello/) {
              sub(/--payload=tls_client_hello/, hook " --in-range=x --out-range=a --payload=tls_client_hello", p)
            } else {
              p = p " " hook " --in-range=x --out-range=a"
            }
            done = 1
          }
          out = (out != "") ? (out " --new " p) : p
        }
        print out
      }
    ')
    printf '%s' "${wd_init} ${globals}${rest}" | sed 's/  */ /g; s/^ //; s/ $//'
  else
    local b_tls="fake_default_tls"
    printf '%s' "$globals" | grep -q -- '--blob=yt_google:' && b_tls="yt_google"
    wd_prof="--name=yt-tls-watchdog --filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com ${wd_hook} --in-range=a --out-range=a --lua-desync=wssize_fixer:wsize=1:scale=1 --in-range=x --out-range=a --payload=tls_client_hello --lua-desync=fake:blob=${b_tls}:tls_mod=rnd,dupsid,sni=www.google.com:badsum:repeats=1 --lua-desync=multidisorder:pos=midsld"
    if [ -n "$rest" ]; then
      printf '%s' "${wd_init} ${globals}${wd_prof} --new ${rest}" | sed 's/  */ /g; s/^ //; s/ $//'
    else
      printf '%s' "${wd_init} ${globals}${wd_prof}" | sed 's/  */ /g; s/^ //; s/ $//'
    fi
  fi
}

_yt_apply_custom_profile() {
  local mode="$1" # circular | nofake | off
  local n2_conf="/etc/nfqws2/nfqws2.conf"
  local z2_bak="${MENU_DIR}/z2_yt_orig.opt"
  local applied=0

  if [ "$mode" != off ] && ! { [ -f "$n2_conf" ] && [ -x /etc/init.d/nfqws2-keenetic ]; } && ! zapret2_is_installed &&
     [ ! -f /etc/config/zapret2 ] && ! uci -q get zapret2.config >/dev/null 2>&1; then
    if pkg_is_installed nfqws2-keenetic; then
      error "Пакет nfqws2-keenetic есть, но отсутствует $n2_conf."
      return 1
    fi
    warn "Нет установленного движка для профиля. Установка меню не устанавливает zapret2."
    confirm_no "Перейти к установке zapret2 + LuCI через $PKG_MGR (пункт 2 → 1)?" || return 1
    zapret2_install || return 1
    info "Проверьте базовые настройки zapret2 и повторно выберите профиль."
    return 1
  fi

  # 1) nfqws2-keenetic
  if [ -f "$n2_conf" ] && [ -x /etc/init.d/nfqws2-keenetic ]; then
    local live_conf="$n2_conf"
    n2_conf="$MENU_TMPDIR/yt.conf"
    cp "$live_conf" "$n2_conf" || return 1
    if grep -q '# BEGIN nfqws-menu YT-Fix' "$n2_conf" 2>/dev/null && grep -q '# END nfqws-menu YT-Fix' "$n2_conf" 2>/dev/null; then
      sed -i '/# BEGIN nfqws-menu YT-Fix/,/# END nfqws-menu YT-Fix/d' "$n2_conf"
    fi
    sed -i -E 's#--ipcache-hostname[[:space:]]*##g; s#--lua-init=@/etc/nfqws2/lua/wssize-(compensate|retry)\.lua[[:space:]]*##g' "$n2_conf" 2>/dev/null || true
    _trim_trailing_blank_lines "$n2_conf"
    if [ "$mode" = "circular" ]; then
      mkdir -p /etc/nfqws2/lua /etc/nfqws2/lists
      [ -f /etc/nfqws2/lists/exclude.list ] || : > /etc/nfqws2/lists/exclude.list
      [ -s /etc/nfqws2/lua/zapret-auto.lua ] || download_file "${RAW_BASE}/strategies/lua/zapret-auto.lua" /etc/nfqws2/lua/zapret-auto.lua 2>/dev/null || true
      [ -s "$n2_conf" ] && printf '\n' >> "$n2_conf"
      cat >> "$n2_conf" <<'EOF'
# BEGIN nfqws-menu YT-Fix
# YT-Fix: circular
NFQWS_ARGS_CUSTOM="${NFQWS_ARGS_CUSTOM}
--new
--hostlist-domains=googlevideo.com,gvt1.com
--hostlist-exclude=/etc/nfqws2/lists/exclude.list
--filter-tcp=443
--out-range=-s34228
--in-range=-s5556
--lua-desync=circular:fails=2:time=60:retrans=2:nld=2:reset
--in-range=x
--payload=tls_client_hello
--lua-desync=hostfakesplit:tcp_ts=-600000:tcp_ts_up:repeats=1:host=www.google.com:strategy=1
--lua-desync=hostfakesplit:tcp_ts=-600000:tcp_ts_up:repeats=2:host=www.google.com:strategy=2
--lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=1:host=www.google.com:strategy=3
--lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=2:host=www.google.com:strategy=4
--lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=1:host=gpb.ru:strategy=5
--lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=2:host=gpb.ru:strategy=6:final"
# END nfqws-menu YT-Fix
EOF
      if [ -s /etc/nfqws2/lua/zapret-auto.lua ] && ! grep -q 'zapret-auto.lua' "$n2_conf" 2>/dev/null; then
        sed -i 's|^NFQWS_BASE_ARGS="|NFQWS_BASE_ARGS="--lua-init=@/etc/nfqws2/lua/zapret-auto.lua |' "$n2_conf" 2>/dev/null || true
      fi

    elif [ "$mode" = "nofake" ]; then
      [ -s "$n2_conf" ] && printf '\n' >> "$n2_conf"
      cat >> "$n2_conf" <<'EOF'
# BEGIN nfqws-menu YT-Fix
# YT-Fix: nofake
NFQWS_ARGS_CUSTOM="${NFQWS_ARGS_CUSTOM}
--new
--filter-udp=443 --filter-l7=quic
--hostlist-domains=googlevideo.com,gvt1.com,youtube.com,youtu.be,ytimg.com,ggpht.com
--payload=quic_initial
--lua-desync=drop:dir=out
--new
--filter-tcp=443 --filter-l7=tls
--hostlist-domains=googlevideo.com,gvt1.com
--payload=tls_client_hello
--lua-desync=multidisorder:pos=1,midsld,sniext+1"
# END nfqws-menu YT-Fix
EOF

    elif [ "$mode" = "wssize" ]; then
      mkdir -p /etc/nfqws2/lists
      [ -s /etc/nfqws2/lists/ggc.list ] || download_file "https://raw.githubusercontent.com/rock12/nfqws-menu-openwrt/openwrt-reliability/ggc.list" /etc/nfqws2/lists/ggc.list 2>/dev/null || : > /etc/nfqws2/lists/ggc.list
      [ -f /etc/nfqws2/lists/ipset_exclude.list ] || : > /etc/nfqws2/lists/ipset_exclude.list
      [ -s "$n2_conf" ] && printf '\n' >> "$n2_conf"
      cat >> "$n2_conf" <<'EOF'
# BEGIN nfqws-menu YT-Fix
# YT-Fix: wssize
NFQWS_ARGS_CUSTOM="${NFQWS_ARGS_CUSTOM}
--new
--ipset=/etc/nfqws2/lists/ggc.list
--ipset-exclude=/etc/nfqws2/lists/ipset_exclude.list
--filter-tcp=443
--lua-desync=wssize:wsize=1:scale=1
--payload=tls_client_hello
--lua-desync=multidisorder:pos=midsld
--new
--filter-tcp=443
--hostlist-domains=googlevideo.com,gvt1.com
--lua-desync=wssize:wsize=1:scale=6
--payload=tls_client_hello
--lua-desync=multidisorder:pos=midsld"
# END nfqws-menu YT-Fix
EOF

    elif [ "$mode" = "circular_lite" ]; then
      local yt_blob="fake_default_tls" yt_blob_def=""
      mkdir -p /etc/nfqws2/blobs /etc/nfqws2/lists /etc/nfqws2/lua
      [ -f /etc/nfqws2/lists/exclude.list ] || : > /etc/nfqws2/lists/exclude.list
      [ -s /etc/nfqws2/lua/zapret-auto.lua ] || download_file "${RAW_BASE}/strategies/lua/zapret-auto.lua" /etc/nfqws2/lua/zapret-auto.lua 2>/dev/null || true
      if [ ! -s /etc/nfqws2/blobs/tls_clienthello_www_google_com.bin ]; then
        download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/tls_clienthello_www_google_com.bin" /etc/nfqws2/blobs/tls_clienthello_www_google_com.bin 2>/dev/null || true
      fi
      if [ -s /etc/nfqws2/blobs/tls_clienthello_www_google_com.bin ]; then
        yt_blob="yt_google"
        yt_blob_def="--blob=yt_google:@/etc/nfqws2/blobs/tls_clienthello_www_google_com.bin"
      fi
      [ -s "$n2_conf" ] && printf '\n' >> "$n2_conf"
      cat >> "$n2_conf" <<EOF
# BEGIN nfqws-menu YT-Fix
# YT-Fix: circular_lite
${yt_blob_def:+NFQWS_BASE_ARGS="\${NFQWS_BASE_ARGS} ${yt_blob_def}"
}NFQWS_ARGS_CUSTOM="\${NFQWS_ARGS_CUSTOM}
--new
--filter-tcp=443 --filter-l7=tls
--hostlist-domains=googlevideo.com,gvt1.com,youtube.com,youtu.be,ytimg.com,ggpht.com
--hostlist-exclude=/etc/nfqws2/lists/exclude.list
--in-range=-d50
--out-range=-d50
--lua-desync=circular:fails=1:time=300:retrans=3:nld=2
--payload=tls_client_hello
--lua-desync=fake:blob=${yt_blob}:repeats=2:tcp_md5:tcp_seq=-10000:ip_autottl=-1,3-12:ip6_autottl=-1,3-12:strategy=1
--lua-desync=multidisorder:pos=1,midsld:tcp_md5:tcp_seq=-10000:strategy=1
--lua-desync=multidisorder:pos=midsld,midsld+2:seqovl=1:tcp_md5:strategy=2
--lua-desync=multisplit:pos=1,midsld:seqovl=1:strategy=3
--lua-desync=multidisorder:pos=1,host+2,sld+2,sniext+1,sniext+2:seqovl=1:strategy=4"
# END nfqws-menu YT-Fix
EOF
      if [ -s /etc/nfqws2/lua/zapret-auto.lua ] && ! grep -q 'zapret-auto.lua' "$n2_conf" 2>/dev/null; then
        sed -i 's|^NFQWS_BASE_ARGS="|NFQWS_BASE_ARGS="--lua-init=@/etc/nfqws2/lua/zapret-auto.lua |' "$n2_conf" 2>/dev/null || true
      fi

    elif [ "$mode" = "googlevideo_ws" ]; then
      mkdir -p /etc/nfqws2/lua
      [ -s /etc/nfqws2/lua/wssize-compensate.lua ] || { download_file "${OPENWRT_RAW_BASE}/wssize-compensate.lua" /etc/nfqws2/lua/wssize-compensate.lua 2>/dev/null && chmod 0644 /etc/nfqws2/lua/wssize-compensate.lua || true; }
      [ -s /etc/nfqws2/lua/wssize-retry.lua ] || { download_file "${OPENWRT_RAW_BASE}/wssize-retry.lua" /etc/nfqws2/lua/wssize-retry.lua 2>/dev/null && chmod 0644 /etc/nfqws2/lua/wssize-retry.lua || true; }
      local n2_ws_init="" n2_ws_desync=""
      if [ -s /etc/nfqws2/lua/wssize-retry.lua ]; then
        n2_ws_init="${n2_ws_init}--ipcache-hostname --lua-init=@/etc/nfqws2/lua/wssize-retry.lua "
        n2_ws_desync="${n2_ws_desync}--in-range=-s1 --lua-desync=wssize_first_retry "
      fi
      if [ -s /etc/nfqws2/lua/wssize-compensate.lua ]; then
        n2_ws_init="${n2_ws_init}--lua-init=@/etc/nfqws2/lua/wssize-compensate.lua "
        n2_ws_desync="${n2_ws_desync}--in-range=a --out-range=a --lua-desync=wssize_compensate "
      fi
      [ -s "$n2_conf" ] && printf '\n' >> "$n2_conf"
      cat >> "$n2_conf" <<EOF
# BEGIN nfqws-menu YT-Fix
# YT-Fix: googlevideo_ws
${n2_ws_init:+NFQWS_BASE_ARGS="\${NFQWS_BASE_ARGS} ${n2_ws_init% }"
}NFQWS_ARGS_CUSTOM="\${NFQWS_ARGS_CUSTOM}
--new
--name=GooglevideoWS
--filter-tcp=443
--hostlist-domains=googlevideo.com,gvt1.com
--payload=all
${n2_ws_desync}--in-range=x --out-range=a
--lua-desync=wssize:wsize=1:scale=1
--payload=tls_client_hello
--lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero"
# END nfqws-menu YT-Fix
EOF

    elif [ "$mode" = "zero64" ]; then
      mkdir -p /etc/nfqws2/lists
      [ -f /etc/nfqws2/lists/exclude.list ] || : > /etc/nfqws2/lists/exclude.list
      [ -s "$n2_conf" ] && printf '\n' >> "$n2_conf"
      cat >> "$n2_conf" <<'EOF'
# BEGIN nfqws-menu YT-Fix
# YT-Fix: zero64
NFQWS_BASE_ARGS="${NFQWS_BASE_ARGS} --blob=zero64:0x00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000"
NFQWS_ARGS_CUSTOM="${NFQWS_ARGS_CUSTOM}
--new
--filter-tcp=443 --filter-l7=tls
--hostlist-domains=googlevideo.com,gvt1.com,youtube.com,youtu.be,ytimg.com,ggpht.com
--hostlist-exclude=/etc/nfqws2/lists/exclude.list
--payload=tls_client_hello
--lua-desync=fake:blob=zero64:badsum:repeats=1:ip_id=rnd
--lua-desync=multidisorder:pos=midsld"
# END nfqws-menu YT-Fix
EOF
    fi
    strategy_check 2 "$n2_conf" 0 || return $?
    cp "$live_conf" "$MENU_TMPDIR/yt.before" && backup_file "$live_conf" && atomic_copy "$n2_conf" "$live_conf" 600 || return 1
    if ! restart_checked /etc/init.d/nfqws2-keenetic 2; then
      atomic_copy "$MENU_TMPDIR/yt.before" "$live_conf" 600 && restart_checked /etc/init.d/nfqws2-keenetic 2 || error "Сбой отката."
      error "Не удалось запустить nfqws2. Проверьте резервную копию."
      return 1
    fi
    applied=1
  fi

  # 2) zapret2 (UCI)
  if zapret2_is_installed || [ -f /etc/config/zapret2 ] || uci -q get zapret2.config >/dev/null 2>&1; then
    local cur_opt base_opt block=""
    command -v uci >/dev/null 2>&1 || { error "zapret2 обнаружен, но утилита uci недоступна. PATH=$PATH"; return 1; }
    uci -q get zapret2.config >/dev/null 2>&1 || { error "Не читается секция zapret2.config в /etc/config/zapret2."; return 1; }
    [ -x /etc/init.d/zapret2 ] || { error "Конфигурация zapret2 есть, но /etc/init.d/zapret2 отсутствует или не исполняется."; return 1; }
    local yt_keep=0
    if [ "$mode" = "off" ]; then
      if [ -f "$z2_bak" ]; then
        base_opt=$(cat "$z2_bak" 2>/dev/null || true)
        if [ -f "${MENU_DIR}/z2_yt_observe" ]; then
          base_opt=$(_z2_add_yt_observe_opt "$base_opt")
        else
          base_opt=$(_z2_strip_yt_observe_opt "$base_opt")
        fi
        if [ -f "${MENU_DIR}/z2_yt_watchdog" ]; then
          base_opt=$(_z2_add_yt_watchdog_opt "$base_opt")
        else
          base_opt=$(_z2_strip_yt_watchdog_opt "$base_opt")
        fi
        case "$base_opt" in *wssize_fixer*|*wssize_compensate*) yt_keep=443 ;; esac
        checked_z2 "$base_opt" "$yt_keep" 0 || return $?
        rm -f "$z2_bak" "${MENU_DIR}/z2_yt_mode" 2>/dev/null || true
        applied=1
      fi
    else
      local save_orig=0
      if [ ! -f "$z2_bak" ]; then
        cur_opt=$(uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null || true)
        mkdir -p "$MENU_DIR" || return 1
        save_orig=1
      else
        cur_opt=$(cat "$z2_bak" 2>/dev/null || true)
      fi
      mkdir -p /opt/zapret2/ipset
      [ -f /opt/zapret2/ipset/zapret-hosts-user-exclude.txt ] || : > /opt/zapret2/ipset/zapret-hosts-user-exclude.txt
      if [ ! -s /opt/zapret2/ipset/zapret-hosts-google.txt ]; then
        printf 'googlevideo.com\ngvt1.com\nyoutube.com\nyoutu.be\nytimg.com\nggpht.com\n' > /opt/zapret2/ipset/zapret-hosts-google.txt
      fi
      if [ "$mode" = "circular" ]; then
        yt_keep=0
        block="--new --filter-tcp=443 --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --out-range=-s34228 --in-range=-s5556 --lua-desync=circular:fails=2:time=60:retrans=2:nld=2:reset --in-range=x --payload=tls_client_hello --lua-desync=hostfakesplit:tcp_ts=-600000:tcp_ts_up:repeats=1:host=www.google.com:strategy=1 --lua-desync=hostfakesplit:tcp_ts=-600000:tcp_ts_up:repeats=2:host=www.google.com:strategy=2 --lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=1:host=www.google.com:strategy=3 --lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=2:host=www.google.com:strategy=4 --lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=1:host=gpb.ru:strategy=5 --lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=2:host=gpb.ru:strategy=6:final --new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=multidisorder:pos=1,midsld"
      elif [ "$mode" = "circular_lite" ]; then
        yt_keep=0
        local z2_blob="fake_default_tls" z2_blob_def=""
        mkdir -p /opt/zapret2/files/fake
        if [ ! -s /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin ]; then
          download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/tls_clienthello_www_google_com.bin" /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin 2>/dev/null || true
        fi
        if [ -s /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin ]; then
          z2_blob="yt_google"
          z2_blob_def="--blob=yt_google:@/opt/zapret2/files/fake/tls_clienthello_www_google_com.bin "
        fi
        block="--new --filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --in-range=-d50 --out-range=-d50 --lua-desync=circular:fails=1:time=300:retrans=3:nld=2 --payload=tls_client_hello --lua-desync=fake:blob=${z2_blob}:repeats=2:tcp_md5:tcp_seq=-10000:ip_autottl=-1,3-12:ip6_autottl=-1,3-12:strategy=1 --lua-desync=multidisorder:pos=1,midsld:tcp_md5:tcp_seq=-10000:strategy=1 --lua-desync=multidisorder:pos=midsld,midsld+2:seqovl=1:tcp_md5:strategy=2 --lua-desync=multisplit:pos=1,midsld:seqovl=1:strategy=3 --lua-desync=multidisorder:pos=1,host+2,sld+2,sniext+1,sniext+2:seqovl=1:strategy=4 --new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=fake:blob=${z2_blob}:ip_autottl=-1,3-12:ip6_autottl=-1,3-12:tls_mod=rnd,rndsni,padencap --lua-desync=multidisorder:pos=1,midsld"
      elif [ "$mode" = "wssize" ]; then
        [ -s /opt/zapret2/ipset/ggc.list ] || download_file "https://raw.githubusercontent.com/rock12/nfqws-menu-openwrt/openwrt-reliability/ggc.list" /opt/zapret2/ipset/ggc.list 2>/dev/null || : > /opt/zapret2/ipset/ggc.list
        [ -f /opt/zapret2/ipset/zapret-ip-exclude.txt ] || : > /opt/zapret2/ipset/zapret-ip-exclude.txt
        yt_keep=443
        block="--new --filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --in-range=a --out-range=a --lua-desync=wssize_fixer:wsize=1:scale=1 --in-range=x --out-range=a --payload=tls_client_hello --lua-desync=multidisorder:pos=midsld --new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=multidisorder:pos=1,midsld"
      elif [ "$mode" = "googlevideo_ws" ]; then
        local z2_ws_init="" z2_ws_desync=""
        mkdir -p /opt/zapret2/lua
        [ -s /opt/zapret2/lua/wssize-compensate.lua ] || { download_file "${OPENWRT_RAW_BASE}/wssize-compensate.lua" /opt/zapret2/lua/wssize-compensate.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/wssize-compensate.lua || true; }
        [ -s /opt/zapret2/lua/wssize-retry.lua ] || { download_file "${OPENWRT_RAW_BASE}/wssize-retry.lua" /opt/zapret2/lua/wssize-retry.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/wssize-retry.lua || true; }
        [ -s /opt/zapret2/lua/wssize-retry.lua ] && [ -s /opt/zapret2/lua/wssize-compensate.lua ] || { error "Не загружены Lua-файлы GooglevideoWS."; return 1; }
        if [ -s /opt/zapret2/lua/wssize-retry.lua ]; then
          z2_ws_init="${z2_ws_init}--ipcache-hostname --lua-init=@/opt/zapret2/lua/wssize-retry.lua "
          z2_ws_desync="${z2_ws_desync}--in-range=-s1 --lua-desync=wssize_first_retry "
        fi
        if [ -s /opt/zapret2/lua/wssize-compensate.lua ]; then
          z2_ws_init="${z2_ws_init}--lua-init=@/opt/zapret2/lua/wssize-compensate.lua "
          z2_ws_desync="${z2_ws_desync}--in-range=a --out-range=a --lua-desync=wssize_compensate "
        fi
        yt_keep=443
        block="--new --name=GooglevideoWS --filter-tcp=443 --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=all ${z2_ws_desync}--in-range=x --out-range=a --lua-desync=wssize:wsize=1:scale=1 --payload=tls_client_hello --lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero --new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=multidisorder:pos=1,midsld"
      elif [ "$mode" = "zero64" ]; then
        if [ -f "${MENU_DIR}/z2_yt_observe" ] || [ -f "${MENU_DIR}/z2_yt_watchdog" ]; then
          yt_keep=443
        else
          yt_keep=0
        fi
        local z2_zero_def="--blob=zero64:0x00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000 "
        block="--new --filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=fake:blob=zero64:badsum:repeats=1:ip_id=rnd --lua-desync=multidisorder:pos=midsld --new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=fake:blob=zero64:badsum:repeats=1:ip_id=rnd --lua-desync=multidisorder:pos=midsld"
      else
        yt_keep=0
        block="--new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=multidisorder:pos=1,midsld,sniext+1 --new --filter-udp=443 --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --lua-desync=drop"
      fi
      local blobs rest_opt new_opt flat_opt
      block="${block#--new }"
      flat_opt=$(printf '%s' "$cur_opt" | tr '\r\n' '  ' | sed 's/  */ /g; s/^ //; s/ $//')
      blobs=$(printf '%s' "$flat_opt" | grep -oE -- '--(blob|writable|lua-init)=[^[:space:]]+' 2>/dev/null | grep -vE '^--blob=(yt_google|zero64):|^--lua-init=@/opt/zapret2/lua/wssize-(compensate|retry)\.lua$' | tr '\n' ' ' || true)
      [ "$mode" = "circular_lite" ] && blobs="${z2_blob_def:-}${blobs}"
      [ "$mode" = "googlevideo_ws" ] && blobs="${z2_ws_init:-}${blobs}"
      [ "$mode" = "zero64" ] && blobs="${z2_zero_def:-}${blobs}"
      rest_opt=$(printf '%s' "$flat_opt" | sed -E 's/--(blob|writable|lua-init)=[^[:space:]]+[[:space:]]*//g; s/--ipcache-hostname[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
      # Вырезаем старые профили, относящиеся только к zapret-hosts-google.txt / googlevideo.com (чтобы не было дублей)
      if [ -n "$rest_opt" ]; then
        rest_opt=$(printf '%s' "$rest_opt" | awk '
          {
            gsub(/[[:space:]]+--new([[:space:]]+|$)/, "\n")
            n = split($0, parts, "\n")
            out = ""
            for (i = 1; i <= n; i++) {
              p = parts[i]
              gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
              if (p == "") continue
              has_yt = (p ~ /zapret-hosts-google\.txt/ || p ~ /googlevideo\.com/)
              has_other = (p ~ /zapret-hosts-user\.txt/ || p ~ /zapret-hosts-discord\.txt/ || p ~ /zapret-hosts-whatsapp\.txt/ || p ~ /cust[0-9]+\.txt/)
              if (has_yt && !has_other) continue
              out = (out != "") ? (out " --new " p) : p
            }
            print out
          }
        ')
      fi
      if [ -n "$rest_opt" ]; then
        new_opt="${blobs}${block} --new ${rest_opt}"
      else
        new_opt="${blobs}${block}"
      fi
      new_opt=$(printf '%s' "$new_opt" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
      if [ -f "${MENU_DIR}/z2_yt_observe" ]; then
        new_opt=$(_z2_add_yt_observe_opt "$new_opt")
      else
        new_opt=$(_z2_strip_yt_observe_opt "$new_opt")
      fi
      if [ -f "${MENU_DIR}/z2_yt_watchdog" ]; then
        new_opt=$(_z2_add_yt_watchdog_opt "$new_opt")
      else
        new_opt=$(_z2_strip_yt_watchdog_opt "$new_opt")
      fi
      if [ "$save_orig" = 1 ]; then
        printf '%s' "$cur_opt" > "$z2_bak" || { error "Не удалось сохранить исходный профиль."; return 1; }
      fi
      checked_z2 "$new_opt" "$yt_keep" 0 || {
        local apply_rc=$?
        if [ "$save_orig" = 1 ]; then rm -f "$z2_bak"; fi
        return "$apply_rc"
      }
      printf '%s\n' "$mode" > "${MENU_DIR}/z2_yt_mode" || return 1
      applied=1
    fi
  fi

  [ "$applied" -eq 1 ] || { error "Профиль не применён. Проверьте /etc/nfqws2/nfqws2.conf, /etc/config/zapret2 и /etc/init.d/zapret2 (менеджер $PKG_MGR)."; return 1; }
}

_yt_toggle_cdn_observer() {
  local n2_conf="/etc/nfqws2/nfqws2.conf" applied=0
  local obs_url="${OPENWRT_RAW_BASE}/yt-cdn-observe.lua"
  local tmp_lua="${MENU_TMPDIR}/yt-cdn-observe.lua"

  # Определяем, включён ли уже наблюдатель
  local is_on=0
  if grep -q '# BEGIN nfqws-menu YT-Observe' "$n2_conf" 2>/dev/null || [ -f "${MENU_DIR}/z2_yt_observe" ]; then
    is_on=1
  fi

  if [ "$is_on" -eq 1 ]; then
    if [ -f "$n2_conf" ] && [ -x /etc/init.d/nfqws2-keenetic ]; then
      backup_file "$n2_conf"
      awk '/^# BEGIN nfqws-menu YT-Observe/{skip=1;next}/^# END nfqws-menu YT-Observe/{skip=0;next}!skip' "$n2_conf" > "${MENU_TMPDIR}/n2_obs.tmp" && mv -f "${MENU_TMPDIR}/n2_obs.tmp" "$n2_conf"
      sed -i -E 's|--writable=/tmp/nfqws2-yt-observe[[:space:]]*||g; s|--lua-init=yt_cdn_observe_mode='\''log_add'\''[[:space:]]*||g; s|--lua-init=yt_cdn_list_path='\''[^'\'']*'\''[[:space:]]*||g; s|--lua-init=@/etc/nfqws2/lua/yt-cdn-observe\.lua[[:space:]]*||g' "$n2_conf" 2>/dev/null || true
      _trim_trailing_blank_lines "$n2_conf"
      service_restart /etc/init.d/nfqws2-keenetic || return 1
      applied=1
    fi
    if zapret2_is_installed && command -v uci >/dev/null 2>&1 && [ -f "${MENU_DIR}/z2_yt_observe" ]; then
      local cur_opt new_opt
      backup_file /etc/config/zapret2
      cur_opt=$(uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null || true)
      new_opt=$(_z2_strip_yt_observe_opt "$cur_opt")
      uci_set_val "zapret2.config.NFQWS2_OPT" "$new_opt" 2>/dev/null || true
      uci commit zapret2 2>/dev/null || true
      rm -f "${MENU_DIR}/z2_yt_observe"
      [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
      applied=1
    fi
    [ "$applied" -eq 1 ] && info "Автонаблюдатель YouTube CDN (yt-cdn-observe.lua) отключён." || info "Автонаблюдатель не был включён."
    return 0
  fi

  if ! download_file "$obs_url" "$tmp_lua" || [ ! -s "$tmp_lua" ]; then
    if [ -s /opt/zapret2/lua/yt-cdn-observe.lua ]; then
      cp -f /opt/zapret2/lua/yt-cdn-observe.lua "$tmp_lua"
    elif [ -s /etc/nfqws2/lua/yt-cdn-observe.lua ]; then
      cp -f /etc/nfqws2/lua/yt-cdn-observe.lua "$tmp_lua"
    else
      error "Не удалось скачать yt-cdn-observe.lua."
      return 1
    fi
  fi

  if [ -f "$n2_conf" ] && [ -x /etc/init.d/nfqws2-keenetic ]; then
    local svc_user="nobody"
    svc_user=$(sed -nE 's/^USER="?([^"[:space:]]+)"?.*/\1/p' "$n2_conf" 2>/dev/null | head -1)
    [ -z "$svc_user" ] && svc_user="nobody"
    mkdir -p /etc/nfqws2/lua /etc/nfqws2/lists /tmp/nfqws2-yt-observe
    cp -f "$tmp_lua" /etc/nfqws2/lua/yt-cdn-observe.lua
    chmod 0644 /etc/nfqws2/lua/yt-cdn-observe.lua
    [ -f /etc/nfqws2/lists/youtube-cdn-ip.list ] || : > /etc/nfqws2/lists/youtube-cdn-ip.list
    chown "$svc_user" /etc/nfqws2/lists/youtube-cdn-ip.list /tmp/nfqws2-yt-observe 2>/dev/null || chmod 0666 /etc/nfqws2/lists/youtube-cdn-ip.list 2>/dev/null || true
    chmod 0777 /tmp/nfqws2-yt-observe 2>/dev/null || true

    backup_file "$n2_conf"
    local obs_n2_init=""
    if ! grep -q 'yt-cdn-observe.lua' "$n2_conf" 2>/dev/null; then
      obs_n2_init="--writable=/tmp/nfqws2-yt-observe --lua-init=yt_cdn_observe_mode='log_add' --lua-init=yt_cdn_list_path='/etc/nfqws2/lists/youtube-cdn-ip.list' --lua-init=@/etc/nfqws2/lua/yt-cdn-observe.lua"
    fi
    _ensure_trailing_newline "$n2_conf"
    cat >> "$n2_conf" <<EOF
# BEGIN nfqws-menu YT-Observe
${obs_n2_init:+NFQWS_BASE_ARGS="\${NFQWS_BASE_ARGS} ${obs_n2_init}"
}NFQWS_ARGS_CUSTOM="\${NFQWS_ARGS_CUSTOM}
--new
--name=yt-cdn-observe
--filter-tcp=443
--ipset=/etc/nfqws2/lists/youtube-cdn-ip.list
--ipset-ip=0.0.0.0/32
--payload=all
--in-range=a
--lua-desync=yt_cdn_observe
--in-range=x
--lua-desync=wssize:wsize=1:scale=1
--payload=tls_client_hello
--lua-desync=multidisorder:pos=midsld
--new
--filter-tcp=443
--hostlist-domains=googlevideo.com
--payload=all
--in-range=a
--lua-desync=yt_cdn_observe
--in-range=x
--payload=tls_client_hello
--lua-desync=multidisorder:pos=midsld"
# END nfqws-menu YT-Observe
EOF
    service_restart /etc/init.d/nfqws2-keenetic
    applied=1
  fi

  if zapret2_is_installed && command -v uci >/dev/null 2>&1; then
    mkdir -p /opt/zapret2/lua /opt/zapret2/ipset /tmp/nfqws2-yt-observe
    cp -f "$tmp_lua" /opt/zapret2/lua/yt-cdn-observe.lua
    chmod 0644 /opt/zapret2/lua/yt-cdn-observe.lua
    [ -f /opt/zapret2/ipset/youtube-cdn-ip.list ] || : > /opt/zapret2/ipset/youtube-cdn-ip.list
    chown daemon /opt/zapret2/ipset/youtube-cdn-ip.list /tmp/nfqws2-yt-observe 2>/dev/null || chmod 0666 /opt/zapret2/ipset/youtube-cdn-ip.list 2>/dev/null || true
    chmod 0777 /tmp/nfqws2-yt-observe 2>/dev/null || true

    backup_file /etc/config/zapret2
    local cur_opt new_opt
    cur_opt=$(uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null || true)
    new_opt=$(_z2_add_yt_observe_opt "$cur_opt")
    uci_set_val "zapret2.config.NFQWS2_OPT" "$new_opt" 2>/dev/null || true
    uci commit zapret2 2>/dev/null || true
    mkdir -p "$MENU_DIR"
    : > "${MENU_DIR}/z2_yt_observe"
    [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
    applied=1
  fi

  if [ "$applied" -eq 1 ]; then
    info "Автонаблюдатель YouTube CDN включён (лог: /tmp/nfqws2-yt-observe/events.log)."
  else
    warn "Не найден установленный nfqws2-keenetic или zapret2."
  fi
}

_yt_toggle_tls_watchdog() {
  local n2_conf="/etc/nfqws2/nfqws2.conf" applied=0 wd_ms=750
  local wd_url="${OPENWRT_RAW_BASE}/tls-watchdog.lua"
  local tmp_lua="${MENU_TMPDIR}/tls-watchdog.lua"
  local is_on=0
  if grep -q '# BEGIN nfqws-menu YT-Watchdog' "$n2_conf" 2>/dev/null || [ -f "${MENU_DIR}/z2_yt_watchdog" ]; then
    is_on=1
  fi

  local cur_ms
  cur_ms=$(cat "${MENU_DIR}/z2_yt_watchdog_ms" 2>/dev/null || echo 750)
  case "$cur_ms" in ''|*[!0-9]*) cur_ms=750 ;; esac
  echo
  printf '%s\n' "${BOLD}── Fail-fast для зависших GGC (tls-watchdog.lua) ──${NC}"
  printf "  Текущий статус: %s\n\n" "$([ "$is_on" -eq 1 ] && printf '%sвключён (%s мс)%s' "$GREEN" "$cur_ms" "$NC" || printf '%sвыключен%s' "$DIM" "$NC")"
  echo "  1) Включить / обновить таймер: 750 мс [Рекомендуется]"
  echo "  2) Включить / обновить таймер: 500 мс (жёсткая отсечка)"
  echo "  3) Включить / обновить таймер: 1000 мс (для медленных GGC)"
  echo "  4) Автоподбор таймера по реальному TLS (curl time_appconnect)"
  [ "$is_on" -eq 1 ] && echo "  5) Отключить tls-watchdog"
  echo "  6) Включить / обновить таймер: 300 мс (для низкого пинга ~30–50 мс)"
  echo "  7) Включить / обновить таймер: 1100 мс (для высокого пинга / мобильных сетей)"
  echo "  0) Назад"
  read_menu "Выберите [0]: " || return 0
  case "$CHOICE" in
    1) wd_ms=750 ;;
    2) wd_ms=500 ;;
    3) wd_ms=1000 ;;
    6) wd_ms=300 ;;
    7) wd_ms=1100 ;;
    4)
      command -v curl >/dev/null 2>&1 || { error "Требуется curl."; return 1; }
      info "Замер TLS рукопожатия (time_appconnect) до рабочих GGC-кэшей..."
      local h t_sec t_ms max_ms=0
      for h in rr1---sn-gvnuxaxjvh-3gg6.googlevideo.com rr2---sn-gvnuxaxjvh-xnal.googlevideo.com rr1---sn-gvnuxaxjvh-o8ge.googlevideo.com rr4---sn-4g5e6nze.googlevideo.com rr5---sn-n8v7knez.googlevideo.com; do
        t_sec=$(curl -4 -sS -o /dev/null -w '%{time_appconnect}' --connect-timeout 2 --max-time 3 "https://${h}/" 2>/dev/null) || t_sec="0"
        t_ms=$(printf '%s' "$t_sec" | awk 'NR == 1 { printf "%d", ($1 + 0) * 1000; exit }')
        if [ "$t_ms" -gt 0 ] 2>/dev/null; then
          printf "  %s: %d мс\n" "$h" "$t_ms"
          [ "$t_ms" -gt "$max_ms" ] && max_ms="$t_ms"
        fi
      done
      if [ "$max_ms" -le 0 ]; then
        wd_ms=750
        warn "Рабочие GGC не ответили при замере, выбран оптимум по умолчанию: 750 мс."
      elif [ "$max_ms" -le 250 ]; then
        wd_ms=500
      elif [ "$max_ms" -le 500 ]; then
        wd_ms=750
      else
        wd_ms=1000
      fi
      info "Подобрано оптимальное значение таймера: ${wd_ms} мс (макс. TLS: ${max_ms} мс)."
      ;;
    5)
      [ "$is_on" -eq 1 ] || return 0
      if [ -f "$n2_conf" ] && [ -x /etc/init.d/nfqws2-keenetic ]; then
        backup_file "$n2_conf"
        awk '/^# BEGIN nfqws-menu YT-Watchdog/{skip=1;next}/^# END nfqws-menu YT-Watchdog/{skip=0;next}!skip' "$n2_conf" > "${MENU_TMPDIR}/n2_wd.tmp" && mv -f "${MENU_TMPDIR}/n2_wd.tmp" "$n2_conf"
        sed -i -E 's|--lua-init=@/etc/nfqws2/lua/tls-watchdog\.lua[[:space:]]*||g' "$n2_conf" 2>/dev/null || true
        _trim_trailing_blank_lines "$n2_conf"
        service_restart /etc/init.d/nfqws2-keenetic
        applied=1
      fi
      if zapret2_is_installed && command -v uci >/dev/null 2>&1 && [ -f "${MENU_DIR}/z2_yt_watchdog" ]; then
        local cur_opt new_opt
        backup_file /etc/config/zapret2
        cur_opt=$(uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null || true)
        new_opt=$(_z2_strip_yt_watchdog_opt "$cur_opt")
        uci_set_val "zapret2.config.NFQWS2_OPT" "$new_opt" 2>/dev/null || true
        uci commit zapret2 2>/dev/null || true
        rm -f "${MENU_DIR}/z2_yt_watchdog"
        [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
        applied=1
      fi
      [ "$applied" -eq 1 ] && info "Fail-fast для зависших GGC (tls-watchdog.lua) отключён." || info "tls-watchdog не был включён."
      return 0
      ;;
    0|00|"") return 0 ;;
    *) warn "Неверный выбор."; return 0 ;;
  esac

  mkdir -p "$MENU_DIR"
  printf '%s\n' "$wd_ms" > "${MENU_DIR}/z2_yt_watchdog_ms"

  if ! download_file "$wd_url" "$tmp_lua" || [ ! -s "$tmp_lua" ]; then
    if [ -s /opt/zapret2/lua/tls-watchdog.lua ]; then
      cp -f /opt/zapret2/lua/tls-watchdog.lua "$tmp_lua"
    elif [ -s /etc/nfqws2/lua/tls-watchdog.lua ]; then
      cp -f /etc/nfqws2/lua/tls-watchdog.lua "$tmp_lua"
    else
      error "Не удалось скачать tls-watchdog.lua."
      return 1
    fi
  fi

  if [ -f "$n2_conf" ] && [ -x /etc/init.d/nfqws2-keenetic ]; then
    mkdir -p /etc/nfqws2/lua
    cp -f "$tmp_lua" /etc/nfqws2/lua/tls-watchdog.lua
    chmod 0644 /etc/nfqws2/lua/tls-watchdog.lua
    backup_file "$n2_conf"
    if grep -q '# BEGIN nfqws-menu YT-Watchdog' "$n2_conf" 2>/dev/null; then
      awk '/^# BEGIN nfqws-menu YT-Watchdog/{skip=1;next}/^# END nfqws-menu YT-Watchdog/{skip=0;next}!skip' "$n2_conf" > "${MENU_TMPDIR}/n2_wd.tmp" && mv -f "${MENU_TMPDIR}/n2_wd.tmp" "$n2_conf"
    fi
    local wd_n2_init=""
    if ! grep -q 'tls-watchdog.lua' "$n2_conf" 2>/dev/null; then
      wd_n2_init="--lua-init=@/etc/nfqws2/lua/tls-watchdog.lua"
    fi
    _ensure_trailing_newline "$n2_conf"
    cat >> "$n2_conf" <<EOF
# BEGIN nfqws-menu YT-Watchdog
${wd_n2_init:+NFQWS_BASE_ARGS="\${NFQWS_BASE_ARGS} ${wd_n2_init}"
}NFQWS_ARGS_CUSTOM="\${NFQWS_ARGS_CUSTOM}
--new
--filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com
--payload=all
--in-range=-s5556 --out-range=-s16384
--lua-desync=tls_watchdog:timeout=${wd_ms}
--in-range=x --out-range=a
--payload=tls_client_hello
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:badsum:repeats=1
--lua-desync=multidisorder:pos=midsld"
# END nfqws-menu YT-Watchdog
EOF
    service_restart /etc/init.d/nfqws2-keenetic
    applied=1
  fi

  if zapret2_is_installed && command -v uci >/dev/null 2>&1; then
    mkdir -p /opt/zapret2/lua
    cp -f "$tmp_lua" /opt/zapret2/lua/tls-watchdog.lua
    chmod 0644 /opt/zapret2/lua/tls-watchdog.lua
    backup_file /etc/config/zapret2
    local cur_opt new_opt
    cur_opt=$(uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null || true)
    new_opt=$(_z2_add_yt_watchdog_opt "$cur_opt" "$wd_ms")
    uci_set_val "zapret2.config.NFQWS2_OPT" "$new_opt" 2>/dev/null || true
    uci_set_val "zapret2.config.NFQWS2_PORTS_TCP_KEEPALIVE" "443" 2>/dev/null || true
    uci commit zapret2 2>/dev/null || true
    : > "${MENU_DIR}/z2_yt_watchdog"
    [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
    applied=1
  fi

  if [ "$applied" -eq 1 ]; then
    info "Fail-fast ${wd_ms}ms для зависших GGC (tls-watchdog.lua) включён!"
  else
    warn "Не найден установленный nfqws2-keenetic или zapret2."
  fi
}

_is_valid_ipv4() {
  local ip="$1" o1 o2 o3 o4 rest
  case "$ip" in
    ''|*[!0-9.]*|.*|*.|*..*) return 1 ;;
  esac
  IFS=. read -r o1 o2 o3 o4 rest <<EOF
$ip
EOF
  [ -n "$o1" ] && [ -n "$o2" ] && [ -n "$o3" ] && [ -n "$o4" ] && [ -z "$rest" ] || return 1
  for o1 in "$o1" "$o2" "$o3" "$o4"; do
    case "$o1" in ''|*[!0-9]*|0[0-9]*) return 1 ;; esac
    [ "$o1" -ge 0 ] 2>/dev/null && [ "$o1" -le 255 ] 2>/dev/null || return 1
  done
  return 0
}

_yt_apply_ggc_nft() {
  local ip_list="$1" nft_file="$2" ips="" line
  while IFS= read -r line || [ -n "$line" ]; do
    _is_valid_ipv4 "$line" || continue
    ips="${ips}${ips:+, }${line}"
  done < "$ip_list"
  if [ -z "$ips" ]; then
    rm -f "$nft_file"
    fw4 restart >/dev/null 2>&1 || /etc/init.d/firewall restart >/dev/null 2>&1 || true
    info "Список заблокированных GGC IP пуст — правило nftables удалено."
    return 0
  fi
  cat > "$nft_file" <<EOF
chain ggc_block_fwd {
	type filter hook forward priority filter - 5; policy accept;
	ip daddr { ${ips} } tcp dport 443 counter reject with tcp reset
	ip daddr { ${ips} } udp dport 443 counter reject with icmp port-unreachable
}
EOF
  if fw4 check >/dev/null 2>&1; then
    fw4 restart >/dev/null 2>&1 || /etc/init.d/firewall restart >/dev/null 2>&1 || true
    info "Блокировка GGC IP применена (${ips}) — мгновенный TCP RST при обращении."
  else
    rm -f "$nft_file"
    error "Ошибка проверки fw4 check — правило удалено."
  fi
}

_yt_menu_ggc_nft_block() {
  local nft_file="/etc/nftables.d/99-ggc-block.nft"
  local ip_list="${MENU_DIR}/ggc_block_ips.txt"
  if [ ! -d /etc/nftables.d ] || ! command -v fw4 >/dev/null 2>&1; then
    error "Требуется firewall4 (OpenWrt 22.03+)."
    return 1
  fi
  mkdir -p "$MENU_DIR"
  touch "$ip_list"

  while :; do
    local cnt=0
    cnt=$(grep -cE '^([0-9]{1,3}\.){3}[0-9]{1,3}$' "$ip_list" 2>/dev/null) || cnt=0
    echo
    printf '%s\n' "${BOLD}── Блокировка мёртвых GGC IP в nftables (TCP RST) ──${NC}"
    printf "  Файл: %s (%s IP)\n" "$nft_file" "${CYAN}${cnt}${NC}"
    if [ "$cnt" -gt 0 ]; then
      printf "  IP:   %s\n" "$(tr '\n' ' ' < "$ip_list")"
    fi
    echo
    echo "  1) Забрать проблемные IP из лога yt-cdn-observe (/tmp/nfqws2-yt-observe/events.log)"
    echo "  2) Добавить IP вручную (один или через запятую)"
    echo "  3) Очистить все заблокированные GGC IP"
    echo "  0) Назад"
    read_menu "Выберите [0]: " || return 0
    case "$CHOICE" in
      1)
        local obs_log="/tmp/nfqws2-yt-observe/events.log" added=0 cand
        if [ ! -s "$obs_log" ]; then
          warn "Лог ${obs_log} не найден или пуст."
          pause
          continue
        fi
        for cand in $(grep -E 'no_tls_reply_seen|auto_added' "$obs_log" 2>/dev/null | grep -oE 'ip=([0-9]{1,3}\.){3}[0-9]{1,3}' | cut -d= -f2 | sort -u); do
          _is_valid_ipv4 "$cand" || continue
          if ! grep -qxF "$cand" "$ip_list" 2>/dev/null; then
            printf '%s\n' "$cand" >> "$ip_list"
            added=$((added + 1))
          fi
        done
        if [ "$added" -gt 0 ]; then
          info "Добавлено ${added} IP из лога наблюдателя."
          _yt_apply_ggc_nft "$ip_list" "$nft_file"
        else
          info "Новых проблемных IP в логе не найдено."
        fi
        pause
        ;;
      2)
        read_menu "Введите IP (или через запятую, например 79.133.77.44,79.133.77.45): " || continue
        local raw_ips item added=0 _had_f=0
        raw_ips=$(printf '%s' "$CHOICE" | tr ',;' '  ')
        case $- in *f*) _had_f=1 ;; esac
        set -f
        for item in $raw_ips; do
          if _is_valid_ipv4 "$item"; then
            if ! grep -qxF "$item" "$ip_list" 2>/dev/null; then
              printf '%s\n' "$item" >> "$ip_list"
              added=$((added + 1))
            fi
          fi
        done
        [ "$_had_f" -eq 0 ] && set +f
        [ "$added" -gt 0 ] && _yt_apply_ggc_nft "$ip_list" "$nft_file" || warn "Не распознано ни одного нового IPv4."
        pause
        ;;
      3)
        : > "$ip_list"
        _yt_apply_ggc_nft "$ip_list" "$nft_file"
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

WARP_WATCHDOG_BIN="/usr/bin/warp-watchdog.sh"
WARP_GGC_DEFAULT_SUBNETS="74.125.0.0/16 173.194.0.0/16 172.217.0.0/16"

_warp_find_iface() {
  local ifc=""
  if command -v uci >/dev/null 2>&1; then
    [ "$(uci -q get network.warp 2>/dev/null)" = "interface" ] && { echo "warp"; return 0; }
    [ "$(uci -q get network.warp0 2>/dev/null)" = "interface" ] && { echo "warp0"; return 0; }
    ifc=$(uci show network 2>/dev/null | sed -nE "s/^network\.(warp[^.=]*)\.proto=['\"]?(amneziawg|wireguard)['\"]?$/\1/p" | head -n 1)
    [ -n "$ifc" ] && { echo "$ifc"; return 0; }
    ifc=$(uci show network 2>/dev/null | sed -nE "s/^network\.([^.=]+)\.proto=['\"]?(amneziawg|wireguard)['\"]?$/\1/p" | head -n 1)
  fi
  echo "${ifc:-warp0}"
}

_warp_find_peer_section() {
  local ifc="$1" peer=""
  [ -z "$ifc" ] && return 1
  if command -v uci >/dev/null 2>&1; then
    [ -n "$(uci -q get "network.${ifc}_peer" 2>/dev/null)" ] && { echo "${ifc}_peer"; return 0; }
    peer=$(uci show network 2>/dev/null | sed -nE "s/^network\.([^.=]+)=(amneziawg|wireguard)_${ifc}$/\1/p" | head -n 1)
  fi
  echo "$peer"
}

_warp_ggc_routes_count() {
  local cnt=0
  if command -v uci >/dev/null 2>&1; then
    cnt=$(uci show network 2>/dev/null | grep -cE '^network\.warp_r[0-9]+=route$' 2>/dev/null) || cnt=0
  fi
  echo "${cnt:-0}"
}

_warp_current_subnets() {
  local sec tgt res=""
  command -v uci >/dev/null 2>&1 || return 0
  for sec in $(uci show network 2>/dev/null | sed -n 's/^network\.\(warp_r[0-9]*\)=route$/\1/p'); do
    tgt=$(uci -q get "network.${sec}.target" 2>/dev/null || true)
    [ -n "$tgt" ] && res="${res:+${res} }${tgt}"
  done
  echo "$res"
}

_warp_merge_subnets() {
  local raw="$1" item out="" _had_f=0
  raw=$(printf '%s' "$raw" | tr ',' ' ')
  case $- in *f*) _had_f=1 ;; esac
  set -f
  for item in $raw; do
    case " $out " in
      *" $item "*) ;;
      *) out="${out:+${out} }${item}" ;;
    esac
  done
  [ "$_had_f" -eq 0 ] && set +f
  echo "$out"
}

_warp_prompt_subnets() {
  local base_list="${1:-$WARP_GGC_DEFAULT_SUBNETS}" inp=""
  echo
  printf "  Базовые подсети GGC: %s\n" "${CYAN}${base_list}${NC}"
  printf "  %s\n" "${DIM}Enter — оставить эти | введите свои через пробел | '+ 142.250.0.0/15' — добавить к базовым${NC}"
  read_menu "Подсети для WARP [Enter = базовые]: " || return 1
  inp=$(printf '%s' "${CHOICE:-}" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
  if [ -z "$inp" ]; then
    REPLY_SUBNETS="$base_list"
  else
    case "$inp" in
      +*)
        inp=$(printf '%s' "${inp#+}" | sed 's/^[[:space:]]*//')
        REPLY_SUBNETS=$(_warp_merge_subnets "${base_list} ${inp}")
        ;;
      *)
        REPLY_SUBNETS=$(_warp_merge_subnets "$inp")
        ;;
    esac
  fi
  return 0
}

_warp_watchdog_enabled() {
  [ -x "$WARP_WATCHDOG_BIN" ] && grep -qE '/usr/bin/warp-watchdog\.sh' /etc/crontabs/root 2>/dev/null
}

_warp_ensure_fw_zone() {
  local ifc="$1" z_idx=""
  command -v uci >/dev/null 2>&1 || return 0
  z_idx=$(uci show firewall 2>/dev/null | sed -n "s/^firewall\.\([^.]*\)\.name=['\"]wan['\"].*/\1/p" | head -n 1)
  if [ -n "$z_idx" ] && ! uci get "firewall.${z_idx}.network" 2>/dev/null | grep -qE "(^|[[:space:]])${ifc}([[:space:]]|$)"; then
    uci add_list "firewall.${z_idx}.network=${ifc}"
    uci commit firewall
    /etc/init.d/firewall reload >/dev/null 2>&1 || true
    info "Интерфейс '${ifc}' добавлен в зону firewall 'wan' (NAT)."
  fi
}

_warp_valid_cidr() {
  local cidr="$1" ip pfx o1 o2 o3 o4 rest
  printf '%s' "$cidr" | grep -qE '^([0-9]{1,3}\.){3}[0-9]{1,3}(/[0-9]{1,2})?$' || return 1
  case "$cidr" in
    */*)
      ip="${cidr%/*}"
      pfx="${cidr#*/}"
      [ "$pfx" -ge 1 ] 2>/dev/null && [ "$pfx" -le 32 ] 2>/dev/null || return 1
      ;;
    *)
      ip="$cidr"
      ;;
  esac
  IFS='.' read -r o1 o2 o3 o4 rest <<EOF
$ip
EOF
  [ -n "$o1" ] && [ -n "$o2" ] && [ -n "$o3" ] && [ -n "$o4" ] && [ -z "$rest" ] || return 1
  for pfx in "$o1" "$o2" "$o3" "$o4"; do
    [ "$pfx" -ge 0 ] 2>/dev/null && [ "$pfx" -le 255 ] 2>/dev/null || return 1
  done
  return 0
}

_warp_apply_ggc_routes() {
  local ifc="$1" subnets="${2:-$WARP_GGC_DEFAULT_SUBNETS}" peer sec i=0 cidr rai_changed=0 valid_list="" _had_f=0
  command -v uci >/dev/null 2>&1 || { error "Требуется uci."; return 1; }
  if [ -z "$(uci -q get "network.${ifc}" 2>/dev/null)" ]; then
    error "Интерфейс '${ifc}' не найден в /etc/config/network. Используйте автонастройку [6 → 17 → 1] или настройте WARP в [14 → 5]."
    return 1
  fi
  subnets=$(printf '%s' "$subnets" | tr ',' ' ')
  case $- in *f*) _had_f=1 ;; esac
  set -f
  for cidr in $subnets; do
    if _warp_valid_cidr "$cidr"; then
      case "$cidr" in
        */*) ;;
        *) cidr="${cidr}/32" ;;
      esac
      valid_list="${valid_list:+${valid_list} }${cidr}"
      i=$((i + 1))
    else
      warn "Пропущена некорректная подсеть: ${cidr}"
    fi
  done
  [ "$_had_f" -eq 0 ] && set +f
  if [ "$i" -eq 0 ]; then
    error "Не задано ни одной корректной подсети."
    return 1
  fi
  peer=$(_warp_find_peer_section "$ifc")
  if [ -n "$peer" ] && [ "$(uci -q get "network.${peer}.route_allowed_ips" 2>/dev/null)" = "1" ]; then
    uci set "network.${peer}.route_allowed_ips=0"
    rai_changed=1
    warn "Для '${peer}' выставлен route_allowed_ips=0 (чтобы через WARP шли только зарубежные GGC, а остальное — через nfqws/zapret2)."
  fi
  for sec in $(uci show network 2>/dev/null | sed -n 's/^network\.\(warp_r[0-9]*\)=route$/\1/p'); do
    uci -q delete "network.${sec}" || true
  done
  i=0
  for cidr in $valid_list; do
    i=$((i + 1))
    uci set "network.warp_r${i}=route"
    uci set "network.warp_r${i}.interface=${ifc}"
    uci set "network.warp_r${i}.target=${cidr}"
  done
  uci commit network
  _warp_ensure_fw_zone "$ifc"
  [ "$rai_changed" -eq 1 ] && { ifdown "$ifc" >/dev/null 2>&1 || true; }
  ubus call network reload >/dev/null 2>&1 || /etc/init.d/network reload >/dev/null 2>&1 || true
  ifup "$ifc" >/dev/null 2>&1 || true
  info "Маршруты зарубежных GGC (${i} шт.) через '${ifc}' применены: ${valid_list}"
}

_warp_remove_ggc_routes() {
  local sec removed=0
  command -v uci >/dev/null 2>&1 || return 0
  for sec in $(uci show network 2>/dev/null | sed -n 's/^network\.\(warp_r[0-9]*\)=route$/\1/p'); do
    uci -q delete "network.${sec}" && removed=$((removed + 1)) || true
  done
  if [ "$removed" -gt 0 ]; then
    uci commit network
    ubus call network reload >/dev/null 2>&1 || /etc/init.d/network reload >/dev/null 2>&1 || true
    info "Удалено маршрутов WARP GGC: ${removed} шт."
  else
    info "Маршруты WARP GGC не найдены."
  fi
}

_warp_iface_is_up() {
  ip link show dev "$1" 2>/dev/null | grep -qE '[<,]UP[,>]'
}

_warp_check_tunnel_health() {
  local ifc="$1" test_ip="1.0.0.1" tmp_r=0 rc=1
  command -v curl >/dev/null 2>&1 || return 1
  _warp_iface_is_up "$ifc" || return 1
  if ! ip -4 route get "$test_ip" 2>/dev/null | grep -qE "(^|[[:space:]])dev[[:space:]]+${ifc}([[:space:]]|$)"; then
    if [ -z "$(ip -4 route show "${test_ip}/32" 2>/dev/null)" ]; then
      ip -4 route add "${test_ip}/32" dev "$ifc" 2>/dev/null && tmp_r=1
    elif [ -z "$(ip -4 route show "1.1.1.1/32" 2>/dev/null)" ]; then
      test_ip="1.1.1.1"
      ip -4 route add "${test_ip}/32" dev "$ifc" 2>/dev/null && tmp_r=1
    fi
  fi
  if curl -4 -fsS --interface "$ifc" --connect-timeout 4 --max-time 6 -o /dev/null "https://${test_ip}/cdn-cgi/trace" 2>/dev/null; then
    rc=0
  fi
  [ "$tmp_r" -eq 1 ] && ip -4 route del "${test_ip}/32" dev "$ifc" 2>/dev/null || true
  return "$rc"
}

_warp_scan_best_ep() {
  local sbin="$1" ifc="$2" p_proto p_jc p_jmin p_jmax p_i1
  p_proto=$(uci -q get "network.${ifc}.proto")
  if [ "$p_proto" = "amneziawg" ]; then
    p_jc=$(uci -q get "network.${ifc}.awg_jc")
    p_jmin=$(uci -q get "network.${ifc}.awg_jmin")
    p_jmax=$(uci -q get "network.${ifc}.awg_jmax")
    p_i1=$(uci -q get "network.${ifc}.awg_i1")
    set -- scan -proto awg -no-report -best
    [ -n "$p_jc" ] && set -- "$@" -jc "$p_jc"
    [ -n "$p_jmin" ] && set -- "$@" -jmin "$p_jmin"
    [ -n "$p_jmax" ] && set -- "$@" -jmax "$p_jmax"
    [ -n "$p_i1" ] && set -- "$@" -i1 "$p_i1"
  else
    set -- scan -proto wg -no-report -best
  fi
  (cd /tmp 2>/dev/null || true; "$sbin" "$@" 2>/dev/null) | grep -E "^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]+$" | tail -n 1
}

_warp_install_watchdog() {
  local ifc="$1" peer scan_bin=""
  peer=$(_warp_find_peer_section "$ifc")
  if [ -z "$peer" ]; then
    error "Не найдена peer-секция для интерфейса '${ifc}' в /etc/config/network."
    return 1
  fi
  if [ -x /usr/bin/warpscout ]; then
    scan_bin="/usr/bin/warpscout"
  elif [ -x /usr/bin/rrws ]; then
    scan_bin="/usr/bin/rrws"
  else
    error "Не найден сканер warpscout (/usr/bin/warpscout). Сначала установите его в меню [14 → 1]."
    return 1
  fi

  cat > "$WARP_WATCHDOG_BIN" <<EOF
#!/bin/sh
# Автомониторинг и замена endpoint для WARP (${ifc}/${peer})
PATH="/usr/sbin:/usr/bin:/sbin:/bin"

IFACE="${ifc}"
PEER="${peer}"
SCAN_BIN="${scan_bin}"

LOCK="/var/run/warp-watchdog.lock"
TMP_ROUTE_IP=""
cleanup() {
  [ -n "\$TMP_ROUTE_IP" ] && ip -4 route del "\${TMP_ROUTE_IP}/32" dev "\$IFACE" 2>/dev/null || true
  rm -f "\$LOCK"
}
if [ -f "\$LOCK" ]; then
  OLD_PID=\$(cat "\$LOCK" 2>/dev/null)
  if [ -n "\$OLD_PID" ] && kill -0 "\$OLD_PID" 2>/dev/null; then
    exit 0
  fi
fi
echo \$\$ > "\$LOCK"
trap 'cleanup' EXIT
trap 'exit 1' INT TERM HUP

check_warp() {
  local test_ip="1.0.0.1" rc=1
  ip link show dev "\$IFACE" 2>/dev/null | grep -qE '[<,]UP[,>]' || return 1
  if ! ip -4 route get "\$test_ip" 2>/dev/null | grep -qE "(^|[[:space:]])dev[[:space:]]+\${IFACE}([[:space:]]|\$)"; then
    if [ -z "\$(ip -4 route show "\${test_ip}/32" 2>/dev/null)" ]; then
      ip -4 route add "\${test_ip}/32" dev "\$IFACE" 2>/dev/null && TMP_ROUTE_IP="\$test_ip"
    elif [ -z "\$(ip -4 route show "1.1.1.1/32" 2>/dev/null)" ]; then
      test_ip="1.1.1.1"
      ip -4 route add "\${test_ip}/32" dev "\$IFACE" 2>/dev/null && TMP_ROUTE_IP="\$test_ip"
    fi
  fi
  if curl -4 -fsS --interface "\$IFACE" --connect-timeout 4 --max-time 6 -o /dev/null "https://\${test_ip}/cdn-cgi/trace" 2>/dev/null; then
    rc=0
  fi
  if [ -n "\$TMP_ROUTE_IP" ]; then
    ip -4 route del "\${TMP_ROUTE_IP}/32" dev "\$IFACE" 2>/dev/null || true
    TMP_ROUTE_IP=""
  fi
  return "\$rc"
}

if ! command -v curl >/dev/null 2>&1; then
  logger -t warp-watchdog "curl not found, skipping check"
  exit 1
fi

PROTO=\$(uci -q get "network.\${IFACE}.proto")
if [ -z "\$PROTO" ]; then
  logger -t warp-watchdog "Interface \$IFACE not found in UCI, skipping"
  exit 0
fi

if check_warp; then
  exit 0
fi

sleep 3
if check_warp; then
  exit 0
fi

[ -x "\$SCAN_BIN" ] || { logger -t warp-watchdog "Scanner not found: \$SCAN_BIN"; exit 1; }
logger -t warp-watchdog "WARP endpoint unreachable on \$IFACE, scanning for a new endpoint..."

JC=\$(uci -q get "network.\${IFACE}.awg_jc")
JMIN=\$(uci -q get "network.\${IFACE}.awg_jmin")
JMAX=\$(uci -q get "network.\${IFACE}.awg_jmax")
I1=\$(uci -q get "network.\${IFACE}.awg_i1")
cd /tmp || exit 1
if [ "\$PROTO" = "amneziawg" ]; then
  set -- scan -proto awg -no-report -best
  [ -n "\$JC" ] && set -- "\$@" -jc "\$JC"
  [ -n "\$JMIN" ] && set -- "\$@" -jmin "\$JMIN"
  [ -n "\$JMAX" ] && set -- "\$@" -jmax "\$JMAX"
  [ -n "\$I1" ] && set -- "\$@" -i1 "\$I1"
else
  set -- scan -proto wg -no-report -best
fi
BEST=\$("\$SCAN_BIN" "\$@" 2>/dev/null | grep -E "^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]+\$" | tail -n 1)

if [ -z "\$BEST" ]; then
  logger -t warp-watchdog "Scan failed: no working endpoint found"
  exit 1
fi

NEW_IP="\${BEST%:*}"
NEW_PORT="\${BEST##*:}"
CUR_IP=\$(uci -q get "network.\${PEER}.endpoint_host")
CUR_PORT=\$(uci -q get "network.\${PEER}.endpoint_port")

if [ "\$NEW_IP" = "\$CUR_IP" ] && [ "\$NEW_PORT" = "\$CUR_PORT" ]; then
  logger -t warp-watchdog "Best endpoint unchanged (\$BEST), restarting \$IFACE"
  ifdown "\$IFACE" >/dev/null 2>&1 || true
  ubus call network reload >/dev/null 2>&1 || /etc/init.d/network reload >/dev/null 2>&1 || true
  ifup "\$IFACE" >/dev/null 2>&1 || true
  exit 0
fi

uci set "network.\${PEER}.endpoint_host=\$NEW_IP"
uci set "network.\${PEER}.endpoint_port=\$NEW_PORT"
uci commit network
ifdown "\$IFACE" >/dev/null 2>&1 || true
ubus call network reload >/dev/null 2>&1 || /etc/init.d/network reload >/dev/null 2>&1 || true
ifup "\$IFACE" >/dev/null 2>&1 || true
logger -t warp-watchdog "Switched WARP endpoint from \${CUR_IP}:\${CUR_PORT} to \${NEW_IP}:\${NEW_PORT}"
EOF
  chmod 755 "$WARP_WATCHDOG_BIN"

  mkdir -p /etc/crontabs "$MENU_TMPDIR" 2>/dev/null || true
  touch /etc/crontabs/root
  if grep -qE '/usr/bin/warp-watchdog\.sh' /etc/crontabs/root 2>/dev/null; then
    grep -vE '/usr/bin/warp-watchdog\.sh' /etc/crontabs/root > "${MENU_TMPDIR}/cron_warp.tmp" || true
    mv -f "${MENU_TMPDIR}/cron_warp.tmp" /etc/crontabs/root
  fi
  echo "*/5 * * * * ${WARP_WATCHDOG_BIN}" >> /etc/crontabs/root
  chmod 600 /etc/crontabs/root 2>/dev/null || true
  /etc/init.d/cron enable >/dev/null 2>&1 || true
  /etc/init.d/cron restart >/dev/null 2>&1 || true
  info "WARP Watchdog установлен (${WARP_WATCHDOG_BIN}) и добавлен в cron (проверка каждые 5 минут)."
}

_warp_remove_watchdog() {
  rm -f "$WARP_WATCHDOG_BIN" /var/run/warp-watchdog.lock 2>/dev/null || true
  if [ -f /etc/crontabs/root ] && grep -qE '/usr/bin/warp-watchdog\.sh' /etc/crontabs/root 2>/dev/null; then
    mkdir -p "$MENU_TMPDIR" 2>/dev/null || true
    grep -vE '/usr/bin/warp-watchdog\.sh' /etc/crontabs/root > "${MENU_TMPDIR}/cron_warp.tmp" || true
    mv -f "${MENU_TMPDIR}/cron_warp.tmp" /etc/crontabs/root
    chmod 600 /etc/crontabs/root 2>/dev/null || true
    /etc/init.d/cron restart >/dev/null 2>&1 || true
  fi
  info "WARP Watchdog отключён и удалён из cron."
}

_warp_manual_switch_ep() {
  local ifc="$1" peer="$2" sbin="" best new_ip new_port old_ip old_port w=0
  [ -x /usr/bin/warpscout ] && sbin="/usr/bin/warpscout"
  [ -z "$sbin" ] && [ -x /usr/bin/rrws ] && sbin="/usr/bin/rrws"
  [ -n "$sbin" ] && [ -n "$peer" ] || return 1
  old_ip=$(uci -q get "network.${peer}.endpoint_host" || true)
  old_port=$(uci -q get "network.${peer}.endpoint_port" || true)
  info "Сканирование лучшего endpoint..."
  best=$(_warp_scan_best_ep "$sbin" "$ifc")
  if [ -n "$best" ]; then
    new_ip="${best%:*}"; new_port="${best##*:}"
    uci set "network.${peer}.endpoint_host=${new_ip}"
    uci set "network.${peer}.endpoint_port=${new_port}"
    uci commit network
    ifdown "$ifc" >/dev/null 2>&1 || true
    ubus call network reload >/dev/null 2>&1 || /etc/init.d/network reload >/dev/null 2>&1 || true
    ifup "$ifc" >/dev/null 2>&1 || true
    while [ "$w" -lt 6 ]; do
      _warp_iface_is_up "$ifc" && break
      sleep 1
      w=$((w + 1))
    done
    sleep 1
    if _warp_check_tunnel_health "$ifc"; then
      info "Endpoint обновлён на ${new_ip}:${new_port} и проверен."
      return 0
    else
      if [ -n "$old_ip" ] && [ -n "$old_port" ] && { [ "$new_ip" != "$old_ip" ] || [ "$new_port" != "$old_port" ]; }; then
        warn "Новый endpoint ${new_ip}:${new_port} не отвечает — откат к прежнему (${old_ip}:${old_port})."
        uci set "network.${peer}.endpoint_host=${old_ip}"
        uci set "network.${peer}.endpoint_port=${old_port}"
        uci commit network
        ifdown "$ifc" >/dev/null 2>&1 || true
        ubus call network reload >/dev/null 2>&1 || /etc/init.d/network reload >/dev/null 2>&1 || true
        ifup "$ifc" >/dev/null 2>&1 || true
        w=0
        while [ "$w" -lt 6 ]; do
          _warp_iface_is_up "$ifc" && break
          sleep 1
          w=$((w + 1))
        done
      else
        warn "Endpoint ${new_ip}:${new_port} не отвечает."
      fi
      return 1
    fi
  else
    warn "Рабочий endpoint не найден."
    return 1
  fi
}

_warp_collect_raw_ggc_cidrs() {
  local raw_ips="" ip pfx cidrs="" f
  for f in /opt/zapret2/ipset/youtube-cdn-ip.list /etc/nfqws2/lists/youtube-cdn-ip.list; do
    [ -s "$f" ] && raw_ips="${raw_ips} $(grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' "$f" 2>/dev/null || true)"
  done
  if [ -s /tmp/nfqws2-yt-observe/events.log ]; then
    raw_ips="${raw_ips} $(grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' /tmp/nfqws2-yt-observe/events.log 2>/dev/null | tail -n 100 || true)"
  fi
  if command -v nslookup >/dev/null 2>&1; then
    for f in redirector.googlevideo.com rr1---sn-4g5e6nze.googlevideo.com rr2---sn-4g5e6nze.googlevideo.com rr3---sn-aj5go5-5p.googlevideo.com; do
      raw_ips="${raw_ips} $(nslookup "$f" 2>/dev/null | awk '/^Name:/{ok=1; next} ok && /^Address/{for(i=1;i<=NF;i++) if($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) print $i}' || true)"
    done
  fi
  for ip in $raw_ips; do
    _warp_valid_cidr "${ip}/32" || continue
    case "$ip" in
      127.*|10.*|192.168.*|0.*) continue ;;
      172.1[6-9].*|172.2[0-9].*|172.3[0-1].*) continue ;;
    esac
    pfx="${ip%.*.*}.0.0/16"
    case " $cidrs " in
      *" $pfx "*) ;;
      *) cidrs="${cidrs:+${cidrs} }${pfx}" ;;
    esac
  done
  echo "$cidrs"
}

_warp_is_known_google_foreign_cidr() {
  case "$1" in
    74.125.*|173.194.*|172.217.*|142.250.*|142.251.*|216.58.*|108.177.*|209.85.*|64.233.*|192.178.*) return 0 ;;
    *) return 1 ;;
  esac
}

_warp_geoip_lookup() {
  local ip="$1" need_isp="${2:-0}" out="" cc="" isp=""
  REPLY_GEO=""
  if [ "${_WARP_GEO_PROV:-auto}" != "offline" ] && command -v curl >/dev/null 2>&1; then
    case "${_WARP_GEO_PROV:-auto}" in
      auto|ipapi)
        if [ "$need_isp" -eq 1 ]; then
          out=$(curl -4 -fsS --max-time 2 "http://ip-api.com/line/${ip}?fields=countryCode,isp" 2>/dev/null | tr -d '\r' | tr '\n' ' ' | sed 's/[[:space:]]*$//' || true)
        else
          out=$(curl -4 -fsS --max-time 2 "http://ip-api.com/line/${ip}?fields=countryCode" 2>/dev/null | tr -d ' \t\r\n' || true)
        fi
        if printf '%s' "$out" | grep -qE '^[A-Z]{2}([[:space:]]|$)'; then
          _WARP_GEO_PROV="ipapi"
          REPLY_GEO="$out"
          return 0
        fi
        ;;
    esac
    case "${_WARP_GEO_PROV:-auto}" in
      auto|ipapi|ipinfo)
        cc=$(curl -4 -fsS --max-time 2 "https://ipinfo.io/${ip}/country" 2>/dev/null | tr -d ' \t\r\n' || true)
        if printf '%s' "$cc" | grep -qE '^[A-Z]{2}$'; then
          _WARP_GEO_PROV="ipinfo"
          if [ "$need_isp" -eq 1 ]; then
            isp=$(curl -4 -fsS --max-time 2 "https://ipinfo.io/${ip}/org" 2>/dev/null | tr -d '\r\n' || true)
            REPLY_GEO="${cc}${isp:+ $isp}"
          else
            REPLY_GEO="$cc"
          fi
          return 0
        fi
        ;;
    esac
    case "${_WARP_GEO_PROV:-auto}" in
      auto|ipapi|ipinfo|countryis)
        cc=$(curl -4 -fsS --max-time 2 "https://api.country.is/${ip}" 2>/dev/null | sed -n 's/.*"country"[[:space:]]*:[[:space:]]*"\([A-Z][A-Z]\)".*/\1/p' | head -n 1 || true)
        if [ -n "$cc" ]; then
          _WARP_GEO_PROV="countryis"
          REPLY_GEO="$cc"
          return 0
        fi
        ;;
    esac
    _WARP_GEO_PROV="offline"
  fi
  if _warp_is_known_google_foreign_cidr "$ip"; then
    REPLY_GEO="GOOGLE_FOREIGN"
  fi
}

_warp_auto_foreign_ggc() {
  local cidrs c foreign=""
  info "Автоопределение ваших зарубежных подсетей GGC (DNS + лог наблюдателя)..." >&2
  cidrs=$(_warp_collect_raw_ggc_cidrs)
  _WARP_GEO_PROV="auto"
  if [ -n "$cidrs" ]; then
    for c in $cidrs; do
      _warp_geoip_lookup "${c%.*.*}.1.1" 0
      case "$REPLY_GEO" in
        ""|RU|RU\ *) ;;
        *) foreign="${foreign:+${foreign} }${c}" ;;
      esac
    done
  fi
  if [ "${_WARP_GEO_PROV:-}" = "offline" ]; then
    warn "GeoIP-сервисы недоступны/заблокированы — использован офлайн-фильтр известных зарубежных подсетей Google." >&2
  fi
  if [ -n "$foreign" ]; then
    info "Найдены зарубежные подсети GGC: ${foreign}" >&2
    _warp_merge_subnets "${foreign} ${WARP_GGC_DEFAULT_SUBNETS}"
  else
    _warp_merge_subnets "${WARP_GGC_DEFAULT_SUBNETS}"
  fi
}

_warp_detect_ggc_subnets() {
  local ifc="$1" cidrs="" c cur_subs
  info "Сбор IP-адресов GGC из логов наблюдателя и DNS..."
  cidrs=$(_warp_collect_raw_ggc_cidrs)
  if [ -z "$cidrs" ]; then
    warn "Подсети GGC не найдены (включите [6 → 12] Автонаблюдатель CDN или проверьте DNS)."
    return 0
  fi
  cur_subs=$(_warp_current_subnets)
  echo
  printf '%s\n' "${BOLD}Найденные /16 подсети GGC:${NC}"
  local i=0 geo="" map="" auto_foreign=""
  _WARP_GEO_PROV="auto"
  for c in $cidrs; do
    i=$((i + 1))
    _warp_geoip_lookup "${c%.*.*}.1.1" 1
    geo="$REPLY_GEO"
    local mark=""
    case " $cur_subs " in
      *" $c "*) mark=" ${GREEN}[уже в WARP]${NC}" ;;
    esac
    printf "  %2d) %-16s %s%s\n" "$i" "$c" "${geo:+${DIM}[$geo]${NC}}" "$mark"
    map="${map}${i}|${c}
"
    case "$geo" in
      RU\ *|RU) ;;
      *) [ -n "$geo" ] && auto_foreign="${auto_foreign:+${auto_foreign} }${c}" ;;
    esac
  done
  if [ "${_WARP_GEO_PROV:-}" = "offline" ]; then
    warn "GeoIP-сервисы недоступны/заблокированы — использован офлайн-фильтр известных зарубежных подсетей Google."
  fi
  echo
  if [ -n "$auto_foreign" ]; then
    printf "  Автоопределены зарубежные: %s\n" "${CYAN}${auto_foreign}${NC}"
    echo "  Введите номера через пробел, 'all' (все зарубежные) или Enter для отмены:"
  else
    echo "  Введите номера через пробел для добавления в WARP (Enter — отмена):"
  fi
  read_menu "Выбор: " || return 0
  [ -z "$CHOICE" ] && return 0
  local add_list="" tok picked _had_f=0
  if [ "$CHOICE" = "all" ] && [ -n "$auto_foreign" ]; then
    add_list="$auto_foreign"
  else
    case $- in *f*) _had_f=1 ;; esac
    set -f
    for tok in $(printf '%s' "$CHOICE" | tr ',' ' '); do
      picked=$(printf '%s' "$map" | awk -F'|' -v n="$tok" '$1 == n {print $2; exit}')
      [ -n "$picked" ] && add_list="${add_list:+${add_list} }${picked}"
    done
    [ "$_had_f" -eq 0 ] && set +f
  fi
  [ -z "$add_list" ] && { warn "Ничего не выбрано."; return 0; }
  _warp_apply_ggc_routes "$ifc" "$(_warp_merge_subnets "${cur_subs} ${add_list}")"
}

_warp_awg_ready() {
  [ -n "$(find /lib/modules -name '*amneziawg*' 2>/dev/null | head -1)" ] || [ -d /sys/module/amneziawg ] || return 1
  [ -f /lib/netifd/proto/amneziawg.sh ] || return 1
  command -v awg >/dev/null 2>&1
}

_warp_wg_ready() {
  { [ -n "$(find /lib/modules -name '*wireguard*' 2>/dev/null | head -1)" ] || [ -d /sys/module/wireguard ]; } || return 1
  [ -f /lib/netifd/proto/wireguard.sh ] || return 1
  command -v wg >/dev/null 2>&1
}

_warp_apply_conf_to_uci() {
  local ifc="${1:-warp0}" conf="${2:-$WS_CONF_OUT}"
  [ -s "$conf" ] || { error "Конфиг WARP не найден: ${conf}"; return 1; }
  local priv pub addr mtu ep ep_host ep_port jc jmin jmax s1 s2 h1 h2 h3 h4 i1 proto="wireguard" peer_sec peer_name old_peer
  priv=$(ws_conf_get "$conf" "PrivateKey")
  addr=$(ws_conf_get "$conf" "Address" | cut -d, -f1 | tr -d ' ')
  mtu=$(ws_conf_get "$conf" "MTU")
  pub=$(ws_conf_get "$conf" "PublicKey")
  ep=$(ws_conf_get "$conf" "Endpoint")
  case "$ep" in
    \[*\]:*) ep_host="${ep#\[}"; ep_host="${ep_host%%\]:*}"; ep_port="${ep##*:}" ;;
    *:*)     ep_host="${ep%:*}"; ep_port="${ep##*:}" ;;
    *)       ep_host="$ep"; ep_port="" ;;
  esac
  [ -z "$mtu" ] && mtu="1280"
  case "$ep_port" in
    ''|*[!0-9]*) ep_port="" ;;
  esac
  if [ -z "$priv" ] || [ -z "$pub" ] || [ -z "$addr" ] || [ -z "$ep_host" ] || [ -z "$ep_port" ]; then
    error "Не удалось разобрать ${conf}."
    return 1
  fi
  if _warp_awg_ready; then
    proto="amneziawg"
    jc=$(ws_conf_get "$conf" "Jc")
    jmin=$(ws_conf_get "$conf" "Jmin")
    jmax=$(ws_conf_get "$conf" "Jmax")
    s1=$(ws_conf_get "$conf" "S1")
    s2=$(ws_conf_get "$conf" "S2")
    h1=$(ws_conf_get "$conf" "H1")
    h2=$(ws_conf_get "$conf" "H2")
    h3=$(ws_conf_get "$conf" "H3")
    h4=$(ws_conf_get "$conf" "H4")
    i1=$(ws_conf_get "$conf" "I1")
  fi
  peer_sec="${proto}_${ifc}"
  peer_name="${ifc}_peer"

  for old_peer in $(uci show network 2>/dev/null | sed -nE "s/^network\.([^.=]+)=(amneziawg|wireguard)_${ifc}$/\1/p"); do
    uci -q delete "network.${old_peer}" || true
  done
  uci -q delete "network.${ifc}" || true
  uci -q delete "network.${peer_name}" || true
  uci set "network.${ifc}=interface"
  uci set "network.${ifc}.proto=${proto}"
  uci set "network.${ifc}.private_key=${priv}"
  uci add_list "network.${ifc}.addresses=${addr}"
  uci set "network.${ifc}.mtu=${mtu}"
  if [ "$proto" = "amneziawg" ]; then
    [ -n "$jc" ]   && uci set "network.${ifc}.awg_jc=${jc}"
    [ -n "$jmin" ] && uci set "network.${ifc}.awg_jmin=${jmin}"
    [ -n "$jmax" ] && uci set "network.${ifc}.awg_jmax=${jmax}"
    [ -n "$s1" ]   && uci set "network.${ifc}.awg_s1=${s1}"
    [ -n "$s2" ]   && uci set "network.${ifc}.awg_s2=${s2}"
    [ -n "$h1" ]   && uci set "network.${ifc}.awg_h1=${h1}"
    [ -n "$h2" ]   && uci set "network.${ifc}.awg_h2=${h2}"
    [ -n "$h3" ]   && uci set "network.${ifc}.awg_h3=${h3}"
    [ -n "$h4" ]   && uci set "network.${ifc}.awg_h4=${h4}"
    [ -n "$i1" ]   && uci set "network.${ifc}.awg_i1=${i1}"
  fi
  uci set "network.${peer_name}=${peer_sec}"
  uci set "network.${peer_name}.public_key=${pub}"
  uci set "network.${peer_name}.endpoint_host=${ep_host}"
  uci set "network.${peer_name}.endpoint_port=${ep_port}"
  uci set "network.${peer_name}.persistent_keepalive=25"
  uci add_list "network.${peer_name}.allowed_ips=0.0.0.0/0"
  uci set "network.${peer_name}.route_allowed_ips=0"
  uci commit network
  _warp_ensure_fw_zone "$ifc"
  command -v modprobe >/dev/null 2>&1 && modprobe "$proto" >/dev/null 2>&1 || true
  ifdown "$ifc" >/dev/null 2>&1 || true
  ubus call network reload >/dev/null 2>&1 || /etc/init.d/network reload >/dev/null 2>&1 || true
  ifup "$ifc" >/dev/null 2>&1 || true
  local w=0
  while [ "$w" -lt 6 ]; do
    _warp_iface_is_up "$ifc" && break
    sleep 1
    w=$((w + 1))
  done
  info "Интерфейс '${ifc}' (${proto}, endpoint: ${ep_host}:${ep_port}, route_allowed_ips=0) настроен."
}

_warp_auto_bootstrap() {
  local ifc="${1:-warp0}" scan_bin="" proto="wireguard" pkg_updated=0 installed_proto_pkg=0
  command -v uci >/dev/null 2>&1 || { error "Требуется OpenWrt (uci)."; return 1; }

  # 1. Проверяем/ставим kmod-amneziawg + amneziawg-tools (или fallback на WireGuard)
  if ! _warp_awg_ready; then
    info "AmneziaWG не найден — пробую установить kmod-amneziawg и amneziawg-tools..."
    pkg_update >/dev/null 2>&1 || true
    pkg_updated=1
    pkg_install kmod-amneziawg amneziawg-tools >/dev/null 2>&1 && installed_proto_pkg=1 || true
    if ! _warp_awg_ready && [ "${CLI_MODE:-0}" -eq 0 ]; then
      if confirm_yes "kmod-amneziawg не найден в стандартном фиде. Запустить установщик awg-openwrt (иначе использую WireGuard)?"; then
        run_awg_install && installed_proto_pkg=1 || true
      fi
    fi
    if ! _warp_awg_ready && ! _warp_wg_ready; then
      warn "Использую стандартный WireGuard (установка kmod-wireguard + wireguard-tools)..."
      pkg_install kmod-wireguard wireguard-tools && installed_proto_pkg=1 || true
    fi
  fi
  if _warp_awg_ready; then
    proto="amneziawg"
  elif _warp_wg_ready; then
    proto="wireguard"
  else
    error "Не удалось установить ни AmneziaWG, ни WireGuard. Попробуйте установить AmneziaWG вручную в меню [17]."
    return 1
  fi
  if [ "$installed_proto_pkg" -eq 1 ]; then
    command -v modprobe >/dev/null 2>&1 && modprobe "$proto" >/dev/null 2>&1 || true
    ubus call network reload >/dev/null 2>&1 || /etc/init.d/network reload >/dev/null 2>&1 || true
    sleep 1
  fi

  # 1.5. Убеждаемся, что установлен curl (нужен для проверки туннеля и warp-watchdog)
  if ! command -v curl >/dev/null 2>&1; then
    info "Установка curl для проверки туннеля WARP..."
    [ "$pkg_updated" -eq 0 ] && { pkg_update >/dev/null 2>&1 || true; pkg_updated=1; }
    pkg_install curl || true
  fi

  # 2. Проверяем/ставим warpscout
  if [ -x /usr/bin/warpscout ]; then
    scan_bin="/usr/bin/warpscout"
  elif [ -x /usr/bin/rrws ]; then
    scan_bin="/usr/bin/rrws"
  else
    info "Установка warpscout..."
    ws_do_install || return 1
    scan_bin="$WS_BIN"
  fi

  # 3. Если UCI-интерфейса ещё нет — регистрируем аккаунт, сканируем endpoint и создаём интерфейс
  if [ -z "$(uci -q get "network.${ifc}" 2>/dev/null)" ]; then
    mkdir -p "$WS_DATA_DIR"
    if [ ! -s "$WS_ACCOUNT_FILE" ]; then
      info "Регистрация нового WARP-аккаунта..."
      (cd "$WS_DATA_DIR" && "$scan_bin" register -a "$WS_ACCOUNT_FILE") || { error "Не удалось зарегистрировать WARP-аккаунт."; return 1; }
    fi
    local need_scan=0
    [ ! -s "$WS_CONF_OUT" ] && need_scan=1
    if [ "$need_scan" -eq 0 ] && [ "$proto" = "amneziawg" ] && [ -z "$(ws_conf_get "$WS_CONF_OUT" "Jc")" ]; then
      need_scan=1
    fi
    if [ "$need_scan" -eq 1 ]; then
      info "Поиск рабочего endpoint WARP (${proto})..."
      set -- scan -o "$WS_SCAN_OUT" -a "$WS_ACCOUNT_FILE" -conf "$WS_CONF_OUT" -no-report -best
      if [ "$proto" = "amneziawg" ]; then
        set -- "$@" -proto awg
        if ws_load_junk; then
          [ -n "$WS_JC" ]   && set -- "$@" -jc "$WS_JC"
          [ -n "$WS_JMIN" ] && set -- "$@" -jmin "$WS_JMIN"
          [ -n "$WS_JMAX" ] && set -- "$@" -jmax "$WS_JMAX"
          [ -n "$WS_I1" ]   && set -- "$@" -i1 "$WS_I1"
        fi
      else
        set -- "$@" -proto wg
      fi
      (cd "$WS_DATA_DIR" && "$scan_bin" "$@") || { error "Не удалось подобрать рабочий endpoint WARP."; return 1; }
    fi
    _warp_apply_conf_to_uci "$ifc" "$WS_CONF_OUT" || return 1
    if ! _warp_iface_is_up "$ifc"; then
      warn "Не удалось поднять '${ifc}' (${proto}). Диагностика ifstatus ${ifc}:"
      ifstatus "$ifc" 2>/dev/null | grep -E '"errors"|"code"|"up"|"pending"' | head -n 6 | sed 's/^/  /' || true
      ifstatus "$ifc" 2>/dev/null | grep -q 'INVALID_PROTO' && warn "netifd ещё не подхватил протокол '${proto}' — выполните: /etc/init.d/network restart"
      logread -e "$ifc" -e netifd -e wireguard -e amneziawg 2>/dev/null | tail -n 5 | sed 's/^/  /' || true
      error "Интерфейс '${ifc}' не поднят. Маршруты GGC и Watchdog НЕ включены, чтобы не сломать YouTube!"
      return 1
    fi
    info "Проверка работы туннеля '${ifc}'..."
    sleep 2
    if _warp_check_tunnel_health "$ifc"; then
      info "Туннель '${ifc}' проверен и работает!"
    else
      sleep 2
      if _warp_check_tunnel_health "$ifc"; then
        info "Туннель '${ifc}' проверен и работает!"
      elif [ "$need_scan" -eq 0 ] && {
        local new_peer
        new_peer=$(_warp_find_peer_section "$ifc")
        warn "Endpoint из существующего ${WS_CONF_OUT} не отвечает — подбираю новый рабочий endpoint..."
        [ -n "$new_peer" ] && _warp_manual_switch_ep "$ifc" "$new_peer"
      }; then
        info "Туннель '${ifc}' проверен и работает!"
      else
        error "Туннель '${ifc}' (${proto}) не отвечает (провайдер может блокировать ${proto} без обфускации). Маршруты GGC и Watchdog НЕ включены, чтобы не сломать YouTube!"
        return 1
      fi
    fi
  else
    # Интерфейс уже есть в UCI — убеждаемся, что он поднят и отвечает
    if ! _warp_iface_is_up "$ifc"; then
      local cur_proto w=0
      cur_proto=$(uci -q get "network.${ifc}.proto")
      info "Интерфейс '${ifc}' (${cur_proto:-?}) сейчас DOWN — пробую поднять..."
      command -v modprobe >/dev/null 2>&1 && [ -n "$cur_proto" ] && modprobe "$cur_proto" >/dev/null 2>&1 || true
      _warp_ensure_fw_zone "$ifc"
      ubus call network reload >/dev/null 2>&1 || /etc/init.d/network reload >/dev/null 2>&1 || true
      ifup "$ifc" >/dev/null 2>&1 || true
      while [ "$w" -lt 6 ]; do
        _warp_iface_is_up "$ifc" && break
        sleep 1
        w=$((w + 1))
      done
      if ! _warp_iface_is_up "$ifc"; then
        warn "Не удалось поднять '${ifc}'. Диагностика ifstatus ${ifc}:"
        ifstatus "$ifc" 2>/dev/null | grep -E '"errors"|"code"|"up"|"pending"' | head -n 6 | sed 's/^/  /' || true
        ifstatus "$ifc" 2>/dev/null | grep -q 'INVALID_PROTO' && warn "netifd не видит протокол '${cur_proto:-?}' — выполните: /etc/init.d/network restart"
        logread -e "$ifc" -e netifd -e wireguard -e amneziawg 2>/dev/null | tail -n 5 | sed 's/^/  /' || true
        error "Интерфейс '${ifc}' не поднят. Маршруты GGC и Watchdog НЕ включены, чтобы не сломать YouTube!"
        return 1
      fi
    fi
    if ! _warp_check_tunnel_health "$ifc"; then
      local cur_peer cur_p
      cur_peer=$(_warp_find_peer_section "$ifc")
      cur_p=$(uci -q get "network.${ifc}.proto")
      warn "Туннель '${ifc}' (${cur_p:-?}) поднят, но endpoint не отвечает — подбираю рабочий endpoint..."
      if [ -n "$cur_peer" ] && _warp_manual_switch_ep "$ifc" "$cur_peer"; then
        info "Туннель '${ifc}' проверен и работает!"
      else
        error "Рабочий WARP endpoint не найден (возможна блокировка ${cur_p:-WireGuard} без kmod-amneziawg). Маршруты GGC и Watchdog НЕ включены, чтобы не сломать YouTube!"
        return 1
      fi
    fi
  fi
  return 0
}

menu_warp_ggc_routing() {
  local ifc
  ifc=$(_warp_find_iface)
  while :; do
    local peer="" ep="—" rai="—" r_cnt=0 cur_subs="" wd_st="${DIM}выключен${NC}" if_st="${RED}не найден${NC}" scan_st="${RED}нет${NC}"
    if [ -n "$(uci -q get "network.${ifc}" 2>/dev/null)" ]; then
      if _warp_iface_is_up "$ifc"; then
        if_st="${GREEN}${ifc} (UP)${NC}"
      else
        if_st="${YELLOW}${ifc} (DOWN)${NC}"
      fi
      peer=$(_warp_find_peer_section "$ifc")
      if [ -n "$peer" ]; then
        ep="$(uci -q get "network.${peer}.endpoint_host" || echo '?'):$(uci -q get "network.${peer}.endpoint_port" || echo '?')"
        rai="$(uci -q get "network.${peer}.route_allowed_ips" || echo '0')"
      fi
    fi
    r_cnt=$(_warp_ggc_routes_count)
    cur_subs=$(_warp_current_subnets)
    _warp_watchdog_enabled && wd_st="${GREEN}включён (cron каждые 5 мин)${NC}"
    [ -x /usr/bin/warpscout ] && scan_st="${GREEN}/usr/bin/warpscout${NC}"
    [ -x /usr/bin/rrws ] && [ "$scan_st" = "${RED}нет${NC}" ] && scan_st="${GREEN}/usr/bin/rrws${NC}"

    echo
    printf '%s\n' "${BOLD}── Зарубежные GGC-кэши через WARP + Watchdog ──${NC}"
    printf "  Интерфейс WARP:      %s  ${DIM}(endpoint: %s, route_allowed_ips=%s)${NC}\n" "$if_st" "$ep" "$rai"
    printf "  Маршруты GGC → WARP: %s\n" "$( [ "$r_cnt" -gt 0 ] && printf '%s' "${GREEN}включены (${r_cnt} шт.: ${cur_subs})${NC}" || printf '%s' "${DIM}выключены${NC}" )"
    printf "  WARP Watchdog:       %s\n" "$wd_st"
    printf "  Сканер endpoint:     %s\n\n" "$scan_st"
    echo "  1) Включить всё сразу: автоопределение зарубежных GGC + Watchdog (5 мин)"
    echo "  2) Настроить / добавить / удалить маршруты GGC через WARP"
    echo "  3) Включить / выключить WARP Watchdog (cron 5 мин)"
    echo "  4) Проверить WARP сейчас (curl --interface ${ifc}) / принудительно сменить endpoint"
    echo "  5) Показать лог warp-watchdog (logread)"
    echo "  6) Полный откат (удалить маршруты GGC и отключить Watchdog)"
    echo "  7) Найти подсети GGC (из лога наблюдателя / DNS) и добавить в WARP"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        if _warp_auto_bootstrap "$ifc"; then
          local auto_subs
          auto_subs=$(_warp_auto_foreign_ggc)
          [ -n "$cur_subs" ] && auto_subs=$(_warp_merge_subnets "${cur_subs} ${auto_subs}")
          _warp_apply_ggc_routes "$ifc" "$auto_subs" && _warp_install_watchdog "$ifc"
        fi
        pause
        ;;
      2)
        if [ "$r_cnt" -gt 0 ]; then
          echo "  Текущие подсети: ${cur_subs}"
          echo "  1) Задать/заменить подсети   2) Добавить подсети к текущим   3) Удалить все маршруты"
          read_menu "Выбор [1-3]: " || continue
          case "$CHOICE" in
            1)
              _warp_auto_bootstrap "$ifc" || { pause; continue; }
              _warp_prompt_subnets "$cur_subs" && _warp_apply_ggc_routes "$ifc" "$REPLY_SUBNETS"
              ;;
            2)
              _warp_auto_bootstrap "$ifc" || { pause; continue; }
              read_menu "Какие подсети добавить (через пробел): " || continue
              [ -n "$CHOICE" ] && _warp_apply_ggc_routes "$ifc" "$(_warp_merge_subnets "${cur_subs} ${CHOICE}")"
              ;;
            3) _warp_remove_ggc_routes ;;
          esac
        else
          _warp_auto_bootstrap "$ifc" || { pause; continue; }
          _warp_prompt_subnets "$WARP_GGC_DEFAULT_SUBNETS" && _warp_apply_ggc_routes "$ifc" "$REPLY_SUBNETS"
        fi
        pause
        ;;
      3)
        if _warp_watchdog_enabled; then
          _warp_remove_watchdog
        else
          _warp_auto_bootstrap "$ifc" && _warp_install_watchdog "$ifc"
        fi
        pause
        ;;
      4)
        if ! _warp_iface_is_up "$ifc"; then
          warn "Интерфейс '${ifc}' не поднят."
        elif _warp_check_tunnel_health "$ifc"; then
          info "Туннель '${ifc}' отвечает нормально (endpoint: ${ep})."
          if { [ -x /usr/bin/warpscout ] || [ -x /usr/bin/rrws ]; } && [ -n "$peer" ] && confirm_no "Принудительно подобрать новый лучший endpoint прямо сейчас?"; then
            _warp_manual_switch_ep "$ifc" "$peer"
          fi
        else
          warn "Туннель '${ifc}' не отвечает!"
          if [ -x "$WARP_WATCHDOG_BIN" ] && confirm_yes "Запустить ${WARP_WATCHDOG_BIN} для автозамены endpoint?"; then
            "$WARP_WATCHDOG_BIN"
            info "Готово. Проверьте logread -e warp-watchdog."
          elif { [ -x /usr/bin/warpscout ] || [ -x /usr/bin/rrws ]; } && [ -n "$peer" ] && confirm_yes "Подобрать новый лучший endpoint через warpscout?"; then
            _warp_manual_switch_ep "$ifc" "$peer"
          fi
        fi
        pause
        ;;
      5)
        logread -e warp-watchdog 2>/dev/null | tail -n 25 || true
        pause
        ;;
      6)
        _warp_remove_ggc_routes
        _warp_remove_watchdog
        pause
        ;;
      7)
        _warp_auto_bootstrap "$ifc" || { pause; continue; }
        _warp_detect_ggc_subnets "$ifc"
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

menu_youtube_ggc_fix() {
  local quic_nft="/etc/nftables.d/90-nfqws-block-quic.nft"
  local ggc_conf="/etc/dnsmasq.d/nfqws-yt-ggc.conf"
  while :; do
    local quic_st="${DIM}выключен${NC}" ggc_cnt=0 doh_st="${DIM}не установлен${NC}" yt_prof="${DIM}выключен${NC}"
    [ -f "$quic_nft" ] && quic_st="${GREEN}включён (UDP/443 → reject)${NC}"
    [ -f "$ggc_conf" ] && { ggc_cnt=$(grep -c '^address=/' "$ggc_conf" 2>/dev/null) || ggc_cnt=0; }
    if pkg_is_installed "https-dns-proxy" || [ -x /etc/init.d/https-dns-proxy ]; then
      pidof https-dns-proxy >/dev/null 2>&1 && doh_st="${GREEN}активен ($(doh_proxy_status))${NC}" || doh_st="${YELLOW}остановлен${NC}"
    fi
    if grep -q '# YT-Fix: circular_lite' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ "$(cat "${MENU_DIR}/z2_yt_mode" 2>/dev/null)" = "circular_lite" ]; then
      yt_prof="${GREEN}Circular Lite (seqovl + autottl + Google blob)${NC}"
    elif grep -q '# YT-Fix: circular' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ "$(cat "${MENU_DIR}/z2_yt_mode" 2>/dev/null)" = "circular" ]; then
      yt_prof="${GREEN}Circular (hostfakesplit x6)${NC}"
    elif grep -q '# YT-Fix: nofake' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ "$(cat "${MENU_DIR}/z2_yt_mode" 2>/dev/null)" = "nofake" ]; then
      yt_prof="${GREEN}Без fake (multidisorder + drop QUIC)${NC}"
    elif grep -q '# YT-Fix: googlevideo_ws' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ "$(cat "${MENU_DIR}/z2_yt_mode" 2>/dev/null)" = "googlevideo_ws" ]; then
      yt_prof="${GREEN}GooglevideoWS (wssize-compensate + wssize-retry)${NC}"
    elif grep -q '# YT-Fix: zero64' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ "$(cat "${MENU_DIR}/z2_yt_mode" 2>/dev/null)" = "zero64" ]; then
      yt_prof="${GREEN}Zero64 (64B фейк + badsum + multidisorder)${NC}"
    elif grep -q '# YT-Fix: wssize' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ "$(cat "${MENU_DIR}/z2_yt_mode" 2>/dev/null)" = "wssize" ]; then
      yt_prof="${GREEN}WSSize (wsize=1:scale=6 + multidisorder)${NC}"
    fi
    local lan6_st="${DIM}неизвестно${NC}" lan6_ra="" lan6_d6=""
    if command -v uci >/dev/null 2>&1; then
      lan6_ra=$(uci -q get dhcp.lan.ra 2>/dev/null || true)
      lan6_d6=$(uci -q get dhcp.lan.dhcpv6 2>/dev/null || true)
      if [ "$lan6_ra" = "disabled" ] && [ "$lan6_d6" = "disabled" ]; then
        lan6_st="${GREEN}отключён в LAN (фикс для Smart TV)${NC}"
      else
        lan6_st="${YELLOW}включён (${lan6_ra:-default}/${lan6_d6:-default})${NC}"
      fi
    fi

    local obs_st="${DIM}выключен${NC}" obs_cnt=0
    if grep -q '# BEGIN nfqws-menu YT-Observe' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ -f "${MENU_DIR}/z2_yt_observe" ]; then
      [ -f /etc/nfqws2/lists/youtube-cdn-ip.list ] && obs_cnt=$(wc -l < /etc/nfqws2/lists/youtube-cdn-ip.list 2>/dev/null | tr -d ' ')
      [ -f /opt/zapret2/ipset/youtube-cdn-ip.list ] && obs_cnt=$(wc -l < /opt/zapret2/ipset/youtube-cdn-ip.list 2>/dev/null | tr -d ' ')
      obs_st="${GREEN}включён (поймано IP: ${obs_cnt})${NC}"
    fi

    local wd_st="${DIM}выключен${NC}" wd_cur_ms
    if grep -q '# BEGIN nfqws-menu YT-Watchdog' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ -f "${MENU_DIR}/z2_yt_watchdog" ]; then
      wd_cur_ms=$(cat "${MENU_DIR}/z2_yt_watchdog_ms" 2>/dev/null || echo 750)
      case "$wd_cur_ms" in ''|*[!0-9]*) wd_cur_ms=750 ;; esac
      wd_st="${GREEN}включён (RST через ${wd_cur_ms}мс при зависании)${NC}"
    fi

    local warp_ggc_st="${DIM}выключен${NC}" warp_rc=0
    warp_rc=$(_warp_ggc_routes_count)
    if [ "$warp_rc" -gt 0 ] || _warp_watchdog_enabled; then
      warp_ggc_st="${GREEN}маршруты: ${warp_rc} подсетей$(_warp_watchdog_enabled && echo ', Watchdog: ВКЛ' || echo ', Watchdog: ВЫКЛ')${NC}"
    fi

    echo
    printf '%s\n' "${BOLD}── Fix YouTube (зависание GGC-кэшей / QUIC) ──${NC}"
    printf "  Блокировка QUIC (UDP/443):       %s\n" "$quic_st"
    printf "  Отсечено мёртвых GGC (NXDOMAIN): %s\n" "${CYAN}${ggc_cnt} шт.${NC}"
    printf "  Профиль YouTube:                 %s\n" "$yt_prof"
    printf "  Автонаблюдатель CDN (Lua):       %s\n" "$obs_st"
    printf "  Fail-fast GGC (tls-watchdog):    %s\n" "$wd_st"
    printf "  Зарубежные GGC через WARP:       %s\n" "$warp_ggc_st"
    printf "  IPv6 в LAN (RA/DHCPv6):          %s\n" "$lan6_st"
    printf "  DoH (https-dns-proxy):           %s\n\n" "$doh_st"
    cat <<'END_YT'
  1) Блокировка QUIC (UDP/443)
  2) Проверить GGC и отсечь мёртвые
  3) Заблокировать GGC-домен
  4) Проверить списки YouTube
  5) Сбросить NXDOMAIN
  6) Circular
  7) Лёгкий режим + блок QUIC
  8) WSSize
  9) Circular Lite + Google blob
 10) Вернуть исходный профиль
 11) IPv6 в LAN
 12) Наблюдатель CDN
 13) Таймер GGC (tls-watchdog)
 14) Блокировка GGC IP (nftables)
 15) GooglevideoWS
 16) Zero64
 17) GGC через WARP
 18) Подобрать IP превью (i.ytimg.com → hosts)
 19) Подобрать IP Instagram (→ hosts)
END_YT
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        if [ -f "$quic_nft" ]; then
          rm -f "$quic_nft"
          fw4 restart >/dev/null 2>&1 || /etc/init.d/firewall restart >/dev/null 2>&1 || true
          info "Блокировка QUIC (UDP/443) отключена."
        else
          if [ ! -d /etc/nftables.d ] || ! command -v fw4 >/dev/null 2>&1; then
            error "Требуется firewall4 (OpenWrt 22.03+)."
            pause
            continue
          fi
          cat > "$quic_nft" <<'EOF'
chain forward_nfqws_block_quic {
	type filter hook forward priority filter - 5; policy accept;
	udp dport 443 counter reject
}
EOF
          if fw4 check >/dev/null 2>&1; then
            fw4 restart >/dev/null 2>&1 || /etc/init.d/firewall restart >/dev/null 2>&1 || true
            info "Блокировка QUIC (UDP/443 → reject) включена — браузеры сразу пойдут по TCP/443."
          else
            rm -f "$quic_nft"
            error "Ошибка проверки правила fw4 check — файл удалён."
          fi
        fi
        pause
        ;;
      2)
        command -v curl >/dev/null 2>&1 || { error "Требуется curl."; pause; continue; }
        _yt_ensure_dnsmasq_confdir
        local ggc_list="rr4---sn-4g5e6nze.googlevideo.com rr4---sn-5go7yner.googlevideo.com rr4---sn-q4flrnsl.googlevideo.com rr5---sn-n8v7knez.googlevideo.com rr2---sn-q4fl6ndl.googlevideo.com rr1---sn-q4fl6n6y.googlevideo.com rr1---sn-aj5go5-53.googlevideo.com rr1---sn-4axm-n8vs.googlevideo.com rr14---sn-n8v7kn7r.googlevideo.com rr16---sn-axq7sn76.googlevideo.com rr4---sn-jvhnu5g-c35d.googlevideo.com rr1---sn-8ph2xajvh-5xge.googlevideo.com rr1---sn-xguxaxjvh-gufl.googlevideo.com rr1---sn-gvnuxaxjvh-jx3z.googlevideo.com rr1---sn-gvnuxaxjvh-jx3l.googlevideo.com rr1---sn-gvnuxaxjvh-o8ge.googlevideo.com rr5---sn-gvnuxaxjvh-n8vk.googlevideo.com rr10---sn-gvnuxaxjvh-304z.googlevideo.com rr12---sn-gvnuxaxjvh-bvwz.googlevideo.com rr3---sn-ug5onuxaxjvh-n8v6.googlevideo.com rr1---sn-ug5onuxaxjvh-p5ge.googlevideo.com rr1---sn-ug5onuxaxjvh-p3ul.googlevideo.com rr1---sn-u5uuxaxjvhg0-ocje.googlevideo.com"
        local h added=0 dead_n=0 ok_n=0
        info "Проверка GGC-кэшей (16–20 КБ / таймаут)..."
        for h in $ggc_list; do
          if curl -sL --connect-timeout 3 --max-time 5 --speed-time 3 --speed-limit 1 \
             --range 0-65535 -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.0" \
             -o /dev/null "https://${h}/" >/dev/null 2>&1; then
            ok_n=$((ok_n + 1))
            printf '  %s[ OK ]%s %s\n' "$GREEN" "$NC" "$h"
          else
            dead_n=$((dead_n + 1))
            printf '  %s[DEAD]%s %s\n' "$RED" "$NC" "$h"
            if ! grep -qxF "address=/${h}/" "$ggc_conf" 2>/dev/null; then
              _ensure_trailing_newline "$ggc_conf"
              printf 'address=/%s/\n' "$h" >> "$ggc_conf"
              added=$((added + 1))
            fi
          fi
        done
        info "Живых GGC: ${ok_n}, мёртвых/висящих: ${dead_n}, добавлено в NXDOMAIN: ${added}"
        if [ "$added" -gt 0 ]; then
          /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
          info "dnsmasq перезагружен — плеер YouTube будет переключаться с мёртвых кэшей."
        fi
        pause
        ;;
      3)
        read_menu "Введите зависший GGC-домен (например rr3---sn-xxx.googlevideo.com): " || continue
        local host
        host=$(printf '%s' "$CHOICE" | tr -d ' \t\r\n' | sed -E 's#^https?://##; s#/.*##; s#:.*##')
        [ -z "$host" ] && continue
        case "$host" in
          *.googlevideo.com) ;;
          *) warn "Домен не заканчивается на .googlevideo.com: $host"; confirm_no "Всё равно заблокировать в dnsmasq (NXDOMAIN)?" || continue ;;
        esac
        _yt_ensure_dnsmasq_confdir
        if ! grep -qxF "address=/${host}/" "$ggc_conf" 2>/dev/null; then
          _ensure_trailing_newline "$ggc_conf"
          printf 'address=/%s/\n' "$host" >> "$ggc_conf"
          /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
          info "Добавлен NXDOMAIN для ${host}, dnsmasq перезагружен."
        else
          info "${host} уже в списке NXDOMAIN."
        fi
        pause
        ;;
      4)
        local f_ok=0 lf ex
        for lf in /opt/zapret2/ipset/zapret-hosts-google.txt /opt/zapret2/ipset/zapret-hosts-user.txt /etc/nfqws2/lists/google.list /etc/nfqws2/lists/user.list; do
          [ -f "$lf" ] || continue
          if grep -qi 'googlevideo\.com' "$lf" 2>/dev/null; then
            info "OK: googlevideo.com найден в ${lf}"
            f_ok=1
          fi
        done
        for ex in /opt/zapret2/ipset/zapret-hosts-user-exclude.txt /etc/nfqws2/lists/exclude.list; do
          [ -f "$ex" ] || continue
          if grep -qi 'googlevideo\.com' "$ex" 2>/dev/null; then
            warn "ВНИМАНИЕ: googlevideo.com найден в файле исключений ${ex}!"
          fi
        done
        if [ "$f_ok" -eq 0 ]; then
          warn "googlevideo.com не найден в активных списках. Добавляю в доступный user-список..."
          if [ -d /opt/zapret2/ipset ]; then
            _ensure_trailing_newline /opt/zapret2/ipset/zapret-hosts-google.txt
            printf 'googlevideo.com\ngvt1.com\nyoutube.com\nyoutu.be\nytimg.com\nggpht.com\n' >> /opt/zapret2/ipset/zapret-hosts-google.txt
            [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
            info "Добавлено в /opt/zapret2/ipset/zapret-hosts-google.txt"
          elif [ -d /etc/nfqws2/lists ]; then
            _ensure_trailing_newline /etc/nfqws2/lists/user.list
            printf 'googlevideo.com\ngvt1.com\nyoutube.com\nyoutu.be\nytimg.com\nggpht.com\n' >> /etc/nfqws2/lists/user.list
            [ -x /etc/init.d/nfqws2-keenetic ] && /etc/init.d/nfqws2-keenetic restart >/dev/null 2>&1 || true
            info "Добавлено в /etc/nfqws2/lists/user.list"
          fi
        fi
        pause
        ;;
      5)
        if [ -f "$ggc_conf" ]; then
          rm -f "$ggc_conf"
          /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
          info "Список заблокированных GGC-кэшей очищен, dnsmasq перезагружен."
        else
          info "Список заблокированных GGC-кэшей уже пуст."
        fi
        pause
        ;;
      6)
        if _yt_apply_custom_profile "circular"; then
          info "Профиль YouTube Circular (hostfakesplit x6 с авторотацией) применён!"
        fi
        pause
        ;;
      7)
        if _yt_apply_custom_profile "nofake"; then
          info "Профиль YouTube без fake (multidisorder + drop QUIC) применён!"
        fi
        pause
        ;;
      8)
        if _yt_apply_custom_profile "wssize"; then
          info "Профиль YouTube WSSize (wsize=1:scale=6 + multidisorder) применён!"
        fi
        pause
        ;;
      9)
        if _yt_apply_custom_profile "circular_lite"; then
          info "Профиль YouTube Circular Lite (seqovl + autottl + Google blob) применён!"
        fi
        pause
        ;;
      10)
        _yt_apply_custom_profile "off" && info "Кастомный профиль YouTube отключён."
        pause
        ;;
      11)
        if ! command -v uci >/dev/null 2>&1; then
          error "Требуется UCI."
          pause
          continue
        fi
        local bak6="${MENU_DIR}/lan_ipv6.bak" cur_ra cur_d6 cur_ndp
        cur_ra=$(uci -q get dhcp.lan.ra 2>/dev/null || true)
        cur_d6=$(uci -q get dhcp.lan.dhcpv6 2>/dev/null || true)
        cur_ndp=$(uci -q get dhcp.lan.ndp 2>/dev/null || true)
        backup_file /etc/config/dhcp
        if [ "$cur_ra" = "disabled" ] && [ "$cur_d6" = "disabled" ]; then
          if [ -f "$bak6" ]; then
            local o_ra="" o_d6="" o_ndp=""
            . "$bak6" 2>/dev/null || true
            [ -n "$o_ra" ] && uci_set_val "dhcp.lan.ra" "$o_ra" || uci -q delete dhcp.lan.ra 2>/dev/null || true
            [ -n "$o_d6" ] && uci_set_val "dhcp.lan.dhcpv6" "$o_d6" || uci -q delete dhcp.lan.dhcpv6 2>/dev/null || true
            [ -n "$o_ndp" ] && uci_set_val "dhcp.lan.ndp" "$o_ndp" || uci -q delete dhcp.lan.ndp 2>/dev/null || true
            rm -f "$bak6"
          else
            uci_set_val "dhcp.lan.ra" "server"
            uci_set_val "dhcp.lan.dhcpv6" "server"
            uci -q delete dhcp.lan.ndp 2>/dev/null || true
          fi
          uci commit dhcp 2>/dev/null || true
          [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
          info "Раздача IPv6 в LAN (RA/DHCPv6) включена обратно."
        else
          mkdir -p "$MENU_DIR"
          printf 'o_ra=%s\no_d6=%s\no_ndp=%s\n' \
            "$(printf '%s' "$cur_ra" | tr -cd 'a-zA-Z0-9_-')" \
            "$(printf '%s' "$cur_d6" | tr -cd 'a-zA-Z0-9_-')" \
            "$(printf '%s' "$cur_ndp" | tr -cd 'a-zA-Z0-9_-')" > "$bak6"
          uci_set_val "dhcp.lan.ra" "disabled"
          uci_set_val "dhcp.lan.dhcpv6" "disabled"
          uci_set_val "dhcp.lan.ndp" "disabled"
          uci commit dhcp 2>/dev/null || true
          [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
          info "Раздача IPv6 в LAN (RA / DHCPv6 / NDP-Proxy) отключена — переподключите ТВ к сети."
        fi
        pause
        ;;
      12)
        _yt_toggle_cdn_observer
        pause
        ;;
      13)
        _yt_toggle_tls_watchdog
        pause
        ;;
      14)
        _yt_menu_ggc_nft_block
        ;;
      15)
        if _yt_apply_custom_profile "googlevideo_ws"; then
          info "Профиль GooglevideoWS (wssize-compensate + wssize-retry) применён!"
        fi
        pause
        ;;
      16)
        if _yt_apply_custom_profile "zero64"; then
          info "Профиль YouTube Zero64 (64B нулевой фейк + badsum + multidisorder) применён!"
        fi
        pause
        ;;
      17)
        menu_warp_ggc_routing
        ;;
      18)
        hosts_pick_ytimg || true
        pause
        ;;
      19)
        hosts_pick_insta || true
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

menu_diag() {
  while :; do
    echo
    printf '%s\n' "${BOLD}── ${LBL_M13} ──${NC}"
    echo "  1) Быстрая проверка сайтов и служб (статус nfqws / zapret2 / DoH + 5 ключевых сайтов)"
    echo "  2) Тест текущей стратегии (22 сервиса + 20 узлов YouTube/CDN с разбором [OK]/[FAIL])"
    echo "  3) Автоподбор стратегии (YouTube, Discord, X, Meta, торренты, форумы + контрольный тест)"
    echo "  4) Автоподбор стратегии по своему домену (подбор под конкретные сайты/приложения)"
    echo "  5) Автоподбор стратегии для YouTube (веб + превью + API + googlevideo CDN)"
    echo "  6) Сеть · DNS, TCP, TLS, IPv4/6, MTU, потери"
    echo "  7) История пяти замеров сети"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1) diag_quick_check; pause ;;
      2) diag_test_current; pause ;;
      3) diag_auto_benchmark "full"; pause ;;
      4) diag_auto_benchmark "domain"; pause ;;
      5) diag_auto_benchmark "youtube"; pause ;;
      6) net_run; pause ;;
      7) net_history; pause ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 8. warpscout (встроено в меню)
# ---------------------------------------------------------------------------
WS_BIN="/usr/bin/warpscout"
WS_DATA_DIR="/etc/warpscout"
WS_ACCOUNT_FILE="${WS_DATA_DIR}/warpscout-account.json"
WS_SCAN_OUT="${WS_DATA_DIR}/warpscout-awg.list"
WS_CONF_OUT="${WS_DATA_DIR}/warpscout-awg.conf"
WS_JUNK_FILE="${WS_DATA_DIR}/warpscout-junk.env"
WS_FIND_JUNK_LOG="${MENU_TMPDIR}/warpscout-find-junk.log"
WS_GITHUB_REPO="vernette/warpscout"
WS_PIN_VERSION="0.19.0"

ws_asset_arch() {
  case "$ARCH" in
    aarch64) echo "arm64" ;;
    mipsel)  echo "mipsle" ;;
    mips)    echo "mips" ;;
    x86_64)  echo "amd64" ;;
    x86)     echo "386" ;;
    armv7)   echo "armv7" ;;
    *)       echo "" ;;
  esac
}

ws_is_installed() { [ -x "$WS_BIN" ]; }
ws_installed_version() { "$WS_BIN" version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1; }
ws_has_account() { [ -s "$WS_ACCOUNT_FILE" ]; }
ws_has_conf() { [ -s "$WS_CONF_OUT" ]; }
ws_has_amneziawg_kmod() {
  [ -n "$(find /lib/modules -name '*amneziawg*' 2>/dev/null | head -1)" ] && return 0
  command -v awg >/dev/null 2>&1 && return 0
  return 1
}

ws_do_install() {
  check_free_space_kb 5120 || return 1
  local asset_arch ver json tag tgz url exdir bin_found
  asset_arch=$(ws_asset_arch)
  if [ -z "$asset_arch" ]; then
    error "Архитектура '${ARCH}' не поддерживается warpscout."
    return 1
  fi
  info "Определение последней версии ${WS_GITHUB_REPO}..."
  json=$(fetch_url "https://api.github.com/repos/${WS_GITHUB_REPO}/releases/latest" || echo "")
  tag=$(printf '%s' "$json" | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | sed 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/')
  tag="${tag#v}"
  ver="${tag:-$WS_PIN_VERSION}"
  info "Версия: ${ver}, архитектура: ${ARCH} (${asset_arch})"

  tgz="${MENU_TMPDIR}/warpscout.tar.gz"
  url="https://github.com/${WS_GITHUB_REPO}/releases/download/v${ver}/warpscout_${ver}_linux_${asset_arch}.tar.gz"
  if [ -n "$tag" ] && ! printf '%s' "$json" | grep -Fq "\"$url\""; then
    error "Для $ARCH нет файла в релизе $ver."
    return 1
  fi
  info "Скачивание: $url"
  if ! download_file "$url" "$tgz"; then
    rm -f "$tgz" 2>/dev/null || true
    error "Не удалось скачать архив warpscout."
    return 1
  fi

  exdir="${MENU_TMPDIR}/ws-extract"
  rm -rf "$exdir" && mkdir -p "$exdir"
  if ! tar -xzf "$tgz" -C "$exdir" 2>/dev/null; then
    rm -rf "$tgz" "$exdir" 2>/dev/null || true
    error "Ошибка распаковки tar.gz."
    return 1
  fi
  bin_found=$(find "$exdir" -type f -name 'warpscout' 2>/dev/null | head -1)
  if [ -z "$bin_found" ]; then
    rm -rf "$tgz" "$exdir" 2>/dev/null || true
    error "Бинарник warpscout не найден в архиве."
    return 1
  fi
  cp -f "$bin_found" "$WS_BIN"
  chmod +x "$WS_BIN"
  rm -rf "$tgz" "$exdir" 2>/dev/null || true
  info "warpscout $(ws_installed_version) установлен в $WS_BIN"
}

ws_do_register() {
  ws_is_installed || { error "Сначала установите warpscout (пункт 1)."; return 1; }
  local reg_args=""
  if ws_has_account; then
    warn "Файл аккаунта уже существует: $WS_ACCOUNT_FILE"
    confirm_no "Пересоздать аккаунт WARP?" || return 0
    reg_args="-fresh"
  fi
  mkdir -p "$WS_DATA_DIR"
  (
    cd "$WS_DATA_DIR" || exit 1
    info "Запуск warpscout register..."
    if "$WS_BIN" register -a "$WS_ACCOUNT_FILE" $reg_args; then
      info "Аккаунт сохранён: $WS_ACCOUNT_FILE"
    else
      error "Ошибка регистрации аккаунта WARP."
      exit 1
    fi
  )
}

ws_load_junk() {
  WS_JC=""; WS_JMIN=""; WS_JMAX=""; WS_I1=""
  [ -f "$WS_JUNK_FILE" ] || return 1
  . "$WS_JUNK_FILE" 2>/dev/null || true
  [ -n "${WS_JC:-}" ]
}

ws_save_junk() {
  local esc_i1
  mkdir -p "$WS_DATA_DIR"
  esc_i1=$(printf '%s' "${WS_I1:-}" | sed "s/'/'\\\\''/g")
  {
    printf 'WS_JC=%s\n' "${WS_JC:-}"
    printf 'WS_JMIN=%s\n' "${WS_JMIN:-}"
    printf 'WS_JMAX=%s\n' "${WS_JMAX:-}"
    printf "WS_I1='%s'\n" "$esc_i1"
  } > "$WS_JUNK_FILE"
}

ws_patch_conf_junk() {
  local conf="$1"
  [ -f "$conf" ] || return 1
  awk -v jc="$WS_JC" -v jmin="$WS_JMIN" -v jmax="$WS_JMAX" -v i1="$WS_I1" '
    BEGIN { sjc=0; sjmin=0; sjmax=0; si1=0 }
    /^[[:space:]]*[Jj]c[[:space:]]*=/   { if (jc!="")   { print "Jc = " jc; sjc=1; next } }
    /^[[:space:]]*[Jj]min[[:space:]]*=/ { if (jmin!="") { print "Jmin = " jmin; sjmin=1; next } }
    /^[[:space:]]*[Jj]max[[:space:]]*=/ { if (jmax!="") { print "Jmax = " jmax; sjmax=1; next } }
    /^[[:space:]]*[Ii]1[[:space:]]*=/   { if (i1!="")   { print "I1 = " i1; si1=1; next } }
    /^\[Peer\]/ {
      if (jc!="" && !sjc)     { print "Jc = " jc; sjc=1 }
      if (jmin!="" && !sjmin) { print "Jmin = " jmin; sjmin=1 }
      if (jmax!="" && !sjmax) { print "Jmax = " jmax; sjmax=1 }
      if (i1!="" && !si1)     { print "I1 = " i1; si1=1 }
    }
    { print }
  ' "$conf" > "${conf}.tmp" && mv -f "${conf}.tmp" "$conf" || { rm -f "${conf}.tmp" 2>/dev/null || true; return 1; }
}

ws_do_scan() {
  ws_is_installed || { error "Сначала установите warpscout (пункт 1)."; return 1; }
  mkdir -p "$WS_DATA_DIR"
  local use_awg=0
  if ws_has_amneziawg_kmod; then
    use_awg=1
  elif confirm_yes "kmod-amneziawg не обнаружен. Всё равно сканировать в режиме AWG (-proto awg)?"; then
    use_awg=1
  fi
  set -- scan -o "$WS_SCAN_OUT"
  if ws_has_account; then
    set -- "$@" -a "$WS_ACCOUNT_FILE" -conf "$WS_CONF_OUT"
  else
    warn "Аккаунт не найден — будет создан только список эндпоинтов (без .conf)."
  fi
  if ws_load_junk; then
    info "Найдены сохранённые junk-параметры: Jc=${WS_JC} Jmin=${WS_JMIN} Jmax=${WS_JMAX}"
    if confirm_yes "Использовать их при сканировании?"; then
      use_awg=1
      [ -n "$WS_JC" ]   && set -- "$@" -jc "$WS_JC"
      [ -n "$WS_JMIN" ] && set -- "$@" -jmin "$WS_JMIN"
      [ -n "$WS_JMAX" ] && set -- "$@" -jmax "$WS_JMAX"
      [ -n "$WS_I1" ]   && set -- "$@" -i1 "$WS_I1"
    fi
  fi
  [ "$use_awg" -eq 1 ] && set -- "$@" -proto awg
  info "Запуск: $WS_BIN $*"
  trap ':' INT
  (
    cd "$WS_DATA_DIR" || exit 1
    if "$WS_BIN" "$@"; then
      info "Сканирование завершено."
      [ -f "$WS_SCAN_OUT" ] && info "Список эндпоинтов: $WS_SCAN_OUT"
      [ -f "$WS_CONF_OUT" ] && info "Конфиг WARP: $WS_CONF_OUT"
    else
      error "Сканирование завершилось с ошибкой."
      exit 1
    fi
  ) || true
  trap '_on_signal' INT TERM HUP
}

ws_do_find_junk() {
  ws_is_installed || { error "Сначала установите warpscout (пункт 1)."; return 1; }
  mkdir -p "$WS_DATA_DIR"
  info "Запуск warpscout find-junk (лог: $WS_FIND_JUNK_LOG)..."
  trap ':' INT
  (cd "$WS_DATA_DIR" && "$WS_BIN" find-junk 2>&1 | tee "$WS_FIND_JUNK_LOG") || true
  trap '_on_signal' INT TERM HUP
  local line
  line=$(grep -E 'scan .*(-jc|--jc)|Good enough:.*jc=' "$WS_FIND_JUNK_LOG" 2>/dev/null | tail -1)
  WS_JC=$(printf '%s' "$line" | sed -n 's/.*[[:space:]]-\{0,2\}jc[= ]\([0-9][0-9]*\).*/\1/p')
  WS_JMIN=$(printf '%s' "$line" | sed -n 's/.*[[:space:]]-\{0,2\}jmin[= ]\([0-9][0-9]*\).*/\1/p')
  WS_JMAX=$(printf '%s' "$line" | sed -n 's/.*[[:space:]]-\{0,2\}jmax[= ]\([0-9][0-9]*\).*/\1/p')
  WS_I1=$(printf '%s' "$line" | sed -n 's/.*[[:space:]]-\{0,2\}i1[= ]"\([^"]*\)".*/\1/p')
  [ -z "$WS_I1" ] && WS_I1=$(printf '%s' "$line" | sed -n "s/.*[[:space:]]-\{0,2\}i1[= ]'\([^']*\)'.*/\1/p")
  [ -z "$WS_I1" ] && WS_I1=$(printf '%s' "$line" | sed -n 's/.*[[:space:]]-\{0,2\}i1[= ]\([^[:space:]]*\).*/\1/p')
  if [ -n "$WS_JC" ]; then
    ws_save_junk
    info "Найдены и сохранены: Jc=${WS_JC} Jmin=${WS_JMIN} Jmax=${WS_JMAX}"
    if ws_has_conf && confirm_yes "Применить найденные параметры к ${WS_CONF_OUT}?"; then
      ws_patch_conf_junk "$WS_CONF_OUT"
      info "${WS_CONF_OUT} обновлён."
    fi
  else
    warn "Не удалось автоматически извлечь параметры из лога."
  fi
}

ws_conf_get() {
  awk -F'=' -v k="$2" '
    {
      lhs=$1; gsub(/^[[:space:]]+|[[:space:]]+$/, "", lhs)
      if (tolower(lhs) == tolower(k)) {
        sub(/^[^=]*=/, "", $0)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", $0)
        print $0; exit
      }
    }
  ' "$1"
}

ws_do_apply_uci() {
  ws_has_conf || { error "Файл $WS_CONF_OUT не найден. Сначала выполните сканирование (пункт 3)."; return 1; }
  command -v uci >/dev/null 2>&1 || { error "Команда uci не найдена (нужен OpenWrt)."; return 1; }

  local priv pub addr mtu ep ep_host ep_port jc jmin jmax s1 s2 h1 h2 h3 h4 i1
  priv=$(ws_conf_get "$WS_CONF_OUT" "PrivateKey")
  addr=$(ws_conf_get "$WS_CONF_OUT" "Address" | cut -d, -f1 | tr -d ' ')
  mtu=$(ws_conf_get "$WS_CONF_OUT" "MTU")
  pub=$(ws_conf_get "$WS_CONF_OUT" "PublicKey")
  ep=$(ws_conf_get "$WS_CONF_OUT" "Endpoint")
  case "$ep" in
    \[*\]:*)
      ep_host="${ep#\[}"
      ep_host="${ep_host%%\]:*}"
      ep_port="${ep##*:}"
      ;;
    *:*)
      ep_host="${ep%:*}"
      ep_port="${ep##*:}"
      ;;
    *)
      ep_host="$ep"
      ep_port=""
      ;;
  esac
  jc=$(ws_conf_get "$WS_CONF_OUT" "Jc")
  jmin=$(ws_conf_get "$WS_CONF_OUT" "Jmin")
  jmax=$(ws_conf_get "$WS_CONF_OUT" "Jmax")
  s1=$(ws_conf_get "$WS_CONF_OUT" "S1")
  s2=$(ws_conf_get "$WS_CONF_OUT" "S2")
  h1=$(ws_conf_get "$WS_CONF_OUT" "H1")
  h2=$(ws_conf_get "$WS_CONF_OUT" "H2")
  h3=$(ws_conf_get "$WS_CONF_OUT" "H3")
  h4=$(ws_conf_get "$WS_CONF_OUT" "H4")
  i1=$(ws_conf_get "$WS_CONF_OUT" "I1")

  [ -z "$mtu" ] && mtu="1280"
  if [ -z "$priv" ] || [ -z "$pub" ] || [ -z "$addr" ] || [ -z "$ep_host" ] || [ -z "$ep_port" ]; then
    error "Не удалось разобрать $WS_CONF_OUT."
    return 1
  fi

  local proto="wireguard"
  if ws_has_amneziawg_kmod; then
    proto="amneziawg"
    info "Обнаружена поддержка AmneziaWG (proto='amneziawg')."
  else
    warn "kmod-amneziawg не найден — используется стандартный WireGuard (proto='wireguard')."
  fi

  echo "Существующие интерфейсы WireGuard / AmneziaWG в UCI:"
  local existing
  existing=$(uci show network 2>/dev/null | sed -nE "s/^network\.([^.]*)\.proto=['\"](wireguard|amneziawg)['\"].*/\1 (\2)/p")
  if [ -n "$existing" ]; then
    printf '%s\n' "$existing" | sed 's/^/  - /'
  else
    echo "  (нет)"
  fi

  read_menu "Имя UCI-интерфейса [warp0]: " || return 1
  local ifname="${CHOICE:-warp0}"
  if ! printf '%s' "$ifname" | grep -qE '^[a-zA-Z0-9_]+$'; then
    error "Недопустимое имя интерфейса: '$ifname' (допустимы только буквы, цифры и _)."
    return 1
  fi
  case "$ifname" in
    lan|wan|wan6|loopback)
      error "Имя '$ifname' зарезервировано системой."
      return 1
      ;;
  esac
  local peer_sec="${proto}_${ifname}" peer_name="${ifname}_peer"

  uci -q delete "network.${ifname}" || true
  uci -q delete "network.${peer_name}" || true
  uci set "network.${ifname}=interface"
  uci set "network.${ifname}.proto=${proto}"
  uci set "network.${ifname}.private_key=${priv}"
  uci add_list "network.${ifname}.addresses=${addr}"
  uci set "network.${ifname}.mtu=${mtu}"

  if [ "$proto" = "amneziawg" ]; then
    [ -n "$jc" ]   && uci set "network.${ifname}.awg_jc=${jc}"
    [ -n "$jmin" ] && uci set "network.${ifname}.awg_jmin=${jmin}"
    [ -n "$jmax" ] && uci set "network.${ifname}.awg_jmax=${jmax}"
    [ -n "$s1" ]   && uci set "network.${ifname}.awg_s1=${s1}"
    [ -n "$s2" ]   && uci set "network.${ifname}.awg_s2=${s2}"
    [ -n "$h1" ]   && uci set "network.${ifname}.awg_h1=${h1}"
    [ -n "$h2" ]   && uci set "network.${ifname}.awg_h2=${h2}"
    [ -n "$h3" ]   && uci set "network.${ifname}.awg_h3=${h3}"
    [ -n "$h4" ]   && uci set "network.${ifname}.awg_h4=${h4}"
    [ -n "$i1" ]   && uci set "network.${ifname}.awg_i1=${i1}"
  fi

  uci set "network.${peer_name}=${peer_sec}"
  uci set "network.${peer_name}.public_key=${pub}"
  uci set "network.${peer_name}.endpoint_host=${ep_host}"
  uci set "network.${peer_name}.endpoint_port=${ep_port}"
  uci set "network.${peer_name}.persistent_keepalive=25"
  uci add_list "network.${peer_name}.allowed_ips=0.0.0.0/0"

  if confirm_no "Включить маршрут по умолчанию через ${ifname} (route_allowed_ips=1)?"; then
    uci set "network.${peer_name}.route_allowed_ips=1"
  else
    uci set "network.${peer_name}.route_allowed_ips=0"
  fi
  uci commit network

  if confirm_yes "Добавить ${ifname} в зону firewall 'wan' (для NAT)?"; then
    local z_idx
    z_idx=$(uci show firewall 2>/dev/null | sed -n "s/^firewall\.\([^.]*\)\.name=['\"]wan['\"].*/\1/p" | head -1)
    if [ -n "$z_idx" ] && ! uci get "firewall.${z_idx}.network" 2>/dev/null | grep -qE "(^|[[:space:]])${ifname}([[:space:]]|$)"; then
      uci add_list "firewall.${z_idx}.network=${ifname}"
      uci commit firewall
      /etc/init.d/firewall reload 2>/dev/null || true
    fi
  fi

  info "Поднятие интерфейса ${ifname}..."
  ifdown "$ifname" 2>/dev/null || true
  /etc/init.d/network reload 2>/dev/null || true
  ifup "$ifname" 2>/dev/null || true
  info "Интерфейс ${ifname} настроен."
}

ws_do_check_tunnel() {
  command -v curl >/dev/null 2>&1 || { error "Требуется curl."; return 1; }
  local ifaces i=0 ifc map=""
  ifaces=$(ip -o link show 2>/dev/null | awk -F': ' '{print $2}' | cut -d@ -f1 | grep -E '^(wg|awg|warp|nwg)' || true)
  if [ -z "$ifaces" ]; then
    warn "Активные интерфейсы wg*/awg*/warp* не найдены."
    read_menu "Введите имя интерфейса (Enter для отмены): " || return 0
    [ -z "$CHOICE" ] && return 0
    ifaces="$CHOICE"
  fi
  for ifc in $ifaces; do
    i=$((i + 1))
    map="${map}${i}|${ifc}
"
    printf "  %2d) %s\n" "$i" "$ifc"
  done
  read_menu "Выберите интерфейс [1]: " || return 0
  local picked
  picked=$(printf '%s' "$map" | awk -F'|' -v n="${CHOICE:-1}" '$1 == n {print $2; exit}')
  [ -z "$picked" ] && { warn "Неверный выбор."; return 1; }

  info "Проверка Cloudflare trace через ${picked}..."
  if command -v awg >/dev/null 2>&1 && awg show "$picked" >/dev/null 2>&1; then
    awg show "$picked" 2>/dev/null | grep -E 'latest handshake|transfer' | sed 's/^/  /' || true
  elif command -v wg >/dev/null 2>&1 && wg show "$picked" >/dev/null 2>&1; then
    wg show "$picked" 2>/dev/null | grep -E 'latest handshake|transfer' | sed 's/^/  /' || true
  fi
  local trace temp_route=0 test_url="https://cloudflare.com/cdn-cgi/trace"
  if [ -z "$(ip -4 route show dev "$picked" 2>/dev/null)" ]; then
    if [ -z "$(ip -4 route show 1.0.0.1/32 2>/dev/null)" ] && ip -4 route add 1.0.0.1/32 dev "$picked" 2>/dev/null; then
      temp_route=1
      test_url="https://1.0.0.1/cdn-cgi/trace"
    fi
  fi

  _ws_chk_cleanup() {
    [ "$temp_route" -eq 1 ] && ip -4 route del 1.0.0.1/32 dev "$picked" 2>/dev/null || true
    temp_route=0
  }
  _ws_chk_trap() {
    trap - INT TERM HUP
    _ws_chk_cleanup
    exit 130
  }
  trap '_ws_chk_trap' INT TERM HUP

  if trace=$(curl -4 -fsS -L --interface "$picked" --connect-timeout 6 --max-time 15 "$test_url" 2>&1); then
    _ws_chk_cleanup
    trap '_on_signal' INT TERM HUP
    printf '%s\n' "$trace" | grep -E '^(ip|loc|colo|warp)=' | sed 's/^/  /'
  elif [ "$temp_route" -eq 0 ] && trace=$(curl -4 -fsS --interface "$picked" --connect-timeout 6 --max-time 12 "https://1.0.0.1/cdn-cgi/trace" 2>&1); then
    _ws_chk_cleanup
    trap '_on_signal' INT TERM HUP
    printf '%s\n' "$trace" | grep -E '^(ip|loc|colo|warp)=' | sed 's/^/  /'
  else
    _ws_chk_cleanup
    trap '_on_signal' INT TERM HUP
    error "Не удалось подключиться через интерфейс ${picked}."
    [ -n "$trace" ] && printf '  %s\n' "$trace"
    if [ -z "$(ip -4 route show dev "$picked" 2>/dev/null)" ]; then
      warn "В основной таблице маршрутизации нет маршрутов через ${picked} (route_allowed_ips=0 для PBR/podkop)."
    fi
  fi
}

ws_do_uninstall() {
  confirm_no "Удалить бинарник ${WS_BIN}?" || return 0
  rm -f "$WS_BIN"
  info "Удалён: $WS_BIN"
  if confirm_no "Удалить также конфиги и ключи (${WS_DATA_DIR})?"; then
    rm -rf "$WS_DATA_DIR"
    info "Удалён: $WS_DATA_DIR"
  fi
}

run_warpscout() {
  while :; do
    clear 2>/dev/null || true
    printf '%s\n' "${BOLD}${CYAN}════════════════════════════════════════════════════════════${NC}"
    printf '%s\n' "${BOLD}  WARPSCOUT (OpenWrt)${NC}  ${DIM}ARCH: ${ARCH:-?} ($(ws_asset_arch))${NC}"
    printf '%s\n' "${BOLD}${CYAN}════════════════════════════════════════════════════════════${NC}"
    ws_is_installed && printf "  warpscout:  %s (%s)\n" "${GREEN}установлен${NC}" "$(ws_installed_version)" || printf "  warpscout:  %s\n" "${RED}не установлен${NC}"
    ws_has_account  && printf "  Аккаунт:    %s\n" "${GREEN}есть${NC}" || printf "  Аккаунт:    %s\n" "${DIM}нет${NC}"
    ws_has_conf     && printf "  Конфиг:     %s\n" "${GREEN}есть${NC} (${WS_CONF_OUT})" || printf "  Конфиг:     %s\n" "${DIM}нет${NC}"
    echo
    echo "  1) Установка / обновление warpscout"
    echo "  2) Создать аккаунт (warpscout register)"
    echo "  3) Сканирование адресов (AWG → list + conf)"
    echo "  4) Автоматический поиск junk (find-junk)"
    echo "  5) Применить conf в OpenWrt (UCI WireGuard / AmneziaWG)"
    echo "  6) Проверка туннеля (curl --interface)"
    echo "  7) Зарубежные GGC через WARP + Watchdog (автозамена endpoint)"
    echo " 88) Удаление warpscout"
    echo "  0) ${LBL_BACK}"
    echo
    read_menu "${LBL_PROMPT}" || break
    case "${CHOICE:-0}" in
      1)  ws_do_install; pause ;;
      2)  ws_do_register; pause ;;
      3)  ws_do_scan; pause ;;
      4)  ws_do_find_junk; pause ;;
      5)  ws_do_apply_uci; pause ;;
      6)  ws_do_check_tunnel; pause ;;
      7)  menu_warp_ggc_routing ;;
      88) ws_do_uninstall; pause ;;
      0|00|q|exit) break ;;
      *)  warn "Неверный выбор."; pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 9. TG WS Proxy (встроено из StressOzz/Zapret-Manager)
# ---------------------------------------------------------------------------
TG_BIN_GO="/usr/bin/tg-ws-proxy-go"
TG_VER_GO_FILE="/usr/bin/tg-ws-proxy-go_ver"
TG_INIT_GO="/etc/init.d/tg-ws-proxy-go"
TG_BIN_RS="/usr/bin/tg-ws-proxy-rs"
TG_VER_RS_FILE="/usr/bin/tg-ws-proxy-rs_ver"
TG_INIT_RS="/etc/init.d/tg-ws-proxy-rs"
TG_SECRET_FILE="/etc/tg-ws-proxy/secret.conf"
TG_MT_PIN="0.10"
TG_GO_PIN="1.2.0"
TG_RS_PIN="2.0.0"
TG_GO_LATEST=""
TG_RS_LATEST=""

tg_gen_secret32() {
  if [ -r /dev/urandom ] && command -v hexdump >/dev/null 2>&1; then
    dd if=/dev/urandom bs=16 count=1 2>/dev/null | hexdump -e '16/1 "%02x"'
  elif command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 16
  else
    return 1
  fi
}

tg_lan_ip() {
  local ip=""
  command -v uci >/dev/null 2>&1 && ip=$(uci -q get network.lan.ipaddr 2>/dev/null | awk '{print $1}' | cut -d/ -f1)
  echo "${ip:-192.168.1.1}"
}

tg_refresh_latest() {
  local json tag
  if [ -z "$TG_GO_LATEST" ]; then
    json=$(fetch_url "https://api.github.com/repos/d0mhate/-tg-ws-proxy-Manager-go/releases/latest" || echo "")
    tag=$(printf '%s' "$json" | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | sed 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/')
    TG_GO_LATEST="${tag#v}"
    [ -z "$TG_GO_LATEST" ] && TG_GO_LATEST="$TG_GO_PIN"
  fi
  if [ -z "$TG_RS_LATEST" ]; then
    json=$(fetch_url "https://api.github.com/repos/valnesfjord/tg-ws-proxy-rs/releases/latest" || echo "")
    tag=$(printf '%s' "$json" | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | sed 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/')
    TG_RS_LATEST="${tag#v}"
    [ -z "$TG_RS_LATEST" ] && TG_RS_LATEST="$TG_RS_PIN"
  fi
}

tg_stgws_domain() { tgws status 2>/dev/null | sed -n 's/^[[:space:]]*домен:[[:space:]]*//p' | head -n1; }

tg_install_stgws() {
  check_free_space_kb 2048 || return 1
  info "Установка sTGWS..."
  local sh_tmp="${MENU_TMPDIR}/install-tgws.sh"
  if ! download_file "https://gitlab.com/xyzmean/brb/-/raw/main/install-tgws.sh" "$sh_tmp"; then
    error "Не удалось скачать установщик sTGWS!"
    return 1
  fi
  sh "$sh_tmp" >/dev/null 2>&1 || true
  rm -f "$sh_tmp"
  [ -x /etc/init.d/tgws ] || { error "Установка sTGWS не удалась!"; return 1; }
  info "Подбор домена (tgws pick)..."
  /etc/init.d/tgws enable >/dev/null 2>&1 || true
  /etc/init.d/tgws restart >/dev/null 2>&1 || true
  tgws pick >/dev/null 2>&1 || true
  local i=0
  while [ "$i" -lt 20 ]; do
    [ -n "$(tgws status 2>/dev/null)" ] && { info "sTGWS запущен! Домен: $(tg_stgws_domain)"; return 0; }
    sleep 3; i=$((i + 1))
  done
  warn "sTGWS установлен, но домен пока не определился."
}

tg_remove_stgws() {
  info "Удаление sTGWS..."
  /etc/init.d/tgws disable >/dev/null 2>&1 || true
  /etc/init.d/tgws stop >/dev/null 2>&1 || true
  pkg_remove tgws 2>/dev/null || true
  /usr/sbin/stgws apply --spec /dev/null --state-dir /var/lib/stgws >/dev/null 2>&1 || true
  /usr/sbin/tgws apply --spec /dev/null --state-dir /var/lib/tgws >/dev/null 2>&1 || true
  killall tgws stgws >/dev/null 2>&1 || true
  nft delete table inet stgws >/dev/null 2>&1 || true
  nft delete table inet tgws >/dev/null 2>&1 || true
  rm -rf /etc/*tgws* /var/lib/*tgws* /var/lock/*tgws* /etc/rc.d/*tgws* /etc/init.d/*tgws* /usr/sbin/*tgws* /usr/bin/*tgws* /etc/config/*tgws* 2>/dev/null || true
  info "sTGWS удалён."
}

tg_menu_stgws() {
  while :; do
    local inst_v dom
    inst_v=$(pkg_version "tgws")
    dom=$(tg_stgws_domain)
    clear 2>/dev/null || true
    printf '%s\n' "${MAGENTA}${BOLD}Меню sTGWS (beta)${NC}"
    echo
    warn "БЕТА-ВЕРСИЯ: устанавливайте с осторожностью."
    [ -n "$(tgws status 2>/dev/null)" ] && printf "  Статус: %s\n" "${GREEN}запущен${NC}"
    [ -n "$dom" ] && printf "  Домен:  %s\n" "${CYAN}${dom}${NC}"
    [ -n "$inst_v" ] && printf "  Версия: %s\n" "${GREEN}${inst_v}${NC}"
    echo
    echo "  1) Установить / обновить sTGWS"
    echo "  2) Удалить sTGWS"
    echo "  3) Перезапустить sTGWS"
    echo "  4) Перенастроить домен (tgws pick)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "${CHOICE:-0}" in
      1) tg_install_stgws; pause ;;
      2) tg_remove_stgws; pause ;;
      3) /etc/init.d/tgws restart >/dev/null 2>&1 && info "sTGWS перезапущен" || error "Ошибка перезапуска"; pause ;;
      4) tgws pick >/dev/null 2>&1; sleep 3; /etc/init.d/tgws restart >/dev/null 2>&1; info "Домен: $(tg_stgws_domain)"; pause ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

tg_install_go() {
  check_free_space_kb 5120 || return 1
  tg_refresh_latest
  local arch_f url
  case "$ARCH" in
    aarch64) arch_f="tg-ws-proxy-openwrt-aarch64" ;;
    armv7)   arch_f="tg-ws-proxy-openwrt-armv7" ;;
    mipsel)  arch_f="tg-ws-proxy-openwrt-mipsel_24kc" ;;
    mips)    arch_f="tg-ws-proxy-openwrt-mips_24kc" ;;
    x86_64)  arch_f="tg-ws-proxy-openwrt-x86_64" ;;
    *) error "Архитектура не поддерживается для SOCKS5 Go: $ARCH"; return 1 ;;
  esac
  url="https://github.com/d0mhate/-tg-ws-proxy-Manager-go/releases/download/v${TG_GO_LATEST}/${arch_f}"
  info "Скачивание ${arch_f} (v${TG_GO_LATEST})..."
  download_file "$url" "$TG_BIN_GO" || { error "Ошибка скачивания."; return 1; }
  chmod +x "$TG_BIN_GO"
  echo "$TG_GO_LATEST" > "$TG_VER_GO_FILE"
  if [ ! -f "$TG_INIT_GO" ]; then
    cat > "$TG_INIT_GO" <<'EOF'
#!/bin/sh /etc/rc.common
START=99
USE_PROCD=1

start_service() {
    procd_open_instance
    procd_set_param command /usr/bin/tg-ws-proxy-go --host 0.0.0.0 --port 2080 --cf-proxy --cf-proxy-first --cf-balance
    procd_set_param respawn
    procd_close_instance
}
EOF
    chmod +x "$TG_INIT_GO"
    "$TG_INIT_GO" enable >/dev/null 2>&1 || true
  fi
  "$TG_INIT_GO" restart >/dev/null 2>&1 || true
  sleep 1
  pidof tg-ws-proxy-go >/dev/null 2>&1 && info "TG WS Proxy SOCKS5 запущен (порт 2080)!" || warn "Установлен, но процесс не запущен."
}

tg_delete_go() {
  [ -x "$TG_INIT_GO" ] && { "$TG_INIT_GO" stop >/dev/null 2>&1 || true; "$TG_INIT_GO" disable >/dev/null 2>&1 || true; }
  rm -f "$TG_BIN_GO" "$TG_INIT_GO" "$TG_VER_GO_FILE"
  info "TG WS Proxy SOCKS5 удалён."
}

tg_install_rs() {
  check_free_space_kb 5120 || return 1
  tg_refresh_latest
  local arch_f url tgz="${MENU_TMPDIR}/tg-rs.tar.gz" ex="${MENU_TMPDIR}/tg-rs" bin_f sec
  case "$ARCH" in
    aarch64) arch_f="tg-ws-proxy-aarch64-unknown-linux-musl" ;;
    x86_64)  arch_f="tg-ws-proxy-x86_64-unknown-linux-musl" ;;
    armv7)   arch_f="tg-ws-proxy-armv7-unknown-linux-musleabihf" ;;
    mipsel)  arch_f="tg-ws-proxy-mipsel-unknown-linux-musl" ;;
    mips)    arch_f="tg-ws-proxy-mips-unknown-linux-musl" ;;
    *) error "Архитектура не поддерживается для Rust: $ARCH"; return 1 ;;
  esac
  url="https://github.com/valnesfjord/tg-ws-proxy-rs/releases/download/v${TG_RS_LATEST}/${arch_f}.tar.gz"
  info "Скачивание ${arch_f}.tar.gz (v${TG_RS_LATEST})..."
  download_file "$url" "$tgz" || { rm -f "$tgz" 2>/dev/null || true; error "Ошибка скачивания."; return 1; }
  rm -rf "$ex" && mkdir -p "$ex"
  tar -xzf "$tgz" -C "$ex" 2>/dev/null || { rm -rf "$tgz" "$ex" 2>/dev/null || true; error "Ошибка распаковки."; return 1; }
  bin_f=$(find "$ex" -type f -name 'tg-ws-proxy*' | head -1)
  [ -z "$bin_f" ] && { rm -rf "$tgz" "$ex" 2>/dev/null || true; error "Бинарник не найден в архиве."; return 1; }
  cp -f "$bin_f" "$TG_BIN_RS"
  chmod +x "$TG_BIN_RS"
  rm -rf "$tgz" "$ex" 2>/dev/null || true
  echo "$TG_RS_LATEST" > "$TG_VER_RS_FILE"
  if [ ! -f "$TG_INIT_RS" ]; then
    sec=$(tg_gen_secret32) && printf '%s\n' "$sec" | grep -Eq '^[0-9a-f]{32}$' || return 1
    cat > "$TG_INIT_RS" <<EOF
#!/bin/sh /etc/rc.common
START=99
USE_PROCD=1

start_service() {
    procd_open_instance
    procd_set_param command /usr/bin/tg-ws-proxy-rs --host 0.0.0.0 --port 2443 --secret ${sec} --default-domains --cf-balance --cf-priority
    procd_set_param respawn
    procd_close_instance
}
EOF
    chmod +x "$TG_INIT_RS"
    "$TG_INIT_RS" enable >/dev/null 2>&1 || true
  fi
  "$TG_INIT_RS" restart >/dev/null 2>&1 || true
  sleep 1
  pidof tg-ws-proxy-rs >/dev/null 2>&1 && info "TG WS Proxy Rust запущен (порт 2443)!" || warn "Установлен, но процесс не запущен."
}

tg_delete_rs() {
  [ -x "$TG_INIT_RS" ] && { "$TG_INIT_RS" stop >/dev/null 2>&1 || true; "$TG_INIT_RS" disable >/dev/null 2>&1 || true; }
  rm -f "$TG_BIN_RS" "$TG_INIT_RS" "$TG_VER_RS_FILE"
  info "TG WS Proxy Rust удалён."
}

tg_install_mt() {
  check_free_space_kb 5120 || return 1
  local go_suf raz url pkg_tmp arch_pkg
  arch_pkg=$(printf '%s' "${ARCH_RAW:-}" | tr -d ' \t\r\n')
  if [ -z "$arch_pkg" ] || [ "$ARCH_SOURCE" = "uname" ]; then
    local rel_arch=""
    [ -f /etc/openwrt_release ] && rel_arch=$(sed -n "s/^DISTRIB_ARCH=['\"]\([^'\"]*\)['\"].*/\1/p" /etc/openwrt_release 2>/dev/null | head -1 | tr -d ' \t\r\n')
    [ -n "$rel_arch" ] && arch_pkg="$rel_arch"
  fi
  if [ -z "$arch_pkg" ]; then
    error "Не удалось определить OpenWrt архитектуру (ARCH_RAW) для tg-ws-proxy."
    return 1
  fi
  if [ "$ARCH_SOURCE" = "uname" ]; then
    warn "Архитектура определена через uname -m (${arch_pkg}); пакет может не подойти."
  fi
  if [ "$PKG_MGR" = "apk" ]; then go_suf="r1"; raz="apk"; else go_suf="1"; raz="ipk"; fi
  pkg_tmp="${MENU_TMPDIR}/tg-ws-proxy.${raz}"
  url="https://github.com/spatiumstas/tg-ws-proxy-go/releases/download/${TG_MT_PIN}/tg-ws-proxy_${TG_MT_PIN}-${go_suf}_openwrt_${arch_pkg}.${raz}"
  info "Загрузка $(basename "$url")..."
  pkg_update || true
  download_file "$url" "$pkg_tmp" || { error "Ошибка скачивания: $url"; return 1; }
  if [ "$PKG_MGR" = "apk" ]; then
    mkdir -p /etc/apk/keys || return 1
    fetch_key "https://github.com/spatiumstas/tg-ws-proxy-go/releases/download/${TG_MT_PIN}/tg-ws-proxy.pem" /etc/apk/keys/tg-ws-proxy.pem || return 1
    apk add "$pkg_tmp" || { error "Ошибка установки apk."; return 1; }
  else
      opkg_wait || return 1
    opkg install "$pkg_tmp" >/dev/null 2>&1 || { error "Ошибка установки opkg."; return 1; }
  fi
  mkdir -p "$(dirname "$TG_SECRET_FILE")"
  if ! grep -q '^SECRET=.' "$TG_SECRET_FILE" 2>/dev/null; then
    local secret
    secret=$(tg_gen_secret32) && printf '%s\n' "$secret" | grep -Eq '^[0-9a-f]{32}$' || { error "Нет источника случайных данных."; return 1; }
    (umask 077; printf 'SECRET=%s\n' "$secret" > "$MENU_TMPDIR/secret") &&
      atomic_copy "$MENU_TMPDIR/secret" "$TG_SECRET_FILE" 600 || return 1
  fi
  # Keep existing user settings and opkg migration files.
  /etc/init.d/tg-ws-proxy enable >/dev/null 2>&1 || true
  /etc/init.d/tg-ws-proxy restart >/dev/null 2>&1 || true
  sleep 1
  pidof tg-ws-proxy >/dev/null 2>&1 && info "TG WS Proxy MTProto запущен (порт 1443)!" || warn "Установлен, но процесс не запущен."
}

tg_delete_mt() {
  /etc/init.d/tg-ws-proxy stop >/dev/null 2>&1 || true
  /etc/init.d/tg-ws-proxy disable >/dev/null 2>&1 || true
  pkg_remove tg-ws-proxy 2>/dev/null || true
  rm -rf /etc/tg-ws-proxy /etc/tg-ws-proxy.conf /etc/tg-ws-proxy.conf-opkg
  info "TG WS Proxy MTProto удалён."
}

tg_restart_all() {
  local s
  for s in /etc/init.d/tg-ws-proxy /etc/init.d/tg-ws-proxy-go /etc/init.d/tg-ws-proxy-rs /etc/init.d/tgws; do
    [ -x "$s" ] && "$s" restart >/dev/null 2>&1 || true
  done
  info "Все установленные TG WS Proxy перезапущены."
}

tg_remove_all() {
  confirm_no "Удалить все установленные TG WS Proxy?" || return 0
  local s pid
  for s in /etc/init.d/tg-ws* /etc/init.d/tgws; do
    [ -x "$s" ] || continue
    "$s" stop >/dev/null 2>&1 || true
    "$s" disable >/dev/null 2>&1 || true
  done
  pkg_remove tg-ws-proxy tgws 2>/dev/null || true
  for s in tg-ws-proxy tg-ws-proxy-go tg-ws-proxy-rs tgws; do
    for pid in $(pidof "$s" 2>/dev/null); do
      kill "$pid" 2>/dev/null || true
    done
  done
  rm -rf /usr/bin/tg-ws* /etc/init.d/tg-ws* /etc/init.d/tgws /etc/tg-ws* /etc/tgws /etc/config/tg-ws* /etc/config/tgws 2>/dev/null || true
  info "Все TG WS Proxy удалены."
}

run_tgws() {
  local lan_ip v_go v_rs v_mt v_tgws go_act rs_act mt_act st sec_rs sec_mt
  lan_ip=$(tg_lan_ip)
  while :; do
    tg_refresh_latest
    v_go=$(cat "$TG_VER_GO_FILE" 2>/dev/null || true)
    v_rs=$(cat "$TG_VER_RS_FILE" 2>/dev/null || true)
    v_mt=$(pkg_version "tg-ws-proxy" | cut -d- -f1)
    v_tgws=$(pkg_version "tgws")

    go_act="install"; [ -f "$TG_BIN_GO" ] && [ -f "$TG_INIT_GO" ] && { [ "$v_go" = "$TG_GO_LATEST" ] && go_act="installed" || go_act="update"; }
    rs_act="install"; [ -f "$TG_BIN_RS" ] && [ -f "$TG_INIT_RS" ] && { [ "$v_rs" = "$TG_RS_LATEST" ] && rs_act="installed" || rs_act="update"; }
    mt_act="install"; [ -n "$v_mt" ] && { [ "$v_mt" = "$TG_MT_PIN" ] && mt_act="installed" || mt_act="update"; }

    clear 2>/dev/null || true
    printf '%s\n' "${BOLD}${CYAN}════════════════════════════════════════════════════════════${NC}"
    printf '%s\n' "${BOLD}  TG WS PROXY (OpenWrt)${NC}  ${DIM}ARCH: ${ARCH_RAW:-?} (${PKG_MGR:-?}) | LAN: ${lan_ip}${NC}"
    printf '%s\n' "${BOLD}${CYAN}════════════════════════════════════════════════════════════${NC}"

    st=""
    pidof tg-ws-proxy-go >/dev/null 2>&1 && st="${st:+$st / }SOCKS5"
    pidof tg-ws-proxy-rs >/dev/null 2>&1 && st="${st:+$st / }Rust"
    pidof tg-ws-proxy    >/dev/null 2>&1 && st="${st:+$st / }MTProto"
    [ -n "$(tgws status 2>/dev/null)" ] && st="${st:+$st / }sTGWS"
    [ -n "$st" ] && printf "  Запущено: %s\n" "${GREEN}${st}${NC}" || printf "  Запущено: %s\n" "${DIM}нет${NC}"

    if pidof tg-ws-proxy-go >/dev/null 2>&1; then
      printf "\n  ${CYAN}SOCKS5:${NC}  tg://socks?server=%s&port=2080\n" "$lan_ip"
    fi
    if pidof tg-ws-proxy-rs >/dev/null 2>&1 && [ -f "$TG_INIT_RS" ]; then
      sec_rs=$(sed -n 's/.*--secret[[:space:]]*\([0-9a-fA-F]\{32\}\).*/\1/p' "$TG_INIT_RS" | head -1)
      printf "\n  ${CYAN}Rust:${NC}    tg://proxy?server=%s&port=2443&secret=dd%s\n" "$lan_ip" "$sec_rs"
    fi
    if pidof tg-ws-proxy >/dev/null 2>&1 && [ -f "$TG_SECRET_FILE" ]; then
      sec_mt=$(sed -n 's/^SECRET=//p' "$TG_SECRET_FILE" | head -1)
      printf "\n  ${CYAN}MTProto:${NC} tg://proxy?server=%s&port=1443&secret=dd%s\n" "$lan_ip" "$sec_mt"
    fi

    echo
    printf "  1) Меню sTGWS (beta)%s\n" "${v_tgws:+ [v$v_tgws]}"
    case "$go_act" in
      install)   echo "  2) Установить TG WS Proxy SOCKS5 (Go, :2080)" ;;
      update)    echo "  2) Обновить   TG WS Proxy SOCKS5 (${v_go} → ${TG_GO_LATEST})" ;;
      installed) echo "  2) Удалить    TG WS Proxy SOCKS5 (v${v_go})" ;;
    esac
    case "$rs_act" in
      install)   echo "  3) Установить TG WS Proxy Rust (:2443)" ;;
      update)    echo "  3) Обновить   TG WS Proxy Rust (${v_rs} → ${TG_RS_LATEST})" ;;
      installed) echo "  3) Удалить    TG WS Proxy Rust (v${v_rs})" ;;
    esac
    case "$mt_act" in
      install)   echo "  4) Установить TG WS Proxy MTProto (:1443)" ;;
      update)    echo "  4) Обновить   TG WS Proxy MTProto (${v_mt} → ${TG_MT_PIN})" ;;
      installed) echo "  4) Удалить    TG WS Proxy MTProto (v${v_mt})" ;;
    esac
    echo "  5) Удалить все TG WS Proxy"
    echo "  6) Перезапустить все TG WS Proxy"
    echo "  0) ${LBL_BACK}"
    echo
    read_menu "${LBL_PROMPT}" || break
    case "${CHOICE:-0}" in
      1) tg_menu_stgws ;;
      2) case "$go_act" in install|update) tg_install_go ;; installed) tg_delete_go ;; esac; pause ;;
      3) case "$rs_act" in install|update) tg_install_rs ;; installed) tg_delete_rs ;; esac; pause ;;
      4) case "$mt_act" in install|update) tg_install_mt ;; installed) tg_delete_mt ;; esac; pause ;;
      5) tg_remove_all; pause ;;
      6) tg_restart_all; pause ;;
      0|00|q|exit) break ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 11. dpi-detector (встроено: Runnin4ik/dpi-detector)
# ---------------------------------------------------------------------------
DPI_BIN="/usr/bin/dpi-detector"
DPI_PIN_VER="v5.0.0-alpha.21"

dpi_arch_suffix() {
  case "$ARCH" in
    aarch64) echo "arm64" ;;
    x86_64)  echo "x86_64" ;;
    armv7)   echo "armv7" ;;
    mipsel)  echo "mipsel" ;;
    mips)    echo "mips" ;;
    x86)     echo "x86" ;;
    *)       echo "" ;;
  esac
}

dpi_install() {
  check_free_space_kb 4096 || return 1
  local arch_s json tag url=""
  arch_s=$(dpi_arch_suffix)
  if [ -z "$arch_s" ]; then
    error "Архитектура '${ARCH}' не поддерживается dpi-detector."
    return 1
  fi
  info "Поиск последнего релиза Runnin4ik/dpi-detector..."
  local endpoint=/latest
  if confirm_no "Использовать экспериментальный канал (включая alpha)?"; then endpoint='?per_page=1'; fi
  json=$(fetch_url "https://api.github.com/repos/Runnin4ik/dpi-detector/releases$endpoint" || echo "")
  url=$(printf '%s' "$json" | grep -oE '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]+"' | sed 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' | grep -E "linux[-_]${arch_s}$" | head -1)
  if [ -z "$url" ]; then
    json=$(fetch_url "https://api.github.com/repos/Runnin4ik/dpi-detector/releases/latest" || echo "")
    url=$(printf '%s' "$json" | grep -oE '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]+"' | sed 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' | grep -E "linux[-_]${arch_s}$" | head -1)
  fi
  tag=$(printf '%s' "$json" | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | sed 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/')
  if [ -z "$url" ]; then
    error "Для $ARCH нет подходящего файла или GitHub недоступен."
    return 1
  fi
  info "Скачивание $(basename "$url") (${tag:-$DPI_PIN_VER})..."
  if ! download_file "$url" "$DPI_BIN"; then
    error "Не удалось скачать dpi-detector: $url"
    return 1
  fi
  chmod +x "$DPI_BIN"
  info "dpi-detector установлен в $DPI_BIN"
}

dpi_run_bin() {
  [ -x "$DPI_BIN" ] || return 1
  echo
  if [ -c /dev/tty ]; then
    "$DPI_BIN" </dev/tty
  else
    "$DPI_BIN"
  fi
}

run_dpi_detector() {
  if [ ! -x "$DPI_BIN" ]; then
    if confirm_yes "dpi-detector не установлен. Установить и запустить?"; then
      if dpi_install; then
        dpi_run_bin
        pause
      else
        pause
        return 1
      fi
    fi
    return 0
  fi

  while :; do
    local dv
    dv=$("$DPI_BIN" --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+[^[:space:]]*' | head -1)
    clear 2>/dev/null || true
    printf '%s\n' "${BOLD}${CYAN}════════════════════════════════════════════════════════════${NC}"
    printf '%s\n' "${BOLD}  DPI-DETECTOR (OpenWrt)${NC}  ${DIM}v${dv:-?} | ARCH: ${ARCH:-?}${NC}"
    printf '%s\n' "${BOLD}${CYAN}════════════════════════════════════════════════════════════${NC}"
    echo
    echo "  1) Запустить dpi-detector"
    echo "  2) Обновить / переустановить"
    echo "  3) Удалить dpi-detector"
    echo "  0) ${LBL_BACK}"
    echo
    read_menu "${LBL_PROMPT}" || break
    case "${CHOICE:-0}" in
      1) dpi_run_bin; pause ;;
      2) dpi_install; pause ;;
      3) rm -f "$DPI_BIN"; info "dpi-detector удалён."; pause; break ;;
      0|00|q|exit) break ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 12. AmneziaWG для OpenWrt (Slava-Shchipunov/awg-openwrt)
# ---------------------------------------------------------------------------
AWG_INSTALL_URL="https://raw.githubusercontent.com/Slava-Shchipunov/awg-openwrt/7125b719f73e34e45432a6c4fa34f28eec35a05c/amneziawg-install.sh"

run_awg_install() {
  local tmp_awg="${MENU_TMPDIR}/amneziawg-install.sh"
  info "Загрузка установщика AmneziaWG (Slava-Shchipunov/awg-openwrt)..."
  if ! download_file "$AWG_INSTALL_URL" "$tmp_awg"; then
    error "Не удалось скачать ${AWG_INSTALL_URL}"
    return 1
  fi
  [ "$(file_sha256 "$tmp_awg")" = da7a8982a03a78645cc34d1e030e2a9fb03916422af32c77e62b8e73511eeed5 ] || {
    error "Установщик AWG не прошёл проверку."; return 1
  }
  sh -n "$tmp_awg" || return 1
  if [ -c /dev/tty ]; then
    sh "$tmp_awg" </dev/tty
  else
    sh "$tmp_awg"
  fi
}

# Archives contain managed application data, not a sysupgrade image.
backup_list() {
  local file
  for file in "$MENU_DIR"/backup-*.tar.gz; do
    [ -f "$file" ] && [ ! -L "$file" ] || continue
    case "${file##*/}" in *[!A-Za-z0-9._-]*) continue ;; esac
    printf '%s\n' "$file"
  done | sort -r
}

backup_store() {
  local src="$1" tmp sum name file n=1 kb free
  kb=$(du -k "$src" | awk 'NR==1 {print $1}')
  free=$(overlay_free_kb)
  case "$kb:$free" in *[!0-9:]*|:*|*:) return 1 ;; esac
  [ "$free" -ge $((kb+1024)) ] || { error "Недостаточно места для архива и резерва 1 МиБ."; return 1; }
  sum=$(file_sha256 "$src") && [ -n "$sum" ] || return 1
  tmp=$(mktemp "$MENU_DIR/backup-$(date +%Y%m%d-%H%M%S)-XXXXXX") || return 1
  name="$tmp.tar.gz"
  if ! cat "$src" > "$tmp" || [ "$(file_sha256 "$tmp")" != "$sum" ] ||
     ! (umask 077; printf '%s\n' "$sum" > "$name.sha256") || ! mv "$tmp" "$name"; then
    rm -f "$tmp" "$name.sha256"
    return 1
  fi
  info "Сохранён ${name##*/} ($kb КиБ)"
  backup_list | while IFS= read -r file; do
    [ "$file" = "$name" ] && continue
    n=$((n+1))
    if [ "$n" -gt 5 ]; then rm -f "$file" "$file.sha256"; fi
  done
}

backup_tmp_space() {
  local avail
  avail=$(df -kP /tmp 2>/dev/null | awk 'NR==2 {print $4}')
  case "$avail" in ''|*[!0-9]*) return 1 ;; esac
  [ "$avail" -ge $(($1+2048)) ] || { error "Недостаточно места в /tmp."; return 1; }
}

menu_backup_all() {
  local tmp="$MENU_TMPDIR/snapshot.tar.gz" items="" d needed
  for d in etc/nfqws etc/nfqws2 etc/warpscout etc/tg-ws-proxy etc/hosts etc/nfqws-menu/lang etc/config/zapret2 opt/zapret2/ipset; do
    [ -e "/$d" ] && items="$items $d"
  done
  [ -n "$items" ] || { error "Нет файлов для копирования."; return 1; }
  # The list is fixed and contains no spaces or shell patterns.
  needed=$(cd / && du -sk $items | awk '{n+=$1} END {print n+0}') || return 1
  backup_tmp_space "$needed" || return 1
  (umask 077; cd / || exit 1
    if tar --help 2>&1 | grep -q -- '--exclude'; then
      tar --exclude='*.bak.*' -czf "$tmp" $items
    else
      tar -czf "$tmp" $items
    fi) && validate_archive "$tmp" && backup_store "$tmp" || {
      error "Копия не создана. Проверьте место, имена файлов и символические ссылки."; return 1
    }
}

validate_archive() {
  local names="$MENU_TMPDIR/restore.names"
  tar -tzf "$1" > "$names" && [ -s "$names" ] &&
  awk 'NR>4096 || length>512 || /[^A-Za-z0-9_@.+:\/-]/ || /\/\// || /(^|\/)\.\.?(\/|$)/ || seen[$0]++ {exit 1}
       /^(etc\/(nfqws2?|warpscout|tg-ws-proxy)|opt\/zapret2\/ipset)(\/|$)/ {next}
       /^etc\/(hosts|nfqws-menu\/lang|config\/zapret2)$/ {next}
       {exit 1}' "$names" || return 1
  tar -tvzf "$1" > "$names" && awk '!/^[-d]/ {exit 1}
    $3 !~ /^[0-9]+$/ {exit 1}
    {size+=$3; if(size>33554432) exit 1}' "$names"
}

backup_pick() {
  local file i=0 list="$MENU_TMPDIR/archives"
  backup_list > "$list"
  while IFS= read -r file; do
    i=$((i+1))
    printf ' %d) %s  %s\n' "$i" "${file##*/}" "$(du -h "$file" | awk '{print $1}')"
  done < "$list"
  [ "$i" -gt 0 ] || { warn "Архивов пока нет."; return 1; }
  read_menu "Номер архива (0 — назад): " || return 1
  case "$CHOICE" in ''|0|00|*[!0-9]*) return 1 ;; esac
  picked=$(awk -v n="$CHOICE" 'NR==n {print;exit}' "$list")
  [ -f "$picked" ] && [ ! -L "$picked" ]
}

backup_verify() {
  local src="$1" dst="$MENU_TMPDIR/selected.tar.gz" sum
  [ -f "$src" ] && [ ! -L "$src" ] || return 1
  local bytes
  bytes=$(wc -c < "$src") || return 1
  [ "$bytes" -le 35651584 ] && backup_tmp_space $((bytes/1024+1)) || return 1
  (umask 077; cat "$src" > "$dst") || return 1
  if [ -f "$src.sha256" ] && [ ! -L "$src.sha256" ]; then
    sum=$(awk 'NR==1 {print $1; exit}' "$src.sha256")
    [ -n "$sum" ] && [ "$(file_sha256 "$dst")" = "$sum" ] || { error "SHA-256 не совпадает."; return 1; }
  else
    warn "Нет исходной суммы SHA-256. Используйте только свою доверенную копию."
  fi
  validate_archive "$dst" || { error "Повреждённый архив или неподдерживаемые файлы."; return 1; }
}

restore_path_ok() {
  local path="$1"
  while [ "$path" != / ] && [ -n "$path" ]; do
    [ ! -L "$path" ] || return 1
    case "$path" in */*) ;; *) break ;; esac
    path=${path%/*}
  done
  return 0
}

restore_prepare() {
  local dir="$1" file target same=0 changed=0 added=0
  local needed
  needed=$(awk '{n+=int($3/1024)+4} END {print n+0}' "$MENU_TMPDIR/restore.names") || return 1
  backup_tmp_space "$needed" || return 1
  mkdir "$dir/new" "$dir/old" || return 1
  tar -xzf "$MENU_TMPDIR/selected.tar.gz" -C "$dir/new" || return 1
  (cd "$dir/new" && find . -type f) > "$dir/list" || return 1
  : > "$dir/plan" || return 1
  while IFS= read -r file; do
    file=${file#./}
    target="/$file"
    restore_path_ok "$target" || { error "Путь содержит ссылку: $target"; return 1; }
    if [ -f "$target" ]; then
      if cmp -s "$dir/new/$file" "$target"; then same=$((same+1)); continue; fi
      changed=$((changed+1))
      mkdir -p "$dir/old/${file%/*}" && cp -p "$target" "$dir/old/$file" || return 1
      printf ' ~ %s\n' "$target"
    elif [ ! -e "$target" ]; then
      added=$((added+1))
      printf ' + %s\n' "$target"
    else
      error "Необычный тип файла: $target"; return 1
    fi
    printf '%s\n' "$file" >> "$dir/plan" || return 1
  done < "$dir/list"
  info "Изменятся $changed · добавятся $added · совпадают $same"
}

restore_write() {
  local src="$1" dest="$2" tmp mode=600
  restore_path_ok "$dest" || return 1
  mkdir -p "${dest%/*}" || return 1
  tmp=$(mktemp "$dest.restore.XXXXXX") || return 1
  if [ -f "$dest" ]; then
    cp -p "$dest" "$tmp" || { rm -f "$tmp"; return 1; }
  else
    case "$dest" in /etc/hosts|*/lists/*|*/ipset/*|*.bin|*.lua) mode=644 ;; esac
    chmod "$mode" "$tmp" || { rm -f "$tmp"; return 1; }
  fi
  if cat "$src" > "$tmp" && mv -f "$tmp" "$dest"; then return 0; fi
  rm -f "$tmp"
  return 1
}

restore_services() {
  local s rc=0
  for s in $running; do
    timeout 20 "/etc/init.d/$s" restart && timeout 5 "/etc/init.d/$s" running || rc=1
  done
  return "$rc"
}

restore_undo() {
  local dir="$1" file rc=0
  while IFS= read -r file; do
    if [ -f "$dir/old/$file" ]; then
      restore_write "$dir/old/$file" "/$file" || rc=1
    else
      restore_path_ok "/$file" && rm -f "/$file" || rc=1
    fi
  done < "$dir/touched"
  restore_services || rc=1
  return "$rc"
}

restore_worker() {
  local dir="$1" seconds="$2" file rc=0
  : > "$dir/touched" || return 1
  while IFS= read -r file; do
    if [ -f "$dir/old/$file" ]; then
      cmp -s "$dir/old/$file" "/$file" || { rc=1; break; }
    elif [ -e "/$file" ]; then
      rc=1; break
    fi
    printf '%s\n' "$file" >> "$dir/touched" &&
      restore_write "$dir/new/$file" "/$file" || { rc=1; break; }
  done < "$dir/plan"
  if [ "$rc" = 0 ] && restore_services && touch "$dir/ready"; then
    while [ "$seconds" -gt 0 ]; do
      [ ! -f "$dir/accept" ] || return 0
      [ ! -f "$dir/cancel" ] || break
      sleep 1
      seconds=$((seconds-1))
    done
    [ ! -f "$dir/accept" ] || return 0
  fi
  restore_undo "$dir" || return 2
  return 1
}

restore_start() {
  local dir="$1" running="" s pid answer="" rc=0 pending
  if grep -qx 'etc/config/zapret2' "$dir/plan"; then
    pending=$(uci -q changes zapret2) || return 1
    [ -z "$pending" ] || { error "Сначала завершите изменения zapret2 в LuCI."; return 1; }
  fi
  for s in nfqws-keenetic nfqws2-keenetic zapret2 dnsmasq; do
    case "$s" in
      nfqws-keenetic) grep -q '^etc/nfqws/' "$dir/plan" || continue ;;
      nfqws2-keenetic) grep -q '^etc/nfqws2/' "$dir/plan" || continue ;;
      zapret2) grep -Eq '^(etc/config/zapret2|opt/zapret2/)' "$dir/plan" || continue ;;
      dnsmasq) grep -qx 'etc/hosts' "$dir/plan" || continue ;;
    esac
    if [ -x "/etc/init.d/$s" ] && "/etc/init.d/$s" running >/dev/null 2>&1; then running="$running $s"; fi
  done
  if [ -n "$running" ] && ! command -v timeout >/dev/null 2>&1; then
    error "Для безопасного перезапуска служб нужна утилита timeout."
    return 1
  fi
  warn "Перезапуск активных служб:${running:- нет}. Файлы вне архива останутся."
  confirm_no "Записать изменения? Без подтверждения через 60 секунд произойдёт откат." || return 1
  menu_backup_all || return 1
  info "Копия сохранена. Дождитесь запроса подтверждения."
  (
    trap - EXIT
    trap '' HUP INT
    trap - TERM
    result=0
    restore_worker "$dir" 60 || result=$?
    if [ "$result" = 2 ]; then
      logger -t nfqws-restore "Rollback failed. Recovery files in $dir"
    else
      logger -t nfqws-restore "Restore result $result (0 committed, 1 reverted)"
      rm -rf "$dir"
    fi
    rmdir /tmp/nfqws-restore.lock 2>/dev/null || true
    exit "$result"
  ) </dev/null >/dev/null 2>&1 &
  pid=$!
  handed_off=1
  while [ ! -f "$dir/ready" ] && kill -0 "$pid" 2>/dev/null; do sleep 1; done
  if [ -f "$dir/ready" ]; then
    printf 'Связь работает? Сохранить изменения [y/N], 60 с: '
    read -r -t 60 answer || answer=""
    case "$answer" in
      y|Y|yes|д|Д|да) touch "$dir/accept" 2>/dev/null || true ;;
      *) touch "$dir/cancel" 2>/dev/null || true ;;
    esac
  fi
  wait "$pid" || rc=$?
  case "$rc" in
    0) info "Изменения подтверждены." ;;
    1) warn "Изменения отменены. Проверьте службы." ;;
    *) error "Откат не подтверждён. Проверьте $dir/old и logread -e nfqws-restore." ;;
  esac
  return "$rc"
}

backup_compare() (
  picked="" dir="" handed_off=0
  umask 077
  backup_pick && backup_verify "$picked" || exit 1
  mkdir /tmp/nfqws-restore.lock 2>/dev/null || { error "Восстановление уже выполняется."; exit 1; }
  dir=$(mktemp -d /tmp/nfqws-recovery.XXXXXX) || { rmdir /tmp/nfqws-restore.lock; exit 1; }
  trap 'if [ "$handed_off" = 0 ]; then rm -rf "$dir"; rmdir /tmp/nfqws-restore.lock; fi' EXIT
  trap 'exit 1' INT TERM HUP
  [ ! -d /tmp/nfqws-upstream.lock ] || { error "Дождитесь конца синхронизации."; exit 1; }
  restore_prepare "$dir" || { error "Сравнение не завершено."; exit 1; }
  if [ "$1" = restore ] && [ -s "$dir/plan" ]; then restore_start "$dir"; fi
)

menu_restore_all() {
  backup_compare restore
}

backup_schedule() {
  local cron=/etc/crontabs/root out="$MENU_TMPDIR/backup.cron" self
  self=$(_resolve_self_path)
  case "$self" in /etc/*|/root/*|/usr/*) ;; *) return 1 ;; esac
  case "$self" in *[!A-Za-z0-9_./-]*) return 1 ;; esac
  [ -x /etc/init.d/cron ] && mkdir -p /etc/crontabs || return 1
  if [ -f "$cron" ]; then
    atomic_copy "$cron" "$MENU_DIR/cron-before-backup.bak" 600 &&
      awk '!/ # nfqws-daily-backup$/' "$cron" > "$out" || return 1
  else
    : > "$out" || return 1
  fi
  if grep -q ' # nfqws-daily-backup$' "$cron" 2>/dev/null; then
    confirm_no "Выключить ежедневную копию?" || return 0
  else
    confirm_no "Создавать копию ежедневно в 03:40 и включить cron?" || return 0
    echo "40 3 * * * /bin/sh $self backup 2>&1 | logger -t nfqws-backup # nfqws-daily-backup" >> "$out" || return 1
    /etc/init.d/cron enable || return 1
  fi
  atomic_copy "$out" "$cron" 600 && /etc/init.d/cron restart
}

backup_export() {
  local picked="" out
  backup_pick && backup_verify "$picked" || return 1
  out=$(mktemp -d /tmp/nfqws-export.XXXXXX) || return 1
  if ! atomic_copy "$MENU_TMPDIR/selected.tar.gz" "$out/config.tar.gz" 600 ||
     ! (cd "$out" && umask 077 && sha256sum config.tar.gz > config.tar.gz.sha256); then
    rm -rf "$out"
    return 1
  fi
  info "Скачайте архив и сумму по SCP из $out. Архив содержит частные данные."
}

menu_backups() {
  local picked="" src=/tmp/nfqws-import.tar.gz auto
  while :; do
    auto=off
    if grep -q ' # nfqws-daily-backup$' /etc/crontabs/root 2>/dev/null; then auto=on; fi
    printf '\nКопии приложений · последние 5 · cron %s\n' "$auto"
    echo " 1) Создать копию"
    echo " 2) Список архивов"
    echo " 3) Сравнить с текущими файлами"
    echo " 4) Восстановить с таймером 60 с"
    echo " 5) Экспортировать в /tmp"
    echo " 6) Импортировать $src"
    echo " 7) Ежедневная копия в 03:40"
    echo " 8) Удалить выбранный архив"
    echo " 0) Назад"
    read_menu "$LBL_PROMPT" || return 0
    case "$CHOICE" in
      1) menu_backup_all ;;
      2) if [ -n "$(backup_list)" ]; then
           backup_list | while IFS= read -r picked; do du -h "$picked"; done
         else info "Архивов пока нет."; fi ;;
      3) backup_compare compare ;;
      4) menu_restore_all ;;
      5) backup_export || warn "Экспорт не выполнен." ;;
      6)
        warn "Только собственные архивы. Конфигурации могут содержать исполняемые команды."
        if confirm_no "Импортировать доверенный архив без применения?"; then
          backup_verify "$src" && backup_store "$MENU_TMPDIR/selected.tar.gz" || error "Импорт не выполнен."
        fi ;;
      7) backup_schedule || error "Не удалось изменить расписание." ;;
      8) if backup_pick && confirm_no "Удалить ${picked##*/}?"; then rm -f "$picked" "$picked.sha256" || error "Ошибка удаления."; fi ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор." ;;
    esac
    pause
  done
}

# Local health checks. Never source user configuration or include raw rules.
doctor_note() {
  local mark="$1"
  case "$mark" in
    OK) good=$((good+1)) ;;
    WARN) warnings=$((warnings+1)) ;;
    ERR) errors=$((errors+1)) ;;
  esac
  printf '[%s] %s\n' "$mark" "$2" >> "$details" || return 1
  if [ -n "${3:-}" ]; then printf ' • %s\n' "$3" >> "$tips"; fi
}

doctor_system() {
  local year kb ram point changes
  case "$PKG_MGR" in
    apk|opkg) doctor_note OK "Пакетный менеджер — $PKG_MGR" ;;
    *) doctor_note ERR "Не найдены apk и opkg" "Проверьте PATH и наличие пакетного менеджера в прошивке." ;;
  esac
  if [ -n "$ARCH" ]; then
    doctor_note OK "Архитектура — $ARCH_RAW ($ARCH_SOURCE)"
  else
    doctor_note WARN "Архитектура не определена" "Сверьте uname -m и архитектуру пакетов перед установкой."
  fi
  year=$(date +%Y)
  case "$year" in
    202[4-9]|20[3-9][0-9]) doctor_note OK "Дата — $(date '+%Y-%m-%d %H:%M %z') · проверен только год" ;;
    *) doctor_note WARN "Подозрительная дата — $year" "Сверьте часы и NTP. Неверное время мешает проверке TLS." ;;
  esac
  for point in /overlay /tmp; do
    kb=$(df -kP "$point" 2>/dev/null | awk 'NR==2 {print $4}')
    case "$kb" in
      ''|*[!0-9]*) doctor_note WARN "$point · нет данных" "Проверьте точки монтирования через df -h." ;;
      *)
        if [ "$kb" -lt 2048 ]; then
          doctor_note WARN "$point · свободно $kb КиБ" "Перед обновлением освободите место в $point. Проверьте копии через 21 → 11."
        else doctor_note OK "$point · свободно $((kb/1024)) МиБ"; fi ;;
    esac
  done
  ram=$(awk '/^MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || true)
  case "$ram" in
    ''|*[!0-9]*) doctor_note INFO "MemAvailable недоступен" ;;
    *) if [ "$ram" -lt 8192 ]; then
         doctor_note WARN "Доступно $ram КиБ RAM" "Проверьте потребление памяти через top перед распаковкой архивов."
       else doctor_note OK "Доступно $((ram/1024)) МиБ RAM"; fi ;;
  esac
  if ! command -v uci >/dev/null 2>&1; then
    doctor_note ERR "Нет uci" "Проверьте /sbin/uci и PATH."
  else
    for point in network firewall dhcp; do
      if uci -q show "$point" >/dev/null 2>&1; then doctor_note OK "UCI · $point"
      else doctor_note WARN "UCI · не читается $point" "Проверьте синтаксис /etc/config/$point."; fi
    done
    changes=$(uci -q changes 2>/dev/null | awk 'END {print NR}')
    if [ "$changes" -gt 0 ]; then
      doctor_note WARN "Есть несохранённые изменения UCI" "Завершите или отмените правки в LuCI перед сменой конфигурации."
    fi
  fi
  if command -v curl >/dev/null 2>&1; then doctor_note OK "curl доступен"
  else doctor_note INFO "Без curl замеры TLS ограничены"; fi
  if grep -Eq '^[[:space:]]*nameserver[[:space:]]+[^#[:space:]]' /etc/resolv.conf 2>/dev/null; then
    doctor_note OK "DNS · в resolv.conf указан сервер"
  else
    doctor_note WARN "DNS · сервер в resolv.conf не найден" "Проверьте назначение DNS на WAN. Сетевой тест доступен в 13 → 6."
  fi
  if pkg_is_installed https-dns-proxy && ! pidof https-dns-proxy >/dev/null 2>&1; then
    doctor_note WARN "https-dns-proxy установлен, процесс не найден" "Если используете DoH, проверьте настройки в разделе 20."
  fi
}

doctor_engines() {
  local kind pkg cfg init active version name
  for kind in 1 2 z2; do
    case "$kind" in
      1) pkg=nfqws-keenetic; name=nfqws ;;
      2) pkg=nfqws2-keenetic; name=nfqws2 ;;
      z2) pkg=zapret2; name=zapret2 ;;
    esac
    init="/etc/init.d/$pkg"
    if [ "$kind" = z2 ]; then cfg=/etc/config/zapret2; else cfg=$(nfqws_conf_path "$kind"); fi
    if ! pkg_is_installed "$pkg" && [ ! -f "$cfg" ] && [ ! -e "$init" ]; then continue; fi
    engines=$((engines+1))
    version=$(pkg_version "$pkg" 2>/dev/null || true)
    active=0
    case "$kind" in
      1) nfqws_service_running 1 && active=1 ;;
      2) dashboard_n2_running && active=1 ;;
      z2) zapret2_running && active=1 ;;
    esac
    if [ "$active" = 1 ]; then
      running=$((running+1))
      doctor_note OK "$name ${version:-?} · процесс найден"
    else
      doctor_note WARN "$name ${version:-?} · процесс не найден" "Если $name нужен, проверьте logread -e $name."
    fi
    if [ ! -x "$init" ]; then
      doctor_note ERR "Недоступен $init" "Проверьте установку $pkg и права на запуск."
    fi
    if [ ! -s "$cfg" ]; then
      doctor_note ERR "Нет или пуст $cfg" "Сравните $cfg с копиями через 21 → 11 → 3."
    elif [ "$kind" = z2 ]; then
      if uci -q get zapret2.config >/dev/null 2>&1; then doctor_note OK "Секция zapret2.config читается"
      else doctor_note ERR "Не читается zapret2.config" "Проверьте секцию config в /etc/config/zapret2."; fi
    elif sh -n "$cfg" >/dev/null 2>&1; then doctor_note OK "$cfg · синтаксис sh"
    else doctor_note ERR "Синтаксическая ошибка в $cfg" "Запустите пункт 18 и проверьте кавычки в $cfg."; fi
  done
  if [ "$engines" = 0 ]; then doctor_note INFO "Установленные движки не обнаружены · разделы 1 и 2"; fi
  if [ "$running" -gt 1 ]; then
    doctor_note WARN "Запущено несколько движков" "Проверьте, не пересекаются ли очереди и правила служб."
  fi
}

doctor_firewall() {
  local queues summary duplicates
  if [ "$engines" -gt 0 ]; then
    if check_nfqueue_kmods; then doctor_note OK "Обнаружена поддержка NFQUEUE в модулях или пакетах"
    else doctor_note WARN "Модули NFQUEUE не обнаружены" "Проверьте модули ядра в 21 → 3. Возможна встроенная поддержка."; fi
    if [ -r /proc/net/netfilter/nfnetlink_queue ]; then
      queues=$(awk 'NF {n++} END {print n+0}' /proc/net/netfilter/nfnetlink_queue)
      if [ "$running" -gt 0 ] && [ "$queues" = 0 ]; then
        doctor_note WARN "Процесс работает, зарегистрированных очередей нет" "Проверьте журнал службы и номер NFQUEUE в пункте 18."
      else doctor_note INFO "Зарегистрировано очередей — $queues"; fi
    else doctor_note INFO "Список очередей ядра недоступен"; fi
    if flow_offload_enabled && ! flow_offload_fix_applied; then
      doctor_note WARN "Включён Flow Offloading без FIX меню" "Проверьте совместимость ускорения в 21 → 5."
    fi
  fi
  if ! command -v nft >/dev/null 2>&1; then
    doctor_note INFO "nft недоступен · проверка firewall4 пропущена"
    return 0
  fi
  # Only keep aggregate counts. Ignore changing packet and byte counters.
  summary=$(nft list ruleset 2>/dev/null | awk '
    $1=="table" {t=$2 "/" $3; c=""; if(t=="inet/fw4") fw=1; next}
    $1=="chain" {c=$2; next}
    $1=="}" {c=""; next}
    c!="" && /(^|[[:space:]])queue([[:space:]]|$)/ {
      sub(/[[:space:]]+comment ".*/,"")
      if ($0 !~ /(^|[[:space:]])queue([[:space:]]|$)/) next
      gsub(/counter packets [0-9]+ bytes [0-9]+/,"counter")
      if (++seen[t,c,$0]>1) dup++
    }
    END {print fw+0,dup+0}')
  if [ "${summary%% *}" = 1 ]; then doctor_note OK "Таблица inet fw4 найдена"
  else doctor_note WARN "Таблица inet fw4 не подтверждена" "Проверьте nft list tables и используемый firewall."; fi
  duplicates=${summary##* }
  if [ "$duplicates" -gt 0 ]; then
    doctor_note WARN "Повторяющиеся правила queue в одной цепочке — $duplicates" "Сверьте правила и их владельцев перед изменением firewall."
  fi
}

doctor_warp_and_vpn() {
  local warp_routes=0 warp_ifc="" warp_peer="" rai=""
  if command -v uci >/dev/null 2>&1; then
    warp_routes=$(uci show network 2>/dev/null | grep -cE '^network\.warp_r[0-9]+=route$' 2>/dev/null) || warp_routes=0
    case "$warp_routes" in ''|*[!0-9]*) warp_routes=0 ;; esac
    warp_ifc=$(uci show network 2>/dev/null | sed -nE "s/^network\.(warp[^.=]*)\.proto=['\"]?(amneziawg|wireguard)['\"]?$/\1/p" | head -n 1)
    if [ -n "$warp_ifc" ]; then
      if ip link show dev "$warp_ifc" 2>/dev/null | grep -qE '[<,]UP[,>]'; then
        doctor_note OK "WARP · интерфейс $warp_ifc поднят"
      elif [ "$warp_routes" -gt 0 ]; then
        doctor_note WARN "WARP · $warp_ifc DOWN при $warp_routes маршрутах GGC" "Проверьте туннель в 6 → 17 → 4 или откатите маршруты в 6 → 17 → 6."
      else
        doctor_note INFO "WARP · интерфейс $warp_ifc сейчас DOWN"
      fi
      warp_peer=$(uci show network 2>/dev/null | sed -nE "s/^network\.([^.=]+)=(amneziawg|wireguard)_${warp_ifc}$/\1/p" | head -n 1)
      [ -z "$warp_peer" ] && warp_peer="${warp_ifc}_peer"
      rai=$(uci -q get "network.${warp_peer}.route_allowed_ips" 2>/dev/null || true)
      if [ "$rai" = "1" ] && [ "$engines" -gt 0 ]; then
        doctor_note WARN "WARP · route_allowed_ips=1 заворачивает весь трафик" "Для гибридной схемы (GGC → WARP, остальное → nfqws/zapret2) используйте 6 → 17 → 1."
      fi
      if [ -x /usr/bin/warp-watchdog.sh ] && grep -qE '/usr/bin/warp-watchdog\.sh' /etc/crontabs/root 2>/dev/null; then
        doctor_note OK "WARP Watchdog · активен в cron"
      elif [ "$warp_routes" -gt 0 ]; then
        doctor_note INFO "WARP Watchdog не включён · автосмена endpoint доступна в 6 → 17 → 3"
      fi
    elif [ "$warp_routes" -gt 0 ]; then
      doctor_note WARN "Есть маршруты warp_r* ($warp_routes), но WARP-интерфейс не найден" "Очистите маршруты через 6 → 17 → 6."
    fi
  fi
  if pidof sing-box >/dev/null 2>&1 || [ -x /etc/init.d/podkop ] || [ -x /etc/init.d/pbr ]; then
    doctor_note INFO "Обнаружен VPN/PBR (podkop/sing-box/pbr) · разделяйте списки доменов с nfqws/zapret2"
  fi
}

doctor_run() (
  local good=0 warnings=0 errors=0 engines=0 running=0 work details tips report rc=0
  work=$(mktemp -d /tmp/nfqws-doctor.XXXXXX) || return 1
  trap 'rm -rf "$work" 2>/dev/null || true' EXIT
  trap 'exit 130' INT TERM HUP
  details="$work/details"; tips="$work/tips"; report="$work/report"
  : > "$tips" && : > "$details" || return 1
  doctor_system
  doctor_engines
  doctor_firewall
  doctor_warp_and_vpn
  {
    printf 'Доктор OpenWrt · %s · %s\n' "$SCRIPT_VERSION" "$(date '+%Y-%m-%d %H:%M')"
    printf '%s · %s\n' "$OWRT_MODEL" "$OWRT_RELEASE"
    cat "$details"
    printf '\nУспешно %d · предупреждений %d · ошибок %d\n' "$good" "$warnings" "$errors"
    if [ -s "$tips" ]; then
      echo "Рекомендации"
      sort -u "$tips"
    fi
  } > "$report" || rc=1
  cat "$report"
  if [ "$rc" = 0 ] && atomic_copy "$report" /tmp/nfqws-doctor.txt 600; then
    info "Отчёт · /tmp/nfqws-doctor.txt"
  else warn "Не удалось сохранить отчёт."; rc=1; fi
  [ "$errors" = 0 ] && [ "$rc" = 0 ]
)

doctor_report() {
  if [ -f /tmp/nfqws-doctor.txt ] && [ ! -L /tmp/nfqws-doctor.txt ]; then cat /tmp/nfqws-doctor.txt
  else warn "Нет отчёта. Запустите menu doctor."; return 1; fi
}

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
    echo " 11) Менеджер резервных копий"
    echo " 12) Доктор OpenWrt"
    echo " 13) Последний отчёт доктора"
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
        if [ -x /etc/init.d/nfqws-keenetic-web ]; then
          /etc/init.d/nfqws-keenetic-web restart && info "nfqws-keenetic-web перезапущен"
        elif pkg_is_installed nfqws-keenetic-web && [ -x /etc/init.d/lighttpd ]; then
          /etc/init.d/lighttpd restart && info "lighttpd (nfqws-keenetic-web) перезапущен"
        fi
        pause
        ;;
      5) toggle_flow_offload_fix; pause ;;
      6) menu_backup_all; pause ;;
      7) menu_restore_all; pause ;;
      8) menu_clear_logs; pause ;;
      9) menu_openwrt_mirrors ;;
      10) menu_github_mirrors ;;
      11) menu_backups ;;
      12) doctor_run; pause ;;
      13) doctor_report; pause ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 88. Удаление пакетов
# ---------------------------------------------------------------------------
menu_remove() {
  local s
  while :; do
    echo
    printf '%s\n' "${BOLD}── ${LBL_M88} ──${NC}"
    echo "  1) Удалить nfqws-keenetic (v1)"
    echo "  2) Удалить nfqws2-keenetic (v2)"
    echo "  3) Удалить nfqws-keenetic-web"
    echo "  4) Удалить warpscout"
    echo "  5) Удалить всё (nfqws + web + warpscout)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        remove_installed nfqws-keenetic || { pause; continue; }
        info "nfqws-keenetic удалён."
        pause
        ;;
      2)
        remove_installed nfqws2-keenetic || { pause; continue; }
        info "nfqws2-keenetic удалён."
        pause
        ;;
      3)
        remove_installed nfqws-keenetic-web || { pause; continue; }
        info "nfqws-keenetic-web удалён."
        pause
        ;;
      4)
        rm -f /usr/bin/warpscout
        if confirm_no "Удалить данные /etc/warpscout?"; then
          rm -rf /etc/warpscout
        fi
        info "warpscout удалён."
        pause
        ;;
      5)
        confirm_no "Удалить все компоненты nfqws и warpscout?" || continue
        remove_installed nfqws-keenetic-web nfqws2-keenetic nfqws-keenetic || { pause; continue; }
        rm -f /usr/bin/warpscout
        info "Компоненты удалены."
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

# Read-only version checks never invoke installers or source downloaded files.
update_note() {
  local log="$CACHE_DIR/updates.log" tmp
  tmp=$(mktemp "$CACHE_DIR/.log.XXXXXX") || return 1
  if [ -f "$log" ] && [ ! -L "$log" ]; then tail -n 79 "$log" > "$tmp"; fi
  printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M')" "$*" >> "$tmp" && mv -f "$tmp" "$log" || {
    rm -f "$tmp"; return 1
  }
}

normalize_menu_script() {
  local input="$1"
  sed 's/\r$//' "$input" > "$input.lf" && sh -n "$input.lf" 2>/dev/null &&
    grep -Eq '^SCRIPT_VERSION="[0-9][0-9A-Za-z._-]*"$' "$input.lf" &&
    mv -f "$input.lf" "$input"
}

inventory_file() {
  local file="$1" ref="$2" url="${3:-}" name sum="" cur="" color="" state="" source=""
  [ -f "$file" ] || return 0
  name=${file##*/}
  count=$((count+1))
  if [ "$mode" = fetch ]; then
    [ -n "$url" ] || return 0
    printf '  %s\n' "$name"
    if [ "$url" = manifest ]; then
      [ -s "$index" ] || { failed=$((failed+1)); return 0; }
      sum=$(awk -v path="strategies/blobs/$name" '{sub(/\r$/,"");f=$2;sub(/^\*/,"",f);if(f==path && length($1)==64 && $1~/^[0-9a-f]+$/){print $1;exit}}' "$index")
      [ -n "$sum" ] || { warn "В каталоге нет $name"; return 0; }
    elif download_file "$url" "$scratch" && [ -s "$scratch" ] &&
         ! head -c 512 "$scratch" | grep -Eiq '<html|<!doctype html'; then
      sum=$(file_sha256 "$scratch" || true)
    fi
    if [ -n "$sum" ] && printf '%s  %s\n' "$sum" "$file" >> "$next"; then
      matched=$((matched+1))
    else
      warn "Не получен эталон $name"
      failed=$((failed+1))
    fi
    return 0
  fi
  if [ "$url" = manifest ]; then ref=$BLOBS_SUMS_CACHE; fi
  if [ -n "$url" ] && [ -s "$refs" ] && [ ! "$ref" -nt "$refs" ]; then
    sum=$(awk -v path="$file" '$2==path {print $1;exit}' "$refs")
    [ -z "$sum" ] || source="снимок"
  fi
  if [ -z "$sum" ]; then
    if [ "$url" = manifest ]; then
      sum=$(blob_expected_sha256 "$name" 2>/dev/null || true)
    elif [ -n "$ref" ] && [ -f "$ref" ]; then sum=$(file_sha256 "$ref" || true); fi
    [ -z "$sum" ] || source="кэш"
  fi
  if [ ! -r "$file" ] || { [ ! -s "$file" ] && [ "${file##*.}" != txt ] && [ "${file##*.}" != list ]; }; then
    state='пуст или недоступен'; color=$RED; failed=$((failed+1))
  elif [ -z "$url" ]; then
    state='установлен'; color=$DIM; installed=$((installed+1))
  elif [ -z "$sum" ]; then
    state='нет эталона'; color=$YELLOW; missing=$((missing+1))
  else
    cur=$(file_sha256 "$file" || true)
    if [ -z "$cur" ]; then state='ошибка SHA-256'; color=$RED; failed=$((failed+1))
    elif [ "$cur" = "$sum" ]; then state='совпадает'; color=$GREEN; matched=$((matched+1))
    else state='отличается'; color=$YELLOW; changed=$((changed+1)); fi
  fi
  if [ "$heading" != "$section" ]; then printf '\n%s[%s]%s\n' "$CYAN" "$section" "$NC"; heading=$section; fi
  printf ' %s%s%s · %s\n' "$color" "$state" "$NC" "$name"
  if [ "$mode" = detail ]; then
    if [ -z "$cur" ]; then cur=$(file_sha256 "$file" 2>/dev/null || true); fi
    if [ "$url" = manifest ]; then url="$RAW_BASE/SHA256SUMS"; fi
    printf '   %s\n' "$file"
    [ -z "$url" ] || printf '   Источник · %s\n' "$url"
    [ -z "$sum" ] || printf '   %s SHA-256 · %s\n' "$source" "$sum"
    [ -z "$cur" ] || printf '   Файл SHA-256 · %s\n' "$cur"
  fi
}

update_inventory() {
  local mode="${1:-summary}" count=0 matched=0 missing=0 changed=0 installed=0 failed=0
  local v dir file key pair name url section heading="" zdir=/opt/zapret2
  local refs="$CACHE_DIR/inventory.sha256" next="$MENU_TMPDIR/inventory.next"
  local scratch="$MENU_TMPDIR/inventory.item" index="$MENU_TMPDIR/inventory.index"
  if [ "$mode" = fetch ]; then
    : > "$next" || return 1
    : > "$index" || return 1
    if [ -d /etc/nfqws ] || [ -d /etc/nfqws2 ]; then
      if ! download_file "$RAW_BASE/SHA256SUMS" "$index" ||
         ! grep -Eq '^[0-9a-f]{64}[[:space:]]+\*?strategies/blobs/' "$index"; then : > "$index"; fi
    fi
  else
    printf '%sИнвентаризация · локальная проверка%s\n' "$BOLD" "$NC"
    if [ -s "$refs" ]; then printf 'Снимок · %s\n' "$(date -r "$refs" '+%d.%m.%Y %H:%M' 2>/dev/null || echo '?')"; fi
  fi
  section="IPSET · zapret2"
  for pair in list-google.txt:zapret-hosts-google.txt list-general.txt:zapret-hosts-user.txt list-exclude.txt:zapret-hosts-user-exclude.txt ipset-exclude.txt:zapret-ip-exclude.txt ipset-service.txt:cust4.txt; do
    key=${pair%%:*}
    url="$FLOWSEAL_RAW/lists/$key"
    [ "$key" != ipset-service.txt ] || url="$FLOWSEAL_RAW/.service/$key"
    inventory_file "$zdir/ipset/${pair#*:}" "$CACHE_DIR/flowseal/$key" "$url"
  done
  for file in "$zdir/ipset/"*.txt; do
    case "${file##*/}" in zapret-hosts-google.txt|zapret-hosts-user.txt|zapret-hosts-user-exclude.txt|zapret-ip-exclude.txt|cust4.txt) continue ;; esac
    inventory_file "$file" ""
  done
  section="LUA · zapret2"
  for file in "$zdir/lua/"*.lua; do
    name=${file##*/}
    case "$name" in
      quic-upgrade.lua|wssize-compensate.lua|wssize-retry.lua|tls-watchdog.lua|yt-cdn-observe.lua)
        inventory_file "$file" "$CACHE_DIR/openwrt-lua/$name" "$OPENWRT_RAW_BASE/$name" ;;
      *) inventory_file "$file" "" ;;
    esac
  done
  section="BLOBS · zapret2"
  for file in "$zdir/files/fake/"*.bin; do
    name=${file##*/}
    case "$name" in
      tls_clienthello_custom.bin) inventory_file "$file" "" "$OPENWRT_RAW_BASE/$name" ;;
      *) inventory_file "$file" "" ;;
    esac
  done
  for v in 1 2; do
    section="IPSET · nfqws$v"
    dir=$(nfqws_lists_dir "$v")
    for key in ipset.list ipset_exclude.list google.list; do
      inventory_file "$dir/$key" "$CACHE_DIR/nfqws-lists/nfqws$v-$key" "$RAW_BASE/strategies/lists/$key"
    done
    section="BLOBS · nfqws$v"
    dir=$(nfqws_blobs_dir "$v")
    for file in "$dir/"*.bin; do inventory_file "$file" "" manifest; done
  done
  section="LUA · nfqws2"
  for file in /etc/nfqws2/lua/*.lua; do inventory_file "$file" ""; done
  section="BLOBS · nfqws1"
  for file in /etc/nfqws/blobs/*.bin; do inventory_file "$file" ""; done
  if [ "$mode" = fetch ]; then
    if [ "$matched" -eq 0 ] || [ "$failed" -ne 0 ]; then
      warn "Снимок не обновлён. Получено $matched, ошибок $failed. Прежние эталоны сохранены."
      return 1
    fi
    atomic_copy "$next" "$refs" 600 || { error "Снимок не сохранён."; return 1; }
    info "Получено эталонов — $matched. Рабочие файлы не менялись."
    return 0
  fi
  printf '\nФайлов проверено — %s\n' "$count"
  printf 'Совпадает %d · отличается %d · ошибок %d\n' "$matched" "$changed" "$failed"
  printf 'Нет эталона %d · только наличие %d\n' "$missing" "$installed"
  if [ "$missing" -gt 0 ]; then echo "Нажмите 1 для загрузки эталонов."; fi
  if [ "$installed" -gt 0 ]; then echo "Установлен — без известного эталона."; fi
  return 0
}

inventory_menu() {
  local mode=summary
  while :; do
    screen_clear
    update_inventory "$mode"
    echo " 1) Получить эталоны без установки"
    if [ "$mode" = summary ]; then echo " 2) Пути и контрольные суммы"; else echo " 2) Краткий вид"; fi
    echo " 0) Назад"
    read_menu "$LBL_PROMPT" || return 0
    case "$CHOICE" in
      1) update_inventory fetch; pause ;;
      2) if [ "$mode" = summary ]; then mode=detail; else mode=summary; fi ;;
      0|00|"") return 0 ;;
    esac
  done
}

update_step() {
  local section="$1"
  shift
  if "$@"; then
    update_note "$section · OK" || warn "Журнал недоступен."
  else
    update_note "$section · ошибка" || true
    warn "$section — ошибка обновления."
    return 1
  fi
}

update_options() {
  local key label flag choice i
  while :; do
    screen_clear
    echo "Состав ручной и ежедневной синхронизации"
    i=0
    for key in catalog flow lists lua blobs z2 nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web; do
      i=$((i+1))
      case "$key" in
        catalog) label="Кэш стратегий nfqws" ;;
        flow) label="Списки Flowseal для zapret2" ;;
        lists) label="Списки nfqws и IPSet" ;;
        lua) label="Lua для zapret2" ;;
        blobs) label="Blobs nfqws" ;;
        z2) label="Скачать релиз zapret2 + LuCI" ;;
        *) label="$key" ;;
      esac
      flag=ON
      [ ! -f "$MENU_DIR/skip-$key" ] || flag=OFF
      printf ' %d) [%s] %s\n' "$i" "$flag" "$label"
    done
    echo "Пакеты 7–9 устанавливаются только при включённом 25 → 6."
    echo "Меню и zapret2 устанавливаются вручную."
    read_menu "Переключить пункт (0 — назад): " || return 0
    case "$CHOICE" in
      0|00|"") return 0 ;;
      [1-9]) choice=$CHOICE ;;
      *) continue ;;
    esac
    set -- catalog flow lists lua blobs z2 nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web
    shift $((choice-1))
    key=$1
    if [ -f "$MENU_DIR/skip-$key" ]; then
      rm -f "$MENU_DIR/skip-$key" || { error "Ошибка записи"; continue; }
      update_note "$key · ON"
    else
      touch "$MENU_DIR/skip-$key" || { error "Ошибка записи"; continue; }
      update_note "$key · OFF"
    fi
  done
}

update_versions() {
  local file="$MENU_TMPDIR/release.check" sums="$MENU_TMPDIR/release.sha" expected latest tag
  local p current candidate rc=0 feed_ok=0 rows="$MENU_TMPDIR/feed.check"
  printf 'Проверка %s · %s\n' "$(date '+%d.%m.%Y %H:%M')" "$PKG_MGR"
  echo "Компонент · установлено → источник"
  latest="?"
  if [ "$SELF_UPDATE_URL" = "$OPENWRT_RAW_BASE/nfqws-menu.sh" ]; then
    if download_file "$SELF_UPDATE_URL?t=$(date +%s)" "$file" &&
       download_file "$OPENWRT_RAW_BASE/SHA256SUMS?t=$(date +%s)" "$sums"; then
      expected=$(awk '{sub(/\r$/,"");f=$2;sub(/^\*/,"",f);if(f=="nfqws-menu.sh"){print $1;exit}}' "$sums")
      if [ -n "$expected" ] && [ "$(file_sha256 "$file")" = "$expected" ] && normalize_menu_script "$file"; then
        latest=$(sed -n 's/^SCRIPT_VERSION="\([0-9][0-9A-Za-z._-]*\)"$/\1/p' "$file" | head -1)
      fi
    fi
    case "$latest" in ''|'?') rc=1; latest="?" ;; esac
  else
    latest="свой URL · вручную"
  fi
  printf 'Меню · %s → %s\n' "$SCRIPT_VERSION" "$latest"
  tag=""
  if command -v jsonfilter >/dev/null 2>&1 &&
     download_file https://api.github.com/repos/Dushnilin/zapret2-openwrt/releases/latest "$file"; then
    tag=$(jsonfilter -i "$file" -e '@.tag_name' 2>/dev/null | grep -E '^v[0-9]+(\.[0-9]+){2,3}$' | head -1)
  fi
  [ -n "$tag" ] || rc=1
  for p in zapret2 luci-app-zapret2; do
    current=$(pkg_version "$p" 2>/dev/null || true)
    printf '%s · %s → релиз %s\n' "$p" "${current:-—}" "${tag:-?}"
  done
  echo "NFQWS · локальный индекс пакетов"
  case "$PKG_MGR" in
    apk) apk list --upgradable > "$rows" 2>/dev/null && feed_ok=1 ;;
    opkg) opkg list-upgradable > "$rows" 2>/dev/null && feed_ok=1 ;;
  esac
  if [ "$feed_ok" != 1 ]; then echo "Индекс недоступен"; rc=1; fi
  for p in nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web; do
    current=$(pkg_version "$p" 2>/dev/null || true)
    [ -n "$current" ] || continue
    candidate="?"
    if [ "$feed_ok" = 1 ]; then
      candidate=$(awk -v p="$p" '$1==p && $2=="-" {print $NF;exit}
        index($1,p "-")==1 && substr($1,length(p)+2,1)~/[0-9]/ {print substr($1,length(p)+2);exit}' "$rows")
    fi
    printf '%s · %s → %s\n' "$p" "$current" "${candidate:-нет в списке обновлений}"
  done
  return "$rc"
}

update_scan() {
  local report="$MENU_TMPDIR/versions" rc=0
  [ ! -f "$MENU_DIR/self_update_url" ] || SELF_UPDATE_URL=$(tr -d '\r\n' < "$MENU_DIR/self_update_url")
  info "Проверка версий без установки…"
  update_versions > "$report" || rc=1
  cat "$report"
  atomic_copy "$report" "$CACHE_DIR/versions" 600 || return 1
  if [ "$rc" = 0 ]; then update_note "Версии · OK"
  else update_note "Версии · неполные данные"; warn "Знак ? означает недоступные данные."; fi
  return "$rc"
}

update_panel() {
  local tag="" time=""
  printf '\n%sЦентр обновлений · %s · %s%s\n' "$BOLD" "$SCRIPT_VERSION" "$PKG_MGR" "$NC"
  if [ -s "$CACHE_DIR/versions" ]; then cat "$CACHE_DIR/versions"
  else echo "Версии ещё не проверялись · пункт 7"; fi
  if [ -s "$CACHE_DIR/z2-next/version" ]; then
    tag=$(head -1 "$CACHE_DIR/z2-next/version")
    printf 'В кэше zapret2 %s · установка через 5\n' "$tag"
  fi
  if [ -s "$CACHE_DIR/last-sync" ]; then
    time=$(head -1 "$CACHE_DIR/last-sync")
    echo "Последняя успешная синхронизация · $time"
  fi
}

# ---------------------------------------------------------------------------
# 99. Обновление (информация / проверка)
# ---------------------------------------------------------------------------
# Only refresh data. Never execute an upstream installer or replace the active strategy in cron.
sync_catalog() {
  local index="$MENU_TMPDIR/catalog" sums="$MENU_TMPDIR/blob-index" v f name digest rc=0
  download_file "$RAW_BASE/SHA256SUMS" "$index" || return 1
  awk 'length($1)==64 && $1 ~ /^[a-f0-9]+$/ {
    sub(/\r$/,""); f=$2; sub(/^\*/,"",f)
    if (f ~ /^strategies\/nfqws1\/[A-Za-z0-9_.-]+\.conf$/) a++
    if (f ~ /^strategies\/nfqws2\/[A-Za-z0-9_.-]+\.conf$/) b++
    if (f ~ /^strategies\/blobs\/[A-Za-z0-9_.-]+\.bin$/) {
      sub(/^strategies\/blobs\//,"",f); print $1 "  " f; c++
    }
  } END {if (!a || !b || !c) exit 1}' "$index" > "$sums" || return 1
  for v in 1 2; do
    [ ! -f "$MENU_DIR/skip-catalog" ] || break
    for f in "$STRAT_CACHE_DIR/nfqws$v/"*.conf; do
      [ -f "$f" ] || continue
      name=${f##*/}
      digest=$(awk -v path="strategies/nfqws$v/$name" '{sub(/\r$/,""); f=$2; sub(/^\*/,"",f); if (f==path) {print $1; exit}}' "$index")
      [ -n "$digest" ] || { warn "Больше нет в каталоге: $name"; continue; }
      [ "$(file_sha256 "$f")" != "$digest" ] || continue
      local prior
      prior=$(awk -v path="strategies/nfqws$v/$name" '{sub(/\r$/,""); f=$2; sub(/^\*/,"",f); if (f==path) {print $1; exit}}' "$REPO_SHA256SUMS_CACHE" 2>/dev/null || true)
      if [ -z "$prior" ] || [ "$(file_sha256 "$f")" != "$prior" ]; then
        warn "Локальный профиль сохранён: $name"; continue
      fi
      ( REPO_SHA256SUMS_CACHE="$index"; load_strategy "$v" "$name" "$MENU_TMPDIR/candidate" ) &&
        [ "$(file_sha256 "$f")" = "$digest" ] || rc=1
    done
  done
  [ "$rc" = 0 ] || return 1
  atomic_copy "$sums" "$BLOBS_SUMS_CACHE" 600 && atomic_copy "$index" "$REPO_SHA256SUMS_CACHE" 600
}

sync_flow_lists() {
  local name next="$MENU_TMPDIR/list.next" cache dst old new pair url rc=0
  mkdir -p "$CACHE_DIR/flowseal" || return 1
  for pair in list-google.txt:zapret-hosts-google.txt list-general.txt:zapret-hosts-user.txt list-exclude.txt:zapret-hosts-user-exclude.txt ipset-exclude.txt:zapret-ip-exclude.txt .service/ipset-service.txt:cust4.txt; do
    name=${pair%%:*}
    dst="/opt/zapret2/ipset/${pair#*:}"
    cache="$CACHE_DIR/flowseal/${name##*/}"
    case "$name" in
      .service/*) url="$FLOWSEAL_RAW/$name" ;;
      *)          url="$FLOWSEAL_RAW/lists/$name" ;;
    esac
    if ! download_file "$url" "$next" ||
       ! awk 'length>512 || /[^a-zA-Z0-9._:^*\/-]/ {exit 1} /[a-zA-Z0-9]/ {n++} END {if (!n) exit 1}' "$next"; then
      warn "Не прошёл проверку $name"; rc=1; continue
    fi
    old=$(file_sha256 "$cache" 2>/dev/null || true)
    new=$(file_sha256 "$next")
    [ -n "$new" ] || return 1
    [ "$new" != "$old" ] || continue
    if [ -n "$old" ] && [ -f "$dst" ] && [ "$(file_sha256 "$dst")" = "$old" ]; then
      backup_file "$dst" && atomic_copy "$next" "$dst" 644 || { rc=1; continue; }
      info "Обновлён $dst. Применится при следующем перезапуске."
    else
      info "$name сохранён только в кэше. Локальный список не изменён."
    fi
    atomic_copy "$next" "$cache" 600 || rc=1
  done
  return "$rc"
}

# Fetch only a matching OpenWrt release, never Entware packages or a whole system upgrade.
stage_z2_release() {
  local json="$MENU_TMPDIR/z2.json" arch ext tag file digest dir current have idx
  command -v jsonfilter >/dev/null 2>&1 || { warn "Для проверки релиза zapret2 нужен jsonfilter."; return 1; }
  case "$PKG_MGR" in apk) ext=apk ;; opkg) ext=ipk ;; *) return 1 ;; esac
  arch=$(_zapret2_owrt_arch)
  _safe_filename "$arch" >/dev/null || return 1
  download_file "https://api.github.com/repos/Dushnilin/zapret2-openwrt/releases/latest" "$json" || return 1
  tag=$(jsonfilter -i "$json" -e '@.tag_name')
  printf '%s\n' "$tag" | grep -Eq '^v[0-9]+(\.[0-9]+){2,3}$' || return 1
  current=$(pkg_version zapret2)
  current=${current%%-*}
  printf '%s\n' "zapret2: ${current:-?} → $tag ($arch, $ext)"
  [ -n "$current" ] || return 1
  if [ "$current" = "${tag#v}" ]; then rm -f "$CACHE_DIR/z2-next/version"; return 0; fi
  awk -v a="$current" -v b="${tag#v}" 'BEGIN {
    if (a !~ /^[0-9.]+$/) exit 1
    split(a,x,"[.]"); split(b,y,"[.]")
    for(i=1;i<=4;i++) if (x[i]+0!=y[i]+0) exit !(y[i]+0>x[i]+0)
    exit 1
  }' || { rm -f "$CACHE_DIR/z2-next/version"; return 0; }
  dir="$CACHE_DIR/z2-next"
  mkdir -p "$dir" || return 1
  : > "$MENU_TMPDIR/z2.next" || return 1
  rm -f "$dir/version"
  for file in "zapret2_$arch.$ext" "luci-app-zapret2.$ext"; do
    idx=$(jsonfilter -i "$json" -e '@.assets[*].name' | awk -v file="$file" '$0==file {print NR-1; exit}')
    case "$idx" in ''|*[!0-9]*) warn "Нет файла $file"; return 1 ;; esac
    digest=$(jsonfilter -i "$json" -e "@.assets[$idx].digest")
    digest=${digest#sha256:}
    printf '%s\n' "$digest" | grep -Eq '^[0-9a-f]{64}$' || { warn "Нет SHA256 для $file"; return 1; }
    have=$(file_sha256 "$dir/$file" 2>/dev/null || true)
    if [ "$have" != "$digest" ]; then
      download_file "https://github.com/Dushnilin/zapret2-openwrt/releases/download/$tag/$file" "$MENU_TMPDIR/package" &&
        [ "$(file_sha256 "$MENU_TMPDIR/package")" = "$digest" ] &&
        atomic_copy "$MENU_TMPDIR/package" "$dir/$file" 600 || return 1
    fi
    printf '%s  %s\n' "$digest" "$file" >> "$MENU_TMPDIR/z2.next" || return 1
  done
  atomic_copy "$MENU_TMPDIR/z2.next" "$dir/SHA256SUMS" 600 || return 1
  printf '%s\n' "$tag" > "$dir/version"
  info "Загружен $tag. Для установки используйте 99 → 5."
}

install_staged_z2() {
  local dir="$CACHE_DIR/z2-next" tag ext base ui
  pkg_is_installed zapret2 || { warn "Для первой установки используйте 2 → 1."; return 1; }
  [ -s "$dir/version" ] || { warn "Нет подготовленного обновления."; return 1; }
  [ ! -d /tmp/nfqws-upstream.lock ] || { warn "Дождитесь окончания синхронизации."; return 1; }
  tag=$(cat "$dir/version")
  case "$PKG_MGR" in apk) ext=apk ;; opkg) ext=ipk ;; *) return 1 ;; esac
  base="zapret2_$(_zapret2_owrt_arch).$ext"
  ui="luci-app-zapret2.$ext"
  [ -s "$dir/$base" ] && [ -s "$dir/$ui" ] &&
    grep -Fqx "$(file_sha256 "$dir/$base")  $base" "$dir/SHA256SUMS" &&
    grep -Fqx "$(file_sha256 "$dir/$ui")  $ui" "$dir/SHA256SUMS" || { error "Суммы или архитектура не совпадают."; return 1; }
  set -- "$dir/$base"
  if pkg_is_installed luci-app-zapret2; then set -- "$@" "$dir/$ui"; fi
  if [ "$PKG_MGR" = apk ]; then
    apk verify "$@" || { error "Для новой версии нужна доверенная подпись APK."; return 1; }
  fi
  confirm_no "Обновить zapret2 до $tag из релиза Dushnilin после бэкапа?" || return 0
  menu_backup_all && pkg_update || return 1
  if [ "$PKG_MGR" = apk ]; then
    apk add "$@" || return 1
  else
    opkg_wait && opkg install "$@" || return 1
  fi
  rm -f "$dir/version"
  rm -f "$CACHE_DIR/versions"
  update_note "zapret2 · установлен $tag"
  info "Проверьте конфигурацию после обновления $tag."
}
upgrade_openwrt_feeds() {
  local p names="" available="$MENU_TMPDIR/available"
  for p in nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web; do
    if [ ! -f "$MENU_DIR/skip-$p" ] && pkg_is_installed "$p"; then names="$names $p"; fi
  done
  [ -n "$names" ] || return 0
  pkg_update || return 1
  case "$PKG_MGR" in
    opkg) opkg_wait && opkg list-upgradable > "$available" || return 1 ;;
    apk) apk list --upgradable > "$available" || return 1 ;;
    *) return 1 ;;
  esac
  set --
  for p in $names; do
    if awk -v p="$p" '$1==p || (index($1,p "-")==1 && substr($1,length(p)+2,1) ~ /[0-9]/) {found=1} END {exit !found}' "$available"; then
      set -- "$@" "$p"
    fi
  done
  [ "$#" -gt 0 ] || return 0
  menu_backup_all || return 1
  case "$PKG_MGR" in
    opkg) opkg_wait && opkg upgrade "$@" || return 1 ;;
    apk) apk add --upgrade "$@" || return 1 ;;
  esac
  rm -f "$CACHE_DIR/versions"
  update_note "Пакеты · $*"
}
update_asset() {
  local dst="$1" cache="$2" url="$3" tmp="$MENU_TMPDIR/asset.next" old cur new
  [ -f "$dst" ] || return 0
  [ ! -L "$dst" ] || { warn "Ссылка пропущена: $dst"; return 0; }
  old=$(file_sha256 "$cache" 2>/dev/null || true)
  cur=$(file_sha256 "$dst") && [ -n "$cur" ] || return 1
  if [ -n "$old" ] && [ "$cur" != "$old" ]; then
    warn "Сохранён локальный файл: $dst"
    return 0
  fi
  if ! download_file "$url" "$tmp" || [ ! -s "$tmp" ] || grep -Eiq '<html|<!doctype html' "$tmp"; then
    warn "Не удалось получить $dst"; return 1
  fi
  new=$(file_sha256 "$tmp") && [ -n "$new" ] || return 1
  if [ -n "$old" ] && [ "$cur" != "$new" ]; then
    backup_file "$dst" && atomic_copy "$tmp" "$dst" 644 || return 1
    info "Обновлён $dst"
    update_note "Обновлён $dst" || true
  fi
  [ "$old" = "$new" ] || atomic_copy "$tmp" "$cache" 600
}

_sync_extra_assets() {
  local v bdir ldir f bname exp cur tmp="$MENU_TMPDIR/blob.next" lst cache old rc=0 group="${1:-all}"
  for v in 1 2; do
    bdir=$(nfqws_blobs_dir "$v")
    if [ "$group" != lists ] && [ "$group" != lua ] && [ -d "$bdir" ] && [ -s "$BLOBS_SUMS_CACHE" ]; then
      mkdir -p "$CACHE_DIR/blob-state" || return 1
      for f in "$bdir/"*.bin; do
        [ -f "$f" ] && [ ! -L "$f" ] || continue
        bname=${f##*/}
        exp=$(awk -v n="$bname" '{sub(/\r$/,""); f=$2; sub(/^\*/,"",f); if (f==n) {print $1; exit}}' "$BLOBS_SUMS_CACHE")
        [ -n "$exp" ] || continue
        cur=$(file_sha256 "$f") && [ -n "$cur" ] || { rc=1; continue; }
        cache="$CACHE_DIR/blob-state/$v-$bname"
        old=""
        if [ -s "$cache" ]; then old=$(head -1 "$cache"); fi
        if [ "$cur" != "$exp" ]; then
          if [ "$cur" != "$old" ]; then warn "Сохранён локальный blob: $bname"; continue; fi
          if ! download_file "$RAW_BASE/strategies/blobs/$bname" "$tmp" ||
             [ "$(file_sha256 "$tmp")" != "$exp" ] ||
             ! backup_file "$f" || ! atomic_copy "$tmp" "$f" 644; then
            warn "Не удалось обновить $bname"; rc=1; continue
          fi
          update_note "Обновлён blob nfqws$v · $bname" || true
        fi
        if [ "$old" != "$exp" ]; then
          printf '%s\n' "$exp" > "$tmp" && atomic_copy "$tmp" "$cache" 600 || rc=1
        fi
      done
    fi
    ldir=$(nfqws_lists_dir "$v")
    if [ "$group" != blobs ] && [ "$group" != lua ] && [ -d "$ldir" ]; then
      mkdir -p "$CACHE_DIR/nfqws-lists" || return 1
      for lst in ipset.list ipset_exclude.list google.list; do
        update_asset "$ldir/$lst" "$CACHE_DIR/nfqws-lists/nfqws$v-$lst" "$RAW_BASE/strategies/lists/$lst" || rc=1
      done
    fi
  done
  if [ "$group" != blobs ] && [ "$group" != lists ] && [ -d /opt/zapret2/lua ]; then
    mkdir -p "$CACHE_DIR/openwrt-lua" || return 1
    for lst in quic-upgrade.lua wssize-compensate.lua wssize-retry.lua tls-watchdog.lua yt-cdn-observe.lua; do
      update_asset "/opt/zapret2/lua/$lst" "$CACHE_DIR/openwrt-lua/$lst" "$OPENWRT_RAW_BASE/$lst" || rc=1
    done
  fi
  return "$rc"
}

sync_upstreams() (
  lock=/tmp/nfqws-upstream.lock rc=0
  mkdir "$lock" 2>/dev/null || { warn "Синхронизация уже запущена."; exit 1; }
  trap 'rmdir "$lock" 2>/dev/null || true' EXIT
  [ ! -d /tmp/nfqws-restore.lock ] || { error "Выполняется восстановление."; exit 1; }
  trap 'exit 1' INT TERM HUP
  [ "$(overlay_free_kb)" -ge 2048 ] || { error "Недостаточно места в overlay."; exit 1; }
  catalog_ok=1 group="" any=0
  if [ ! -f "$MENU_DIR/skip-catalog" ] || [ ! -f "$MENU_DIR/skip-blobs" ]; then
    any=1
    update_step "Каталог SHA-256" sync_catalog || { catalog_ok=0; rc=1; }
  fi
  if [ ! -f "$MENU_DIR/skip-flow" ] && [ -d /opt/zapret2/ipset ]; then
    any=1; update_step Flowseal sync_flow_lists || rc=1
  fi
  for group in blobs lists lua; do
    [ ! -f "$MENU_DIR/skip-$group" ] || continue
    if [ "$group" = blobs ] && [ "$catalog_ok" = 0 ]; then continue; fi
    any=1
    update_step "$group" _sync_extra_assets "$group" || rc=1
  done
  if [ ! -f "$MENU_DIR/skip-z2" ] && pkg_is_installed zapret2; then
    any=1; update_step "zapret2 + LuCI" stage_z2_release || rc=1
  fi
  if [ -f "$MENU_DIR/auto-feeds" ]; then
    any=1; update_step "NFQWS · $PKG_MGR" upgrade_openwrt_feeds || rc=1
  fi
  if [ "$any" = 0 ]; then warn "Нет включённых источников."; exit 1; fi
  if [ "$rc" = 0 ]; then
    date > "$MENU_TMPDIR/last-sync" && atomic_copy "$MENU_TMPDIR/last-sync" "$CACHE_DIR/last-sync" 600 || rc=1
  fi
  if [ "$rc" = 0 ]; then info "Синхронизация завершена."; fi
  exit "$rc"
)

sync_schedule() {
  local cron=/etc/crontabs/root out="$MENU_TMPDIR/root.cron" marker="# nfqws-menu-upstream" self
  self=$(_resolve_self_path)
  case "$self" in /etc/*|/root/*|/usr/*) ;; *) error "Установите меню в постоянную память."; return 1 ;; esac
  case "$self" in *[!A-Za-z0-9_./-]*) return 1 ;; esac
  [ -x /etc/init.d/cron ] || { error "Нет службы cron."; return 1; }
  mkdir -p /etc/crontabs || return 1
  if [ -f "$cron" ]; then
    atomic_copy "$cron" "$MENU_DIR/cron-before-sync.bak" 600 || return 1
    awk '!/ # nfqws-menu-upstream$/' "$cron" > "$out" || return 1
  else
    : > "$out"
  fi
  if ! grep -q ' # nfqws-menu-upstream$' "$cron" 2>/dev/null; then
    confirm_no "Ежедневно в 04:17 обновлять каталог, кэш и неизменённые списки Flowseal (пакеты по настройке 6)?" || return 0
    echo "17 4 * * * /bin/sh $self sync 2>&1 | logger -t nfqws-sync $marker" >> "$out"
    /etc/init.d/cron enable || return 1
  fi
  atomic_copy "$out" "$cron" 600 && /etc/init.d/cron restart
}
menu_update_self() {
  local url_file="${MENU_DIR}/self_update_url" self_path tmp_self
  [ -f "$url_file" ] && SELF_UPDATE_URL=$(tr -d ' \t\r\n' < "$url_file" 2>/dev/null)
  while :; do
    echo
    screen_clear
    update_panel
    echo "  1) Очистить кэш"
    echo "  2) Обновить меню"
    echo "  3) Синхронизировать выбранные источники"
    if grep -q ' # nfqws-menu-upstream$' /etc/crontabs/root 2>/dev/null; then
      echo "  4) Ежедневно в 04:17 · ON"
    else
      echo "  4) Ежедневно в 04:17 · OFF"
    fi
    echo "  5) Установить скачанный zapret2 / LuCI"
    if [ -f "$MENU_DIR/auto-feeds" ]; then echo "  6) Автоустановка пакетов NFQWS · ON"; else echo "  6) Автоустановка пакетов NFQWS · OFF"; fi
    echo "  7) Проверить версии без установки"
    echo "  8) Настроить источники"
    echo "  9) Журнал обновлений"
    echo " 10) Файлы и эталоны · IPSet, Lua, blobs"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      7) update_scan; pause ;;
      8) update_options ;;
      9) if [ -s "$CACHE_DIR/updates.log" ]; then cat "$CACHE_DIR/updates.log"; else info "Журнал пока пуст."; fi; pause ;;
      10) inventory_menu ;;
      6)
        if [ -f "$MENU_DIR/auto-feeds" ]; then
          rm -f "$MENU_DIR/auto-feeds"
        elif confirm_no "Обновлять установленные NFQWS и Web через $PKG_MGR при синхронизации? Возможен перезапуск служб. Откат пакетов вручную."; then
          touch "$MENU_DIR/auto-feeds" || error "Настройка не сохранена."
        fi
        ;;
      3) sync_upstreams || warn "Не все источники обновлены."; pause ;;
      5) install_staged_z2 || error "Обновление zapret2 не выполнено."; pause ;;
      4) sync_schedule || error "Ошибка настройки cron."; pause ;;
      1)
        rm -f "$REPO_SHA256SUMS_CACHE" "$BLOBS_SUMS_CACHE" 2>/dev/null || true
        if [ -d "$STRAT_CACHE_DIR" ] && confirm_yes "Очистить также оффлайн-кэш стратегий (${STRAT_CACHE_DIR})?"; then
          rm -rf "${STRAT_CACHE_DIR:?}/"* 2>/dev/null || true
          info "Кэш SHA256SUMS и стратегий очищен."
        else
          info "Кэш SHA256SUMS очищен."
        fi
        pause
        ;;
      2)
        if [ -z "$SELF_UPDATE_URL" ]; then
          read_menu "Введите raw-URL скрипта nfqws-menu.sh: " || return 0
          [ -z "$CHOICE" ] && continue
          SELF_UPDATE_URL="$CHOICE"
          printf '%s\n' "$SELF_UPDATE_URL" > "$url_file"
        fi
        self_path=$(_resolve_self_path)
        if [ -z "$self_path" ] || [ ! -f "$self_path" ]; then
          error "Не удалось определить путь к текущему скрипту."
          pause
          continue
        fi
        tmp_self="${MENU_TMPDIR}/nfqws-menu.new.sh"
        local upd_url="$SELF_UPDATE_URL"
        case "$upd_url" in
          *\?*) upd_url="${upd_url}&t=$(date +%s)" ;;
          *)    upd_url="${upd_url}?t=$(date +%s)" ;;
        esac
        info "Скачивание ${SELF_UPDATE_URL}..."
        if ! download_file "$upd_url" "$tmp_self"; then
          error "Не удалось скачать обновление."
          pause
          continue
        fi
        if [ "$SELF_UPDATE_URL" = "$OPENWRT_RAW_BASE/nfqws-menu.sh" ]; then
          local sums="$MENU_TMPDIR/menu.sums" expected
          download_file "${OPENWRT_RAW_BASE}/SHA256SUMS?t=$(date +%s)" "$sums" || { error "Нет манифеста обновления."; pause; continue; }
          expected=$(awk '{sub(/\r$/,""); f=$2; sub(/^\*/,"",f); if (f=="nfqws-menu.sh") {print $1; exit}}' "$sums")
          [ -n "$expected" ] && [ "$(file_sha256 "$tmp_self")" = "$expected" ] || { error "SHA256 не совпадает."; pause; continue; }
        else
          confirm_no "Пользовательский URL без проверки SHA256. Продолжить?" || continue
        fi
        if ! normalize_menu_script "$tmp_self"; then
          error "Ошибка синтаксиса или версии скрипта."; pause; continue
        fi
        if ! backup_file "$self_path" || ! atomic_copy "$tmp_self" "$self_path" 755; then
          error "Не удалось записать обновление в ${self_path} (проверьте свободное место)."
          pause
          continue
        fi

        rm -f "$CACHE_DIR/versions"
        update_note "Меню · обновлено с $SCRIPT_VERSION"
        info "Скрипт обновлён."
        if [ "${CLI_MODE:-0}" -eq 1 ]; then
          _cleanup_tmpdir
          return 0
        fi
        info "Перезапуск..."
        _cleanup_tmpdir
        exec sh "$self_path"
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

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
