
zapret2_apply_balanced_preset() {
  if ! zapret2_is_installed || ! command -v uci >/dev/null 2>&1; then
    error "Сначала установите zapret2 (пункт 1)."
    return 1
  fi
  mkdir -p /opt/zapret2/ipset /opt/zapret2/files/fake
  local lf
  for lf in zapret-hosts-google.txt zapret-hosts-user.txt zapret-hosts-user-exclude.txt zapret-hosts-discord.txt zapret-ip-exclude.txt; do
    [ -f "/opt/zapret2/ipset/${lf}" ] || : > "/opt/zapret2/ipset/${lf}"
  done
  if [ ! -s /opt/zapret2/ipset/zapret-hosts-google.txt ]; then
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/lists/list-google.txt" /opt/zapret2/ipset/zapret-hosts-google.txt 2>/dev/null || true
    [ -s /opt/zapret2/ipset/zapret-hosts-google.txt ] || printf 'googlevideo.com\ngvt1.com\nyoutube.com\nyoutu.be\nytimg.com\nggpht.com\nyoutubei.googleapis.com\nyt3.googleusercontent.com\n' > /opt/zapret2/ipset/zapret-hosts-google.txt
  fi
  if [ ! -s /opt/zapret2/ipset/zapret-hosts-user.txt ]; then
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/lists/list-general.txt" /opt/zapret2/ipset/zapret-hosts-user.txt 2>/dev/null || true
  fi
  if [ ! -s /opt/zapret2/ipset/zapret-hosts-user-exclude.txt ]; then
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/lists/list-exclude.txt" /opt/zapret2/ipset/zapret-hosts-user-exclude.txt 2>/dev/null || true
  fi
  if [ ! -s /opt/zapret2/ipset/zapret-hosts-discord.txt ]; then
    printf 'discord.com\ndiscordapp.com\ndiscord.gg\ndiscord.media\ndiscordapp.net\n' > /opt/zapret2/ipset/zapret-hosts-discord.txt
  fi
  [ -s /opt/zapret2/files/fake/tls_clienthello_custom.bin ] || \
    download_file "${OPENWRT_RAW_BASE}/tls_clienthello_custom.bin" /opt/zapret2/files/fake/tls_clienthello_custom.bin 2>/dev/null || true
  [ -s /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin ] || \
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/tls_clienthello_www_google_com.bin" /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin 2>/dev/null || true
  [ -s /opt/zapret2/files/fake/tls_clienthello_max_ru.bin ] || \
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/tls_clienthello_max_ru.bin" /opt/zapret2/files/fake/tls_clienthello_max_ru.bin 2>/dev/null || true
  [ -s /opt/zapret2/files/fake/quic_initial_www_google_com.bin ] || \
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/quic_initial_www_google_com.bin" /opt/zapret2/files/fake/quic_initial_www_google_com.bin 2>/dev/null || true
  [ -s /opt/zapret2/files/fake/stun.bin ] || \
    download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/stun.bin" /opt/zapret2/files/fake/stun.bin 2>/dev/null || true
  mkdir -p /opt/zapret2/lua /opt/zapret2/ipset /tmp/nfqws2-yt-observe
  [ -s /opt/zapret2/lua/tls-watchdog.lua ] || { download_file "${OPENWRT_RAW_BASE}/tls-watchdog.lua" /opt/zapret2/lua/tls-watchdog.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/tls-watchdog.lua || true; }
  [ -s /opt/zapret2/lua/yt-cdn-observe.lua ] || { download_file "${OPENWRT_RAW_BASE}/yt-cdn-observe.lua" /opt/zapret2/lua/yt-cdn-observe.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/yt-cdn-observe.lua || true; }
  [ -f /opt/zapret2/ipset/youtube-cdn-ip.list ] || : > /opt/zapret2/ipset/youtube-cdn-ip.list
  chown daemon /opt/zapret2/ipset/youtube-cdn-ip.list /tmp/nfqws2-yt-observe 2>/dev/null || chmod 0666 /opt/zapret2/ipset/youtube-cdn-ip.list 2>/dev/null || true
  chmod 0777 /tmp/nfqws2-yt-observe 2>/dev/null || true

  local b_tls="fake_default_tls" b_disc_tls="fake_default_tls" b_quic="fake_default_quic" b_max="" seq_max="" seq_tls="" b_stun="fake_default_udp" b_disc="fake_default_udp" blobs=""
  local wd_ms obs_hook=""
  wd_ms=$(cat "${MENU_DIR}/z2_yt_watchdog_ms" 2>/dev/null || echo 750)
  case "$wd_ms" in ''|*[!0-9]*) wd_ms=750 ;; esac
  if [ -s /opt/zapret2/lua/yt-cdn-observe.lua ]; then
    blobs="${blobs}--writable=/tmp/nfqws2-yt-observe
