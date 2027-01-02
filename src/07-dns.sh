
# ---------------------------------------------------------------------------
# 1.4. https-dns-proxy (DNS over HTTPS, из StressOzz/Zapret-Manager)
# ---------------------------------------------------------------------------
DOH_CONF_FILE="/etc/config/https-dns-proxy"

doh_proxy_status() {
  [ -f "$DOH_CONF_FILE" ] || { echo ""; return; }
  local active
  active=$(grep -v '^[[:space:]]*#' "$DOH_CONF_FILE" 2>/dev/null)
  if printf '%s\n' "$active" | grep -Fq "dns.comss.one"; then echo "Comss"
  elif printf '%s\n' "$active" | grep -Fq "xbox-dns.ru"; then echo "Xbox"
  elif printf '%s\n' "$active" | grep -Fq "5u35p8m9i7.cloudflare-gateway.com"; then echo "dns.malw.link (CloudFlare)"
  elif printf '%s\n' "$active" | grep -Fq "dns.malw.link"; then echo "dns.malw.link"
  elif printf '%s\n' "$active" | grep -Fq "dns.mafioznik.xyz"; then echo "dns.mafioznik.xyz"
  elif printf '%s\n' "$active" | grep -Fq "eu.geohide.ru"; then echo "GeoHide EU"
  elif printf '%s\n' "$active" | grep -Fq "us.geohide.ru"; then echo "GeoHide US"
  elif printf '%s\n' "$active" | grep -Fq "geohide.ru"; then echo "GeoHide RU"
  elif printf '%s\n' "$active" | grep -Fq "dns.dns-ai.ru"; then echo "dns.dns-ai.ru"
  elif printf '%s\n' "$active" | grep -Fq "dns.yo1nk.app"; then echo "XyZ DNS"
  elif printf '%s\n' "$active" | grep -Fq "cloudflare-dns.com" && printf '%s\n' "$active" | grep -Fq "dns.google"; then echo "по умолчанию"
  elif printf '%s\n' "$active" | grep -Fq "cloudflare-dns.com"; then echo "Cloudflare"
  elif printf '%s\n' "$active" | grep -Fq "dns.quad9.net"; then echo "Quad 9"
  elif printf '%s\n' "$active" | grep -Fq "dns.google"; then echo "Google"
  elif printf '%s\n' "$active" | grep -Fq "dns.astracat.ru"; then echo "dns.astracat.ru"
  elif printf '%s\n' "$active" | grep -Fq "dns.nullsproxy.com"; then echo "dns.nullsproxy.com"
  else echo "установлен"
  fi
}

doh_proxy_install_toggle() {
  if pkg_is_installed "https-dns-proxy"; then
    confirm_no "Удалить https-dns-proxy и luci-app-https-dns-proxy?" || return 0
    info "Удаление DNS over HTTPS..."
    /etc/init.d/https-dns-proxy stop >/dev/null 2>&1 || true
    /etc/init.d/https-dns-proxy disable >/dev/null 2>&1 || true
    pkg_remove https-dns-proxy luci-app-https-dns-proxy 2>/dev/null || true
    rm -f "$DOH_CONF_FILE" "${MENU_DIR}/backups/https-dns-proxy.bak."* /etc/init.d/https-dns-proxy 2>/dev/null || true
    if [ -f /etc/config/dhcp ]; then
      backup_file /etc/config/dhcp
      sed -i \
        -e "/option doh_backup_noresolv '-1'/d" \
        -e "/option noresolv '1'/d" \
        -e "/list doh_backup_server ''/d" \
        -e "/list server '\/mask\.icloud\.com\/'/d" \
        -e "/list server '\/mask-h2\.icloud\.com\/'/d" \
        -e "/list server '\/use-application-dns\.net\/'/d" \
        -e "/list server '127\.0\.0\.1#5053'/d" \
        -e "/list server '127\.0\.0\.1#5054'/d" \
        -e "/list doh_server '127\.0\.0\.1#5053'/d" \
        -e "/list doh_server '127\.0\.0\.1#5054'/d" \
        /etc/config/dhcp
    fi
    /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
    info "DNS over HTTPS удалён."
  else
    check_free_space_kb 2048 || return 1
    info "Установка https-dns-proxy и luci-app-https-dns-proxy..."
    pkg_update || { error "Ошибка обновления индекса пакетов."; return 1; }
    if ! pkg_install https-dns-proxy; then
      error "Не удалось установить https-dns-proxy."
      return 1
    fi
    pkg_install luci-app-https-dns-proxy 2>/dev/null || warn "luci-app-https-dns-proxy не установлен (не критично)."
    /etc/init.d/https-dns-proxy enable >/dev/null 2>&1 || true
    /etc/init.d/https-dns-proxy restart >/dev/null 2>&1 || true
    info "DNS over HTTPS установлен."
  fi
}

doh_proxy_apply() {
  local name="$1" block="$2"
  if ! pkg_is_installed "https-dns-proxy"; then
    warn "Сначала установите https-dns-proxy (пункт 1)."
    return 1
  fi
  info "Настраиваем DNS over HTTPS: ${name}..."
  backup_file "$DOH_CONF_FILE"
  cat > "$DOH_CONF_FILE" <<'EOF'
config main 'config'
	option canary_domains_icloud '1'
	option canary_domains_mozilla '1'
	option dnsmasq_config_update '*'
	option force_dns '1'
	option notrack_dns '1'
	list force_dns_port '53'
	list force_dns_port '853'
	list force_dns_src_interface 'lan'
	option procd_trigger_wan6 '0'
	option heartbeat_domain 'heartbeat.mossdef.org'
	option heartbeat_sleep_timeout '10'
	option heartbeat_wait_timeout '10'
	option user 'nobody'
	option group 'nogroup'
	option listen_addr '127.0.0.1'
	option force_ip_family 'auto'
EOF
  printf '%s\n' "$block" >> "$DOH_CONF_FILE"
  /etc/init.d/https-dns-proxy restart >/dev/null 2>&1 || true
  /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
  info "DNS over HTTPS настроен (${name})!"
}

