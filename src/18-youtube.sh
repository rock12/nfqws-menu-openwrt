
_yt_ensure_dnsmasq_confdir() {
  mkdir -p /etc/dnsmasq.d
  if command -v uci >/dev/null 2>&1; then
    if ! uci -q get dhcp.@dnsmasq[0].confdir 2>/dev/null | grep -q '/etc/dnsmasq.d'; then
      uci add_list "dhcp.@dnsmasq[0].confdir=/etc/dnsmasq.d" 2>/dev/null || true
      uci commit dhcp 2>/dev/null || true
    fi
  fi
}

_z2_strip_yt_observe_opt() {
  local raw="$1" flat globals rest
  flat=$(printf '%s' "$raw" | tr '\r\n' '  ' | sed 's/  */ /g; s/^ //; s/ $//')
  flat=$(printf '%s' "$flat" | sed -E 's|--writable=/tmp/nfqws2-yt-observe[[:space:]]*||g; s|--lua-init=yt_cdn_[^[:space:]]+[[:space:]]*||g; s|--lua-init=@/opt/zapret2/lua/yt-cdn-observe\.lua[[:space:]]*||g; s/--payload=all[[:space:]]+--in-range=a[[:space:]]+--lua-desync=yt_cdn_observe([[:space:]]+(--payload=|--in-range=x|--new|$))/\1/g; s/--in-range=a[[:space:]]+--lua-desync=yt_cdn_observe[[:space:]]*//g; s/  */ /g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  globals=$(printf '%s' "$flat" | grep -oE -- '--(blob|writable|lua-init)=[^[:space:]]+|--ipcache-hostname' 2>/dev/null | tr '\n' ' ' || true)
  rest=$(printf '%s' "$flat" | sed -E 's/--(blob|writable|lua-init)=[^[:space:]]+[[:space:]]*//g; s/--ipcache-hostname[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  if [ -n "$rest" ]; then
    rest=$(printf '%s' "$rest" | awk '
      {
        gsub(/[[:space:]]+--new([[:space:]]+|$)/, "\n")
        n = split($0, parts, "\n")
        out = ""
        for (i = 1; i <= n; i++) {
          p = parts[i]
          gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
          if (p == "" || p ~ /--name=yt-cdn-observe/ || p ~ /youtube-cdn-ip\.list/) continue
          if (p ~ /--lua-desync=yt_cdn_observe/) {
            gsub(/--payload=all[[:space:]]+--in-range=a[[:space:]]+--lua-desync=yt_cdn_observe(:[^[:space:]]+)?[[:space:]]*/, "", p)
            gsub(/--in-range=a[[:space:]]+--lua-desync=yt_cdn_observe(:[^[:space:]]+)?[[:space:]]*/, "", p)
            gsub(/--lua-desync=yt_cdn_observe(:[^[:space:]]+)?[[:space:]]*/, "", p)
            gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
            if (p == "") continue
          }
          out = (out != "") ? (out " --new " p) : p
        }
        print out
      }
    ')
  fi
  printf '%s' "${globals}${rest}" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'
}

_z2_add_yt_observe_opt() {
  local clean globals rest obs_init obs_hook obs_prof
  clean=$(_z2_strip_yt_observe_opt "$1")
  globals=$(printf '%s' "$clean" | grep -oE -- '--(blob|writable|lua-init)=[^[:space:]]+|--ipcache-hostname' 2>/dev/null | tr '\n' ' ' || true)
  rest=$(printf '%s' "$clean" | sed -E 's/--(blob|writable|lua-init)=[^[:space:]]+[[:space:]]*//g; s/--ipcache-hostname[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  obs_init="--writable=/tmp/nfqws2-yt-observe --lua-init=yt_cdn_observe_mode='log_add' --lua-init=yt_cdn_list_path='/opt/zapret2/ipset/youtube-cdn-ip.list' --lua-init=@/opt/zapret2/lua/yt-cdn-observe.lua"
  obs_hook="--in-range=a --lua-desync=yt_cdn_observe"
  if printf '%s' "$rest" | grep -q 'googlevideo\.com'; then
    rest=$(printf '%s' "$rest" | awk -v hook="$obs_hook" '
      {
        gsub(/[[:space:]]+--new([[:space:]]+|$)/, "\n")
        n = split($0, parts, "\n")
        out = ""
        done = 0
        for (i = 1; i <= n; i++) {
          p = parts[i]
          gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
          if (p == "") continue
          if (!done && p ~ /googlevideo\.com/ && p ~ /--filter-tcp=443/) {
            if (p ~ /--payload=all/) sub(/--payload=all/, "--payload=all " hook, p)
            else if (p ~ /--in-range=/) sub(/--in-range=/, "--payload=all " hook " --in-range=", p)
            else if (p ~ /--payload=tls_client_hello/) sub(/--payload=tls_client_hello/, "--payload=all " hook " --payload=tls_client_hello", p)
            else p = p " --payload=all " hook
            done = 1
          }
          out = (out != "") ? (out " --new " p) : p
        }
        print out
      }
    ')
    printf '%s' "${obs_init} ${globals}${rest}" | sed 's/  */ /g; s/^ //; s/ $//'
  else
    obs_prof="--filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com --payload=all ${obs_hook} --in-range=a --out-range=a --lua-desync=wssize_fixer:wsize=1:scale=1 --in-range=x --out-range=a --payload=tls_client_hello --lua-desync=multidisorder:pos=midsld"
    if [ -n "$rest" ]; then
      printf '%s' "${obs_init} ${globals}${obs_prof} --new ${rest}" | sed 's/  */ /g; s/^ //; s/ $//'
    else
      printf '%s' "${obs_init} ${globals}${obs_prof}" | sed 's/  */ /g; s/^ //; s/ $//'
    fi
  fi
}

_z2_strip_yt_watchdog_opt() {
  local raw="$1" flat globals rest
  flat=$(printf '%s' "$raw" | tr '\r\n' '  ' | sed 's/  */ /g; s/^ //; s/ $//')
  flat=$(printf '%s' "$flat" | sed -E 's|--lua-init=@/opt/zapret2/lua/tls-watchdog\.lua[[:space:]]*||g; s/--payload=all[[:space:]]+--in-range=-s5556[[:space:]]+--out-range=-s16384[[:space:]]+--lua-desync=tls_watchdog(:[^[:space:]]+)?([[:space:]]+--in-range=x[[:space:]]+--out-range=a)?[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  globals=$(printf '%s' "$flat" | grep -oE -- '--(blob|writable|lua-init)=[^[:space:]]+|--ipcache-hostname' 2>/dev/null | tr '\n' ' ' || true)
  rest=$(printf '%s' "$flat" | sed -E 's/--(blob|writable|lua-init)=[^[:space:]]+[[:space:]]*//g; s/--ipcache-hostname[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  if [ -n "$rest" ]; then
    rest=$(printf '%s' "$rest" | awk '
      {
        gsub(/[[:space:]]+--new([[:space:]]+|$)/, "\n")
        n = split($0, parts, "\n")
        out = ""
        for (i = 1; i <= n; i++) {
          p = parts[i]
          gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
          if (p == "" || p ~ /--name=yt-tls-watchdog/) continue
          if (p ~ /--lua-desync=tls_watchdog/) {
            gsub(/--payload=all[[:space:]]+/, "", p)
            gsub(/--in-range=-s5556[[:space:]]+/, "", p)
            gsub(/--out-range=-s16384[[:space:]]+/, "", p)
            gsub(/--lua-desync=tls_watchdog(:[^[:space:]]+)?[[:space:]]*/, "", p)
            gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
            if (p == "") continue
          }
          out = (out != "") ? (out " --new " p) : p
        }
        print out
      }
    ')
  fi
  printf '%s' "${globals}${rest}" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'
}

_z2_add_yt_watchdog_opt() {
  local clean globals rest wd_init wd_hook wd_prof wd_ms="${2:-}"
  [ -z "$wd_ms" ] && wd_ms=$(cat "${MENU_DIR}/z2_yt_watchdog_ms" 2>/dev/null || echo 750)
  case "$wd_ms" in ''|*[!0-9]*) wd_ms=750 ;; esac
  clean=$(_z2_strip_yt_watchdog_opt "$1")
  globals=$(printf '%s' "$clean" | grep -oE -- '--(blob|writable|lua-init)=[^[:space:]]+|--ipcache-hostname' 2>/dev/null | tr '\n' ' ' || true)
  rest=$(printf '%s' "$clean" | sed -E 's/--(blob|writable|lua-init)=[^[:space:]]+[[:space:]]*//g; s/--ipcache-hostname[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
  wd_init="--lua-init=@/opt/zapret2/lua/tls-watchdog.lua"
  wd_hook="--payload=all --in-range=-s5556 --out-range=-s16384 --lua-desync=tls_watchdog:timeout=${wd_ms}"
  if printf '%s' "$rest" | grep -q 'googlevideo\.com'; then
    rest=$(printf '%s' "$rest" | awk -v hook="$wd_hook" '
      {
        gsub(/[[:space:]]+--new([[:space:]]+|$)/, "\n")
        n = split($0, parts, "\n")
        out = ""
        done = 0
        for (i = 1; i <= n; i++) {
          p = parts[i]
          gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
          if (p == "") continue
          if (!done && p ~ /googlevideo\.com/ && p ~ /--filter-tcp=443/) {
            if (p ~ /--in-range=a[[:space:]]+--out-range=a[[:space:]]+--lua-desync=wssize_fixer/) {
              sub(/--in-range=a[[:space:]]+--out-range=a[[:space:]]+--lua-desync=wssize_fixer/, hook " --in-range=a --out-range=a --lua-desync=wssize_fixer", p)
            } else if (p ~ /--in-range=-d50/) {
              sub(/--in-range=-d50/, hook " --in-range=a --out-range=a --in-range=-d50", p)
            } else if (p ~ /--in-range=-s5556/) {
              sub(/--in-range=-s5556/, hook " --in-range=x --out-range=a --in-range=-s5556", p)
            } else if (p ~ /--out-range=-s34228/) {
              sub(/--out-range=-s34228/, hook " --in-range=x --out-range=a --out-range=-s34228", p)
            } else if (p ~ /--payload=tls_client_hello/) {
              sub(/--payload=tls_client_hello/, hook " --in-range=x --out-range=a --payload=tls_client_hello", p)
            } else {
              p = p " " hook " --in-range=x --out-range=a"
            }
            done = 1
          }
          out = (out != "") ? (out " --new " p) : p
        }
        print out
      }
    ')
    printf '%s' "${wd_init} ${globals}${rest}" | sed 's/  */ /g; s/^ //; s/ $//'
  else
    local b_tls="fake_default_tls"
    printf '%s' "$globals" | grep -q -- '--blob=yt_google:' && b_tls="yt_google"
    wd_prof="--name=yt-tls-watchdog --filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com ${wd_hook} --in-range=a --out-range=a --lua-desync=wssize_fixer:wsize=1:scale=1 --in-range=x --out-range=a --payload=tls_client_hello --lua-desync=fake:blob=${b_tls}:tls_mod=rnd,dupsid,sni=www.google.com:badsum:repeats=1 --lua-desync=multidisorder:pos=midsld"
    if [ -n "$rest" ]; then
      printf '%s' "${wd_init} ${globals}${wd_prof} --new ${rest}" | sed 's/  */ /g; s/^ //; s/ $//'
    else
      printf '%s' "${wd_init} ${globals}${wd_prof}" | sed 's/  */ /g; s/^ //; s/ $//'
    fi
  fi
}

_yt_apply_custom_profile() {
  local mode="$1" # circular | nofake | off
  local n2_conf="/etc/nfqws2/nfqws2.conf"
  local z2_bak="${MENU_DIR}/z2_yt_orig.opt"
  local applied=0

  if [ "$mode" != off ] && ! { [ -f "$n2_conf" ] && [ -x /etc/init.d/nfqws2-keenetic ]; } && ! zapret2_is_installed &&
     [ ! -f /etc/config/zapret2 ] && ! uci -q get zapret2.config >/dev/null 2>&1; then
    if pkg_is_installed nfqws2-keenetic; then
      error "Пакет nfqws2-keenetic есть, но отсутствует $n2_conf."
      return 1
    fi
    warn "Нет установленного движка для профиля. Установка меню не устанавливает zapret2."
    confirm_no "Перейти к установке zapret2 + LuCI через $PKG_MGR (пункт 2 → 1)?" || return 1
    zapret2_install || return 1
    info "Проверьте базовые настройки zapret2 и повторно выберите профиль."
    return 1
  fi

  # 1) nfqws2-keenetic
  if [ -f "$n2_conf" ] && [ -x /etc/init.d/nfqws2-keenetic ]; then
    local live_conf="$n2_conf"
    n2_conf="$MENU_TMPDIR/yt.conf"
    cp "$live_conf" "$n2_conf" || return 1
    if grep -q '# BEGIN nfqws-menu YT-Fix' "$n2_conf" 2>/dev/null && grep -q '# END nfqws-menu YT-Fix' "$n2_conf" 2>/dev/null; then
      sed -i '/# BEGIN nfqws-menu YT-Fix/,/# END nfqws-menu YT-Fix/d' "$n2_conf"
    fi
    sed -i -E 's#--ipcache-hostname[[:space:]]*##g; s#--lua-init=@/etc/nfqws2/lua/wssize-(compensate|retry)\.lua[[:space:]]*##g' "$n2_conf" 2>/dev/null || true
    _trim_trailing_blank_lines "$n2_conf"
    if [ "$mode" = "circular" ]; then
      mkdir -p /etc/nfqws2/lua /etc/nfqws2/lists
      [ -f /etc/nfqws2/lists/exclude.list ] || : > /etc/nfqws2/lists/exclude.list
      [ -s /etc/nfqws2/lua/zapret-auto.lua ] || download_file "${RAW_BASE}/strategies/lua/zapret-auto.lua" /etc/nfqws2/lua/zapret-auto.lua 2>/dev/null || true
      [ -s "$n2_conf" ] && printf '\n' >> "$n2_conf"
      cat >> "$n2_conf" <<'EOF'
# BEGIN nfqws-menu YT-Fix
# YT-Fix: circular
NFQWS_ARGS_CUSTOM="${NFQWS_ARGS_CUSTOM}
--new
--hostlist-domains=googlevideo.com,gvt1.com
--hostlist-exclude=/etc/nfqws2/lists/exclude.list
--filter-tcp=443
--out-range=-s34228
--in-range=-s5556
--lua-desync=circular:fails=2:time=60:retrans=2:nld=2:reset
--in-range=x
--payload=tls_client_hello
--lua-desync=hostfakesplit:tcp_ts=-600000:tcp_ts_up:repeats=1:host=www.google.com:strategy=1
--lua-desync=hostfakesplit:tcp_ts=-600000:tcp_ts_up:repeats=2:host=www.google.com:strategy=2
--lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=1:host=www.google.com:strategy=3
--lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=2:host=www.google.com:strategy=4
--lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=1:host=gpb.ru:strategy=5
--lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=2:host=gpb.ru:strategy=6:final"
# END nfqws-menu YT-Fix
EOF
      if [ -s /etc/nfqws2/lua/zapret-auto.lua ] && ! grep -q 'zapret-auto.lua' "$n2_conf" 2>/dev/null; then
        sed -i 's|^NFQWS_BASE_ARGS="|NFQWS_BASE_ARGS="--lua-init=@/etc/nfqws2/lua/zapret-auto.lua |' "$n2_conf" 2>/dev/null || true
      fi

    elif [ "$mode" = "nofake" ]; then
      [ -s "$n2_conf" ] && printf '\n' >> "$n2_conf"
      cat >> "$n2_conf" <<'EOF'
# BEGIN nfqws-menu YT-Fix
# YT-Fix: nofake
NFQWS_ARGS_CUSTOM="${NFQWS_ARGS_CUSTOM}
--new
--filter-udp=443 --filter-l7=quic
--hostlist-domains=googlevideo.com,gvt1.com,youtube.com,youtu.be,ytimg.com,ggpht.com
--payload=quic_initial
--lua-desync=drop:dir=out
--new
--filter-tcp=443 --filter-l7=tls
--hostlist-domains=googlevideo.com,gvt1.com
--payload=tls_client_hello
--lua-desync=multidisorder:pos=1,midsld,sniext+1"
# END nfqws-menu YT-Fix
EOF

    elif [ "$mode" = "wssize" ]; then
      mkdir -p /etc/nfqws2/lists
      [ -s /etc/nfqws2/lists/ggc.list ] || download_file "https://raw.githubusercontent.com/rock12/nfqws-menu-openwrt/openwrt-reliability/ggc.list" /etc/nfqws2/lists/ggc.list 2>/dev/null || : > /etc/nfqws2/lists/ggc.list
      [ -f /etc/nfqws2/lists/ipset_exclude.list ] || : > /etc/nfqws2/lists/ipset_exclude.list
      [ -s "$n2_conf" ] && printf '\n' >> "$n2_conf"
      cat >> "$n2_conf" <<'EOF'
# BEGIN nfqws-menu YT-Fix
# YT-Fix: wssize
NFQWS_ARGS_CUSTOM="${NFQWS_ARGS_CUSTOM}
--new
--ipset=/etc/nfqws2/lists/ggc.list
--ipset-exclude=/etc/nfqws2/lists/ipset_exclude.list
--filter-tcp=443
--lua-desync=wssize:wsize=1:scale=1
--payload=tls_client_hello
--lua-desync=multidisorder:pos=midsld
--new
--filter-tcp=443
--hostlist-domains=googlevideo.com,gvt1.com
--lua-desync=wssize:wsize=1:scale=6
--payload=tls_client_hello
--lua-desync=multidisorder:pos=midsld"
# END nfqws-menu YT-Fix
EOF

    elif [ "$mode" = "circular_lite" ]; then
      local yt_blob="fake_default_tls" yt_blob_def=""
      mkdir -p /etc/nfqws2/blobs /etc/nfqws2/lists /etc/nfqws2/lua
      [ -f /etc/nfqws2/lists/exclude.list ] || : > /etc/nfqws2/lists/exclude.list
      [ -s /etc/nfqws2/lua/zapret-auto.lua ] || download_file "${RAW_BASE}/strategies/lua/zapret-auto.lua" /etc/nfqws2/lua/zapret-auto.lua 2>/dev/null || true
      if [ ! -s /etc/nfqws2/blobs/tls_clienthello_www_google_com.bin ]; then
        download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/tls_clienthello_www_google_com.bin" /etc/nfqws2/blobs/tls_clienthello_www_google_com.bin 2>/dev/null || true
      fi
      if [ -s /etc/nfqws2/blobs/tls_clienthello_www_google_com.bin ]; then
        yt_blob="yt_google"
        yt_blob_def="--blob=yt_google:@/etc/nfqws2/blobs/tls_clienthello_www_google_com.bin"
      fi
      [ -s "$n2_conf" ] && printf '\n' >> "$n2_conf"
      cat >> "$n2_conf" <<EOF
# BEGIN nfqws-menu YT-Fix
# YT-Fix: circular_lite
${yt_blob_def:+NFQWS_BASE_ARGS="\${NFQWS_BASE_ARGS} ${yt_blob_def}"
}NFQWS_ARGS_CUSTOM="\${NFQWS_ARGS_CUSTOM}
--new
--filter-tcp=443 --filter-l7=tls
--hostlist-domains=googlevideo.com,gvt1.com,youtube.com,youtu.be,ytimg.com,ggpht.com
--hostlist-exclude=/etc/nfqws2/lists/exclude.list
--in-range=-d50
--out-range=-d50
--lua-desync=circular:fails=1:time=300:retrans=3:nld=2
--payload=tls_client_hello
--lua-desync=fake:blob=${yt_blob}:repeats=2:tcp_md5:tcp_seq=-10000:ip_autottl=-1,3-12:ip6_autottl=-1,3-12:strategy=1
--lua-desync=multidisorder:pos=1,midsld:tcp_md5:tcp_seq=-10000:strategy=1
--lua-desync=multidisorder:pos=midsld,midsld+2:seqovl=1:tcp_md5:strategy=2
--lua-desync=multisplit:pos=1,midsld:seqovl=1:strategy=3
--lua-desync=multidisorder:pos=1,host+2,sld+2,sniext+1,sniext+2:seqovl=1:strategy=4"
# END nfqws-menu YT-Fix
EOF
      if [ -s /etc/nfqws2/lua/zapret-auto.lua ] && ! grep -q 'zapret-auto.lua' "$n2_conf" 2>/dev/null; then
        sed -i 's|^NFQWS_BASE_ARGS="|NFQWS_BASE_ARGS="--lua-init=@/etc/nfqws2/lua/zapret-auto.lua |' "$n2_conf" 2>/dev/null || true
      fi

    elif [ "$mode" = "googlevideo_ws" ]; then
      mkdir -p /etc/nfqws2/lua
      [ -s /etc/nfqws2/lua/wssize-compensate.lua ] || { download_file "${OPENWRT_RAW_BASE}/wssize-compensate.lua" /etc/nfqws2/lua/wssize-compensate.lua 2>/dev/null && chmod 0644 /etc/nfqws2/lua/wssize-compensate.lua || true; }
      [ -s /etc/nfqws2/lua/wssize-retry.lua ] || { download_file "${OPENWRT_RAW_BASE}/wssize-retry.lua" /etc/nfqws2/lua/wssize-retry.lua 2>/dev/null && chmod 0644 /etc/nfqws2/lua/wssize-retry.lua || true; }
      local n2_ws_init="" n2_ws_desync=""
      if [ -s /etc/nfqws2/lua/wssize-retry.lua ]; then
        n2_ws_init="${n2_ws_init}--ipcache-hostname --lua-init=@/etc/nfqws2/lua/wssize-retry.lua "
        n2_ws_desync="${n2_ws_desync}--in-range=-s1 --lua-desync=wssize_first_retry "
      fi
      if [ -s /etc/nfqws2/lua/wssize-compensate.lua ]; then
        n2_ws_init="${n2_ws_init}--lua-init=@/etc/nfqws2/lua/wssize-compensate.lua "
        n2_ws_desync="${n2_ws_desync}--in-range=a --out-range=a --lua-desync=wssize_compensate "
      fi
      [ -s "$n2_conf" ] && printf '\n' >> "$n2_conf"
      cat >> "$n2_conf" <<EOF
# BEGIN nfqws-menu YT-Fix
# YT-Fix: googlevideo_ws
${n2_ws_init:+NFQWS_BASE_ARGS="\${NFQWS_BASE_ARGS} ${n2_ws_init% }"
}NFQWS_ARGS_CUSTOM="\${NFQWS_ARGS_CUSTOM}
--new
--name=GooglevideoWS
--filter-tcp=443
--hostlist-domains=googlevideo.com,gvt1.com
--payload=all
${n2_ws_desync}--in-range=x --out-range=a
--lua-desync=wssize:wsize=1:scale=1
--payload=tls_client_hello
--lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero"
# END nfqws-menu YT-Fix
EOF

    elif [ "$mode" = "zero64" ]; then
      mkdir -p /etc/nfqws2/lists
      [ -f /etc/nfqws2/lists/exclude.list ] || : > /etc/nfqws2/lists/exclude.list
      [ -s "$n2_conf" ] && printf '\n' >> "$n2_conf"
      cat >> "$n2_conf" <<'EOF'
# BEGIN nfqws-menu YT-Fix
# YT-Fix: zero64
NFQWS_BASE_ARGS="${NFQWS_BASE_ARGS} --blob=zero64:0x00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000"
NFQWS_ARGS_CUSTOM="${NFQWS_ARGS_CUSTOM}
--new
--filter-tcp=443 --filter-l7=tls
--hostlist-domains=googlevideo.com,gvt1.com,youtube.com,youtu.be,ytimg.com,ggpht.com
--hostlist-exclude=/etc/nfqws2/lists/exclude.list
--payload=tls_client_hello
--lua-desync=fake:blob=zero64:badsum:repeats=1:ip_id=rnd
--lua-desync=multidisorder:pos=midsld"
# END nfqws-menu YT-Fix
EOF
    fi
    strategy_check 2 "$n2_conf" 0 || return $?
    cp "$live_conf" "$MENU_TMPDIR/yt.before" && backup_file "$live_conf" && atomic_copy "$n2_conf" "$live_conf" 600 || return 1
    if ! restart_checked /etc/init.d/nfqws2-keenetic 2; then
      atomic_copy "$MENU_TMPDIR/yt.before" "$live_conf" 600 && restart_checked /etc/init.d/nfqws2-keenetic 2 || error "Сбой отката."
      error "Не удалось запустить nfqws2. Проверьте резервную копию."
      return 1
    fi
    applied=1
  fi

  # 2) zapret2 (UCI)
  if zapret2_is_installed || [ -f /etc/config/zapret2 ] || uci -q get zapret2.config >/dev/null 2>&1; then
    local cur_opt base_opt block=""
    command -v uci >/dev/null 2>&1 || { error "zapret2 обнаружен, но утилита uci недоступна. PATH=$PATH"; return 1; }
    uci -q get zapret2.config >/dev/null 2>&1 || { error "Не читается секция zapret2.config в /etc/config/zapret2."; return 1; }
    [ -x /etc/init.d/zapret2 ] || { error "Конфигурация zapret2 есть, но /etc/init.d/zapret2 отсутствует или не исполняется."; return 1; }
    local yt_keep=0
    if [ "$mode" = "off" ]; then
      if [ -f "$z2_bak" ]; then
        base_opt=$(cat "$z2_bak" 2>/dev/null || true)
        if [ -f "${MENU_DIR}/z2_yt_observe" ]; then
          base_opt=$(_z2_add_yt_observe_opt "$base_opt")
        else
          base_opt=$(_z2_strip_yt_observe_opt "$base_opt")
        fi
        if [ -f "${MENU_DIR}/z2_yt_watchdog" ]; then
          base_opt=$(_z2_add_yt_watchdog_opt "$base_opt")
        else
          base_opt=$(_z2_strip_yt_watchdog_opt "$base_opt")
        fi
        case "$base_opt" in *wssize_fixer*|*wssize_compensate*) yt_keep=443 ;; esac
        checked_z2 "$base_opt" "$yt_keep" 0 || return $?
        rm -f "$z2_bak" "${MENU_DIR}/z2_yt_mode" 2>/dev/null || true
        applied=1
      fi
    else
      local save_orig=0
      if [ ! -f "$z2_bak" ]; then
        cur_opt=$(uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null || true)
        mkdir -p "$MENU_DIR" || return 1
        save_orig=1
      else
        cur_opt=$(cat "$z2_bak" 2>/dev/null || true)
      fi
      mkdir -p /opt/zapret2/ipset
      [ -f /opt/zapret2/ipset/zapret-hosts-user-exclude.txt ] || : > /opt/zapret2/ipset/zapret-hosts-user-exclude.txt
      if [ ! -s /opt/zapret2/ipset/zapret-hosts-google.txt ]; then
        printf 'googlevideo.com\ngvt1.com\nyoutube.com\nyoutu.be\nytimg.com\nggpht.com\n' > /opt/zapret2/ipset/zapret-hosts-google.txt
      fi
      if [ "$mode" = "circular" ]; then
        yt_keep=0
        block="--new --filter-tcp=443 --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --out-range=-s34228 --in-range=-s5556 --lua-desync=circular:fails=2:time=60:retrans=2:nld=2:reset --in-range=x --payload=tls_client_hello --lua-desync=hostfakesplit:tcp_ts=-600000:tcp_ts_up:repeats=1:host=www.google.com:strategy=1 --lua-desync=hostfakesplit:tcp_ts=-600000:tcp_ts_up:repeats=2:host=www.google.com:strategy=2 --lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=1:host=www.google.com:strategy=3 --lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=2:host=www.google.com:strategy=4 --lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=1:host=gpb.ru:strategy=5 --lua-desync=hostfakesplit:ip_id=zero:tcp_ts=-600000:tcp_ts_up:repeats=2:host=gpb.ru:strategy=6:final --new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=multidisorder:pos=1,midsld"
      elif [ "$mode" = "circular_lite" ]; then
        yt_keep=0
        local z2_blob="fake_default_tls" z2_blob_def=""
        mkdir -p /opt/zapret2/files/fake
        if [ ! -s /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin ]; then
          download_file "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/tls_clienthello_www_google_com.bin" /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin 2>/dev/null || true
        fi
        if [ -s /opt/zapret2/files/fake/tls_clienthello_www_google_com.bin ]; then
          z2_blob="yt_google"
          z2_blob_def="--blob=yt_google:@/opt/zapret2/files/fake/tls_clienthello_www_google_com.bin "
        fi
        block="--new --filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --in-range=-d50 --out-range=-d50 --lua-desync=circular:fails=1:time=300:retrans=3:nld=2 --payload=tls_client_hello --lua-desync=fake:blob=${z2_blob}:repeats=2:tcp_md5:tcp_seq=-10000:ip_autottl=-1,3-12:ip6_autottl=-1,3-12:strategy=1 --lua-desync=multidisorder:pos=1,midsld:tcp_md5:tcp_seq=-10000:strategy=1 --lua-desync=multidisorder:pos=midsld,midsld+2:seqovl=1:tcp_md5:strategy=2 --lua-desync=multisplit:pos=1,midsld:seqovl=1:strategy=3 --lua-desync=multidisorder:pos=1,host+2,sld+2,sniext+1,sniext+2:seqovl=1:strategy=4 --new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=fake:blob=${z2_blob}:ip_autottl=-1,3-12:ip6_autottl=-1,3-12:tls_mod=rnd,rndsni,padencap --lua-desync=multidisorder:pos=1,midsld"
      elif [ "$mode" = "wssize" ]; then
        [ -s /opt/zapret2/ipset/ggc.list ] || download_file "https://raw.githubusercontent.com/rock12/nfqws-menu-openwrt/openwrt-reliability/ggc.list" /opt/zapret2/ipset/ggc.list 2>/dev/null || : > /opt/zapret2/ipset/ggc.list
        [ -f /opt/zapret2/ipset/zapret-ip-exclude.txt ] || : > /opt/zapret2/ipset/zapret-ip-exclude.txt
        yt_keep=443
        block="--new --filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --in-range=a --out-range=a --lua-desync=wssize_fixer:wsize=1:scale=1 --in-range=x --out-range=a --payload=tls_client_hello --lua-desync=multidisorder:pos=midsld --new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=multidisorder:pos=1,midsld"
      elif [ "$mode" = "googlevideo_ws" ]; then
        local z2_ws_init="" z2_ws_desync=""
        mkdir -p /opt/zapret2/lua
        [ -s /opt/zapret2/lua/wssize-compensate.lua ] || { download_file "${OPENWRT_RAW_BASE}/wssize-compensate.lua" /opt/zapret2/lua/wssize-compensate.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/wssize-compensate.lua || true; }
        [ -s /opt/zapret2/lua/wssize-retry.lua ] || { download_file "${OPENWRT_RAW_BASE}/wssize-retry.lua" /opt/zapret2/lua/wssize-retry.lua 2>/dev/null && chmod 0644 /opt/zapret2/lua/wssize-retry.lua || true; }
        [ -s /opt/zapret2/lua/wssize-retry.lua ] && [ -s /opt/zapret2/lua/wssize-compensate.lua ] || { error "Не загружены Lua-файлы GooglevideoWS."; return 1; }
        if [ -s /opt/zapret2/lua/wssize-retry.lua ]; then
          z2_ws_init="${z2_ws_init}--ipcache-hostname --lua-init=@/opt/zapret2/lua/wssize-retry.lua "
          z2_ws_desync="${z2_ws_desync}--in-range=-s1 --lua-desync=wssize_first_retry "
        fi
        if [ -s /opt/zapret2/lua/wssize-compensate.lua ]; then
          z2_ws_init="${z2_ws_init}--lua-init=@/opt/zapret2/lua/wssize-compensate.lua "
          z2_ws_desync="${z2_ws_desync}--in-range=a --out-range=a --lua-desync=wssize_compensate "
        fi
        yt_keep=443
        block="--new --name=GooglevideoWS --filter-tcp=443 --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=all ${z2_ws_desync}--in-range=x --out-range=a --lua-desync=wssize:wsize=1:scale=1 --payload=tls_client_hello --lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero --new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=multidisorder:pos=1,midsld"
      elif [ "$mode" = "zero64" ]; then
        if [ -f "${MENU_DIR}/z2_yt_observe" ] || [ -f "${MENU_DIR}/z2_yt_watchdog" ]; then
          yt_keep=443
        else
          yt_keep=0
        fi
        local z2_zero_def="--blob=zero64:0x00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000 "
        block="--new --filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=fake:blob=zero64:badsum:repeats=1:ip_id=rnd --lua-desync=multidisorder:pos=midsld --new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=fake:blob=zero64:badsum:repeats=1:ip_id=rnd --lua-desync=multidisorder:pos=midsld"
      else
        yt_keep=0
        block="--new --filter-tcp=443 --filter-l7=tls --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --payload=tls_client_hello --lua-desync=multidisorder:pos=1,midsld,sniext+1 --new --filter-udp=443 --hostlist=/opt/zapret2/ipset/zapret-hosts-google.txt --hostlist-domains=googlevideo.com,gvt1.com --hostlist-exclude=/opt/zapret2/ipset/zapret-hosts-user-exclude.txt --lua-desync=drop"
      fi
      local blobs rest_opt new_opt flat_opt
      block="${block#--new }"
      flat_opt=$(printf '%s' "$cur_opt" | tr '\r\n' '  ' | sed 's/  */ /g; s/^ //; s/ $//')
      blobs=$(printf '%s' "$flat_opt" | grep -oE -- '--(blob|writable|lua-init)=[^[:space:]]+' 2>/dev/null | grep -vE '^--blob=(yt_google|zero64):|^--lua-init=@/opt/zapret2/lua/wssize-(compensate|retry)\.lua$' | tr '\n' ' ' || true)
      [ "$mode" = "circular_lite" ] && blobs="${z2_blob_def:-}${blobs}"
      [ "$mode" = "googlevideo_ws" ] && blobs="${z2_ws_init:-}${blobs}"
      [ "$mode" = "zero64" ] && blobs="${z2_zero_def:-}${blobs}"
      rest_opt=$(printf '%s' "$flat_opt" | sed -E 's/--(blob|writable|lua-init)=[^[:space:]]+[[:space:]]*//g; s/--ipcache-hostname[[:space:]]*//g; s/^[[:space:]]+//; s/^--new[[:space:]]+//')
      # Вырезаем старые профили, относящиеся только к zapret-hosts-google.txt / googlevideo.com (чтобы не было дублей)
      if [ -n "$rest_opt" ]; then
        rest_opt=$(printf '%s' "$rest_opt" | awk '
          {
            gsub(/[[:space:]]+--new([[:space:]]+|$)/, "\n")
            n = split($0, parts, "\n")
            out = ""
            for (i = 1; i <= n; i++) {
              p = parts[i]
              gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", p)
              if (p == "") continue
              has_yt = (p ~ /zapret-hosts-google\.txt/ || p ~ /googlevideo\.com/)
              has_other = (p ~ /zapret-hosts-user\.txt/ || p ~ /zapret-hosts-discord\.txt/ || p ~ /zapret-hosts-whatsapp\.txt/ || p ~ /cust[0-9]+\.txt/)
              if (has_yt && !has_other) continue
              out = (out != "") ? (out " --new " p) : p
            }
            print out
          }
        ')
      fi
      if [ -n "$rest_opt" ]; then
        new_opt="${blobs}${block} --new ${rest_opt}"
      else
        new_opt="${blobs}${block}"
      fi
      new_opt=$(printf '%s' "$new_opt" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
      if [ -f "${MENU_DIR}/z2_yt_observe" ]; then
        new_opt=$(_z2_add_yt_observe_opt "$new_opt")
      else
        new_opt=$(_z2_strip_yt_observe_opt "$new_opt")
      fi
      if [ -f "${MENU_DIR}/z2_yt_watchdog" ]; then
        new_opt=$(_z2_add_yt_watchdog_opt "$new_opt")
      else
        new_opt=$(_z2_strip_yt_watchdog_opt "$new_opt")
      fi
      if [ "$save_orig" = 1 ]; then
        printf '%s' "$cur_opt" > "$z2_bak" || { error "Не удалось сохранить исходный профиль."; return 1; }
      fi
      checked_z2 "$new_opt" "$yt_keep" 0 || {
        local apply_rc=$?
        if [ "$save_orig" = 1 ]; then rm -f "$z2_bak"; fi
        return "$apply_rc"
      }
      printf '%s\n' "$mode" > "${MENU_DIR}/z2_yt_mode" || return 1
      applied=1
    fi
  fi

  [ "$applied" -eq 1 ] || { error "Профиль не применён. Проверьте /etc/nfqws2/nfqws2.conf, /etc/config/zapret2 и /etc/init.d/zapret2 (менеджер $PKG_MGR)."; return 1; }
}

_yt_toggle_cdn_observer() {
  local n2_conf="/etc/nfqws2/nfqws2.conf" applied=0
  local obs_url="${OPENWRT_RAW_BASE}/yt-cdn-observe.lua"
  local tmp_lua="${MENU_TMPDIR}/yt-cdn-observe.lua"

  # Определяем, включён ли уже наблюдатель
  local is_on=0
  if grep -q '# BEGIN nfqws-menu YT-Observe' "$n2_conf" 2>/dev/null || [ -f "${MENU_DIR}/z2_yt_observe" ]; then
    is_on=1
  fi

  if [ "$is_on" -eq 1 ]; then
    if [ -f "$n2_conf" ] && [ -x /etc/init.d/nfqws2-keenetic ]; then
      backup_file "$n2_conf"
      awk '/^# BEGIN nfqws-menu YT-Observe/{skip=1;next}/^# END nfqws-menu YT-Observe/{skip=0;next}!skip' "$n2_conf" > "${MENU_TMPDIR}/n2_obs.tmp" && mv -f "${MENU_TMPDIR}/n2_obs.tmp" "$n2_conf"
      sed -i -E 's|--writable=/tmp/nfqws2-yt-observe[[:space:]]*||g; s|--lua-init=yt_cdn_observe_mode='\''log_add'\''[[:space:]]*||g; s|--lua-init=yt_cdn_list_path='\''[^'\'']*'\''[[:space:]]*||g; s|--lua-init=@/etc/nfqws2/lua/yt-cdn-observe\.lua[[:space:]]*||g' "$n2_conf" 2>/dev/null || true
      _trim_trailing_blank_lines "$n2_conf"
      service_restart /etc/init.d/nfqws2-keenetic || return 1
      applied=1
    fi
    if zapret2_is_installed && command -v uci >/dev/null 2>&1 && [ -f "${MENU_DIR}/z2_yt_observe" ]; then
      local cur_opt new_opt
      backup_file /etc/config/zapret2
      cur_opt=$(uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null || true)
      new_opt=$(_z2_strip_yt_observe_opt "$cur_opt")
      uci_set_val "zapret2.config.NFQWS2_OPT" "$new_opt" 2>/dev/null || true
      uci commit zapret2 2>/dev/null || true
      rm -f "${MENU_DIR}/z2_yt_observe"
      [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
      applied=1
    fi
    [ "$applied" -eq 1 ] && info "Автонаблюдатель YouTube CDN (yt-cdn-observe.lua) отключён." || info "Автонаблюдатель не был включён."
    return 0
  fi

  if ! download_file "$obs_url" "$tmp_lua" || [ ! -s "$tmp_lua" ]; then
    if [ -s /opt/zapret2/lua/yt-cdn-observe.lua ]; then
      cp -f /opt/zapret2/lua/yt-cdn-observe.lua "$tmp_lua"
    elif [ -s /etc/nfqws2/lua/yt-cdn-observe.lua ]; then
      cp -f /etc/nfqws2/lua/yt-cdn-observe.lua "$tmp_lua"
    else
      error "Не удалось скачать yt-cdn-observe.lua."
      return 1
    fi
  fi

  if [ -f "$n2_conf" ] && [ -x /etc/init.d/nfqws2-keenetic ]; then
    local svc_user="nobody"
    svc_user=$(sed -nE 's/^USER="?([^"[:space:]]+)"?.*/\1/p' "$n2_conf" 2>/dev/null | head -1)
    [ -z "$svc_user" ] && svc_user="nobody"
    mkdir -p /etc/nfqws2/lua /etc/nfqws2/lists /tmp/nfqws2-yt-observe
    cp -f "$tmp_lua" /etc/nfqws2/lua/yt-cdn-observe.lua
    chmod 0644 /etc/nfqws2/lua/yt-cdn-observe.lua
    [ -f /etc/nfqws2/lists/youtube-cdn-ip.list ] || : > /etc/nfqws2/lists/youtube-cdn-ip.list
    chown "$svc_user" /etc/nfqws2/lists/youtube-cdn-ip.list /tmp/nfqws2-yt-observe 2>/dev/null || chmod 0666 /etc/nfqws2/lists/youtube-cdn-ip.list 2>/dev/null || true
    chmod 0777 /tmp/nfqws2-yt-observe 2>/dev/null || true

    backup_file "$n2_conf"
    local obs_n2_init=""
    if ! grep -q 'yt-cdn-observe.lua' "$n2_conf" 2>/dev/null; then
      obs_n2_init="--writable=/tmp/nfqws2-yt-observe --lua-init=yt_cdn_observe_mode='log_add' --lua-init=yt_cdn_list_path='/etc/nfqws2/lists/youtube-cdn-ip.list' --lua-init=@/etc/nfqws2/lua/yt-cdn-observe.lua"
    fi
    _ensure_trailing_newline "$n2_conf"
    cat >> "$n2_conf" <<EOF
# BEGIN nfqws-menu YT-Observe
${obs_n2_init:+NFQWS_BASE_ARGS="\${NFQWS_BASE_ARGS} ${obs_n2_init}"
}NFQWS_ARGS_CUSTOM="\${NFQWS_ARGS_CUSTOM}
--new
--name=yt-cdn-observe
--filter-tcp=443
--ipset=/etc/nfqws2/lists/youtube-cdn-ip.list
--ipset-ip=0.0.0.0/32
--payload=all
--in-range=a
--lua-desync=yt_cdn_observe
--in-range=x
--lua-desync=wssize:wsize=1:scale=1
--payload=tls_client_hello
--lua-desync=multidisorder:pos=midsld
--new
--filter-tcp=443
--hostlist-domains=googlevideo.com
--payload=all
--in-range=a
--lua-desync=yt_cdn_observe
--in-range=x
--payload=tls_client_hello
--lua-desync=multidisorder:pos=midsld"
# END nfqws-menu YT-Observe
EOF
    service_restart /etc/init.d/nfqws2-keenetic
    applied=1
  fi

  if zapret2_is_installed && command -v uci >/dev/null 2>&1; then
    mkdir -p /opt/zapret2/lua /opt/zapret2/ipset /tmp/nfqws2-yt-observe
    cp -f "$tmp_lua" /opt/zapret2/lua/yt-cdn-observe.lua
    chmod 0644 /opt/zapret2/lua/yt-cdn-observe.lua
    [ -f /opt/zapret2/ipset/youtube-cdn-ip.list ] || : > /opt/zapret2/ipset/youtube-cdn-ip.list
    chown daemon /opt/zapret2/ipset/youtube-cdn-ip.list /tmp/nfqws2-yt-observe 2>/dev/null || chmod 0666 /opt/zapret2/ipset/youtube-cdn-ip.list 2>/dev/null || true
    chmod 0777 /tmp/nfqws2-yt-observe 2>/dev/null || true

    backup_file /etc/config/zapret2
    local cur_opt new_opt
    cur_opt=$(uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null || true)
    new_opt=$(_z2_add_yt_observe_opt "$cur_opt")
    uci_set_val "zapret2.config.NFQWS2_OPT" "$new_opt" 2>/dev/null || true
    uci commit zapret2 2>/dev/null || true
    mkdir -p "$MENU_DIR"
    : > "${MENU_DIR}/z2_yt_observe"
    [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
    applied=1
  fi

  if [ "$applied" -eq 1 ]; then
    info "Автонаблюдатель YouTube CDN включён (лог: /tmp/nfqws2-yt-observe/events.log)."
  else
    warn "Не найден установленный nfqws2-keenetic или zapret2."
  fi
}

_yt_toggle_tls_watchdog() {
  local n2_conf="/etc/nfqws2/nfqws2.conf" applied=0 wd_ms=750
  local wd_url="${OPENWRT_RAW_BASE}/tls-watchdog.lua"
  local tmp_lua="${MENU_TMPDIR}/tls-watchdog.lua"
  local is_on=0
  if grep -q '# BEGIN nfqws-menu YT-Watchdog' "$n2_conf" 2>/dev/null || [ -f "${MENU_DIR}/z2_yt_watchdog" ]; then
    is_on=1
  fi

  local cur_ms
  cur_ms=$(cat "${MENU_DIR}/z2_yt_watchdog_ms" 2>/dev/null || echo 750)
  case "$cur_ms" in ''|*[!0-9]*) cur_ms=750 ;; esac
  echo
  printf '%s\n' "${BOLD}── Fail-fast для зависших GGC (tls-watchdog.lua) ──${NC}"
  printf "  Текущий статус: %s\n\n" "$([ "$is_on" -eq 1 ] && printf '%sвключён (%s мс)%s' "$GREEN" "$cur_ms" "$NC" || printf '%sвыключен%s' "$DIM" "$NC")"
  echo "  1) Включить / обновить таймер: 750 мс [Рекомендуется]"
  echo "  2) Включить / обновить таймер: 500 мс (жёсткая отсечка)"
  echo "  3) Включить / обновить таймер: 1000 мс (для медленных GGC)"
  echo "  4) Автоподбор таймера по реальному TLS (curl time_appconnect)"
  [ "$is_on" -eq 1 ] && echo "  5) Отключить tls-watchdog"
  echo "  6) Включить / обновить таймер: 300 мс (для низкого пинга ~30–50 мс)"
  echo "  7) Включить / обновить таймер: 1100 мс (для высокого пинга / мобильных сетей)"
  echo "  0) Назад"
  read_menu "Выберите [0]: " || return 0
  case "$CHOICE" in
    1) wd_ms=750 ;;
    2) wd_ms=500 ;;
    3) wd_ms=1000 ;;
    6) wd_ms=300 ;;
    7) wd_ms=1100 ;;
    4)
      command -v curl >/dev/null 2>&1 || { error "Требуется curl."; return 1; }
      info "Замер TLS рукопожатия (time_appconnect) до рабочих GGC-кэшей..."
      local h t_sec t_ms max_ms=0
      for h in rr1---sn-gvnuxaxjvh-3gg6.googlevideo.com rr2---sn-gvnuxaxjvh-xnal.googlevideo.com rr1---sn-gvnuxaxjvh-o8ge.googlevideo.com rr4---sn-4g5e6nze.googlevideo.com rr5---sn-n8v7knez.googlevideo.com; do
        t_sec=$(curl -4 -sS -o /dev/null -w '%{time_appconnect}' --connect-timeout 2 --max-time 3 "https://${h}/" 2>/dev/null) || t_sec="0"
        t_ms=$(printf '%s' "$t_sec" | awk 'NR == 1 { printf "%d", ($1 + 0) * 1000; exit }')
        if [ "$t_ms" -gt 0 ] 2>/dev/null; then
          printf "  %s: %d мс\n" "$h" "$t_ms"
          [ "$t_ms" -gt "$max_ms" ] && max_ms="$t_ms"
        fi
      done
      if [ "$max_ms" -le 0 ]; then
        wd_ms=750
        warn "Рабочие GGC не ответили при замере, выбран оптимум по умолчанию: 750 мс."
      elif [ "$max_ms" -le 250 ]; then
        wd_ms=500
      elif [ "$max_ms" -le 500 ]; then
        wd_ms=750
      else
        wd_ms=1000
      fi
      info "Подобрано оптимальное значение таймера: ${wd_ms} мс (макс. TLS: ${max_ms} мс)."
      ;;
    5)
      [ "$is_on" -eq 1 ] || return 0
      if [ -f "$n2_conf" ] && [ -x /etc/init.d/nfqws2-keenetic ]; then
        backup_file "$n2_conf"
        awk '/^# BEGIN nfqws-menu YT-Watchdog/{skip=1;next}/^# END nfqws-menu YT-Watchdog/{skip=0;next}!skip' "$n2_conf" > "${MENU_TMPDIR}/n2_wd.tmp" && mv -f "${MENU_TMPDIR}/n2_wd.tmp" "$n2_conf"
        sed -i -E 's|--lua-init=@/etc/nfqws2/lua/tls-watchdog\.lua[[:space:]]*||g' "$n2_conf" 2>/dev/null || true
        _trim_trailing_blank_lines "$n2_conf"
        service_restart /etc/init.d/nfqws2-keenetic
        applied=1
      fi
      if zapret2_is_installed && command -v uci >/dev/null 2>&1 && [ -f "${MENU_DIR}/z2_yt_watchdog" ]; then
        local cur_opt new_opt
        backup_file /etc/config/zapret2
        cur_opt=$(uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null || true)
        new_opt=$(_z2_strip_yt_watchdog_opt "$cur_opt")
        uci_set_val "zapret2.config.NFQWS2_OPT" "$new_opt" 2>/dev/null || true
        uci commit zapret2 2>/dev/null || true
        rm -f "${MENU_DIR}/z2_yt_watchdog"
        [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
        applied=1
      fi
      [ "$applied" -eq 1 ] && info "Fail-fast для зависших GGC (tls-watchdog.lua) отключён." || info "tls-watchdog не был включён."
      return 0
      ;;
    0|00|"") return 0 ;;
    *) warn "Неверный выбор."; return 0 ;;
  esac

  mkdir -p "$MENU_DIR"
  printf '%s\n' "$wd_ms" > "${MENU_DIR}/z2_yt_watchdog_ms"

  if ! download_file "$wd_url" "$tmp_lua" || [ ! -s "$tmp_lua" ]; then
    if [ -s /opt/zapret2/lua/tls-watchdog.lua ]; then
      cp -f /opt/zapret2/lua/tls-watchdog.lua "$tmp_lua"
    elif [ -s /etc/nfqws2/lua/tls-watchdog.lua ]; then
      cp -f /etc/nfqws2/lua/tls-watchdog.lua "$tmp_lua"
    else
      error "Не удалось скачать tls-watchdog.lua."
      return 1
    fi
  fi

  if [ -f "$n2_conf" ] && [ -x /etc/init.d/nfqws2-keenetic ]; then
    mkdir -p /etc/nfqws2/lua
    cp -f "$tmp_lua" /etc/nfqws2/lua/tls-watchdog.lua
    chmod 0644 /etc/nfqws2/lua/tls-watchdog.lua
    backup_file "$n2_conf"
    if grep -q '# BEGIN nfqws-menu YT-Watchdog' "$n2_conf" 2>/dev/null; then
      awk '/^# BEGIN nfqws-menu YT-Watchdog/{skip=1;next}/^# END nfqws-menu YT-Watchdog/{skip=0;next}!skip' "$n2_conf" > "${MENU_TMPDIR}/n2_wd.tmp" && mv -f "${MENU_TMPDIR}/n2_wd.tmp" "$n2_conf"
    fi
    local wd_n2_init=""
    if ! grep -q 'tls-watchdog.lua' "$n2_conf" 2>/dev/null; then
      wd_n2_init="--lua-init=@/etc/nfqws2/lua/tls-watchdog.lua"
    fi
    _ensure_trailing_newline "$n2_conf"
    cat >> "$n2_conf" <<EOF
# BEGIN nfqws-menu YT-Watchdog
${wd_n2_init:+NFQWS_BASE_ARGS="\${NFQWS_BASE_ARGS} ${wd_n2_init}"
}NFQWS_ARGS_CUSTOM="\${NFQWS_ARGS_CUSTOM}
--new
--filter-tcp=443 --filter-l7=tls --hostlist-domains=googlevideo.com
--payload=all
--in-range=-s5556 --out-range=-s16384
--lua-desync=tls_watchdog:timeout=${wd_ms}
--in-range=x --out-range=a
--payload=tls_client_hello
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:badsum:repeats=1
--lua-desync=multidisorder:pos=midsld"
# END nfqws-menu YT-Watchdog
EOF
    service_restart /etc/init.d/nfqws2-keenetic
    applied=1
  fi

  if zapret2_is_installed && command -v uci >/dev/null 2>&1; then
    mkdir -p /opt/zapret2/lua
    cp -f "$tmp_lua" /opt/zapret2/lua/tls-watchdog.lua
    chmod 0644 /opt/zapret2/lua/tls-watchdog.lua
    backup_file /etc/config/zapret2
    local cur_opt new_opt
    cur_opt=$(uci -q get zapret2.config.NFQWS2_OPT 2>/dev/null || true)
    new_opt=$(_z2_add_yt_watchdog_opt "$cur_opt" "$wd_ms")
    uci_set_val "zapret2.config.NFQWS2_OPT" "$new_opt" 2>/dev/null || true
    uci_set_val "zapret2.config.NFQWS2_PORTS_TCP_KEEPALIVE" "443" 2>/dev/null || true
    uci commit zapret2 2>/dev/null || true
    : > "${MENU_DIR}/z2_yt_watchdog"
    [ -x /etc/init.d/zapret2 ] && zapret2_apply_and_restart
    applied=1
  fi

  if [ "$applied" -eq 1 ]; then
    info "Fail-fast ${wd_ms}ms для зависших GGC (tls-watchdog.lua) включён!"
  else
    warn "Не найден установленный nfqws2-keenetic или zapret2."
  fi
}

_is_valid_ipv4() {
  local ip="$1" o1 o2 o3 o4 rest
  case "$ip" in
    ''|*[!0-9.]*|.*|*.|*..*) return 1 ;;
  esac
  IFS=. read -r o1 o2 o3 o4 rest <<EOF
$ip
EOF
  [ -n "$o1" ] && [ -n "$o2" ] && [ -n "$o3" ] && [ -n "$o4" ] && [ -z "$rest" ] || return 1
  for o1 in "$o1" "$o2" "$o3" "$o4"; do
    case "$o1" in ''|*[!0-9]*|0[0-9]*) return 1 ;; esac
    [ "$o1" -ge 0 ] 2>/dev/null && [ "$o1" -le 255 ] 2>/dev/null || return 1
  done
  return 0
}

_yt_apply_ggc_nft() {
  local ip_list="$1" nft_file="$2" ips="" line
  while IFS= read -r line || [ -n "$line" ]; do
    _is_valid_ipv4 "$line" || continue
    ips="${ips}${ips:+, }${line}"
  done < "$ip_list"
  if [ -z "$ips" ]; then
    rm -f "$nft_file"
    fw4 restart >/dev/null 2>&1 || /etc/init.d/firewall restart >/dev/null 2>&1 || true
    info "Список заблокированных GGC IP пуст — правило nftables удалено."
    return 0
  fi
  cat > "$nft_file" <<EOF
chain ggc_block_fwd {
	type filter hook forward priority filter - 5; policy accept;
	ip daddr { ${ips} } tcp dport 443 counter reject with tcp reset
	ip daddr { ${ips} } udp dport 443 counter reject with icmp port-unreachable
}
EOF
  if fw4 check >/dev/null 2>&1; then
    fw4 restart >/dev/null 2>&1 || /etc/init.d/firewall restart >/dev/null 2>&1 || true
    info "Блокировка GGC IP применена (${ips}) — мгновенный TCP RST при обращении."
  else
    rm -f "$nft_file"
    error "Ошибка проверки fw4 check — правило удалено."
  fi
}

_yt_menu_ggc_nft_block() {
  local nft_file="/etc/nftables.d/99-ggc-block.nft"
  local ip_list="${MENU_DIR}/ggc_block_ips.txt"
  if [ ! -d /etc/nftables.d ] || ! command -v fw4 >/dev/null 2>&1; then
    error "Требуется firewall4 (OpenWrt 22.03+)."
    return 1
  fi
  mkdir -p "$MENU_DIR"
  touch "$ip_list"

  while :; do
    local cnt=0
    cnt=$(grep -cE '^([0-9]{1,3}\.){3}[0-9]{1,3}$' "$ip_list" 2>/dev/null) || cnt=0
    echo
    printf '%s\n' "${BOLD}── Блокировка мёртвых GGC IP в nftables (TCP RST) ──${NC}"
    printf "  Файл: %s (%s IP)\n" "$nft_file" "${CYAN}${cnt}${NC}"
    if [ "$cnt" -gt 0 ]; then
      printf "  IP:   %s\n" "$(tr '\n' ' ' < "$ip_list")"
    fi
    echo
    echo "  1) Забрать проблемные IP из лога yt-cdn-observe (/tmp/nfqws2-yt-observe/events.log)"
    echo "  2) Добавить IP вручную (один или через запятую)"
    echo "  3) Очистить все заблокированные GGC IP"
    echo "  0) Назад"
    read_menu "Выберите [0]: " || return 0
    case "$CHOICE" in
      1)
        local obs_log="/tmp/nfqws2-yt-observe/events.log" added=0 cand
        if [ ! -s "$obs_log" ]; then
          warn "Лог ${obs_log} не найден или пуст."
          pause
          continue
        fi
        for cand in $(grep -E 'no_tls_reply_seen|auto_added' "$obs_log" 2>/dev/null | grep -oE 'ip=([0-9]{1,3}\.){3}[0-9]{1,3}' | cut -d= -f2 | sort -u); do
          _is_valid_ipv4 "$cand" || continue
          if ! grep -qxF "$cand" "$ip_list" 2>/dev/null; then
            printf '%s\n' "$cand" >> "$ip_list"
            added=$((added + 1))
          fi
        done
        if [ "$added" -gt 0 ]; then
          info "Добавлено ${added} IP из лога наблюдателя."
          _yt_apply_ggc_nft "$ip_list" "$nft_file"
        else
          info "Новых проблемных IP в логе не найдено."
        fi
        pause
        ;;
      2)
        read_menu "Введите IP (или через запятую, например 79.133.77.44,79.133.77.45): " || continue
        local raw_ips item added=0 _had_f=0
        raw_ips=$(printf '%s' "$CHOICE" | tr ',;' '  ')
        case $- in *f*) _had_f=1 ;; esac
        set -f
        for item in $raw_ips; do
          if _is_valid_ipv4 "$item"; then
            if ! grep -qxF "$item" "$ip_list" 2>/dev/null; then
              printf '%s\n' "$item" >> "$ip_list"
              added=$((added + 1))
            fi
          fi
        done
        [ "$_had_f" -eq 0 ] && set +f
        [ "$added" -gt 0 ] && _yt_apply_ggc_nft "$ip_list" "$nft_file" || warn "Не распознано ни одного нового IPv4."
        pause
        ;;
      3)
        : > "$ip_list"
        _yt_apply_ggc_nft "$ip_list" "$nft_file"
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}
