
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
