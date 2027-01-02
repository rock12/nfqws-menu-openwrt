
# ---------------------------------------------------------------------------
# HTTP клиент + зеркала GitHub
# ---------------------------------------------------------------------------
github_alt_urls() {
  local url="$1" rest user repo branch rel mode="" pfx=""
  [ -f "${MENU_DIR}/gh_mirror_mode" ] && mode=$(cat "${MENU_DIR}/gh_mirror_mode" 2>/dev/null || true)
  case "$mode" in
    proxy:https://*|proxy:http://*)
      pfx="${mode#proxy:}"
      case "$pfx" in */) ;; *) pfx="${pfx}/" ;; esac
      case "$url" in
        https://raw.githubusercontent.com/*|https://github.com/*|https://api.github.com/*)
          printf '%s\n' "${pfx}${url}"
          ;;
      esac
      ;;
  esac

  case "$url" in
    https://raw.githubusercontent.com/*)
      rest="${url#https://raw.githubusercontent.com/}"
      user="${rest%%/*}"; rest="${rest#*/}"
      repo="${rest%%/*}"; rest="${rest#*/}"
      case "$rest" in
        refs/heads/*) rest="${rest#refs/heads/}" ;;
        refs/tags/*)  rest="${rest#refs/tags/}" ;;
      esac
      branch="${rest%%/*}"; rel="${rest#*/}"
      if [ "$mode" = "cdn_first" ]; then
        printf '%s\n' \
          "https://cdn.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://gcore.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://fastly.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://testingcf.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://ghproxy.net/${url}" \
          "$url"
      elif [ "$mode" = "ghproxy_first" ]; then
        printf '%s\n' \
          "https://ghproxy.net/${url}" \
          "https://cdn.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://gcore.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://fastly.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://testingcf.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "$url"
      else
        printf '%s\n' \
          "$url" \
          "https://cdn.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://gcore.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://fastly.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://testingcf.jsdelivr.net/gh/${user}/${repo}@${branch}/${rel}" \
          "https://ghproxy.net/${url}"
      fi
      ;;
    https://github.com/*|https://api.github.com/*)
      if [ "$mode" = "ghproxy_first" ] || [ "$mode" = "cdn_first" ]; then
        printf '%s\n' \
          "https://ghproxy.net/${url}" \
          "$url"
      else
        printf '%s\n' \
          "$url" \
          "https://ghproxy.net/${url}"
      fi
      ;;
    *)
      printf '%s\n' "$url"
      ;;
  esac
}

list_up_fallback_ifaces() {
  local ifc
  for ifc in $FALLBACK_IFACES; do
    ip link show "$ifc" 2>/dev/null | grep -q "UP" && printf '%s\n' "$ifc"
  done
}

_http_get_stdout() {
  local url="$1" iface="${2:-}"
  if command -v curl >/dev/null 2>&1; then
    if [ -n "$iface" ]; then
      curl -fsSL --interface "$iface" --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_MAX_TIME" "$url" 2>/dev/null
    else
      curl -fsSL --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_MAX_TIME" "$url" 2>/dev/null
    fi
  elif command -v wget >/dev/null 2>&1; then
    [ -n "$iface" ] && return 1
    wget -qO- -T "$WGET_TIMEOUT" "$url" 2>/dev/null
  elif command -v uclient-fetch >/dev/null 2>&1; then
    [ -n "$iface" ] && return 1
    uclient-fetch -qO- -T "$WGET_TIMEOUT" "$url" 2>/dev/null
  else
    return 127
  fi
}

_http_get_file() {
  local url="$1" out="$2" iface="${3:-}"
  if command -v curl >/dev/null 2>&1; then
    if [ -n "$iface" ]; then
      curl -fsSL --interface "$iface" --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_FILE_MAX_TIME" -o "$out" "$url" 2>/dev/null
    else
      curl -fsSL --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_FILE_MAX_TIME" -o "$out" "$url" 2>/dev/null
    fi
  elif command -v wget >/dev/null 2>&1; then
    [ -n "$iface" ] && return 1
    wget -qO "$out" -T "$WGET_FILE_TIMEOUT" "$url" 2>/dev/null
  elif command -v uclient-fetch >/dev/null 2>&1; then
    [ -n "$iface" ] && return 1
    uclient-fetch -qO "$out" -T "$WGET_FILE_TIMEOUT" "$url" 2>/dev/null
  else
    return 127
  fi
}

