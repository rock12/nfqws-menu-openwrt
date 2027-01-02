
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
