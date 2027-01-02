
# ---------------------------------------------------------------------------
# 1.5. zapret2 + LuCI (Dushnilin/zapret2-openwrt)
# ---------------------------------------------------------------------------
ZAPRET2_REL_BASE="https://github.com/Dushnilin/zapret2-openwrt/releases/download/v1.0.9"
verify_z2_asset() {
  local sum
  sum=$(awk -v name="$1" '$2==name {print $1; exit}' <<'Z2_SUMS'
7786883c083f9a500a1af83baab3329ae898225478edbedb377aa4b8a04e168a luci-app-zapret2.apk
655c1f775b3e094f82a60e916d1fdd4c00aa5afc88bff4f635648bfe9a451bd1 luci-app-zapret2.ipk
57ce6f61dee49dca80bb479466acc7b38239c2b16bc451b137a6b90abb60a9af zapret2_aarch64_cortex-a53.apk
1f9409bac4ab4975c03d0e16f2abe1439c574a8f732c98eb8f2833e26114c4ee zapret2_aarch64_cortex-a53.ipk
fb2ee32ac73db366b48c1772476aa34ba70b54e2b28da3cf3f521deb1c340ea8 zapret2_aarch64_cortex-a72.apk
6a22dbe18ae6ab6ad61bc7f8b5284e0de371caf4f55e2dc9dd1124900a8552eb zapret2_aarch64_cortex-a72.ipk
e671a2ca17def6d72493b56c2a73c618aef3965b46f91cf89962149761f384c0 zapret2_aarch64_cortex-a76.apk
0a9fb70e1937956f656e487a55f3db7979205d442643e78f0a227330054d88ac zapret2_aarch64_cortex-a76.ipk
9d5db973c28ca1959cfe800e7105b9a8c1434bd83bd5ddfdcdd2c69a5bf654a6 zapret2_aarch64_generic.apk
064998b171a63527202db0c8ae95295c2cc5b9befa1f15a59d6f66016e3ee48e zapret2_aarch64_generic.ipk
22d5c6086f35d28bc302e030c7fcc55c856edfe704496aa9c03e7cdd302fee17 zapret2_arm_arm1176jzf-s_vfp.apk
75b67bc55d46b950e0da3cca3725fa191e9c0c1ca9a1f4b6434ac538eb3276da zapret2_arm_arm1176jzf-s_vfp.ipk
d89db95c2b85ddc42755df8475a794d53a1d26f7de9b31fb9ee0db257db1d194 zapret2_arm_arm926ej-s.apk
9bdbaf5b517ff7dc27e1b3f5228a7ae4b369ea2ea44405d2db38c8310a6466da zapret2_arm_arm926ej-s.ipk
c9c255cd5518ed6da59e4ba71110217d2203873949b569987682b6a0b3d3cd39 zapret2_arm_cortex-a15_neon-vfpv4.apk
8ee93fe479ed44085444a887722c46ed52a3b11a7c519e660a2da5546ef510af zapret2_arm_cortex-a15_neon-vfpv4.ipk
00829744756b830daf09fec17803de9278c150242b2e4848c6e4ddbdccd2f614 zapret2_arm_cortex-a5.apk
14fbcd9715f3fc6940e71b741f5ce958653a4ba8214c36fb2fa082c41011c892 zapret2_arm_cortex-a5.ipk
21d90f56aecb59cff341d69a38274c5cb46b1a1c57ecc11823231bebcc6c87a0 zapret2_arm_cortex-a5_vfpv4.apk
d9451677c23fa9fdd663f2962bfef32fe1ba2d27c55326649167317a541278ac zapret2_arm_cortex-a5_vfpv4.ipk
58643f098ed97835280958dfc5bc5b3b2b30ab0fd2780ee4327f1f02e54216cc zapret2_arm_cortex-a7.apk
357c9db3b804d03ae7c92d69f398cfe567b82e9684bee4f18e899f260eef4872 zapret2_arm_cortex-a7.ipk
acfe38ab1b43a54214eebfbc49c0e3ea5c83fbf9bd50cd8f28121dc3bbffc34a zapret2_arm_cortex-a7_neon-vfpv4.apk
4f95a59aa8eda26bab95642c71d5824ccdb03f1cdfd28efa12e86b2e2781efde zapret2_arm_cortex-a7_neon-vfpv4.ipk
6c24bfe0775dce2b4457926afdc4f632a25cd4bb36153732a8732df1fad9e7a2 zapret2_arm_cortex-a7_vfpv4.apk
eb5e93d5aac1b851dc49b76ca89c73fa04bb018fd5a6a2e7e25843ae05df9e4c zapret2_arm_cortex-a7_vfpv4.ipk
9c45a7a467af68c8909d405a24f67a9a97ebbdf9ee46303c4c399edbea009ccc zapret2_arm_cortex-a8.apk
80328ae509057f3f45be6ef1f9b1e58cde1d165bf994d3b4daa19bc77a0c821d zapret2_arm_cortex-a8.ipk
f161edf165cbad5414b6c0dad5732dbcc677b0d12d0e78ebed229ba2bdfce7a9 zapret2_arm_cortex-a8_vfpv3.apk
1588dd8bed66b39ef531534eb69d1a5a4b61bb16f38770721134f338504e1108 zapret2_arm_cortex-a8_vfpv3.ipk
30969d62c40e366cc15408b788f409f648eae7a81c7b36c8948512ea9b4fa662 zapret2_arm_cortex-a9.apk
7e97e70d8477e17326e8bed11eaa83b6ad99bdadbf74113ccb35c4e31ba3315b zapret2_arm_cortex-a9.ipk
1610f218c479fd15e0c09927c49f1d66d0e9b0f521df2f3abeb5bf36d7abed4d zapret2_arm_cortex-a9_neon.apk
90e3363c69142e97c3518fb445fd8b49fc0603d421158be7c038cae7b80c1642 zapret2_arm_cortex-a9_neon.ipk
a580686bf328ca3173b48d8dadc3f37d564fcf705fb0772a1442f8c19ae7773c zapret2_arm_cortex-a9_vfpv3-d16.apk
c29a4b1a9cb9d51c95923fe053e9085d1bfd1be577bced979ab858fda295d721 zapret2_arm_cortex-a9_vfpv3-d16.ipk
8102ba7bbe7a3f6879ee2aa03db7c69b77cefdf89e8b13f7cb7e29cee7b1b4c0 zapret2_arm_fa526.apk
3dc26113610b9453997c85be0302ec4e679c184e399247faf4673ef721154787 zapret2_arm_fa526.ipk
2892a92158b14e9226afd89d325b48ca3d1cc217abc4676ad4ba382c8a49dea4 zapret2_arm_mpcore.apk
fe1e6b73f815b6382d8886a2f08d8daea038a48b98d507043983650deca8faf8 zapret2_arm_mpcore.ipk
266c5c7a1ec8438ccb5b8495f24c9eb8246b0e56a847c5612ac51b7a7cadb6b7 zapret2_arm_xscale.apk
434816e040e83eeb5ca478cf08e25fa9b0d6814eb1491df6efbf9072f964d4a1 zapret2_arm_xscale.ipk
20c6297ddb865453aefcd49328c5e49d52a55d0140fe664dbd48bf8d18965165 zapret2_i386_pentium-mmx.apk
44fa69f21c5cc211f445783d534f2e777e8002f7310a2689fb548ef4143602dd zapret2_i386_pentium-mmx.ipk
2265233507d9d3fe1b5d590f47d67416530d7c17238a528c397b572070088f9f zapret2_i386_pentium4.apk
6d1aef519e1461d058a475d11bf4df96acffef2830c6a7d6f5c45b304ca334a7 zapret2_i386_pentium4.ipk
49de127f0d1a2227008a23e36ec2649c8a0175ded1e95186bad81b7cd0afbe2d zapret2_mips64_octeonplus.apk
2d655dd4d2406bb27d1e55d5d72d073d17b05ed3d1675ba80eea6665b5a9fb27 zapret2_mips64_octeonplus.ipk
49491efde322aba1827ee5c202faf268c9a5569fbfbd4b3292f58e99cf15dbb9 zapret2_mipsel_24kc.apk
f8eb3827ffd631e72b1c8e870c28c39d8a27fcb362883b9af413ca5fce621297 zapret2_mipsel_24kc.ipk
c4f8f4088324cc8be003bb2d0467fe40b439ff7725bd5007699de1c1747dc348 zapret2_mipsel_24kc_24kf.apk
cf855cc5b90105051276caccc82b9c1e19d843a2ed33e1eaba5e0127be96382e zapret2_mipsel_24kc_24kf.ipk
737408642728e2ed928284632d040ab0b2d4dab2872915ef5cc2f888523059ee zapret2_mipsel_74kc.apk
637ce491ae85749a154f6b8c21e98a229a42a1aef3144edf43a276df8f989d54 zapret2_mipsel_74kc.ipk
42ae9c18e27dc8058539f4047ca7d194258cf5b4e18e0c704d16c3e62833915c zapret2_mipsel_mips32.apk
0e86222544ab7fd3d4c867fbfcb06486ebfd782e46ee535f4bd880a0a8c6eaa0 zapret2_mipsel_mips32.ipk
7739010f4711fc80d5c13db05e1e69ddaf6bd27e91583f581dc0525ae6ca3ef3 zapret2_mips_24kc.apk
5d96c22ed238f2e6242a877c3f85d72b569d66dedd1aed6498c534f93127dcbb zapret2_mips_24kc.ipk
f6129f59ccfa9239a66fd71b0702b145803c33b8abe44616e4ae0c8853ba10c2 zapret2_mips_4kec.apk
c06e5098fa32bdce92d1f894339c037ebb599dd5afe0577c28c8ffb1eb0f94a4 zapret2_mips_4kec.ipk
45205832b389b1b538dac7927ae2f096e7ab94bbe58a71a95b2b546b8e81cba5 zapret2_mips_mips32.apk
523d5bb2c0e0e6afdfd1148c6c949833c0bf17504c3233c7ed7d9b40e8e5ebdb zapret2_mips_mips32.ipk
9f4d01099e35ebea7c9c39d0b9805184f55914d587ca0d8494bb31e1c849985e zapret2_powerpc_464fp.apk
e6e0abc399c5bf75275d21d2e6b29126bb77db96ee64864a748cfddf470614ac zapret2_powerpc_464fp.ipk
c6ec91ba950609ac69eb5b1df479f59b67f081cb4079367459d1b8dd50ce3722 zapret2_powerpc_8540.apk
a4c02c7030eaaf650f72b718ed1236cbab66650c0c3231337edc6687aaa60f40 zapret2_powerpc_8540.ipk
b5a142d2202118df08e78d5d93d2479adc7c433e65153ea566faec530240883d zapret2_riscv64_riscv64.apk
4a03ed3b56fc984b2a669ad1dc0da3d8f5fbbc22f2b54f43f9d050dae7d970eb zapret2_riscv64_riscv64.ipk
782e6c7bcce41cb400bdf39ac49dd4a8dffe5b14bc27358bb404a62eda94d3bd zapret2_x86_64.apk
1d6376ce1e37e8d79a63b5bd26a6119c93a7ad22935392b6d2a6f2d0fbe58ad5 zapret2_x86_64.ipk
7a504380b4a82341e234fd18c78c74f9e90feb61c7c83ef11702ad9ae30866a3 zapret2_x86_geode.apk
13d884a7a5e0670a458b3746d64b68d9f9de0f9dd8bb0f77c7fb273499a70a63 zapret2_x86_geode.ipk
Z2_SUMS
  )
  [ -n "$sum" ] && [ "$(file_sha256 "$2")" = "$sum" ] ||
    { error "Не совпала контрольная сумма $1"; return 1; }
}

