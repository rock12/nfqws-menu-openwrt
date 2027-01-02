
# ---------------------------------------------------------------------------
# 2. Стратегии (скачивание из rndnaame/nfqws-menu + адаптация путей под OpenWrt)
# ---------------------------------------------------------------------------
REPO_SHA256SUMS_CACHE="${CACHE_DIR}/repo_SHA256SUMS"
ensure_repo_sha256sums() {
  local now mtime age=99999
  if [ -f "$REPO_SHA256SUMS_CACHE" ] && [ -s "$REPO_SHA256SUMS_CACHE" ]; then
    now=$(date +%s 2>/dev/null || echo 0)
    mtime=$(date -r "$REPO_SHA256SUMS_CACHE" +%s 2>/dev/null || echo 0)
    case "$now" in ''|*[!0-9]*) now=0 ;; esac
    case "$mtime" in ''|*[!0-9]*) mtime=0 ;; esac
    if [ "$now" -gt 0 ] && [ "$mtime" -gt 0 ]; then
      age=$((now - mtime))
      [ "$age" -ge 0 ] && [ "$age" -lt 3600 ] && return 0
    fi
  fi
  download_file "${RAW_BASE}/SHA256SUMS" "$REPO_SHA256SUMS_CACHE"
}

list_strategies() {
  local ver="$1" dir res=""
  dir="strategies/nfqws${ver}"
  if ensure_repo_sha256sums; then
    res=$(awk -v d="$dir/" '
      {
        sub(/\r$/, "")
        f = $2
        sub(/^\*/, "", f)
        if (f ~ ("^" d "[^/]+\\.conf$")) {
          sub("^" d, "", f)
          print f
        }
      }
    ' "$REPO_SHA256SUMS_CACHE" | sort)
  fi
  if [ -z "$res" ]; then
    res=$(fetch_url "${API_BASE}/contents/${dir}?ref=${BRANCH}" | \
      grep -oE '"name"[[:space:]]*:[[:space:]]*"[^"]+\.conf"' | \
      sed 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' | sort)
  fi
  if [ -z "$res" ] && [ -d "${STRAT_CACHE_DIR}/nfqws${ver}" ]; then
    local f
    res=$(for f in "${STRAT_CACHE_DIR}/nfqws${ver}"/*.conf; do [ -f "$f" ] && basename "$f"; done | sort)
  fi
  printf '%s\n' "$res"
}

detect_isp_interface() {
  local iface=""
  if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
    local wan
    wan=$(ubus call network.interface.wan status 2>/dev/null)
    [ -z "$wan" ] || iface=$(jsonfilter -s "$wan" -e '@.l3_device' 2>/dev/null)
  fi
  if [ -z "$iface" ] && command -v ip >/dev/null 2>&1; then
    iface=$(ip route 2>/dev/null | awk '/^default/ {for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')
  fi
  if [ -z "$iface" ]; then
    iface=$(route -n 2>/dev/null | awk '/^0\.0\.0\.0/ {print $8; exit}')
  fi
  if [ -z "$iface" ] && command -v uci >/dev/null 2>&1; then
    iface=$(uci get network.wan.device 2>/dev/null || uci get network.wan.ifname 2>/dev/null || echo "")
  fi
  echo "$iface"
}

iface_has_global_ipv6() {
  local ifaces="$1" iface
  [ -z "$ifaces" ] && return 1
  for iface in $ifaces; do
    [ -z "$iface" ] && continue
    if ip -6 addr show dev "$iface" scope global 2>/dev/null | grep -qE 'inet6[[:space:]]+[0-9a-fA-F]'; then
      return 0
    fi
  done
  return 1
}

set_conf_var() {
  local conf="$1" key="$2" val="$3" quoted="${4:-1}" line tmp
  [ -f "$conf" ] || return 1
  if [ "$quoted" = "1" ]; then
    line="${key}=\"${val}\""
  else
    line="${key}=${val}"
  fi
  tmp="${MENU_TMPDIR}/conf.new.$$"
  if grep -qE "^${key}=" "$conf" 2>/dev/null; then
    NFQWS_KEY="$key" NFQWS_LINE="$line" awk '
      BEGIN { k = ENVIRON["NFQWS_KEY"] "="; l = ENVIRON["NFQWS_LINE"]; done = 0 }
      !done && index($0, k) == 1 { print l; done = 1; next }
      { print }
    ' "$conf" > "$tmp"
  else
    { printf '%s\n' "$line"; cat "$conf"; } > "$tmp"
  fi
  if [ $? -eq 0 ] && [ -s "$tmp" ]; then
    mv -f "$tmp" "$conf" 2>/dev/null || { cp -f "$tmp" "$conf" 2>/dev/null && rm -f "$tmp" 2>/dev/null; }
  else
    rm -f "$tmp" 2>/dev/null || true
    return 1
  fi
}

fix_isp_interface() {
  local conf="$1" preferred="${2:-}" detected current ipv6_val chosen iface_for_v6
  detected=$(detect_isp_interface)
  if [ -z "$detected" ]; then
    warn "Не удалось определить интерфейс провайдера (default route)."
    return 1
  fi
  if [ -n "$preferred" ]; then
    current=$(printf '%s' "$preferred" | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  else
    current=$(grep -E '^ISP_INTERFACE=' "$conf" 2>/dev/null | head -1 | cut -d= -f2- | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  fi

  info "Интерфейс провайдера (default route): ${GREEN}${detected}${NC}"
  chosen="$detected"
  if [ -n "$current" ] && [ "$current" != "$detected" ]; then
    info "В старом конфиге было: ISP_INTERFACE=\"${YELLOW}${current}${NC}\""
    if ! confirm_yes "Установить ISP_INTERFACE=\"${detected}\"?"; then
      chosen="$current"
    fi
  fi
  set_conf_var "$conf" "ISP_INTERFACE" "$chosen" 1
  info "ISP_INTERFACE=\"$chosen\" записан в $conf"

  iface_for_v6="${chosen:-$detected}"
  if iface_has_global_ipv6 "$iface_for_v6"; then
    ipv6_val=1
    info "Найден глобальный IPv6 на $iface_for_v6 → IPV6_ENABLED=1"
  else
    ipv6_val=0
    info "Глобальный IPv6 на $iface_for_v6 не найден → IPV6_ENABLED=0"
  fi
  set_conf_var "$conf" "IPV6_ENABLED" "$ipv6_val" 0
}

# Адаптация путей Entware -> OpenWrt в скачанном .conf
adapt_conf_paths_openwrt() {
  local conf="$1"
  sed -i \
    -e 's|/opt/etc/nfqws2/|/etc/nfqws2/|g' \
    -e 's|/opt/etc/nfqws/|/etc/nfqws/|g' \
    -e 's|/opt/var/log/|/var/log/|g' \
    "$conf"
}

# Read the configuration as data. Never source a downloaded file to inspect it.
validate_openwrt_strategy() {
  local f="$1" v="$2"
  sh -n "$f" || return 1
  awk -v v="$v" '
    function bad() {print "OpenWrt: incompatible " key " (line " NR ")"; fail=1; exit 1}
    !quoted && /^[[:space:]]*(#|$)/ {next}
    {
      if ($0 ~ /\/opt\/(etc|var|bin|sbin)\// || $0 ~ /[$][(]|`/) bad()
      if (!quoted) {
        if (!match($0,/^[A-Z][A-Z_0-9]*=/)) bad()
        key=substr($0,1,RLENGTH-1)
        if (key !~ /^(NFQWS_(BASE_ARGS|EXTRA_ARGS|ARGS(_(CUSTOM|QUIC|UDP|IPSET))?)|ISP_INTERFACE|IPV6_ENABLED|NFQUEUE_NUM|CONFIG_VERSION|MODE_(LIST|ALL|AUTO)|USER|POLICY_(NAME|EXCLUDE)|LOG_(LEVEL|DEBUG_PATH)|TCP_PORTS|UDP_PORTS|FLOWSEAL_IPSET_ARGS|ARGS_BLOCK16)$/) bad()
        if (++seen[key]>1) bad()
        $0=substr($0,RLENGTH+1)
        if (key=="CONFIG_VERSION" && $0!=(v==1?8:1)) bad()
        if (key=="IPV6_ENABLED" && $0 !~ /^[01]$/) bad()
        if (key ~ /^(UDP|TCP)_PORTS$/ && split($0,ports,/[,:]/)>15) bad()
        if ($0 ~ /^"/) {quoted=1; sub(/^"/,"")}
        else if ($0 !~ /^[a-zA-Z0-9_.,:-]*$/) bad()
      }
      if (v==2 && key ~ /^NFQWS_/ && key!="NFQWS_ARGS_CUSTOM" && /--new/) bad()
      if (quoted && /"/) {
        if (!sub(/"[[:space:]]*$/,"") || /"/) bad()
        quoted=0
      }
    }
    END {if (fail || quoted || !seen["CONFIG_VERSION"] || !seen["NFQWS_ARGS"] || !seen["ISP_INTERFACE"]) exit 1}
  ' "$f"
}

load_strategy() {
  local v="$1" name="$2" out="$3" cache path expected got
  _safe_filename "$name" >/dev/null || return 1
  path="strategies/nfqws$v/$name"
  cache="$STRAT_CACHE_DIR/nfqws$v/$name"
  expected=$(awk -v path="$path" '{sub(/\r$/, ""); f=$2; sub(/^\*/, "", f); if (f==path) {print $1; exit}}' "$REPO_SHA256SUMS_CACHE" 2>/dev/null)
  [ -n "$expected" ] || { error "Нет SHA256 для $name. Обновите каталог (99 → 3)."; return 1; }
  if [ -f "$cache" ] && [ "$(file_sha256 "$cache")" = "$expected" ]; then
    cp "$cache" "$out" || return 1
  else
    download_file "$RAW_BASE/$path" "$out" || return 1
  fi
  got=$(file_sha256 "$out")
  [ "$got" = "$expected" ] || { error "SHA256 не совпадает: $name"; return 1; }
  tr -d '\r' < "$out" > "$out.lf" && adapt_conf_paths_openwrt "$out.lf" &&
    validate_openwrt_strategy "$out.lf" "$v" || { rm -f "$out.lf" 2>/dev/null || true; return 1; }
  if [ ! -f "$cache" ] || [ "$(file_sha256 "$cache")" != "$got" ]; then
    mkdir -p "$(dirname "$cache")" && atomic_copy "$out" "$cache" 600 || warn "Кэш не записан."
  fi
  mv -f "$out.lf" "$out"
}

keep_openwrt_settings() {
  local old="$1" new="$2" key val
  [ -f "$old" ] || return 0
  for key in IPV6_ENABLED NFQUEUE_NUM LOG_LEVEL POLICY_EXCLUDE; do
    val=$(sed -n "s/^$key=//p" "$old" | head -1 | tr -d '"\r')
    case "$val" in ''|*[!0-9]*) continue ;; esac
    case "$key:$val" in IPV6_ENABLED:[01]|POLICY_EXCLUDE:[01]|NFQUEUE_NUM:*|LOG_LEVEL:*) ;; *) continue ;; esac
    set_conf_var "$new" "$key" "$val" 0 || return 1
  done
  return 0
}
sync_blobs_and_lua_for_conf() {
  local conf="$1" ver="$2" bdir ldir lua_dir
  bdir=$(nfqws_blobs_dir "$ver")
  ldir=$(nfqws_lists_dir "$ver")
  lua_dir="/etc/nfqws2/lua"
  mkdir -p "$bdir" "$ldir" /var/log 2>/dev/null || true
  [ "$ver" = "2" ] && mkdir -p "$lua_dir" 2>/dev/null || true

  ensure_blobs_sha256sums || true

  # Извлекаем пути .bin из конфига
  local bins bname bpath exp_sha cur_sha
  bins=$(grep -oE '/etc/nfqws2?/[^"[:space:]]+\.bin' "$conf" 2>/dev/null | sort -u)
  for bpath in $bins; do
    bname=$(basename "$bpath")
    exp_sha=$(blob_expected_sha256 "$bname" 2>/dev/null || true)
    if [ -f "$bpath" ] && [ -s "$bpath" ]; then
      if [ -n "$exp_sha" ]; then
        cur_sha=$(file_sha256 "$bpath" 2>/dev/null || true)
        [ "$cur_sha" = "$exp_sha" ] && continue
        warn "Хеш blob не совпал: $bname — перекачиваем..."
      else
        continue
      fi
    fi
    info "Загрузка blob: $bname"
    local candidate="$MENU_TMPDIR/blob.new"
    if ! download_file "$RAW_BASE/strategies/blobs/$bname" "$candidate" ||
       [ -z "$exp_sha" ] || [ "$(file_sha256 "$candidate")" != "$exp_sha" ] ||
       ! atomic_copy "$candidate" "$bpath" 644; then
      error "Не удалось проверить или записать $bname."
      return 1
    fi
  done

  # Извлекаем пути .lua для nfqws2
  if [ "$ver" = "2" ]; then
    local luas lpath lname
    luas=$(grep -oE '/etc/nfqws2/lua/[^"[:space:]]+\.lua' "$conf" 2>/dev/null | sort -u)
    for lpath in $luas; do
      lname=$(basename "$lpath")
      if [ ! -s "$lpath" ]; then
        info "Загрузка Lua: $lname"
        case "$lname" in
          quic-upgrade.lua|tls-watchdog.lua|yt-cdn-observe.lua|wssize-compensate.lua|wssize-retry.lua)
            download_file "${OPENWRT_RAW_BASE}/${lname}" "$lpath" || download_file "$RAW_BASE/strategies/lua/$lname" "$lpath" || return 1
            ;;
          *)
            download_file "$RAW_BASE/strategies/lua/$lname" "$lpath" || return 1
            ;;
        esac
      fi
    done
  fi

  # Все .list файлы, упомянутые в конфиге + базовые списки
  local lists_in_conf lfp lfn lst
  lists_in_conf=$(grep -oE '/etc/nfqws2?/[^"[:space:]]+\.list' "$conf" 2>/dev/null | sort -u)
  for lfp in $lists_in_conf; do
    lfn=$(basename "$lfp")
    lfn=$(_safe_filename "$lfn") || continue
    case "$lfn" in
      auto.list|user.list|exclude.list)
        [ -f "$lfp" ] || : > "$lfp"
        ;;
      *)
        if [ ! -s "$lfp" ]; then
          info "Загрузка списка: $lfn"
          download_file "${RAW_BASE}/strategies/lists/${lfn}" "$lfp" 2>/dev/null || {
            warn "Не удалось скачать ${lfn}"
            return 1
          }
        fi
        ;;
    esac
  done

  for lst in user.list exclude.list ipset.list ipset_exclude.list google.list auto.list; do
    case "$lst" in
      auto.list|user.list|exclude.list)
        [ -f "${ldir}/${lst}" ] || : > "${ldir}/${lst}"
        ;;
      *)
        if [ ! -s "${ldir}/${lst}" ]; then
          download_file "${RAW_BASE}/strategies/lists/${lst}" "${ldir}/${lst}" 2>/dev/null || {
            warn "Не удалось скачать ${lst}"
            [ -f "${ldir}/${lst}" ] || : > "${ldir}/${lst}"
          }
        fi
        ;;
    esac
  done
}

