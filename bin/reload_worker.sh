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

# 清理上次异常退出/重启遗留的 reload.lock
if reload_lock_active; then
    exit 0
fi
if ! mkdir "$RELOAD_LOCK" 2>/dev/null; then
    exit 0
fi
echo $$ > "$RELOAD_LOCK/pid" 2>/dev/null

# 与 hot_apply 共用锁，避免同时修改模块目录/重跑脚本
if ! lock_acquire; then
    reload_state_write error 0 0 "" "另一个热安装任务正在运行，稍后再试"
    rm -rf "$RELOAD_LOCK" 2>/dev/null
    exit 0
fi
_reload_cleanup() {
    lock_release
    rm -rf "$RELOAD_LOCK" 2>/dev/null
}
trap '_reload_cleanup' EXIT
reload_all_modules "${1:-}"
exit 0