zapret2_is_installed() {
  pkg_is_installed "zapret2" || [ -x /etc/init.d/zapret2 ] || [ -x /opt/zapret2/nfq2/nfqws2 ]
}

_zapret2_owrt_arch() {
  local a=""
  if [ -f /etc/os-release ]; then
    a=$(sed -n 's/^OPENWRT_ARCH=//p' /etc/os-release 2>/dev/null | head -1 | tr -d "\"'\r ")
  fi
  if [ -z "$a" ] && [ -f /etc/openwrt_release ]; then
    a=$(sed -n 's/^DISTRIB_ARCH=//p' /etc/openwrt_release 2>/dev/null | head -1 | tr -d "\"'\r ")
  fi
  [ -z "$a" ] && a="${ARCH_RAW:-}"
  echo "$a"
}

z2_local_apk() {
  local mode="$1" arch="$2" base="$3" ui="$4"
  verify_z2_asset "zapret2_$arch.apk" "$base" || return 1
  set -- "$base"
  if [ -n "$ui" ]; then
    verify_z2_asset luci-app-zapret2.apk "$ui" || return 1
    set -- "$base" "$ui"
  fi
  case "$mode" in
    check) set -- --simulate "$@" ;;
    install) ;;
    *) return 1 ;;
  esac
  apk add --no-network --no-cache --repositories-file /dev/null --allow-untrusted "$@"
}

