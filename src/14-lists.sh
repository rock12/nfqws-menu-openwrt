
# ---------------------------------------------------------------------------
# 3. Обновление IPSet List
# ---------------------------------------------------------------------------
menu_ipset() {
  pick_nfqws_ver || return 0
  local ver="$NFQWS_VER" ldir init_s tmp_ip std_url
  ldir=$(nfqws_lists_dir "$ver")
  init_s=$(nfqws_init_path "$ver")
  tmp_ip="${MENU_TMPDIR}/ipset.tmp"
  mkdir -p "$ldir"

  while :; do
    echo
    printf '%s\n' "${BOLD}── ${LBL_M3} (${ldir}) ──${NC}"
    echo "  1) Flowseal (zapret-discord-youtube: ipset-service.txt → ipset.list)"
    echo "  2) Стандартный IPSet от nfqws-keenetic / nfqws2-keenetic"
    echo "  3) ipset.list + ipset_exclude.list (из rndnaame/nfqws-menu)"
    echo "  4) ipset_as.list (AS-диапазоны)"
    echo "  5) ipset_cf_full.list (Cloudflare полный)"
    echo "  6) ipset_discord.list (Discord)"
    echo "  7) ipset_cloudflare.list (Cloudflare)"
    echo "  8) ipset_amazon.list (Amazon / AWS)"
    echo "  9) ipset_roblox.list (Roblox)"
    echo " 10) ipset_ovh.list (OVH)"
    echo " 11) ipset_do.list (DigitalOcean)"
    echo " 12) ipset_c.list (доп. диапазоны)"
    echo " 13) Обновить все ipset_*.list из rndnaame/nfqws-menu"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        if download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/refs/heads/main/.service/ipset-service.txt" "$tmp_ip"; then
          backup_file "${ldir}/ipset.list"
          awk '!/^[[:space:]]*([#;]|$)/ {gsub(/[ \t\r]+$/, ""); if ($0 != "") print}' "$tmp_ip" > "${ldir}/ipset.list"
          info "Flowseal IPSet записан в ${ldir}/ipset.list"
          service_restart "$init_s"
        else
          error "Ошибка загрузки Flowseal IPSet"
        fi
        pause
        ;;
      2)
        [ "$ver" = "1" ] && std_url="https://raw.githubusercontent.com/nfqws/nfqws-keenetic/master/etc/nfqws/ipset.list" \
                         || std_url="https://raw.githubusercontent.com/nfqws/nfqws2-keenetic/master/etc/nfqws2/lists/ipset.list"
        if download_file "$std_url" "$tmp_ip"; then
          backup_file "${ldir}/ipset.list"
          awk '!/^[[:space:]]*([#;]|$)/ {gsub(/[ \t\r]+$/, ""); if ($0 != "") print}' "$tmp_ip" > "${ldir}/ipset.list"
          info "Стандартный IPSet записан в ${ldir}/ipset.list"
          service_restart "$init_s"
        else
          error "Ошибка загрузки стандартного IPSet"
        fi
        pause
        ;;
      3)
        backup_file "${ldir}/ipset.list"
        download_file "${RAW_BASE}/strategies/lists/ipset.list" "${ldir}/ipset.list" && info "ipset.list обновлён" || error "Ошибка загрузки ipset.list"
        backup_file "${ldir}/ipset_exclude.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_exclude.list" "${ldir}/ipset_exclude.list" && info "ipset_exclude.list обновлён" || warn "Ошибка ipset_exclude.list"
        service_restart "$init_s"
        pause
        ;;
      4)
        backup_file "${ldir}/ipset_as.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_as.list" "${ldir}/ipset_as.list" && info "ipset_as.list обновлён" || error "Ошибка загрузки"
        service_restart "$init_s"
        pause
        ;;
      5)
        backup_file "${ldir}/ipset_cf_full.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_cf_full.list" "${ldir}/ipset_cf_full.list" && info "ipset_cf_full.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      6)
        backup_file "${ldir}/ipset_discord.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_discord.list" "${ldir}/ipset_discord.list" && info "ipset_discord.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      7)
        backup_file "${ldir}/ipset_cloudflare.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_cloudflare.list" "${ldir}/ipset_cloudflare.list" && info "ipset_cloudflare.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      8)
        backup_file "${ldir}/ipset_amazon.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_amazon.list" "${ldir}/ipset_amazon.list" && info "ipset_amazon.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      9)
        backup_file "${ldir}/ipset_roblox.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_roblox.list" "${ldir}/ipset_roblox.list" && info "ipset_roblox.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      10)
        backup_file "${ldir}/ipset_ovh.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_ovh.list" "${ldir}/ipset_ovh.list" && info "ipset_ovh.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      11)
        backup_file "${ldir}/ipset_do.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_do.list" "${ldir}/ipset_do.list" && info "ipset_do.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      12)
        backup_file "${ldir}/ipset_c.list"
        download_file "${RAW_BASE}/strategies/lists/ipset_c.list" "${ldir}/ipset_c.list" && info "ipset_c.list загружен" || error "Ошибка загрузки"
        pause
        ;;
      13)
        local ipf
        for ipf in ipset.list ipset_exclude.list ipset_as.list ipset_cf_full.list ipset_cloudflare.list ipset_discord.list ipset_amazon.list ipset_roblox.list ipset_ovh.list ipset_do.list ipset_c.list; do
          backup_file "${ldir}/${ipf}"
          download_file "${RAW_BASE}/strategies/lists/${ipf}" "${ldir}/${ipf}" && info "${ipf} обновлён" || warn "Ошибка загрузки ${ipf}"
        done
        service_restart "$init_s"
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 4. Загрузить rkn.list
# ---------------------------------------------------------------------------
menu_rkn() {
  pick_nfqws_ver || return 0
  local ver="$NFQWS_VER" ldir conf init_s rkn_p
  ldir=$(nfqws_lists_dir "$ver")
  conf=$(nfqws_conf_path "$ver")
  init_s=$(nfqws_init_path "$ver")
  rkn_p="${ldir}/rkn.list"
  mkdir -p "$ldir"
  check_free_space_kb 4096 || return 1

  info "Загрузка rkn.list (125k+ доменов)..."
  if download_file "${RAW_BASE}/strategies/lists/rkn.list" "$rkn_p"; then
    local cnt
    cnt=$(wc -l < "$rkn_p" 2>/dev/null || echo "?")
    info "Загружено строк: ${cnt} → ${rkn_p}"
    if [ -f "$conf" ] && ! grep -q "rkn.list" "$conf"; then
      if confirm_yes "Подключить ${rkn_p} в MODE_LIST (${conf})?"; then
        backup_file "$conf"
        if grep -qE '^MODE_LIST="' "$conf" 2>/dev/null; then
          sed -i "s|^MODE_LIST=\"|MODE_LIST=\"--hostlist=${rkn_p} |" "$conf" 2>/dev/null || true
          if grep -q "rkn.list" "$conf" 2>/dev/null; then
            info "rkn.list добавлен в MODE_LIST."
          else
            warn "Не удалось добавить rkn.list в MODE_LIST."
          fi
        else
          warn "MODE_LIST=\"...\" не найден в $conf — добавьте --hostlist=${rkn_p} вручную."
        fi
      fi
    fi
    service_restart "$init_s"
  else
    error "Не удалось скачать rkn.list."
  fi
}

