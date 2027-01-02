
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
