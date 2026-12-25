#!/system/bin/sh
# SSQ热安装自更新任务：检查 GitHub 最新版，可选下载并原子替换模块文件。
# 用法：update_worker.sh check | auto
BASE=${0%/*}
. "$BASE/common.sh"

_MODE=${1:-auto}
_dl_dir="$HELPER_DIR/update"
mkdir -p "$_dl_dir" 2>/dev/null

_write_result() {
    printf '%s' "$1" > "$UPDATE_RESULT" 2>/dev/null
}

# 防止同时跑多个更新任务（10 分钟视为残留锁）
_update_lock="$HELPER_DIR/update.lock"
if ! mkdir "$_update_lock" 2>/dev/null; then
    _lage=$(( $(date +%s) - $("$BB" stat -c %Y "$_update_lock" 2>/dev/null || echo 0) ))
    _lpid=$(cat "$_update_lock/pid" 2>/dev/null)
    if [ -n "$_lpid" ] && kill -0 "$_lpid" 2>/dev/null; then
        exit 0
    fi
    if [ "$_lage" -lt 15 ]; then
        exit 0
    fi
    rm -rf "$_update_lock" 2>/dev/null
    mkdir "$_update_lock" 2>/dev/null || exit 0
fi
echo $$ > "$_update_lock/pid" 2>/dev/null
trap 'rm -rf "$_update_lock"' EXIT

_ver_gt() {
    [ -n "$1" ] && [ -n "$2" ] || return 1
    _vg=$(awk -v a="$1" -v b="$2" 'BEGIN{n=split(a,A,".");m=split(b,B,".");L=(n>m?n:m);for(i=1;i<=L;i++){x=A[i]+0;y=B[i]+0;if(x>y){print 1;exit}if(x<y){print 0;exit}}print 0}')
    [ "$_vg" = "1" ]
}

_fetch_latest() {
    _tmp="$_dl_dir/latest.$$"
    _fv=""
    _fu=""
    rm -f "$_tmp"
    # 优先官网 latest.json（内置 hotinstall 版本与下载地址，免 API 限流）
    if "$BB" wget -q -T 12 -O "$_tmp" "https://qiqi66013-spec.github.io/ClickFloat/latest.json" >/dev/null 2>&1 && [ -s "$_tmp" ]; then
        _fv=$(sed -n 's/.*"hotinstall"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_tmp" | head -n 1)
        _fu=$(sed -n 's/.*"hotinstall_url"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_tmp" | head -n 1)
    fi
    # 兜底：GitHub Release API（不依赖固定 tag 名，直接取资产下载地址与资产版本号）
    if [ -z "$_fv" ] || [ -z "$_fu" ]; then
        rm -f "$_tmp"
        if "$BB" wget -q -T 15 -O "$_tmp" "https://api.github.com/repos/qiqi66013-spec/SSQ-HotInstall/releases/latest" >/dev/null 2>&1 && [ -s "$_tmp" ]; then
            _fa=$(sed -n 's/.*"name"[[:space:]]*:[[:space:]]*"SSQ-hotinstall-v\([^"]*\)\.zip".*/\1/p' "$_tmp" | head -n 1)
            _au=$(sed -n 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"\([^"]*SSQ-hotinstall-v[^"]*\.zip\)".*/\1/p' "$_tmp" | head -n 1)
            _tv=$(sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"hotinstall-v\([^"]*\)".*/\1/p' "$_tmp" | head -n 1)
            [ -n "$_fa" ] && _fv=$_fa
            [ -z "$_fv" ] && _fv=$_tv
            [ -n "$_au" ] && _fu=$_au
        fi
    fi
    if [ -z "$_fu" ] && [ -n "$_fv" ]; then
        _fu="https://github.com/qiqi66013-spec/SSQ-HotInstall/releases/download/hotinstall-v$_fv/SSQ-hotinstall-v$_fv.zip"
    fi
    rm -f "$_tmp"
    printf '%s|%s' "$_fv" "$_fu"
}

