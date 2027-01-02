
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