fetch_url() {
  local url="$1" u out="" ifc _had_f=0
  case $- in *f*) _had_f=1 ;; esac
  set -f
  for u in $(github_alt_urls "$url"); do
    out=$(_http_get_stdout "$u") && [ -n "$out" ] && { [ "$_had_f" -eq 0 ] && set +f; printf '%s\n' "$out"; return 0; }
  done
  for ifc in $(list_up_fallback_ifaces); do
    for u in $(github_alt_urls "$url"); do
      out=$(_http_get_stdout "$u" "$ifc") && [ -n "$out" ] && { [ "$_had_f" -eq 0 ] && set +f; printf '%s\n' "$out"; return 0; }
    done
  done
  [ "$_had_f" -eq 0 ] && set +f
  return 1
}

# Имя файла без пути и без "..". Печатает имя и возвращает 0, иначе 1.
_safe_filename() {
  case "$1" in
    ''|*[!A-Za-z0-9._-]*|*..*) return 1 ;;
  esac
  printf '%s\n' "$1"
}

# uci set без повторного разбора значения оболочкой (кавычки и $() остаются текстом).
uci_set_val() {
  uci set "$(printf '%s=%s' "$1" "$2")"
}

_DL_SEQ=0
download_file() {
  local url="$1" out="$2" u tmp ifc _had_f=0
  _DL_SEQ=$((_DL_SEQ + 1))
  tmp="${MENU_TMPDIR}/dl.$$.${_DL_SEQ}"
  mkdir -p "$MENU_TMPDIR" "$(dirname "$out")" 2>/dev/null || true
  case $- in *f*) _had_f=1 ;; esac
  set -f
  for u in $(github_alt_urls "$url"); do
    if _http_get_file "$u" "$tmp" && [ -s "$tmp" ]; then
      if mv -f "$tmp" "$out" 2>/dev/null || { cp -f "$tmp" "$out" 2>/dev/null && rm -f "$tmp" 2>/dev/null; }; then
        [ "$_had_f" -eq 0 ] && set +f
        return 0
      fi
    fi
    rm -f "$tmp" 2>/dev/null || true
  done
  for ifc in $(list_up_fallback_ifaces); do
    for u in $(github_alt_urls "$url"); do
      if _http_get_file "$u" "$tmp" "$ifc" && [ -s "$tmp" ]; then
        if mv -f "$tmp" "$out" 2>/dev/null || { cp -f "$tmp" "$out" 2>/dev/null && rm -f "$tmp" 2>/dev/null; }; then
          [ "$_had_f" -eq 0 ] && set +f
          return 0
        fi
      fi
      rm -f "$tmp" 2>/dev/null || true
    done
  done
  [ "$_had_f" -eq 0 ] && set +f
  rm -f "$tmp" 2>/dev/null || true
  return 1
}

# ---------------------------------------------------------------------------
# SHA256
# ---------------------------------------------------------------------------
file_sha256() {
  local f="$1"
  [ -f "$f" ] || return 1
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$f" 2>/dev/null | awk '{print $1}'
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 "$f" 2>/dev/null | awk '{print $NF}'
  else
    return 1
  fi
}

BLOBS_SUMS_CACHE="${CACHE_DIR}/blobs_SHA256SUMS"
ensure_blobs_sha256sums() {
  local now mtime age=99999
  if [ -f "$BLOBS_SUMS_CACHE" ] && [ -s "$BLOBS_SUMS_CACHE" ]; then
    now=$(date +%s 2>/dev/null || echo 0)
    mtime=$(date -r "$BLOBS_SUMS_CACHE" +%s 2>/dev/null || echo 0)
    case "$now" in ''|*[!0-9]*) now=0 ;; esac
    case "$mtime" in ''|*[!0-9]*) mtime=0 ;; esac
    if [ "$now" -gt 0 ] && [ "$mtime" -gt 0 ]; then
      age=$((now - mtime))
      [ "$age" -ge 0 ] && [ "$age" -lt 3600 ] && return 0
    fi
  fi
  download_file "${RAW_BASE}/strategies/blobs/SHA256SUMS" "$BLOBS_SUMS_CACHE"
}

blob_expected_sha256() {
  local name="$1"
  [ -f "$BLOBS_SUMS_CACHE" ] || return 1
  awk -v n="$name" '
    {
      sub(/\r$/, "")
      f = $2
      sub(/^\*/, "", f)
      sub(/^.*\//, "", f)
      if (f == n) { print $1; exit }
    }
  ' "$BLOBS_SUMS_CACHE"
}
