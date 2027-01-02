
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