zapret2_install() {
  check_free_space_kb 6144 || return 1
  local owrt_arch ext tmp_z2 tmp_luci local_only=0
  owrt_arch=$(_zapret2_owrt_arch)
  if [ -z "$owrt_arch" ]; then
    error "Не удалось определить архитектуру OpenWrt (OPENWRT_ARCH)."
    return 1
  fi

  case "$PKG_MGR" in
    apk) ext=apk ;;
    opkg) ext=ipk ;;
    *) error "Нет apk или opkg."; return 1 ;;
  esac

  tmp_z2="${MENU_TMPDIR}/zapret2.${ext}"
  tmp_luci="${MENU_TMPDIR}/luci-app-zapret2.${ext}"

  info "Обновление индекса пакетов (${PKG_MGR})..."
  pkg_update || return 1

  info "Скачивание zapret2_${owrt_arch}.${ext}..."
  if ! download_file "${ZAPRET2_REL_BASE}/zapret2_${owrt_arch}.${ext}" "$tmp_z2"; then
    error "Не удалось скачать zapret2_${owrt_arch}.${ext}"
    return 1
  fi

  info "Скачивание luci-app-zapret2.${ext}..."
  if ! download_file "${ZAPRET2_REL_BASE}/luci-app-zapret2.${ext}" "$tmp_luci"; then
    warn "Не удалось скачать luci-app-zapret2.${ext} (устанавливаем только zapret2)."
    tmp_luci=""
  fi

  verify_z2_asset "zapret2_$owrt_arch.$ext" "$tmp_z2" || return 1
  if [ -n "$tmp_luci" ]; then verify_z2_asset "luci-app-zapret2.$ext" "$tmp_luci" || return 1; fi
  if [ "$PKG_MGR" = apk ]; then
    apk verify "$tmp_z2" && { [ -z "$tmp_luci" ] || apk verify "$tmp_luci"; } || {
      warn "apk не подтвердил подпись. SHA-256 скачанных файлов совпадает с закреплёнными суммами v1.0.9."
      warn "Подпись издателя не подтверждена. Исключение действует только для локальной установки без сети."
      confirm_no "Разрешить разовую установку этих APK без доверенной подписи?" || {
        warn "Установка отменена. Скачивание APK само по себе не устанавливает zapret2."
        return 1
      }
      local_only=1
      # Dependencies of the pinned v1.0.9 release use normal feed trust.
      set -- nftables curl gzip coreutils coreutils-sort coreutils-sleep kmod-nft-nat kmod-nft-offload kmod-nft-queue
      if [ -n "$tmp_luci" ]; then set -- "$@" luci-base; fi
      local dep missing=""
      for dep in "$@"; do
        pkg_is_installed "$dep" || missing="$missing $dep"
      done
      # Only names from the fixed OpenWrt dependency list above.
      if [ -n "$missing" ]; then
        apk add $missing || { error "Не установлены зависимости OpenWrt:$missing"; return 1; }
      fi
      z2_local_apk check "$owrt_arch" "$tmp_z2" "$tmp_luci" || {
        error "Проверка локальной установки не прошла. Старые пакеты сохранены."
        return 1
      }
    }
  else
    opkg_wait || return 1
  fi
  switch_remove nfqws-keenetic-web nfqws2-keenetic nfqws-keenetic || return 1
  local rc=0
  if [ "$local_only" = 1 ]; then
    z2_local_apk install "$owrt_arch" "$tmp_z2" "$tmp_luci" || rc=$?
    [ -z "$tmp_luci" ] || rm -f "$tmp_luci"
    tmp_luci=""
  elif [ "$PKG_MGR" = apk ]; then
    apk add "$tmp_z2" || rc=$?
  else
    opkg_wait && opkg install "$tmp_z2" || rc=$?
  fi
  rm -f "$tmp_z2" 2>/dev/null || true

  if [ "$rc" -ne 0 ]; then
    rm -f "$tmp_luci" 2>/dev/null || true
    error "Ошибка установки zapret2."
    return 1
  fi

  if [ -n "$tmp_luci" ] && [ -f "$tmp_luci" ]; then
    info "Установка luci-app-zapret2..."
    local rc_luci=0
    if [ "$PKG_MGR" = "apk" ]; then
      apk add "$tmp_luci" || rc_luci=$?
    else
      opkg_wait && opkg install "$tmp_luci" || rc_luci=$?
    fi
    rm -f "$tmp_luci" 2>/dev/null || true
    [ "$rc_luci" -ne 0 ] && warn "Не удалось установить luci-app-zapret2 (возможно, отсутствует LuCI) — сам zapret2 установлен."
  fi

  if ! pkg_is_installed zapret2 || [ ! -x /etc/init.d/zapret2 ]; then
    error "После установки $PKG_MGR не найден пакет zapret2 или /etc/init.d/zapret2."
    return 1
  fi
  /etc/init.d/zapret2 enable && zapret2_apply_and_restart || { error "Пакет установлен, но служба не запустилась."; return 1; }
  info "zapret2 установлен!"
}

