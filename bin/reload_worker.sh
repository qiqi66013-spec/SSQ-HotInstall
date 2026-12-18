#!/system/bin/sh
# 后台执行“全部重新生效”，避免阻塞 WebUI 命令超时
BASE=${0%/*}
. "$BASE/common.sh"

_lock="$HELPER_DIR/reload.lock"
if ! mkdir "$_lock" 2>/dev/null; then
    exit 0
fi
trap 'rm -rf "$_lock"' EXIT
reload_all_modules "${1:-}"
rm -rf "$_lock" 2>/dev/null
exit 0
