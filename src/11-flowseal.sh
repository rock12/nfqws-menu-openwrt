
# ---------------------------------------------------------------------------
# 1.5.1. Импорт blobs, lua, lists и .bat стратегий из Flowseal для zapret2
# ---------------------------------------------------------------------------
FLOWSEAL_RAW="https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main"
FLOWSEAL_API="https://api.github.com/repos/Flowseal/zapret-discord-youtube/contents"

_z2_url_encode_name() {
  printf '%s' "$1" | sed 's/ /%20/g; s/(/%28/g; s/)/%29/g'
}

zapret2_sync_flowseal_assets() {
  zapret2_is_installed || { error "Сначала установите zapret2 (пункт 1)."; return 1; }
  check_free_space_kb 4096 || return 1

  local fake_dir="/opt/zapret2/files/fake"
  local list_dir="/opt/zapret2/ipset"
  local lua_dir="/opt/zapret2/lua"
  local f
  mkdir -p "$fake_dir" "$list_dir" "$lua_dir"

  info "Загрузка списков Flowseal → ${list_dir} (формат LuCI zapret2)..."
  local pair src dst
  for pair in \
    "list-google.txt:zapret-hosts-google.txt" \
    "list-general.txt:zapret-hosts-user.txt" \
    "list-exclude.txt:zapret-hosts-user-exclude.txt" \
    "ipset-exclude.txt:zapret-ip-exclude.txt"
  do
    src="${pair%%:*}"
    dst="${pair#*:}"
    [ -f "${list_dir}/${dst}" ] && backup_file "${list_dir}/${dst}"
    download_file "${FLOWSEAL_RAW}/lists/${src}" "${list_dir}/${dst}" && info "  ${src} → ${dst}" || warn "  пропуск ${src}"
  done
  [ -f "${list_dir}/cust4.txt" ] && backup_file "${list_dir}/cust4.txt"
  download_file "${FLOWSEAL_RAW}/.service/ipset-service.txt" "${list_dir}/cust4.txt" && info "  .service/ipset-service.txt → cust4.txt (Custom file #4)" || warn "  пропуск ipset-service.txt"
  for dst in cust1.txt cust2.txt zapret-ip-user.txt zapret-ip-user-exclude.txt; do
    [ -f "${list_dir}/${dst}" ] || : > "${list_dir}/${dst}"
  done

  info "Загрузка Lua Flowseal → ${lua_dir}..."
  local lua_list="" f enc_f
  lua_list=$(fetch_url "${FLOWSEAL_API}/lua?ref=main" | grep -oE '"name"[[:space:]]*:[[:space:]]*"[^"]+\.lua"' | sed 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' | sort -u)
  [ -z "$lua_list" ] && lua_list=$(printf '%s\n' blobs.lua zapret-lib.lua zapret-antidpi.lua)
  printf '%s\n' "$lua_list" | while IFS= read -r f; do
    [ -z "$f" ] && continue
    case "$f" in quic-upgrade.lua|wssize-compensate.lua|wssize-retry.lua|tls-watchdog.lua|yt-cdn-observe.lua) continue ;; esac
    enc_f=$(_z2_url_encode_name "$f")
    download_file "${FLOWSEAL_RAW}/lua/${enc_f}" "${lua_dir}/${f}" && info "  lua/${f}" || warn "  пропуск lua/${f}"
  done
  local f2_lua
  for f2_lua in quic-upgrade.lua wssize-compensate.lua wssize-retry.lua; do
    if [ ! -s "${lua_dir}/${f2_lua}" ] || [ "$f2_lua" = quic-upgrade.lua ]; then
      backup_file "${lua_dir}/${f2_lua}" || return 1
      download_file "${OPENWRT_RAW_BASE}/${f2_lua}" "${lua_dir}/${f2_lua}" && chmod 0644 "${lua_dir}/${f2_lua}" && info "  lua/${f2_lua} (Flowseal 2.0)" || true
    fi
  done

  info "Загрузка blobs (bin/*.bin) Flowseal → ${fake_dir}..."
  local bin_list=""
  bin_list=$(fetch_url "${FLOWSEAL_API}/bin?ref=main" | grep -oE '"name"[[:space:]]*:[[:space:]]*"[^"]+\.bin"' | sed 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' | sort -u)
  if [ -z "$bin_list" ]; then
    # Запасной список основных бинарников Flowseal
    bin_list=$(printf '%s\n' ACTIVE_DISCORD_UDP.bin ACTIVE_GAME_UDP.bin quic_initial_www_google_com.bin quic_initial_www_google_com_2.bin quic_initial_www_google_com_3.bin quic_initial_4pda_to.bin quic_initial_5ka_ru.bin quic_initial_lemana_pro.bin quic_initial_rutube_ru.bin quic_initial_steam_chat_com.bin quic_initial_steamcommunity_com.bin quic_initial_steamstatic_com.bin quic_initial_tencent_com.bin stun.bin stun2.bin tls_clienthello_4pda_to.bin tls_clienthello_5ka_ru.bin tls_clienthello_awswaf_com.bin tls_clienthello_max_ru.bin tls_clienthello_sochi_park.bin tls_clienthello_steam_chat_com.bin tls_clienthello_steamstatic_com.bin tls_clienthello_teamspeak_com.bin tls_clienthello_www_google_com.bin tls_clienthello_www_google_com_2.bin tls_clienthello_www_google_com_3.bin tls_clienthello_www_sferum_ru.bin)
  fi
  printf '%s\n' "$bin_list" | while IFS= read -r f; do
    [ -z "$f" ] && continue
    enc_f=$(_z2_url_encode_name "$f")
    download_file "${FLOWSEAL_RAW}/bin/${enc_f}" "${fake_dir}/${f}" && info "  bin/${f}" || warn "  пропуск bin/${f}"
  done
  info "Ресурсы Flowseal синхронизированы."
}

_zapret2_fetch_bat_list() {
  local out_file="$1"
  fetch_url "${FLOWSEAL_API}?ref=main" | \
    grep -oE '"name"[[:space:]]*:[[:space:]]*"general[^"]*\.bat"' | \
    sed 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' | sort > "$out_file"

  if [ ! -s "$out_file" ]; then
    cat > "$out_file" <<'EOF'
general.bat
general (ALT).bat
general (ALT2).bat
general (ALT3).bat
general (ALT4).bat
general (ALT5).bat
general (ALT6).bat
general (ALT7).bat
general (ALT8).bat
general (ALT9).bat
general (ALT10).bat
general (ALT11).bat
general (ALT12).bat
general (ALT13).bat
general (ALT14).bat
general (EXP).bat
general (FAKE TLS AUTO).bat
general (FAKE TLS AUTO ALT).bat
general (FAKE TLS AUTO ALT2).bat
general (FAKE TLS AUTO ALT3).bat
general (FAKE TLS AUTO ALT4).bat
general (SIMPLE FAKE).bat
general (SIMPLE FAKE ALT).bat
general (SIMPLE FAKE ALT2).bat
EOF
  fi
}

flowseal_options() {
  local tmp_bat="$1" gf_on="$2" raw_opt="$3"
  awk -v gf="$gf_on" '
    BEGIN { started = 0; skip_gf = 0; pending_new = "" }
    /winws2\.exe/ {
      started = 1
      sub(/^.*winws2\.exe[[:space:]]*/, "")
      gsub(/--wf-tcp-out=[^[:space:]]+/, "")
      gsub(/--wf-udp-out=[^[:space:]]+/, "")
      gsub(/%YoutubeWSOptions%/, "")
      gsub(/%YoutubeWSProfile%/, "")
    }
    !started { next }
    tolower($0) ~ /^[[:space:]]*(::|rem |echo |pause|exit|set |chcp )/ { next }
    {
      if (gf == 0 && $0 ~ /--name="GameFilter/) { pending_new = ""; skip_gf = 1; next }
      if (skip_gf == 1) {
        if ($0 ~ /^[[:space:]]*--new([[:space:]]|\^|$)/) { skip_gf = 0; pending_new = "--new" }
        next
      }
      gsub(/\^[[:space:]]*$/, "")
      gsub(/%YoutubeWSProfile%/, "")
      gsub(/%YoutubeWSOptions%/, "")
      if (gf == 1) {
        gsub(/%GameFilterTCP%/, "1024-2052,2054-2082,2084-2086,2088-2095,2097-8442,8444-65535")
        gsub(/%GameFilterUDP%/, "1024-19293,19345-49999,50101-65535")
      } else {
        gsub(/%GameFilterTCP%/, "")
        gsub(/%GameFilterUDP%/, "")
      }
      if ($0 ~ /--lua-init=@"%LUA%blobs\.lua"/) next
      if ($0 ~ /--lua-init=@"%LUA%zapret-lib\.lua"/) next
      if ($0 ~ /--lua-init=@"%LUA%zapret-antidpi\.lua"/) next
      gsub(/%BIN%/, "/opt/zapret2/files/fake/")
      gsub(/%LISTS%list-google\.txt/, "/opt/zapret2/ipset/zapret-hosts-google.txt")
      gsub(/%LISTS%list-general\.txt/, "/opt/zapret2/ipset/zapret-hosts-user.txt")
      gsub(/%LISTS%list-exclude\.txt/, "/opt/zapret2/ipset/zapret-hosts-user-exclude.txt")
      gsub(/%LISTS%ipset-exclude\.txt/, "/opt/zapret2/ipset/zapret-ip-exclude.txt")
      gsub(/--ipset="?%LISTS%ipset-all\.txt"?/, "--ipset=/opt/zapret2/ipset/cust4.txt --ipset=/opt/zapret2/ipset/zapret-ip-user.txt")
      gsub(/%LISTS%ipset-all\.txt/, "/opt/zapret2/ipset/cust4.txt")
      gsub(/%LISTS%list-general-user\.txt/, "/opt/zapret2/ipset/cust1.txt")
      gsub(/%LISTS%list-exclude-user\.txt/, "/opt/zapret2/ipset/cust2.txt")
      gsub(/%LISTS%ipset-exclude-user\.txt/, "/opt/zapret2/ipset/zapret-ip-user-exclude.txt")
      gsub(/%LISTS%/, "/opt/zapret2/ipset/")
      gsub(/%LUA%/, "/opt/zapret2/lua/")
      while (match($0, /--name="[^"]*"/)) {
        s = substr($0, RSTART, RLENGTH)
        gsub(/"/, "", s)
        gsub(/ /, "_", s)
        $0 = substr($0, 1, RSTART-1) s substr($0, RSTART+RLENGTH)
      }
      gsub(/"/, "")
      gsub(/^[[:space:]]+|[[:space:]]+$/, "")
      if ($0 == "--new") {
        if (pending_new != "") printf "%s ", pending_new
        pending_new = "--new"
        next
      }
      if ($0 != "") {
        if (pending_new != "") { printf "%s ", pending_new; pending_new = "" }
        printf "%s ", $0
      }
    }
  ' "$tmp_bat" > "$raw_opt"

  local body_opt
  body_opt=$(tr -d '\n' < "$raw_opt" | sed 's/  */ /g; s/^ //; s/ $//')
  [ -n "$body_opt" ] || return 1
  case "$body_opt" in *--wf-*|*winws*.exe*|*%[A-Za-z]*%*|*/opt/etc/*|*--fastpath-workaround*) return 1 ;; esac
  printf '%s\n' "$body_opt"
}

# Применение скачанного Flowseal .bat к UCI zapret2
# _zapret2_apply_flowseal_bat <tmp_bat> <tmp_blobs> <gf_on:0|1> [quiet:0|1]
_zapret2_apply_flowseal_bat() {
  local tmp_bat="$1" tmp_blobs="$2" gf_on="${3:-0}" quiet="${4:-0}"
  local gf_tcp="" gf_udp=""
  if [ "$gf_on" -eq 1 ]; then
    gf_tcp="1024-65535"
    gf_udp="1024-65535"
  fi

  local tcp_ports udp_ports
  tcp_ports=$(sed -n 's/.*--wf-tcp-out=\([^ ]*\).*/\1/p' "$tmp_bat" | head -1 | tr -d '\r' | \
    sed -e "s|%GameFilterTCP%|${gf_tcp}|g" -e 's/["^]//g' -e 's/,,*/,/g' -e 's/^,//; s/,$//')
  udp_ports=$(sed -n 's/.*--wf-udp-out=\([^ ]*\).*/\1/p' "$tmp_bat" | head -1 | tr -d '\r' | \
    sed -e "s|%GameFilterUDP%|${gf_udp}|g" -e 's/["^]//g' -e 's/,,*/,/g' -e 's/^,//; s/,$//')
  [ -z "$tcp_ports" ] && tcp_ports="80,443,2053,2083,2087,2096,8443"
  [ -z "$udp_ports" ] && udp_ports="443,19294-19344,50000-50100"

  local body_opt raw_opt="$MENU_TMPDIR/flowseal_opt.txt"
  if ! body_opt=$(flowseal_options "$tmp_bat" "$gf_on" "$raw_opt"); then
    rm -f "$raw_opt" 2>/dev/null || true
    error "Неподдерживаемые параметры Flowseal для OpenWrt."
    return 1
  fi
  rm -f "$raw_opt" 2>/dev/null || true
  local blob_args="" bname bfile fake_dir="/opt/zapret2/files/fake" list_dir="/opt/zapret2/ipset"
  mkdir -p "$fake_dir" "$list_dir"
  local used_blobs
  used_blobs=$(printf '%s' "$body_opt" | grep -oE '(blob|seqovl_pattern)=[a-zA-Z0-9_-]+' | cut -d= -f2 | sort -u)
  for bname in $used_blobs; do
    case "$bname" in 0x*) continue ;; esac
    bfile=$(awk -F'"' -v k="$bname" '$0 ~ "^[[:space:]]*" k "[[:space:]]*=" {print $2; exit}' "$tmp_blobs" 2>/dev/null)
    bfile=$(_safe_filename "$bfile") || continue
    if [ -n "$bfile" ]; then
      if [ ! -s "${fake_dir}/${bfile}" ]; then
        [ "$quiet" -eq 0 ] && info "Загрузка blob: ${bfile}"
        download_file "${FLOWSEAL_RAW}/bin/${bfile}" "${fake_dir}/${bfile}" 2>/dev/null || {
          [ "$quiet" -eq 0 ] && warn "Не удалось скачать ${bfile}"
        }
      fi
      [ -s "${fake_dir}/${bfile}" ] && blob_args="${blob_args} --blob=${bname}:@${fake_dir}/${bfile}"
    fi
  done

  local used_lists lpath lname src_flowseal
  used_lists=$(printf '%s' "$body_opt" | grep -oE '/opt/zapret2/ipset/[^[:space:]]+\.txt' | sort -u)
  for lpath in $used_lists; do
    case "$lpath" in
      /opt/zapret2/ipset/*/*|*..*) continue ;;
      /opt/zapret2/ipset/*.txt) ;;
      *) continue ;;
    esac
    lname=$(basename "$lpath")
    lname=$(_safe_filename "$lname") || continue
    if [ ! -s "$lpath" ]; then
      case "$lname" in
        zapret-hosts-google.txt)       src_flowseal="list-google.txt" ;;
        zapret-hosts-user.txt)         src_flowseal="list-general.txt" ;;
        zapret-hosts-user-exclude.txt) src_flowseal="list-exclude.txt" ;;
        zapret-ip-exclude.txt)         src_flowseal="ipset-exclude.txt" ;;
        cust4.txt)                     src_flowseal="ipset-all.txt" ;;
        cust1.txt|cust2.txt|zapret-ip-user.txt|zapret-ip-user-exclude.txt|*-user.txt)
          : > "$lpath"; continue ;;
        *) src_flowseal="$lname" ;;
      esac
      [ "$quiet" -eq 0 ] && info "Загрузка списка: ${src_flowseal} → ${lname}"
      download_file "${FLOWSEAL_RAW}/lists/${src_flowseal}" "$lpath" 2>/dev/null || {
        [ "$quiet" -eq 0 ] && warn "Не удалось скачать ${src_flowseal}"
        [ -f "$lpath" ] || : > "$lpath"
      }
    fi
  done

  if [ "$gf_on" -eq 1 ]; then
    local c4_lines=0
    [ -f "${list_dir}/cust4.txt" ] && c4_lines=$(wc -l < "${list_dir}/cust4.txt" 2>/dev/null || echo 0)
    if [ "$quiet" -eq 0 ] || [ "$c4_lines" -lt 100 ]; then
      [ "$quiet" -eq 0 ] && info "Game Filter включён: загрузка полного ipset-service.txt → cust4.txt (Custom file #4)..."
      [ "$quiet" -eq 0 ] && backup_file "${list_dir}/cust4.txt"
      download_file "${FLOWSEAL_RAW}/.service/ipset-service.txt" "${list_dir}/cust4.txt" 2>/dev/null || {
        [ "$quiet" -eq 0 ] && warn "Не удалось скачать ipset-service.txt"
      }
    fi
  fi

  local final_opt="${blob_args# } ${body_opt}"
  final_opt=$(printf '%s' "$final_opt" | sed 's/^ //; s/ $//')
  case "$final_opt" in
    *quic_upgrade*)
      mkdir -p /opt/zapret2/lua
      [ -s /opt/zapret2/lua/quic-upgrade.lua ] || { download_file "${OPENWRT_RAW_BASE}/quic-upgrade.lua" /opt/zapret2/lua/quic-upgrade.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/quic-upgrade.lua || true; }
      if [ ! -s /opt/zapret2/lua/quic-upgrade.lua ]; then
        [ "$quiet" -eq 0 ] && error "Не удалось скачать quic-upgrade.lua (нужен для стратегии)"
        return 1
      fi
      case "$final_opt" in
        *quic-upgrade.lua*) ;;
        *) final_opt="--lua-init=@/opt/zapret2/lua/quic-upgrade.lua ${final_opt}" ;;
      esac
      ;;
  esac
  case "$final_opt" in
    *wssize_compensate*|*wssize_first_retry*)
      mkdir -p /opt/zapret2/lua
      [ -s /opt/zapret2/lua/wssize-compensate.lua ] || { download_file "${OPENWRT_RAW_BASE}/wssize-compensate.lua" /opt/zapret2/lua/wssize-compensate.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/wssize-compensate.lua || true; }
      [ -s /opt/zapret2/lua/wssize-retry.lua ] || { download_file "${OPENWRT_RAW_BASE}/wssize-retry.lua" /opt/zapret2/lua/wssize-retry.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/wssize-retry.lua || true; }
      case "$final_opt" in
        *wssize_compensate*)
          if [ ! -s /opt/zapret2/lua/wssize-compensate.lua ]; then
            [ "$quiet" -eq 0 ] && error "Не удалось скачать wssize-compensate.lua"
            return 1
          fi
          case "$final_opt" in
            *wssize-compensate.lua*) ;;
            *) final_opt="--lua-init=@/opt/zapret2/lua/wssize-compensate.lua ${final_opt}" ;;
          esac
          ;;
      esac
      case "$final_opt" in
        *wssize_first_retry*)
          if [ ! -s /opt/zapret2/lua/wssize-retry.lua ]; then
            [ "$quiet" -eq 0 ] && error "Не удалось скачать wssize-retry.lua"
            return 1
          fi
          case "$final_opt" in
            *wssize-retry.lua*) ;;
            *) final_opt="--lua-init=@/opt/zapret2/lua/wssize-retry.lua ${final_opt}" ;;
          esac
          case "$final_opt" in
            *--ipcache-hostname*) ;;
            *) final_opt="--ipcache-hostname ${final_opt}" ;;
          esac
          ;;
      esac
      ;;
  esac

  local keepalive=0
  case "$final_opt" in *wssize_compensate*|*wssize_fixer*) keepalive=443 ;; esac
  checked_z2 "$final_opt" "$keepalive" "$quiet" "$tcp_ports" "$udp_ports" || return $?
  if [ "$quiet" -eq 0 ]; then
    rm -f "${MENU_DIR}/z2_yt_orig.opt" "${MENU_DIR}/z2_yt_mode" "${MENU_DIR}/z2_yt_observe" "${MENU_DIR}/z2_yt_watchdog"
  fi
  return 0
}

zapret2_select_flowseal_strategy() {
  zapret2_is_installed || { error "Сначала установите zapret2 (пункт 1)."; return 1; }
  command -v uci >/dev/null 2>&1 || { error "Команда uci не найдена."; return 1; }

  info "Получение списка стратегий Flowseal/zapret-discord-youtube..."
  local bat_list_file="${MENU_TMPDIR}/flowseal_bats.txt"
  _zapret2_fetch_bat_list "$bat_list_file"

  echo
  printf '%s\n' "${BOLD}── Стратегии Flowseal (Windows → OpenWrt zapret2) ──${NC}"
  local i=0 line map_file="${MENU_TMPDIR}/flowseal_map.txt"
  : > "$map_file"
  while IFS= read -r line || [ -n "$line" ]; do
    [ -z "$line" ] && continue
    i=$((i + 1))
    printf '%d|%s\n' "$i" "$line" >> "$map_file"
    printf "  %2d) %s\n" "$i" "$line"
  done < "$bat_list_file"
  echo "   0) ${LBL_BACK}"
  read_menu "${LBL_PROMPT}" || return 0
  [ "${CHOICE:-0}" = "0" ] || [ "${CHOICE:-0}" = "00" ] && return 0

  local picked enc_name tmp_bat="${MENU_TMPDIR}/flowseal.bat"
  picked=$(awk -F'|' -v n="$CHOICE" '$1 == n {print $2; exit}' "$map_file")
  [ -z "$picked" ] && { warn "Неверный выбор."; return 1; }

  enc_name=$(_z2_url_encode_name "$picked")
  info "Скачивание ${picked}..."
  if ! download_file "${FLOWSEAL_RAW}/${enc_name}" "$tmp_bat"; then
    error "Не удалось скачать ${picked}."
    return 1
  fi
  tr -d '\r' < "$tmp_bat" > "${tmp_bat}.lf" && mv -f "${tmp_bat}.lf" "$tmp_bat"

  local gf_on=0
  confirm_no "Включить Game Filter (порты 1024-65535)?" && gf_on=1

  local tmp_blobs="${MENU_TMPDIR}/flowseal_blobs.lua"
  download_file "${FLOWSEAL_RAW}/lua/blobs.lua" "$tmp_blobs" 2>/dev/null || : > "$tmp_blobs"

  _zapret2_apply_flowseal_bat "$tmp_bat" "$tmp_blobs" "$gf_on" 0
  local rc=$?
  if [ "$rc" -eq 0 ]; then
    info "Стратегия ${picked} адаптирована и применена в zapret2!"
  elif [ "$rc" -eq 3 ]; then
    return 0
  else
    error "Стратегия $picked не применена. См. сообщения выше."
    return 1
  fi
}

zapret2_edit_lists() {
  local ldir="/opt/zapret2/ipset" target="" tname="" q matches cnt rc
  while :; do
    echo
    printf '%s\n' "${BOLD}── Редактор списков zapret2 (${ldir}) ──${NC}"
    echo "  1) Домены (zapret-hosts-user.txt)"
    echo "  2) Исключения доменов (zapret-hosts-user-exclude.txt)"
    echo "  3) Ручные IP (zapret-ip-user.txt)"
    echo "  4) Исключения IP (zapret-ip-exclude.txt)"
    echo "  5) Общий IPSet Flowseal (cust4.txt)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1) tname="zapret-hosts-user.txt" ;;
      2) tname="zapret-hosts-user-exclude.txt" ;;
      3) tname="zapret-ip-user.txt" ;;
      4) tname="zapret-ip-exclude.txt" ;;
      5) tname="cust4.txt" ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; continue ;;
    esac
    target="${ldir}/${tname}"
    [ -f "$target" ] || : > "$target"

    while :; do
      cnt=$(wc -l < "$target" 2>/dev/null | tr -d ' ')
      echo
      printf '%s\n' "${BOLD}── ${tname} (строк: ${cnt:-0}) ──${NC}"
      echo "  1) Найти запись"
      echo "  2) Добавить домен / IP"
      echo "  3) Удалить домен / IP"
      echo "  4) Показать содержимое файла"
      echo "  5) Открыть в редакторе nano"
      echo "  0) Назад к выбору файла"
      read_menu "${LBL_PROMPT}" || break
      case "$CHOICE" in
        1)
          read_menu "Поиск (подстрока): " || continue
          [ -z "$CHOICE" ] && continue
          grep -nF -- "$CHOICE" "$target" 2>/dev/null | head -n 30 || warn "Ничего не найдено."
          pause
          ;;
        2)
          read_menu "Введите домен или IP/подсеть: " || continue
          q=$(printf '%s' "$CHOICE" | tr -d ' \t\r')
          [ -z "$q" ] && continue
          if grep -Fxq -- "$q" "$target" 2>/dev/null; then
            warn "Запись '${q}' уже есть в ${tname}."
          else
            printf '%s\n' "$q" >> "$target"
            info "Добавлено: ${q} → ${tname}"
            [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
          fi
          pause
          ;;
        3)
          read_menu "Удалить (точное значение или подстрока): " || continue
          q=$(printf '%s' "$CHOICE" | tr -d ' \t\r')
          [ -z "$q" ] && continue
          matches=$(grep -F -- "$q" "$target" 2>/dev/null | head -n 20)
          if [ -z "$matches" ]; then
            warn "Совпадений не найдено."
          else
            echo "Найденные строки:"
            printf '%s\n' "$matches" | sed 's/^/  /'
            if confirm_no "Удалить все строки, содержащие '${q}'?"; then
              backup_file "$target"
              grep -Fv -- "$q" "$target" > "${MENU_TMPDIR}/list_edit.tmp"
              rc=$?
              if [ "$rc" -le 1 ]; then
                mv -f "${MENU_TMPDIR}/list_edit.tmp" "$target"
                info "Удалено. Перезапуск zapret2..."
                [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
              else
                rm -f "${MENU_TMPDIR}/list_edit.tmp" 2>/dev/null || true
                error "Ошибка обновления файла ${tname}."
              fi
            fi
          fi
          pause
          ;;
        4)
          if [ "${cnt:-0}" -le 200 ]; then
            awk '{printf "%4d: %s\n", NR, $0}' "$target" 2>/dev/null
            pause
          elif command -v less >/dev/null 2>&1; then
            info "Просмотр в less (листать: стрелки/Пробел, выход: q)..."
            sleep 1
            if [ -c /dev/tty ]; then
              less "$target" </dev/tty
            else
              less "$target"
            fi
          elif command -v more >/dev/null 2>&1; then
            if [ -c /dev/tty ]; then
              more "$target" </dev/tty
            else
              more "$target"
            fi
          else
            awk '{printf "%4d: %s\n", NR, $0}' "$target" 2>/dev/null
            pause
          fi
          ;;
        5)
          if ! command -v nano >/dev/null 2>&1; then
            warn "Редактор nano не установлен."
            if confirm_yes "Установить nano (${PKG_MGR})?"; then
              pkg_update || true
              pkg_install nano || { error "Не удалось установить nano."; pause; continue; }
            else
              continue
            fi
          fi
          backup_file "$target"
          if [ -c /dev/tty ]; then
            nano "$target" </dev/tty
          else
            nano "$target"
          fi
          if confirm_yes "Перезапустить zapret2 для применения изменений?"; then
            [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart && info "zapret2 перезапущен"
          fi
          pause
          ;;
        0|00|"") break ;;
        *) warn "Неверный выбор." ;;
      esac
    done
  done
}
