#!/system/bin/sh
# 后台执行“全部重新生效”，避免阻塞 WebUI 命令超时
BASE=${0%/*}
. "$BASE/common.sh"

# 与 hot_apply 一致：从 WebUI 拉起时切到 init 挂载命名空间，保证 metamount 等挂载操作生效
_self_ns=$(readlink /proc/self/ns/mnt 2>/dev/null)
_init_ns=$(readlink /proc/1/ns/mnt 2>/dev/null)
if [ -n "$_self_ns" ] && [ -n "$_init_ns" ] && [ "$_self_ns" != "$_init_ns" ] && [ -x /system/bin/nsenter ]; then
    if /system/bin/nsenter -t 1 -m -- true 2>/dev/null; then
        exec /system/bin/nsenter -t 1 -m -- "$BB" sh "$0" "$@"
    fi
fi
if [ -n "$_self_ns" ] && [ "$_self_ns" = "$_init_ns" ]; then
    HOT_APPLY_IN_INIT_NS=1
else
    HOT_APPLY_IN_INIT_NS=0
fi
export HOT_APPLY_IN_INIT_NS

_lock="$HELPER_DIR/reload.lock"
if ! mkdir "$_lock" 2>/dev/null; then
    exit 0
fi
trap 'rm -rf "$_lock"' EXIT
reload_all_modules "${1:-}"
rm -rf "$_lock" 2>/dev/null
exit 0