--lua-init=yt_cdn_observe_mode='log_add'
--lua-init=yt_cdn_list_path='/opt/zapret2/ipset/youtube-cdn-ip.list'
--lua-init=@/opt/zapret2/lua/yt-cdn-observe.lua
"
    obs_hook="--payload=all --in-range=a --lua-desync=yt_cdn_observe "
  fi
  if [ -s /opt/zapret2/lua/tls-watchdog.lua ]; then
    blobs="${blobs}--lua-init=@/opt/zapret2/lua/tls-watchdog.lua
"
  fi
  if [ -s /opt/zapret2/files/fake/tls_clienthello_custom.bin ]; then
    b_tls="yt_google"
    blobs="${blobs}--blob=yt_google:@/opt/zapret2/files/fake/tls_clienthello_custom.bin
"
  elif [ -s /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin ]; then
    b_tls="yt_google"
    blobs="${blobs}--blob=yt_google:@/opt/zapret2/files/fake/tls_clienthello_www_google_com.bin
"
  fi
  if [ -s /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin ]; then
    b_disc_tls="tls_google"
    seq_tls="seqovl=681:seqovl_pattern=tls_google"
    blobs="${blobs}--blob=tls_google:@/opt/zapret2/files/fake/tls_clienthello_www_google_com.bin
"
  else
    seq_tls="seqovl=1"
  fi
  if [ -s /opt/zapret2/files/fake/quic_initial_www_google_com.bin ]; then
    b_quic="quic_google"
    blobs="${blobs}--blob=quic_google:@/opt/zapret2/files/fake/quic_initial_www_google_com.bin
"
  fi
  if [ -s /opt/zapret2/files/fake/tls_clienthello_max_ru.bin ]; then
    b_max="tls_max"
    seq_max="seqovl=664:seqovl_pattern=tls_max"
    blobs="${blobs}--blob=tls_max:@/opt/zapret2/files/fake/tls_clienthello_max_ru.bin
"
  else
    b_max="$b_tls"
    seq_max="seqovl=1"
  fi
  if [ -s /opt/zapret2/files/fake/stun.bin ]; then
    b_stun="stun_fake"
    b_disc="discord_udp"
    blobs="${blobs}--blob=stun_fake:@/opt/zapret2/files/fake/stun.bin
--blob=discord_udp:@/opt/zapret2/files/fake/stun.bin
"
  fi

  local opt wd_hook="" stun_fake_line=""
  [ "$b_stun" != "fake_default_udp" ] && stun_fake_line="--lua-desync=fake:blob=${b_stun}:repeats=8:tcp_ts=-600000:tcp_ts_up "
  [ -s /opt/zapret2/lua/tls-watchdog.lua ] && wd_hook="--payload=all --in-range=-s5556 --out-range=-s16384 --lua-desync=tls_watchdog:timeout=${wd_ms} --in-range=x --out-range=a "
  opt="${blobs}--filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt ${obs_hook}${wd_hook}--payload=tls_client_hello --lua-desync=fake:blob=${b_tls}:tls_mod=rnd,dupsid,sni=www.google.com:badsum:repeats=2 --lua-desync=multidisorder:pos=midsld
