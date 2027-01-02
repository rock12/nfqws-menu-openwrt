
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
      if ! command -v curl >/dev/null 2>&1; then
        error "Требуется curl."
        pause
        continue
      fi
      info "Поиск IPv4-адресов для i.ytimg.com (nslookup + DoH)..."
      local ips_raw="${MENU_TMPDIR}/ytimg_ips.txt" best_ip="" best_t="999999" yip yres ycode yt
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
              if ($i ~ /^([0-9]{1,3}\.){3}[0-9]{1,3}$/) print $i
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
        pause
        continue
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
        pause
        continue
      fi
      info "Лучший живой IP: ${best_ip} (${best_t}s)"
      if confirm_yes "Закрепить ${best_ip} для i.ytimg.com (и i1..i9) в /etc/hosts?"; then
        backup_file /etc/hosts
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
      pause
      continue
    fi

    if [ "$want_insta" -eq 1 ]; then
      if ! command -v curl >/dev/null 2>&1; then
        error "Требуется curl."
        pause
        continue
      fi
      info "Поиск IPv4-адресов для Instagram (nslookup + DoH + известные пулы)..."
      local ig_raw="${MENU_TMPDIR}/insta_ips.txt" ig_best="" ig_best_t="999999" ig_cdn="" ig_cdn_t="999999" yip yres ycode yt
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
              if ($i ~ /^([0-9]{1,3}\.){3}[0-9]{1,3}$/) print $i
            }
          }
        '
        for c in instagram.com static.cdninstagram.com; do
          curl -4 -fsS --connect-timeout 3 --max-time 6 "https://dns.google/resolve?name=${c}&type=A" 2>/dev/null | \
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
        pause
        continue
      fi
      ig_cdn=""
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
      [ -n "$ig_cdn" ] || { warn "CDN не ответил. hosts оставлен без изменений."; continue; }
      info "Лучший IP: instagram.com=${ig_best} (${ig_best_t}s), CDN=${ig_cdn}"
      if confirm_yes "Закрепить ${ig_best} / ${ig_cdn} для Instagram и CDN в /etc/hosts?"; then
        backup_file /etc/hosts || continue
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
