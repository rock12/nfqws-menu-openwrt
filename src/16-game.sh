
# ---------------------------------------------------------------------------
# 10. Игровая стратегия (Game Filter для nfqws2)
# ---------------------------------------------------------------------------
menu_gamefilter() {
  local conf="/etc/nfqws2/nfqws2.conf" init_s="/etc/init.d/nfqws2-keenetic"
  [ -f "$conf" ] || { error "Конфиг $conf не найден (Game Filter поддерживается для nfqws2)."; [ "${CLI_MODE:-0}" -eq 0 ] && pause; return 1; }

  while :; do
    local gf_status="выключен"
    grep -q '# BEGIN nfqws-menu GameFilter' "$conf" 2>/dev/null && gf_status="${GREEN}включён${NC}"

    echo
    printf '%s\n' "${BOLD}── ${LBL_M10} ──${NC}"
    printf "  Статус: %s\n\n" "$gf_status"
    echo "  1) Включить Game Filter (TCP/UDP 1024-65535 для ipset.list)"
    echo "  2) Выключить Game Filter (вернуть стандартные порты)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        backup_file "$conf"
        if grep -q '# BEGIN nfqws-menu GameFilter' "$conf" 2>/dev/null && grep -q '# END nfqws-menu GameFilter' "$conf" 2>/dev/null; then
          sed -i '/# BEGIN nfqws-menu GameFilter/,/# END nfqws-menu GameFilter/d' "$conf"
        fi
        _trim_trailing_blank_lines "$conf"
        [ -s "$conf" ] && printf '\n' >> "$conf"
        cat >> "$conf" <<'EOF'
# BEGIN nfqws-menu GameFilter
NFQWS_BASE_ARGS="${NFQWS_BASE_ARGS} --blob=gf_tls:@/etc/nfqws2/blobs/tls_clienthello_4pda_to.bin --blob=gf_game:@/etc/nfqws2/blobs/quic_initial_4pda_to.bin"
NFQWS_ARGS_CUSTOM="${NFQWS_ARGS_CUSTOM}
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
        sync_blobs_and_lua_for_conf "$conf" "2"
        service_restart "$init_s"
        info "Game Filter включён (TCP/UDP 1024-65535), сервис перезапущен."
        pause
        ;;
      2)
        backup_file "$conf"
        if grep -q '# BEGIN nfqws-menu GameFilter' "$conf" 2>/dev/null && grep -q '# END nfqws-menu GameFilter' "$conf" 2>/dev/null; then
          sed -i '/# BEGIN nfqws-menu GameFilter/,/# END nfqws-menu GameFilter/d' "$conf"
        fi
        _trim_trailing_blank_lines "$conf"
        service_restart "$init_s"
        info "Game Filter выключен, восстановлены порты из стратегии."
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}