doh_proxy_geohide_menu() {
  echo
  printf '%s\n' "${BOLD}── Сервер GeoHide DNS ──${NC}"
  echo "  1) GeoHide RU"
  echo "  2) GeoHide EU"
  echo "  3) GeoHide US"
  echo "  0) Отмена"
  read_menu "${LBL_PROMPT}" || return 0
  case "$CHOICE" in
    1) doh_proxy_apply "GeoHide RU" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://geohide.ru/dns-query'\''')" ; pause ;;
    2) doh_proxy_apply "GeoHide EU" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://eu.geohide.ru/dns-query'\''')" ; pause ;;
    3) doh_proxy_apply "GeoHide US" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://us.geohide.ru/dns-query'\''')" ; pause ;;
    0|00|"") return 0 ;;
    *) warn "Неверный выбор."; pause ;;
  esac
}

menu_doh_proxy() {
  local st act_lbl
  while :; do
    st=$(doh_proxy_status)
    if pkg_is_installed "https-dns-proxy"; then
      act_lbl="Удалить DNS over HTTPS"
    else
      act_lbl="Установить DNS over HTTPS"
    fi
    echo
    printf '%s\n' "${BOLD}── DNS over HTTPS (https-dns-proxy) ──${NC}"
    if pkg_is_installed "https-dns-proxy"; then
      printf "  Статус: %s" "${GREEN}установлен${NC}"
      [ -n "$st" ] && printf " (${CYAN}%s${NC})" "$st"
      echo
    else
      printf "  Статус: %s\n" "${DIM}не установлен${NC}"
    fi
    echo
    echo "   1) ${act_lbl}"
    echo "   2) Настроить Xbox"
    echo "   3) Настроить Comss.one"
    echo "   4) Настроить Google"
    echo "   5) Настроить Quad 9"
    echo "   6) Настроить XyZ DNS"
    echo "   7) Настроить GeoHide (RU / EU / US)"
    echo "   8) Настроить Cloudflare"
    echo "   9) Настроить dns.dns-ai.ru"
    echo "  10) Настроить dns.malw.link"
    echo "  11) Настроить dns.astracat.ru"
    echo "  12) Настроить dns.mafioznik.xyz"
    echo "  13) Настроить dns.malw.link (CloudFlare)"
    echo "  14) Настроить dns.nullsproxy.com (Supercell)"
    echo "  15) Вернуть настройки по умолчанию"
    echo "   0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)  doh_proxy_install_toggle; pause ;;
      2)  doh_proxy_apply "Xbox" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://xbox-dns.ru/dns-query'\''')" ; pause ;;
      3)  doh_proxy_apply "Comss.one" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.comss.one/dns-query'\''\n\toption bootstrap_dns '\''92.38.152.163,93.115.24.204,2a03:90c0:56::1a5,2a02:7b40:5eb0:e95d::1'\''')" ; pause ;;
      4)  doh_proxy_apply "Google" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.google/dns-query'\''\n\toption bootstrap_dns '\''8.8.8.8,8.8.4.4,2001:4860:4860::8888,2001:4860:4860::8844'\''')" ; pause ;;
      5)  doh_proxy_apply "Quad 9" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.quad9.net/dns-query'\''\n\toption bootstrap_dns '\''9.9.9.9,149.112.112.112,2620:fe::fe,2620:fe::9'\''')" ; pause ;;
      6)  doh_proxy_apply "XyZ DNS" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.yo1nk.app/dns-query'\''')" ; pause ;;
      7)  doh_proxy_geohide_menu ;;
      8)  doh_proxy_apply "Cloudflare" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://cloudflare-dns.com/dns-query'\''\n\toption bootstrap_dns '\''1.1.1.1,1.0.0.1,2606:4700:4700::1111,2606:4700:4700::1001'\''')" ; pause ;;
      9)  doh_proxy_apply "dns.dns-ai.ru" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.dns-ai.ru/dns-query'\''')" ; pause ;;
      10) doh_proxy_apply "dns.malw.link" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.malw.link/dns-query'\''')" ; pause ;;
      11) doh_proxy_apply "dns.astracat.ru" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.astracat.ru/dns-query'\''')" ; pause ;;
      12) doh_proxy_apply "dns.mafioznik.xyz" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.mafioznik.xyz/dns-query'\''')" ; pause ;;
      13) doh_proxy_apply "dns.malw.link (CloudFlare)" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://5u35p8m9i7.cloudflare-gateway.com/dns-query'\''')" ; pause ;;
      14) doh_proxy_apply "dns.nullsproxy.com" "$(printf '\nconfig https-dns-proxy\n\toption resolver_url '\''https://dns.nullsproxy.com/dns-query'\''')" ; pause ;;
      15) doh_proxy_apply "по умолчанию" "$(printf '\nconfig https-dns-proxy\n\toption bootstrap_dns '\''1.1.1.1,1.0.0.1,2606:4700:4700::1111,2606:4700:4700::1001'\''\n\toption resolver_url '\''https://cloudflare-dns.com/dns-query'\''\n\toption listen_port '\''5053'\''\n\nconfig https-dns-proxy\n\toption bootstrap_dns '\''8.8.8.8,8.8.4.4,2001:4860:4860::8888,2001:4860:4860::8844'\''\n\toption resolver_url '\''https://dns.google/dns-query'\''\n\toption listen_port '\''5054'\''')" ; pause ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор." ;;
    esac
  done
}
