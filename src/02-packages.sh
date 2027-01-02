
# ---------------------------------------------------------------------------
# Пакетный менеджер OpenWrt: opkg (<=24.10) или apk (>=25.xx / Snapshot)
# ---------------------------------------------------------------------------
PKG_MGR=""
detect_pkg_mgr() {
  if command -v apk >/dev/null 2>&1 && [ ! -x /bin/opkg ]; then
    PKG_MGR="apk"
  elif command -v opkg >/dev/null 2>&1; then
    PKG_MGR="opkg"
  elif command -v apk >/dev/null 2>&1; then
    PKG_MGR="apk"
  else
    PKG_MGR=""
  fi
}
detect_pkg_mgr

# Never remove the package manager's lock or interrupt LuCI.
opkg_wait() {
  local left=30
  while pidof opkg >/dev/null 2>&1; do
    [ "$left" -gt 0 ] || { error "opkg занят. Повторите позже."; return 1; }
    sleep 1
    left=$((left - 1))
  done
}

remove_installed() {
  local p
  for p in "$@"; do
    pkg_is_installed "$p" || continue
    pkg_remove "$p" && ! pkg_is_installed "$p" || {
      error "Не удалось удалить $p. Проверьте состояние пакетов."
      return 1
    }
  done
}

atomic_copy() {
  local src="$1" dst="$2" mode="$3" tmp
  [ -f "$src" ] && [ ! -L "$dst" ] && [ ! -d "$dst" ] || return 1
  tmp=$(mktemp "$dst.new.XXXXXX") || return 1
  if cat "$src" > "$tmp" && chmod "$mode" "$tmp" && sync && mv -f "$tmp" "$dst"; then
    sync 2>/dev/null || true
    return 0
  fi
  rm -f "$tmp"
  return 1
}

# One pin per upstream public key. Update only after checking rotation.
fetch_key() {
  local url="$1" dest="$2" sum tmp="$MENU_TMPDIR/key.download"
  case "${url##*/}" in
    nfqws-keenetic.pem) sum=8635712c73c59ff2cbf4cd986fc9e645ee01bffd35f228d13381cb48ca666c15 ;;
    nfqws-keenetic.pub) sum=a22ecde53a5e0438f389942065a79f2308c67a8526343b87fc90f863fba8dc70 ;;
    nfqws2-keenetic.pem) sum=4af57e5d215f4094388c1d98ca4cd0403d4dff410b7c20f1f8dce03efd9ea149 ;;
    nfqws2-keenetic.pub) sum=08a041a7e002244182bb6a8c907061819bc520d997a91037555e3fc6337cbd18 ;;
    nfqws-keenetic-web.pem) sum=05bedbce1d4e83e69373e541ef277edb889f9c88ffbaf2b259ffe974df0cd2ba ;;
    nfqws-keenetic-web.pub) sum=5a288557db27e113574613fdb35f6fcf574b535ff3aa588a0e959acf63b2214d ;;
    tg-ws-proxy.pem) sum=b1b8effc68227de75179c8e00b28057887c5a0944fd732d227cb3ffcec5f33ab ;;
    *) return 1 ;;
  esac
  download_file "$url" "$tmp" && [ "$(file_sha256 "$tmp")" = "$sum" ] &&
    atomic_copy "$tmp" "$dest" 644 || { error "Ошибка проверки или записи ключа $url"; return 1; }
}

pkg_is_installed() {
  local pkg="$1"
  case "$PKG_MGR" in
    opkg)
      awk -v p="$pkg" '
        /^Package:/ { found = ($2 == p) }
        found && /^Status:/ && $NF == "installed" { ok = 1; exit }
        /^$/ { found = 0 }
        END { exit(ok ? 0 : 1) }
      ' /usr/lib/opkg/status 2>/dev/null
      ;;
    apk)
      apk info -e "$pkg" >/dev/null 2>&1
      ;;
    *)
      return 1
      ;;
  esac
}

pkg_version() {
  local pkg="$1"
  case "$PKG_MGR" in
    opkg)
      awk -v p="$pkg" '
        /^Package:/ { found = ($2 == p); ver = "" }
        found && /^Version:/ { ver = $2 }
        found && /^Status:/ && $NF == "installed" { if (ver != "") { print ver; exit } }
        /^$/ { found = 0 }
      ' /usr/lib/opkg/status 2>/dev/null
      ;;
    apk)
      local installed=""
      if [ -r /lib/apk/db/installed ]; then
        installed=$(awk -v p="$pkg" '/^P:/ {matchpkg=(substr($0,3)==p)} matchpkg && /^V:/ {print substr($0,3); exit}' /lib/apk/db/installed)
      fi
      if [ -n "$installed" ]; then printf '%s\n' "$installed"
      else apk list --installed "$pkg" 2>/dev/null | awk -v p="$pkg-" 'index($1,p)==1 {print substr($1,length(p)+1); exit}'
      fi
      ;;
  esac
}

pkg_update() {
  case "$PKG_MGR" in
    opkg)
      opkg_wait || return 1
      opkg update
      ;;
    apk)
      apk update
      ;;
    *)
      error "Пакетный менеджер (opkg/apk) не найден."
      return 1
      ;;
  esac
}

pkg_install() {
  case "$PKG_MGR" in
    opkg)
      opkg_wait || return 1
      opkg install "$@"
      ;;
    apk)
      apk --update-cache add "$@"
      ;;
    *)
      return 1
      ;;
  esac
}

pkg_remove() {
  case "$PKG_MGR" in
    opkg)
      opkg_wait || return 1
      opkg remove "$@"
      ;;
    apk)
      apk del "$@"
      ;;
    *)
      return 1
      ;;
  esac
}