# ---------------------------------------------------------------------------
# 5. Обход блокировки DoT/DoH в конфиге NFQWS
# ---------------------------------------------------------------------------
_ensure_trailing_newline() {
  local f="$1" last_ch
  [ -s "$f" ] || return 0
  last_ch=$(tail -c 1 "$f" 2>/dev/null | tr '\n' 'N')
  [ "$last_ch" = "N" ] || printf '\n' >> "$f"
}

_trim_trailing_blank_lines() {
  local f="$1" tmp="${MENU_TMPDIR}/trim.$$"
  [ -f "$f" ] || return 0
  awk '{ lines[NR] = $0; if ($0 ~ /[^[:space:]]/) last = NR } END { for (i = 1; i <= last; i++) print lines[i] }' "$f" > "$tmp" || { rm -f "$tmp" 2>/dev/null || true; return 1; }
  mv -f "$tmp" "$f" 2>/dev/null || { cp -f "$tmp" "$f" 2>/dev/null && rm -f "$tmp" 2>/dev/null; }
}

menu_doh_bypass() {
  pick_nfqws_ver || return 0
  local ver="$NFQWS_VER" conf init_s filt_name tmp_f
  conf=$(nfqws_conf_path "$ver")
  init_s=$(nfqws_init_path "$ver")
  [ -f "$conf" ] || { error "Конфиг $conf не найден."; [ "${CLI_MODE:-0}" -eq 0 ] && pause; return 1; }

  filt_name="dns_filter_nfqws${ver}"
  tmp_f="${MENU_TMPDIR}/${filt_name}"

  while :; do
    echo
    printf '%s\n' "${BOLD}── ${LBL_M5} (nfqws${ver}) ──${NC}"
    echo "  1) Добавить/обновить правило обхода DoT/DoH в NFQWS_ARGS_CUSTOM"
    echo "  2) Удалить правило обхода DoT/DoH (если добавлялось)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        if ! download_file "${RAW_BASE}/strategies/${filt_name}" "$tmp_f"; then
          error "Не удалось скачать ${filt_name}."
          pause
          continue
        fi
        tr -d '\r' < "$tmp_f" > "${tmp_f}.lf"
        mv -f "${tmp_f}.lf" "$tmp_f"
        adapt_conf_paths_openwrt "$tmp_f"
        backup_file "$conf"
        if grep -q '# BEGIN nfqws-menu DoT/DoH' "$conf" 2>/dev/null && grep -q '# END nfqws-menu DoT/DoH' "$conf" 2>/dev/null; then
          sed -i '/# BEGIN nfqws-menu DoT\/DoH/,/# END nfqws-menu DoT\/DoH/d' "$conf"
        fi
        _trim_trailing_blank_lines "$conf"
        {
          [ -s "$conf" ] && echo ""
          echo "# BEGIN nfqws-menu DoT/DoH"
          cat "$tmp_f"
          echo "# END nfqws-menu DoT/DoH"
        } >> "$conf"
        info "Правило DoT/DoH добавлено в $conf"
        service_restart "$init_s"
        pause
        ;;
      2)
        backup_file "$conf"
        if grep -q '# BEGIN nfqws-menu DoT/DoH' "$conf" 2>/dev/null && grep -q '# END nfqws-menu DoT/DoH' "$conf" 2>/dev/null; then
          sed -i '/# BEGIN nfqws-menu DoT\/DoH/,/# END nfqws-menu DoT\/DoH/d' "$conf"
        fi
        _trim_trailing_blank_lines "$conf"
        info "Блок DoT/DoH удалён из $conf"
        service_restart "$init_s"
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 6. Смена активных fake:blob
# ---------------------------------------------------------------------------
menu_blobs() {
  pick_nfqws_ver || return 0
  local ver="$NFQWS_VER" conf init_s bdir
  conf=$(nfqws_conf_path "$ver")
  init_s=$(nfqws_init_path "$ver")
  bdir=$(nfqws_blobs_dir "$ver")
  [ -f "$conf" ] || { error "Конфиг $conf не найден."; [ "${CLI_MODE:-0}" -eq 0 ] && pause; return 1; }

  ensure_blobs_sha256sums || { error "Не удалось загрузить SHA256SUMS для blobs."; [ "${CLI_MODE:-0}" -eq 0 ] && pause; return 1; }

  while :; do
    # Находим текущие .bin в конфиге
    local cur_bins i=0 b map=""
    cur_bins=$(grep -oE '/etc/nfqws2?/[^"[:space:]]+\.bin' "$conf" 2>/dev/null | sort -u)
    if [ -z "$cur_bins" ]; then
      warn "В конфиге $conf не найдены ссылки на .bin blobs."
      [ "${CLI_MODE:-0}" -eq 0 ] && pause
      return 0
    fi

    echo
    printf '%s\n' "${BOLD}── Текущие .bin в ${conf} ──${NC}"
    for b in $cur_bins; do
      i=$((i + 1))
      map="${map}${i}|${b}
"
      printf "  %2d) %s\n" "$i" "$b"
    done
    echo "   0) ${LBL_BACK}"
    read_menu "Какой blob заменить [0]: " || return 0
    [ "${CHOICE:-0}" = "0" ] || [ "${CHOICE:-0}" = "00" ] && return 0

    local target_path
    target_path=$(printf '%s' "$map" | awk -F'|' -v n="$CHOICE" '$1 == n {print $2; exit}')
    [ -z "$target_path" ] && { warn "Неверный выбор."; pause; continue; }

    # Список доступных blobs из SHA256SUMS
    local avail j=0 amap="" ab
    avail=$(awk '{sub(/\r$/,""); f=$2; sub(/^\*/,"",f); sub(/^.*\//,"",f); if (f ~ /\.bin$/) print f}' "$BLOBS_SUMS_CACHE" | sort -u)
    echo
    printf '%s\n' "${BOLD}── Доступные blobs в репозитории ──${NC}"
    for ab in $avail; do
      j=$((j + 1))
      amap="${amap}${j}|${ab}
"
      printf "  %2d) %s\n" "$j" "$ab"
    done
    echo "   0) Отмена"
    read_menu "Выберите новый blob [0]: " || return 0
    [ "${CHOICE:-0}" = "0" ] || [ "${CHOICE:-0}" = "00" ] && continue

    local new_name new_path
    new_name=$(printf '%s' "$amap" | awk -F'|' -v n="$CHOICE" '$1 == n {print $2; exit}')
    [ -z "$new_name" ] && { warn "Неверный выбор."; pause; continue; }
    new_path="${bdir}/${new_name}"

    if [ ! -s "$new_path" ]; then
      local expected_sum got_sum tmp_blob="${MENU_TMPDIR}/${new_name}"
      info "Скачивание ${new_name}..."
      if ! download_file "${RAW_BASE}/strategies/blobs/${new_name}" "$tmp_blob"; then
        error "Ошибка загрузки."
        pause
        continue
      fi
      if [ -s "$BLOBS_SUMS_CACHE" ]; then
        expected_sum=$(awk -v fn="$new_name" '{sub(/\r$/,""); f=$2; sub(/^\*/,"",f); sub(/^.*\//,"",f); if (f == fn) {print $1; exit}}' "$BLOBS_SUMS_CACHE" 2>/dev/null)
        if [ -n "$expected_sum" ]; then
          got_sum=$(file_sha256 "$tmp_blob" 2>/dev/null || true)
          if [ -n "$got_sum" ] && [ "$got_sum" != "$expected_sum" ]; then
            rm -f "$tmp_blob" 2>/dev/null || true
            error "SHA256 не совпадает для ${new_name} (ожидалось ${expected_sum}, получено ${got_sum})."
            pause
            continue
          fi
        fi
      fi
      mkdir -p "$bdir" 2>/dev/null || true
      mv -f "$tmp_blob" "$new_path" 2>/dev/null || { cp -f "$tmp_blob" "$new_path" && rm -f "$tmp_blob"; }
    fi

    backup_file "$conf"
    local esc_target esc_new
    esc_target=$(printf '%s' "$target_path" | sed 's/[.[\\*^$|]/\\&/g')
    esc_new=$(printf '%s' "$new_path" | sed 's/[\\&|]/\\&/g')
    sed -i "s|${esc_target}|${esc_new}|g" "$conf"
    info "Заменено: $(basename "$target_path") → ${new_name}"
    service_restart "$init_s"
    pause
  done
}
