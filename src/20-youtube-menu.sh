
menu_youtube_ggc_fix() {
  local quic_nft="/etc/nftables.d/90-nfqws-block-quic.nft"
  local ggc_conf="/etc/dnsmasq.d/nfqws-yt-ggc.conf"
  while :; do
    local quic_st="${DIM}выключен${NC}" ggc_cnt=0 doh_st="${DIM}не установлен${NC}" yt_prof="${DIM}выключен${NC}"
    [ -f "$quic_nft" ] && quic_st="${GREEN}включён (UDP/443 → reject)${NC}"
    [ -f "$ggc_conf" ] && { ggc_cnt=$(grep -c '^address=/' "$ggc_conf" 2>/dev/null) || ggc_cnt=0; }
    if pkg_is_installed "https-dns-proxy" || [ -x /etc/init.d/https-dns-proxy ]; then
      pidof https-dns-proxy >/dev/null 2>&1 && doh_st="${GREEN}активен ($(doh_proxy_status))${NC}" || doh_st="${YELLOW}остановлен${NC}"
    fi
    if grep -q '# YT-Fix: circular_lite' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ "$(cat "${MENU_DIR}/z2_yt_mode" 2>/dev/null)" = "circular_lite" ]; then
      yt_prof="${GREEN}Circular Lite (seqovl + autottl + Google blob)${NC}"
    elif grep -q '# YT-Fix: circular' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ "$(cat "${MENU_DIR}/z2_yt_mode" 2>/dev/null)" = "circular" ]; then
      yt_prof="${GREEN}Circular (hostfakesplit x6)${NC}"
    elif grep -q '# YT-Fix: nofake' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ "$(cat "${MENU_DIR}/z2_yt_mode" 2>/dev/null)" = "nofake" ]; then
      yt_prof="${GREEN}Без fake (multidisorder + drop QUIC)${NC}"
    elif grep -q '# YT-Fix: googlevideo_ws' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ "$(cat "${MENU_DIR}/z2_yt_mode" 2>/dev/null)" = "googlevideo_ws" ]; then
      yt_prof="${GREEN}GooglevideoWS (wssize-compensate + wssize-retry)${NC}"
    elif grep -q '# YT-Fix: zero64' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ "$(cat "${MENU_DIR}/z2_yt_mode" 2>/dev/null)" = "zero64" ]; then
      yt_prof="${GREEN}Zero64 (64B фейк + badsum + multidisorder)${NC}"
    elif grep -q '# YT-Fix: wssize' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ "$(cat "${MENU_DIR}/z2_yt_mode" 2>/dev/null)" = "wssize" ]; then
      yt_prof="${GREEN}WSSize (wsize=1:scale=6 + multidisorder)${NC}"
    fi
    local lan6_st="${DIM}неизвестно${NC}" lan6_ra="" lan6_d6=""
    if command -v uci >/dev/null 2>&1; then
      lan6_ra=$(uci -q get dhcp.lan.ra 2>/dev/null || true)
      lan6_d6=$(uci -q get dhcp.lan.dhcpv6 2>/dev/null || true)
      if [ "$lan6_ra" = "disabled" ] && [ "$lan6_d6" = "disabled" ]; then
        lan6_st="${GREEN}отключён в LAN (фикс для Smart TV)${NC}"
      else
        lan6_st="${YELLOW}включён (${lan6_ra:-default}/${lan6_d6:-default})${NC}"
      fi
    fi

    local obs_st="${DIM}выключен${NC}" obs_cnt=0
    if grep -q '# BEGIN nfqws-menu YT-Observe' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ -f "${MENU_DIR}/z2_yt_observe" ]; then
      [ -f /etc/nfqws2/lists/youtube-cdn-ip.list ] && obs_cnt=$(wc -l < /etc/nfqws2/lists/youtube-cdn-ip.list 2>/dev/null | tr -d ' ')
      [ -f /opt/zapret2/ipset/youtube-cdn-ip.list ] && obs_cnt=$(wc -l < /opt/zapret2/ipset/youtube-cdn-ip.list 2>/dev/null | tr -d ' ')
      obs_st="${GREEN}включён (поймано IP: ${obs_cnt})${NC}"
    fi

    local wd_st="${DIM}выключен${NC}" wd_cur_ms
    if grep -q '# BEGIN nfqws-menu YT-Watchdog' /etc/nfqws2/nfqws2.conf 2>/dev/null || [ -f "${MENU_DIR}/z2_yt_watchdog" ]; then
      wd_cur_ms=$(cat "${MENU_DIR}/z2_yt_watchdog_ms" 2>/dev/null || echo 750)
      case "$wd_cur_ms" in ''|*[!0-9]*) wd_cur_ms=750 ;; esac
      wd_st="${GREEN}включён (RST через ${wd_cur_ms}мс при зависании)${NC}"
    fi

    local warp_ggc_st="${DIM}выключен${NC}" warp_rc=0
    warp_rc=$(_warp_ggc_routes_count)
    if [ "$warp_rc" -gt 0 ] || _warp_watchdog_enabled; then
      warp_ggc_st="${GREEN}маршруты: ${warp_rc} подсетей$(_warp_watchdog_enabled && echo ', Watchdog: ВКЛ' || echo ', Watchdog: ВЫКЛ')${NC}"
    fi

    echo
    printf '%s\n' "${BOLD}── Fix YouTube (зависание GGC-кэшей / QUIC) ──${NC}"
    printf "  Блокировка QUIC (UDP/443):       %s\n" "$quic_st"
    printf "  Отсечено мёртвых GGC (NXDOMAIN): %s\n" "${CYAN}${ggc_cnt} шт.${NC}"
    printf "  Профиль YouTube:                 %s\n" "$yt_prof"
    printf "  Автонаблюдатель CDN (Lua):       %s\n" "$obs_st"
    printf "  Fail-fast GGC (tls-watchdog):    %s\n" "$wd_st"
    printf "  Зарубежные GGC через WARP:       %s\n" "$warp_ggc_st"
    printf "  IPv6 в LAN (RA/DHCPv6):          %s\n" "$lan6_st"
    printf "  DoH (https-dns-proxy):           %s\n\n" "$doh_st"
    cat <<'END_YT'
  1) Блокировка QUIC (UDP/443)
  2) Проверить GGC и отсечь мёртвые
  3) Заблокировать GGC-домен
  4) Проверить списки YouTube
  5) Сбросить NXDOMAIN
  6) Circular
  7) Лёгкий режим + блок QUIC
  8) WSSize
  9) Circular Lite + Google blob
 10) Вернуть исходный профиль
 11) IPv6 в LAN
 12) Наблюдатель CDN
 13) Таймер GGC (tls-watchdog)
 14) Блокировка GGC IP (nftables)
 15) GooglevideoWS
 16) Zero64
 17) GGC через WARP
 18) Подобрать IP превью (i.ytimg.com → hosts)
 19) Подобрать IP Instagram (→ hosts)