restore_backup_menu() {
  local conf="$1" ver="$2" init_s
  init_s=$(nfqws_init_path "$ver")
  local baks="" i=0 f
  for f in $(ls -1t "${conf}.bak."* 2>/dev/null); do
    i=$((i + 1))
    baks="${baks}${i}|${f}
"
    printf "  %2d) %s\n" "$i" "$(basename "$f")"
  done
  if [ "$i" -eq 0 ]; then
    warn "Бэкапы для $conf не найдены."
    return 1
  fi
  echo "   0) ${LBL_BACK}"
  read_menu "Номер бэкапа: " || return 1
  [ "${CHOICE:-0}" = "0" ] || [ "${CHOICE:-0}" = "00" ] && return 0
  local picked
  picked=$(printf '%s' "$baks" | awk -F'|' -v n="$CHOICE" '$1 == n {print $2; exit}')
  if [ -z "$picked" ] || [ ! -f "$picked" ]; then
    warn "Неверный номер."
    return 1
  fi
  cp -f "$picked" "$conf"
  info "Восстановлено из $picked"
  service_restart "$init_s"
}

flowseal_nfqws1_options() {
  local tmp_bat="$1" tmp_blobs="$2" gf_on="${3:-0}"
  local raw_opt="${MENU_TMPDIR}/fs1_raw.txt" body
  if ! body=$(flowseal_options "$tmp_bat" "$gf_on" "$raw_opt"); then
    rm -f "$raw_opt" 2>/dev/null || true
    return 1
  fi
  rm -f "$raw_opt" 2>/dev/null || true
  body=$(printf '%s' "$body" | sed \
    -e 's|/opt/zapret2/files/fake/|/etc/nfqws/blobs/|g' \
    -e 's|/opt/zapret2/ipset/zapret-hosts-google\.txt|/etc/nfqws/lists/list-google.txt|g' \
    -e 's|/opt/zapret2/ipset/zapret-hosts-user\.txt|/etc/nfqws/lists/list-general.txt|g' \
    -e 's|/opt/zapret2/ipset/zapret-hosts-user-exclude\.txt|/etc/nfqws/lists/list-exclude.txt|g' \
    -e 's|/opt/zapret2/ipset/zapret-ip-exclude\.txt|/etc/nfqws/lists/ipset-exclude.txt|g' \
    -e 's|--ipset=/opt/zapret2/ipset/cust4\.txt --ipset=/opt/zapret2/ipset/zapret-ip-user\.txt|--ipset=/etc/nfqws/lists/ipset-all.txt|g' \
    -e 's|/opt/zapret2/ipset/cust4\.txt|/etc/nfqws/lists/ipset-service.txt|g' \
    -e 's|/opt/zapret2/ipset/cust1\.txt|/etc/nfqws/lists/list-general-user.txt|g' \
    -e 's|/opt/zapret2/ipset/cust2\.txt|/etc/nfqws/lists/list-exclude-user.txt|g' \
    -e 's|/opt/zapret2/ipset/zapret-ip-user-exclude\.txt|/etc/nfqws/lists/ipset-exclude-user.txt|g' \
    -e 's|/opt/zapret2/ipset/zapret-ip-user\.txt|/etc/nfqws/lists/ipset-all.txt|g' \
    -e 's|/opt/zapret2/ipset/|/etc/nfqws/lists/|g')

  printf '%s\n' "$body" | awk -v bfile="$tmp_blobs" '
    function add_fool(f) {
      if (index("," fooling ",", "," f ",") == 0)
        fooling = (fooling == "" ? f : fooling "," f)
    }
    function add_act(a) {
      if (a == "drop" || a == "circular" || a == "tls_watchdog" || a == "yt_cdn_observe" || a == "wssize" || a == "wssize_fixer" || a == "wssize_compensate" || a == "wssize_first_retry") return
      if (index("," acts ",", "," a ",") == 0)
        acts = (acts == "" ? a : acts "," a)
    }
    function reset_prof() {
      acts = ""; fooling = ""; out = ""; ttl = ""; drop_ttl = 0
      is_udp = 0; is_http = 0; is_tls = 0; is_disc = 0
    }
    function flush_prof() {
      if (template_name != "") {
        if (out == "" || length(out)>8192) exit 1
        templates[template_name] = out
        template_name = ""
        reset_prof()
        return
      }
      if (acts != "") out = out " --dpi-desync=" acts
      if (fooling != "") out = out " --dpi-desync-fooling=" fooling
      if (ttl != "") out = out " --dpi-desync-ttl=" ttl
      else if (drop_ttl) out = out " --dpi-desync-ttl=1"
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", out)
      if (out != "") {
        if (printed++) printf " --new "
        else if (globals!="") printf "%s ", globals
        printf "%s", out
      }
      reset_prof()
    }
    BEGIN {
      if (bfile != "") {
        while ((getline line < bfile) > 0) {
          if (match(line, /^[[:space:]]*[a-zA-Z0-9_-]+[[:space:]]*=[[:space:]]*"[^"]+"/)) {
            k = line; sub(/[[:space:]]*=.*/, "", k); gsub(/^[[:space:]]+/, "", k)
            v = line; sub(/^[^"]*"/, "", v); sub(/".*$/, "", v)
            blobs[k] = "/etc/nfqws/blobs/" v
          }
        }
        close(bfile)
      }
      reset_prof()
    }
    {
      for (i = 1; i <= NF; i++) {
        t = $i
        if (t == "--new") {
          flush_prof()
          continue
        }
        # Expand only named sets of list exclusions, in definition order.
        if (!printed && out=="" && template_name=="" && t ~ /^--ipcache-(hostname|lifetime)=[0-9]+$/) {
          globals=(globals=="" ? t : globals " " t)
          continue
        }
        if (t ~ /^--blob=/) {
          if (t !~ /^--blob=[A-Za-z0-9_-]+:0x[0-9A-Fa-f]+$/) exit 1
          split(substr(t,8),decl,":")
          if (length(decl[2])%2 || decl[1] in blobs) exit 1
          blobs[decl[1]]=decl[2]
          continue
        }
        if (t ~ /^--template=/) {
          key=substr(t,12)
          if (key !~ /^[A-Za-z0-9_-]+$/ || key in templates || template_name!="" || out!="" || acts!="") exit 1
          template_name=key
          continue
        }
        if (t ~ /^--import=/) {
          key=substr(t,10)
          if (!(key in templates) || length(out)+length(templates[key])>65535) exit 1
          out=out templates[key]
          continue
        }
        if (template_name != "" && t !~ /^--(hostlist|ipset)-exclude=/) exit 1
        if (t ~ /^--filter-udp=/ || t ~ /^--filter-l7=quic/) is_udp = 1
        if (t ~ /^--filter-l7=.*(discord|stun)/) is_disc = 1
        if (t ~ /^--filter-tcp=80$/ || t ~ /^--filter-l7=http$/) is_http = 1
        if (t ~ /^--filter-tcp=.*443/ || t ~ /^--filter-l7=.*tls/) is_tls = 1
        if (t ~ /^--(payload|lua-init|in-range|out-range|name|writable)=/) continue
        if (t ~ /^--lua-desync=/) {
          spec = substr(t, 14)
          m = split(spec, parts, /:/)
          act = parts[1]
          if (act == "drop") {
            add_act("fake")
            drop_ttl = 1
          } else {
            add_act(act)
          }
          for (j = 2; j <= m; j++) {
            p = parts[j]
            if (p ~ /^repeats=/) out = out " --dpi-desync-repeats=" substr(p, 9)
            else if (p ~ /^pos=/) out = out " --dpi-desync-split-pos=" substr(p, 5)
            else if (p ~ /^seqovl=/) out = out " --dpi-desync-split-seqovl=" substr(p, 8)
            else if (p ~ /^seqovl_pattern=/) {
              bn = substr(p, 16)
              if (bn ~ /^0x/) bp = bn
              else bp = (bn in blobs ? blobs[bn] : "/etc/nfqws/blobs/" bn ".bin")
              out = out " --dpi-desync-split-seqovl-pattern=" bp
            } else if (p ~ /^blob=/) {
              bn = substr(p, 6)
              if (bn ~ /^0x/) bp = bn
              else bp = (bn in blobs ? blobs[bn] : "/etc/nfqws/blobs/" bn ".bin")
              if (is_disc) out = out " --dpi-desync-fake-discord=" bp " --dpi-desync-fake-stun=" bp
              else if (is_udp) out = out " --dpi-desync-fake-quic=" bp
              else if (is_http && !is_tls) out = out " --dpi-desync-fake-http=" bp
              else out = out " --dpi-desync-fake-tls=" bp
            } else if (p ~ /^ip_ttl=/) ttl = substr(p, 8)
            else if (p ~ /^ip_autottl=/) out = out " --dpi-desync-autottl=" substr(p, 12)
            else if (p ~ /^ip_id=/) out = out " --ip-id=" substr(p, 7)
            else if (p == "badsum") add_fool("badsum")
            else if (p == "badseq") add_fool("badseq")
            else if (p == "tcp_md5" || p == "md5sig") add_fool("md5sig")
            else if (p == "tcp_ts_up" || p == "ts") add_fool("ts")
            else if (p ~ /^tls_mod=/) out = out " --dpi-desync-fake-tls-mod=" substr(p, 9)
            else if (p ~ /^host=/) out = out " --dpi-desync-hostfakesplit-mod=host=" substr(p, 6)
          }
        } else {
          out = out " " t
        }
      }
    }
    END {
      flush_prof()
    }
  '
}

nfqws1_apply_flowseal_bat() {
  local tmp_bat="$1" tmp_blobs="$2" gf_on="${3:-0}" conf="$4" init_s="$5" old_isp="$6"
  local gf_tcp="" gf_udp="" tcp_ports udp_ports full_opt first_blk custom_blk
  if [ "$gf_on" -eq 1 ]; then
    gf_tcp="1024-65535"; gf_udp="1024-65535"
  fi
  tcp_ports=$(sed -n 's/.*--wf-tcp-out=\([^ ]*\).*/\1/p' "$tmp_bat" | head -1 | tr -d '\r' | \
    sed -e "s|%GameFilterTCP%|${gf_tcp}|g" -e 's/["^]//g' -e 's/,,*/,/g' -e 's/^,//; s/,$//')
  udp_ports=$(sed -n 's/.*--wf-udp-out=\([^ ]*\).*/\1/p' "$tmp_bat" | head -1 | tr -d '\r' | \
    sed -e "s|%GameFilterUDP%|${gf_udp}|g" -e 's/["^]//g' -e 's/,,*/,/g' -e 's/^,//; s/,$//')
  [ -z "$tcp_ports" ] && tcp_ports="80,443,2053,2083,2087,2096,8443"
  [ -z "$udp_ports" ] && udp_ports="443,19294-19344,50000-50100"

  full_opt=$(flowseal_nfqws1_options "$tmp_bat" "$tmp_blobs" "$gf_on") || { error "Не удалось конвертировать Flowseal .bat для nfqws v1."; return 1; }
  case "$full_opt" in *'$'*|*'\'*|*'`'*|*'"'*) error "Недопустимые символы в параметрах."; return 1 ;; esac
  [ -n "$full_opt" ] || { error "Пустая стратегия после конвертации."; return 1; }
  if printf '%s\n' "$full_opt" | grep -Eq -- '--(template|import|blob|lua-init)(=| |$)'; then
    error "Файл Flowseal требует v2. Для nfqws v1 выберите родной профиль .conf."
    return 1
  fi
  tcp_ports=$(printf '%s' "$tcp_ports" | tr '-' ':')
  udp_ports=$(printf '%s' "$udp_ports" | tr '-' ':')
  # Загружаем нужные .bin blobs и списки Flowseal в /etc/nfqws/{blobs,lists}
  local bdir="/etc/nfqws/blobs" ldir="/etc/nfqws/lists" bpath bname pair src dst
  mkdir -p "$bdir" "$ldir"
  for bpath in $(printf '%s' "$full_opt" | grep -oE '/etc/nfqws/blobs/[^[:space:]]+\.bin' | sort -u); do
    bname=$(basename "$bpath")
    bname=$(_safe_filename "$bname") || continue
    if [ ! -s "${bdir}/${bname}" ]; then
      info "Загрузка blob: ${bname}"
      download_file "${FLOWSEAL_RAW}/bin/${bname}" "${bdir}/${bname}" 2>/dev/null || warn "Пропуск ${bname}"
    fi
  done
  for pair in \
    "list-google.txt:list-google.txt" \
    "list-general.txt:list-general.txt" \
    "list-exclude.txt:list-exclude.txt" \
    "ipset-exclude.txt:ipset-exclude.txt" \
    ".service/ipset-service.txt:ipset-service.txt"
  do
    src="${pair%%:*}"; dst="${pair#*:}"
    if [ ! -s "${ldir}/${dst}" ]; then
      case "$src" in
        .service/*) download_file "${FLOWSEAL_RAW}/${src}" "${ldir}/${dst}" 2>/dev/null || true ;;
        *)          download_file "${FLOWSEAL_RAW}/lists/${src}" "${ldir}/${dst}" 2>/dev/null || true ;;
      esac
    fi
    [ -f "${ldir}/${dst}" ] || : > "${ldir}/${dst}"
  done
  for dst in list-general-user.txt list-exclude-user.txt ipset-exclude-user.txt ipset-all.txt; do
    [ -f "${ldir}/${dst}" ] || : > "${ldir}/${dst}"
  done

  case "$full_opt" in
    *" --new "*)
      first_blk="${full_opt%% --new *}"
      custom_blk="${full_opt#* --new }"
      ;;
    *)
      first_blk="$full_opt"
      custom_blk=""
      ;;
  esac

  local tmp_conf="${MENU_TMPDIR}/nfqws1_fs.conf" old="${MENU_TMPDIR}/nfqws1_pre.conf" existed=0
  cat > "$tmp_conf" <<EOF
ISP_INTERFACE="${old_isp:-eth0}"
IPV6_ENABLED=0
TCP_PORTS="${tcp_ports}"
UDP_PORTS="${udp_ports}"
NFQWS_BASE_ARGS=""
NFQWS_ARGS="${first_blk}"
NFQWS_ARGS_QUIC=""
NFQWS_ARGS_UDP=""
NFQWS_ARGS_CUSTOM="${custom_blk}"
NFQWS_EXTRA_ARGS=""
USER="nobody"
NFQUEUE_NUM=200
CONFIG_VERSION=8
EOF
  fix_isp_interface "$tmp_conf" "$old_isp" || {
    [ -n "$old_isp" ] && set_conf_var "$tmp_conf" ISP_INTERFACE "$old_isp" 1 || return 1
  }
  keep_openwrt_settings "$conf" "$tmp_conf" || return 1
  validate_openwrt_strategy "$tmp_conf" 1 || { error "Проверка конфигурации v1 не пройдена."; return 1; }
  strategy_check 1 "$tmp_conf" 0 || return $?
  if [ -f "$conf" ]; then
    cp "$conf" "$old" && backup_file "$conf" || return 1
    existed=1
  fi
  mkdir -p "$(dirname "$conf")" && atomic_copy "$tmp_conf" "$conf" 600 || return 1
  if ! restart_checked "$init_s" 1; then
    error "Ошибка применения Flowseal для nfqws v1. Возвращаю предыдущий конфиг."
    if [ "$existed" = 1 ]; then
      atomic_copy "$old" "$conf" 600 && service_restart "$init_s" || error "Проверьте сервис и резервную копию."
    else
      rm -f "$conf"
    fi
    return 1
  fi
  info "Стратегия Flowseal применена к nfqws v1 (${conf})."
}

nfqws1_menu_flowseal() {
  local conf="$1" init_s="$2" old_isp="$3"
  local bat_list="${MENU_TMPDIR}/fs1_bats.txt" tmp_blobs="${MENU_TMPDIR}/fs1_blobs.lua" tmp_bat="${MENU_TMPDIR}/fs1.bat"
  info "Загрузка списка стратегий Flowseal..."
  _zapret2_fetch_bat_list "$bat_list"
  download_file "${FLOWSEAL_RAW}/lua/blobs.lua" "$tmp_blobs" 2>/dev/null || : > "$tmp_blobs"

  echo
  printf '%s\n' "${BOLD}── Импорт стратегии Flowseal (.bat → nfqws v1) ──${NC}"
  local i=0 line map=""
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    i=$((i + 1))
    map="${map}${i}|${line}
"
    printf "  %2d) %s\n" "$i" "$line"
  done < "$bat_list"
  echo "   0) ${LBL_BACK}"
  read_menu "${LBL_PROMPT}" || return 0
  [ "${CHOICE:-0}" = "0" ] || [ "${CHOICE:-0}" = "00" ] && return 0

  local picked enc_bat gf_on=0
  picked=$(printf '%s' "$map" | awk -F'|' -v n="$CHOICE" '$1 == n {print $2; exit}')
  [ -n "$picked" ] || { warn "Неверный выбор."; return 1; }
  enc_bat=$(_z2_url_encode_name "$picked")
  info "Скачивание ${picked}..."
  download_file "${FLOWSEAL_RAW}/${enc_bat}" "$tmp_bat" || { error "Не удалось скачать ${picked}"; return 1; }
  tr -d '\r' < "$tmp_bat" > "${tmp_bat}.lf" && mv -f "${tmp_bat}.lf" "$tmp_bat"
  confirm_no "Включить Game Filter (1024-65535)?" && gf_on=1
  nfqws1_apply_flowseal_bat "$tmp_bat" "$tmp_blobs" "$gf_on" "$conf" "$init_s" "$old_isp"
}

menu_strategies() {
  pick_nfqws_ver || return 0
  local ver="$NFQWS_VER"
  local conf init_s old_isp="" had_rkn=0
  conf=$(nfqws_conf_path "$ver")
  init_s=$(nfqws_init_path "$ver")

  if [ -f "$conf" ]; then
    old_isp=$(grep -E '^ISP_INTERFACE=' "$conf" 2>/dev/null | head -1 | cut -d= -f2- | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    grep -qE '^MODE_LIST=.*rkn\.list' "$conf" 2>/dev/null && had_rkn=1
  fi

  info "Загрузка списка стратегий для nfqws${ver}..."
  local list
  list=$(list_strategies "$ver")
  if [ -z "$list" ]; then
    error "Не удалось получить список стратегий."
    return 1
  fi

  echo
  printf '%s\n' "${BOLD}── ${LBL_M2} (nfqws${ver}) ──${NC}"
  local i=0 s map=""
  for s in $list; do
    i=$((i + 1))
    map="${map}${i}|${s}
"
    printf "  %2d) %s\n" "$i" "$s"
  done
  [ "$ver" = "1" ] && echo "  88) Импорт стратегии Flowseal (.bat → nfqws v1)"
  echo "  99) Восстановить из бэкапа (.bak.*)"
  echo "   0) ${LBL_BACK}"
  read_menu "${LBL_PROMPT}" || return 0
  case "$CHOICE" in
    0|00|"") return 0 ;;
    88) [ "$ver" = "1" ] && { nfqws1_menu_flowseal "$conf" "$init_s" "$old_isp"; return $?; } ;;
    99) restore_backup_menu "$conf" "$ver"; return $? ;;
  esac

  local picked
  picked=$(printf '%s' "$map" | awk -F'|' -v n="$CHOICE" '$1 == n {print $2; exit}')
  if [ -z "$picked" ]; then
    warn "Неверный выбор."
    return 1
  fi

  local tmp_conf="${MENU_TMPDIR}/${picked}"
  local old="$MENU_TMPDIR/pre-strategy" existed=0
  load_strategy "$ver" "$picked" "$tmp_conf" || return 1
  fix_isp_interface "$tmp_conf" "$old_isp" || {
    [ -n "$old_isp" ] && set_conf_var "$tmp_conf" ISP_INTERFACE "$old_isp" 1 || return 1
  }

  keep_openwrt_settings "$conf" "$tmp_conf" || return 1
  sh -n "$tmp_conf" && sync_blobs_and_lua_for_conf "$tmp_conf" "$ver" || return 1

  if [ "$had_rkn" -eq 1 ]; then
    local ldir rkn_p
    ldir=$(nfqws_lists_dir "$ver")
    rkn_p="${ldir}/rkn.list"
    if [ -f "$rkn_p" ] && ! grep -q "rkn.list" "$tmp_conf"; then
      if grep -qE '^MODE_LIST="' "$tmp_conf" 2>/dev/null; then
        sed -i "s|^MODE_LIST=\"|MODE_LIST=\"--hostlist=${rkn_p} |" "$tmp_conf" 2>/dev/null || true
        if grep -q "rkn.list" "$tmp_conf" 2>/dev/null; then
          info "Восстановлена привязка rkn.list в MODE_LIST."
        else
          warn "Не удалось восстановить привязку rkn.list в MODE_LIST."
        fi
      else
        warn "MODE_LIST=\"...\" не найден в $tmp_conf — добавьте --hostlist=${rkn_p} вручную."
      fi
    fi
  fi
  strategy_check "$ver" "$tmp_conf" 0 || return $?
  if [ -f "$conf" ]; then
    cp "$conf" "$old" && backup_file "$conf" || return 1
    existed=1
  fi
  mkdir -p "$(dirname "$conf")" && atomic_copy "$tmp_conf" "$conf" 600 || return 1

  if confirm_no "Перезаписать списки, включая пользовательские user.list и exclude.list?"; then
    local ldir lst
    ldir=$(nfqws_lists_dir "$ver")
    for lst in user.list exclude.list ipset.list ipset_exclude.list google.list; do
      backup_file "${ldir}/${lst}" || continue
      download_file "${RAW_BASE}/strategies/lists/${lst}" "${ldir}/${lst}" && info "Обновлён ${lst}" || warn "Пропуск ${lst}"
    done
  fi

  if ! restart_checked "$init_s" "$ver"; then
    error "Ошибка применения. Возвращаю предыдущий конфиг."
    if [ "$existed" = 1 ]; then
      atomic_copy "$old" "$conf" 600 && service_restart "$init_s" || error "Проверьте сервис и резервную копию."
    else
      rm -f "$conf"
    fi
    return 1
  fi
  info "Стратегия $picked применена, команда перезапуска выполнена."
}
