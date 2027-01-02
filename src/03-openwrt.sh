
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