END_YT
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        if [ -f "$quic_nft" ]; then
          rm -f "$quic_nft"
          fw4 restart >/dev/null 2>&1 || /etc/init.d/firewall restart >/dev/null 2>&1 || true
          info "Блокировка QUIC (UDP/443) отключена."
        else
          if [ ! -d /etc/nftables.d ] || ! command -v fw4 >/dev/null 2>&1; then
            error "Требуется firewall4 (OpenWrt 22.03+)."
            pause
            continue
          fi
          cat > "$quic_nft" <<'EOF'
chain forward_nfqws_block_quic {
	type filter hook forward priority filter - 5; policy accept;
	udp dport 443 counter reject
}
EOF
          if fw4 check >/dev/null 2>&1; then
            fw4 restart >/dev/null 2>&1 || /etc/init.d/firewall restart >/dev/null 2>&1 || true
            info "Блокировка QUIC (UDP/443 → reject) включена — браузеры сразу пойдут по TCP/443."
          else
            rm -f "$quic_nft"
            error "Ошибка проверки правила fw4 check — файл удалён."
          fi
        fi
        pause
        ;;
      2)
        command -v curl >/dev/null 2>&1 || { error "Требуется curl."; pause; continue; }
        _yt_ensure_dnsmasq_confdir
        local ggc_list="rr4---sn-4g5e6nze.googlevideo.com rr4---sn-5go7yner.googlevideo.com rr4---sn-q4flrnsl.googlevideo.com rr5---sn-n8v7knez.googlevideo.com rr2---sn-q4fl6ndl.googlevideo.com rr1---sn-q4fl6n6y.googlevideo.com rr1---sn-aj5go5-53.googlevideo.com rr1---sn-4axm-n8vs.googlevideo.com rr14---sn-n8v7kn7r.googlevideo.com rr16---sn-axq7sn76.googlevideo.com rr4---sn-jvhnu5g-c35d.googlevideo.com rr1---sn-8ph2xajvh-5xge.googlevideo.com rr1---sn-xguxaxjvh-gufl.googlevideo.com rr1---sn-gvnuxaxjvh-jx3z.googlevideo.com rr1---sn-gvnuxaxjvh-jx3l.googlevideo.com rr1---sn-gvnuxaxjvh-o8ge.googlevideo.com rr5---sn-gvnuxaxjvh-n8vk.googlevideo.com rr10---sn-gvnuxaxjvh-304z.googlevideo.com rr12---sn-gvnuxaxjvh-bvwz.googlevideo.com rr3---sn-ug5onuxaxjvh-n8v6.googlevideo.com rr1---sn-ug5onuxaxjvh-p5ge.googlevideo.com rr1---sn-ug5onuxaxjvh-p3ul.googlevideo.com rr1---sn-u5uuxaxjvhg0-ocje.googlevideo.com"
        local h added=0 dead_n=0 ok_n=0
        info "Проверка GGC-кэшей (16–20 КБ / таймаут)..."
        for h in $ggc_list; do
          if curl -sL --connect-timeout 3 --max-time 5 --speed-time 3 --speed-limit 1 \
             --range 0-65535 -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.0" \
             -o /dev/null "https://${h}/" >/dev/null 2>&1; then
            ok_n=$((ok_n + 1))
            printf '  %s[ OK ]%s %s\n' "$GREEN" "$NC" "$h"
          else
            dead_n=$((dead_n + 1))
            printf '  %s[DEAD]%s %s\n' "$RED" "$NC" "$h"
            if ! grep -qxF "address=/${h}/" "$ggc_conf" 2>/dev/null; then
              _ensure_trailing_newline "$ggc_conf"
              printf 'address=/%s/\n' "$h" >> "$ggc_conf"
              added=$((added + 1))
            fi
          fi
        done
        info "Живых GGC: ${ok_n}, мёртвых/висящих: ${dead_n}, добавлено в NXDOMAIN: ${added}"
        if [ "$added" -gt 0 ]; then
          /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
          info "dnsmasq перезагружен — плеер YouTube будет переключаться с мёртвых кэшей."
        fi
        pause
        ;;
      3)
        read_menu "Введите зависший GGC-домен (например rr3---sn-xxx.googlevideo.com): " || continue
        local host
        host=$(printf '%s' "$CHOICE" | tr -d ' \t\r\n' | sed -E 's#^https?://##; s#/.*##; s#:.*##')
        [ -z "$host" ] && continue
        case "$host" in
          *.googlevideo.com) ;;
          *) warn "Домен не заканчивается на .googlevideo.com: $host"; confirm_no "Всё равно заблокировать в dnsmasq (NXDOMAIN)?" || continue ;;
        esac
        _yt_ensure_dnsmasq_confdir
        if ! grep -qxF "address=/${host}/" "$ggc_conf" 2>/dev/null; then
          _ensure_trailing_newline "$ggc_conf"
          printf 'address=/%s/\n' "$host" >> "$ggc_conf"
          /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
          info "Добавлен NXDOMAIN для ${host}, dnsmasq перезагружен."
        else
          info "${host} уже в списке NXDOMAIN."
        fi
        pause
        ;;
      4)
        local f_ok=0 lf ex
        for lf in /opt/zapret2/ipset/zapret-hosts-google.txt /opt/zapret2/ipset/zapret-hosts-user.txt /etc/nfqws2/lists/google.list /etc/nfqws2/lists/user.list; do
          [ -f "$lf" ] || continue
          if grep -qi 'googlevideo\.com' "$lf" 2>/dev/null; then
            info "OK: googlevideo.com найден в ${lf}"
            f_ok=1
          fi
        done
        for ex in /opt/zapret2/ipset/zapret-hosts-user-exclude.txt /etc/nfqws2/lists/exclude.list; do
          [ -f "$ex" ] || continue
          if grep -qi 'googlevideo\.com' "$ex" 2>/dev/null; then
            warn "ВНИМАНИЕ: googlevideo.com найден в файле исключений ${ex}!"
          fi
        done
        if [ "$f_ok" -eq 0 ]; then
          warn "googlevideo.com не найден в активных списках. Добавляю в доступный user-список..."
          if [ -d /opt/zapret2/ipset ]; then
            _ensure_trailing_newline /opt/zapret2/ipset/zapret-hosts-google.txt
            printf 'googlevideo.com\ngvt1.com\nyoutube.com\nyoutu.be\nytimg.com\nggpht.com\n' >> /opt/zapret2/ipset/zapret-hosts-google.txt
            [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
            info "Добавлено в /opt/zapret2/ipset/zapret-hosts-google.txt"
          elif [ -d /etc/nfqws2/lists ]; then
            _ensure_trailing_newline /etc/nfqws2/lists/user.list
            printf 'googlevideo.com\ngvt1.com\nyoutube.com\nyoutu.be\nytimg.com\nggpht.com\n' >> /etc/nfqws2/lists/user.list
            [ -x /etc/init.d/nfqws2-keenetic ] && /etc/init.d/nfqws2-keenetic restart >/dev/null 2>&1 || true
            info "Добавлено в /etc/nfqws2/lists/user.list"
          fi
        fi
        pause
        ;;
      5)
        if [ -f "$ggc_conf" ]; then
          rm -f "$ggc_conf"
          /etc/init.d/dnsmasq reload 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
          info "Список заблокированных GGC-кэшей очищен, dnsmasq перезагружен."
        else
          info "Список заблокированных GGC-кэшей уже пуст."
        fi
        pause
        ;;
      6)
        if _yt_apply_custom_profile "circular"; then
          info "Профиль YouTube Circular (hostfakesplit x6 с авторотацией) применён!"
        fi
        pause
        ;;
      7)
        if _yt_apply_custom_profile "nofake"; then
          info "Профиль YouTube без fake (multidisorder + drop QUIC) применён!"
        fi
        pause
        ;;
      8)
        if _yt_apply_custom_profile "wssize"; then
          info "Профиль YouTube WSSize (wsize=1:scale=6 + multidisorder) применён!"
        fi
        pause
        ;;
      9)
        if _yt_apply_custom_profile "circular_lite"; then
          info "Профиль YouTube Circular Lite (seqovl + autottl + Google blob) применён!"
        fi
        pause
        ;;
      10)
        _yt_apply_custom_profile "off" && info "Кастомный профиль YouTube отключён."
        pause
        ;;
      11)
        if ! command -v uci >/dev/null 2>&1; then
          error "Требуется UCI."
          pause
          continue
        fi
        local bak6="${MENU_DIR}/lan_ipv6.bak" cur_ra cur_d6 cur_ndp
        cur_ra=$(uci -q get dhcp.lan.ra 2>/dev/null || true)
        cur_d6=$(uci -q get dhcp.lan.dhcpv6 2>/dev/null || true)
        cur_ndp=$(uci -q get dhcp.lan.ndp 2>/dev/null || true)
        backup_file /etc/config/dhcp
        if [ "$cur_ra" = "disabled" ] && [ "$cur_d6" = "disabled" ]; then
          if [ -f "$bak6" ]; then
            local o_ra="" o_d6="" o_ndp=""
            . "$bak6" 2>/dev/null || true
            [ -n "$o_ra" ] && uci_set_val "dhcp.lan.ra" "$o_ra" || uci -q delete dhcp.lan.ra 2>/dev/null || true
            [ -n "$o_d6" ] && uci_set_val "dhcp.lan.dhcpv6" "$o_d6" || uci -q delete dhcp.lan.dhcpv6 2>/dev/null || true
            [ -n "$o_ndp" ] && uci_set_val "dhcp.lan.ndp" "$o_ndp" || uci -q delete dhcp.lan.ndp 2>/dev/null || true
            rm -f "$bak6"
          else
            uci_set_val "dhcp.lan.ra" "server"
            uci_set_val "dhcp.lan.dhcpv6" "server"
            uci -q delete dhcp.lan.ndp 2>/dev/null || true
          fi
          uci commit dhcp 2>/dev/null || true
          [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
          info "Раздача IPv6 в LAN (RA/DHCPv6) включена обратно."
        else
          mkdir -p "$MENU_DIR"
          printf 'o_ra=%s\no_d6=%s\no_ndp=%s\n' \
            "$(printf '%s' "$cur_ra" | tr -cd 'a-zA-Z0-9_-')" \
            "$(printf '%s' "$cur_d6" | tr -cd 'a-zA-Z0-9_-')" \
            "$(printf '%s' "$cur_ndp" | tr -cd 'a-zA-Z0-9_-')" > "$bak6"
          uci_set_val "dhcp.lan.ra" "disabled"
          uci_set_val "dhcp.lan.dhcpv6" "disabled"
          uci_set_val "dhcp.lan.ndp" "disabled"
          uci commit dhcp 2>/dev/null || true
          [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
          info "Раздача IPv6 в LAN (RA / DHCPv6 / NDP-Proxy) отключена — переподключите ТВ к сети."
        fi
        pause
        ;;
      12)
        _yt_toggle_cdn_observer
        pause
        ;;
      13)
        _yt_toggle_tls_watchdog
        pause
        ;;
      14)
        _yt_menu_ggc_nft_block
        ;;
      15)
        if _yt_apply_custom_profile "googlevideo_ws"; then
          info "Профиль GooglevideoWS (wssize-compensate + wssize-retry) применён!"
        fi
        pause
        ;;
      16)
        if _yt_apply_custom_profile "zero64"; then
          info "Профиль YouTube Zero64 (64B нулевой фейк + badsum + multidisorder) применён!"
        fi
        pause
        ;;
      17)
        menu_warp_ggc_routing
        ;;
      18)
        hosts_pick_ytimg || true
        pause
        ;;
      19)
        hosts_pick_insta || true
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}