_write_result "checking"
_info=$(_fetch_latest)
_latest=${_info%%|*}
_dlurl=${_info#*|}
[ "$_dlurl" = "$_info" ] && _dlurl=""
if [ -z "$_latest" ]; then
    _write_result "error 检查更新失败（网络不可用）"
    exit 0
fi
_cur=$MODULE_VERSION
if ! _ver_gt "$_latest" "$_cur"; then
    _write_result "latest $_cur"
    exit 0
fi
if [ "$_MODE" = "check" ]; then
    _write_result "available $_latest"
    exit 0
fi

_write_result "downloading $_latest"
_zip="$_dl_dir/SSQ-hotinstall-$_latest.zip"
rm -f "$_zip"
if [ -z "$_dlurl" ]; then
    _write_result "error 未找到更新包下载地址"
    exit 0
fi
if ! "$BB" wget -q -T 90 -O "$_zip" "$_dlurl" >/dev/null 2>&1 || [ ! -s "$_zip" ]; then
    rm -f "$_zip"
    _write_result "error 下载更新包失败"
    exit 0
fi
if "$BB" unzip -l "$_zip" 2>/dev/null | tail -n +4 | grep -Eq '(^|[[:space:]])/|\.\./|/\.\.(/|$)'; then
    rm -rf "$_zip" 2>/dev/null
    _write_result "error 更新包含不安全路径"
    exit 0
fi
_tmp="$_dl_dir/unpack.$$"
rm -rf "$_tmp" 2>/dev/null
mkdir -p "$_tmp" 2>/dev/null
if ! "$BB" unzip -o -q "$_zip" -d "$_tmp" >/dev/null 2>&1 || [ ! -f "$_tmp/module.prop" ]; then
    rm -rf "$_tmp" "$_zip" 2>/dev/null
    _write_result "error 更新包解压失败"
    exit 0
fi
if "$BB" find "$_tmp" -type l 2>/dev/null | grep -q .; then
    rm -rf "$_tmp" "$_zip" 2>/dev/null
    _write_result "error 更新包含符号链接"
    exit 0
fi
_nid=$(module_prop_val "$_tmp" id)
_nver=$(module_prop_val "$_tmp" version)
if [ "$_nid" != "$MODULE_ID" ] || [ -z "$_nver" ]; then
    rm -rf "$_tmp" "$_zip" 2>/dev/null
    _write_result "error 更新包校验失败"
    exit 0
fi
if ! _ver_gt "$_nver" "$_cur"; then
    rm -rf "$_tmp" "$_zip" 2>/dev/null
    _write_result "latest $_cur"
    exit 0
fi

# 替换模块文件前占用热应用统一锁，避免与 hot_apply / reload 并发
if ! lock_acquire; then
    rm -rf "$_tmp" "$_zip" 2>/dev/null
    _write_result "error 另一个热安装任务正在运行，请稍后再试"
    exit 0
fi
_inst_ok=1
(
    cd "$_tmp" || exit 1
    "$BB" find . -type f 2>/dev/null | while IFS= read -r _f; do
        _rel=${_f#./}
        case "$_rel" in
            /*|..|../*|*/../*|*/..) exit 1 ;;
        esac
        _dest="$MODULE_DIR/$_rel"
        mkdir -p "${_dest%/*}" 2>/dev/null || exit 1
        cp -f "$_f" "$_dest.new.$$" 2>/dev/null || exit 1
        mv -f "$_dest.new.$$" "$_dest" 2>/dev/null || exit 1
    done
) || _inst_ok=0
lock_release
rm -rf "$_tmp" "$_zip" 2>/dev/null
if [ "$_inst_ok" != "1" ]; then
    _write_result "error 写入模块目录失败"
    exit 0
fi
chmod 755 "$MODULE_DIR"/*.sh "$MODULE_DIR"/bin/*.sh 2>/dev/null
_write_result "ok $_nver"
# 用新版本脚本重启守护进程，使更新立即生效（WebUI 新界面在重新打开后加载）
"$BB" sh "$MODULE_DIR/bin/start_daemon.sh" </dev/null >/dev/null 2>&1 &
exit 0
