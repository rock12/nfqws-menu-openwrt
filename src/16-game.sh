
# ---------------------------------------------------------------------------
# 10. Игровая стратегия (Game Filter для nfqws / nfqws2 / zapret2)
# ---------------------------------------------------------------------------
_gf_z2_strip_opt() {
  local raw="$1" flat globals rest
  flat=$(printf '%s' "$raw" | tr '\r\n' '  ' | sed 's/  */ /g; s/^ //; s/ $//')
  flat=$(printf '%s' "$flat" | sed -E 's/--blob=gf_(tls|game):[^[:space:]]+[[:space:]]*//g')
  globals=$(printf '%s' "$flat" | grep -oE -- '--(blob|writable|lua-init)=[^[:space:]]+|--ipcache-hostname' 2>/dev/null | tr '\n' ' ' || true)
  rest=$(printf '%s' "$flat" | sed -E 's/--(blob|writable|lua-init)=[^[:space:]]+[[:space:]]*//g; s/--ipcache-hostname[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  if [ -n "$rest" ]; then
    rest=$(printf '%s' "$rest" | awk '
      {
        n = split($0, arr, /[[:space:]]+--new([[:space:]]+|$)/)
        out = ""
        for (i = 1; i <= n; i++) {
          p = arr[i]
          gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
          if (p == "" || p ~ /--name=GameFilter_(TCP|UDP)/) continue
          out = (out == "" ? p : out " --new " p)
        }
        print out
      }')
  fi
  printf '%s' "${globals}${rest}" | sed 's/  */ /g; s/^ //; s/ $//'
}

_gf_toggle_zapret2() {
  local action="$1" cur_opt clean_opt cur_tcp cur_udp
  command -v uci >/dev/null 2>&1 || { error "Требуется OpenWrt (uci)."; return 1; }
  [ -n "$(uci -q get zapret2.config 2>/dev/null)" ] || { error "Секция zapret2.config не найдена."; return 1; }
  cur_opt=$(uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null || true)
  clean_opt=$(_gf_z2_strip_opt "$cur_opt")

  if [ "$action" = "off" ]; then
    uci_set_val "zapret2.config.NFQWS2_OPT" "$clean_opt" || return 1
    if [ -s "${MENU_DIR}/z2_gf_orig.ports" ]; then
      local GF_ORIG_TCP="" GF_ORIG_UDP=""
      . "${MENU_DIR}/z2_gf_orig.ports" 2>/dev/null || true
      [ -n "${GF_ORIG_TCP:-}" ] && uci_set_val "zapret2.config.NFQWS2_PORTS_TCP" "$GF_ORIG_TCP"
      [ -n "${GF_ORIG_UDP:-}" ] && uci_set_val "zapret2.config.NFQWS2_PORTS_UDP" "$GF_ORIG_UDP"
      rm -f "${MENU_DIR}/z2_gf_orig.ports" 2>/dev/null || true
    else
      cur_tcp=$(uci -q get zapret2.config.NFQWS2_PORTS_TCP 2>/dev/null | sed -E 's/,?1024-65535//g; s/^,//; s/,$//')
      cur_udp=$(uci -q get zapret2.config.NFQWS2_PORTS_UDP 2>/dev/null | sed -E 's/,?1024-65535//g; s/^,//; s/,$//')
      uci_set_val "zapret2.config.NFQWS2_PORTS_TCP" "${cur_tcp:-80,443}"
      uci_set_val "zapret2.config.NFQWS2_PORTS_UDP" "${cur_udp:-443}"
    fi
    uci commit zapret2 || return 1
    zapret2_apply_and_restart || return 1
    info "Game Filter для zapret2 выключен."
    return 0
  fi

  local fake_dir="/opt/zapret2/files/fake" list_dir="/opt/zapret2/ipset" b_tls b_quic gf_ipset
  mkdir -p "$fake_dir" "$list_dir" "${MENU_DIR}"
  b_tls="${fake_dir}/tls_clienthello_4pda_to.bin"
  b_quic="${fake_dir}/ACTIVE_GAME_UDP.bin"
  [ -s "$b_tls" ] || download_file "${FLOWSEAL_RAW}/bin/tls_clienthello_4pda_to.bin" "$b_tls" 2>/dev/null || download_file "${RAW_BASE}/strategies/blobs/tls_clienthello_4pda_to.bin" "$b_tls" 2>/dev/null || true
  [ -s "$b_quic" ] || download_file "${FLOWSEAL_RAW}/bin/ACTIVE_GAME_UDP.bin" "$b_quic" 2>/dev/null || true
  if [ ! -s "$b_quic" ]; then
    b_quic="${fake_dir}/quic_initial_4pda_to.bin"
    [ -s "$b_quic" ] || download_file "${FLOWSEAL_RAW}/bin/quic_initial_4pda_to.bin" "$b_quic" 2>/dev/null || download_file "${RAW_BASE}/strategies/blobs/quic_initial_4pda_to.bin" "$b_quic" 2>/dev/null || true
  fi
  [ -s "$b_tls" ] && [ -s "$b_quic" ] || { error "Не удалось загрузить blobs для Game Filter."; return 1; }

  if [ -s "${list_dir}/cust4.txt" ]; then
    gf_ipset="--ipset=${list_dir}/cust4.txt"
  else
    [ -f "${list_dir}/zapret-ip-user.txt" ] || : > "${list_dir}/zapret-ip-user.txt"
    gf_ipset="--ipset=${list_dir}/zapret-ip-user.txt"
  fi
  [ -f "${list_dir}/zapret-ip-exclude.txt" ] || : > "${list_dir}/zapret-ip-exclude.txt"

  cur_tcp=$(uci -q get zapret2.config.NFQWS2_PORTS_TCP 2>/dev/null || echo "80,443")
  cur_udp=$(uci -q get zapret2.config.NFQWS2_PORTS_UDP 2>/dev/null || echo "443")
  if [ ! -f "${MENU_DIR}/z2_gf_orig.ports" ]; then
    printf 'GF_ORIG_TCP="%s"\nGF_ORIG_UDP="%s"\n' "$cur_tcp" "$cur_udp" > "${MENU_DIR}/z2_gf_orig.ports"
  fi
  # Не допускаем пересечения интервалов в nftables (напр. 2053 и 1024-65535): оставляем порты <1024 + 1024-65535
  cur_tcp=$(printf '%s' "$cur_tcp" | tr ',' '\n' | awk '/^[0-9]+$/ && $1+0 < 1024 {printf "%s,", $1} END {print "1024-65535"}')
  cur_udp=$(printf '%s' "$cur_udp" | tr ',' '\n' | awk '/^[0-9]+$/ && $1+0 < 1024 {printf "%s,", $1} END {print "1024-65535"}')

  local gf_blobs gf_rules new_opt
  gf_blobs="--blob=gf_tls:@${b_tls} --blob=gf_game:@${b_quic}"
  gf_rules="--name=GameFilter_TCP --filter-tcp=1024-2052,2054-2082,2084-2086,2088-2095,2097-8442,8444-65535 ${gf_ipset} --ipset-exclude=${list_dir}/zapret-ip-exclude.txt --out-range=-n3 --payload=all --lua-desync=multisplit:pos=1:seqovl=568:seqovl_pattern=gf_tls:payload=all --new --name=GameFilter_UDP --filter-udp=1024-19293,19345-49999,50101-65535 ${gf_ipset} --ipset-exclude=${list_dir}/zapret-ip-exclude.txt --out-range=-n2 --payload=all --lua-desync=fake:blob=gf_game:repeats=12:payload=all"
  if [ -n "$clean_opt" ]; then
    new_opt="${gf_blobs} ${clean_opt} --new ${gf_rules}"
  else
    new_opt="${gf_blobs} ${gf_rules}"
  fi

  uci_set_val "zapret2.config.NFQWS2_PORTS_TCP" "$cur_tcp" || return 1
  uci_set_val "zapret2.config.NFQWS2_PORTS_UDP" "$cur_udp" || return 1
  uci_set_val "zapret2.config.NFQWS2_OPT" "$new_opt" || return 1
  uci commit zapret2 || return 1
  zapret2_apply_and_restart || return 1
  info "Game Filter для zapret2 включён (TCP/UDP 1024-65535)."
}

menu_gamefilter() {
  local engine="" conf="" init_s=""
  if [ -f /etc/nfqws2/nfqws2.conf ] && [ -x /etc/init.d/nfqws2-keenetic ]; then
    engine="nfqws2"; conf="/etc/nfqws2/nfqws2.conf"; init_s="/etc/init.d/nfqws2-keenetic"
  elif [ -f /etc/nfqws/nfqws.conf ] && [ -x /etc/init.d/nfqws-keenetic ]; then
    engine="nfqws1"; conf="/etc/nfqws/nfqws.conf"; init_s="/etc/init.d/nfqws-keenetic"
  elif zapret2_is_installed 2>/dev/null || [ -x /etc/init.d/zapret2 ]; then
    engine="zapret2"
  else
    error "Не найден ни nfqws, ни nfqws2, ни zapret2."
    [ "${CLI_MODE:-0}" -eq 0 ] && pause
    return 1
  fi

  while :; do
    local gf_status="выключен"
    if [ "$engine" = "zapret2" ]; then
      if uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null | grep -qE -- '--name=GameFilter_(TCP|UDP)'; then
        gf_status="${GREEN}включён${NC}"
      fi
    else
      grep -q '# BEGIN nfqws-menu GameFilter' "$conf" 2>/dev/null && gf_status="${GREEN}включён${NC}"
    fi

    echo
    printf '%s\n' "${BOLD}── ${LBL_M10} (${engine}) ──${NC}"
    printf "  Статус: %s\n\n" "$gf_status"
    echo "  1) Включить Game Filter (TCP/UDP 1024-65535)"
    echo "  2) Выключить Game Filter (вернуть стандартные порты)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        if [ "$engine" = "zapret2" ]; then
          _gf_toggle_zapret2 "on" || true
        else
          backup_file "$conf"
          if grep -q '# BEGIN nfqws-menu GameFilter' "$conf" 2>/dev/null && grep -q '# END nfqws-menu GameFilter' "$conf" 2>/dev/null; then
            sed -i '/# BEGIN nfqws-menu GameFilter/,/# END nfqws-menu GameFilter/d' "$conf"
          fi
          _trim_trailing_blank_lines "$conf"
          [ -s "$conf" ] && printf '\n' >> "$conf"
          if [ "$engine" = "nfqws2" ]; then
            mkdir -p /etc/nfqws2/blobs
            [ -s /etc/nfqws2/blobs/ACTIVE_GAME_UDP.bin ] || download_file "${FLOWSEAL_RAW}/bin/ACTIVE_GAME_UDP.bin" /etc/nfqws2/blobs/ACTIVE_GAME_UDP.bin 2>/dev/null || true
            local n2_gf_udp_blob="ACTIVE_GAME_UDP.bin"
            [ -s /etc/nfqws2/blobs/ACTIVE_GAME_UDP.bin ] || n2_gf_udp_blob="quic_initial_4pda_to.bin"
            cat >> "$conf" <<EOF
# BEGIN nfqws-menu GameFilter
NFQWS_BASE_ARGS="\${NFQWS_BASE_ARGS} --blob=gf_tls:@/etc/nfqws2/blobs/tls_clienthello_4pda_to.bin --blob=gf_game:@/etc/nfqws2/blobs/${n2_gf_udp_blob}"
NFQWS_ARGS_CUSTOM="\${NFQWS_ARGS_CUSTOM}
--new
--name=GameFilter_TCP
--filter-tcp=1024-2052,2054-2082,2084-2086,2088-2095,2097-8442,8444-65535
--ipset=/etc/nfqws2/lists/ipset.list
--ipset-exclude=/etc/nfqws2/lists/ipset_exclude.list
--out-range=-n3
--payload=all
--lua-desync=multisplit:pos=1:seqovl=568:seqovl_pattern=gf_tls:payload=all
--new
--name=GameFilter_UDP
--filter-udp=1024-19293,19345-49999,50101-65535
--ipset=/etc/nfqws2/lists/ipset.list
--ipset-exclude=/etc/nfqws2/lists/ipset_exclude.list
--out-range=-n2
--payload=all
--lua-desync=fake:blob=gf_game:repeats=12:payload=all"
TCP_PORTS=80,443,1024:65535
UDP_PORTS=443,1024:65535
# END nfqws-menu GameFilter
EOF
            if ! sync_blobs_and_lua_for_conf "$conf" "2"; then
              sed -i '/# BEGIN nfqws-menu GameFilter/,/# END nfqws-menu GameFilter/d' "$conf"
              _trim_trailing_blank_lines "$conf"
              error "Не удалось загрузить blobs или списки для Game Filter."
              pause
              continue
            fi
          else
            mkdir -p /etc/nfqws/blobs
            [ -s /etc/nfqws/blobs/ACTIVE_GAME_UDP.bin ] || download_file "${FLOWSEAL_RAW}/bin/ACTIVE_GAME_UDP.bin" /etc/nfqws/blobs/ACTIVE_GAME_UDP.bin 2>/dev/null || true
            local n1_gf_udp_blob="ACTIVE_GAME_UDP.bin"
            [ -s /etc/nfqws/blobs/ACTIVE_GAME_UDP.bin ] || n1_gf_udp_blob="quic_initial_4pda_to.bin"
            cat >> "$conf" <<EOF
# BEGIN nfqws-menu GameFilter
NFQWS_ARGS_CUSTOM="\${NFQWS_ARGS_CUSTOM}
--new
--filter-tcp=1024-2052,2054-2082,2084-2086,2088-2095,2097-8442,8444-65535
--ipset=/etc/nfqws/lists/ipset.list
--ipset-exclude=/etc/nfqws/lists/ipset_exclude.list
--dpi-desync=multisplit
--dpi-desync-split-pos=1
--dpi-desync-split-seqovl=568
--dpi-desync-split-seqovl-pattern=/etc/nfqws/blobs/tls_clienthello_4pda_to.bin
--new
--filter-udp=1024-19293,19345-49999,50101-65535
--ipset=/etc/nfqws/lists/ipset.list
--ipset-exclude=/etc/nfqws/lists/ipset_exclude.list
--dpi-desync=fake
--dpi-desync-repeats=12
--dpi-desync-fake-quic=/etc/nfqws/blobs/${n1_gf_udp_blob}"
TCP_PORTS=80,443,1024:65535
UDP_PORTS=443,1024:65535
# END nfqws-menu GameFilter
EOF
            if ! sync_blobs_and_lua_for_conf "$conf" "1"; then
              sed -i '/# BEGIN nfqws-menu GameFilter/,/# END nfqws-menu GameFilter/d' "$conf"
              _trim_trailing_blank_lines "$conf"
              error "Не удалось загрузить blobs или списки для Game Filter."
              pause
              continue
            fi
          fi
          if service_restart "$init_s"; then
            info "Game Filter включён (TCP/UDP 1024-65535), сервис перезапущен."
          else
            warn "Game Filter записан в конфиг, но перезапуск сервиса не удался."
          fi
        fi
        pause
        ;;
      2)
        if [ "$engine" = "zapret2" ]; then
          _gf_toggle_zapret2 "off" || true
        else
          backup_file "$conf"
          if grep -q '# BEGIN nfqws-menu GameFilter' "$conf" 2>/dev/null && grep -q '# END nfqws-menu GameFilter' "$conf" 2>/dev/null; then
            sed -i '/# BEGIN nfqws-menu GameFilter/,/# END nfqws-menu GameFilter/d' "$conf"
          fi
          _trim_trailing_blank_lines "$conf"
          if service_restart "$init_s"; then
            info "Game Filter выключен, восстановлены порты из стратегии."
          else
            warn "Game Filter удалён из конфига, но перезапуск сервиса не удался."
          fi
        fi
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}