--new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello ${stun_fake_line}--lua-desync=fake:blob=${b_max}:repeats=8:tcp_ts=-600000:tcp_ts_up --lua-desync=multisplit:pos=1:${seq_max}
--new --filter-udp=443 --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --lua-desync=drop
--new --filter-tcp=80,443 --filter-l7=http,tls <HOSTLIST> --payload=tls_client_hello ${stun_fake_line}--lua-desync=fake:blob=${b_max}:repeats=8:tcp_ts=-600000:tcp_ts_up --lua-desync=multisplit:pos=1:${seq_max} --payload=http_req --lua-desync=fake:blob=${b_max}:repeats=8:tcp_ts=-600000:tcp_ts_up --lua-desync=multisplit:pos=1:${seq_max}
--new --filter-udp=443 --filter-l7=quic <HOSTLIST_NOAUTO> --payload=quic_initial --lua-desync=fake:blob=${b_quic}:repeats=11
--new --filter-tcp=2053,2083,2087,2096,8443 --filter-l7=tls <HOSTLIST> --payload=tls_client_hello --lua-desync=fake:blob=${b_disc_tls}:repeats=8:tcp_ts=-600000:tcp_ts_up --lua-desync=multisplit:pos=1:${seq_tls}
--new --filter-udp=19294-19344,50000-50100 --filter-l7=discord,stun --payload=discord_ip_discovery,stun --lua-desync=fake:blob=${b_disc}:repeats=6"

  checked_z2 "$opt" 443 0 "80,443,1984,2053,2083,2087,2096,5222,8443" "443,590-600,1400,3478-3481,5349,19294-19344,49152-65535" || return $?
  rm -f "${MENU_DIR}/z2_yt_orig.opt" "${MENU_DIR}/z2_yt_mode" "${MENU_DIR}/z2_yt_observe" "${MENU_DIR}/z2_yt_watchdog" 2>/dev/null || true
  if [ -n "$obs_hook" ]; then
    mkdir -p "$MENU_DIR"
    : > "${MENU_DIR}/z2_yt_observe"
  fi
  if [ -n "$wd_hook" ]; then
    mkdir -p "$MENU_DIR"
    : > "${MENU_DIR}/z2_yt_watchdog"
  fi

  if flow_offload_enabled && ! flow_offload_fix_applied; then
    if [ "${CLI_MODE:-0}" -eq 0 ] && confirm_yes "Включён Flow Offloading — применить FIX в firewall4 автоматически (нужно для корректной работы zapret2 / 4K)?"; then
      toggle_flow_offload_fix
    else
      warn "В /etc/config/firewall включён Flow Offloading — примените FIX в [S → 5], иначе пакеты пойдут мимо zapret2!"
    fi
  fi
  info "Сбалансированный конфиг zapret2 применён (yt_cdn_observe + tls_watchdog ${wd_ms}мс + yt_google badsum/multidisorder + KEEPALIVE=443 + tls_max + YouTube QUIC drop + Discord)."
}

menu_zapret2() {
  local st v
  while :; do
    echo
    printf '%s\n' "${BOLD}── zapret2 + LuCI (Dushnilin/zapret2-openwrt) ──${NC}"
    if zapret2_is_installed; then
      v=$(pkg_version "zapret2")
      zapret2_running && st="${GREEN}запущен${NC}" || st="${DIM}остановлен${NC}"
      printf "  Статус: %s (%s) — %s\n" "${GREEN}установлен${NC}" "${v:-?}" "$st"
    else
      printf "  Статус: %s\n" "${DIM}не установлен${NC}"
    fi
    echo
    echo "  1) Установить / переустановить zapret2 + LuCI"
    echo "  2) Запустить / перезапустить zapret2"
    echo "  3) Остановить zapret2"
    echo "  4) Скачать blobs, lua и lists из Flowseal/zapret-discord-youtube"
    echo "  5) Выбрать и адаптировать стратегию Flowseal (.bat → OpenWrt)"
    echo "  6) Удалить zapret2 + LuCI"
    echo "  7) Редактор списков (найти / добавить / удалить IP или домен)"
    echo "  8) DNS over HTTPS (https-dns-proxy)"
    echo "  9) Fix YouTube (GGC / QUIC / Circular / WSSize / Без fake)"
    echo " 10) Готовый сбалансированный конфиг (YouTube + Discord + сайты) [Рекомендуется]"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1) zapret2_install; pause ;;
      2) zapret2_apply_and_restart && info "zapret2 перезапущен"; pause ;;
      3) [ -x /etc/init.d/zapret2 ] && /etc/init.d/zapret2 stop && info "zapret2 остановлен" || error "Служба zapret2 не найдена"; pause ;;
      4) zapret2_sync_flowseal_assets; pause ;;
      5) zapret2_select_flowseal_strategy; pause ;;
      6) zapret2_uninstall; pause ;;
      7) zapret2_edit_lists ;;
      8) menu_doh_proxy ;;
      9) menu_youtube_ggc_fix ;;
      10) zapret2_apply_balanced_preset; pause ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}