zapret2_uninstall() {
  confirm_no "Удалить zapret2-openwrt и все его компоненты?" || return 0
  info "Остановка и удаление zapret2..."
  remove_installed luci-app-zapret2 zapret2 || return 1
  rm -f "${MENU_DIR}/z2_yt_orig.opt" "${MENU_DIR}/z2_yt_mode" "${MENU_DIR}/z2_yt_observe" "${MENU_DIR}/z2_yt_watchdog" 2>/dev/null || true
  if confirm_no "Удалить также конфиг /etc/config/zapret2?"; then
    rm -f /etc/config/zapret2 2>/dev/null || true
  fi
  info "zapret2 удалён."
}

zapret2_running() {
  local pid exe
  for pid in $(pidof nfqws2 2>/dev/null); do
    exe=$(readlink "/proc/$pid/exe" 2>/dev/null)
    case "$exe" in /opt/zapret2/*/nfqws2|/opt/zapret2/nfqws2) return 0 ;; esac
  done
  return 1
}

zapret2_health() {
  local rules
  zapret2_running || { error "Процесс nfqws2 из /opt/zapret2 не найден. Проверьте logread -e zapret2."; return 1; }
  if command -v nft >/dev/null 2>&1; then
    rules=$(nft list table inet zapret2 2>/dev/null) || rules=""
    if ! printf '%s\n' "$rules" | grep -qw queue; then
      warn "Процесс запущен. В inet zapret2 не подтверждены правила queue. Проверьте nft list tables."
    fi
    if grep -q '^DISABLE_IPV6=1' /opt/zapret2/config 2>/dev/null; then
      info "IPv6 отключён в конфиге zapret2. Настройки LAN не менялись."
    fi
  fi
}
zapret2_apply_and_restart() {
  if [ -x /opt/zapret2/sync_config.sh ]; then /opt/zapret2/sync_config.sh || return 1; fi
  service_restart /etc/init.d/zapret2 || return 1
  sleep 1
  zapret2_health
}
