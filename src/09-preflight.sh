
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
