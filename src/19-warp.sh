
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
