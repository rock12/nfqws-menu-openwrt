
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
